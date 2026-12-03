import Foundation

/// Coordinates AI execution across Gemini & Groq with routing, fallback, offline protection,
/// secure-field enforcement, and optional user-approved local history logging.
public final class AIOrchestrator: @unchecked Sendable {
    private let geminiClient: AIProviderProtocol
    private let groqClient: AIProviderProtocol
    private let keychain: KeychainStoring
    private let storage: AppGroupStorage
    private let promptEngine: PromptEngine

    public init(
        geminiClient: AIProviderProtocol = GeminiAPIClient(),
        groqClient: AIProviderProtocol = GroqAPIClient(),
        keychain: KeychainStoring = KeychainService.shared,
        storage: AppGroupStorage = .shared,
        promptEngine: PromptEngine = PromptEngine()
    ) {
        self.geminiClient = geminiClient
        self.groqClient = groqClient
        self.keychain = keychain
        self.storage = storage
        self.promptEngine = promptEngine
    }

    public func process(
        text: String,
        action: AIAction,
        settings: AppSettings,
        isSecureField: Bool = false,
        hasFullAccess: Bool = true,
        isNetworkAvailable: Bool = true,
        overrideProvider: AIProviderType? = nil
    ) async throws -> AIResponse {
        guard !isSecureField else {
            throw AIError.secureFieldBlocked
        }

        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw AIError.emptyInput
        }

        do {
            return try await processWithProviders(
                trimmed: trimmed,
                action: action,
                settings: settings,
                hasFullAccess: hasFullAccess,
                isNetworkAvailable: isNetworkAvailable,
                overrideProvider: overrideProvider
            )
        } catch let error as AIError {
            // Banglish -> বাংলা always has an on-device answer, so the user is never left with nothing.
            guard action.supportsOfflineFallback, !Task.isCancelled else { throw error }
            return offlineBanglishResponse(for: trimmed, settings: settings, reason: error)
        }
    }

    private func processWithProviders(
        trimmed: String,
        action: AIAction,
        settings: AppSettings,
        hasFullAccess: Bool,
        isNetworkAvailable: Bool,
        overrideProvider: AIProviderType?
    ) async throws -> AIResponse {
        guard !settings.offlineModeOnly else {
            throw AIError.offlineModeEnabled
        }
        guard hasFullAccess else {
            throw AIError.fullAccessRequired
        }
        guard isNetworkAvailable else {
            throw AIError.noInternetConnection
        }

        let orderedProviders = resolveProviderOrder(settings: settings, overrideProvider: overrideProvider)
        guard !orderedProviders.isEmpty else {
            throw AIError.noEnabledProvider
        }

        var lastError: AIError?

        for (index, provider) in orderedProviders.enumerated() {
            if Task.isCancelled { throw CancellationError() }
            do {
                guard settings.isProviderEnabled(provider) else {
                    throw AIError.providerDisabled(provider)
                }
                guard let apiKey = keychain.loadAPIKey(for: provider),
                      !apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                    throw AIError.missingAPIKey(provider)
                }

                let response = try await generateWithModelRecovery(
                    provider: provider,
                    apiKey: apiKey,
                    trimmed: trimmed,
                    action: action,
                    settings: settings
                )

                let finalResponse = AIResponse(
                    outputText: response.outputText,
                    provider: response.provider,
                    modelID: response.modelID,
                    latencyMs: response.latencyMs,
                    usedFallback: index > 0
                )

                if settings.saveAIHistory {
                    let historyItem = AIHistoryItem(
                        action: action,
                        provider: finalResponse.provider,
                        modelID: finalResponse.modelID,
                        inputText: trimmed,
                        outputText: finalResponse.outputText
                    )
                    storage.appendHistoryItem(historyItem, maxItems: settings.maxHistoryCount)
                }

                return finalResponse
            } catch let aiError as AIError {
                // Prefer reporting a real provider failure over "missing key" for an unused provider.
                if lastError == nil || !Self.isConfigurationError(aiError) {
                    lastError = aiError
                }
                if !aiError.isEligibleForFallback {
                    throw aiError
                }
                continue
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                lastError = .networkFailure(error.localizedDescription)
                continue
            }
        }

        throw lastError ?? AIError.noEnabledProvider
    }

    /// Runs the request with the configured model; if the provider reports that model as
    /// unavailable (retired, renamed, or typo in the custom ID), retries once with the catalog default.
    private func generateWithModelRecovery(
        provider: AIProviderType,
        apiKey: String,
        trimmed: String,
        action: AIAction,
        settings: AppSettings
    ) async throws -> AIResponse {
        let client = client(for: provider)
        let configuredModel = settings.modelID(for: provider)
        let request = promptEngine.createRequest(
            inputText: trimmed,
            action: action,
            modelID: configuredModel,
            preserveEnglishWordsInBanglish: settings.preserveEnglishWordsInBanglish
        )
        do {
            return try await client.generate(request: request, apiKey: apiKey, timeoutSeconds: settings.requestTimeoutSeconds)
        } catch AIError.unsupportedModel(let failedProvider, let failedModel) {
            let fallbackModel = AIModelCatalog.defaultModelID(for: provider)
            guard fallbackModel != configuredModel, !Task.isCancelled else {
                throw AIError.unsupportedModel(failedProvider, modelID: failedModel)
            }
            let retry = promptEngine.createRequest(
                inputText: trimmed,
                action: action,
                modelID: fallbackModel,
                preserveEnglishWordsInBanglish: settings.preserveEnglishWordsInBanglish
            )
            return try await client.generate(request: retry, apiKey: apiKey, timeoutSeconds: settings.requestTimeoutSeconds)
        }
    }

    private static func isConfigurationError(_ error: AIError) -> Bool {
        switch error {
        case .missingAPIKey, .providerDisabled: return true
        default: return false
        }
    }

    /// On-device Banglish transliteration used when no AI provider can answer.
    public func offlineBanglishResponse(for text: String, settings: AppSettings, reason: AIError?) -> AIResponse {
        let start = Date()
        let output = BanglishTransliterator.shared.transliterate(
            text,
            preserveEnglishWords: settings.preserveEnglishWordsInBanglish
        )
        let reasonText: String = {
            guard let reason else { return "Offline phonetic conversion" }
            switch reason {
            case .offlineModeEnabled: return "Offline mode • phonetic conversion"
            case .noInternetConnection: return "No internet • phonetic conversion"
            case .fullAccessRequired: return "Full Access off • phonetic conversion"
            case .missingAPIKey, .noEnabledProvider, .providerDisabled: return "No AI key • phonetic conversion"
            default: return "AI unavailable • phonetic conversion"
            }
        }()
        return AIResponse(
            outputText: output,
            provider: settings.primaryProvider,
            modelID: "on-device",
            latencyMs: Int(Date().timeIntervalSince(start) * 1000),
            usedFallback: false,
            isOfflineResult: true,
            note: reason.map { "\(reasonText). \($0.localizedDescription)" } ?? reasonText
        )
    }

    public func testConnection(for provider: AIProviderType, apiKey: String, modelID: String, timeoutSeconds: Double = 15.0) async throws -> String {
        let client = client(for: provider)
        let key = APIKeySanitizer.sanitize(apiKey)
        do {
            return try await client.testConnection(apiKey: key, modelID: modelID, timeoutSeconds: timeoutSeconds)
        } catch AIError.unsupportedModel(let failedProvider, let failedModel) {
            // The key may be fine and only the chosen model retired/renamed: check with the default
            // model so the user learns which of the two is wrong.
            let fallbackModel = AIModelCatalog.defaultModelID(for: provider)
            guard fallbackModel != modelID else {
                throw AIError.unsupportedModel(failedProvider, modelID: failedModel)
            }
            let message = try await client.testConnection(apiKey: key, modelID: fallbackModel, timeoutSeconds: timeoutSeconds)
            return "\(message). The key works, but model “\(modelID)” is unavailable, so requests will use \(fallbackModel)."
        }
    }

    public func resolveProviderOrder(settings: AppSettings, overrideProvider: AIProviderType? = nil) -> [AIProviderType] {
        if let overrideProvider {
            return [overrideProvider]
        }

        switch settings.routingMode {
        case .geminiOnly:
            return settings.geminiEnabled ? [.gemini] : []
        case .groqOnly:
            return settings.groqEnabled ? [.groq] : []
        case .manual:
            let selected = settings.manualSelectedProvider
            return settings.isProviderEnabled(selected) ? [selected] : []
        case .primaryWithFallback:
            var list: [AIProviderType] = []
            if settings.isProviderEnabled(settings.primaryProvider) {
                list.append(settings.primaryProvider)
            }
            if settings.enableSecondaryFallback {
                let secondary = settings.primaryProvider.alternate
                if settings.isProviderEnabled(secondary) {
                    list.append(secondary)
                }
            }
            return list
        }
    }

    private func client(for provider: AIProviderType) -> AIProviderProtocol {
        switch provider {
        case .gemini: return geminiClient
        case .groq: return groqClient
        }
    }
}

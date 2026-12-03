import Foundation

/// Constants shared across the main app, keyboard extension, and tests.
public enum AstraConstants {
    public static let appGroupID = "group.com.astrakey.shared"
    public static let keychainService = "com.astrakey.ios.apikeys"
    public static let keychainAccessGroup = "com.astrakey.shared"
    public static let settingsKey = "astra_key_shared_settings_v1"
    public static let historyKey = "astra_key_ai_history_v1"
    public static let onboardingCompletedKey = "astra_key_onboarding_completed_v1"
    public static let appVersion = "1.0.0"
    public static let buildNumber = "1"
}

/// Non-sensitive preferences shared between the Host App and Keyboard Extension via App Group UserDefaults.
public struct AppSettings: Codable, Equatable, Sendable {
    // Language & Mode
    public var defaultMode: KeyboardMode
    public var enabledModes: [KeyboardMode]
    public var preserveEnglishWordsInBanglish: Bool
    public var showBanglaConjunctStrip: Bool

    // Typing Experience
    public var hapticFeedbackEnabled: Bool
    public var autoCapitalizationEnabled: Bool
    public var doubleSpacePeriodEnabled: Bool
    public var showSuggestionBar: Bool
    public var keyCornerRadius: Double

    // Theme
    public var themePreset: AstraThemePreset

    // AI Provider Configuration (non-sensitive; API keys live strictly in Keychain)
    public var geminiEnabled: Bool
    public var geminiModelID: String
    public var groqEnabled: Bool
    public var groqModelID: String
    public var routingMode: ProviderRoutingMode
    public var primaryProvider: AIProviderType
    public var manualSelectedProvider: AIProviderType
    public var enableSecondaryFallback: Bool
    public var requestTimeoutSeconds: Double

    // Privacy & Offline
    public var offlineModeOnly: Bool
    public var saveAIHistory: Bool
    public var maxHistoryCount: Int

    public init(
        defaultMode: KeyboardMode = .english,
        enabledModes: [KeyboardMode] = KeyboardMode.allCases,
        preserveEnglishWordsInBanglish: Bool = true,
        showBanglaConjunctStrip: Bool = true,
        hapticFeedbackEnabled: Bool = true,
        autoCapitalizationEnabled: Bool = true,
        doubleSpacePeriodEnabled: Bool = true,
        showSuggestionBar: Bool = true,
        keyCornerRadius: Double = 8.0,
        themePreset: AstraThemePreset = .graphiteViolet,
        geminiEnabled: Bool = true,
        geminiModelID: String = AIModelCatalog.defaultGeminiModelID,
        groqEnabled: Bool = true,
        groqModelID: String = AIModelCatalog.defaultGroqModelID,
        routingMode: ProviderRoutingMode = .primaryWithFallback,
        primaryProvider: AIProviderType = .gemini,
        manualSelectedProvider: AIProviderType = .gemini,
        enableSecondaryFallback: Bool = true,
        requestTimeoutSeconds: Double = 20.0,
        offlineModeOnly: Bool = false,
        saveAIHistory: Bool = false,
        maxHistoryCount: Int = 50
    ) {
        self.defaultMode = defaultMode
        let orderedModes = KeyboardMode.allCases.filter { enabledModes.contains($0) }
        self.enabledModes = orderedModes.isEmpty ? KeyboardMode.allCases : orderedModes
        self.preserveEnglishWordsInBanglish = preserveEnglishWordsInBanglish
        self.showBanglaConjunctStrip = showBanglaConjunctStrip
        self.hapticFeedbackEnabled = hapticFeedbackEnabled
        self.autoCapitalizationEnabled = autoCapitalizationEnabled
        self.doubleSpacePeriodEnabled = doubleSpacePeriodEnabled
        self.showSuggestionBar = showSuggestionBar
        self.keyCornerRadius = keyCornerRadius
        self.themePreset = themePreset
        self.geminiEnabled = geminiEnabled
        self.geminiModelID = geminiModelID
        self.groqEnabled = groqEnabled
        self.groqModelID = groqModelID
        self.routingMode = routingMode
        self.primaryProvider = primaryProvider
        self.manualSelectedProvider = manualSelectedProvider
        self.enableSecondaryFallback = enableSecondaryFallback
        self.requestTimeoutSeconds = requestTimeoutSeconds
        self.offlineModeOnly = offlineModeOnly
        self.saveAIHistory = saveAIHistory
        self.maxHistoryCount = maxHistoryCount
    }

    // MARK: - Tolerant Decoding
    // Settings are persisted as JSON. Decoding key-by-key with defaults means an older or newer
    // build never wipes the user's whole configuration just because one field was added or renamed.

    private enum CodingKeys: String, CodingKey {
        case defaultMode, enabledModes, preserveEnglishWordsInBanglish, showBanglaConjunctStrip
        case hapticFeedbackEnabled, autoCapitalizationEnabled, doubleSpacePeriodEnabled, showSuggestionBar, keyCornerRadius
        case themePreset
        case geminiEnabled, geminiModelID, groqEnabled, groqModelID, routingMode, primaryProvider, manualSelectedProvider
        case enableSecondaryFallback, requestTimeoutSeconds
        case offlineModeOnly, saveAIHistory, maxHistoryCount
    }

    public init(from decoder: Decoder) throws {
        let defaults = AppSettings()
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func value<T: Decodable>(_ key: CodingKeys, _ fallback: T) -> T {
            (try? c.decodeIfPresent(T.self, forKey: key)) ?? fallback
        }

        let decodedModes: [KeyboardMode] = {
            // Decode element-by-element so one unknown mode does not discard the whole list.
            guard let raw = try? c.decodeIfPresent([String].self, forKey: .enabledModes) else {
                return defaults.enabledModes
            }
            var seen = Set<KeyboardMode>()
            let parsed = raw.compactMap(KeyboardMode.init(rawValue:)).filter { seen.insert($0).inserted }
            return parsed
        }()

        self.init(
            defaultMode: value(.defaultMode, defaults.defaultMode),
            enabledModes: decodedModes,
            preserveEnglishWordsInBanglish: value(.preserveEnglishWordsInBanglish, defaults.preserveEnglishWordsInBanglish),
            showBanglaConjunctStrip: value(.showBanglaConjunctStrip, defaults.showBanglaConjunctStrip),
            hapticFeedbackEnabled: value(.hapticFeedbackEnabled, defaults.hapticFeedbackEnabled),
            autoCapitalizationEnabled: value(.autoCapitalizationEnabled, defaults.autoCapitalizationEnabled),
            doubleSpacePeriodEnabled: value(.doubleSpacePeriodEnabled, defaults.doubleSpacePeriodEnabled),
            showSuggestionBar: value(.showSuggestionBar, defaults.showSuggestionBar),
            keyCornerRadius: value(.keyCornerRadius, defaults.keyCornerRadius),
            themePreset: value(.themePreset, defaults.themePreset),
            geminiEnabled: value(.geminiEnabled, defaults.geminiEnabled),
            geminiModelID: value(.geminiModelID, defaults.geminiModelID),
            groqEnabled: value(.groqEnabled, defaults.groqEnabled),
            groqModelID: value(.groqModelID, defaults.groqModelID),
            routingMode: value(.routingMode, defaults.routingMode),
            primaryProvider: value(.primaryProvider, defaults.primaryProvider),
            manualSelectedProvider: value(.manualSelectedProvider, defaults.manualSelectedProvider),
            enableSecondaryFallback: value(.enableSecondaryFallback, defaults.enableSecondaryFallback),
            requestTimeoutSeconds: value(.requestTimeoutSeconds, defaults.requestTimeoutSeconds),
            offlineModeOnly: value(.offlineModeOnly, defaults.offlineModeOnly),
            saveAIHistory: value(.saveAIHistory, defaults.saveAIHistory),
            maxHistoryCount: value(.maxHistoryCount, defaults.maxHistoryCount)
        )
        migrateRetiredModels()
    }

    /// Replaces model IDs that the provider has shut down with the current default,
    /// and clamps values that older builds could have stored out of range.
    public mutating func migrateRetiredModels() {
        let groqTrimmed = groqModelID.trimmingCharacters(in: .whitespacesAndNewlines)
        if AIModelCatalog.retiredGroqModelIDs.contains(groqTrimmed) {
            groqModelID = AIModelCatalog.defaultGroqModelID
        }
        if !enabledModes.contains(defaultMode), let first = enabledModes.first {
            defaultMode = first
        }
        requestTimeoutSeconds = min(max(requestTimeoutSeconds, 8), 60)
        keyCornerRadius = min(max(keyCornerRadius, 2), 16)
        maxHistoryCount = min(max(maxHistoryCount, 1), 500)
    }

    public func isProviderEnabled(_ provider: AIProviderType) -> Bool {
        switch provider {
        case .gemini: return geminiEnabled
        case .groq: return groqEnabled
        }
    }

    public func modelID(for provider: AIProviderType) -> String {
        switch provider {
        case .gemini:
            let trimmed = geminiModelID.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? AIModelCatalog.defaultGeminiModelID : trimmed
        case .groq:
            let trimmed = groqModelID.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? AIModelCatalog.defaultGroqModelID : trimmed
        }
    }
}

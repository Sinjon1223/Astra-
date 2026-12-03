import Foundation

/// Native URLSession client for the official Google Gemini REST API.
/// Endpoint: POST https://generativelanguage.googleapis.com/v1beta/models/{model}:generateContent
/// Authentication: x-goog-api-key header (key is never placed in URL query strings).
public final class GeminiAPIClient: AIProviderProtocol, @unchecked Sendable {
    public let providerType: AIProviderType = .gemini

    private let session: URLSession
    private let baseURL: String

    public init(
        session: URLSession = .shared,
        baseURL: String = "https://generativelanguage.googleapis.com/v1beta"
    ) {
        self.session = session
        self.baseURL = baseURL
    }

    public func generate(request: AIRequest, apiKey: String, timeoutSeconds: Double) async throws -> AIResponse {
        let thinking = GeminiThinkingConfig.recommended(for: request.modelID)
        do {
            return try await performGenerate(request: request, apiKey: apiKey, timeoutSeconds: timeoutSeconds, thinking: thinking)
        } catch AIError.serverError(.gemini, let statusCode, let message)
                    where statusCode == 400 && thinking != nil && message.lowercased().contains("thinking") {
            // The model rejected our thinking configuration: retry once with the API defaults.
            return try await performGenerate(request: request, apiKey: apiKey, timeoutSeconds: timeoutSeconds, thinking: nil)
        }
    }

    private func performGenerate(
        request: AIRequest,
        apiKey: String,
        timeoutSeconds: Double,
        thinking: GeminiThinkingConfig?
    ) async throws -> AIResponse {
        let trimmedKey = APIKeySanitizer.sanitize(apiKey)
        guard !trimmedKey.isEmpty else {
            throw AIError.missingAPIKey(.gemini)
        }

        let modelPath = request.modelID.hasPrefix("models/") ? String(request.modelID.dropFirst("models/".count)) : request.modelID
        var allowed = CharacterSet.urlPathAllowed
        allowed.remove(charactersIn: "/?#:")
        let encodedModel = modelPath.addingPercentEncoding(withAllowedCharacters: allowed) ?? modelPath
        guard let url = URL(string: "\(baseURL)/models/\(encodedModel):generateContent") else {
            throw AIError.unsupportedModel(.gemini, modelID: request.modelID)
        }

        var urlRequest = URLRequest(url: url, timeoutInterval: timeoutSeconds)
        urlRequest.httpMethod = "POST"
        urlRequest.setValue("application/json", forHTTPHeaderField: "Content-Type")
        urlRequest.setValue(trimmedKey, forHTTPHeaderField: "x-goog-api-key")

        let payload = GeminiGenerateRequest(
            systemInstruction: GeminiContent(role: nil, parts: [GeminiPart(text: request.systemPrompt, thought: nil)]),
            contents: [GeminiContent(role: "user", parts: [GeminiPart(text: request.userPrompt, thought: nil)])],
            generationConfig: GeminiGenerationConfig(
                temperature: request.temperature,
                maxOutputTokens: request.maxOutputTokens,
                thinkingConfig: thinking
            )
        )

        urlRequest.httpBody = try JSONEncoder().encode(payload)

        let startTime = Date()
        let (data, response): (Data, URLResponse)
        do {
            (data, response) = try await session.data(for: urlRequest)
        } catch let urlError as URLError {
            if urlError.code == .timedOut {
                throw AIError.timeout(.gemini)
            }
            if urlError.code == .notConnectedToInternet || urlError.code == .networkConnectionLost || urlError.code == .dataNotAllowed {
                throw AIError.noInternetConnection
            }
            throw AIError.networkFailure(urlError.localizedDescription)
        } catch {
            throw AIError.networkFailure(error.localizedDescription)
        }

        guard let httpResponse = response as? HTTPURLResponse else {
            throw AIError.invalidResponse(.gemini, detail: "Non-HTTP response received.")
        }

        if !(200...299).contains(httpResponse.statusCode) {
            throw mapHTTPError(statusCode: httpResponse.statusCode, data: data, modelID: request.modelID)
        }

        let decoded: GeminiGenerateResponse
        do {
            decoded = try JSONDecoder().decode(GeminiGenerateResponse.self, from: data)
        } catch {
            throw AIError.invalidResponse(.gemini, detail: "Failed to parse JSON payload.")
        }

        if let blockReason = decoded.promptFeedback?.blockReason, decoded.candidates?.isEmpty ?? true {
            throw AIError.invalidResponse(.gemini, detail: "Request was blocked (\(blockReason)).")
        }

        let candidate = decoded.candidates?.first
        // Skip "thought" parts so hidden reasoning never leaks into the user's text.
        let rawText = candidate?.content?.parts?
            .filter { $0.thought != true }
            .compactMap(\.text)
            .joined() ?? ""
        let cleaned = PromptEngine.sanitizeModelOutput(rawText)

        guard !cleaned.isEmpty else {
            switch candidate?.finishReason {
            case "MAX_TOKENS":
                throw AIError.invalidResponse(.gemini, detail: "The model ran out of output tokens before answering. Try a shorter text.")
            case "SAFETY", "PROHIBITED_CONTENT", "BLOCKLIST", "SPII":
                throw AIError.invalidResponse(.gemini, detail: "Gemini blocked this text for safety reasons.")
            default:
                throw AIError.invalidResponse(.gemini, detail: "Model returned an empty completion.")
            }
        }

        let latencyMs = Int(Date().timeIntervalSince(startTime) * 1000)

        return AIResponse(
            outputText: cleaned,
            provider: .gemini,
            modelID: request.modelID,
            latencyMs: latencyMs,
            usedFallback: false
        )
    }

    public func testConnection(apiKey: String, modelID: String, timeoutSeconds: Double) async throws -> String {
        let pingRequest = AIRequest(
            inputText: "ok",
            action: .grammarCorrect,
            systemPrompt: "Reply with exactly: OK",
            userPrompt: "Health check",
            modelID: modelID,
            temperature: 0.0,
            // Thinking models spend part of the budget reasoning; 16 tokens returned an empty reply.
            maxOutputTokens: 256
        )
        let result = try await generate(request: pingRequest, apiKey: apiKey, timeoutSeconds: timeoutSeconds)
        return "Connected to \(result.modelID) (\(result.latencyMs) ms)"
    }

    private func mapHTTPError(statusCode: Int, data: Data, modelID: String) -> AIError {
        let parsed = try? JSONDecoder().decode(GeminiErrorEnvelope.self, from: data)
        let message = parsed?.error.message ?? HTTPURLResponse.localizedString(forStatusCode: statusCode)
        let lower = message.lowercased()

        switch statusCode {
        case 400:
            if lower.contains("api key") || lower.contains("api_key_invalid") || parsed?.error.status == "API_KEY_INVALID" {
                return .invalidAPIKey(.gemini)
            }
            if lower.contains("model") && (lower.contains("not found") || lower.contains("unsupported")) {
                return .unsupportedModel(.gemini, modelID: modelID)
            }
            return .serverError(.gemini, statusCode: statusCode, message: message)
        case 401:
            return .invalidAPIKey(.gemini)
        case 403:
            if lower.contains("api key") || lower.contains("permission") || lower.contains("unregistered callers") {
                return .invalidAPIKey(.gemini)
            }
            return .serverError(.gemini, statusCode: statusCode, message: message)
        case 404:
            return .unsupportedModel(.gemini, modelID: modelID)
        case 429:
            if lower.contains("billing") || lower.contains("exceeded your current quota") && lower.contains("plan") {
                return .quotaExhausted(.gemini)
            }
            return .rateLimited(.gemini, retryAfterSeconds: nil)
        default:
            return .serverError(.gemini, statusCode: statusCode, message: message)
        }
    }
}

// MARK: - Gemini Codable Wire Models

private struct GeminiGenerateRequest: Encodable {
    let systemInstruction: GeminiContent?
    let contents: [GeminiContent]
    let generationConfig: GeminiGenerationConfig

    enum CodingKeys: String, CodingKey {
        case systemInstruction = "system_instruction"
        case contents
        case generationConfig
    }
}

private struct GeminiContent: Codable {
    let role: String?
    let parts: [GeminiPart]?
}

private struct GeminiPart: Codable {
    let text: String?
    let thought: Bool?
}

private struct GeminiGenerationConfig: Encodable {
    let temperature: Double
    let maxOutputTokens: Int
    let thinkingConfig: GeminiThinkingConfig?
}

/// Keeps Gemini "thinking" from consuming the whole output budget of short keyboard rewrites.
struct GeminiThinkingConfig: Encodable, Equatable {
    let thinkingBudget: Int?
    let thinkingLevel: String?

    static func recommended(for modelID: String) -> GeminiThinkingConfig? {
        let id = modelID.lowercased()
        if id.contains("gemini-2.5") {
            // 2.5 Flash / Flash-Lite accept 0 (off); 2.5 Pro requires thinking, so leave it alone.
            return id.contains("flash") ? GeminiThinkingConfig(thinkingBudget: 0, thinkingLevel: nil) : nil
        }
        // Gemini 3 and later use `thinkingLevel`; "low" keeps keyboard rewrites fast.
        // (If a model rejects it, `generate` retries once without a thinking config.)
        if let range = id.range(of: "gemini-"),
           let major = Int(id[range.upperBound...].prefix(while: { $0.isNumber })),
           major >= 3 {
            return GeminiThinkingConfig(thinkingBudget: nil, thinkingLevel: "low")
        }
        return nil
    }
}

private struct GeminiGenerateResponse: Decodable {
    let candidates: [GeminiCandidate]?
    let promptFeedback: GeminiPromptFeedback?
}

private struct GeminiCandidate: Decodable {
    let content: GeminiContent?
    let finishReason: String?
}

private struct GeminiPromptFeedback: Decodable {
    let blockReason: String?
}

private struct GeminiErrorEnvelope: Decodable {
    let error: GeminiErrorDetail
}

private struct GeminiErrorDetail: Decodable {
    let code: Int?
    let message: String?
    let status: String?
}

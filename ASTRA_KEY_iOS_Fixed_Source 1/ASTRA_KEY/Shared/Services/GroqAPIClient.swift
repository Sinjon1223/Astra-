import Foundation

/// Native URLSession client for the official Groq OpenAI-compatible Chat Completions API.
/// Endpoint: POST https://api.groq.com/openai/v1/chat/completions
/// Authentication: Authorization: Bearer <GROQ_API_KEY>
public final class GroqAPIClient: AIProviderProtocol, @unchecked Sendable {
    public let providerType: AIProviderType = .groq

    private let session: URLSession
    private let baseURL: String

    public init(
        session: URLSession = .shared,
        baseURL: String = "https://api.groq.com/openai/v1"
    ) {
        self.session = session
        self.baseURL = baseURL
    }

    public func generate(request: AIRequest, apiKey: String, timeoutSeconds: Double) async throws -> AIResponse {
        let trimmedKey = APIKeySanitizer.sanitize(apiKey)
        guard !trimmedKey.isEmpty else {
            throw AIError.missingAPIKey(.groq)
        }

        guard let url = URL(string: "\(baseURL)/chat/completions") else {
            throw AIError.invalidResponse(.groq, detail: "Invalid endpoint URL.")
        }

        var urlRequest = URLRequest(url: url, timeoutInterval: timeoutSeconds)
        urlRequest.httpMethod = "POST"
        urlRequest.setValue("application/json", forHTTPHeaderField: "Content-Type")
        urlRequest.setValue("application/json", forHTTPHeaderField: "Accept")
        urlRequest.setValue("Bearer \(trimmedKey)", forHTTPHeaderField: "Authorization")

        let payload = GroqChatRequest.make(for: request)
        urlRequest.httpBody = try JSONEncoder().encode(payload)

        let startTime = Date()
        let (data, response): (Data, URLResponse)
        do {
            (data, response) = try await session.data(for: urlRequest)
        } catch let urlError as URLError {
            if urlError.code == .timedOut {
                throw AIError.timeout(.groq)
            }
            if urlError.code == .notConnectedToInternet || urlError.code == .networkConnectionLost || urlError.code == .dataNotAllowed {
                throw AIError.noInternetConnection
            }
            throw AIError.networkFailure(urlError.localizedDescription)
        } catch {
            throw AIError.networkFailure(error.localizedDescription)
        }

        guard let httpResponse = response as? HTTPURLResponse else {
            throw AIError.invalidResponse(.groq, detail: "Non-HTTP response received.")
        }

        if !(200...299).contains(httpResponse.statusCode) {
            let retryAfter = httpResponse.value(forHTTPHeaderField: "Retry-After")
                .flatMap { Double($0.trimmingCharacters(in: .whitespaces)) }
                .map { Int($0.rounded(.up)) }
            throw mapHTTPError(statusCode: httpResponse.statusCode, data: data, modelID: request.modelID, retryAfter: retryAfter)
        }

        let decoded: GroqChatResponse
        do {
            decoded = try JSONDecoder().decode(GroqChatResponse.self, from: data)
        } catch {
            throw AIError.invalidResponse(.groq, detail: "Failed to parse JSON response.")
        }

        let choice = decoded.choices?.first
        let rawText = choice?.message?.content ?? ""
        let cleaned = PromptEngine.sanitizeModelOutput(rawText)
        guard !cleaned.isEmpty else {
            if choice?.finishReason == "length" {
                throw AIError.invalidResponse(.groq, detail: "The model ran out of output tokens before answering. Try a shorter text or a non-reasoning model.")
            }
            throw AIError.invalidResponse(.groq, detail: "Model returned an empty completion.")
        }

        let latencyMs = Int(Date().timeIntervalSince(startTime) * 1000)

        return AIResponse(
            outputText: cleaned,
            provider: .groq,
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
            // Reasoning models spend part of the budget thinking; 16 tokens returned an empty reply.
            maxOutputTokens: 256
        )
        let result = try await generate(request: pingRequest, apiKey: apiKey, timeoutSeconds: timeoutSeconds)
        return "Connected to \(result.modelID) (\(result.latencyMs) ms)"
    }

    private func mapHTTPError(statusCode: Int, data: Data, modelID: String, retryAfter: Int?) -> AIError {
        let parsed = try? JSONDecoder().decode(GroqErrorEnvelope.self, from: data)
        let message = parsed?.error.message ?? HTTPURLResponse.localizedString(forStatusCode: statusCode)
        let code = parsed?.error.code?.lowercased() ?? ""
        let lower = message.lowercased()

        let modelProblem = code.contains("model_not_found")
            || code.contains("model_decommissioned")
            || code.contains("model_terms_required")
            || (lower.contains("model") && (lower.contains("does not exist")
                || lower.contains("not found")
                || lower.contains("decommissioned")
                || lower.contains("deprecated")
                || lower.contains("no longer supported")
                || lower.contains("do not have access")))

        switch statusCode {
        case 401:
            return .invalidAPIKey(.groq)
        case 403:
            if modelProblem {
                return .unsupportedModel(.groq, modelID: modelID)
            }
            if code.contains("invalid_api_key") || lower.contains("api key") {
                return .invalidAPIKey(.groq)
            }
            return .serverError(.groq, statusCode: statusCode, message: message)
        case 404:
            return .unsupportedModel(.groq, modelID: modelID)
        case 400, 422:
            if code.contains("invalid_api_key") {
                return .invalidAPIKey(.groq)
            }
            if modelProblem {
                return .unsupportedModel(.groq, modelID: modelID)
            }
            return .serverError(.groq, statusCode: statusCode, message: message)
        case 429:
            if lower.contains("quota") || lower.contains("credits") || lower.contains("billing") {
                return .quotaExhausted(.groq)
            }
            return .rateLimited(.groq, retryAfterSeconds: retryAfter)
        case 498:
            // Groq "flex tier capacity exceeded".
            return .rateLimited(.groq, retryAfterSeconds: retryAfter)
        default:
            return .serverError(.groq, statusCode: statusCode, message: message)
        }
    }
}

// MARK: - Groq Codable Wire Models

struct GroqChatRequest: Encodable {
    let model: String
    let messages: [GroqMessage]
    let temperature: Double
    let maxCompletionTokens: Int
    /// GPT-OSS models: "low" | "medium" | "high".
    let reasoningEffort: String?
    /// GPT-OSS models: false keeps the hidden reasoning out of the response.
    let includeReasoning: Bool?
    /// Other reasoning models (e.g. Qwen): "hidden" strips <think> output.
    let reasoningFormat: String?

    enum CodingKeys: String, CodingKey {
        case model
        case messages
        case temperature
        case maxCompletionTokens = "max_completion_tokens"
        case reasoningEffort = "reasoning_effort"
        case includeReasoning = "include_reasoning"
        case reasoningFormat = "reasoning_format"
    }

    static func make(for request: AIRequest) -> GroqChatRequest {
        let model = request.modelID.lowercased()
        let isGPTOSS = model.contains("gpt-oss")
        let isQwen = model.contains("qwen")
        return GroqChatRequest(
            model: request.modelID,
            messages: [
                GroqMessage(role: "system", content: request.systemPrompt),
                GroqMessage(role: "user", content: request.userPrompt)
            ],
            temperature: request.temperature,
            maxCompletionTokens: request.maxOutputTokens,
            reasoningEffort: isGPTOSS ? "low" : nil,
            includeReasoning: isGPTOSS ? false : nil,
            reasoningFormat: isQwen ? "hidden" : nil
        )
    }
}

struct GroqMessage: Codable {
    let role: String
    let content: String?
}

private struct GroqChatResponse: Decodable {
    let choices: [GroqChoice]?
}

private struct GroqChoice: Decodable {
    let message: GroqMessage?
    let finishReason: String?

    enum CodingKeys: String, CodingKey {
        case message
        case finishReason = "finish_reason"
    }
}

private struct GroqErrorEnvelope: Decodable {
    let error: GroqErrorDetail
}

private struct GroqErrorDetail: Decodable {
    let message: String?
    let type: String?
    let code: String?
}

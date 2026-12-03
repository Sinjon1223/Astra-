import XCTest
@testable import ASTRA_KEY

final class AIProviderClientTests: XCTestCase {
    override func tearDown() {
        MockURLProtocol.requestHandler = nil
        super.tearDown()
    }

    func testGeminiClientSuccessParsesCandidateAndSendsHeader() async throws {
        let session = MockURLProtocol.makeMockSession()
        let client = GeminiAPIClient(session: session)

        MockURLProtocol.requestHandler = { request in
            XCTAssertEqual(request.value(forHTTPHeaderField: "x-goog-api-key"), "test-gemini-key")
            XCTAssertTrue(request.url?.absoluteString.contains("gemini-3.5-flash-lite:generateContent") == true)
            let json = """
            {"candidates":[{"content":{"parts":[{"text":"Lowkey not going out today, too tired."}]}}]}
            """
            let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            return (response, Data(json.utf8))
        }

        let req = PromptEngine().createRequest(
            inputText: "I am too tired to go out today.",
            action: .tiktokSlang,
            modelID: "gemini-3.5-flash-lite"
        )
        let result = try await client.generate(request: req, apiKey: "test-gemini-key", timeoutSeconds: 10)
        XCTAssertEqual(result.provider, .gemini)
        XCTAssertEqual(result.outputText, "Lowkey not going out today, too tired.")
    }

    func testGeminiClientMapsInvalidAPIKeyError() async {
        let session = MockURLProtocol.makeMockSession()
        let client = GeminiAPIClient(session: session)

        MockURLProtocol.requestHandler = { request in
            let json = """
            {"error":{"code":400,"message":"API key not valid. Please pass a valid API key.","status":"INVALID_ARGUMENT"}}
            """
            let response = HTTPURLResponse(url: request.url!, statusCode: 400, httpVersion: nil, headerFields: nil)!
            return (response, Data(json.utf8))
        }

        let req = PromptEngine().createRequest(inputText: "hi", action: .grammarCorrect, modelID: "gemini-3.5-flash-lite")
        do {
            _ = try await client.generate(request: req, apiKey: "bad-key", timeoutSeconds: 10)
            XCTFail("Expected invalidAPIKey error")
        } catch let error as AIError {
            XCTAssertEqual(error, .invalidAPIKey(.gemini))
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    func testGroqClientSuccessParsesCompletionAndSendsBearerToken() async throws {
        let session = MockURLProtocol.makeMockSession()
        let client = GroqAPIClient(session: session)

        MockURLProtocol.requestHandler = { request in
            XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer test-groq-key")
            XCTAssertEqual(request.url?.absoluteString, "https://api.groq.com/openai/v1/chat/completions")
            let json = """
            {"choices":[{"message":{"role":"assistant","content":"আজকে আমার অনেক ক্লান্ত লাগছে, বাইরে যেতে ইচ্ছা করছে না।"}}]}
            """
            let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            return (response, Data(json.utf8))
        }

        let req = PromptEngine().createRequest(
            inputText: "Ami ajke onek tired, baire jete iccha kortese na.",
            action: .banglishToBengali,
            modelID: "llama-3.1-8b-instant"
        )
        let result = try await client.generate(request: req, apiKey: "test-groq-key", timeoutSeconds: 10)
        XCTAssertEqual(result.provider, .groq)
        XCTAssertEqual(result.outputText, "আজকে আমার অনেক ক্লান্ত লাগছে, বাইরে যেতে ইচ্ছা করছে না।")
    }

    func testGroqClientMapsRateLimit429WithRetryAfter() async {
        let session = MockURLProtocol.makeMockSession()
        let client = GroqAPIClient(session: session)

        MockURLProtocol.requestHandler = { request in
            let json = """
            {"error":{"message":"Rate limit reached","type":"rate_limit_error"}}
            """
            let response = HTTPURLResponse(
                url: request.url!,
                statusCode: 429,
                httpVersion: nil,
                headerFields: ["Retry-After": "12"]
            )!
            return (response, Data(json.utf8))
        }

        let req = PromptEngine().createRequest(inputText: "test", action: .grammarCorrect, modelID: "llama-3.1-8b-instant")
        do {
            _ = try await client.generate(request: req, apiKey: "gsk_test", timeoutSeconds: 10)
            XCTFail("Expected rateLimited error")
        } catch let error as AIError {
            XCTAssertEqual(error, .rateLimited(.groq, retryAfterSeconds: 12))
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    func testOrchestratorFallsBackFromPrimaryToSecondaryOnFailure() async throws {
        let keychain = InMemoryKeychainStore()
        try keychain.saveAPIKey("gemini-key", for: .gemini)
        try keychain.saveAPIKey("groq-key", for: .groq)

        let failingGemini = StubAIProvider(providerType: .gemini, result: .failure(AIError.rateLimited(.gemini, retryAfterSeconds: 30)))
        let succeedingGroq = StubAIProvider(
            providerType: .groq,
            result: .success(AIResponse(outputText: "Fixed sentence.", provider: .groq, modelID: "llama-3.1-8b-instant", latencyMs: 110))
        )

        let suite = UserDefaults(suiteName: "com.astrakey.tests.fallback")!
        let storage = AppGroupStorage(userDefaults: suite)
        let orchestrator = AIOrchestrator(
            geminiClient: failingGemini,
            groqClient: succeedingGroq,
            keychain: keychain,
            storage: storage
        )

        var settings = AppSettings()
        settings.routingMode = .primaryWithFallback
        settings.primaryProvider = .gemini
        settings.enableSecondaryFallback = true

        let response = try await orchestrator.process(text: "fix this", action: .grammarCorrect, settings: settings)
        XCTAssertEqual(response.provider, .groq)
        XCTAssertTrue(response.usedFallback)
        XCTAssertEqual(failingGemini.callCount, 1)
        XCTAssertEqual(succeedingGroq.callCount, 1)
    }
}

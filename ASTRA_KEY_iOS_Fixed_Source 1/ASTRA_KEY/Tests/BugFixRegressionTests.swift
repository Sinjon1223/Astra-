import XCTest
import UIKit
@testable import ASTRA_KEY

/// Regression tests for the fixes in this release: API key handling, Groq request format,
/// model recovery, Banglish transliteration / offline fallback, Bangla -> English,
/// Bengali-safe text replacement, settings migration and the emoji catalog.
final class BugFixRegressionTests: XCTestCase {
    override func tearDown() {
        MockURLProtocol.requestHandler = nil
        super.tearDown()
    }

    // MARK: - API keys

    func testAPIKeySanitizerRemovesPasteArtifacts() {
        XCTAssertEqual(APIKeySanitizer.sanitize("  gsk_abc123\n"), "gsk_abc123")
        XCTAssertEqual(APIKeySanitizer.sanitize("\u{200B}gsk_abc\u{FEFF}123\u{00A0}"), "gsk_abc123")
        XCTAssertEqual(APIKeySanitizer.sanitize("\"gsk_abc123\""), "gsk_abc123")
        XCTAssertEqual(APIKeySanitizer.sanitize("Bearer gsk_abc123"), "gsk_abc123")
        XCTAssertEqual(APIKeySanitizer.sanitize("GROQ_API_KEY=gsk_abc123"), "gsk_abc123")
        XCTAssertEqual(APIKeySanitizer.sanitize("   "), "")
    }

    func testAPIKeyFormatWarnings() {
        XCTAssertNil(APIKeySanitizer.formatWarning(for: "gsk_abc123", provider: .groq))
        XCTAssertNotNil(APIKeySanitizer.formatWarning(for: "AIzaSyabc", provider: .groq))
        XCTAssertNil(APIKeySanitizer.formatWarning(for: "", provider: .groq))
    }

    func testProtectedFileStoreRoundTrip() throws {
        let store = ProtectedSecretFileStore()
        let account = "test-\(UUID().uuidString)"
        XCTAssertTrue(store.write(Data("gsk_secret".utf8), account: account, requireAppGroup: false))
        XCTAssertEqual(store.read(account: account).flatMap { String(data: $0, encoding: .utf8) }, "gsk_secret")
        store.delete(account: account)
        XCTAssertNil(store.read(account: account))
    }

    // MARK: - Groq

    func testGroqRequestUsesCurrentReasoningParameters() throws {
        let request = PromptEngine().createRequest(inputText: "hi", action: .grammarCorrect, modelID: "openai/gpt-oss-120b")
        let body = try JSONSerialization.jsonObject(with: JSONEncoder().encode(GroqChatRequest.make(for: request))) as? [String: Any]

        XCTAssertEqual(body?["model"] as? String, "openai/gpt-oss-120b")
        XCTAssertNotNil(body?["max_completion_tokens"])
        XCTAssertEqual(body?["reasoning_effort"] as? String, "low")
        XCTAssertEqual(body?["include_reasoning"] as? Bool, false)
        XCTAssertNil(body?["reasoning_format"], "gpt-oss rejects reasoning_format")
        XCTAssertNil(body?["max_tokens"])
    }

    func testGroqClientHandlesNullContentAsInvalidResponse() async {
        let client = GroqAPIClient(session: MockURLProtocol.makeMockSession())
        MockURLProtocol.requestHandler = { request in
            let json = #"{"choices":[{"message":{"role":"assistant","content":null},"finish_reason":"length"}]}"#
            return (HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!, Data(json.utf8))
        }
        let req = PromptEngine().createRequest(inputText: "hi", action: .grammarCorrect, modelID: "openai/gpt-oss-120b")
        do {
            _ = try await client.generate(request: req, apiKey: "gsk_test", timeoutSeconds: 5)
            XCTFail("Expected an error for an empty completion")
        } catch let error as AIError {
            if case .invalidResponse(.groq, _) = error {} else { XCTFail("Unexpected error: \(error)") }
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    func testGroqClientSendsSanitizedKey() async throws {
        let client = GroqAPIClient(session: MockURLProtocol.makeMockSession())
        MockURLProtocol.requestHandler = { request in
            XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer gsk_test")
            let json = #"{"choices":[{"message":{"role":"assistant","content":"OK"}}]}"#
            return (HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!, Data(json.utf8))
        }
        let req = PromptEngine().createRequest(inputText: "hi", action: .grammarCorrect, modelID: "openai/gpt-oss-20b")
        let result = try await client.generate(request: req, apiKey: " gsk_test\u{200B}\n", timeoutSeconds: 5)
        XCTAssertEqual(result.outputText, "OK")
    }

    func testOrchestratorRecoversFromRetiredModel() async throws {
        let keychain = InMemoryKeychainStore()
        try keychain.saveAPIKey("gsk_test", for: .groq)
        let groq = ModelAwareProvider(providerType: .groq, unsupportedModel: "llama-3.1-8b-instant")
        let suite = UserDefaults(suiteName: "com.astrakey.tests.recovery.\(UUID().uuidString)")!
        let orchestrator = AIOrchestrator(
            geminiClient: ModelAwareProvider(providerType: .gemini, unsupportedModel: nil),
            groqClient: groq,
            keychain: keychain,
            storage: AppGroupStorage(userDefaults: suite)
        )

        var settings = AppSettings()
        settings.routingMode = .groqOnly
        settings.groqModelID = "llama-3.1-8b-instant"

        let response = try await orchestrator.process(text: "fix this", action: .grammarCorrect, settings: settings)
        XCTAssertEqual(response.modelID, AIModelCatalog.defaultGroqModelID)
        XCTAssertEqual(groq.requestedModels, ["llama-3.1-8b-instant", AIModelCatalog.defaultGroqModelID])
    }

    // MARK: - Settings

    func testSettingsDecodeToleratesMissingKeysAndMigratesRetiredModels() throws {
        let json = #"{"groqModelID":"llama-3.3-70b-versatile","requestTimeoutSeconds":2,"enabledModes":["banglish","english","unknown","english"]}"#
        let settings = try JSONDecoder().decode(AppSettings.self, from: Data(json.utf8))

        XCTAssertEqual(settings.groqModelID, AIModelCatalog.defaultGroqModelID)
        XCTAssertGreaterThanOrEqual(settings.requestTimeoutSeconds, 8)
        XCTAssertEqual(Set(settings.enabledModes), [.english, .banglish])
        XCTAssertTrue(settings.enabledModes.contains(settings.defaultMode))
    }

    // MARK: - Banglish

    func testBanglishTransliteratorProducesStandardSpelling() {
        let t = BanglishTransliterator()
        XCTAssertEqual(t.transliterate("Ami ajke onek tired, baire jete iccha kortese na."),
                       "আমি আজকে অনেক টায়ার্ড, বাইরে যেতে ইচ্ছা করছে না।")
        XCTAssertEqual(t.transliterate("kemon acho?"), "কেমন আছো?")
        XCTAssertEqual(t.transliterate("dhonnobad bhai"), "ধন্যবাদ ভাই")
        XCTAssertEqual(t.transliterate("ami 5 minit pore ashchi."), "আমি ৫ মিনিট পরে আসছি।")
        XCTAssertEqual(t.transliterate("ami tomake bhalobashi 😊"), "আমি তোমাকে ভালোবাসি 😊")
        XCTAssertEqual(t.transliterate("আমি ভালো আছি।"), "আমি ভালো আছি।", "Bengali script passes through unchanged")
    }

    func testBanglishFallsBackOnDeviceWithoutAPIKey() async throws {
        let suite = UserDefaults(suiteName: "com.astrakey.tests.offline.\(UUID().uuidString)")!
        let orchestrator = AIOrchestrator(
            geminiClient: ModelAwareProvider(providerType: .gemini, unsupportedModel: nil),
            groqClient: ModelAwareProvider(providerType: .groq, unsupportedModel: nil),
            keychain: InMemoryKeychainStore(),
            storage: AppGroupStorage(userDefaults: suite)
        )

        let response = try await orchestrator.process(text: "kemon acho", action: .banglishToBengali, settings: AppSettings())
        XCTAssertTrue(response.isOfflineResult)
        XCTAssertEqual(response.outputText, "কেমন আছো")
        XCTAssertNotNil(response.note)

        // Other actions still report the real problem instead of inventing output.
        do {
            _ = try await orchestrator.process(text: "hello", action: .grammarCorrect, settings: AppSettings())
            XCTFail("Expected missing key error")
        } catch let error as AIError {
            if case .missingAPIKey = error {} else { XCTFail("Unexpected error: \(error)") }
        }
    }

    func testBanglishPromptIsFaithfulTransliteration() {
        let prompts = PromptEngine().buildPrompts(
            for: .banglishToBengali,
            inputText: "Ami ajke onek tired",
            preserveEnglishWordsInBanglish: true
        )
        XCTAssertTrue(prompts.system.contains("Transliterate faithfully"))
        XCTAssertTrue(prompts.system.contains("আমি আজকে অনেক টায়ার্ড"))
        XCTAssertEqual(prompts.user, "Ami ajke onek tired")
    }

    @MainActor
    func testEditingBanglishBufferDiscardsStalePreview() {
        let proxy = MockTextDocumentProxy()
        let vm = KeyboardViewModel(proxy: proxy, hasFullAccess: true)
        vm.selectMode(.banglish)
        vm.shiftState = .lowercase
        "ami".forEach { vm.insertCharacter(String($0)) }
        XCTAssertEqual(vm.banglishPhoneticPreview, "আমি")
        vm.insertEmoji("👍")
        XCTAssertEqual(vm.banglishBuffer, "ami👍")
        XCTAssertEqual(proxy.buffer, "")
    }

    // MARK: - Bangla -> English

    func testBengaliToEnglishActionExistsWithEnglishOnlyPrompt() {
        XCTAssertTrue(AIAction.allCases.contains(.bengaliToEnglish))
        XCTAssertEqual(AIAction.bengaliToEnglish.mode, .bangla)
        let prompts = PromptEngine().buildPrompts(for: .bengaliToEnglish, inputText: "আমি ভালো আছি")
        XCTAssertTrue(prompts.system.contains("English"))
        XCTAssertTrue(prompts.system.contains("Output ONLY"))
        XCTAssertEqual(prompts.user, "আমি ভালো আছি")
    }

    // MARK: - Text replacement

    func testReplacementRemovesBengaliTextWhenHostDeletesScalars() {
        let proxy = ScalarDeletingProxy(initialText: "Hello\nআমি ভালো আছি")
        let target = DocumentTextManipulator.extractTargetText(from: proxy)
        XCTAssertEqual(target?.text, "আমি ভালো আছি")

        DocumentTextManipulator.applyReplacement("I am fine.", target: target, to: proxy)
        XCTAssertEqual(proxy.buffer, "Hello\nI am fine.")
    }

    func testReplacementOfWholeBengaliDocument() {
        let proxy = ScalarDeletingProxy(initialText: "কেমন আছো")
        let target = DocumentTextManipulator.extractTargetText(from: proxy)
        DocumentTextManipulator.applyReplacement("How are you?", target: target, to: proxy)
        XCTAssertEqual(proxy.buffer, "How are you?")
    }

    func testReplacementStillWorksWhenHostDeletesGraphemes() {
        let proxy = MockTextDocumentProxy(initialText: "Hi\nআমি ভালো আছি")
        let target = DocumentTextManipulator.extractTargetText(from: proxy)
        DocumentTextManipulator.applyReplacement("I am fine.", target: target, to: proxy)
        XCTAssertEqual(proxy.buffer, "Hi\nI am fine.")
    }

    // MARK: - Emoji

    func testEmojiCatalogIsCompleteAndUnique() {
        let all = EmojiCatalog.categories.flatMap(\.emojis)
        XCTAssertGreaterThan(all.count, 1500)
        for category in EmojiCatalog.categories {
            XCTAssertEqual(category.emojis.count, Set(category.emojis).count, "Duplicate emoji in \(category.id)")
            XCTAssertFalse(category.emojis.isEmpty, "Empty category \(category.id)")
        }
        XCTAssertEqual(Set(EmojiCatalog.categories.map(\.id)).count, EmojiCatalog.categories.count)
        XCTAssertTrue(all.contains("🇧🇩"))
        XCTAssertTrue(all.contains("❤️"))
        XCTAssertTrue(all.contains("🫠"))
        XCTAssertTrue(all.allSatisfy { $0.count == 1 }, "Every emoji must be a single grapheme")
    }

    func testEmojiRecentsKeepsMostRecentFirstWithoutDuplicates() {
        let suite = "com.astrakey.tests.emoji.\(UUID().uuidString)"
        let recents = EmojiRecents(defaults: UserDefaults(suiteName: suite)!)
        recents.record("😀")
        recents.record("🔥")
        recents.record("😀")
        XCTAssertEqual(recents.items, ["😀", "🔥"])
    }

    @MainActor
    func testEmojiInsertsIntoDocumentInEnglishAndBangla() {
        let proxy = MockTextDocumentProxy()
        let vm = KeyboardViewModel(proxy: proxy, hasFullAccess: true)
        vm.selectMode(.english)
        vm.insertEmoji("😂")
        vm.selectMode(.bangla)
        vm.setBanglaLayer(.emoji)
        XCTAssertEqual(vm.banglaLayer, .emoji)
        vm.insertEmoji("🇧🇩")
        XCTAssertEqual(proxy.buffer, "😂🇧🇩")
    }
}

// MARK: - Test doubles

/// Host app that deletes one Unicode scalar per `deleteBackward()` (what many apps do for Bengali).
final class ScalarDeletingProxy: TextDocumentProxyProtocol {
    var buffer: String
    var selectedText: String?
    var isSecureTextEntry: Bool = false
    var textContentType: UITextContentType? = nil
    var keyboardType: UIKeyboardType = .default
    var returnKeyType: UIReturnKeyType = .default

    init(initialText: String) {
        buffer = initialText
    }

    var documentContextBeforeInput: String? { buffer }
    var documentContextAfterInput: String? { nil }

    func insertText(_ text: String) {
        buffer.append(text)
    }

    func deleteBackward() {
        var scalars = buffer.unicodeScalars
        guard !scalars.isEmpty else { return }
        scalars.removeLast()
        buffer = String(scalars)
    }

    func adjustTextPosition(byCharacterOffset offset: Int) {}
}

/// Provider that rejects one model ID as unsupported and records which models were requested.
final class ModelAwareProvider: AIProviderProtocol, @unchecked Sendable {
    let providerType: AIProviderType
    private let unsupportedModel: String?
    private(set) var requestedModels: [String] = []

    init(providerType: AIProviderType, unsupportedModel: String?) {
        self.providerType = providerType
        self.unsupportedModel = unsupportedModel
    }

    func generate(request: AIRequest, apiKey: String, timeoutSeconds: Double) async throws -> AIResponse {
        requestedModels.append(request.modelID)
        if request.modelID == unsupportedModel {
            throw AIError.unsupportedModel(providerType, modelID: request.modelID)
        }
        return AIResponse(outputText: "Fixed.", provider: providerType, modelID: request.modelID, latencyMs: 10)
    }

    func testConnection(apiKey: String, modelID: String, timeoutSeconds: Double) async throws -> String {
        "OK"
    }
}

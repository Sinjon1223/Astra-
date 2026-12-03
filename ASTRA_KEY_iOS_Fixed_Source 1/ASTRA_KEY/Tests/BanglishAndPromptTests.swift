import XCTest
@testable import ASTRA_KEY

final class BanglishAndPromptTests: XCTestCase {
    private let promptEngine = PromptEngine()

    func testAllAIActionsProduceStrictPrompts() {
        for action in AIAction.allCases {
            let prompts = promptEngine.buildPrompts(for: action, inputText: "Test input")
            XCTAssertFalse(prompts.system.isEmpty)
            XCTAssertEqual(prompts.user, "Test input")
            XCTAssertTrue(prompts.system.contains("Output ONLY"))
        }
    }

    func testBanglishPromptIncludesContextualConversionInstructions() {
        let sample = "Ami ajke onek tired, baire jete iccha kortese na."
        let request = promptEngine.createRequest(
            inputText: sample,
            action: .banglishToBengali,
            modelID: AIModelCatalog.defaultGeminiModelID,
            preserveEnglishWordsInBanglish: true
        )

        XCTAssertEqual(request.action, .banglishToBengali)
        XCTAssertEqual(request.userPrompt, sample)
        XCTAssertTrue(request.systemPrompt.contains("contextual"))
        // Faithful transliteration (same words), not a paraphrase like "আজকে আমার অনেক ক্লান্ত লাগছে".
        XCTAssertTrue(request.systemPrompt.contains("আমি আজকে অনেক টায়ার্ড"))
    }

    func testSanitizeModelOutputRemovesCodeFencesAndQuotes() {
        XCTAssertEqual(PromptEngine.sanitizeModelOutput("\"Hello there\""), "Hello there")
        XCTAssertEqual(PromptEngine.sanitizeModelOutput("```\nবাংলা টেক্সট\n```"), "বাংলা টেক্সট")
    }

    @MainActor
    func testBanglishBufferTypingAndClear() {
        let proxy = MockTextDocumentProxy()
        let vm = KeyboardViewModel(proxy: proxy, hasFullAccess: true)
        vm.selectMode(.banglish)
        vm.shiftState = .lowercase

        vm.insertCharacter("a")
        vm.insertCharacter("m")
        vm.insertCharacter("i")
        vm.insertSpace()
        vm.insertCharacter("b")
        vm.insertCharacter("a")
        vm.insertCharacter("l")
        vm.handleBackspace()

        XCTAssertEqual(vm.banglishBuffer, "ami ba")
        XCTAssertEqual(proxy.buffer, "", "Banglish mode stages text before AI confirmation.")

        vm.clearBanglishBuffer()
        XCTAssertEqual(vm.banglishBuffer, "")
    }
}

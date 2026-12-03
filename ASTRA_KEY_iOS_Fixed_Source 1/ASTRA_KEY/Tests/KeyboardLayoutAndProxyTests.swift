import XCTest
@testable import ASTRA_KEY

final class KeyboardLayoutAndProxyTests: XCTestCase {
    func testDocumentTextManipulatorExtractsAndReplacesActiveLine() {
        let proxy = MockTextDocumentProxy(initialText: "First paragraph\nSecond line draft")
        let target = DocumentTextManipulator.extractTargetText(from: proxy)

        XCTAssertEqual(target?.text, "Second line draft")
        XCTAssertEqual(target?.isSelection, false)

        DocumentTextManipulator.applyReplacement("Second line polished.", target: target, to: proxy)
        XCTAssertEqual(proxy.buffer, "First paragraph\nSecond line polished.")
    }

    func testDocumentTextManipulatorPrioritizesSelectedText() {
        let proxy = MockTextDocumentProxy(initialText: "Hello bad world")
        proxy.selectedText = "bad"
        let target = DocumentTextManipulator.extractTargetText(from: proxy)

        XCTAssertEqual(target?.text, "bad")
        XCTAssertEqual(target?.isSelection, true)

        DocumentTextManipulator.applyReplacement("great", target: target, to: proxy)
        XCTAssertEqual(proxy.buffer, "Hello great world")
    }

    @MainActor
    func testKeyboardDeletionAndModeCycling() {
        let proxy = MockTextDocumentProxy()
        let vm = KeyboardViewModel(proxy: proxy, hasFullAccess: true)

        vm.selectMode(.english)
        vm.shiftState = .lowercase
        vm.insertCharacter("a")
        vm.insertCharacter("b")
        vm.handleBackspace()
        XCTAssertEqual(proxy.buffer, "a")

        XCTAssertEqual(KeyboardMode.english.nextMode, .bangla)
        XCTAssertEqual(KeyboardMode.bangla.nextMode, .banglish)
        XCTAssertEqual(KeyboardMode.banglish.nextMode, .english)
    }
}

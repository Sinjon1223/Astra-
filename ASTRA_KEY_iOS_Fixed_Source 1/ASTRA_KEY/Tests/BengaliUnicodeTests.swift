import XCTest
@testable import ASTRA_KEY

final class BengaliUnicodeTests: XCTestCase {
    private let engine = BengaliUnicodeEngine()

    func testBengaliConjunctComposition() {
        let ksha = engine.composeConjunct("ক", "ষ")
        XCTAssertEqual(ksha, "ক্ষ")
        XCTAssertTrue(engine.containsBengali(ksha))

        let pra = engine.composeConjunct("প", "র")
        XCTAssertEqual(pra, "প্র")
    }

    func testKarApplicationAndScalarDeletion() {
        let base = "ক"
        let withKar = engine.applyKar("া", to: base)
        XCTAssertEqual(withKar, "কা")

        let afterScalarDelete = engine.deleteLastScalar(from: withKar)
        XCTAssertEqual(afterScalarDelete, "ক")
    }

    func testCommonConjunctsAndPhalasAreValidBengaliUnicode() {
        XCTAssertFalse(BengaliUnicodeEngine.commonConjuncts.isEmpty)
        XCTAssertFalse(BengaliUnicodeEngine.phalaPresets.isEmpty)
        for item in BengaliUnicodeEngine.commonConjuncts {
            XCTAssertTrue(engine.containsBengali(item.glyph))
        }
    }

    @MainActor
    func testBanglaTypingViaViewModel() {
        let proxy = MockTextDocumentProxy()
        let vm = KeyboardViewModel(proxy: proxy, hasFullAccess: true)
        vm.selectMode(.bangla)

        vm.insertCharacter("ব")
        vm.insertCharacter("া")
        vm.insertCharacter("ং")
        vm.insertCharacter("ল")
        vm.insertCharacter("া")

        XCTAssertEqual(proxy.buffer, "বাংলা")
    }
}

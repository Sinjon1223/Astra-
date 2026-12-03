import XCTest
import UIKit
@testable import ASTRA_KEY

final class OfflineAndSecurityTests: XCTestCase {
    func testSensitiveFieldGuardDetectsSecureAndOTPFields() {
        let proxy = MockTextDocumentProxy()
        XCTAssertFalse(SensitiveFieldGuard.isSensitive(proxy: proxy))

        proxy.isSecureTextEntry = true
        XCTAssertTrue(SensitiveFieldGuard.isSensitive(proxy: proxy))

        proxy.isSecureTextEntry = false
        proxy.textContentType = .oneTimeCode
        XCTAssertTrue(SensitiveFieldGuard.isSensitive(proxy: proxy))

        proxy.textContentType = .creditCardNumber
        XCTAssertTrue(SensitiveFieldGuard.isSensitive(proxy: proxy))
    }

    func testOrchestratorBlocksOfflineAndSecureFields() async {
        let keychain = InMemoryKeychainStore()
        try? keychain.saveAPIKey("k", for: .gemini)
        let stub = StubAIProvider(
            providerType: .gemini,
            result: .success(AIResponse(outputText: "ok", provider: .gemini, modelID: "gemini-3.5-flash-lite", latencyMs: 50))
        )
        let suite = UserDefaults(suiteName: "com.astrakey.tests.security")!
        let orchestrator = AIOrchestrator(geminiClient: stub, groqClient: stub, keychain: keychain, storage: AppGroupStorage(userDefaults: suite))

        var settings = AppSettings()
        settings.offlineModeOnly = true

        do {
            _ = try await orchestrator.process(text: "hello", action: .grammarCorrect, settings: settings)
            XCTFail("Should block when offlineModeOnly is enabled")
        } catch let error as AIError {
            XCTAssertEqual(error, .offlineModeEnabled)
        } catch {
            XCTFail("Unexpected error")
        }

        settings.offlineModeOnly = false
        do {
            _ = try await orchestrator.process(text: "secret123", action: .grammarCorrect, settings: settings, isSecureField: true)
            XCTFail("Should block secure field")
        } catch let error as AIError {
            XCTAssertEqual(error, .secureFieldBlocked)
        } catch {
            XCTFail("Unexpected error")
        }
    }

    func testAppGroupStoragePersistsSettingsAndHistoryAcrossInstances() {
        let suiteName = "com.astrakey.tests.appgroup.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        let writer = AppGroupStorage(userDefaults: defaults)
        let reader = AppGroupStorage(userDefaults: defaults)

        var settings = AppSettings()
        settings.themePreset = .oledMinimal
        settings.defaultMode = .banglish
        settings.saveAIHistory = true
        writer.saveSettings(settings)

        let loaded = reader.loadSettings()
        XCTAssertEqual(loaded.themePreset, .oledMinimal)
        XCTAssertEqual(loaded.defaultMode, .banglish)
        XCTAssertTrue(loaded.saveAIHistory)

        let item = AIHistoryItem(
            action: .banglishToBengali,
            provider: .gemini,
            modelID: "gemini-3.5-flash-lite",
            inputText: "Kemon acho",
            outputText: "কেমন আছো"
        )
        writer.appendHistoryItem(item, maxItems: 10)
        XCTAssertEqual(reader.loadHistory().count, 1)

        writer.clearHistory()
        XCTAssertTrue(reader.loadHistory().isEmpty)

        defaults.removePersistentDomain(forName: suiteName)
    }
}

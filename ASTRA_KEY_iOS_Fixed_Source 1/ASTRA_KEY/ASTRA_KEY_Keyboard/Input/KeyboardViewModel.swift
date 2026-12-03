import Foundation
import SwiftUI

public enum ShiftState: Equatable {
    case lowercase
    case shifted
    case capsLock
}

public enum EnglishLayer: Equatable {
    case letters
    case numbers
    case symbols
    case emoji
}

public enum BanglaLayer: Equatable {
    case primary
    case shifted
    case numbersSymbols
    case conjuncts
    case emoji
}

public enum AIExecutionState: Equatable {
    case idle
    case loading(AIAction)
    case preview(response: AIResponse, action: AIAction, originalText: String)
    case error(message: String, action: AIAction)
}

/// Core MVVM ViewModel driving the ASTRA KEY custom keyboard across English, Bangla, and Banglish modes.
@MainActor
public final class KeyboardViewModel: ObservableObject {
    @Published public var settings: AppSettings
    @Published public var activeMode: KeyboardMode
    @Published public var shiftState: ShiftState = .lowercase
    @Published public var englishLayer: EnglishLayer = .letters
    @Published public var banglaLayer: BanglaLayer = .primary
    @Published public var suggestions: [String] = []
    @Published public var aiState: AIExecutionState = .idle
    @Published public var editablePreviewText: String = ""
    @Published public var banglishBuffer: String = ""
    @Published public var isSecureField: Bool = false
    @Published public var hasFullAccess: Bool = true
    @Published public var needsInputModeSwitchKey: Bool = true

    private weak var proxy: TextDocumentProxyProtocol?
    private let orchestrator: AIOrchestrator
    private let storage: AppGroupStorage
    private let englishEngine = EnglishTextEngine()
    private let bengaliEngine = BengaliUnicodeEngine()
    private let transliterator = BanglishTransliterator.shared
    private let networkMonitor: NetworkMonitor
    private var lastShiftTapTime: Date = .distantPast
    private var lastSpaceTapTime: Date = .distantPast
    private var pendingTargetContext: DocumentTextManipulator.TargetContext?
    private var activeAITask: Task<Void, Never>?

    public var onAdvanceInputMode: (() -> Void)?

    public init(
        proxy: TextDocumentProxyProtocol? = nil,
        orchestrator: AIOrchestrator = AIOrchestrator(),
        storage: AppGroupStorage = .shared,
        networkMonitor: NetworkMonitor = .shared,
        hasFullAccess: Bool = true,
        needsInputModeSwitchKey: Bool = true
    ) {
        let loaded = storage.loadSettings()
        self.settings = loaded
        self.activeMode = loaded.defaultMode
        self.proxy = proxy
        self.orchestrator = orchestrator
        self.storage = storage
        self.networkMonitor = networkMonitor
        self.hasFullAccess = hasFullAccess
        self.needsInputModeSwitchKey = needsInputModeSwitchKey
        refreshContext()
    }

    public var palette: AstraThemePalette {
        AstraThemePalette.palette(for: settings.themePreset)
    }

    /// Live on-device Bengali rendering of the Banglish composer buffer.
    public var banglishPhoneticPreview: String {
        let trimmed = banglishBuffer.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        return transliterator.transliterate(trimmed, preserveEnglishWords: settings.preserveEnglishWordsInBanglish)
    }

    /// Whether an AI button can run right now. Banglish conversion always can (offline fallback).
    public func isActionAvailable(_ action: AIAction) -> Bool {
        action.supportsOfflineFallback || !settings.offlineModeOnly
    }

    public func prepareHaptics() {
        HapticEngine.shared.prepare(enabled: settings.hapticFeedbackEnabled)
    }

    public func attachProxy(_ proxy: TextDocumentProxyProtocol) {
        self.proxy = proxy
        refreshContext()
    }

    public func reloadSettings() {
        let loaded = storage.loadSettings()
        if loaded != settings {
            self.settings = loaded
        }
        if !loaded.enabledModes.contains(activeMode), let first = loaded.enabledModes.first {
            activeMode = first
        }
        updateSuggestions()
    }

    public func refreshContext() {
        guard let proxy else { return }
        let sensitive = SensitiveFieldGuard.isSensitive(proxy: proxy)
        if isSecureField != sensitive {
            isSecureField = sensitive
        }
        if isSecureField, case .preview = aiState {
            aiState = .idle
        }
        updateAutoCapitalization()
        updateSuggestions()
    }

    // MARK: - Mode Switching

    public func selectMode(_ mode: KeyboardMode) {
        guard activeMode != mode else { return }
        activeMode = mode
        englishLayer = .letters
        banglaLayer = .primary
        aiState = .idle
        HapticEngine.shared.modeSwitch(enabled: settings.hapticFeedbackEnabled)
        updateAutoCapitalization()
        updateSuggestions()
    }

    public func setEnglishLayer(_ layer: EnglishLayer) {
        guard englishLayer != layer else { return }
        HapticEngine.shared.specialKeyTap(enabled: settings.hapticFeedbackEnabled)
        englishLayer = layer
        if layer == .letters {
            updateAutoCapitalization()
        }
    }

    public func setBanglaLayer(_ layer: BanglaLayer, withHaptic: Bool = true) {
        guard banglaLayer != layer else { return }
        if withHaptic {
            HapticEngine.shared.specialKeyTap(enabled: settings.hapticFeedbackEnabled)
        }
        banglaLayer = layer
    }

    public func switchToNextKeyboard() {
        HapticEngine.shared.specialKeyTap(enabled: settings.hapticFeedbackEnabled)
        onAdvanceInputMode?()
    }

    public func toggleManualProvider() {
        settings.manualSelectedProvider = settings.manualSelectedProvider.alternate
        storage.saveSettings(settings)
        HapticEngine.shared.modeSwitch(enabled: settings.hapticFeedbackEnabled)
    }

    // MARK: - Character Input & Editing

    public func insertCharacter(_ rawChar: String) {
        HapticEngine.shared.keyTap(enabled: settings.hapticFeedbackEnabled)

        if activeMode == .banglish {
            let output = applyShiftIfNeeded(rawChar)
            banglishBuffer.append(output)
            if shiftState == .shifted {
                shiftState = .lowercase
            }
            discardStaleBanglishResult()
            return
        }

        let output = (activeMode == .english) ? applyShiftIfNeeded(rawChar) : rawChar
        proxy?.insertText(output)

        if activeMode == .english && shiftState == .shifted {
            shiftState = .lowercase
        }
        updateSuggestions()
    }

    /// Inserts an emoji exactly as-is (no shift/case transforms) in every mode.
    public func insertEmoji(_ emoji: String) {
        HapticEngine.shared.keyTap(enabled: settings.hapticFeedbackEnabled)
        if activeMode == .banglish {
            banglishBuffer.append(emoji)
            discardStaleBanglishResult()
            return
        }
        proxy?.insertText(emoji)
        updateAutoCapitalization()
        updateSuggestions()
    }

    public func insertSpace() {
        HapticEngine.shared.keyTap(enabled: settings.hapticFeedbackEnabled)

        if activeMode == .banglish {
            banglishBuffer.append(" ")
            discardStaleBanglishResult()
            return
        }

        let now = Date()
        if activeMode == .english,
           settings.doubleSpacePeriodEnabled,
           now.timeIntervalSince(lastSpaceTapTime) < 0.35,
           englishEngine.shouldConvertDoubleSpaceToPeriod(contextBeforeInput: proxy?.documentContextBeforeInput) {
            proxy?.deleteBackward()
            proxy?.insertText(". ")
            lastSpaceTapTime = .distantPast
            updateAutoCapitalization()
            updateSuggestions()
            return
        }

        proxy?.insertText(" ")
        lastSpaceTapTime = now
        updateAutoCapitalization()
        updateSuggestions()
    }

    public func insertReturn() {
        HapticEngine.shared.specialKeyTap(enabled: settings.hapticFeedbackEnabled)

        if activeMode == .banglish {
            if !banglishBuffer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                triggerAIAction(.banglishToBengali)
            } else {
                proxy?.insertText("\n")
            }
            return
        }

        proxy?.insertText("\n")
        updateAutoCapitalization()
        updateSuggestions()
    }

    public func handleBackspace(isRepeat: Bool = false) {
        if isRepeat {
            HapticEngine.shared.repeatTick(enabled: settings.hapticFeedbackEnabled)
        } else {
            HapticEngine.shared.keyTap(enabled: settings.hapticFeedbackEnabled)
        }

        if activeMode == .banglish {
            if !banglishBuffer.isEmpty {
                banglishBuffer.removeLast()
                discardStaleBanglishResult()
            } else {
                proxy?.deleteBackward()
            }
            return
        }

        proxy?.deleteBackward()
        updateAutoCapitalization()
        updateSuggestions()
    }

    public func handleShiftTap() {
        HapticEngine.shared.specialKeyTap(enabled: settings.hapticFeedbackEnabled)
        let now = Date()
        switch shiftState {
        case .lowercase:
            shiftState = .shifted
        case .shifted:
            if now.timeIntervalSince(lastShiftTapTime) < 0.35 {
                shiftState = .capsLock
            } else {
                shiftState = .lowercase
            }
        case .capsLock:
            shiftState = .lowercase
        }
        lastShiftTapTime = now
    }

    public func applySuggestion(_ suggestion: String) {
        guard let proxy else { return }
        HapticEngine.shared.modeSwitch(enabled: settings.hapticFeedbackEnabled)
        let current = englishEngine.currentWord(in: proxy.documentContextBeforeInput)
        for _ in 0..<current.count {
            proxy.deleteBackward()
        }
        proxy.insertText(suggestion + " ")
        updateAutoCapitalization()
        updateSuggestions()
    }

    public func moveCursor(by offset: Int) {
        HapticEngine.shared.modeSwitch(enabled: settings.hapticFeedbackEnabled)
        proxy?.adjustTextPosition(byCharacterOffset: offset)
    }

    public func insertBanglaConjunct(_ conjunct: String) {
        HapticEngine.shared.keyTap(enabled: settings.hapticFeedbackEnabled)
        proxy?.insertText(conjunct)
    }

    public func clearBanglishBuffer() {
        HapticEngine.shared.specialKeyTap(enabled: settings.hapticFeedbackEnabled)
        banglishBuffer = ""
        discardStaleBanglishResult()
    }

    /// Editing the Banglish buffer invalidates a pending/previewed conversion of the *old* text;
    /// applying it would insert stale text and wipe what the user just typed.
    private func discardStaleBanglishResult() {
        switch aiState {
        case .idle:
            return
        case .loading(let action), .preview(_, let action, _), .error(_, let action):
            guard action == .banglishToBengali, pendingTargetContext == nil else { return }
            activeAITask?.cancel()
            activeAITask = nil
            editablePreviewText = ""
            aiState = .idle
        }
    }

    // MARK: - AI Actions (Always Preview & Confirm — Never Auto-Replace)

    public func triggerAIAction(_ action: AIAction) {
        activeAITask?.cancel()
        HapticEngine.shared.specialKeyTap(enabled: settings.hapticFeedbackEnabled)
        HapticEngine.shared.prepareNotification(enabled: settings.hapticFeedbackEnabled)

        // Pick up API keys / routing changed in the companion app since the keyboard appeared.
        reloadSettings()

        if isSecureField {
            aiState = .error(message: AIError.secureFieldBlocked.localizedDescription, action: action)
            HapticEngine.shared.aiError(enabled: settings.hapticFeedbackEnabled)
            return
        }

        let inputText: String
        if action == .banglishToBengali {
            let trimmedBuffer = banglishBuffer.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmedBuffer.isEmpty {
                inputText = trimmedBuffer
                pendingTargetContext = nil
            } else if let proxy, let extracted = DocumentTextManipulator.extractTargetText(from: proxy) {
                inputText = extracted.text
                pendingTargetContext = extracted
            } else {
                aiState = .error(message: "Type Banglish text first, then tap Convert to বাংলা.", action: action)
                HapticEngine.shared.aiError(enabled: settings.hapticFeedbackEnabled)
                return
            }
        } else {
            guard let proxy, let extracted = DocumentTextManipulator.extractTargetText(from: proxy) else {
                aiState = .error(message: AIError.emptyInput.localizedDescription, action: action)
                HapticEngine.shared.aiError(enabled: settings.hapticFeedbackEnabled)
                return
            }
            inputText = extracted.text
            pendingTargetContext = extracted
        }

        aiState = .loading(action)

        let currentSettings = settings
        let fullAccess = hasFullAccess
        let secureField = isSecureField
        let networkAvailable = networkMonitor.isConnected

        activeAITask = Task { [weak self] in
            guard let self else { return }
            do {
                let response = try await orchestrator.process(
                    text: inputText,
                    action: action,
                    settings: currentSettings,
                    isSecureField: secureField,
                    hasFullAccess: fullAccess,
                    isNetworkAvailable: networkAvailable
                )
                guard !Task.isCancelled else { return }
                self.editablePreviewText = response.outputText
                self.aiState = .preview(response: response, action: action, originalText: inputText)
                if response.isOfflineResult {
                    HapticEngine.shared.modeSwitch(enabled: self.settings.hapticFeedbackEnabled)
                } else {
                    HapticEngine.shared.aiSuccess(enabled: self.settings.hapticFeedbackEnabled)
                }
            } catch let error as AIError {
                guard !Task.isCancelled else { return }
                self.aiState = .error(message: error.localizedDescription, action: action)
                HapticEngine.shared.aiError(enabled: self.settings.hapticFeedbackEnabled)
            } catch is CancellationError {
                return
            } catch {
                guard !Task.isCancelled else { return }
                self.aiState = .error(message: error.localizedDescription, action: action)
                HapticEngine.shared.aiError(enabled: self.settings.hapticFeedbackEnabled)
            }
        }
    }

    public func applyAIResult() {
        guard case .preview(_, let action, _) = aiState else { return }
        let finalOutput = editablePreviewText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !finalOutput.isEmpty, let proxy else {
            aiState = .idle
            return
        }

        if action == .banglishToBengali && pendingTargetContext == nil {
            // Keep words separated when the user converts sentence by sentence.
            let before = proxy.documentContextBeforeInput ?? ""
            let needsLeadingSpace = !before.isEmpty && !(before.last?.isWhitespace ?? true)
            proxy.insertText((needsLeadingSpace ? " " : "") + finalOutput + " ")
            banglishBuffer = ""
        } else {
            DocumentTextManipulator.applyReplacement(finalOutput, target: pendingTargetContext, to: proxy)
        }

        pendingTargetContext = nil
        editablePreviewText = ""
        aiState = .idle
        HapticEngine.shared.specialKeyTap(enabled: settings.hapticFeedbackEnabled)
        updateAutoCapitalization()
        updateSuggestions()
    }

    public func cancelAIResult() {
        activeAITask?.cancel()
        pendingTargetContext = nil
        editablePreviewText = ""
        aiState = .idle
        HapticEngine.shared.modeSwitch(enabled: settings.hapticFeedbackEnabled)
    }

    public func retryLastAIAction() {
        switch aiState {
        case .preview(_, let action, _):
            triggerAIAction(action)
        case .error(_, let action):
            triggerAIAction(action)
        default:
            break
        }
    }

    // MARK: - Private Helpers

    private func applyShiftIfNeeded(_ char: String) -> String {
        switch shiftState {
        case .lowercase: return char.lowercased()
        case .shifted, .capsLock: return char.uppercased()
        }
    }

    private func updateAutoCapitalization() {
        guard activeMode == .english, settings.autoCapitalizationEnabled, shiftState != .capsLock else { return }
        if englishEngine.shouldAutoCapitalize(contextBeforeInput: proxy?.documentContextBeforeInput) {
            shiftState = .shifted
        } else if shiftState == .shifted {
            shiftState = .lowercase
        }
    }

    private func updateSuggestions() {
        let newSuggestions: [String]
        if activeMode == .english, settings.showSuggestionBar {
            newSuggestions = englishEngine.suggestions(for: proxy?.documentContextBeforeInput, limit: 3)
        } else {
            newSuggestions = []
        }
        if newSuggestions != suggestions {
            suggestions = newSuggestions
        }
    }
}

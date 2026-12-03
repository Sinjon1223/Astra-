import Foundation
import UIKit

/// Bridges UIKit's UITextDocumentProxy to TextDocumentProxyProtocol for clean MVVM & unit testing.
/// Holds the controller weakly and degrades to no-ops if it is gone (previously this called
/// `fatalError`, which could crash the keyboard if a late AI callback touched the proxy).
public final class DocumentProxyAdapter: TextDocumentProxyProtocol {
    private let proxyProvider: () -> UITextDocumentProxy?

    public init(proxyProvider: @escaping () -> UITextDocumentProxy?) {
        self.proxyProvider = proxyProvider
    }

    private var proxy: UITextDocumentProxy? {
        proxyProvider()
    }

    public var documentContextBeforeInput: String? {
        proxy?.documentContextBeforeInput
    }

    public var documentContextAfterInput: String? {
        proxy?.documentContextAfterInput
    }

    public var selectedText: String? {
        proxy?.selectedText
    }

    public var isSecureTextEntry: Bool {
        proxy?.isSecureTextEntry ?? false
    }

    public var textContentType: UITextContentType? {
        proxy?.textContentType ?? nil
    }

    public var keyboardType: UIKeyboardType {
        proxy?.keyboardType ?? .default
    }

    public var returnKeyType: UIReturnKeyType {
        proxy?.returnKeyType ?? .default
    }

    public func insertText(_ text: String) {
        proxy?.insertText(text)
    }

    public func deleteBackward() {
        proxy?.deleteBackward()
    }

    public func adjustTextPosition(byCharacterOffset offset: Int) {
        proxy?.adjustTextPosition(byCharacterOffset: offset)
    }
}

/// Helper for extracting target text and safely applying confirmed AI replacements.
public enum DocumentTextManipulator {
    public struct TargetContext: Equatable {
        public let text: String
        public let isSelection: Bool
        public let charactersBeforeCursorToReplace: Int
        /// The exact text (before the cursor) that will be removed.
        public let segment: String
        /// The text immediately before `segment` (e.g. the previous line), used to verify deletion.
        public let precedingText: String

        public init(
            text: String,
            isSelection: Bool,
            charactersBeforeCursorToReplace: Int,
            segment: String = "",
            precedingText: String = ""
        ) {
            self.text = text
            self.isSelection = isSelection
            self.charactersBeforeCursorToReplace = charactersBeforeCursorToReplace
            self.segment = segment
            self.precedingText = precedingText
        }
    }

    /// Extracts either the user's selected text or the active paragraph/sentence before the cursor.
    public static func extractTargetText(from proxy: TextDocumentProxyProtocol) -> TargetContext? {
        if let selected = proxy.selectedText?.trimmingCharacters(in: .whitespacesAndNewlines), !selected.isEmpty {
            return TargetContext(text: selected, isSelection: true, charactersBeforeCursorToReplace: 0)
        }

        guard let before = proxy.documentContextBeforeInput, !before.isEmpty else {
            return nil
        }

        // Take the active line / paragraph before the cursor so we don't replace unrelated earlier paragraphs.
        let segment: String
        if let lastNewline = before.lastIndex(of: "\n") {
            let afterNewline = before.index(after: lastNewline)
            segment = String(before[afterNewline...])
        } else {
            segment = before
        }

        let trimmed = segment.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        return TargetContext(
            text: trimmed,
            isSelection: false,
            charactersBeforeCursorToReplace: segment.count,
            segment: segment,
            precedingText: String(before.dropLast(segment.count))
        )
    }

    /// Replaces the previously extracted context with confirmed AI output.
    public static func applyReplacement(_ replacement: String, target: TargetContext?, to proxy: TextDocumentProxyProtocol) {
        guard let target else {
            proxy.insertText(replacement)
            return
        }

        if target.isSelection {
            // Inserting directly replaces the active selection in UITextDocumentProxy.
            proxy.insertText(replacement)
            return
        }

        deleteSegment(target, from: proxy)
        proxy.insertText(replacement)
    }

    /// Deletes the target segment before the cursor.
    ///
    /// `deleteBackward()` does not always remove one Swift `Character`: for Bengali, host apps may
    /// delete a single vowel sign or hasanta at a time, so deleting `segment.count` times left
    /// fragments of the original text in front of the AI result (garbled Bangla translations).
    /// We delete by grapheme count first, then keep deleting one unit at a time — never more than
    /// the segment's Unicode scalar count — until the text before the cursor is exactly what
    /// preceded the segment.
    static func deleteSegment(_ target: TargetContext, from proxy: TextDocumentProxyProtocol) {
        let graphemeCount = target.charactersBeforeCursorToReplace
        for _ in 0..<graphemeCount {
            proxy.deleteBackward()
        }

        guard !target.segment.isEmpty else { return }
        let segmentScalars = Array(target.segment.unicodeScalars)
        var extraBudget = max(0, segmentScalars.count - graphemeCount)
        let tail = String(target.precedingText.suffix(32))

        while extraBudget > 0 {
            let current = proxy.documentContextBeforeInput ?? ""
            if current.isEmpty { break }
            // Exactly the text that preceded the segment: deletion is complete.
            if !tail.isEmpty && current.hasSuffixScalars(tail) { break }

            // Only keep deleting while what is left really is the start of the segment.
            let currentScalars = Array(current.unicodeScalars)
            let maxRemnant = min(extraBudget, segmentScalars.count, currentScalars.count)
            var hasRemnant = false
            if maxRemnant > 0 {
                for length in stride(from: maxRemnant, through: 1, by: -1)
                where Array(currentScalars.suffix(length)) == Array(segmentScalars.prefix(length)) {
                    hasRemnant = true
                    break
                }
            }
            guard hasRemnant else { break }

            proxy.deleteBackward()
            extraBudget -= 1
        }
    }
}

private extension String {
    /// Suffix comparison on raw Unicode scalars (Character comparison can merge a leftover
    /// vowel sign with the preceding letter and give the wrong answer for Bengali).
    func hasSuffixScalars(_ suffix: String) -> Bool {
        let mine = Array(unicodeScalars)
        let theirs = Array(suffix.unicodeScalars)
        guard theirs.count <= mine.count else { return false }
        return Array(mine.suffix(theirs.count)) == theirs
    }
}

import Foundation

/// Cleans API keys pasted from browsers, notes apps or chat messages.
/// Pasted keys often carry invisible characters (zero-width spaces, BOM, NBSP, line breaks),
/// wrapping quotes, or a copied "Bearer " prefix. Any of those makes the HTTP Authorization
/// header invalid and the provider rejects the key, so they are removed before saving or sending.
public enum APIKeySanitizer {
    private static let invisibleScalars: Set<UInt32> = [
        0x00A0, // no-break space
        0x200B, 0x200C, 0x200D, 0x200E, 0x200F, // zero-width + directional marks
        0x202A, 0x202B, 0x202C, 0x202D, 0x202E, // bidi embedding controls
        0x2060, 0x2061, 0x2062, 0x2063, 0x2064, // word joiner & invisible operators
        0xFEFF // byte-order mark
    ]

    public static func sanitize(_ raw: String) -> String {
        var scalars = String.UnicodeScalarView()
        for scalar in raw.unicodeScalars {
            if invisibleScalars.contains(scalar.value) { continue }
            if CharacterSet.whitespacesAndNewlines.contains(scalar) { continue }
            if CharacterSet.controlCharacters.contains(scalar) { continue }
            scalars.append(scalar)
        }
        var key = String(scalars)

        // Strip wrapping quotes/backticks copied from code snippets or .env files.
        let wrappers: Set<Character> = ["\"", "'", "`", "“", "”", "‘", "’", "<", ">"]
        while let first = key.first, wrappers.contains(first) { key.removeFirst() }
        while let last = key.last, wrappers.contains(last) { key.removeLast() }

        // Strip a copied "Bearer" prefix (whitespace was already removed, so it is glued to the key).
        if key.lowercased().hasPrefix("bearer") && key.count > 6 {
            key = String(key.dropFirst(6))
        }
        // Strip "GROQ_API_KEY=" / "GEMINI_API_KEY=" style assignments.
        if let equals = key.firstIndex(of: "="), key[..<equals].uppercased().hasSuffix("API_KEY") {
            key = String(key[key.index(after: equals)...])
        }
        return key
    }

    /// Soft format hint (never blocks saving): returns a warning when the key does not look like
    /// one issued by the selected provider, which usually means it was pasted into the wrong card.
    public static func formatWarning(for key: String, provider: AIProviderType) -> String? {
        let cleaned = sanitize(key)
        guard !cleaned.isEmpty else { return nil }
        switch provider {
        case .groq:
            if cleaned.hasPrefix("AIza") {
                return "This looks like a Google Gemini key. Groq keys start with \"gsk_\"."
            }
            return cleaned.hasPrefix("gsk_") ? nil : "Groq keys usually start with \"gsk_\". Double-check the key."
        case .gemini:
            if cleaned.hasPrefix("gsk_") {
                return "This looks like a Groq key. Gemini keys usually start with \"AIza\"."
            }
            return nil
        }
    }
}

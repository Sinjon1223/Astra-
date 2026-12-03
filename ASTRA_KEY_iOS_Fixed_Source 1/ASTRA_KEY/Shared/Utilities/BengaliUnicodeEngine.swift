import Foundation

/// Handles Bengali Unicode composition, Kar (কার), Phala (ফলা), Hasanta (্) conjuncts (যুক্তবর্ণ),
/// and Unicode-safe text insertion/deletion.
public struct BengaliUnicodeEngine: Sendable {
    public static let hasanta = "\u{09CD}"       // ্
    public static let zwnj = "\u{200C}"          // Zero-width non-joiner
    public static let zwj = "\u{200D}"           // Zero-width joiner
    public static let dari = "\u{0964}"          // ।
    public static let taka = "\u{09F3}"          // ৳

    /// Common high-frequency Bengali conjuncts (যুক্তবর্ণ) for one-tap access.
    public struct ConjunctPreset: Identifiable, Hashable, Sendable {
        public let id: String
        public let glyph: String
        public let label: String

        public init(glyph: String, label: String) {
            self.id = glyph
            self.glyph = glyph
            self.label = label
        }
    }

    public static let commonConjuncts: [ConjunctPreset] = [
        ConjunctPreset(glyph: "ক্ষ", label: "ক+ষ"),
        ConjunctPreset(glyph: "জ্ঞ", label: "জ+ঞ"),
        ConjunctPreset(glyph: "ক্ত", label: "ক+ত"),
        ConjunctPreset(glyph: "ন্ত", label: "ন+ত"),
        ConjunctPreset(glyph: "ন্দ", label: "ন+দ"),
        ConjunctPreset(glyph: "ঙ্গ", label: "ঙ+গ"),
        ConjunctPreset(glyph: "ঙ্ক", label: "ঙ+ক"),
        ConjunctPreset(glyph: "ষ্ট", label: "ষ+ট"),
        ConjunctPreset(glyph: "স্ত", label: "স+ত"),
        ConjunctPreset(glyph: "স্প", label: "স+প"),
        ConjunctPreset(glyph: "ত্ত", label: "ত+ত"),
        ConjunctPreset(glyph: "ত্র", label: "ত+র"),
        ConjunctPreset(glyph: "প্র", label: "প+র"),
        ConjunctPreset(glyph: "ক্র", label: "ক+র"),
        ConjunctPreset(glyph: "গ্র", label: "গ+র"),
        ConjunctPreset(glyph: "শ্র", label: "শ+র"),
        ConjunctPreset(glyph: "হ্ম", label: "হ+ম"),
        ConjunctPreset(glyph: "ঞ্চ", label: "ঞ+চ"),
        ConjunctPreset(glyph: "ঞ্জ", label: "ঞ+জ"),
        ConjunctPreset(glyph: "দ্ধ", label: "দ+ধ")
    ]

    /// Phala shortcuts (য-ফলা, র-ফলা, রেফ).
    public static let phalaPresets: [ConjunctPreset] = [
        ConjunctPreset(glyph: "\u{09CD}\u{09AF}", label: "্য (য-ফলা)"),
        ConjunctPreset(glyph: "\u{09CD}\u{09B0}", label: "্র (র-ফলা)"),
        ConjunctPreset(glyph: "\u{09B0}\u{09CD}", label: "র্ (রেফ)"),
        ConjunctPreset(glyph: "\u{09CD}\u{09AC}", label: "্ব (ব-ফলা)"),
        ConjunctPreset(glyph: "\u{09CD}\u{09AE}", label: "্ম (ম-ফলা)"),
        ConjunctPreset(glyph: "\u{09CD}\u{09B2}", label: "্ল (ল-ফলা)")
    ]

    public init() {}

    /// Builds a Bengali conjunct by joining two consonants with Hasanta (্).
    public func composeConjunct(_ firstConsonant: String, _ secondConsonant: String) -> String {
        firstConsonant + Self.hasanta + secondConsonant
    }

    /// Applies a dependent vowel sign (Kar) to a consonant or conjunct.
    public func applyKar(_ kar: String, to base: String) -> String {
        base + kar
    }

    /// Returns true if the scalar falls inside the Unicode Bengali block (U+0980..U+09FF).
    public func isBengaliScalar(_ scalar: UnicodeScalar) -> Bool {
        (0x0980...0x09FF).contains(scalar.value)
    }

    /// Returns true if the text contains at least one Bengali Unicode character.
    public func containsBengali(_ text: String) -> Bool {
        text.unicodeScalars.contains(where: isBengaliScalar)
    }

    /// Deletes exactly one Unicode scalar (or trailing modifier) safely from a Bengali buffer
    /// so users can undo a Kar or Hasanta without erasing the entire conjunct cluster.
    public func deleteLastScalar(from text: String) -> String {
        guard !text.unicodeScalars.isEmpty else { return text }
        var scalars = text.unicodeScalars
        scalars.removeLast()
        return String(scalars)
    }

    /// Deletes a full extended grapheme cluster (e.g., an entire composed character).
    public func deleteLastCluster(from text: String) -> String {
        guard !text.isEmpty else { return text }
        return String(text.dropLast())
    }
}

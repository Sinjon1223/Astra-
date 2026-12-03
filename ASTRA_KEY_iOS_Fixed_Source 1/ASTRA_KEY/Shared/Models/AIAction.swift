import Foundation

/// All dedicated AI transformation actions available across the three keyboard modes.
public enum AIAction: String, CaseIterable, Codable, Identifiable, Sendable {
    case tiktokSlang = "tiktok_slang"
    case grammarCorrect = "grammar_correct"
    case normalBengali = "normal_bengali"
    case slangishBengali = "slangish_bengali"
    case bengaliToEnglish = "bengali_to_english"
    case banglishToBengali = "banglish_to_bengali"

    public var id: String { rawValue }

    public var buttonTitle: String {
        switch self {
        case .tiktokSlang: return "TikTok Slang"
        case .grammarCorrect: return "Grammar Correct"
        case .normalBengali: return "Normal Translate"
        case .slangishBengali: return "Slangish Translate"
        case .bengaliToEnglish: return "To English"
        case .banglishToBengali: return "Convert to বাংলা"
        }
    }

    public var shortTitle: String {
        switch self {
        case .tiktokSlang: return "TikTok Slang"
        case .grammarCorrect: return "Grammar Fix"
        case .normalBengali: return "Normal বাংলা"
        case .slangishBengali: return "Slangish বাংলা"
        case .bengaliToEnglish: return "বাংলা → English"
        case .banglishToBengali: return "Banglish → বাংলা"
        }
    }

    public var systemIcon: String {
        switch self {
        case .tiktokSlang: return "sparkles"
        case .grammarCorrect: return "checkmark.seal.fill"
        case .normalBengali: return "text.badge.checkmark"
        case .slangishBengali: return "flame.fill"
        case .bengaliToEnglish: return "character.bubble.fill"
        case .banglishToBengali: return "wand.and.stars"
        }
    }

    public var mode: KeyboardMode {
        switch self {
        case .tiktokSlang, .grammarCorrect:
            return .english
        case .normalBengali, .slangishBengali, .bengaliToEnglish:
            return .bangla
        case .banglishToBengali:
            return .banglish
        }
    }

    public var recommendedTemperature: Double {
        switch self {
        case .banglishToBengali:
            // Transliteration must be faithful and repeatable, not creative.
            return 0.1
        case .grammarCorrect, .normalBengali, .bengaliToEnglish:
            return 0.25
        case .tiktokSlang, .slangishBengali:
            return 0.55
        }
    }

    /// True when the action has a fully offline fallback (no API key / network needed).
    public var supportsOfflineFallback: Bool {
        self == .banglishToBengali
    }
}

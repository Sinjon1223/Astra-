import Foundation

/// The three primary typing modes supported by ASTRA KEY.
public enum KeyboardMode: String, CaseIterable, Codable, Identifiable, Sendable {
    case english = "english"
    case bangla = "bangla"
    case banglish = "banglish"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .english: return "English"
        case .bangla: return "বাংলা"
        case .banglish: return "Banglish AI"
        }
    }

    public var shortLabel: String {
        switch self {
        case .english: return "EN"
        case .bangla: return "বাং"
        case .banglish: return "BN-AI"
        }
    }

    public var subtitle: String {
        switch self {
        case .english: return "QWERTY with TikTok Slang & Grammar AI"
        case .bangla: return "Bengali Unicode with Normal & Slangish AI"
        case .banglish: return "Contextual Romanized Bangla to Bengali AI"
        }
    }

    public var nextMode: KeyboardMode {
        let all = Self.allCases
        guard let index = all.firstIndex(of: self) else { return .english }
        return all[(index + 1) % all.count]
    }
}

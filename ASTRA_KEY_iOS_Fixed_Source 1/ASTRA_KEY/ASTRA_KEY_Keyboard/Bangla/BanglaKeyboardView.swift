import SwiftUI

/// Mode B: Complete Bengali Unicode Keyboard supporting vowels, consonants, Kars, Phalas,
/// Hasanta (্) conjunct composition, one-tap Juktakkhor tray, Bengali numerals (০-৯),
/// and Bengali punctuation (।, ৳).
public struct BanglaKeyboardView: View {
    @ObservedObject private var viewModel: KeyboardViewModel

    // Primary Bengali layout (consonants + frequent Kars & Hasanta)
    private let primaryRow1 = ["া", "ি", "ু", "ে", "ো", "ক", "ত", "ন", "ম", "র"]
    private let primaryRow2 = ["প", "স", "ল", "ব", "হ", "দ", "গ", "জ", "চ", "ট"]
    private let primaryRow3 = ["্", "য", "শ", "ড", "য়", "ং", "।"]

    // Shifted Bengali layout (independent vowels, aspirated consonants, additional Kars)
    private let shiftedRow1 = ["আ", "ই", "ঈ", "উ", "ঊ", "এ", "ঐ", "ও", "ঔ", "অ"]
    private let shiftedRow2 = ["খ", "ঘ", "ঙ", "ছ", "ঝ", "ঞ", "ঠ", "ঢ", "ণ", "থ"]
    private let shiftedRow3 = ["ধ", "ফ", "ভ", "ষ", "ী", "ূ", "ৃ", "ৈ", "ৌ"]

    // Bengali Numerals & Punctuation
    private let numbersRow1 = ["১", "২", "৩", "৪", "৫", "৬", "৭", "৮", "৯", "০"]
    private let numbersRow2 = ["৳", "।", "?", "!", ",", ";", ":", "-", "(", ")"]
    private let numbersRow3 = ["ঁ", "ঃ", "ৎ", "ড়", "ঢ়", "ঋ", "\""]

    public init(viewModel: KeyboardViewModel) {
        self.viewModel = viewModel
    }

    public var body: some View {
        let palette = viewModel.palette
        let radius = CGFloat(viewModel.settings.keyCornerRadius)

        VStack(spacing: 6) {
            if viewModel.settings.showBanglaConjunctStrip && viewModel.banglaLayer != .emoji {
                conjunctQuickStrip(palette: palette)
            }

            if viewModel.banglaLayer == .emoji {
                EmojiPickerView(
                    palette: palette,
                    closeTitle: "কখ",
                    hapticsEnabled: viewModel.settings.hapticFeedbackEnabled,
                    onSelectEmoji: { emoji in
                        viewModel.insertEmoji(emoji)
                    },
                    onClose: {
                        viewModel.setBanglaLayer(.primary)
                    },
                    onBackspace: {
                        viewModel.handleBackspace()
                    },
                    onBackspaceRepeat: {
                        viewModel.handleBackspace(isRepeat: true)
                    }
                )
            } else if viewModel.banglaLayer == .conjuncts {
                conjunctGridPanel(palette: palette, radius: radius)
            } else {
                VStack(spacing: 7) {
                    // Row 1
                    HStack(spacing: 4) {
                        ForEach(currentRow1, id: \.self) { char in
                            KeyButtonView(title: char, palette: palette, cornerRadius: radius, fontSize: 19) {
                                viewModel.insertCharacter(char)
                                if viewModel.banglaLayer == .shifted {
                                    viewModel.setBanglaLayer(.primary, withHaptic: false)
                                }
                            }
                            .frame(height: 43)
                        }
                    }

                    // Row 2
                    HStack(spacing: 4) {
                        ForEach(currentRow2, id: \.self) { char in
                            KeyButtonView(title: char, palette: palette, cornerRadius: radius, fontSize: 19) {
                                viewModel.insertCharacter(char)
                                if viewModel.banglaLayer == .shifted {
                                    viewModel.setBanglaLayer(.primary, withHaptic: false)
                                }
                            }
                            .frame(height: 43)
                        }
                    }

                    // Row 3
                    HStack(spacing: 4) {
                        KeyButtonView(
                            systemImage: viewModel.banglaLayer == .shifted ? "shift.fill" : "shift",
                            style: viewModel.banglaLayer == .shifted ? .accent : .special,
                            palette: palette,
                            cornerRadius: radius,
                            fontSize: 17
                        ) {
                            viewModel.setBanglaLayer(viewModel.banglaLayer == .shifted ? .primary : .shifted)
                        }
                        .frame(width: 40, height: 43)

                        ForEach(currentRow3, id: \.self) { char in
                            KeyButtonView(title: char, palette: palette, cornerRadius: radius, fontSize: 18) {
                                viewModel.insertCharacter(char)
                                if viewModel.banglaLayer == .shifted {
                                    viewModel.setBanglaLayer(.primary, withHaptic: false)
                                }
                            }
                            .frame(height: 43)
                        }

                        KeyButtonView(
                            systemImage: "delete.left",
                            style: .special,
                            palette: palette,
                            cornerRadius: radius,
                            repeatsOnHold: true,
                            repeatAction: { viewModel.handleBackspace(isRepeat: true) }
                        ) {
                            viewModel.handleBackspace()
                        }
                        .frame(width: 42, height: 43)
                    }

                    // Row 4: ১২৩ / কখ, যুক্তবর্ণ, Globe, Space, Return
                    HStack(spacing: 5) {
                        KeyButtonView(
                            title: viewModel.banglaLayer == .numbersSymbols ? "কখ" : "১২৩",
                            style: .special,
                            palette: palette,
                            cornerRadius: radius,
                            fontSize: 14
                        ) {
                            viewModel.setBanglaLayer(viewModel.banglaLayer == .numbersSymbols ? .primary : .numbersSymbols)
                        }
                        .frame(width: 46, height: 43)

                        KeyButtonView(
                            title: "যুক্ত",
                            style: .special,
                            palette: palette,
                            cornerRadius: radius,
                            fontSize: 13
                        ) {
                            viewModel.setBanglaLayer(.conjuncts)
                        }
                        .frame(width: 46, height: 43)

                        KeyButtonView(
                            systemImage: "face.smiling",
                            style: .special,
                            palette: palette,
                            cornerRadius: radius,
                            fontSize: 17
                        ) {
                            viewModel.setBanglaLayer(.emoji)
                        }
                        .frame(width: 36, height: 43)

                        if viewModel.needsInputModeSwitchKey {
                            KeyButtonView(
                                systemImage: "globe",
                                style: .special,
                                palette: palette,
                                cornerRadius: radius,
                                fontSize: 17
                            ) {
                                viewModel.switchToNextKeyboard()
                            }
                            .frame(width: 36, height: 43)
                        }

                        KeyButtonView(
                            title: "স্পেস",
                            style: .standard,
                            palette: palette,
                            cornerRadius: radius,
                            fontSize: 14
                        ) {
                            viewModel.insertSpace()
                        }
                        .frame(maxWidth: .infinity)
                        .frame(height: 43)

                        KeyButtonView(
                            title: "রিটার্ন",
                            style: .accent,
                            palette: palette,
                            cornerRadius: radius,
                            fontSize: 13
                        ) {
                            viewModel.insertReturn()
                        }
                        .frame(width: 70, height: 43)
                    }
                }
                .padding(.horizontal, 4)
                .padding(.bottom, 5)
            }
        }
    }

    private func conjunctQuickStrip(palette: AstraThemePalette) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 5) {
                ForEach(BengaliUnicodeEngine.phalaPresets) { phala in
                    Button {
                        viewModel.insertBanglaConjunct(phala.glyph)
                    } label: {
                        Text(phala.label.components(separatedBy: " ").first ?? phala.glyph)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundColor(palette.accentPrimary)
                            .padding(.horizontal, 9)
                            .frame(height: 26)
                            .background(palette.accentPrimary.opacity(0.14))
                            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }

                ForEach(BengaliUnicodeEngine.commonConjuncts.prefix(10)) { conjunct in
                    Button {
                        viewModel.insertBanglaConjunct(conjunct.glyph)
                    } label: {
                        Text(conjunct.glyph)
                            .font(.system(size: 14, weight: .medium))
                            .foregroundColor(palette.primaryText)
                            .padding(.horizontal, 9)
                            .frame(height: 26)
                            .background(palette.specialKeySurface)
                            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 6)
        }
    }

    private func conjunctGridPanel(palette: AstraThemePalette, radius: CGFloat) -> some View {
        VStack(spacing: 6) {
            ScrollView {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 5), count: 5), spacing: 6) {
                    ForEach(BengaliUnicodeEngine.commonConjuncts) { item in
                        Button {
                            viewModel.insertBanglaConjunct(item.glyph)
                        } label: {
                            VStack(spacing: 1) {
                                Text(item.glyph)
                                    .font(.system(size: 18, weight: .medium))
                                    .foregroundColor(palette.primaryText)
                                Text(item.label)
                                    .font(.system(size: 9))
                                    .foregroundColor(palette.secondaryText)
                            }
                            .frame(maxWidth: .infinity)
                            .frame(height: 40)
                            .background(palette.keySurface)
                            .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 6)
            }
            .frame(height: 146)

            HStack(spacing: 6) {
                KeyButtonView(title: "কখ ফিরে যান", style: .accent, palette: palette, cornerRadius: radius, fontSize: 13) {
                    viewModel.setBanglaLayer(.primary)
                }
                .frame(height: 36)

                KeyButtonView(
                    systemImage: "delete.left",
                    style: .special,
                    palette: palette,
                    cornerRadius: radius,
                    repeatsOnHold: true,
                    repeatAction: { viewModel.handleBackspace(isRepeat: true) }
                ) {
                    viewModel.handleBackspace()
                }
                .frame(width: 56, height: 36)
            }
            .padding(.horizontal, 6)
            .padding(.bottom, 5)
        }
    }

    private var currentRow1: [String] {
        switch viewModel.banglaLayer {
        case .primary: return primaryRow1
        case .shifted: return shiftedRow1
        case .numbersSymbols: return numbersRow1
        case .conjuncts, .emoji: return []
        }
    }

    private var currentRow2: [String] {
        switch viewModel.banglaLayer {
        case .primary: return primaryRow2
        case .shifted: return shiftedRow2
        case .numbersSymbols: return numbersRow2
        case .conjuncts, .emoji: return []
        }
    }

    private var currentRow3: [String] {
        switch viewModel.banglaLayer {
        case .primary: return primaryRow3
        case .shifted: return shiftedRow3
        case .numbersSymbols: return numbersRow3
        case .conjuncts, .emoji: return []
        }
    }
}

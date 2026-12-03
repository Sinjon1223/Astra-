import SwiftUI

/// Mode C: Banglish-to-Bangla Contextual AI Mode.
/// Provides a live Romanized Bengali composer bar with preview-and-confirm insertion
/// backed by contextual AI, with an on-device phonetic transliterator as instant preview and
/// offline fallback.
public struct BanglishKeyboardView: View {
    @ObservedObject private var viewModel: KeyboardViewModel

    private let row1 = ["q", "w", "e", "r", "t", "y", "u", "i", "o", "p"]
    private let row2 = ["a", "s", "d", "f", "g", "h", "j", "k", "l"]
    private let row3 = ["z", "x", "c", "v", "b", "n", "m"]

    public init(viewModel: KeyboardViewModel) {
        self.viewModel = viewModel
    }

    public var body: some View {
        let palette = viewModel.palette
        let radius = CGFloat(viewModel.settings.keyCornerRadius)

        VStack(spacing: 6) {
            // Banglish Staging Composer Strip
            HStack(spacing: 8) {
                Image(systemName: "text.bubble.fill")
                    .font(.system(size: 12))
                    .foregroundColor(palette.accentPrimary)

                ScrollViewReader { proxy in
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            Text(viewModel.banglishBuffer.isEmpty ? "Type Banglish (e.g. Ami ajke onek tired)..." : viewModel.banglishBuffer)
                                .font(.system(size: 13.5, weight: viewModel.banglishBuffer.isEmpty ? .regular : .medium))
                                .foregroundColor(viewModel.banglishBuffer.isEmpty ? palette.secondaryText : palette.primaryText)
                                .lineLimit(1)

                            // Instant on-device phonetic preview so the user sees the Bangla as they type,
                            // even before (or without) an AI round-trip.
                            let preview = viewModel.banglishPhoneticPreview
                            if !preview.isEmpty {
                                Image(systemName: "arrow.right")
                                    .font(.system(size: 9, weight: .semibold))
                                    .foregroundColor(palette.secondaryText)
                                Text(preview)
                                    .font(.system(size: 14, weight: .medium))
                                    .foregroundColor(palette.accentPrimary)
                                    .lineLimit(1)
                            }
                        }
                        .id("composer-end")
                    }
                    .onChange(of: viewModel.banglishBuffer) { _, _ in
                        proxy.scrollTo("composer-end", anchor: .trailing)
                    }
                }

                if !viewModel.banglishBuffer.isEmpty {
                    Button {
                        viewModel.clearBanglishBuffer()
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 14))
                            .foregroundColor(palette.secondaryText)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 10)
            .frame(height: 32)
            .background(palette.cardSurface)
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(palette.accentPrimary.opacity(0.32), lineWidth: 1)
            )
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .padding(.horizontal, 6)

            // QWERTY Keys for rapid Banglish input
            VStack(spacing: 7) {
                HStack(spacing: 5) {
                    ForEach(row1, id: \.self) { key in
                        let title = viewModel.shiftState == .lowercase ? key : key.uppercased()
                        KeyButtonView(title: title, palette: palette, cornerRadius: radius) {
                            viewModel.insertCharacter(key)
                        }
                        .frame(height: 41)
                    }
                }

                HStack(spacing: 5) {
                    ForEach(row2, id: \.self) { key in
                        let title = viewModel.shiftState == .lowercase ? key : key.uppercased()
                        KeyButtonView(title: title, palette: palette, cornerRadius: radius) {
                            viewModel.insertCharacter(key)
                        }
                        .frame(height: 41)
                    }
                }
                .padding(.horizontal, 14)

                HStack(spacing: 5) {
                    KeyButtonView(
                        systemImage: viewModel.shiftState == .lowercase ? "shift" : "shift.fill",
                        style: viewModel.shiftState == .lowercase ? .special : .accent,
                        palette: palette,
                        cornerRadius: radius,
                        fontSize: 17
                    ) {
                        viewModel.handleShiftTap()
                    }
                    .frame(width: 44, height: 41)

                    ForEach(row3, id: \.self) { key in
                        let title = viewModel.shiftState == .lowercase ? key : key.uppercased()
                        KeyButtonView(title: title, palette: palette, cornerRadius: radius) {
                            viewModel.insertCharacter(key)
                        }
                        .frame(height: 41)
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
                    .frame(width: 44, height: 41)
                }

                HStack(spacing: 5) {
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
                        .frame(width: 40, height: 41)
                    }

                    KeyButtonView(title: ",", style: .special, palette: palette, cornerRadius: radius, fontSize: 18) {
                        viewModel.insertCharacter(",")
                    }
                    .frame(width: 34, height: 41)

                    KeyButtonView(title: "Banglish Space", style: .standard, palette: palette, cornerRadius: radius, fontSize: 13) {
                        viewModel.insertSpace()
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 41)

                    KeyButtonView(title: ".", style: .special, palette: palette, cornerRadius: radius, fontSize: 18) {
                        viewModel.insertCharacter(".")
                    }
                    .frame(width: 34, height: 41)

                    KeyButtonView(
                        title: "AI বাংলা",
                        style: .accent,
                        palette: palette,
                        cornerRadius: radius,
                        fontSize: 13
                    ) {
                        viewModel.insertReturn()
                    }
                    .frame(width: 82, height: 41)
                }
            }
            .padding(.horizontal, 4)
            .padding(.bottom, 5)
        }
    }
}

import SwiftUI

/// Built-in categorized emoji panel for fast emoji insertion without leaving ASTRA KEY.
/// Shows the complete Emoji 15.0 set (see `EmojiCatalog`) plus a "Recent" tab.
public struct EmojiPickerView: View {
    private let palette: AstraThemePalette
    private let closeTitle: String
    private let hapticsEnabled: Bool
    private let onSelectEmoji: (String) -> Void
    private let onClose: () -> Void
    private let onBackspace: () -> Void
    private let onBackspaceRepeat: (() -> Void)?

    @State private var selectedCategoryID: String
    @State private var recents: [String]

    public init(
        palette: AstraThemePalette,
        closeTitle: String = "ABC",
        hapticsEnabled: Bool = true,
        onSelectEmoji: @escaping (String) -> Void,
        onClose: @escaping () -> Void,
        onBackspace: @escaping () -> Void,
        onBackspaceRepeat: (() -> Void)? = nil
    ) {
        self.palette = palette
        self.closeTitle = closeTitle
        self.hapticsEnabled = hapticsEnabled
        self.onSelectEmoji = onSelectEmoji
        self.onClose = onClose
        self.onBackspace = onBackspace
        self.onBackspaceRepeat = onBackspaceRepeat
        let storedRecents = EmojiRecents.shared.items
        _recents = State(initialValue: storedRecents)
        _selectedCategoryID = State(
            initialValue: storedRecents.isEmpty
                ? (EmojiCatalog.categories.first?.id ?? EmojiCatalog.recentsCategoryID)
                : EmojiCatalog.recentsCategoryID
        )
    }

    private var currentTitle: String {
        if selectedCategoryID == EmojiCatalog.recentsCategoryID { return "Frequently Used" }
        return EmojiCatalog.categories.first { $0.id == selectedCategoryID }?.title ?? ""
    }

    private var currentEmojis: [String] {
        if selectedCategoryID == EmojiCatalog.recentsCategoryID { return recents }
        return EmojiCatalog.categories.first { $0.id == selectedCategoryID }?.emojis ?? []
    }

    public var body: some View {
        VStack(spacing: 4) {
            Text(currentTitle.uppercased())
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundColor(palette.secondaryText)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 10)
                .padding(.top, 2)

            ScrollViewReader { proxy in
                ScrollView(showsIndicators: false) {
                    if currentEmojis.isEmpty {
                        Text("Emoji you use will appear here.")
                            .font(.system(size: 12))
                            .foregroundColor(palette.secondaryText)
                            .frame(maxWidth: .infinity, minHeight: 120)
                    } else {
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 2), count: 8), spacing: 4) {
                            ForEach(currentEmojis, id: \.self) { emoji in
                                Button {
                                    select(emoji)
                                } label: {
                                    Text(emoji)
                                        .font(.system(size: 28))
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.6)
                                        .frame(maxWidth: .infinity, minHeight: 38)
                                        .contentShape(Rectangle())
                                }
                                .buttonStyle(EmojiKeyStyle(palette: palette))
                            }
                        }
                        .padding(.horizontal, 4)
                        .id("top-\(selectedCategoryID)")
                    }
                }
                .frame(height: 168)
                .onChange(of: selectedCategoryID) { _, newValue in
                    proxy.scrollTo("top-\(newValue)", anchor: .top)
                }
            }

            HStack(spacing: 4) {
                Button(action: onClose) {
                    Text(closeTitle)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(palette.primaryText)
                        .padding(.horizontal, 10)
                        .frame(height: 32)
                        .background(palette.specialKeySurface)
                        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                }
                .buttonStyle(.plain)

                categoryButton(id: EmojiCatalog.recentsCategoryID, icon: "clock")
                ForEach(EmojiCatalog.categories) { category in
                    categoryButton(id: category.id, icon: category.icon)
                }

                KeyButtonView(
                    systemImage: "delete.left",
                    style: .special,
                    palette: palette,
                    cornerRadius: 7,
                    fontSize: 17,
                    repeatsOnHold: true,
                    repeatAction: onBackspaceRepeat,
                    action: onBackspace
                )
                .frame(width: 40, height: 32)
            }
            .padding(.horizontal, 6)
            .padding(.bottom, 4)
        }
    }

    private func categoryButton(id: String, icon: String) -> some View {
        Button {
            guard selectedCategoryID != id else { return }
            HapticEngine.shared.modeSwitch(enabled: hapticsEnabled)
            if id == EmojiCatalog.recentsCategoryID {
                recents = EmojiRecents.shared.items
            }
            selectedCategoryID = id
        } label: {
            Image(systemName: icon)
                .font(.system(size: 13, weight: .medium))
                .foregroundColor(selectedCategoryID == id ? palette.accentPrimary : palette.secondaryText)
                .frame(maxWidth: .infinity, minHeight: 32)
                .background(selectedCategoryID == id ? palette.accentPrimary.opacity(0.16) : Color.clear)
                .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func select(_ emoji: String) {
        onSelectEmoji(emoji)
        EmojiRecents.shared.record(emoji)
        // Refresh the Recent tab lazily so the grid doesn't reshuffle under the user's finger.
        if selectedCategoryID != EmojiCatalog.recentsCategoryID {
            recents = EmojiRecents.shared.items
        }
    }
}

/// Subtle press highlight for emoji cells.
private struct EmojiKeyStyle: ButtonStyle {
    let palette: AstraThemePalette

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(configuration.isPressed ? palette.keySurfacePressed : Color.clear)
            )
            .scaleEffect(configuration.isPressed ? 1.12 : 1.0)
            .animation(.easeOut(duration: 0.08), value: configuration.isPressed)
    }
}

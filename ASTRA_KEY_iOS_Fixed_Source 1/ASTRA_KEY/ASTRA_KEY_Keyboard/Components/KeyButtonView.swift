import SwiftUI

/// Premium dark-first rounded keyboard key with tactile press animation and optional repeat-on-hold.
public struct KeyButtonView: View {
    public enum Style {
        case standard
        case special
        case accent
    }

    private let title: String
    private let systemImage: String?
    private let style: Style
    private let palette: AstraThemePalette
    private let cornerRadius: CGFloat
    private let fontSize: CGFloat
    private let repeatsOnHold: Bool
    private let action: () -> Void
    private let repeatAction: (() -> Void)?

    /// Resets automatically when the touch ends *or is cancelled* (system gesture, view update),
    /// so a key can never get stuck "pressed" and keep auto-repeating (e.g. endless backspace).
    @GestureState private var isTouching = false
    @State private var isPressed = false
    @State private var repeatTask: Task<Void, Never>?

    public init(
        title: String = "",
        systemImage: String? = nil,
        style: Style = .standard,
        palette: AstraThemePalette,
        cornerRadius: CGFloat = 8,
        fontSize: CGFloat = 20,
        repeatsOnHold: Bool = false,
        repeatAction: (() -> Void)? = nil,
        action: @escaping () -> Void
    ) {
        self.title = title
        self.systemImage = systemImage
        self.style = style
        self.palette = palette
        self.cornerRadius = cornerRadius
        self.fontSize = fontSize
        self.repeatsOnHold = repeatsOnHold
        self.action = action
        self.repeatAction = repeatAction
    }

    public var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .fill(backgroundColor)
                .overlay(
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .stroke(borderColor, lineWidth: 0.75)
                )
                .shadow(color: Color.black.opacity(0.35), radius: 1, x: 0, y: 1)

            if let systemImage {
                Image(systemName: systemImage)
                    .font(.system(size: fontSize * 0.82, weight: .medium))
                    .foregroundColor(foregroundColor)
            } else {
                Text(title)
                    .font(.system(size: fontSize, weight: style == .standard ? .regular : .medium))
                    .foregroundColor(foregroundColor)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
        }
        .scaleEffect(isPressed ? 0.94 : 1.0)
        .animation(.easeOut(duration: 0.08), value: isPressed)
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 0)
                .updating($isTouching) { _, state, _ in
                    state = true
                }
        )
        .onChange(of: isTouching) { _, touching in
            if touching {
                // Fire on touch-down (with its haptic) for instant, responsive typing.
                isPressed = true
                action()
                if repeatsOnHold {
                    startRepeating()
                }
            } else {
                isPressed = false
                stopRepeating()
            }
        }
        .onDisappear {
            isPressed = false
            stopRepeating()
        }
    }

    private var backgroundColor: Color {
        if isPressed {
            return style == .accent ? palette.accentSecondary : palette.keySurfacePressed
        }
        switch style {
        case .standard: return palette.keySurface
        case .special: return palette.specialKeySurface
        case .accent: return palette.accentPrimary
        }
    }

    private var borderColor: Color {
        style == .accent ? palette.accentPrimary.opacity(0.6) : palette.keyBorder
    }

    private var foregroundColor: Color {
        style == .accent ? Color.white : palette.primaryText
    }

    private func startRepeating() {
        stopRepeating()
        let step = repeatAction ?? action
        repeatTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 420_000_000)
            var interval: UInt64 = 100_000_000
            while !Task.isCancelled {
                step()
                try? await Task.sleep(nanoseconds: interval)
                // Gently accelerate like the system keyboard, but never faster than ~16 deletes/s.
                interval = max(60_000_000, interval - 8_000_000)
            }
        }
    }

    private func stopRepeating() {
        repeatTask?.cancel()
        repeatTask = nil
    }
}

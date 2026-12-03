import SwiftUI

struct KeyboardSettingsView: View {
    @EnvironmentObject private var appState: AppState

    var body: some View {
        let palette = appState.palette

        Form {
            Section("Typing Feedback & Ergonomics") {
                Toggle("Haptic Feedback on Key Press", isOn: $appState.settings.hapticFeedbackEnabled)
                Toggle("Auto-Capitalization (English)", isOn: $appState.settings.autoCapitalizationEnabled)
                Toggle("Double-Space Period Shortcut", isOn: $appState.settings.doubleSpacePeriodEnabled)
                Toggle("Show English Suggestion Bar", isOn: $appState.settings.showSuggestionBar)
            }

            Section("Offline Typing") {
                Toggle("Offline Typing Only (Pause All AI)", isOn: $appState.settings.offlineModeOnly)
                Text("Standard English and Bengali typing always work 100% offline. Enabling this option disables all AI network calls.")
                    .font(.caption)
                    .foregroundColor(palette.secondaryText)
            }
        }
        .scrollContentBackground(.hidden)
        .background(palette.canvasBackground)
        .navigationTitle("Keyboard Settings")
    }
}

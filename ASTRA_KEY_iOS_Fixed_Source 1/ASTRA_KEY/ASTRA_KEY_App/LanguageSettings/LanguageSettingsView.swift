import SwiftUI

struct LanguageSettingsView: View {
    @EnvironmentObject private var appState: AppState

    var body: some View {
        let palette = appState.palette

        Form {
            Section("Default Keyboard Mode") {
                // Only enabled modes can be the startup mode (a disabled one would open a hidden mode).
                Picker("Startup Mode", selection: $appState.settings.defaultMode) {
                    ForEach(appState.settings.enabledModes) { mode in
                        Text(mode.displayName).tag(mode)
                    }
                }
            }

            Section("Enabled Typing Modes") {
                ForEach(KeyboardMode.allCases) { mode in
                    Toggle(mode.displayName, isOn: Binding(
                        get: { appState.settings.enabledModes.contains(mode) },
                        set: { isOn in
                            var list = appState.settings.enabledModes
                            if isOn {
                                if !list.contains(mode) { list.append(mode) }
                            } else if list.count > 1 {
                                list.removeAll { $0 == mode }
                            }
                            // Keep the keyboard's mode switcher in a stable EN | বাং | Banglish order.
                            list = KeyboardMode.allCases.filter { list.contains($0) }
                            appState.settings.enabledModes = list
                            if !list.contains(appState.settings.defaultMode), let first = list.first {
                                appState.settings.defaultMode = first
                            }
                        }
                    ))
                }
            }

            Section("Bangla & Banglish Options") {
                Toggle("Show Quick Phala & Conjunct Strip", isOn: $appState.settings.showBanglaConjunctStrip)
                Toggle("Preserve Common English Words in Banglish", isOn: $appState.settings.preserveEnglishWordsInBanglish)
            }
        }
        .scrollContentBackground(.hidden)
        .background(palette.canvasBackground)
        .navigationTitle("Language Settings")
    }
}

import SwiftUI

struct APIConfigurationView: View {
    @EnvironmentObject private var appState: AppState

    // Gemini UI state
    @State private var geminiKeyInput: String = ""
    @State private var showGeminiKey: Bool = false
    @State private var geminiStatusMessage: String?
    @State private var geminiStatusIsError: Bool = false
    @State private var isTestingGemini: Bool = false

    // Groq UI state
    @State private var groqKeyInput: String = ""
    @State private var showGroqKey: Bool = false
    @State private var groqStatusMessage: String?
    @State private var groqStatusIsError: Bool = false
    @State private var isTestingGroq: Bool = false

    var body: some View {
        let palette = appState.palette

        ScrollView {
                VStack(spacing: 16) {
                    if !AppGroupStorage.isAppGroupAvailable {
                        appGroupWarningCard(palette: palette)
                    }
                    routingCard(palette: palette)
                    providerCard(
                        provider: .gemini,
                        enabled: $appState.settings.geminiEnabled,
                        selectedModelID: $appState.settings.geminiModelID,
                        keyInput: $geminiKeyInput,
                        showKey: $showGeminiKey,
                        hasSavedKey: appState.hasGeminiKey,
                        statusMessage: geminiStatusMessage,
                        statusIsError: geminiStatusIsError,
                        isTesting: isTestingGemini,
                        palette: palette,
                        onSave: { saveKey(for: .gemini) },
                        onTest: { testKey(for: .gemini) },
                        onRemove: { removeKey(for: .gemini) }
                    )
                    providerCard(
                        provider: .groq,
                        enabled: $appState.settings.groqEnabled,
                        selectedModelID: $appState.settings.groqModelID,
                        keyInput: $groqKeyInput,
                        showKey: $showGroqKey,
                        hasSavedKey: appState.hasGroqKey,
                        statusMessage: groqStatusMessage,
                        statusIsError: groqStatusIsError,
                        isTesting: isTestingGroq,
                        palette: palette,
                        onSave: { saveKey(for: .groq) },
                        onTest: { testKey(for: .groq) },
                        onRemove: { removeKey(for: .groq) }
                    )
                }
                .padding(16)
            }
            .background(palette.canvasBackground.ignoresSafeArea())
            .navigationTitle("AI & API Settings")
            .scrollDismissesKeyboard(.interactively)
            .onAppear {
                loadExistingKeysIntoFields()
                appState.refreshStatus()
            }
    }

    /// Shown when this install was signed without the App Group entitlement (common for unsigned /
    /// re-signed IPAs). Keys still save in the app, but the keyboard cannot see them.
    private func appGroupWarningCard(palette: AstraThemePalette) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundColor(.orange)
            VStack(alignment: .leading, spacing: 4) {
                Text("Keyboard can't share data with the app")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundColor(palette.primaryText)
                Text("This install is missing the App Group entitlement (group.com.astrakey.shared), so API keys and settings saved here can't reach the keyboard. Install the IPA built by the included workflow (it is signed with the right entitlements) or re-sign it with both entitlements files.")
                    .font(.system(size: 12))
                    .foregroundColor(palette.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .astraCard(palette: palette)
    }

    private func routingCard(palette: AstraThemePalette) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Provider Routing & Fallback")
                .font(.system(size: 16, weight: .bold))
                .foregroundColor(palette.primaryText)

            Picker("Routing Mode", selection: $appState.settings.routingMode) {
                ForEach(ProviderRoutingMode.allCases) { mode in
                    Text(mode.displayName).tag(mode)
                }
            }
            .pickerStyle(.menu)
            .tint(palette.accentPrimary)

            Text(appState.settings.routingMode.description)
                .font(.system(size: 12.5))
                .foregroundColor(palette.secondaryText)

            if appState.settings.routingMode == .primaryWithFallback {
                Divider().overlay(palette.keyBorder)

                HStack {
                    Text("Primary Provider")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundColor(palette.primaryText)
                    Spacer()
                    Picker("Primary", selection: $appState.settings.primaryProvider) {
                        ForEach(AIProviderType.allCases) { provider in
                            Text(provider.shortName).tag(provider)
                        }
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 170)
                }

                Toggle("Enable Secondary Fallback", isOn: $appState.settings.enableSecondaryFallback)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundColor(palette.primaryText)
            }

            Divider().overlay(palette.keyBorder)

            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("Request Timeout")
                        .font(.system(size: 13.5, weight: .medium))
                        .foregroundColor(palette.primaryText)
                    Spacer()
                    Text("\(Int(appState.settings.requestTimeoutSeconds))s")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(palette.accentPrimary)
                }
                Slider(value: $appState.settings.requestTimeoutSeconds, in: 8...45, step: 1)
            }
        }
        .astraCard(palette: palette)
    }

    private func providerCard(
        provider: AIProviderType,
        enabled: Binding<Bool>,
        selectedModelID: Binding<String>,
        keyInput: Binding<String>,
        showKey: Binding<Bool>,
        hasSavedKey: Bool,
        statusMessage: String?,
        statusIsError: Bool,
        isTesting: Bool,
        palette: AstraThemePalette,
        onSave: @escaping () -> Void,
        onTest: @escaping () -> Void,
        onRemove: @escaping () -> Void
    ) -> some View {
        let catalog = AIModelCatalog.models(for: provider)

        return VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(provider.displayName)
                        .font(.system(size: 17, weight: .bold))
                        .foregroundColor(palette.primaryText)
                    Text(hasSavedKey ? "API key saved" : "No API key saved")
                        .font(.system(size: 12))
                        .foregroundColor(hasSavedKey ? .green : palette.secondaryText)
                }
                Spacer()
                Toggle("", isOn: enabled)
                    .labelsHidden()
            }

            // API Key Input + Show/Hide
            VStack(alignment: .leading, spacing: 6) {
                Text("API Key")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundColor(palette.secondaryText)

                HStack(spacing: 8) {
                    Group {
                        if showKey.wrappedValue {
                            TextField(provider.keyPrefixHint, text: keyInput)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                        } else {
                            SecureField(provider.keyPrefixHint, text: keyInput)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                        }
                    }
                    .font(.system(size: 14, design: .monospaced))
                    .foregroundColor(palette.primaryText)

                    // Paste without the clipboard permission prompt; pasted keys are cleaned on save.
                    PasteButton(payloadType: String.self) { strings in
                        guard let pasted = strings.first else { return }
                        Task { @MainActor in
                            keyInput.wrappedValue = APIKeySanitizer.sanitize(pasted)
                        }
                    }
                    .labelStyle(.iconOnly)
                    .buttonBorderShape(.capsule)
                    .controlSize(.small)
                    .tint(palette.accentPrimary)

                    Button {
                        showKey.wrappedValue.toggle()
                    } label: {
                        Image(systemName: showKey.wrappedValue ? "eye.slash.fill" : "eye.fill")
                            .foregroundColor(palette.secondaryText)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 12)
                .frame(height: 44)
                .background(palette.keyboardBackground)
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .stroke(palette.keyBorder, lineWidth: 1)
                )
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

                if let warning = APIKeySanitizer.formatWarning(for: keyInput.wrappedValue, provider: provider) {
                    Text(warning)
                        .font(.system(size: 11.5))
                        .foregroundColor(.orange)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            // Model Selector
            VStack(alignment: .leading, spacing: 6) {
                Text("Model")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundColor(palette.secondaryText)

                Picker("Model", selection: selectedModelID) {
                    ForEach(catalog) { model in
                        Text("\(model.displayName) (\(model.id))").tag(model.id)
                    }
                }
                .pickerStyle(.menu)
                .tint(palette.accentPrimary)

                TextField("Custom model ID (optional override)", text: selectedModelID)
                    .font(.system(size: 12.5, design: .monospaced))
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .padding(.horizontal, 10)
                    .frame(height: 36)
                    .background(palette.keyboardBackground)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            }

            // Action Buttons: Save, Test, Remove
            HStack(spacing: 8) {
                Button(action: onSave) {
                    Text("Save Key")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 38)
                        .background(palette.accentPrimary)
                        .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                }
                .buttonStyle(.plain)

                Button(action: onTest) {
                    HStack(spacing: 6) {
                        if isTesting {
                            ProgressView().scaleEffect(0.75).tint(.white)
                        }
                        Text(isTesting ? "Testing..." : "Test")
                    }
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(palette.primaryText)
                    .frame(maxWidth: .infinity)
                    .frame(height: 38)
                    .background(palette.keySurface)
                    .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                }
                .buttonStyle(.plain)
                .disabled(isTesting)

                if hasSavedKey {
                    Button(action: onRemove) {
                        Image(systemName: "trash.fill")
                            .font(.system(size: 14))
                            .foregroundColor(.red)
                            .frame(width: 40, height: 38)
                            .background(Color.red.opacity(0.14))
                            .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            }

            if let statusMessage {
                HStack(spacing: 6) {
                    Image(systemName: statusIsError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                    Text(statusMessage)
                        .font(.system(size: 12.5, weight: .medium))
                        .fixedSize(horizontal: false, vertical: true)
                }
                .foregroundColor(statusIsError ? .red : .green)
            }
        }
        .astraCard(palette: palette)
    }

    private func loadExistingKeysIntoFields() {
        if geminiKeyInput.isEmpty, let existing = appState.keychain.loadAPIKey(for: .gemini) {
            geminiKeyInput = existing
        }
        if groqKeyInput.isEmpty, let existing = appState.keychain.loadAPIKey(for: .groq) {
            groqKeyInput = existing
        }
    }

    private func saveKey(for provider: AIProviderType) {
        let key = APIKeySanitizer.sanitize((provider == .gemini) ? geminiKeyInput : groqKeyInput)
        guard !key.isEmpty else {
            setStatus(for: provider, message: "Enter or paste an API key first.", isError: true)
            return
        }
        // Show the cleaned key (invisible characters / quotes / "Bearer" removed) in the field.
        if provider == .gemini { geminiKeyInput = key } else { groqKeyInput = key }

        do {
            let location: APIKeyStorageLocation?
            if let service = appState.keychain as? KeychainService {
                location = try service.saveAPIKeyReportingLocation(key, for: provider)
            } else {
                try appState.keychain.saveAPIKey(key, for: provider)
                location = nil
            }

            // A saved key is useless if its provider is switched off: enable it.
            if provider == .gemini, !appState.settings.geminiEnabled {
                appState.settings.geminiEnabled = true
            } else if provider == .groq, !appState.settings.groqEnabled {
                appState.settings.groqEnabled = true
            }
            appState.refreshStatus()

            guard appState.keychain.loadAPIKey(for: provider) == key else {
                setStatus(for: provider, message: "The key could not be read back after saving. Please try again.", isError: true)
                return
            }
            let (message, isError) = Self.saveMessage(for: location)
            setStatus(for: provider, message: message, isError: isError)
        } catch {
            setStatus(for: provider, message: error.localizedDescription, isError: true)
        }
    }

    private static func saveMessage(for location: APIKeyStorageLocation?) -> (String, Bool) {
        switch location {
        case .sharedKeychain, .none:
            return ("Saved securely in iOS Keychain. The keyboard can use it now.", false)
        case .privateKeychainWithAppGroupMirror:
            return ("Saved in iOS Keychain and shared with the keyboard through the protected App Group.", false)
        case .appGroupFile:
            return ("Keychain isn't available in this install, so the key was saved in the app's protected shared storage. The keyboard can use it.", false)
        case .privateKeychainOnly, .localFileOnly:
            return ("Saved in the app, but the keyboard can't read it: this install is missing the App Group entitlement. Reinstall the IPA built with entitlements.", true)
        }
    }

    private func removeKey(for provider: AIProviderType) {
        do {
            try appState.keychain.deleteAPIKey(for: provider)
            if provider == .gemini { geminiKeyInput = "" } else { groqKeyInput = "" }
            appState.refreshStatus()
            setStatus(for: provider, message: "API key removed.", isError: false)
        } catch {
            setStatus(for: provider, message: error.localizedDescription, isError: true)
        }
    }

    private func testKey(for provider: AIProviderType) {
        let key = APIKeySanitizer.sanitize(provider == .gemini ? geminiKeyInput : groqKeyInput)
        let modelID = appState.settings.modelID(for: provider)
        guard !key.isEmpty else {
            setStatus(for: provider, message: "Enter an API key before testing.", isError: true)
            return
        }

        if provider == .gemini { isTestingGemini = true } else { isTestingGroq = true }
        setStatus(for: provider, message: nil, isError: false)

        Task { @MainActor in
            do {
                let message = try await appState.orchestrator.testConnection(
                    for: provider,
                    apiKey: key,
                    modelID: modelID,
                    timeoutSeconds: appState.settings.requestTimeoutSeconds
                )
                setStatus(for: provider, message: message, isError: false)
            } catch {
                setStatus(for: provider, message: error.localizedDescription, isError: true)
            }
            if provider == .gemini { isTestingGemini = false } else { isTestingGroq = false }
        }
    }

    private func setStatus(for provider: AIProviderType, message: String?, isError: Bool) {
        if provider == .gemini {
            geminiStatusMessage = message
            geminiStatusIsError = isError
        } else {
            groqStatusMessage = message
            groqStatusIsError = isError
        }
    }
}

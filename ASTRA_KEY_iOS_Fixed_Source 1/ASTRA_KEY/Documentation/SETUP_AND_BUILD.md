# ASTRA KEY — Setup, Windows Workflow & Build Guide

## Developing on Windows 11 (Without a Local Mac)

Windows cannot natively compile or code-sign iOS `.ipa` binaries. ASTRA KEY is structured so you can edit all Swift code on Windows 11 and automatically generate, compile, and test the Xcode project on **GitHub Actions macOS runners**.

### 1. Push Repository to GitHub
```bash
git init
git add .
git commit -m "Initial commit: ASTRA KEY native iOS AI keyboard"
git branch -M main
git remote add origin https://github.com/<YOUR_USERNAME>/ASTRA_KEY.git
git push -u origin main
```

### 2. Automated Cloud Compilation (GitHub Actions)
Every push to `main` triggers `.github/workflows/ios-build.yml` on `macos-15`:
1. Installs **XcodeGen** via Homebrew.
2. Generates `ASTRA_KEY.xcodeproj` from `project.yml`.
3. Validates schemes and targets (`xcodebuild -list`).
4. Compiles `ASTRA_KEY` (Host App) for iOS Simulator (`CODE_SIGNING_ALLOWED=NO`).
5. Compiles `ASTRA_KEY_Keyboard` (Keyboard Extension) for iOS Simulator.
6. Runs `ASTRA_KEY_Tests` on an available iPhone Simulator.
7. Builds the Release app for `iphoneos`, embeds the App Group + Keychain-sharing entitlements into the app and the keyboard extension with `ldid` (fake-sign), and packages `ASTRA_KEY.ipa`.
8. Uploads `ASTRA_KEY.ipa` (artifact **ASTRA_KEY_IPA**), build logs and `TestResults.xcresult`.

### 3. Building & Installing on a Physical iPhone (Remote Mac / Mac-in-Cloud)
To install on a real iPhone:
1. Open the repo on macOS with Xcode 15.4+ and run `xcodegen generate`.
2. Open `ASTRA_KEY.xcodeproj` in Xcode.
3. Under **Signing & Capabilities** for BOTH `ASTRA_KEY` and `ASTRA_KEY_Keyboard`:
   - Select your Apple Developer Team.
   - Update Bundle Identifiers (`com.yourname.astrakey` and `com.yourname.astrakey.keyboard`) and matching App Group (`group.com.yourname.astrakey.shared`) if needed. If you change the App Group or Keychain group, also change `AstraConstants.appGroupID` / `AstraConstants.keychainAccessGroup` in `Shared/` and both `.entitlements` files.
4. Connect your iPhone and run the `ASTRA_KEY` scheme.
5. On iPhone: **Settings → General → Keyboard → Keyboards → Add New Keyboard → ASTRA KEY**, then enable **Allow Full Access** to allow Gemini/Groq API calls.

### 4. Tests That Require a Physical iPhone
While all unit tests (typing logic, Bengali Unicode, conjuncts, prompt generation, mocked Gemini/Groq APIs, fallback routing, offline mode, secure field guard, and App Group storage) run on iOS Simulator in GitHub Actions, the following require a real iPhone:
- Switching system keyboards via the Globe key inside third-party apps (WhatsApp, Messages, Safari).
- Verifying iOS **Allow Full Access** toggle behavior and real Keychain sharing between App and Extension with a signed provisioning profile.
- Feeling Taptic Engine haptic feedback.
- Testing live Gemini/Groq API latency on cellular/Wi-Fi networks.

### 5. Installing the CI-built IPA (TrollStore / Sideloadly / AltStore)
- Older builds were packaged with `CODE_SIGNING_ALLOWED=NO` and **no entitlements**. On device the Keychain then failed with `errSecMissingEntitlement (-34018)` ("API key cannot be saved") and the keyboard could not see the App Group, so it never received keys or settings. The workflow now embeds the entitlements before packaging.
- **TrollStore** keeps the embedded entitlements: keys go to the shared Keychain group and the keyboard can read them.
- **Sideloadly / AltStore / other re-signers** replace the signature with your Apple ID's. Make sure the tool keeps App Groups / Keychain groups enabled. Some tools rename the App Group; then the app shows a warning card on the **AI & API** screen, because keys and settings saved in the app cannot reach the keyboard.
- After saving a key, the status line under **Save Key** says where it was stored and whether the keyboard can use it.
- Turn on **Allow Full Access** for ASTRA KEY. iOS blocks network access and haptics for keyboards without it. Banglish → বাংলা still works without it, using on-device conversion.

# ASTRA KEY — Native iOS AI Keyboard (Swift / SwiftUI / UIKit)

**ASTRA KEY** is a complete, native iOS 17+ system keyboard extension and companion app designed for **English**, **Bengali Unicode (বাংলা)**, and **Contextual Banglish-to-Bangla AI**, powered by **Google Gemini** and **Groq** APIs.

## Key Features

### Three Native Typing Modes
- **Mode A — English (QWERTY)**: Full QWERTY layout, Shift & Caps Lock, Numbers & Symbols (`123` / `#+=`), built-in Emoji picker (the full Unicode emoji set in 9 categories plus Recents), offline Suggestion Bar, double-space period, auto-capitalization, haptic feedback, Globe keyboard switching, and two prominent AI buttons:
  - **TikTok Slang**: Natural Gen Z / TikTok-style rewrite preserving meaning without forced slang.
  - **Grammar Correct**: Natural grammar, spelling, and punctuation fixes without robotic formality.
- **Mode B — বাংলা (Bengali Unicode)**: Full Bengali consonants, vowels, Kars (`া ি ী ু ূ ৃ ে ৈ ো ৌ`), Hasanta (`্`), one-tap Phala (`্য ্র র্ ্ব ্ম ্ল`) & Conjunct (`যুক্তবর্ণ`) strip/grid, Bengali numerals (`০-৯`), Bengali punctuation (`।`, `৳`), and two prominent AI buttons:
  - **Normal Translate**: Clean, natural Cholito Bangla (`চলিত বাংলা`).
  - **Slangish Translate**: Modern conversational spoken Bengali.
  - **To English**: Translates Bangla (or Banglish / mixed) text into natural, fluent English.
  - Emoji panel (😊 key) with the same catalogue as English mode.
- **Mode C — Banglish to বাংলা AI**: Dedicated Romanized Bengali staging composer with contextual AI conversion (e.g., `"Ami ajke onek tired, baire jete iccha kortese na."` → `"আমি আজকে অনেক টায়ার্ড, বাইরে যেতে ইচ্ছা করছে না।"`): faithful transliteration of the same words with correct standard spelling, English words kept or translated per setting, and user confirmation before insertion. A live on-device phonetic preview is shown while typing, and conversion still works offline / without an API key using the built-in `BanglishTransliterator`.

### Dual AI Provider Engine (Gemini + Groq)
- Independent **Google Gemini** (`generativelanguage.googleapis.com/v1beta/models/{model}:generateContent` via `x-goog-api-key`) and **Groq** (`api.groq.com/openai/v1/chat/completions` via `Authorization: Bearer`) native `URLSession` clients using Swift Concurrency (`async/await`).
- Current official model presets (`gemini-3.5-flash-lite`, `gemini-3.8-flash`, `gemini-3.6-flash`, `gemini-4-hydrogen`, `gemini-4-argon`, `gemini-4-carbon`; `openai/gpt-oss-120b` (default), `openai/gpt-oss-20b`, `qwen/qwen3.8-27b`) plus custom model ID override. Retired Groq models saved by older versions (Llama 3.x, Kimi K2, compound…) are migrated automatically, and a model the provider reports as unavailable is retried once with the default model.
- Routing modes: **Gemini Only**, **Groq Only**, **Manual Selection** (toggle directly from keyboard toolbar), and **Primary + Automatic Secondary Fallback**.
- Full error handling: invalid API key, rate limits (429), quota exhaustion, timeouts, unsupported models, network failures, offline mode, and missing Full Access.

### Privacy & Security First
- API keys stored in **iOS Keychain** (never hardcoded, never logged). Pasted keys are cleaned of invisible characters, quotes and `Bearer` prefixes. If the install has no Keychain entitlement (unsigned / fake-signed IPA), keys fall back to a file-protected, backup-excluded file in the App Group container, and the app tells you whether the keyboard can read the key.
- Non-sensitive settings shared between Host App and Keyboard Extension via **App Groups** (`group.com.astrakey.shared`).
- Zero keystroke logging; AI runs only on explicit button tap and never replaces text without user confirmation (**Apply / Retry / Cancel**).
- Automatic AI lock in password, OTP, and payment fields (`SensitiveFieldGuard`).

## Repository Structure

```text
ASTRA_KEY/
├── project.yml                         # XcodeGen specification
├── .github/workflows/ios-build.yml     # GitHub Actions macOS Simulator build & test CI
├── ASTRA_KEY_App/                      # Native iOS Companion App (SwiftUI)
│   ├── App/
│   ├── Dashboard/                      # Dashboard + live Interactive Keyboard Preview
│   ├── DesignSystem/
│   ├── Onboarding/
│   ├── APISettings/                    # Gemini & Groq key/model/routing config
│   ├── LanguageSettings/               # Keyboard & Language settings
│   ├── ThemeSettings/                  # 4 dark-first graphite/violet/blue/OLED themes
│   └── Privacy/                        # Privacy controls, history deletion & About
├── ASTRA_KEY_Keyboard/                 # Genuine Apple Custom Keyboard Extension
│   ├── KeyboardViewController.swift    # UIInputViewController entry point
│   ├── KeyboardRootView.swift
│   ├── English/
│   ├── Bangla/
│   ├── Banglish/
│   ├── AI/                             # AIToolbarView & AIResultPreviewBar
│   ├── Input/                          # KeyboardViewModel & DocumentProxyAdapter
│   └── Components/                     # KeyButtonView & EmojiPickerView
├── Shared/                             # Shared Models, Protocols, Services & Utilities
├── Tests/                              # XCTest unit tests
├── Assets/Assets.xcassets/             # AppIcon (1024x1024) & AccentColor
└── Documentation/                      # Architecture, Setup/Build, Privacy & Security
```

## Windows 11 + GitHub Actions Workflow

See [`Documentation/SETUP_AND_BUILD.md`](Documentation/SETUP_AND_BUILD.md) for complete GitHub push instructions, macOS runner CI compilation, and physical iPhone installation steps.

## Documentation
- [Architecture Overview](Documentation/ARCHITECTURE.md)
- [Setup & Build Guide (Windows + GitHub Actions + Xcode)](Documentation/SETUP_AND_BUILD.md)
- [Privacy & Security Policy](Documentation/PRIVACY_AND_SECURITY.md)

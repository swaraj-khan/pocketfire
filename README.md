<p align="center">
  <img src="docs/assets/banner.jpg" alt="Pocketfire: a campfire in your pocket. Private AI that runs entirely on your iPhone." width="100%">
</p>

<h1 align="center">Pocketfire 🔥</h1>

<p align="center">
  <strong>Private, offline AI chat for iPhone.</strong><br>
  Run Qwen, Gemma, Llama, Mistral and 30+ open models <em>on your phone</em> with Apple MLX.<br>
  No cloud. No account. No data leaves the device. It even works in airplane mode.
</p>

<p align="center">
  <a href="https://swaraj-khan.github.io/pocketfire/"><strong>Website</strong></a> ·
  <a href="#-quick-start"><strong>Quick start</strong></a> ·
  <a href="#-how-it-works"><strong>How it works</strong></a> ·
  <a href="CONTRIBUTING.md"><strong>Contribute</strong></a> ·
  <a href="https://discord.gg/4T6mETUaSz"><strong>Discord</strong></a> ·
  <a href="https://github.com/sponsors/swaraj-khan"><strong>Sponsor</strong></a>
</p>

<p align="center">
  <a href="https://github.com/swaraj-khan/pocketfire/stargazers"><img alt="GitHub stars" src="https://img.shields.io/github/stars/swaraj-khan/pocketfire?style=flat&logo=github&color=F2683C"></a>
  <a href="LICENSE"><img alt="License: AGPL v3" src="https://img.shields.io/badge/license-AGPL--3.0-C2451E"></a>
  <img alt="iOS 18+" src="https://img.shields.io/badge/iOS-18%2B-1C1917?logo=apple">
  <img alt="Swift 6" src="https://img.shields.io/badge/Swift-6-F05138?logo=swift&logoColor=white">
  <img alt="Runs on MLX" src="https://img.shields.io/badge/runs%20on-MLX-F5B25C">
  <a href="https://github.com/swaraj-khan/pocketfire/actions/workflows/ci.yml"><img alt="CI" src="https://github.com/swaraj-khan/pocketfire/actions/workflows/ci.yml/badge.svg"></a>
  <a href="CONTRIBUTING.md"><img alt="PRs welcome" src="https://img.shields.io/badge/PRs-welcome-2E8A5B"></a>
</p>

<p align="center">
  🧪 <strong>The TestFlight beta is open.</strong> <a href="#-join-the-beta">Request an invite on Discord</a> and help shape Pocketfire before launch.
</p>

---

## 💡 Why Pocketfire exists

> *Every open-source project starts with a problem someone couldn't stop thinking about. This is the one behind Pocketfire.*

I was 22 and had just moved to Germany. New country, new language, one suitcase, and a mailbox that kept filling up with letters I couldn't read.

Then one envelope came from the **Ausländerbehörde**, the immigration office. It was two pages of dense, formal German with words like *Aufenthaltstitel* and *Frist*, and a date that looked an awful lot like a deadline. My residence permit, and so my whole new life, depended on understanding that letter.

The obvious move was to photograph it and paste it into a cloud AI. I froze with my thumb over the button. That letter had my full name, my address, my file number and my immigration status. Was I really about to upload all of that to a server I knew nothing about, just to learn what it said?

So I didn't. I sat at my kitchen table with a dictionary and a translation app, word by word, until two in the morning. The letter turned out to be routine: book an appointment within 14 days, and bring your passport, a photo and proof of insurance. But I couldn't shake the feeling that **getting help shouldn't mean giving away your privacy.**

My iPhone had a chip with a GPU and a neural engine that sat idle most of the day. It was powerful enough to run a real language model, so why did every AI app send my words to someone else's computer?

**Pocketfire is my answer.** Photograph a letter and it reads the German on your phone, explains it in plain English, tells you what to bring, and nothing ever leaves the device. Tax forms, rental contracts, doctor's notes, visa paperwork: the documents that matter most are the ones you shouldn't have to upload anywhere.

It's a small campfire you carry in your pocket. It's warm, it's yours, and it works even when the signal doesn't.

If that resonates, **give it a ⭐** and come build it with me.

---

## ✨ What it does

| | |
|---|---|
| 🔒 **100% on-device** | Every reply is generated on your iPhone's GPU with [MLX](https://github.com/ml-explore/mlx-swift). No servers, no telemetry, no account. |
| ✈️ **Works offline** | Download a model once and use it on a plane, a mountain or the U-Bahn. |
| 🎙 **On-device dictation** | Tap the mic in a chat, speak, then tap Stop. Edit the draft before you tap Send. Available for supported languages on iOS 18+. |
| 📄 **Reads your documents** | Attach PDFs, Word files, text, Markdown, RTF, HTML, CSV or JSON, or scan paper with the document camera (tables come through as tables). Scanned PDFs are read with on-device text recognition. |
| 📸 **Understands photos** | Snap a letter, a receipt or a sign. Vision models see the image, and every model gets the text found in it. One-tap Describe, Caption, Alt text, Read text and Compare (two photos). |
| 🔎 **Any MLX model** | Search Hugging Face or paste a link. Pocketfire checks the architecture against MLX Swift, shows memory needs and other quantizations *before* you download. |
| 🧩 **LoRA adapters** | Apply adapters from Hugging Face, or train your own on the iPhone from examples or your chats (experimental). |
| 🧠 **32 curated models** | Qwen 3 & 3.5, Gemma 3 & 4, Llama 3, Mistral, Phi-4, DeepSeek R1, Granite, LFM2.5 and more, from 335 MB to 6 GB. Each one gets a "Runs well / Tight fit" badge for *your* device. |
| 📚 **Library** | Save documents once, then tap one to start a chat about it. |
| 🎛 **You're in control** | Per-chat system prompt, temperature, top-p and reply length, a Continue button for cut-off replies, a context meter, live memory use and speed stats. |
| 🛠 **Developer tools** | Raw prompt inspector, chat template editor, tokenizer playground, tool-calling playground, side-by-side model comparison and per-file storage. |
| 🗣 **Frank by default** | The default prompt treats you like an adult: health, law, drugs and money are answered factually, without lectures. |
| ⚡️ **Siri & Shortcuts** | "Ask Pocketfire" from Shortcuts, Siri or a Home Screen quick action. |
| 🌗 **Feels native** | SwiftUI, Dark Mode, Dynamic Type, VoiceOver labels and haptics, with no web views anywhere. |

---

## 📱 The phone app

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/assets/screens-dark.png">
    <img src="docs/assets/screens-light.png" alt="Pocketfire screens: onboarding, a chat explaining a German letter, the model catalog, and the document library" width="100%">
  </picture>
</p>

<p align="center"><sub>Onboarding · Explaining a German letter offline · Picking a model that fits your iPhone · Your document library</sub></p>

**Getting it on your iPhone**

- **Join the TestFlight beta, free.** [Request an invite on Discord](#-join-the-beta) and install it with Apple's TestFlight app. No Mac needed.
- **Build it yourself, free.** Follow the [quick start](#-quick-start) below. Everything you need is in this repo.
- **App Store (coming soon).** A one-time purchase that funds development, with no subscription and no ads, ever.

**Recommended devices.** Any iPhone on iOS 18 works with the tiny models. For the 3–4B models that write really well, an iPhone with **8 GB of memory** (iPhone 15 Pro or newer) is the sweet spot. iPads with Apple silicon work too.

---

## 🧪 Join the beta

Pocketfire is in **public beta on TestFlight**, Apple's app for testing apps before they reach the App Store. Beta testers get new builds first and help decide what ships.

**How to get an invite**

1. **Join the [Pocketfire Discord](https://discord.gg/4T6mETUaSz).**
2. **Open `#testflight-access` and press Request access.** A short private form asks for the email address to send the invite to, your iPhone model and iOS version, what you'd use Pocketfire for, and whether you'll report bugs. Only Pocketfire's developer sees your answers. Your email is never posted in a channel.
3. **Watch your inbox.** When your invite is approved, Apple emails you. Install [TestFlight](https://apps.apple.com/app/testflight/id899247664) on your iPhone, open the email and tap **View in TestFlight**, then **Install**.
4. **Tell us what you find.** Use **Send Beta Feedback** in TestFlight (take a screenshot in the app to start one), or post in the Discord. Crashes, slow models and confusing screens are all useful.

You need an iPhone on **iOS 18 or later**. See [recommended devices](#-the-phone-app) for which models run well on yours. Places are limited, so requests are approved in batches. Read what the request form collects in the [beta request privacy notice](https://swaraj-khan.github.io/pocketfire/beta-privacy.html) and [terms](https://swaraj-khan.github.io/pocketfire/beta-terms.html).

### 🔥 Beta testers

The people testing Pocketfire before launch. Thank you!

<!-- BETA-TESTERS:START (add people with scripts/add-beta-tester.sh; only list people who asked to be shown) -->
<p><sub>Your profile could be first. See below.</sub></p>
<!-- BETA-TESTERS:END -->

**Want your profile here?** It's opt-in. Once you're testing, post your GitHub username in `#testflight-access` and say you'd like to be listed, or open a pull request that runs `scripts/add-beta-tester.sh <your-github-username>` (it updates this list and the website). Only your public GitHub avatar and username are shown, never your email or Discord details. Ask on Discord to be removed at any time.

---

## 🚀 Quick start

**You'll need:** a Mac with **Xcode 27**, an iPhone on **iOS 18+**, and a free Apple ID for signing.

```bash
# 1. Get the code and the project generator
git clone https://github.com/swaraj-khan/pocketfire.git
cd pocketfire
brew install xcodegen

# 2. MLX compiles Metal shaders, which needs Xcode's Metal Toolchain (one-time, ~800 MB)
xcodebuild -downloadComponent MetalToolchain

# 3. Tell Xcode who signs the app (this file is git-ignored)
cat > Config/Local.xcconfig <<'EOF'
DEVELOPMENT_TEAM = ABCDE12345                   // Xcode ▸ Settings ▸ Accounts ▸ Team ID
POCKETFIRE_BUNDLE_ID = com.yourname.pocketfire  // must be unique to you
EOF

# 4. Generate the Xcode project and open it
xcodegen generate
open Pocketfire.xcodeproj
```

5. Plug in your iPhone, select it as the run destination, and press **⌘R**.
6. In the app, download **Qwen3 1.7B** (about 1 GB), turn on airplane mode, and ask it anything. 🔥

> **Simulator note:** MLX needs a real Apple GPU, so the Simulator uses a stand-in engine with canned replies. That's handy for UI work, but use a physical iPhone to try real models.

**Run the tests**

```bash
cd Packages/PocketfireKit && swift test
```

---

## 🛠 How it works

```mermaid
flowchart LR
    subgraph Phone["📱 Your iPhone (nothing leaves this box)"]
        direction LR
        U["You type, attach a PDF,<br/>or snap a photo"] --> R["Attachment reader<br/>PDFKit · Vision OCR · DOCX"]
        R --> P["Prompt builder<br/>system prompt + history<br/>fitted to the context window"]
        U --> P
        P --> T["Tokenizer + chat template<br/>swift-transformers"]
        T --> M["MLX engine<br/>model on the GPU"]
        M -->|"tokens stream back"| F["Thinking filter"]
        F --> UI["SwiftUI chat"]
    end
    HF[("Hugging Face<br/>model files")] -. "one-time download" .-> M
```

1. **Pick a model.** The curated catalog (`catalog.json`) lists 32 MLX-format models. `DeviceProfile` estimates each one's memory use against your iPhone's budget and labels it *Runs well*, *Tight fit* or *Too large for this device*.
2. **Download once.** `ModelStore` pulls only the files MLX needs (weights, config, tokenizer and chat template) straight from Hugging Face. It writes them into a `.partial` folder and moves them into place only when every byte has arrived. Weights are excluded from iCloud backups. Gated models use *your* Hugging Face token, which is stored in the Keychain and sent only to huggingface.co.
3. **Read attachments locally.** PDFs go through PDFKit (with Vision text recognition for scans), Word files through a tiny built-in `.docx` reader, and photos through Vision's `RecognizeTextRequest`. The text goes into the prompt, and models that can see images also get the photo itself.
4. **Generate on the GPU.** `MLXReplyEngine` loads the model into unified memory with [mlx-swift-lm](https://github.com/ml-explore/mlx-swift-lm) and keeps it warm between messages. It checks `os_proc_available_memory()` before loading, and frees memory when iOS sends a memory warning.
5. **Stream it back.** Tokens stream into the chat as they're generated. Reasoning models' `<think>` blocks are filtered out, and you get real tokens/sec and time-to-first-token numbers.

**Built with:** Swift 6 (strict concurrency) · SwiftUI · Observation · [MLX Swift](https://github.com/ml-explore/mlx-swift) · [mlx-swift-lm](https://github.com/ml-explore/mlx-swift-lm) · [swift-transformers](https://github.com/huggingface/swift-transformers) · [VoiceComposer](https://github.com/ivan-magda/swift-voice-composer) · PDFKit · Vision · App Intents · Swift Testing · [XcodeGen](https://github.com/yonaskolb/XcodeGen)

---

## 🗺 Where the code lives

```text
pocketfire/
├── Pocketfire/                     # The iOS app
│   ├── App/                        # App entry, AppModel (state), persistence, Siri/Shortcuts, settings keys
│   ├── Engine/                     # 🔥 The AI: MLXReplyEngine, ModelStore (downloads), tokenizer bridge,
│   │                               #    architecture check, prompt/tokenizer tools, tool calling
│   ├── Adapters/                   # LoRA adapters and on-device fine-tuning
│   ├── Attachments/                # PDF/Word/photo readers (PDFKit, Vision OCR), document scanner, camera
│   ├── Features/
│   │   ├── Chats/                  # Chat list, chat screen, per-chat settings
│   │   ├── Models/                 # Catalog browser, Hugging Face search and model details
│   │   ├── DevTools/               # Raw prompt inspector, chat template editor, tokenizer playground
│   │   ├── Playground/             # Tool calling, model comparison, storage manager
│   │   ├── Translate/              # Translate any screen (Visual Intelligence, Action Button)
│   │   ├── Library/                # Saved documents
│   │   ├── Onboarding/             # First-launch experience
│   │   └── Settings/               # Settings, system prompt editor, Hugging Face token
│   ├── Mock/                       # Sample data for previews and screenshot "demo mode"
│   └── Resources/                  # Assets, privacy manifest, privacy policy
├── Packages/PocketfireKit/         # Swift package, testable without the app
│   ├── Sources/ModelHub/           # Catalog, device fit, Hugging Face client and search, config parsing
│   │   └── Resources/catalog.json  # ← the model list. Easiest place to contribute!
│   ├── Sources/DesignSystem/       # Colors, type, composer, message bubbles, model cards
│   └── Tests/                      # Swift Testing suites
├── Config/                         # Signing (your Local.xcconfig goes here)
├── docs/                           # Website (GitHub Pages) and README images
├── scripts/                        # Screenshot + banner generator
└── project.yml                     # XcodeGen spec (the .xcodeproj is generated from this)
```

---

## 🧭 Roadmap

**Done**

- [x] On-device chat with streaming, stop, regenerate, and edit & resend
- [x] Real model downloads from Hugging Face, with device-fit badges
- [x] Recommended models for your iPhone, and per-chat model switching
- [x] Model licenses shown (and accepted) before download
- [x] Photos, camera, PDFs, Word and text attachments, with on-device OCR
- [x] Document library
- [x] Siri, Shortcuts and a Home Screen quick action
- [x] Export chats as Markdown or JSON
- [x] 🎭 Personas: saved prompts with their own model, temperature and reply format, plus import and export
- [x] 🌿 Conversation branching: edit a message and switch between versions
- [x] 🧾 JSON mode with structured-output presets, and a validity check on every reply
- [x] 🔐 Face ID lock for the app and for individual chats
- [x] ✈️ Offline mode blocks Hugging Face requests and new speech model downloads
- [x] ⏳ Temporary chats, deleted when you leave them
- [x] 🛡 Privacy screen, "Why MLX?" onboarding, and an accuracy notice
- [x] ⬇️ Background downloads that pause, resume and verify every file's checksum
- [x] 🌡 Thermal indicator, cool-down suggestions and battery warnings for long replies
- [x] 🧠 Shorter context automatically when memory runs low
- [x] ⏱ Benchmark mode: one prompt across your models, tokens/sec recorded
- [x] 🌍 **Translate anything on screen**, offline with your own model: take a screenshot and tap *Translate with Pocketfire* in Visual Intelligence (no setup), or add a one-press Action Button popup (iOS 27). See Settings ▸ Translate any screen
- [x] 🚀 TestFlight uploads from GitHub Actions ([RELEASING.md](RELEASING.md))
- [x] 🔎 Hugging Face search and links for any MLX model, with an architecture check, memory estimate and other quantizations before download
- [x] 🎛 Top-p, Continue, raw prompt inspector, chat template editor, tokenizer playground, live memory and a "no network" indicator while generating
- [x] 📑 Document scanning with tables kept as tables, and one-tap photo prompts (caption, alt text, compare)
- [x] 🛠 Tool-calling playground, side-by-side model comparison and per-file storage management
- [x] 🧩 LoRA adapters from Hugging Face, and experimental on-device LoRA fine-tuning
- [x] 🎙 Voice input with on-device speech recognition

**Next**

- [ ] 🧷 Grammar-constrained JSON decoding (guaranteed-valid output)
- [ ] 💭 Thinking view: watch reasoning models think, collapsible
- [ ] 📤 Share extension: send text or a PDF to Pocketfire from any app
- [ ] 🧩 Widgets & Control Center quick ask
- [ ] 🔎 Semantic search across your whole library (on-device embeddings)

Want one of these? Comment on its issue, or grab it and open a PR.

---

## 🤝 Contributing

Pocketfire is built in the open, and **first-time contributors are genuinely welcome.** You don't need to be an ML expert. Most of the app is plain SwiftUI.

**Questions or ideas?** Join the [Pocketfire Discord](https://discord.gg/4T6mETUaSz) to get help, share feedback and [request a TestFlight invite](#-join-the-beta).

**Good ways to start:**

- 🟢 Pick an issue labelled [`good first issue`](https://github.com/swaraj-khan/pocketfire/labels/good%20first%20issue).
- 🧠 **Add a model:** a new entry in [`catalog.json`](Packages/PocketfireKit/Sources/ModelHub/Resources/catalog.json) is a 15-line PR. Test it on your phone and tell us the tokens/sec.
- 🌍 **Help translate:** set up a String Catalog and add your language. German is first on the list.
- 🐛 **Report a bug** with your iPhone model, the model you used and the console log.
- 🎨 **Design:** an app icon, onboarding polish, accessibility fixes.

Read **[CONTRIBUTING.md](CONTRIBUTING.md)** for setup, code style and how PRs are reviewed. By participating you agree to the [Code of Conduct](CODE_OF_CONDUCT.md).

---

## 🏕 Community

- 🧪 **[Discord](https://discord.gg/4T6mETUaSz):** chat, help and [TestFlight beta invites](#-join-the-beta)
- 💬 **[Discussions](https://github.com/swaraj-khan/pocketfire/discussions):** questions, ideas, show-and-tell (post your tokens/sec!)
- 🐛 **[Issues](https://github.com/swaraj-khan/pocketfire/issues):** bugs and feature requests
- 🔐 **[Security](SECURITY.md):** please report vulnerabilities privately
- 🌐 **[Website](https://swaraj-khan.github.io/pocketfire/)**

### Contributors

<a href="https://github.com/swaraj-khan/pocketfire/graphs/contributors">
  <img src="https://contrib.rocks/image?repo=swaraj-khan/pocketfire" alt="Contributors">
</a>

### Star history

<a href="https://star-history.com/#swaraj-khan/pocketfire&Date">
  <img src="https://api.star-history.com/svg?repos=swaraj-khan/pocketfire&type=Date" alt="Star history chart" width="600">
</a>

---

## 💖 Support the fire

Pocketfire is free and open source, and it will stay that way. If it helped you read a letter, pass an exam or keep a secret, consider:

- ⭐ **Starring the repo.** It's the single biggest thing that helps others find it.
- 💛 **[Sponsoring on GitHub](https://github.com/sponsors/swaraj-khan).** Sponsorships pay for test devices and time.
- 📣 **Telling a friend** who's ever hesitated before pasting something private into a chatbot.

---

## 🔐 Privacy

Pocketfire has **no servers**. It collects no analytics, keeps no crash logs of your chats and has no accounts. Conversations, documents and photos are stored only in the app's sandbox on your device. Pocketfire connects to Hugging Face for model searches, details, downloads and token checks.

Dictation runs entirely on your iPhone. Pocketfire never saves or uploads your audio. On iOS 26+, Pocketfire asks before downloading a speech model from Apple if your language needs one. Tap the mic again after setup to start dictating. Offline mode blocks new downloads, but iOS may retry a speech model download you already approved. See the [privacy policy](Pocketfire/Resources/PrivacyPolicy.md).

---

## 📜 License

Pocketfire is free software, licensed under the **[GNU Affero General Public License v3.0](LICENSE)**. You can use, study, share and improve it. If you distribute a modified version, or run it as a network service, you must share your source under the same license.

Pocketfire also grants an **additional permission (App Store exception)** so it can be distributed through app stores whose terms conflict with the AGPL. See [NOTICE](NOTICE) for the exact wording.

Model weights are **not** part of this repository. Each model is downloaded from Hugging Face under its own license (Apache 2.0, MIT, Gemma, Llama and others), which is shown in the app before you download.

## 🙏 Acknowledgements

Standing on the shoulders of giants: Apple's [MLX](https://github.com/ml-explore/mlx) team, [Hugging Face](https://huggingface.co) and the [mlx-community](https://huggingface.co/mlx-community) converters, and every lab that releases open weights: Qwen, Google, Meta, Mistral, Microsoft, DeepSeek, IBM, Liquid AI, Nous Research and Hugging Face.

<p align="center"><sub>Made with 🔥 in Germany, by someone who just wanted to read their mail.</sub></p>

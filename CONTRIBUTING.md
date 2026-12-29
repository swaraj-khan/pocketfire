# Contributing to Pocketfire 🔥

First off: **thank you.** Every star, bug report and pull request makes it easier for someone, somewhere, to get help without giving away their privacy.

You don't need to know anything about machine learning to contribute. Most of Pocketfire is everyday SwiftUI, and the AI engine itself is only a few hundred lines.

## Ways to help

| Effort | Idea |
|---|---|
| 2 minutes | ⭐ Star the repo · 🐛 report a bug · 💬 share your iPhone model and tokens/sec in [Discussions](https://github.com/swaraj-khan/pocketfire/discussions) |
| 30 minutes | 🧠 Add or test a model in the catalog · ✍️ improve the docs · 🌍 translate |
| An evening | 🟢 Take a [`good first issue`](https://github.com/swaraj-khan/pocketfire/labels/good%20first%20issue) · ♿️ fix an accessibility issue |
| A weekend | 🗺 Build something from the [roadmap](README.md#-roadmap): share extension, widgets, thinking view… |

Before starting something big, please **open an issue or discussion first** so we can agree on the approach. Nobody likes a 2,000-line PR that has to be redone.

## No iPhone? Start here

The logic in `Packages/PocketfireKit` builds and tests on a Mac by itself. You don't need XcodeGen, the Metal Toolchain, signing, a model or an iPhone:

```bash
git clone https://github.com/swaraj-khan/pocketfire.git
cd pocketfire/Packages/PocketfireKit
swift test
```

For everything else, set up the full app:

## Setting up

Follow the [quick start in the README](README.md#-quick-start). In short:

```bash
brew install xcodegen
xcodebuild -downloadComponent MetalToolchain      # one-time; MLX compiles Metal shaders
printf 'DEVELOPMENT_TEAM = YOURTEAMID\nPOCKETFIRE_BUNDLE_ID = com.yourname.pocketfire\n' > Config/Local.xcconfig
xcodegen generate && open Pocketfire.xcodeproj
```

- **The Xcode project is generated.** Edit `project.yml`, not the `.xcodeproj`, and run `xcodegen generate` after adding or removing files.
- **Signing is personal.** Your team and bundle ID go in `Config/Local.xcconfig`, which is git-ignored. Never commit it.
- **The Simulator uses a stub engine** with canned replies, because MLX needs a real GPU. Use it for UI work, and test model changes on a physical iPhone.
- **Demo mode** (Debug builds only) opens screens with sample data: `xcrun simctl launch booted com.swarajkhan.pocketfire -demo chat`. The screens are `onboarding`, `chats`, `chat`, `models`, `library` and `settings`.

## Adding a model to the catalog

The catalog is [`Packages/PocketfireKit/Sources/ModelHub/Resources/catalog.json`](Packages/PocketfireKit/Sources/ModelHub/Resources/catalog.json). A good model PR:

1. Uses an **MLX-format** repo, usually from [`mlx-community`](https://huggingface.co/mlx-community), 4-bit, whose `model_type` is supported by [mlx-swift-lm](https://github.com/ml-explore/mlx-swift-lm/tree/main/Libraries).
2. Has a **chat template** (in `tokenizer_config.json` or `chat_template.jinja`).
3. Sets `sizeBytes` to the sum of the files the app downloads (`.safetensors`, `.json`, tokenizer files).
4. Uses an accurate `license`, and `"requiresLicenseAcceptance": true` for Gemma, Llama and other custom licenses. Please avoid licenses that forbid commercial use.
5. Sets `"generalPurpose": true` only for everyday chat models. Coding and reasoning specialists leave it out, so onboarding never suggests them.
6. **Was tested on a real iPhone.** In the PR, say which device you used, whether it loaded, and the tokens/sec you saw.

Then run the tests: `cd Packages/PocketfireKit && swift test`.

## Code style

- **Swift 6 with strict concurrency.** No warnings, please. UI and app state are `@MainActor`.
- **SwiftUI and Observation** (`@Observable`), plus `async`/`await`. No Combine.
- 4-space indentation, `PascalCase` types and `camelCase` members. Avoid force unwrapping.
- Put pure logic in **PocketfireKit** where it can be unit tested, and keep views in the app.
- Use the **Swift Testing** framework (`@Test`, `#expect`) for new tests.
- Comment the *why*, not the *what*.
- **Privacy is a feature.** No analytics, no third-party SDKs that phone home, and no network calls except Hugging Face model downloads the user starts.

## Pull requests

1. Fork, then create a branch: `git checkout -b feature/thinking-view`.
2. Keep PRs focused. One feature or fix per PR.
3. Make sure `swift test` passes and the app builds with no new warnings.
4. Fill in the PR template, and add screenshots for UI changes (light and dark).
5. Be patient and kind. Reviews usually happen within a few days.

## License of contributions

Pocketfire is licensed under the [GNU AGPL v3](LICENSE) with an [App Store exception](NOTICE). By submitting a contribution, you agree that it's your own work and that it may be distributed under those same terms, including the App Store exception.

## Code of Conduct

This project follows the [Contributor Covenant](CODE_OF_CONDUCT.md). Be the kind of person you'd want to meet at a campfire. 🏕

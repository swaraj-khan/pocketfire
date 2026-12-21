# Summary

<!-- One or two sentences: what does this PR do? -->

## Why

<!-- Link the issue it closes, e.g. "Closes #12". Bigger changes need an issue or discussion first (see CONTRIBUTING.md). -->

Closes #

## Changes

<!-- The main changes, as a short list. -->

-

## Screenshots / recording

<!-- For UI changes: before and after, light and dark. For engine or model changes: a short recording from a real iPhone helps a lot. -->

# Checklist

Tick what you did. If an item doesn't apply, strike it through: `- [x] ~~item~~`.
Sections in a fold are only needed if your change touches that area.

## General

- [ ] I reviewed my own diff.
- [ ] One feature or fix per PR, nothing unrelated mixed in.
- [ ] `swift test` passes: `cd Packages/PocketfireKit && swift test`
- [ ] The app builds with **no new warnings** (Swift 6 strict concurrency).
- [ ] New logic lives in `PocketfireKit` where it can be tested, with Swift Testing tests (`@Test`, `#expect`).
- [ ] No force unwraps, no Combine. UI and app state stay `@MainActor`.
- [ ] Tricky parts have a comment that explains *why*.
- [ ] Added or removed files? I edited `project.yml`, ran `xcodegen generate`, and committed the updated `Pocketfire.xcodeproj`.
- [ ] No secrets or personal settings committed (`Config/Local.xcconfig`, Hugging Face tokens, team IDs, API keys).

## 🔐 Privacy (always)

Pocketfire's promise is that nothing leaves the device. Every PR keeps it.

- [ ] No new network calls. The only allowed one is a Hugging Face model download the user started.
- [ ] Still works with **Offline mode** on and in airplane mode (once a model is downloaded).
- [ ] No analytics, tracking or third-party SDKs that phone home.
- [ ] Chats, documents and photos are never logged with `privacy: .public` (only things like model IDs are).

## Testing

- [ ] Tried it in the Simulator (stub engine; fine for UI only).
- [ ] Tried it on a real iPhone. Device + iOS version:

<details>
<summary>📱 UI changes (click to expand)</summary>

- [ ] Screenshots above, in light **and** dark mode.
- [ ] Looks fine with a large Dynamic Type size.
- [ ] VoiceOver reads every new control with a clear label.
- [ ] Animations respect Reduce Motion.
- [ ] Works on a small iPhone (SE / mini) and on iPad.
- [ ] Demo mode still opens the screens you touched (`-demo chat`, `models`, `library`, …).

</details>

<details>
<summary>🔥 Engine, prompts or generation (click to expand)</summary>

For changes in `Pocketfire/Engine/`, sampling, chat templates, attachments, the thinking filter or anything that changes what the model sees or says.

- [ ] Tested on a **real iPhone**; MLX doesn't run in the Simulator.
- [ ] Tested with at least one small model (e.g. Qwen3 1.7B) and one reasoning model (e.g. Qwen 3 / DeepSeek R1).
- [ ] Tokens/sec and time-to-first-token before vs after:

  | Model | iPhone | Before | After |
  |---|---|---|---|
  |  |  |  |  |

- [ ] No crash when memory is low (big model, long chat, memory warning).
- [ ] Stop, regenerate and Continue still work.
- [ ] The Simulator stub engine (`StubReplyEngine`) still builds and still works for UI work.

</details>

<details>
<summary>🧠 Model catalog (`catalog.json`) (click to expand)</summary>

See "Adding a model to the catalog" in CONTRIBUTING.md.

- [ ] MLX-format repo (usually `mlx-community`), and its `model_type` is supported by mlx-swift-lm.
- [ ] It has a chat template.
- [ ] `sizeBytes` = the sum of the files the app downloads.
- [ ] `license` is correct. `requiresLicenseAcceptance: true` for Gemma, Llama and other custom licenses. No non-commercial licenses.
- [ ] `generalPurpose: true` only for everyday chat models.
- [ ] Loaded on a real iPhone. Device + tokens/sec:

</details>

<details>
<summary>🧩 New permissions, targets or extensions (click to expand)</summary>

For widgets, Share extensions, App Groups, new entitlements, or a new camera / mic / speech / photos permission.

- [ ] New targets and entitlements are in `project.yml`, not only in Xcode.
- [ ] Every new permission has a friendly usage text in `project.yml` that says the data stays on the iPhone (like the camera one).
- [ ] `PrivacyInfo.xcprivacy` is updated if you use a new required-reason API.
- [ ] README Quick start / CONTRIBUTING updated if setup or signing needs a new step (e.g. an App Group ID).
- [ ] A Release archive still builds (the TestFlight workflow archives every tag).

</details>

<details>
<summary>📚 Docs (click to expand)</summary>

- [ ] README updated if a user can see the change (features table, roadmap tick, screenshots).
- [ ] CONTRIBUTING / RELEASING updated if the dev workflow changed.

</details>

## License

- [ ] This is my own work, and I agree it's distributed under the [AGPL-3.0](https://github.com/swaraj-khan/pocketfire/blob/main/LICENSE) with the [App Store exception](https://github.com/swaraj-khan/pocketfire/blob/main/NOTICE).

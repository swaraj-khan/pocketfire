import DesignSystem
import SwiftUI

/// Settings ▸ Translate any screen: Visual Intelligence (no setup) and the optional one-press Shortcut.
struct TranslateSetupView: View {
    @Environment(AppModel.self) private var appModel
    @Environment(\.openURL) private var openURL

    private var isSupported: Bool {
        if #available(iOS 26.0, *) { true } else { false }
    }

    var body: some View {
        Form {
            Section {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Translate anything on your screen with your own downloaded model, offline. Then copy it, or ask Pocketfire about it.")
                        .foregroundStyle(Palette.textSecondary)
                    TranslationSnippetView(
                        original: "Gebrauchtes Fahrrad, 28 Zoll\n120 € VB",
                        translated: "Used bicycle, 28 inch\n€120 or best offer",
                        language: "English",
                        modelName: ScreenTranslator.translationModel(in: appModel)?.name ?? "Qwen3 0.6B"
                    )
                    .allowsHitTesting(false)
                    .background(Palette.surfaceRaised, in: .rect(cornerRadius: Metrics.cornerRadius))
                    .accessibilityHidden(true)
                }
            }

            if !isSupported {
                Section {
                    Label("Translating from screenshots needs iOS 26, and the one-press popup needs iOS 27.", systemImage: "exclamationmark.triangle")
                        .foregroundStyle(Palette.warning)
                }
            } else if appModel.installedModels.isEmpty {
                Section {
                    Label("Download a model first. Translations run on your iPhone.", systemImage: "arrow.down.circle")
                        .foregroundStyle(Palette.warning)
                }
            }

            Section {
                ExplainerRow(
                    symbol: "camera.viewfinder", title: "Take a screenshot",
                    text: "Press the side button and volume up together, in any app."
                )
                ExplainerRow(
                    symbol: "magnifyingglass", title: "Pick Pocketfire",
                    text: "In the search results under the screenshot, tap **Translate with Pocketfire**, or **Ask Pocketfire about this** to chat about it."
                )
                ExplainerRow(
                    symbol: "camera.aperture", title: "Works with the camera too",
                    text: "Point Visual Intelligence (Camera Control or the Action Button) at a sign, menu or letter."
                )
            } header: {
                Text("No setup needed")
            } footer: {
                Text("Pocketfire reads the text on your iPhone and translates it with your smallest downloaded model, fully offline. Pocketfire never keeps the screenshot.")
            }

            Section {
                ExplainerRow(
                    symbol: "1.circle.fill", title: "Create a shortcut",
                    text: "Open Shortcuts, tap **+** and add **Take Screenshot**, then Pocketfire's **Translate Screen**."
                )
                ExplainerRow(
                    symbol: "2.circle.fill", title: "Give it a button",
                    text: "**Action Button:** Settings ▸ Action Button ▸ Shortcut.\n**Back Tap:** Settings ▸ Accessibility ▸ Touch ▸ Back Tap.\n**Control Center:** add a Shortcut control."
                )
                Button("Open Shortcuts", systemImage: "square.2.layers.3d") {
                    if let url = URL(string: "shortcuts://create-shortcut") { openURL(url) }
                }
            } header: {
                Text("Optional: one press, popup over the app")
            } footer: {
                Text("One press shows the translation on top of the app you're using, without opening Pocketfire. Tap English in the Translate Screen action to pick another language.")
            }
        }
        .tint(Palette.ember)
        .scrollContentBackground(.hidden)
        .background(Palette.background)
        .navigationTitle("Translate any screen")
        .navigationBarTitleDisplayMode(.inline)
    }
}

#Preview("Translate setup") {
    NavigationStack { TranslateSetupView() }
        .environment(AppModel.preview())
}

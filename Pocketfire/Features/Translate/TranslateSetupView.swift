import DesignSystem
import SwiftUI

/// Settings ▸ Translate any screen: how to set up the Shortcut behind the translate popup.
struct TranslateSetupView: View {
    @Environment(AppModel.self) private var appModel
    @Environment(\.openURL) private var openURL

    private var isSupported: Bool {
        if #available(iOS 27.0, *) { true } else { false }
    }

    var body: some View {
        Form {
            Section {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Press a button in any app, and a translation of what's on screen pops up over it. Then copy it, or ask Pocketfire about it.")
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
                    Label("Translate Screen needs iOS 27 or later.", systemImage: "exclamationmark.triangle")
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
                    symbol: "1.circle.fill", title: "Create a shortcut",
                    text: "Open Shortcuts and tap **+**."
                )
                ExplainerRow(
                    symbol: "2.circle.fill", title: "Add Take Screenshot",
                    text: "Search the actions for **Take Screenshot** and add it."
                )
                ExplainerRow(
                    symbol: "3.circle.fill", title: "Add Translate Screen",
                    text: "Add Pocketfire's **Translate Screen** action. It uses the screenshot automatically. Tap **English** to choose another language."
                )
                ExplainerRow(
                    symbol: "4.circle.fill", title: "Give it a button",
                    text: "**Action Button:** Settings ▸ Action Button ▸ Shortcut.\n**Back Tap:** Settings ▸ Accessibility ▸ Touch ▸ Back Tap.\n**Control Center:** add a Shortcut control."
                )
                Button("Open Shortcuts", systemImage: "square.2.layers.3d") {
                    if let url = URL(string: "shortcuts://create-shortcut") { openURL(url) }
                }
            } header: {
                Text("Set it up once")
            } footer: {
                Text("Pocketfire uses your smallest downloaded model, so the popup appears quickly. The screenshot is read on your iPhone and never saved.")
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

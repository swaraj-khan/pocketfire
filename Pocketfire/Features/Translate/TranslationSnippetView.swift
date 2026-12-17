import AppIntents
import DesignSystem
import SwiftUI

/// The popup shown over another app after "Translate Screen". Buttons run intents, because closures
/// don't run inside snippets.
struct TranslationSnippetView: View {
    let original: String
    let translated: String
    let language: String
    let modelName: String

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 6) {
                Image(systemName: "character.bubble.fill")
                    .foregroundStyle(Palette.ember)
                    .accessibilityHidden(true)
                Text("Translated to \(language)")
                    .font(.pocketfireHeadline)
                    .lineLimit(1)
                Spacer(minLength: 0)
            }

            Text(translated.isEmpty ? String(localized: "The model didn't return a translation.") : translated)
                .font(.body)
                .lineLimit(14)
                .frame(maxWidth: .infinity, alignment: .leading)

            Text(original)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(3)

            Text("Translated on this iPhone by \(modelName). Check important details.")
                .font(.caption2)
                .foregroundStyle(.secondary)

            HStack(spacing: 10) {
                Button(intent: CopyTextIntent(text: translated)) {
                    Label("Copy", systemImage: "doc.on.doc")
                        .lineLimit(1)
                        .fixedSize()
                }
                Button(intent: AskAboutTextIntent(text: original)) {
                    Label("Ask about this", systemImage: "bubble.left.and.text.bubble.right")
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .frame(maxWidth: .infinity)
                }
            }
            .buttonStyle(.bordered)
            .tint(Palette.ember)
        }
        .padding()
    }
}

#Preview("Translation popup") {
    TranslationSnippetView(
        original: "Gebrauchtes Fahrrad, 28 Zoll\nGuter Zustand, nur Abholung\n120 € VB",
        translated: "Used bicycle, 28 inch\nGood condition, pickup only\n€120 or best offer",
        language: "English",
        modelName: "Qwen3 0.6B"
    )
}

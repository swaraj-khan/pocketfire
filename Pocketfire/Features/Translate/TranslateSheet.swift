import DesignSystem
import SwiftUI

/// Asks the app to show the Translate sheet for some text.
struct TranslateRequest: Identifiable, Equatable {
    let id = UUID()
    let text: String
}

/// Translates text from the screen with the smallest downloaded model, streaming the result.
/// Shown when someone picks "Translate with Pocketfire" in Visual Intelligence.
struct TranslateSheet: View {
    @Environment(AppModel.self) private var appModel
    @Environment(\.dismiss) private var dismiss
    @AppStorage("translateLanguage") private var language = "English"

    let text: String

    @State private var translated = ""
    @State private var isTranslating = false
    @State private var errorMessage: String?
    @State private var showOriginal = false
    @State private var copied = false

    static let languages = [
        "English", "German", "French", "Spanish", "Italian", "Portuguese", "Dutch", "Polish", "Turkish",
        "Arabic", "Hindi", "Chinese", "Japanese", "Korean", "Russian", "Ukrainian",
    ]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    translationCard
                    originalCard
                    actions
                }
                .padding()
            }
            .background(Palette.background)
            .navigationTitle("Translate")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .tint(Palette.ember)
        .task(id: language) { await translate() }
    }

    private var translationCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: "character.bubble.fill")
                    .foregroundStyle(Palette.ember)
                    .accessibilityHidden(true)
                Menu {
                    Picker("Translate into", selection: $language) {
                        ForEach(Self.languages, id: \.self) { Text($0).tag($0) }
                    }
                } label: {
                    HStack(spacing: 4) {
                        Text("Translated to \(language)")
                            .font(.pocketfireHeadline)
                            .foregroundStyle(Palette.textPrimary)
                        Image(systemName: "chevron.down")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Palette.ember)
                    }
                }
                .accessibilityLabel("Translate into \(language)")
                .disabled(isTranslating)
                Spacer(minLength: 0)
                if isTranslating { ProgressView() }
            }
            if let errorMessage {
                Text(errorMessage)
                    .foregroundStyle(Palette.danger)
            } else if translated.isEmpty {
                Text(isTranslating ? "Translating on your iPhone…" : "")
                    .foregroundStyle(Palette.textSecondary)
            } else {
                Text(translated)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            if let model = ScreenTranslator.translationModel(in: appModel) {
                Text("Translated offline by \(model.name). Check important details.")
                    .font(.caption)
                    .foregroundStyle(Palette.textSecondary)
            }
        }
        .padding()
        .background(Palette.surface, in: .rect(cornerRadius: Metrics.cornerRadius, style: .continuous))
    }

    private var originalCard: some View {
        DisclosureGroup(isExpanded: $showOriginal) {
            Text(text)
                .font(.subheadline)
                .foregroundStyle(Palette.textSecondary)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 6)
        } label: {
            Text("Text from the screen")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Palette.textPrimary)
        }
        .padding()
        .background(Palette.surface, in: .rect(cornerRadius: Metrics.cornerRadius, style: .continuous))
    }

    private var actions: some View {
        HStack(spacing: 10) {
            Button {
                UIPasteboard.general.string = translated
                copied = true
            } label: {
                Label(copied ? "Copied" : "Copy", systemImage: copied ? "checkmark" : "doc.on.doc")
                    .lineLimit(1)
                    .fixedSize()
            }
            .buttonStyle(.bordered)
            .disabled(translated.isEmpty || isTranslating)

            Button {
                let prompt = ScreenTranslator.askPrompt(original: text)
                dismiss()
                appModel.requestNewChat(prompt: prompt)
            } label: {
                Label("Ask about this", systemImage: "bubble.left.and.text.bubble.right")
                    .lineLimit(1)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
        }
        .controlSize(.large)
    }

    /// Streams the translation. Runs again when the language changes; leaving the sheet cancels it.
    private func translate() async {
        translated = ""
        errorMessage = nil
        copied = false
        isTranslating = true
        defer { isTranslating = false }
        do {
            try await ScreenTranslator.translate(text, into: language, appModel: appModel) { soFar in
                translated = soFar
            }
        } catch is CancellationError {
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

#Preview("Translate sheet") {
    Color.clear.sheet(isPresented: .constant(true)) {
        TranslateSheet(text: "Gebrauchtes Fahrrad, 28 Zoll\nGuter Zustand, nur Abholung\n120 € VB")
    }
    .environment(AppModel.preview())
}

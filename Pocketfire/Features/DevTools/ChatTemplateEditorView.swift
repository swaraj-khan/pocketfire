import DesignSystem
import ModelHub
import SwiftUI

/// Edit the Jinja chat template a model uses to turn a conversation into its prompt, with a live
/// preview on a sample chat. Saved templates are used for every chat with this model.
struct ChatTemplateEditorView: View {
    @Environment(AppModel.self) private var appModel
    let model: CatalogModel

    @State private var text = ""
    @State private var bundled: String?
    @State private var saved: String?
    @State private var preview: PromptTools.RenderedPrompt?
    @State private var previewError: String?
    /// The text the preview (or its error) was rendered from. Saving waits until it matches the editor,
    /// so a broken edit can't be saved in the moment before its preview catches up.
    @State private var previewedText: String?
    @State private var saveError: String?
    @State private var loaded = false
    @State private var confirmDiscard = false
    @Environment(\.dismiss) private var dismiss

    private var folder: URL { appModel.modelStore.folder(for: model.id) }
    private var isCustom: Bool { saved != nil }
    private var hasChanges: Bool { text != (saved ?? bundled ?? "") }

    var body: some View {
        Form {
            Section {
                TextEditor(text: $text)
                    .font(.system(.footnote, design: .monospaced))
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .frame(minHeight: 260)
                    // Grows with the text so the page scrolls as one, instead of a scroll view inside a scroll view.
                    .scrollDisabled(true)
                    .accessibilityLabel("Chat template")
            } header: {
                Text(isCustom ? "Your template" : "Model's template")
            } footer: {
                Text("Jinja, the format Hugging Face models use. It receives `messages`, `add_generation_prompt` and the model's special tokens. A broken template stops replies, so check the preview before saving.")
            }

            Section("Preview") {
                if let previewError {
                    Label(previewError, systemImage: "exclamationmark.triangle")
                        .font(.footnote)
                        .foregroundStyle(Palette.danger)
                } else if let preview {
                    Text(preview.text)
                        .font(.system(.caption, design: .monospaced))
                        .textSelection(.enabled)
                    LabeledContent("Tokens", value: preview.tokenCount.formatted())
                } else {
                    ProgressView()
                }
            }

            Section {
                if isCustom {
                    Button("Use the model's template", systemImage: "arrow.uturn.backward", role: .destructive) {
                        ChatTemplateStore.remove(for: model.id)
                        saved = nil
                        text = bundled ?? ""
                    }
                } else if hasChanges {
                    Button("Discard changes", systemImage: "arrow.uturn.backward") { text = bundled ?? "" }
                }
            }
        }
        .navigationTitle("Chat template")
        .navigationBarTitleDisplayMode(.inline)
        // Leaving with unsaved edits asks first.
        .navigationBarBackButtonHidden(hasChanges)
        .toolbar {
            if hasChanges {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { confirmDiscard = true }
                }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("Save", action: save)
                    .disabled(!hasChanges || previewedText != text || previewError != nil || text.isEmpty)
            }
        }
        .alert("Discard your changes?", isPresented: $confirmDiscard) {
            Button("Discard changes", role: .destructive) { dismiss() }
            Button("Keep editing", role: .cancel) {}
        } message: {
            Text("Your edits to this template haven't been saved.")
        }
        .alert(
            "Couldn't save",
            isPresented: Binding(get: { saveError != nil }, set: { if !$0 { saveError = nil } })
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(saveError ?? "")
        }
        .task { load() }
        .task(id: text) { await renderPreview() }
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        bundled = PromptTools.bundledTemplate(folder: folder)
        saved = ChatTemplateStore.template(for: model.id)
        text = saved ?? bundled ?? ""
    }

    private func renderPreview() async {
        guard loaded, (try? await Task.sleep(for: .milliseconds(300))) != nil else { return }
        let rendering = text
        do {
            preview = try await PromptTools.render(
                messages: PromptTools.sampleMessages, folder: folder, template: rendering.isEmpty ? nil : rendering
            )
            previewError = nil
        } catch {
            preview = nil
            previewError = error.localizedDescription
        }
        previewedText = rendering
    }

    private func save() {
        do {
            // Saving the model's own template unchanged is the same as having no override.
            if text == bundled {
                ChatTemplateStore.remove(for: model.id)
                saved = nil
            } else {
                try ChatTemplateStore.save(text, for: model.id)
                saved = text
            }
        } catch {
            saveError = error.localizedDescription
        }
    }
}

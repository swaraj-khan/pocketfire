import DesignSystem
import SwiftUI

/// Shows the exact text a model reads for the next reply in a chat: system prompt, the history that
/// fits the context window, and the chat template's special tokens.
struct PromptInspectorView: View {
    @Environment(\.dismiss) private var dismiss
    let request: ReplyRequest

    @State private var rendered: PromptTools.RenderedPrompt?
    @State private var errorMessage: String?
    @State private var copied = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if let rendered {
                        HStack(spacing: 16) {
                            stat("Prompt", "\(rendered.tokenCount.formatted()) tokens")
                            stat("Reply up to", "\(request.maxTokens.formatted()) tokens")
                            stat("Context limit", "\(request.contextTokens.formatted()) tokens")
                        }
                        if !request.images.isEmpty {
                            Label("\(request.images.count) photo(s) are added by the model's image processor and aren't shown here.", systemImage: "photo")
                                .font(.footnote)
                                .foregroundStyle(Palette.textSecondary)
                        }
                        if ChatTemplateStore.template(for: request.modelID) != nil {
                            Label("Uses your custom chat template.", systemImage: "curlybraces")
                                .font(.footnote)
                                .foregroundStyle(Palette.ember)
                        }
                        Text("Context limit is what Pocketfire gives this model on this iPhone, which can be less than the model supports.")
                            .font(.caption)
                            .foregroundStyle(Palette.textSecondary)
                        Text(rendered.text)
                            .font(.system(.caption, design: .monospaced))
                            .foregroundStyle(Palette.textPrimary)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(12)
                            .background(Palette.surface, in: .rect(cornerRadius: Metrics.smallCornerRadius))
                    } else if let errorMessage {
                        ContentUnavailableView("Can't show the prompt", systemImage: "exclamationmark.triangle", description: Text(errorMessage))
                    } else {
                        ProgressView().frame(maxWidth: .infinity)
                    }
                }
                .padding(Metrics.padding)
            }
            .background(Palette.background)
            .navigationTitle("Raw prompt")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button(copied ? "Copied" : "Copy", systemImage: copied ? "checkmark" : "doc.on.doc") {
                        UIPasteboard.general.string = rendered?.text
                        copied = true
                    }
                    .disabled(rendered == nil)
                }
            }
        }
        .task { await render() }
    }

    private func stat(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption).foregroundStyle(Palette.textSecondary)
            Text(value).font(.pocketfireStat).foregroundStyle(Palette.textPrimary)
        }
        .accessibilityElement(children: .combine)
    }

    private func render() async {
        do {
            rendered = try await PromptTools.render(
                messages: request.templateMessages, folder: request.folder,
                template: ChatTemplateStore.template(for: request.modelID)
            )
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

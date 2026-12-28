import DesignSystem
import ModelHub
import SwiftUI

/// The LoRA adapters for one model: choose which one is used, download one from Hugging Face, or train
/// a new one on the iPhone.
struct AdaptersView: View {
    @Environment(AppModel.self) private var appModel
    let model: CatalogModel

    @State private var showDownload = false
    @State private var adapterToDelete: LoRAAdapter?

    private var adapters: [LoRAAdapter] { appModel.adapters(for: model) }
    private var activeID: UUID? { appModel.activeAdapter(for: model)?.id }

    var body: some View {
        List {
            Section {
                Button {
                    appModel.setActiveAdapter(nil, for: model)
                } label: {
                    HStack(spacing: 12) {
                        selectionMark(isActive: activeID == nil)
                        rowText(title: "None", detail: "The model as downloaded")
                        Spacer()
                    }
                    .contentShape(.rect)
                }
                .accessibilityAddTraits(activeID == nil ? .isSelected : [])
                ForEach(adapters) { adapter in
                    HStack(spacing: 12) {
                        // The circle turns the adapter on; the rest of the row opens its details.
                        Button {
                            appModel.setActiveAdapter(activeID == adapter.id ? nil : adapter, for: model)
                        } label: {
                            selectionMark(isActive: activeID == adapter.id)
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel(activeID == adapter.id ? "Turn off \(adapter.name)" : "Use \(adapter.name)")
                        .accessibilityAddTraits(activeID == adapter.id ? .isSelected : [])
                        NavigationLink {
                            AdapterDetailView(adapterID: adapter.id, model: model)
                        } label: {
                            rowText(title: adapter.name, detail: detail(for: adapter))
                        }
                    }
                    .swipeActions {
                        Button("Delete", systemImage: "trash", role: .destructive) { adapterToDelete = adapter }
                            .tint(Palette.danger)
                    }
                    .contextMenu {
                        Button("Delete", systemImage: "trash", role: .destructive) { adapterToDelete = adapter }
                    }
                }
            } header: {
                Text("Use with \(model.name)")
            } footer: {
                Text("Tap the circle to use an adapter, or the adapter to see its examples and settings and change its strength. An adapter is a small add-on (usually a few MB) that changes how the model writes, such as a style, a tone or a task. It applies to every chat with this model, and only works with the exact model it was made for.")
            }

            Section {
                Button("Download from Hugging Face", systemImage: "arrow.down.circle") { showDownload = true }
                if appModel.canFineTune(model) {
                    NavigationLink {
                        FineTuneView(model: model)
                    } label: {
                        Label("Train a new adapter", systemImage: "wand.and.sparkles")
                    }
                }
            } footer: {
                if appModel.canFineTune(model) {
                    Text("Training is experimental: it takes a few minutes, warms up the iPhone and works best with a small model and 10 or more examples.")
                } else if model.has(.vision) {
                    Text("Training on the iPhone is available for text models.")
                } else {
                    Text("Training on the iPhone is available for models up to \(ByteCountFormatter.string(fromByteCount: AppModel.maxFineTuneBytes, countStyle: .file)).")
                }
            }
        }
        .navigationTitle("Adapters")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showDownload) {
            AdapterDownloadSheet(model: model)
        }
        .confirmationDialog(
            "Delete \(adapterToDelete?.name ?? "")?",
            isPresented: Binding(get: { adapterToDelete != nil }, set: { if !$0 { adapterToDelete = nil } }),
            titleVisibility: .visible
        ) {
            Button("Delete", role: .destructive) {
                if let adapterToDelete { appModel.deleteAdapter(adapterToDelete) }
            }
        } message: {
            Text(adapterToDelete.map { if case .trainedOnDevice = $0.source { "Adapters trained on this iPhone can't be downloaded again." } else { "You can download it again later." } } ?? "")
        }
    }

    private func detail(for adapter: LoRAAdapter) -> String {
        let size = ByteCountFormatter.string(fromByteCount: AdapterStore.size(of: adapter.id), countStyle: .file)
        let strength = adapter.effectiveStrength < 1
            ? " · \(adapter.effectiveStrength.formatted(.percent.precision(.fractionLength(0)))) strength"
            : ""
        return "\(adapter.sourceLabel) · \(size)\(strength)"
    }

    private func selectionMark(isActive: Bool) -> some View {
        Image(systemName: isActive ? "checkmark.circle.fill" : "circle")
            .font(.title3)
            .foregroundStyle(isActive ? Palette.ember : Palette.textSecondary)
            .frame(minWidth: 28, minHeight: 28)
            .contentShape(.rect)
    }

    private func rowText(title: String, detail: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).foregroundStyle(Palette.textPrimary)
            Text(detail).font(.caption).foregroundStyle(Palette.textSecondary)
        }
    }
}

/// Paste a Hugging Face adapter repo to download it for a model.
private struct AdapterDownloadSheet: View {
    @Environment(AppModel.self) private var appModel
    @Environment(\.dismiss) private var dismiss
    let model: CatalogModel

    @State private var text = ""
    @State private var isDownloading = false
    @State private var errorMessage: String?

    private var repo: String? { RepoReference.parse(text) }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("org/adapter-name", text: $text)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                } header: {
                    Text("Adapter on Hugging Face")
                } footer: {
                    Text("A LoRA adapter trained for **\(model.id)**, in MLX (adapters.safetensors) or PEFT (adapter_model.safetensors) format. An adapter made for a different model won't load.")
                }
                if let errorMessage {
                    Section {
                        Label(errorMessage, systemImage: "exclamationmark.triangle")
                            .foregroundStyle(Palette.danger)
                    }
                }
            }
            .navigationTitle("Download adapter")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if isDownloading {
                        ProgressView()
                    } else {
                        Button("Download", action: download).disabled(repo == nil)
                    }
                }
            }
        }
        .tint(Palette.ember)
        .presentationDetents([.medium])
    }

    private func download() {
        guard let repo else { return }
        isDownloading = true
        errorMessage = nil
        Task {
            do {
                let result = try await appModel.downloadAdapter(repo: repo, for: model)
                if let other = result.otherBaseModel {
                    // Kept, but not turned on: it would make every reply fail.
                    errorMessage = "Downloaded, but it says it was made for \(other), not \(model.id). It's in the list but turned off. Turn it on only if you know it fits."
                } else {
                    dismiss()
                }
            } catch HuggingFaceError.gated {
                errorMessage = "Hugging Face didn't share \(repo). Check the name, or add your access token in Settings for private repos."
            } catch {
                errorMessage = error.localizedDescription
            }
            isDownloading = false
        }
    }
}

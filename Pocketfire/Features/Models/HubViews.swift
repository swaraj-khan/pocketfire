import DesignSystem
import ModelHub
import SwiftUI

/// Navigation value for a Hugging Face repo that may not be in the catalog yet.
struct HubRoute: Hashable {
    let repo: String
}

/// Hugging Face search results shown under the staff picks while searching.
struct HubSearchSection: View {
    @Environment(AppModel.self) private var appModel
    @AppStorage(NetworkPolicy.offlineModeKey) private var offlineMode = false
    let query: String

    @State private var results: [HubModelSummary] = []
    @State private var isSearching = false
    @State private var failed = false

    private var trimmedQuery: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("On Hugging Face")
                    .font(.pocketfireHeadline)
                    .foregroundStyle(Palette.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                if isSearching { ProgressView() }
            }
            .padding(.top, 12)

            if offlineMode {
                note("Offline mode is on, so Pocketfire can't search Hugging Face.", icon: "wifi.slash")
            } else if failed {
                note("Couldn't reach Hugging Face. Check your connection.", icon: "exclamationmark.triangle")
            } else if !isSearching && results.isEmpty {
                note("No MLX models match \u{201C}\(trimmedQuery)\u{201D} in mlx-community.", icon: "magnifyingglass")
            }
            ForEach(results) { result in
                NavigationLink(value: HubRoute(repo: result.id)) {
                    HubResultRow(result: result, isAdded: appModel.catalog.model(id: result.id) != nil)
                }
                .buttonStyle(.plain)
            }
            if !results.isEmpty {
                Text("Results from mlx-community. Pocketfire checks each model's architecture before you download it.")
                    .font(.footnote)
                    .foregroundStyle(Palette.textSecondary)
            }
        }
        .task(id: trimmedQuery) { await search() }
    }

    private func note(_ text: String, icon: String) -> some View {
        Label(text, systemImage: icon)
            .font(.footnote)
            .foregroundStyle(Palette.textSecondary)
    }

    private func search() async {
        guard trimmedQuery.count >= 2, !offlineMode else {
            results = []
            return
        }
        // Wait for typing to pause before searching.
        guard (try? await Task.sleep(for: .milliseconds(400))) != nil else { return }
        isSearching = true
        failed = false
        defer { isSearching = false }
        do {
            results = try await HuggingFaceClient().searchModels(query: trimmedQuery)
        } catch is CancellationError {
        } catch let error as URLError where error.code == .cancelled {
        } catch {
            results = []
            failed = true
        }
    }
}

private struct HubResultRow: View {
    let result: HubModelSummary
    let isAdded: Bool

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(result.name)
                    .font(.pocketfireHeadline)
                    .foregroundStyle(Palette.textPrimary)
                    .lineLimit(2)
                HStack(spacing: 8) {
                    if let quantization = ModelVariants.quantizationLabel(ofName: result.name) {
                        Text(quantization)
                    }
                    if let downloads = result.downloads {
                        Label(downloads.formatted(.number.notation(.compactName)), systemImage: "arrow.down.circle")
                    }
                }
                .font(.caption)
                .foregroundStyle(Palette.textSecondary)
            }
            Spacer()
            if isAdded {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(Palette.success)
                    .accessibilityLabel("Added")
            }
            Image(systemName: "chevron.right")
                .font(.caption.weight(.semibold))
                .foregroundStyle(Palette.textSecondary)
                .accessibilityHidden(true)
        }
        .pocketfireCard()
        .accessibilityElement(children: .combine)
    }
}

/// Paste a Hugging Face link or `org/name` to look at any MLX model.
struct AddModelSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    let onOpen: (String) -> Void

    private var repo: String? { RepoReference.parse(text) }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("huggingface.co/mlx-community/…", text: $text)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                        .submitLabel(.go)
                        .onSubmit(open)
                    if let clipboard = UIPasteboard.general.string.flatMap(RepoReference.parse), text.isEmpty {
                        Button("Paste \(clipboard)", systemImage: "doc.on.clipboard") { text = clipboard }
                    }
                } header: {
                    Text("Model link")
                } footer: {
                    Text("Paste a link to an MLX model on Hugging Face, or type its name like **mlx-community/Qwen3-1.7B-4bit**. Pocketfire checks that it can run the model before you download anything.")
                }
            }
            .navigationTitle("Add a model")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Check", action: open)
                        .disabled(repo == nil)
                }
            }
        }
        .tint(Palette.ember)
        .presentationDetents([.medium])
    }

    private func open() {
        guard let repo else { return }
        dismiss()
        onOpen(repo)
    }
}

/// Loads a repo's details and shows them in the model detail screen, with the compatibility check.
struct HubModelView: View {
    @Environment(AppModel.self) private var appModel
    let repo: String

    @State private var inspection: RepoInspection?
    @State private var errorMessage: String?
    /// Uncensored or adult model (`ContentPolicy`): no details, no download, nothing to retry.
    @State private var isBlocked = false

    var body: some View {
        Group {
            if isBlocked {
                ContentUnavailableView(
                    "This model isn't available in Pocketfire",
                    systemImage: "nosign",
                    description: Text("Pocketfire doesn't offer uncensored or adult models.")
                )
            } else if let inspection {
                ModelDetailView(model: appModel.catalog.model(id: repo) ?? inspection.model, inspection: inspection)
            } else if let errorMessage {
                ContentUnavailableView {
                    Label("Can't use this model", systemImage: "exclamationmark.triangle")
                } description: {
                    Text(errorMessage)
                } actions: {
                    Button("Try again") { Task { await load() } }
                        .buttonStyle(.borderedProminent)
                }
            } else {
                ProgressView("Checking \(repo)…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background(Palette.background)
        .navigationTitle(repo.split(separator: "/").last.map(String.init) ?? repo)
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
    }

    private func load() async {
        guard inspection == nil, !isBlocked else { return }
        errorMessage = nil
        do {
            inspection = try await RepoInspection.load(repo: repo, appModel: appModel)
        } catch is ContentPolicy.BlockedError {
            isBlocked = true
        } catch HuggingFaceError.gated {
            // Hugging Face answers the same way for private, gated and missing repos.
            errorMessage = "Hugging Face didn't share \(repo). Check the name. If it's a gated model, accept its terms on Hugging Face, then add your access token in Settings ▸ Hugging Face."
        } catch HuggingFaceError.notFound {
            errorMessage = "There's no model called \(repo) on Hugging Face."
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

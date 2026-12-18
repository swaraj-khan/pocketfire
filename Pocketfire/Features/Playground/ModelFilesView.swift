import DesignSystem
import ModelHub
import SwiftUI

/// The files of a downloaded model with their sizes. Files the model doesn't need to run (model cards,
/// unused configs) can be deleted one by one.
struct ModelFilesView: View {
    @Environment(AppModel.self) private var appModel
    let model: CatalogModel

    @State private var files: [ModelStore.StoredFile] = []
    @State private var fileToDelete: ModelStore.StoredFile?
    @State private var errorMessage: String?

    private var total: Int64 { files.reduce(0) { $0 + $1.bytes } }

    var body: some View {
        List {
            Section {
                LabeledContent("Total", value: format(total))
                LabeledContent("Files", value: files.count.formatted())
            }
            Section {
                ForEach(files) { file in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(file.name)
                                .font(.system(.subheadline, design: .monospaced))
                                .lineLimit(1)
                                .truncationMode(.middle)
                            Text(file.isNeeded ? "Needed to run" : "Optional")
                                .font(.caption)
                                .foregroundStyle(file.isNeeded ? Palette.textSecondary : Palette.ember)
                        }
                        Spacer()
                        Text(format(file.bytes))
                            .font(.pocketfireStat)
                            .foregroundStyle(Palette.textSecondary)
                    }
                    .accessibilityElement(children: .combine)
                    .swipeActions {
                        if !file.isNeeded {
                            Button("Delete", systemImage: "trash", role: .destructive) { fileToDelete = file }
                                .tint(Palette.danger)
                        }
                    }
                    .contextMenu {
                        if !file.isNeeded {
                            Button("Delete", systemImage: "trash", role: .destructive) { fileToDelete = file }
                        }
                    }
                }
            } header: {
                Text("Files")
            } footer: {
                Text("Weights, configs and tokenizer files are needed to run the model. Optional files can be swiped away to save space.")
            }
        }
        .navigationTitle("Files")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear(perform: reload)
        .confirmationDialog(
            "Delete \(fileToDelete?.name ?? "")?",
            isPresented: Binding(get: { fileToDelete != nil }, set: { if !$0 { fileToDelete = nil } }),
            titleVisibility: .visible
        ) {
            Button("Delete", role: .destructive) {
                if let fileToDelete { delete(fileToDelete) }
            }
        } message: {
            Text("The model still runs without it.")
        }
        .alert(
            "Couldn't delete",
            isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(errorMessage ?? "")
        }
    }

    private func format(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }

    private func reload() {
        files = appModel.modelStore.files(for: model.id)
    }

    private func delete(_ file: ModelStore.StoredFile) {
        do {
            try appModel.deleteFile(named: file.name, of: model)
        } catch {
            errorMessage = error.localizedDescription
        }
        reload()
    }
}

/// Every downloaded model with its size on disk, leading to its files.
struct StorageManagerView: View {
    @Environment(AppModel.self) private var appModel

    var body: some View {
        List {
            if appModel.installedModels.isEmpty {
                Text("No models downloaded.").foregroundStyle(Palette.textSecondary)
            }
            ForEach(appModel.installedModels) { model in
                NavigationLink {
                    ModelFilesView(model: model)
                } label: {
                    LabeledContent(model.name) {
                        Text(ByteCountFormatter.string(fromByteCount: appModel.modelStore.sizeOnDisk(modelID: model.id), countStyle: .file))
                            .font(.pocketfireStat)
                    }
                }
            }
            let unfinished = appModel.catalog.models.filter { appModel.hasPartialDownload($0) && appModel.state(for: $0) != .installed }
            if !unfinished.isEmpty {
                Section {
                    ForEach(unfinished) { model in
                        LabeledContent(model.name) {
                            Text(ByteCountFormatter.string(fromByteCount: appModel.modelStore.partialDownloadBytes(modelID: model.id), countStyle: .file))
                                .font(.pocketfireStat)
                        }
                    }
                } header: {
                    Text("Unfinished downloads")
                } footer: {
                    Text("Resume or remove these from each model's page in Models.")
                }
            }
        }
        .navigationTitle("Manage storage")
        .navigationBarTitleDisplayMode(.inline)
    }
}

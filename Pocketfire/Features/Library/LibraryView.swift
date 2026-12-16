import DesignSystem
import SwiftUI

/// Documents saved for later. Each one is read on import; tapping it starts a chat with it attached.
struct LibraryView: View {
    @Environment(AppModel.self) private var appModel
    @State private var isImporting = false
    @State private var readingCount = 0
    @State private var importError: String?

    var body: some View {
        NavigationStack {
            content
                .background(Palette.background)
                .navigationTitle("Library")
                .toolbar {
                    ToolbarItem(placement: .primaryAction) {
                        Button("Import", systemImage: "plus") { isImporting = true }
                    }
                }
                .fileImporter(
                    isPresented: $isImporting,
                    allowedContentTypes: AttachmentReader.fileTypes,
                    allowsMultipleSelection: true,
                    onCompletion: handleImport
                )
                .alert(
                    "Import failed",
                    isPresented: Binding(get: { importError != nil }, set: { if !$0 { importError = nil } })
                ) {
                    Button("OK", role: .cancel) {}
                } message: {
                    Text(importError ?? "")
                }
        }
    }

    @ViewBuilder
    private var content: some View {
        if appModel.documents.isEmpty && readingCount == 0 {
            ContentUnavailableView {
                Label("Chat with your documents", systemImage: "books.vertical")
            } description: {
                Text("Save PDFs, Word files, notes or photos here, then tap one to ask questions about it. Everything is read on this iPhone.")
            } actions: {
                Button("Import documents") { isImporting = true }
                    .buttonStyle(.borderedProminent)
            }
        } else {
            List {
                Section {
                    if readingCount > 0 {
                        HStack(spacing: 12) {
                            ProgressView()
                            Text(readingCount == 1 ? "Reading 1 file…" : "Reading \(readingCount) files…")
                                .foregroundStyle(Palette.textSecondary)
                        }
                        .listRowBackground(Palette.surface)
                    }
                    ForEach(appModel.documents) { document in
                        Button {
                            appModel.requestNewChat(attachments: [document])
                        } label: {
                            DocumentRow(document: document)
                        }
                        .listRowBackground(Palette.surface)
                        .accessibilityHint("Starts a chat about this document")
                    }
                    .onDelete { appModel.deleteDocuments(atOffsets: $0) }
                } footer: {
                    Text("Tap a document to chat about it. Long documents are cut to what the model can read at once.")
                }
            }
            .scrollContentBackground(.hidden)
        }
    }

    private func handleImport(_ result: Result<[URL], Error>) {
        switch result {
        case .success(let urls):
            for url in urls {
                readingCount += 1
                Task {
                    defer { readingCount -= 1 }
                    do {
                        let document = try await AttachmentReader.read(fileAt: url)
                        withAnimation { appModel.documents.insert(document, at: 0) }
                    } catch {
                        importError = error.localizedDescription
                    }
                }
            }
        case .failure(let error):
            importError = error.localizedDescription
        }
    }
}

private struct DocumentRow: View {
    let document: Attachment

    var body: some View {
        HStack(spacing: 12) {
            if document.kind == .image {
                AttachmentThumbnail(url: document.imageURL)
                    .frame(width: 36, height: 36)
                    .clipShape(.rect(cornerRadius: 6, style: .continuous))
            } else {
                Image(systemName: document.name.lowercased().hasSuffix(".pdf") ? "doc.richtext" : "doc.text")
                    .font(.title2)
                    .foregroundStyle(Palette.ember)
                    .frame(width: 36)
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(document.name)
                    .font(.body)
                    .foregroundStyle(Palette.textPrimary)
                    .lineLimit(2)
                Text("\(document.detailLabel) · Added \(document.addedAt, format: .relative(presentation: .named))")
                    .font(.caption)
                    .foregroundStyle(Palette.textSecondary)
            }
            Spacer(minLength: 0)
            Image(systemName: "bubble.left.and.text.bubble.right")
                .foregroundStyle(Palette.textSecondary)
                .accessibilityHidden(true)
        }
        .padding(.vertical, 4)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}

#Preview("Library") {
    LibraryView()
        .environment(AppModel.preview())
        .tint(Palette.ember)
}

#Preview("Library · empty") {
    LibraryView()
        .environment(AppModel())
        .tint(Palette.ember)
}

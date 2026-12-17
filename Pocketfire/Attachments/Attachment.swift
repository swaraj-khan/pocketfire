import Foundation

/// A file or photo added to a message (or saved in the Library). Pocketfire reads it on the iPhone and
/// sends its text to the model with the message, so every model can use attachments.
struct Attachment: Identifiable, Hashable, Codable, Sendable {
    enum Kind: String, Codable, Sendable {
        case document
        case image
    }

    let id: UUID
    let kind: Kind
    let name: String
    /// What the model reads: the document's text, or text recognized in a photo (may be empty).
    let text: String
    /// True when the document was longer than Pocketfire sends to a model and was cut short.
    let isTruncated: Bool
    /// Pages in a PDF, when known.
    let pageCount: Int?
    let addedAt: Date

    init(
        id: UUID = UUID(), kind: Kind, name: String, text: String,
        isTruncated: Bool = false, pageCount: Int? = nil, addedAt: Date = .now
    ) {
        self.id = id
        self.kind = kind
        self.name = name
        self.text = text
        self.isTruncated = isTruncated
        self.pageCount = pageCount
        self.addedAt = addedAt
    }

    /// The saved JPEG for a photo attachment.
    var imageURL: URL? { kind == .image ? AttachmentStore.imageURL(for: id) : nil }

    /// "PDF", "DOCX", "Photo"…
    var typeLabel: String {
        if kind == .image { return "Photo" }
        let ext = (name as NSString).pathExtension.uppercased()
        return ext.isEmpty ? "Document" : ext
    }

    /// "PDF · 12 pages · 3.4K words"
    var detailLabel: String {
        var parts = [typeLabel]
        if let pageCount { parts.append(pageCount == 1 ? "1 page" : "\(pageCount) pages") }
        if kind == .document {
            let words = text.split(whereSeparator: \.isWhitespace).count
            parts.append("\(words.formatted(.number.notation(.compactName))) words")
        }
        return parts.joined(separator: " · ")
    }

    /// How the attachment appears in the prompt sent to the model.
    var promptBlock: String {
        switch kind {
        case .document:
            let note = isTruncated ? "\n[The rest of this document was cut to fit the model's memory.]" : ""
            return "<document name=\"\(name)\">\n\(text)\(note)\n</document>"
        case .image:
            if text.isEmpty {
                return "[The user attached a photo (\(name)). No text was found in it.]"
            }
            return "<photo name=\"\(name)\">\nText found in the photo:\n\(text)\n</photo>"
        }
    }
}

/// Where photo attachments are kept on disk: Application Support/Attachments/<id>.jpg.
enum AttachmentStore {
    static var folder: URL {
        URL.applicationSupportDirectory.appending(path: "Attachments", directoryHint: .isDirectory)
    }

    static func imageURL(for id: UUID) -> URL {
        folder.appending(path: "\(id.uuidString).jpg")
    }

    static func saveImage(_ data: Data, id: UUID) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try data.write(to: imageURL(for: id), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    static func delete(_ attachments: [Attachment]) {
        for url in attachments.compactMap(\.imageURL) {
            try? FileManager.default.removeItem(at: url)
        }
    }

    /// Deletes every saved photo whose attachment id isn't in `ids`.
    static func deleteImages(keeping ids: Set<UUID>) {
        let fileManager = FileManager.default
        guard let files = try? fileManager.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) else { return }
        for url in files where url.pathExtension == "jpg" {
            guard let id = UUID(uuidString: url.deletingPathExtension().lastPathComponent), !ids.contains(id) else { continue }
            try? fileManager.removeItem(at: url)
        }
    }
}

extension ChatMessage {
    /// The message as the model sees it: attached files' contents first, then what the user typed.
    /// `attachmentCharacterLimit` cuts attachment text so the prompt fits the context window.
    func modelText(attachmentCharacterLimit: Int? = nil) -> String {
        guard !attachments.isEmpty else { return text }
        var blocks = attachments.map(\.promptBlock).joined(separator: "\n\n")
        if let limit = attachmentCharacterLimit, blocks.count > limit {
            blocks = String(blocks.prefix(max(limit, 0)))
                + "\n[The attachments were cut here to fit the model's memory.]"
        }
        let request = text.isEmpty
            ? "Take a look at what I attached. Tell me briefly what it is and summarize the key points."
            : text
        return blocks + "\n\n" + request
    }
}

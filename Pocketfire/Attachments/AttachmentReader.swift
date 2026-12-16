import Compression
import Foundation
import PDFKit
import UIKit
import UniformTypeIdentifiers
import Vision

/// Turns files and photos into `Attachment`s by pulling out their text, entirely on the iPhone:
/// PDFKit for PDFs (with text recognition for scanned pages), a small reader for Word files,
/// and Vision text recognition for photos.
enum AttachmentReader {
    enum ReadError: LocalizedError {
        case unsupported(String)
        case noText(String)
        case unreadable(String)

        var errorDescription: String? {
            switch self {
            case .unsupported(let name):
                "Pocketfire can't read \"\(name)\". Try a PDF, Word, text or Markdown file, or a photo."
            case .noText(let name):
                "Pocketfire couldn't find any text in \"\(name)\"."
            case .unreadable(let name):
                "Pocketfire couldn't open \"\(name)\"."
            }
        }
    }

    /// About 6,000 tokens: enough for a long article while leaving room for the reply in an 8K context.
    static let maxCharacters = 24_000
    /// Scanned PDFs are read with text recognition, which is slow, so only the first pages are read.
    static let maxScannedPages = 10
    /// Photos are saved at most this many pixels on their longest side.
    static let maxImageDimension: CGFloat = 1_536

    /// System-declared types looked up by extension, so Pocketfire doesn't need to declare them itself.
    static let wordDocument = UTType(filenameExtension: "docx") ?? .data
    static let markdown = UTType(filenameExtension: "md") ?? .plainText

    /// File types offered in the Files picker.
    static let fileTypes: [UTType] = [
        .pdf, wordDocument, .plainText, .text, markdown, .rtf, .html,
        .commaSeparatedText, .json, .xml, .sourceCode, .image,
    ]

    // MARK: Files

    /// Whether a picked file is a photo (shown as a thumbnail while it's read).
    static func isImage(_ url: URL) -> Bool {
        UTType(filenameExtension: url.pathExtension)?.conforms(to: .image) ?? false
    }

    /// Reads a file picked in the Files app. Handles security-scoped URLs.
    static func read(fileAt url: URL) async throws -> Attachment {
        let didAccess = url.startAccessingSecurityScopedResource()
        defer { if didAccess { url.stopAccessingSecurityScopedResource() } }

        let name = url.lastPathComponent
        let type = (try? url.resourceValues(forKeys: [.contentTypeKey]))?.contentType
            ?? UTType(filenameExtension: url.pathExtension)
            ?? .data

        if type.conforms(to: .image) {
            guard let data = try? Data(contentsOf: url) else { throw ReadError.unreadable(name) }
            return try await readImage(data: data, name: name)
        }

        let text: String
        var pageCount: Int?
        if type.conforms(to: .pdf) {
            (text, pageCount) = try await readPDF(url, name: name)
        } else if type.conforms(to: wordDocument) || url.pathExtension.lowercased() == "docx" {
            text = try DocxReader.text(from: url, name: name)
        } else if type.conforms(to: .rtf) || type.conforms(to: .html) {
            let documentType: NSAttributedString.DocumentType = type.conforms(to: .rtf) ? .rtf : .html
            guard let attributed = try? NSAttributedString(
                url: url, options: [.documentType: documentType], documentAttributes: nil
            ) else { throw ReadError.unreadable(name) }
            text = attributed.string
        } else if type.conforms(to: .text) || type.conforms(to: .sourceCode) || type.conforms(to: .json) {
            guard let data = try? Data(contentsOf: url) else { throw ReadError.unreadable(name) }
            text = String(data: data, encoding: .utf8) ?? String(decoding: data, as: UTF8.self)
        } else {
            throw ReadError.unsupported(name)
        }
        return try makeDocument(name: name, text: text, pageCount: pageCount)
    }

    private static func makeDocument(name: String, text: String, pageCount: Int?) throws -> Attachment {
        let cleaned = text
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\n{3,}", with: "\n\n", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { throw ReadError.noText(name) }
        return Attachment(
            kind: .document,
            name: name,
            text: String(cleaned.prefix(maxCharacters)),
            isTruncated: cleaned.count > maxCharacters,
            pageCount: pageCount
        )
    }

    private static func readPDF(_ url: URL, name: String) async throws -> (String, Int) {
        guard let pdf = PDFDocument(url: url) else { throw ReadError.unreadable(name) }
        if pdf.isLocked { throw ReadError.unreadable(name) }
        let text = pdf.string ?? ""
        if !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return (text, pdf.pageCount)
        }
        // No text layer: it's a scan. Recognize text on the first pages instead.
        var pages: [String] = []
        for index in 0..<min(pdf.pageCount, maxScannedPages) {
            guard let page = pdf.page(at: index) else { continue }
            let bounds = page.bounds(for: .mediaBox)
            let scale = 2_000 / max(bounds.width, bounds.height, 1)
            let image = page.thumbnail(of: CGSize(width: bounds.width * scale, height: bounds.height * scale), for: .mediaBox)
            if let cgImage = image.cgImage {
                pages.append(try await recognizeText(in: cgImage))
            }
        }
        return (pages.joined(separator: "\n\n"), pdf.pageCount)
    }

    // MARK: Photos

    /// Saves a photo (downscaled JPEG) and recognizes any text in it.
    static func readImage(data: Data, name: String = "Photo") async throws -> Attachment {
        guard let image = UIImage(data: data) else { throw ReadError.unreadable(name) }
        return try await readImage(image, name: name)
    }

    static func readImage(_ image: UIImage, name: String = "Photo") async throws -> Attachment {
        // Drawing into a renderer also bakes in the orientation, so the JPEG is always upright.
        let scale = min(1, maxImageDimension / max(image.size.width, image.size.height, 1))
        let size = CGSize(width: (image.size.width * scale).rounded(), height: (image.size.height * scale).rounded())
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        let upright = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
        guard let jpeg = upright.jpegData(compressionQuality: 0.8), let cgImage = upright.cgImage else {
            throw ReadError.unreadable(name)
        }
        let id = UUID()
        try AttachmentStore.saveImage(jpeg, id: id)
        let text = (try? await recognizeText(in: cgImage)) ?? ""
        return Attachment(id: id, kind: .image, name: name, text: String(text.prefix(maxCharacters)))
    }

    private static func recognizeText(in image: CGImage) async throws -> String {
        var request = RecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        let observations = try await request.perform(on: image)
        return observations
            .compactMap { $0.topCandidates(1).first?.string }
            .joined(separator: "\n")
    }
}

// MARK: - Word documents

/// Reads the text of a .docx file. iOS has no built-in Word reader, but a .docx is a zip archive
/// whose body is `word/document.xml`, so this unzips that one entry and collects its text runs.
enum DocxReader {
    static func text(from url: URL, name: String) throws -> String {
        guard let archive = try? Data(contentsOf: url, options: .mappedIfSafe),
              let xml = ZipEntryReader.data(named: "word/document.xml", in: archive)
        else { throw AttachmentReader.ReadError.unreadable(name) }
        let collector = WordXMLTextCollector()
        let parser = XMLParser(data: xml)
        parser.delegate = collector
        guard parser.parse() else { throw AttachmentReader.ReadError.unreadable(name) }
        return collector.text
    }
}

/// Collects `<w:t>` text, with line breaks for paragraphs, breaks and tabs.
private final class WordXMLTextCollector: NSObject, XMLParserDelegate {
    private(set) var text = ""
    private var isInText = false

    func parser(_ parser: XMLParser, didStartElement element: String, namespaceURI: String?,
                qualifiedName: String?, attributes: [String: String] = [:]) {
        switch element {
        case "w:t": isInText = true
        case "w:tab": text += "\t"
        case "w:br", "w:cr": text += "\n"
        default: break
        }
    }

    func parser(_ parser: XMLParser, didEndElement element: String, namespaceURI: String?, qualifiedName: String?) {
        switch element {
        case "w:t": isInText = false
        case "w:p": text += "\n"
        default: break
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        if isInText { text += string }
    }
}

/// Just enough of the zip format to pull one file out of an archive (stored or deflated entries).
enum ZipEntryReader {
    static func data(named entryName: String, in archive: Data) -> Data? {
        let bytes = [UInt8](archive)
        func u16(_ offset: Int) -> Int {
            guard offset + 2 <= bytes.count else { return 0 }
            return Int(bytes[offset]) | Int(bytes[offset + 1]) << 8
        }
        func u32(_ offset: Int) -> Int {
            guard offset + 4 <= bytes.count else { return 0 }
            return u16(offset) | u16(offset + 2) << 16
        }

        // The end-of-central-directory record sits in the last 64 KB (after an optional comment).
        guard bytes.count >= 22 else { return nil }
        var end = bytes.count - 22
        let lowest = max(0, bytes.count - 22 - 65_535)
        while end >= lowest, u32(end) != 0x0605_4B50 { end -= 1 }
        guard end >= lowest else { return nil }

        let entryCount = u16(end + 10)
        var offset = u32(end + 16)
        for _ in 0..<entryCount {
            guard u32(offset) == 0x0201_4B50 else { return nil }
            let method = u16(offset + 10)
            let compressedSize = u32(offset + 20)
            let uncompressedSize = u32(offset + 24)
            let nameLength = u16(offset + 28)
            let extraLength = u16(offset + 30)
            let commentLength = u16(offset + 32)
            let localHeader = u32(offset + 42)
            let nameEnd = offset + 46 + nameLength
            guard nameEnd <= bytes.count else { return nil }
            let name = String(decoding: bytes[(offset + 46)..<nameEnd], as: UTF8.self)

            if name == entryName {
                guard u32(localHeader) == 0x0403_4B50 else { return nil }
                let start = localHeader + 30 + u16(localHeader + 26) + u16(localHeader + 28)
                guard start + compressedSize <= bytes.count else { return nil }
                let compressed = Array(bytes[start..<(start + compressedSize)])
                switch method {
                case 0: return Data(compressed)
                case 8: return inflate(compressed, expectedSize: uncompressedSize)
                default: return nil
                }
            }
            offset = nameEnd + extraLength + commentLength
        }
        return nil
    }

    /// Raw DEFLATE, which Apple's Compression framework calls `COMPRESSION_ZLIB`.
    private static func inflate(_ input: [UInt8], expectedSize: Int) -> Data? {
        guard !input.isEmpty, expectedSize > 0, expectedSize < 200_000_000 else { return nil }
        var output = [UInt8](repeating: 0, count: expectedSize)
        let written = output.withUnsafeMutableBufferPointer { destination in
            input.withUnsafeBufferPointer { source -> Int in
                guard let destinationBase = destination.baseAddress, let sourceBase = source.baseAddress else { return 0 }
                return compression_decode_buffer(
                    destinationBase, expectedSize, sourceBase, input.count, nil, COMPRESSION_ZLIB
                )
            }
        }
        return written == expectedSize ? Data(output) : nil
    }
}

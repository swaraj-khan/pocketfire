import SwiftUI
import Vision
import VisionKit

/// The system document camera: finds page edges, flattens and cleans up each page.
struct DocumentScanner: UIViewControllerRepresentable {
    let onScan: ([UIImage]) -> Void
    @Environment(\.dismiss) private var dismiss

    static var isSupported: Bool { VNDocumentCameraViewController.isSupported }

    func makeUIViewController(context: Context) -> VNDocumentCameraViewController {
        let controller = VNDocumentCameraViewController()
        controller.delegate = context.coordinator
        return controller
    }

    func updateUIViewController(_ controller: VNDocumentCameraViewController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    @MainActor
    final class Coordinator: NSObject, @MainActor VNDocumentCameraViewControllerDelegate {
        private let parent: DocumentScanner
        init(_ parent: DocumentScanner) { self.parent = parent }

        func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFinishWith scan: VNDocumentCameraScan) {
            let pages = (0..<scan.pageCount).map { scan.imageOfPage(at: $0) }
            parent.dismiss()
            if !pages.isEmpty { parent.onScan(pages) }
        }

        func documentCameraViewControllerDidCancel(_ controller: VNDocumentCameraViewController) {
            parent.dismiss()
        }

        func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFailWithError error: any Error) {
            parent.dismiss()
        }
    }
}

extension AttachmentReader {
    /// Turns scanned pages into a document by reading their text on the iPhone. On iOS 26 and later,
    /// paragraphs and tables keep their structure (tables become Markdown tables).
    static func readScan(_ pages: [UIImage], name: String) async throws -> Attachment {
        var texts: [String] = []
        for page in pages.prefix(maxScannedPages) {
            guard let cgImage = page.cgImage else { continue }
            if #available(iOS 26.0, *) {
                texts.append(try await recognizeDocument(in: cgImage))
            } else {
                texts.append(try await recognizeText(in: cgImage))
            }
        }
        let text = texts.enumerated()
            .map { pages.count > 1 ? "[Page \($0.offset + 1)]\n\($0.element)" : $0.element }
            .joined(separator: "\n\n")
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw ReadError.noText(name) }
        return Attachment(
            kind: .document,
            name: name,
            text: String(text.prefix(maxCharacters)),
            isTruncated: text.count > maxCharacters || pages.count > maxScannedPages,
            pageCount: pages.count
        )
    }

    /// The page's text in reading order, followed by any tables as Markdown.
    @available(iOS 26.0, *)
    static func recognizeDocument(in image: CGImage) async throws -> String {
        let observations = try await RecognizeDocumentsRequest().perform(on: image)
        var parts: [String] = []
        for observation in observations {
            let document = observation.document
            // Table cells also come back as paragraphs; they're sent once, in the Markdown table.
            let cellTexts = Set(document.tables.flatMap { $0.rows.flatMap { $0.map(\.content.text.transcript) } })
            let paragraphs = document.paragraphs.map(\.transcript).filter { !$0.isEmpty && !cellTexts.contains($0) }
            parts.append(paragraphs.isEmpty ? document.text.transcript : paragraphs.joined(separator: "\n\n"))
            for table in document.tables {
                parts.append(markdown(table))
            }
        }
        return parts.joined(separator: "\n\n")
    }

    @available(iOS 26.0, *)
    private static func markdown(_ table: DocumentObservation.Container.Table) -> String {
        let rows = table.rows.map { row in
            "| " + row.map { $0.content.text.transcript.replacingOccurrences(of: "\n", with: " ") }.joined(separator: " | ") + " |"
        }
        guard let header = rows.first else { return "" }
        let columns = table.rows.first?.count ?? 0
        let separator = "|" + String(repeating: " --- |", count: max(columns, 1))
        return ([header, separator] + rows.dropFirst()).joined(separator: "\n")
    }
}

/// One-tap prompts for photos attached to a message.
enum ImagePreset: String, CaseIterable, Identifiable {
    case describe, caption, altText, readText, compare

    var id: Self { self }

    var title: String {
        switch self {
        case .describe: "Describe"
        case .caption: "Caption"
        case .altText: "Alt text"
        case .readText: "Read text"
        case .compare: "Compare"
        }
    }

    var symbol: String {
        switch self {
        case .describe: "eye"
        case .caption: "text.bubble"
        case .altText: "accessibility"
        case .readText: "text.viewfinder"
        case .compare: "square.split.2x1"
        }
    }

    var prompt: String {
        switch self {
        case .describe:
            "Describe this image in detail: what's in it, where things are, and anything notable."
        case .caption:
            "Write one short, engaging caption for this photo, suitable for social media."
        case .altText:
            "Write alt text for this image for someone using a screen reader. One or two plain sentences about what matters most. Don't start with \"Image of\" or \"Picture of\"."
        case .readText:
            "Transcribe all the text in this image exactly as written, keeping line breaks."
        case .compare:
            "Compare these images. List what they have in common, then what's different."
        }
    }

    /// Presets that make sense for `imageCount` photos. Models that can't see only get text reading,
    /// since they receive the text found in the photo rather than the photo itself.
    static func available(imageCount: Int, canSee: Bool) -> [ImagePreset] {
        guard imageCount > 0 else { return [] }
        guard canSee else { return [.readText] }
        return imageCount >= 2 ? [.compare, .describe, .readText] : [.describe, .caption, .altText, .readText]
    }
}

import DesignSystem
import SwiftUI
import UIKit

/// An attachment waiting in the composer: still being read, or ready to send.
struct DraftAttachment: Identifiable {
    enum State {
        case reading
        case ready(Attachment)
    }

    let id = UUID()
    let kind: Attachment.Kind
    let name: String
    var state: State

    var attachment: Attachment? {
        if case .ready(let attachment) = state { return attachment }
        return nil
    }
}

/// A compact tile for an attachment: a thumbnail for photos, an icon card for documents.
struct AttachmentTile: View {
    let kind: Attachment.Kind
    let name: String
    let detail: String
    let imageURL: URL?
    var isReading = false
    var onRemove: (() -> Void)?

    var body: some View {
        Group {
            switch kind {
            case .image:
                AttachmentThumbnail(url: imageURL)
                    .frame(width: 64, height: 64)
                    .clipShape(.rect(cornerRadius: 12, style: .continuous))
            case .document:
                documentCard
            }
        }
        .overlay {
            if isReading {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(.ultraThinMaterial)
                    .overlay(ProgressView())
            }
        }
        .overlay(alignment: .topTrailing) {
            if let onRemove {
                Button(action: onRemove) {
                    Image(systemName: "xmark")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 20, height: 20)
                        .background(.black.opacity(0.7), in: .circle)
                }
                .buttonStyle(.plain)
                .offset(x: 6, y: -6)
                .accessibilityLabel("Remove \(name)")
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(isReading ? "Reading \(name)" : "\(name), \(detail)")
    }

    private var documentCard: some View {
        HStack(spacing: 10) {
            Image(systemName: name.lowercased().hasSuffix(".pdf") ? "doc.richtext" : "doc.text")
                .font(.title3)
                .foregroundStyle(Palette.ember)
                .frame(width: 36, height: 36)
                .background(Palette.ember.opacity(0.12), in: .rect(cornerRadius: 8, style: .continuous))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(name)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Palette.textPrimary)
                    .lineLimit(1)
                Text(isReading ? "Reading…" : detail)
                    .font(.caption2)
                    .foregroundStyle(Palette.textSecondary)
                    .lineLimit(1)
            }
        }
        .padding(.horizontal, 10)
        .frame(width: 220, height: 64, alignment: .leading)
        .background(Palette.surfaceRaised, in: .rect(cornerRadius: 12, style: .continuous))
    }
}

extension AttachmentTile {
    init(_ attachment: Attachment, onRemove: (() -> Void)? = nil) {
        self.init(
            kind: attachment.kind, name: attachment.name, detail: attachment.detailLabel,
            imageURL: attachment.imageURL, onRemove: onRemove
        )
    }

    init(_ draft: DraftAttachment, onRemove: @escaping () -> Void) {
        let attachment = draft.attachment
        self.init(
            kind: draft.kind, name: draft.name, detail: attachment?.detailLabel ?? "",
            imageURL: attachment?.imageURL, isReading: attachment == nil, onRemove: onRemove
        )
    }
}

/// Loads a small thumbnail of a saved photo off the main thread.
struct AttachmentThumbnail: View {
    let url: URL?
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            Palette.surfaceRaised
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .transition(.opacity)
            } else {
                Image(systemName: "photo")
                    .foregroundStyle(Palette.textSecondary)
            }
        }
        .task(id: url) {
            guard let url else { return }
            let thumbnail = await Task.detached(priority: .userInitiated) {
                UIImage(contentsOfFile: url.path(percentEncoded: false))?
                    .preparingThumbnail(of: CGSize(width: 200, height: 200))
            }.value
            withAnimation(.easeOut(duration: 0.2)) { image = thumbnail }
        }
        .accessibilityHidden(true)
    }
}

// MARK: - Attach sheet

enum AttachSource: Identifiable {
    case camera, scan, photos, files
    var id: Self { self }
}

/// The sheet behind the composer's + button: Camera, Photos and Files.
struct AttachSheet: View {
    @Environment(\.dismiss) private var dismiss
    let onChoose: (AttachSource) -> Void

    private var cameraAvailable: Bool { UIImagePickerController.isSourceTypeAvailable(.camera) }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Add to chat")
                .font(.headline)
                .foregroundStyle(Palette.textPrimary)
            HStack(spacing: 12) {
                if cameraAvailable {
                    tile("Camera", symbol: "camera", source: .camera)
                }
                if DocumentScanner.isSupported {
                    tile("Scan", symbol: "doc.viewfinder", source: .scan)
                }
                tile("Photos", symbol: "photo.on.rectangle", source: .photos)
                tile("Files", symbol: "doc", source: .files)
            }
            Text("Files and photos are read on this iPhone and never uploaded.")
                .font(.footnote)
                .foregroundStyle(Palette.textSecondary)
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .presentationDetents([.height(220)])
        .presentationDragIndicator(.visible)
        .presentationBackground(Palette.background)
    }

    private func tile(_ title: String, symbol: String, source: AttachSource) -> some View {
        Button {
            onChoose(source)
            dismiss()
        } label: {
            VStack(spacing: 8) {
                Image(systemName: symbol)
                    .font(.title2)
                    .foregroundStyle(Palette.textPrimary)
                Text(title)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(Palette.textPrimary)
            }
            .frame(maxWidth: .infinity, minHeight: 84)
            .background(Palette.surface, in: .rect(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(Palette.separator, lineWidth: 0.5)
            )
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Camera

/// The system camera, for snapping a photo to attach.
struct CameraPicker: UIViewControllerRepresentable {
    let onCapture: (UIImage) -> Void
    @Environment(\.dismiss) private var dismiss

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ controller: UIImagePickerController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        private let parent: CameraPicker
        init(_ parent: CameraPicker) { self.parent = parent }

        func imagePickerController(
            _ picker: UIImagePickerController,
            didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]
        ) {
            if let image = info[.originalImage] as? UIImage {
                parent.onCapture(image)
            }
            parent.dismiss()
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            parent.dismiss()
        }
    }
}

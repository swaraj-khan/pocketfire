import AppIntents
import CoreImage
import Foundation
#if canImport(VisualIntelligence)
import VisualIntelligence
#endif

/// Text read from a screenshot or the camera, offered in Visual Intelligence as
/// "Translate with Pocketfire" and "Ask Pocketfire about this".
///
/// This needs no setup: people take a screenshot the usual way (or use the Action Button or Camera
/// Control set to Visual Intelligence), and Pocketfire appears among the results. Tapping one opens
/// Pocketfire, which translates with the downloaded model, entirely offline.
struct ScreenTextEntity: AppEntity {
    enum Action: String, Codable, Sendable {
        case translate
        case ask
    }

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Text on screen"
    static let defaultQuery = ScreenTextQuery()

    /// "<action>:<capture id>", so both results for one capture share the stored text.
    let id: String
    let text: String
    let action: Action

    var displayRepresentation: DisplayRepresentation {
        let preview = text.split(separator: "\n").first.map { String($0.prefix(60)) } ?? ""
        switch action {
        case .translate:
            return DisplayRepresentation(
                title: "Translate with Pocketfire",
                subtitle: "\(preview)",
                image: .init(systemName: "character.bubble")
            )
        case .ask:
            return DisplayRepresentation(
                title: "Ask Pocketfire about this",
                subtitle: "Private, on-device chat",
                image: .init(systemName: "bubble.left.and.text.bubble.right")
            )
        }
    }
}

/// Keeps captured text briefly so the open intent can find it, even if iOS relaunched Pocketfire in
/// between. Files live in Caches and are removed once used or after an hour.
enum ScreenTextStore {
    private static var folder: URL {
        URL.cachesDirectory.appending(path: "ScreenText", directoryHint: .isDirectory)
    }

    static func save(_ text: String) -> String {
        let captureID = UUID().uuidString
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? Data(text.utf8).write(to: folder.appending(path: captureID), options: [.completeFileProtection])
        removeOld()
        return captureID
    }

    static func text(for captureID: String) -> String? {
        guard UUID(uuidString: captureID) != nil,
              let data = try? Data(contentsOf: folder.appending(path: captureID))
        else { return nil }
        return String(decoding: data, as: UTF8.self)
    }

    static func remove(_ captureID: String) {
        guard UUID(uuidString: captureID) != nil else { return }
        try? FileManager.default.removeItem(at: folder.appending(path: captureID))
    }

    private static func removeOld() {
        let keys: Set<URLResourceKey> = [.contentModificationDateKey]
        guard let files = try? FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: Array(keys)
        ) else { return }
        let cutoff = Date.now.addingTimeInterval(-3600)
        for file in files {
            let date = (try? file.resourceValues(forKeys: keys))?.contentModificationDate ?? .distantPast
            if date < cutoff { try? FileManager.default.removeItem(at: file) }
        }
    }

    /// Splits an entity id into its action and capture id.
    static func parse(_ id: String) -> (ScreenTextEntity.Action, String)? {
        let parts = id.split(separator: ":", maxSplits: 1).map(String.init)
        guard parts.count == 2, let action = ScreenTextEntity.Action(rawValue: parts[0]) else { return nil }
        return (action, parts[1])
    }
}

struct ScreenTextQuery: EntityQuery {
    func entities(for identifiers: [String]) async throws -> [ScreenTextEntity] {
        identifiers.compactMap { id in
            guard let (action, captureID) = ScreenTextStore.parse(id),
                  let text = ScreenTextStore.text(for: captureID)
            else { return nil }
            return ScreenTextEntity(id: id, text: text, action: action)
        }
    }
}

// Visual Intelligence is in the device SDK only, not the Simulator's.
#if canImport(VisualIntelligence)
/// Answers Visual Intelligence: reads the text in the capture on the device and, if there is any,
/// offers Pocketfire's two actions. Nothing is translated until the person taps one.
@available(iOS 26.0, *)
struct ScreenTextVisualQuery: IntentValueQuery {
    func values(for input: SemanticContentDescriptor) async throws -> [ScreenTextEntity] {
        guard let pixelBuffer = input.pixelBuffer else { return [] }
        let cgImage = pixelBuffer.withUnsafeBuffer { buffer -> CGImage? in
            let image = CIImage(cvPixelBuffer: buffer)
            return CIContext().createCGImage(image, from: image.extent)
        }
        guard let cgImage,
              let text = try? await ScreenTranslator.recognizeText(in: cgImage)
        else { return [] }
        let captureID = ScreenTextStore.save(text)
        return [
            ScreenTextEntity(id: "translate:\(captureID)", text: text, action: .translate),
            ScreenTextEntity(id: "ask:\(captureID)", text: text, action: .ask),
        ]
    }
}

#endif

/// Opens Pocketfire on the result someone tapped in Visual Intelligence.
struct OpenScreenTextIntent: OpenIntent {
    static let title: LocalizedStringResource = "Open Text on Screen"
    static let isDiscoverable = false

    @Parameter(title: "Text")
    var target: ScreenTextEntity

    @MainActor
    func perform() async throws -> some IntentResult {
        if let (_, captureID) = ScreenTextStore.parse(target.id) {
            ScreenTextStore.remove(captureID)
        }
        let appModel = AppModel.shared
        switch target.action {
        case .translate:
            appModel.selectedTab = .chats
            appModel.translateRequest = TranslateRequest(text: target.text)
        case .ask:
            appModel.requestNewChat(prompt: ScreenTranslator.askPrompt(original: target.text))
        }
        return .result()
    }
}

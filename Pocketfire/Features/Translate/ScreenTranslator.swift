import Foundation
import ModelHub
import UIKit

/// Reads the text in a screenshot and translates it with the smallest installed model.
///
/// Used by the "Translate Screen" App Intent: a Shortcut takes a screenshot of whatever app is in front
/// and hands it here, and the result appears as a popup over that app.
@MainActor
enum ScreenTranslator {
    enum TranslateError: LocalizedError {
        case unreadableImage
        case noText
        case noModel

        var errorDescription: String? {
            switch self {
            case .unreadableImage: "That screenshot couldn't be read."
            case .noText: "There's no text on this screen to translate."
            case .noModel: "Download a model in Pocketfire first. Translation runs on your iPhone."
            }
        }
    }

    struct Translation: Sendable {
        let original: String
        let translated: String
        let language: String
        let modelName: String
    }

    /// Screens can hold a lot of text; small models translate the first part well and quickly.
    static let maxInputCharacters = 3_000

    /// The smallest installed model: it loads fastest and leaves the most memory for the app in front.
    static func translationModel(in appModel: AppModel) -> CatalogModel? {
        appModel.installedModels.min { $0.sizeBytes < $1.sizeBytes }
    }

    /// Recognizes the text in an image, line by line, on the device.
    static func recognizeText(in imageData: Data) async throws -> String {
        guard let image = UIImage(data: imageData), let cgImage = image.cgImage else {
            throw TranslateError.unreadableImage
        }
        return try await recognizeText(in: cgImage)
    }

    static func recognizeText(in cgImage: CGImage) async throws -> String {
        let text = try await AttachmentReader.recognizeText(in: cgImage)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { throw TranslateError.noText }
        return String(text.prefix(maxInputCharacters))
    }

    static func systemPrompt(language: String) -> String {
        """
        You are a translator. Translate the user's text into \(language). The text was read from a \
        phone screen, so it may contain menu labels, prices and fragments: translate each line and keep \
        the line breaks. Keep names, numbers and prices as they are. Reply with only the translation.
        """
    }

    /// Translates `text` into `language` with the smallest installed model.
    @discardableResult
    static func translate(
        _ text: String, into language: String, appModel: AppModel,
        onUpdate: (String) -> Void = { _ in }
    ) async throws -> Translation {
        guard let model = translationModel(in: appModel) else { throw TranslateError.noModel }
        let conversation = Conversation(modelID: model.id, temperature: 0.2, maxTokens: 1_024, isEphemeral: true)
        conversation.messages = [ChatMessage(role: .user, text: text)]
        let request = appModel.replyRequest(
            for: conversation, model: model, systemPrompt: systemPrompt(language: language)
        )
        var translated = ""
        for try await event in appModel.engine.reply(to: request) {
            if case .text(let soFar) = event {
                translated = soFar
                onUpdate(soFar)
            }
        }
        return Translation(
            original: text,
            translated: translated.trimmingCharacters(in: .whitespacesAndNewlines),
            language: language,
            modelName: model.name
        )
    }

    /// The prompt for "Ask about this": the screen's text, ready for a question.
    static func askPrompt(original: String) -> String {
        "Here's some text from my screen:\n\n\(original)\n\nCan you explain what this says?"
    }
}

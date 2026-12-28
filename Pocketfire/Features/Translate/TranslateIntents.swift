import AppIntents
import BackgroundTasks
import SwiftUI
import UIKit

/// "Translate Screen": the action behind Pocketfire's translate-anything popup.
///
/// iOS doesn't let apps float over other apps, so the trigger is a Shortcut: Take Screenshot →
/// Translate Screen, assigned to the Action Button, Back Tap or a Control Center button. The text is
/// read with on-device OCR and translated by the smallest installed model; the result appears as a
/// snippet over the app the person is using, with Copy and "Ask about this".
///
/// iOS doesn't allow GPU work from apps in the background, and the app *is* in the background when a
/// Shortcut runs over another app. `LongRunningIntent` with `.requiresGPU` asks the system for background
/// GPU time; on iPhones that don't support that, the intent opens Pocketfire to translate instead.
@available(iOS 27.0, *)
struct TranslateScreenIntent: AppIntent, LongRunningIntent {
    static let title: LocalizedStringResource = "Translate Screen"
    static let description = IntentDescription(
        "Translates the text in a screenshot and shows it over the app you're using, without leaving it. Pair it with Take Screenshot."
    )
    static var supportedModes: IntentModes { [.background, .foreground(.dynamic)] }

    @Parameter(title: "Screenshot", supportedContentTypes: [.image])
    var screenshot: IntentFile

    @Parameter(title: "Translate into", default: "English")
    var language: String

    static var parameterSummary: some ParameterSummary {
        Summary("Translate \(\.$screenshot) into \(\.$language)")
    }

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> & ShowsSnippetIntent {
        let text = try await ScreenTranslator.recognizeText(in: screenshot.data)
        let appModel = AppModel.shared
        guard ScreenTranslator.translationModel(in: appModel) != nil else {
            throw ScreenTranslator.TranslateError.noModel
        }
        let language = language.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "English" : language

        // Shown by the system's Live Activity while the model works.
        progress.localizedDescription = String(localized: "Translating…")
        progress.totalUnitCount = 1

        let translation: ScreenTranslator.Translation
        if UIApplication.shared.applicationState == .active {
            translation = try await ScreenTranslator.translate(text, into: language, appModel: appModel)
        } else if BGTaskScheduler.supportedResources.contains(.gpu) {
            translation = try await performBackgroundTask(options: .requiresGPU) { @MainActor @Sendable [text, language] in
                try await ScreenTranslator.translate(text, into: language, appModel: AppModel.shared)
            }
        } else if systemContext.currentMode.canContinueInForeground {
            try await continueInForeground("This iPhone can only run models with Pocketfire open.", alwaysConfirm: false)
            translation = try await ScreenTranslator.translate(text, into: language, appModel: appModel)
        } else {
            throw needsToContinueInForegroundError("Open Pocketfire to translate this screen.")
        }
        progress.completedUnitCount = 1

        return .result(
            value: translation.translated,
            snippetIntent: TranslationSnippetIntent(translation: translation)
        )
    }
}

/// Draws the translation popup. Side-effect free: the system may run it again to redraw.
@available(iOS 26.0, *)
struct TranslationSnippetIntent: SnippetIntent {
    static let title: LocalizedStringResource = "Translation"
    static let isDiscoverable = false

    @Parameter var original: String
    @Parameter var translated: String
    @Parameter var language: String
    @Parameter var modelName: String

    init() {}

    init(translation: ScreenTranslator.Translation) {
        original = translation.original
        translated = translation.translated
        language = translation.language
        modelName = translation.modelName
    }

    func perform() async throws -> some IntentResult & ShowsSnippetView {
        .result(view: TranslationSnippetView(
            original: original, translated: translated, language: language, modelName: modelName
        ))
    }
}

/// "Ask about this" in the popup: opens a new chat with the screen's text, ready for a question.
struct AskAboutTextIntent: AppIntent {
    static let title: LocalizedStringResource = "Ask About Text"
    static let isDiscoverable = false

    @available(iOS 26.0, *)
    static var supportedModes: IntentModes { .foreground(.immediate) }

    @Parameter var text: String

    init() {}
    init(text: String) { self.text = text }

    @MainActor
    func perform() async throws -> some IntentResult {
        AppModel.shared.requestNewChat(prompt: ScreenTranslator.askPrompt(original: text))
        return .result()
    }
}

@available(*, deprecated)
extension AskAboutTextIntent {
    static var openAppWhenRun: Bool { true }
}

/// "Copy" in the popup.
struct CopyTextIntent: AppIntent {
    static let title: LocalizedStringResource = "Copy Text"
    static let isDiscoverable = false

    @Parameter var text: String

    init() {}
    init(text: String) { self.text = text }

    @MainActor
    func perform() async throws -> some IntentResult {
        UIPasteboard.general.string = text
        return .result()
    }
}

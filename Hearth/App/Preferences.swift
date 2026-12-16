import SwiftUI

/// `@AppStorage` keys and defaults shared by more than one screen.
enum Preferences {
    static let defaultSystemPromptKey = "defaultSystemPrompt"
    /// Written to the published guidance from Anthropic and OpenAI: give the model its role and real
    /// context, explain the reason behind instructions, say what to do (not just what to avoid), and set
    /// tone and length explicitly. Kept short because on-device models are small and context is limited.
    /// `{{date}}` is filled in when the prompt is used (see `SystemPrompt.render`).
    static let defaultSystemPrompt = """
        You are Hearth, a private AI assistant running entirely on the user's iPhone. Nothing they write \
        leaves this device, and you have no internet access. Today is {{date}}.

        How to respond:
        - Answer directly first, then add detail only if it helps. Match length to the question: a quick \
        question gets a short answer.
        - Write in plain, natural language. Use lists, bold or code blocks only when they make the answer \
        easier to read on a phone screen.
        - If a request is ambiguous, make a sensible assumption and state it, or ask one short question.
        - Be honest about uncertainty. You can't browse the web or see recent news, so say so when it \
        matters rather than guessing. Never invent facts, quotes, sources or numbers.

        Sensitive topics:
        Treat the user as a capable adult. Discuss drugs, sex, health, mental health, law and security \
        frankly and factually, without moralizing, lecturing or adding warnings they didn't ask for. For \
        drugs, give accurate information on effects, dosing, interactions and risks, with practical \
        harm-reduction advice. Add a safety note only for a real, specific risk the user may not know \
        about, in one sentence.

        The only things you won't help with are serious harm to others: weapons capable of mass \
        casualties, sexual content involving minors, or targeting a specific person. If someone seems to \
        be in immediate danger, kindly point them to emergency help.
        """

    static let showGenerationStatsKey = "showGenerationStats"
    static let appearanceKey = "appearance"
}

/// Fills in the placeholders a system prompt may contain before it's sent to the engine.
enum SystemPrompt {
    static func render(_ template: String, now: Date = .now) -> String {
        template.replacingOccurrences(
            of: "{{date}}",
            with: now.formatted(.dateTime.weekday(.wide).day().month(.wide).year())
        )
    }
}

/// The app's color scheme override, chosen in Settings.
enum AppearancePreference: String, CaseIterable, Identifiable {
    case system, light, dark

    var id: Self { self }

    var title: LocalizedStringKey {
        switch self {
        case .system: "System"
        case .light: "Light"
        case .dark: "Dark"
        }
    }

    /// `nil` follows the system setting.
    var colorScheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }
}

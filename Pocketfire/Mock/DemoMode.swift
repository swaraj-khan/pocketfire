#if DEBUG
import Foundation
import ModelHub

/// Debug-only "demo mode" for README and App Store screenshots: sample chats, models and documents,
/// opened on a chosen screen. Nothing is saved, and Release builds don't contain this code.
///
///     xcrun simctl launch booted com.swarajkhan.pocketfire -demo chat
///
/// Screens: `onboarding`, `chats`, `chat`, `models`, `library`, `settings`.
enum DemoMode {
    static var screen: String? {
        let arguments = ProcessInfo.processInfo.arguments
        guard let index = arguments.firstIndex(of: "-demo"), index + 1 < arguments.count else { return nil }
        return arguments[index + 1]
    }

    @MainActor
    static func makeModel(screen: String) -> AppModel {
        // A typical 8 GB iPhone, so model fit badges look like they do on a phone (the Simulator
        // would otherwise report the Mac's memory).
        let model = AppModel(device: DeviceProfile(physicalMemoryBytes: 8 * 1_073_741_824))
        for id in ["mlx-community/Qwen3.5-4B-4bit", "mlx-community/Qwen3-1.7B-4bit", "mlx-community/gemma-4-e2b-it-4bit"] {
            model.installStates[id] = .installed
        }
        model.defaultModelID = "mlx-community/Qwen3.5-4B-4bit"
        model.conversations = [letterChat(modelID: model.defaultModelID)]
            + MockData.sampleConversations(modelID: "mlx-community/Qwen3-1.7B-4bit")
        model.documents = [letter] + MockData.sampleDocuments
        switch screen {
        case "models": model.selectedTab = .models
        case "library": model.selectedTab = .library
        case "settings": model.selectedTab = .settings
        default: model.selectedTab = .chats
        }
        return model
    }

    /// The chat opened by `-demo chat`.
    @MainActor
    static func featuredConversation(in model: AppModel) -> Conversation? {
        model.conversations.first
    }

    static let letter = Attachment(
        kind: .document,
        name: "Brief Ausländerbehörde.pdf",
        text: """
            Sehr geehrte Damen und Herren, bitte vereinbaren Sie innerhalb von 14 Tagen einen Termin \
            zur Verlängerung Ihres Aufenthaltstitels. Bringen Sie Ihren Reisepass, ein biometrisches \
            Passfoto und den Nachweis Ihrer Krankenversicherung mit.
            """,
        pageCount: 2,
        addedAt: .now.addingTimeInterval(-600)
    )

    @MainActor
    private static func letterChat(modelID: String?) -> Conversation {
        Conversation(
            title: "Letter from the immigration office",
            modelID: modelID,
            messages: [
                ChatMessage(
                    role: .user,
                    text: "I just moved to Germany. What does this letter want from me? Explain it simply.",
                    attachments: [letter]
                ),
                ChatMessage(
                    role: .assistant,
                    text: """
                        It's from the **immigration office (Ausländerbehörde)** about **extending your residence permit**.

                        What you need to do:
                        1. **Book an appointment within 14 days.**
                        2. Bring your **passport**.
                        3. Bring a **biometric passport photo**.
                        4. Bring **proof of health insurance**.

                        Nothing is wrong. This is a routine renewal, but don't miss the 14-day window.
                        """,
                    tokensPerSecond: 31.6,
                    timeToFirstToken: 0.42
                ),
            ],
            pinned: true,
            updatedAt: .now.addingTimeInterval(-300)
        )
    }
}
#endif

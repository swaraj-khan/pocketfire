import AppIntents
import UIKit

/// "Ask Pocketfire": opens a new chat with the prompt typed in. The user reviews it and taps Send,
/// so nothing is generated without them seeing it.
struct AskPocketfireIntent: AppIntent {
    static let title: LocalizedStringResource = "Ask Pocketfire"
    static let description = IntentDescription("Opens a new private chat with your question ready to send.")

    @available(iOS 26.0, *)
    static var supportedModes: IntentModes { .foreground(.immediate) }

    @Parameter(
        title: "Prompt",
        inputOptions: String.IntentInputOptions(multiline: true),
        requestValueDialog: "What would you like to ask?"
    )
    var prompt: String

    static var parameterSummary: some ParameterSummary {
        Summary("Ask Pocketfire \(\.$prompt)")
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        AppModel.shared.requestNewChat(prompt: prompt)
        return .result()
    }
}

/// Opens a blank new chat.
struct NewChatIntent: AppIntent {
    static let title: LocalizedStringResource = "New Pocketfire Chat"
    static let description = IntentDescription("Starts a new private chat.")

    @available(iOS 26.0, *)
    static var supportedModes: IntentModes { .foreground(.immediate) }

    @MainActor
    func perform() async throws -> some IntentResult {
        AppModel.shared.requestNewChat()
        return .result()
    }
}

// Before iOS 26, `openAppWhenRun` is how an in-app intent brings the app forward.
@available(*, deprecated)
extension AskPocketfireIntent {
    static var openAppWhenRun: Bool { true }
}

@available(*, deprecated)
extension NewChatIntent {
    static var openAppWhenRun: Bool { true }
}

struct PocketfireShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: AskPocketfireIntent(),
            phrases: ["Ask \(.applicationName)", "Ask \(.applicationName) a question"],
            shortTitle: "Ask Pocketfire",
            systemImageName: "flame"
        )
        AppShortcut(
            intent: NewChatIntent(),
            phrases: ["New \(.applicationName) chat", "Start a chat in \(.applicationName)"],
            shortTitle: "New Chat",
            systemImageName: "square.and.pencil"
        )
    }
}

// MARK: Home-screen quick actions

/// Registers the "New chat" home-screen quick action and routes its taps to `AppModel`.
final class AppDelegate: NSObject, UIApplicationDelegate {
    static let newChatShortcutType = "com.swarajkhan.pocketfire.newChat"

    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        application.shortcutItems = [
            UIApplicationShortcutItem(
                type: Self.newChatShortcutType,
                localizedTitle: String(localized: "New chat"),
                localizedSubtitle: nil,
                icon: UIApplicationShortcutIcon(systemImageName: "square.and.pencil")
            ),
        ]
        return true
    }

    /// iOS relaunches Pocketfire when background model downloads finish while it isn't running.
    func application(
        _ application: UIApplication,
        handleEventsForBackgroundURLSession identifier: String,
        completionHandler: @escaping () -> Void
    ) {
        guard identifier == BackgroundDownloader.sessionIdentifier else {
            completionHandler()
            return
        }
        nonisolated(unsafe) let handler = completionHandler
        BackgroundDownloader.shared.handleBackgroundEvents { handler() }
    }

    func application(
        _ application: UIApplication,
        configurationForConnecting connectingSceneSession: UISceneSession,
        options: UIScene.ConnectionOptions
    ) -> UISceneConfiguration {
        let configuration = UISceneConfiguration(name: nil, sessionRole: connectingSceneSession.role)
        configuration.delegateClass = QuickActionSceneDelegate.self
        return configuration
    }
}

/// SwiftUI still owns the window; this delegate only handles quick actions.
final class QuickActionSceneDelegate: NSObject, UIWindowSceneDelegate {
    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options connectionOptions: UIScene.ConnectionOptions) {
        // Cold launch from a quick action.
        if let item = connectionOptions.shortcutItem {
            handle(item)
        }
    }

    func windowScene(
        _ windowScene: UIWindowScene,
        performActionFor shortcutItem: UIApplicationShortcutItem
    ) async -> Bool {
        handle(shortcutItem)
    }

    @MainActor
    @discardableResult
    private func handle(_ item: UIApplicationShortcutItem) -> Bool {
        guard item.type == AppDelegate.newChatShortcutType else { return false }
        AppModel.shared.requestNewChat()
        return true
    }
}

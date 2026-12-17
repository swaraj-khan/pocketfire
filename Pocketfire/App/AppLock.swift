import Foundation
import LocalAuthentication
import Observation

/// Face ID (or Touch ID / passcode) protection for the whole app and for individual chats.
///
/// - The app lock covers everything whenever Pocketfire returns from the background.
/// - A locked chat asks again before opening, even when the app itself is unlocked. Once opened it stays
///   unlocked until Pocketfire goes to the background.
@Observable
@MainActor
final class AppLock {
    static let enabledKey = "appLockEnabled"

    /// True while the app-wide lock screen should cover the UI.
    private(set) var isLocked: Bool
    /// Locked chats opened since the app last went to the background.
    private(set) var unlockedChatIDs: Set<UUID> = []
    /// Guards against stacking a second Face ID prompt on top of a running one.
    private var isAuthenticating = false
    /// Set when the lock re-arms, so the prompt appears once on its own. After a cancelled prompt the
    /// user taps Unlock, instead of being asked again every time the prompt hands the app back.
    private var autoPromptPending: Bool
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let enabled = defaults.bool(forKey: Self.enabledKey)
        isLocked = enabled
        autoPromptPending = enabled
    }

    var isEnabled: Bool { defaults.bool(forKey: Self.enabledKey) }

    /// "Face ID", "Touch ID", "Optic ID" or "Passcode", for labels.
    var methodName: String {
        let context = LAContext()
        _ = context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil)
        switch context.biometryType {
        case .faceID: return "Face ID"
        case .touchID: return "Touch ID"
        case .opticID: return "Optic ID"
        default: return "Passcode"
        }
    }

    /// False when the device has no passcode set, so nothing can be locked.
    var isAvailable: Bool {
        LAContext().canEvaluatePolicy(.deviceOwnerAuthentication, error: nil)
    }

    /// Call when the app moves to the background: re-arms the app lock and forgets opened chats.
    func appDidEnterBackground() {
        unlockedChatIDs.removeAll()
        if isEnabled {
            isLocked = true
            autoPromptPending = true
        }
    }

    /// Asks once, automatically, after the lock re-arms. Later attempts come from the Unlock button.
    func unlockAppAutomatically() async {
        guard isLocked, autoPromptPending else { return }
        autoPromptPending = false
        await unlockApp()
    }

    /// Shows the system prompt and unlocks the app on success.
    func unlockApp() async {
        guard isLocked else { return }
        if await authenticate(reason: "Unlock Pocketfire") {
            isLocked = false
        }
    }

    /// Turns the app lock on or off. Both directions need the owner to authenticate first.
    @discardableResult
    func setEnabled(_ enabled: Bool) async -> Bool {
        guard enabled != isEnabled else { return true }
        guard !enabled || isAvailable else { return false }
        let reason = enabled ? "Turn on the Pocketfire lock" : "Turn off the Pocketfire lock"
        guard await authenticate(reason: reason) else { return false }
        defaults.set(enabled, forKey: Self.enabledKey)
        return true
    }

    func isChatUnlocked(_ id: UUID) -> Bool { unlockedChatIDs.contains(id) }

    /// Asks before opening a locked chat. Returns true if it may be shown.
    func unlockChat(_ id: UUID) async -> Bool {
        if unlockedChatIDs.contains(id) { return true }
        guard await authenticate(reason: "Open this locked chat") else { return false }
        unlockedChatIDs.insert(id)
        return true
    }

    /// Keeps a chat open without asking, e.g. right after the user locked the chat they're reading.
    func keepOpen(chat id: UUID) {
        unlockedChatIDs.insert(id)
    }

    /// Hides a chat again right away, e.g. after it's been locked.
    func relock(chat id: UUID) {
        unlockedChatIDs.remove(id)
    }

    /// Runs Face ID / Touch ID with the passcode as fallback.
    func authenticate(reason: String) async -> Bool {
        // With no passcode left on the device nothing can be verified, and refusing would lock the owner
        // out of the app and their locked chats for good (Settings, where the lock is turned off, is behind it).
        guard isAvailable else { return true }
        guard !isAuthenticating else { return false }
        isAuthenticating = true
        defer { isAuthenticating = false }
        return await Self.evaluate(reason: reason)
    }

    private nonisolated static func evaluate(reason: String) async -> Bool {
        let context = LAContext()
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else { return false }
        return (try? await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason)) ?? false
    }
}

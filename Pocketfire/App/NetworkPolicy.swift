import Foundation

/// The offline-mode kill switch. When it's on, Pocketfire makes no network requests of its own:
/// model downloads and Hugging Face sign-in refuse to start. Chatting never needs the network anyway.
///
/// Every request Pocketfire makes goes through `ModelStore` or `HuggingFaceAccount`, and both call
/// `ensureAllowed()` first.
enum NetworkPolicy {
    static let offlineModeKey = "offlineMode"

    struct BlockedError: LocalizedError {
        var errorDescription: String? {
            "Offline mode is on, so Pocketfire won't connect to the internet. Turn it off in Settings ▸ Privacy to download models."
        }
    }

    static func isOffline(_ defaults: UserDefaults = .standard) -> Bool {
        defaults.bool(forKey: offlineModeKey)
    }

    /// Throws `BlockedError` while offline mode is on.
    static func ensureAllowed(_ defaults: UserDefaults = .standard) throws {
        if isOffline(defaults) { throw BlockedError() }
    }
}

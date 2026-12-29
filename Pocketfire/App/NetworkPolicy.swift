import Foundation

/// The offline-mode kill switch. When it's on, Pocketfire makes no network requests of its own:
/// search, model details, downloads and Hugging Face sign-in refuse to start. Chatting never needs
/// the network anyway.
///
/// Pocketfire checks offline mode before each request to Hugging Face.
/// - Model search (`HubSearchSection`) and other versions of a model (`ModelDetailView.loadVariants`)
///   read `offlineModeKey` directly.
/// - Model details for search results and pasted links (`RepoInspection`), model downloads
///   (`ModelStore`), adapter downloads (`AdapterStore`) and token checks (`HuggingFaceAccount`) call
///   `ensureAllowed()`.
/// Background downloads still running from an earlier launch are stopped instead of resumed while
/// it's on (`AppModel.resumeBackgroundDownloads`), and turning it on stops running downloads.
///
/// On iOS 26+, dictation checks offline mode before asking iOS to install a speech model.
/// iOS can finish or retry an approved download even after offline mode is turned on.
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

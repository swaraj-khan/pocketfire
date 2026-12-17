import Foundation
import ModelHub
import Observation
import Security

/// The user's optional Hugging Face access token, kept in the Keychain.
/// Needed to download gated models (e.g. Llama, Gemma) after accepting their license on huggingface.co,
/// and it raises download rate limits. The token is only ever sent to Hugging Face.
@Observable
@MainActor
final class HuggingFaceAccount {
    /// The account name the saved token belongs to. `nil` when no token is saved.
    private(set) var username: String?

    private let keychain: KeychainStore?
    private let client: HuggingFaceClient

    /// - Parameter keychain: `nil` keeps everything in memory (previews).
    init(keychain: KeychainStore? = KeychainStore(service: "com.swarajkhan.pocketfire.huggingface"),
         client: HuggingFaceClient = HuggingFaceClient()) {
        self.keychain = keychain
        self.client = client
        if keychain?.string(for: Self.tokenKey) != nil {
            username = keychain?.string(for: Self.usernameKey)
        }
    }

    private static let tokenKey = "token"
    private static let usernameKey = "username"

    var isConnected: Bool { username != nil }

    /// The token to attach to Hugging Face downloads (see `HuggingFaceClient.authorize`).
    var token: String? { keychain?.string(for: Self.tokenKey) }

    /// Verifies the token with Hugging Face, then saves it. Throws without saving if it's rejected.
    func connect(token rawToken: String) async throws {
        try NetworkPolicy.ensureAllowed()
        let token = rawToken.trimmingCharacters(in: .whitespacesAndNewlines)
        let user = try await client.whoAmI(token: token)
        try keychain?.set(token, for: Self.tokenKey)
        try keychain?.set(user.name, for: Self.usernameKey)
        username = user.name
    }

    func disconnect() {
        keychain?.delete(Self.tokenKey)
        keychain?.delete(Self.usernameKey)
        username = nil
    }
}

/// Minimal generic-password Keychain wrapper. Items stay on this device (not in backups or iCloud Keychain)
/// and are readable after the first unlock, so background downloads can use them.
struct KeychainStore: Sendable {
    let service: String

    struct KeychainError: LocalizedError {
        let status: OSStatus
        var errorDescription: String? {
            "Couldn't save to the Keychain (\(SecCopyErrorMessageString(status, nil) as String? ?? "error \(status)"))."
        }
    }

    private func query(_ key: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key,
        ]
    }

    func string(for key: String) -> String? {
        var query = query(key)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data
        else { return nil }
        return String(data: data, encoding: .utf8)
    }

    func set(_ value: String, for key: String) throws {
        let data = Data(value.utf8)
        let attributes: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
        ]
        var status = SecItemUpdate(query(key) as CFDictionary, attributes as CFDictionary)
        if status == errSecItemNotFound {
            let item = query(key).merging(attributes) { $1 }
            status = SecItemAdd(item as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw KeychainError(status: status) }
    }

    func delete(_ key: String) {
        SecItemDelete(query(key) as CFDictionary)
    }
}

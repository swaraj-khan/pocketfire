import Foundation

/// The Hugging Face account a token belongs to.
public struct HuggingFaceUser: Decodable, Sendable, Equatable {
    public let name: String
    public let fullname: String?

    public init(name: String, fullname: String? = nil) {
        self.name = name
        self.fullname = fullname
    }
}

public enum HuggingFaceError: LocalizedError, Equatable {
    case invalidToken
    case gated
    case notFound
    case badResponse(statusCode: Int)

    public var errorDescription: String? {
        switch self {
        case .invalidToken:
            "Hugging Face didn't accept this token. Check that you copied all of it and that it hasn't been revoked."
        case .gated:
            "This model is gated. Accept its license on huggingface.co, then add a Hugging Face token in Settings."
        case .notFound:
            "This model couldn't be found on Hugging Face. It may have been renamed or removed."
        case .badResponse(let statusCode):
            "Hugging Face returned an unexpected response (\(statusCode)). Try again later."
        }
    }
}

/// Talks to huggingface.co. The token is sent only to Hugging Face, never anywhere else.
public struct HuggingFaceClient: Sendable {
    public static let host = "huggingface.co"
    /// Where users create an access token. A read-only ("Read") token is all Pocketfire needs.
    public static let tokenSettingsURL = URL(string: "https://huggingface.co/settings/tokens")!

    let session: URLSession
    private let baseURL: URL

    public init(session: URLSession = .shared, baseURL: URL = URL(string: "https://huggingface.co")!) {
        self.session = session
        self.baseURL = baseURL
    }

    /// Basic shape check before any network call: HF user tokens start with `hf_`.
    public static func looksLikeToken(_ token: String) -> Bool {
        let trimmed = token.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.hasPrefix("hf_") && trimmed.count >= 20 && !trimmed.contains(where: \.isWhitespace)
    }

    /// Adds the token to a request, but only if the request goes to Hugging Face over HTTPS.
    public static func authorize(_ request: URLRequest, token: String?) -> URLRequest {
        guard let token,
              let url = request.url, url.scheme == "https",
              let urlHost = url.host(), urlHost == host || urlHost.hasSuffix(".\(host)")
        else { return request }
        var request = request
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        return request
    }

    /// Checks a token with Hugging Face and returns the account it belongs to.
    public func whoAmI(token: String) async throws -> HuggingFaceUser {
        var request = URLRequest(url: baseURL.appending(path: "api/whoami-v2"))
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.timeoutInterval = 20
        let (data, response) = try await session.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        switch status {
        case 200:
            return try JSONDecoder().decode(HuggingFaceUser.self, from: data)
        case 401, 403:
            throw HuggingFaceError.invalidToken
        default:
            throw HuggingFaceError.badResponse(statusCode: status)
        }
    }
}

import Foundation

/// A model in Hugging Face search results.
public struct HubModelSummary: Decodable, Sendable, Hashable, Identifiable {
    public let id: String
    public let downloads: Int?
    public let likes: Int?
    public let tags: [String]?
    public let pipelineTag: String?

    private enum CodingKeys: String, CodingKey {
        case id, downloads, likes, tags
        case pipelineTag = "pipeline_tag"
    }

    public init(id: String, downloads: Int? = nil, likes: Int? = nil, tags: [String]? = nil, pipelineTag: String? = nil) {
        self.id = id
        self.downloads = downloads
        self.likes = likes
        self.tags = tags
        self.pipelineTag = pipelineTag
    }

    /// Text or vision-language chat models. Speech, image-generation and embedding repos are left out,
    /// because Pocketfire can't run them.
    public var isChatModel: Bool {
        let chatPipelines: Set<String> = ["text-generation", "image-text-to-text", "image-to-text", "visual-question-answering"]
        if let pipelineTag, !chatPipelines.contains(pipelineTag) { return false }
        let excluded = ["mlx-audio", "text-to-speech", "automatic-speech-recognition", "sentence-similarity", "feature-extraction"]
        return !(tags ?? []).contains(where: excluded.contains)
    }

    /// "Qwen3-1.7B-4bit" from "mlx-community/Qwen3-1.7B-4bit".
    public var name: String { id.split(separator: "/").last.map(String.init) ?? id }

    /// True when the repo name or tags suggest an uncensored or adult model. See `ContentPolicy`.
    public var looksUncensored: Bool { ContentPolicy.isBlocked(repo: id, tags: tags ?? []) }
}

/// Details of one model repo from `/api/models/<repo>`.
public struct HubModelInfo: Decodable, Sendable, Equatable {
    public let id: String
    /// `false`, or `"auto"` / `"manual"` when the author requires accepting terms first.
    public let isGated: Bool
    public let license: String?
    public let tags: [String]
    public let pipelineTag: String?

    private enum CodingKeys: String, CodingKey {
        case id, gated, tags, cardData
        case pipelineTag = "pipeline_tag"
    }

    private struct CardData: Decodable {
        let license: String?
    }

    public init(id: String, isGated: Bool = false, license: String? = nil, tags: [String] = [], pipelineTag: String? = nil) {
        self.id = id
        self.isGated = isGated
        self.license = license
        self.tags = tags
        self.pipelineTag = pipelineTag
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        if let flag = try? container.decode(Bool.self, forKey: .gated) {
            isGated = flag
        } else {
            isGated = (try? container.decode(String.self, forKey: .gated)) != nil
        }
        tags = (try? container.decode([String].self, forKey: .tags)) ?? []
        pipelineTag = try? container.decode(String.self, forKey: .pipelineTag)
        license = (try? container.decode(CardData.self, forKey: .cardData))?.license
    }

    public var looksUncensored: Bool { ContentPolicy.isBlocked(repo: id, tags: tags) }
}

/// Models and adapters Pocketfire won't offer or download: ones whose repo name or tags say they're
/// uncensored or made for adult content. They're left out of search, and downloads of them refuse to
/// start. Ones already on the device are kept.
public enum ContentPolicy {
    /// Words in a repo name or tag that mark an uncensored or adult model.
    /// `not-for-all-audiences` is the tag Hugging Face itself uses for adult content.
    static let blockedTerms = ["uncensored", "abliterated", "nsfw", "unfiltered", "lewd", "erotic", "not-for-all-audiences"]

    public static func isBlocked(repo: String, tags: [String] = []) -> Bool {
        let haystack = ([repo] + tags).joined(separator: " ").lowercased()
        return blockedTerms.contains { haystack.contains($0) }
    }

    public struct BlockedError: LocalizedError, Equatable {
        public let isAdapter: Bool

        public init(isAdapter: Bool = false) {
            self.isAdapter = isAdapter
        }

        public var errorDescription: String? {
            isAdapter ? "This adapter isn't available in Pocketfire." : "This model isn't available in Pocketfire."
        }
    }
}

/// Turns what someone pastes into a repo id: `org/name`, a huggingface.co or hf.co link, with or
/// without `/tree/main` or `/blob/...` on the end.
public enum RepoReference {
    public static func parse(_ input: String) -> String? {
        var text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        let hubHosts: Set<String> = ["huggingface.co", "www.huggingface.co", "hf.co"]
        if let url = URL(string: text), let host = url.host()?.lowercased() {
            guard hubHosts.contains(host) else { return nil }
            text = url.path()
        }
        var parts = text.split(separator: "/").map(String.init).filter { !$0.isEmpty }
        // A link typed without "https://" ("huggingface.co/org/name") has no host, only a path.
        if let first = parts.first, hubHosts.contains(first.lowercased()) { parts.removeFirst() }
        // Skip a leading "models" segment some links have.
        let trimmed = parts.first == "models" ? Array(parts.dropFirst()) : parts
        guard trimmed.count >= 2 else { return nil }
        let org = trimmed[0], name = trimmed[1]
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_."))
        guard org.unicodeScalars.allSatisfy(allowed.contains), name.unicodeScalars.allSatisfy(allowed.contains),
              !org.hasPrefix("."), !name.hasPrefix(".")
        else { return nil }
        return "\(org)/\(name)"
    }
}

/// Groups repos that are the same model at different quantizations, e.g. `Qwen3-1.7B-4bit` and `-8bit`.
public enum ModelVariants {
    /// Splits a repo name at its first quantization part: `Qwen3-1.7B-4bit-DWQ-053125` →
    /// (`Qwen3-1.7B`, `4bit-DWQ-053125`). A trailing `MLX` before it (`…-MLX-MXFP4`) belongs to neither.
    private static func split(_ name: String) -> (base: String, quantization: [String])? {
        let parts = name.split(separator: "-").map(String.init)
        guard let index = parts.firstIndex(where: isQuantizationPart), index > 0 else { return nil }
        var baseParts = Array(parts[..<index])
        if baseParts.count > 1, baseParts.last?.lowercased() == "mlx" { baseParts.removeLast() }
        return (baseParts.joined(separator: "-"), Array(parts[index...]))
    }

    private static func isQuantizationPart(_ part: String) -> Bool {
        let lower = part.lowercased()
        if ["mxfp4", "nvfp4", "mxfp8", "bf16", "fp16", "fp32", "float16", "bfloat16"].contains(lower) { return true }
        return lower.count == 4 && lower.hasSuffix("bit") && lower.first?.isNumber == true
    }

    /// "Qwen3-1.7B" for "Qwen3-1.7B-4bit". Names without a known quantization are returned unchanged.
    public static func baseName(of name: String) -> String {
        split(name)?.base ?? name
    }

    /// "4-bit", "8-bit", "BF16", "4-bit (DWQ)", "4-bit (MXFP4)"… from a repo name, or `nil` when the
    /// name doesn't say.
    public static func quantizationLabel(ofName name: String) -> String? {
        guard let parts = split(name)?.quantization, let first = parts.first else { return nil }
        let lower = first.lowercased()
        if lower.hasSuffix("bit"), let bits = lower.first?.wholeNumberValue {
            // A method such as DWQ or AWQ may follow; dates and version numbers don't count.
            if let method = parts.dropFirst().first(where: { $0.count <= 5 && $0.contains(where: \.isLetter) }) {
                return "\(bits)-bit (\(method.uppercased()))"
            }
            return "\(bits)-bit"
        }
        switch lower {
        case "mxfp4", "nvfp4": return "4-bit (\(first.uppercased()))"
        case "mxfp8": return "8-bit (MXFP8)"
        case "float16", "fp16": return "FP16"
        case "bfloat16", "bf16": return "BF16"
        default: return first.uppercased()
        }
    }

    /// Other repos in `results` that are the same model as `repo` at a different quantization.
    public static func siblings(of repo: String, in results: [HubModelSummary]) -> [HubModelSummary] {
        let org = repo.split(separator: "/").first.map(String.init) ?? ""
        let base = baseName(of: repo.split(separator: "/").last.map(String.init) ?? repo).lowercased()
        return results.filter { candidate in
            !candidate.looksUncensored
                && candidate.id != repo
                && candidate.id.hasPrefix(org + "/")
                && baseName(of: candidate.name).lowercased() == base
                && quantizationLabel(ofName: candidate.name) != nil
        }
    }
}

extension HuggingFaceClient {
    /// Organization whose repos are converted for MLX.
    public static let mlxCommunity = "mlx-community"

    /// Searches MLX models, most downloaded first. Uncensored and adult models (`ContentPolicy`) are
    /// left out. Pass `author: nil` to search every organization's
    /// MLX-tagged repos.
    public func searchModels(
        query: String, author: String? = HuggingFaceClient.mlxCommunity, limit: Int = 30
    ) async throws -> [HubModelSummary] {
        var components = URLComponents(url: baseURL.appending(path: "api/models"), resolvingAgainstBaseURL: false)!
        var items = [
            URLQueryItem(name: "search", value: query),
            URLQueryItem(name: "sort", value: "downloads"),
            URLQueryItem(name: "direction", value: "-1"),
            URLQueryItem(name: "limit", value: String(limit)),
            URLQueryItem(name: "filter", value: "mlx"),
        ]
        if let author { items.append(URLQueryItem(name: "author", value: author)) }
        components.queryItems = items
        var request = URLRequest(url: components.url!)
        request.timeoutInterval = 20
        let (data, response) = try await session.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else { throw HuggingFaceError.badResponse(statusCode: status) }
        return try JSONDecoder().decode([HubModelSummary].self, from: data).filter { $0.isChatModel && !$0.looksUncensored }
    }

    /// Throws `ContentPolicy.BlockedError` for a repo Pocketfire won't download. Checks the repo's
    /// name, then its tags; when the tags can't be loaded (offline, gated, server error), the name
    /// check alone decides.
    /// The tag lookup gives up after a few seconds, so a slow Hub doesn't hold up the download.
    public func ensureAllowed(repo: String, token: String?, isAdapter: Bool = false) async throws {
        guard !ContentPolicy.isBlocked(repo: repo) else { throw ContentPolicy.BlockedError(isAdapter: isAdapter) }
        let info: HubModelInfo?
        do {
            info = try await modelInfo(repo: repo, token: token, timeout: 8)
        } catch is CancellationError {
            throw CancellationError()
        } catch let error as URLError where error.code == .cancelled {
            throw CancellationError()
        } catch {
            info = nil
        }
        if info?.looksUncensored == true { throw ContentPolicy.BlockedError(isAdapter: isAdapter) }
    }

    /// Repo details: gating, license and tags.
    public func modelInfo(repo: String, token: String?, timeout: TimeInterval = 20) async throws -> HubModelInfo {
        var request = Self.authorize(URLRequest(url: baseURL.appending(path: "api/models/\(repo)")), token: token)
        request.timeoutInterval = timeout
        let (data, response) = try await session.data(for: request)
        switch (response as? HTTPURLResponse)?.statusCode ?? 0 {
        case 200: return try JSONDecoder().decode(HubModelInfo.self, from: data)
        case 401, 403: throw HuggingFaceError.gated
        case 404: throw HuggingFaceError.notFound
        case let status: throw HuggingFaceError.badResponse(statusCode: status)
        }
    }

    /// The repo's `config.json`, which says which architecture the model uses.
    public func fetchConfig(repo: String, token: String?) async throws -> Data {
        var request = Self.authorize(URLRequest(url: ModelFiles.downloadURL(repo: repo, path: "config.json")), token: token)
        request.timeoutInterval = 20
        let (data, response) = try await session.data(for: request)
        switch (response as? HTTPURLResponse)?.statusCode ?? 0 {
        case 200: return data
        case 401, 403: throw HuggingFaceError.gated
        case 404: throw HuggingFaceError.notFound
        case let status: throw HuggingFaceError.badResponse(statusCode: status)
        }
    }
}

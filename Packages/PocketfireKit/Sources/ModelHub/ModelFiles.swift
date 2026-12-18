import Foundation

/// A file in a Hugging Face model repository.
public struct RepoFile: Decodable, Sendable, Equatable {
    /// Git LFS details. Present for large files such as weights.
    public struct LFS: Decodable, Sendable, Equatable {
        /// SHA-256 of the file's contents, as lowercase hex.
        public let oid: String
        public let size: Int64

        public init(oid: String, size: Int64) {
            self.oid = oid
            self.size = size
        }
    }

    public let path: String
    /// Size in bytes. For LFS files (the weights) the tree API reports the real size here.
    public let size: Int64
    public let type: String
    /// Git blob id: SHA-1 of `"blob <size>\0"` followed by the contents. Identifies non-LFS files.
    public let oid: String?
    public let lfs: LFS?

    public init(path: String, size: Int64, type: String = "file", oid: String? = nil, lfs: LFS? = nil) {
        self.path = path
        self.size = size
        self.type = type
        self.oid = oid
        self.lfs = lfs
    }

    /// The checksum a downloaded copy must match, or `nil` if the listing didn't include one.
    public var expectedChecksum: FileChecksum.Expected? {
        if let lfs { return .sha256(lfs.oid.lowercased()) }
        if let oid { return .gitBlobSHA1(oid.lowercased()) }
        return nil
    }
}

/// Which files of a model repo Pocketfire downloads, and where they come from.
public enum ModelFiles {
    /// Everything MLX needs to load and run a model: weights, configs, tokenizer and chat template.
    /// READMEs, images, GGUF and PyTorch weights are skipped to save space.
    public static func required(from files: [RepoFile]) -> [RepoFile] {
        files.filter { file in
            // Sub-folders (e.g. `onnx/`, `original/`) hold formats MLX doesn't use.
            guard file.type == "file", !file.path.contains("/") else { return false }
            let name = file.path.lowercased()
            return name.hasSuffix(".safetensors")
                || name.hasSuffix(".json")
                || name.hasSuffix(".jinja")
                || name.hasSuffix(".tiktoken")
                || name == "tokenizer.model"
                || (name.hasSuffix(".txt") && !name.hasPrefix("license"))
        }
    }

    /// Whether a downloaded file is needed to load and run the model. Others (model cards, licenses,
    /// unused configs) can be deleted to save space.
    public static func isNeededToRun(_ fileName: String) -> Bool {
        let name = fileName.lowercased()
        if name.hasSuffix(".safetensors") || name.hasSuffix(".tiktoken") || name.hasSuffix(".jinja") { return true }
        let needed: Set<String> = [
            "config.json", "model.safetensors.index.json", "generation_config.json",
            "tokenizer.json", "tokenizer_config.json", "tokenizer.model", "special_tokens_map.json",
            "added_tokens.json", "vocab.json", "vocab.txt", "merges.txt", "chat_template.json",
            "preprocessor_config.json", "processor_config.json", "video_preprocessor_config.json",
            "adapter_config.json",
        ]
        return needed.contains(name)
    }

    public static func downloadURL(repo: String, path: String, revision: String = "main") -> URL {
        URL(string: "https://\(HuggingFaceClient.host)/\(repo)/resolve/\(revision)/")!
            .appending(path: path)
    }

    public static func treeURL(repo: String, revision: String = "main") -> URL {
        URL(string: "https://\(HuggingFaceClient.host)/api/models/\(repo)/tree/\(revision)")!
    }

    /// A folder name for a repo id that is safe on disk: `mlx-community/Qwen3-0.6B-4bit` → `mlx-community--Qwen3-0.6B-4bit`.
    public static func folderName(for repo: String) -> String {
        repo.replacingOccurrences(of: "/", with: "--")
    }
}

extension HuggingFaceClient {
    /// Lists the files at the top of a model repo. Gated repos need a token whose account accepted the license.
    public func listFiles(repo: String, token: String?) async throws -> [RepoFile] {
        let request = Self.authorize(URLRequest(url: ModelFiles.treeURL(repo: repo)), token: token)
        let (data, response) = try await session.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        switch status {
        case 200:
            return try JSONDecoder().decode([RepoFile].self, from: data)
        case 401, 403:
            throw HuggingFaceError.gated
        case 404:
            throw HuggingFaceError.notFound
        default:
            throw HuggingFaceError.badResponse(statusCode: status)
        }
    }
}

/// Splits a reasoning model's `<think>…</think>` block from its answer while text streams in.
/// Pocketfire shows only the answer for now; the Thinking view can use `thinking` later.
public struct ThinkingFilter: Sendable {
    public private(set) var thinking = ""
    public private(set) var answer = ""
    private var raw = ""

    public init() {}

    /// Feed the next streamed chunk. Returns the visible answer so far.
    @discardableResult
    public mutating func append(_ chunk: String) -> String {
        raw += chunk
        let open = "<think>", close = "</think>"
        let trimmedStart = raw.drop { $0.isWhitespace }
        if trimmedStart.hasPrefix(open) {
            let afterOpen = trimmedStart.dropFirst(open.count)
            if let closeRange = afterOpen.range(of: close) {
                thinking = String(afterOpen[..<closeRange.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
                answer = String(String(afterOpen[closeRange.upperBound...]).drop { $0.isWhitespace })
            } else {
                thinking = String(afterOpen).trimmingCharacters(in: .whitespacesAndNewlines)
                answer = ""
            }
        } else if open.hasPrefix(String(trimmedStart)) {
            // The first characters might still become "<think>"; hide them until we know.
            answer = ""
        } else {
            answer = String(trimmedStart)
        }
        return answer
    }
}

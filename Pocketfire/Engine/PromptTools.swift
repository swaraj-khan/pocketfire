import Foundation
import Synchronization
import Tokenizers

/// Developer tools that need a model's tokenizer but not its weights: the tokenizer playground, the
/// raw prompt inspector and the chat template editor. They run without loading the model into memory.
enum PromptTools {
    /// The exact text a model reads for a set of messages, after its chat template is applied.
    struct RenderedPrompt: Sendable, Equatable {
        let text: String
        let tokenCount: Int
    }

    /// One token from the playground: its id and the text it stands for.
    struct Token: Sendable, Equatable, Identifiable {
        let id: Int
        let tokenID: Int
        let text: String
    }

    enum ToolError: LocalizedError {
        case notInstalled
        case template(String)

        var errorDescription: String? {
            switch self {
            case .notInstalled: "Download this model first."
            case .template(let message): "The chat template couldn't be applied: \(message)"
            }
        }
    }

    /// Splits `text` into tokens the way the model does (no special tokens added).
    static func tokenize(_ text: String, folder: URL) async throws -> [Token] {
        let tokenizer = try await TokenizerCache.shared.tokenizer(for: folder)
        let ids = tokenizer.encode(text: text, addSpecialTokens: false)
        return ids.enumerated().map { index, id in
            Token(id: index, tokenID: id, text: tokenizer.decode(tokens: [id], skipSpecialTokens: false))
        }
    }

    /// Applies the chat template (or `template`, when given) to `messages` and returns the text the model
    /// reads, special tokens included.
    static func render(
        messages: [[String: String]], folder: URL, template: String? = nil
    ) async throws -> RenderedPrompt {
        let tokenizer = try await TokenizerCache.shared.tokenizer(for: folder)
        let tokens: [Int]
        do {
            tokens = try tokenizer.applyChatTemplate(
                messages: messages,
                chatTemplate: template.map { .literal($0) },
                addGenerationPrompt: true,
                truncation: false,
                maxLength: nil,
                tools: nil,
                // Matches what the engine sends, so the inspector shows what the model really gets.
                additionalContext: ReplyRequest.templateContext
            )
        } catch Tokenizers.TokenizerError.missingChatTemplate {
            throw ToolError.template("this model has no chat template.")
        } catch {
            throw ToolError.template(String(describing: error))
        }
        return RenderedPrompt(text: tokenizer.decode(tokens: tokens, skipSpecialTokens: false), tokenCount: tokens.count)
    }

    /// The chat template that ships with the model, read from its files.
    static func bundledTemplate(folder: URL) -> String? {
        if let data = try? Data(contentsOf: folder.appending(path: "chat_template.jinja")),
           let text = String(data: data, encoding: .utf8), !text.isEmpty {
            return text
        }
        for file in ["chat_template.json", "tokenizer_config.json"] {
            guard let data = try? Data(contentsOf: folder.appending(path: file)),
                  let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
            else { continue }
            if let template = root["chat_template"] as? String { return template }
            // Some configs list several named templates; "default" is the one used for chat.
            if let list = root["chat_template"] as? [[String: Any]] {
                let named = list.first { $0["name"] as? String == "default" } ?? list.first
                if let template = named?["template"] as? String { return template }
            }
        }
        return nil
    }

    /// A short conversation used to preview a template while editing it.
    static let sampleMessages: [[String: String]] = [
        ["role": "system", "content": "You are a helpful assistant."],
        ["role": "user", "content": "Hi! What can you do?"],
        ["role": "assistant", "content": "I can answer questions and help you write."],
        ["role": "user", "content": "Write a haiku about the sea."],
    ]
}

extension ReplyRequest {
    /// Extra values the engine passes to chat templates. Qwen3 reasons before answering by default,
    /// which is slow on a phone; other models' templates ignore this flag.
    static let templateContext: [String: any Sendable] = ["enable_thinking": false]

    /// The messages the engine sends for this request, as chat template input (text only; photos are
    /// added by the model's processor).
    var templateMessages: [[String: String]] {
        let (history, prompt) = trimmedHistory()
        return [["role": "system", "content": systemPrompt]]
            + history.map { ["role": $0.role.rawValue, "content": $0.text] }
            + [["role": "user", "content": prompt]]
    }
}

/// Loaded tokenizers, kept so tools and repeated checks don't parse `tokenizer.json` (often several MB)
/// again each time. Holds the two most recently used.
actor TokenizerCache {
    static let shared = TokenizerCache()

    private var entries: [URL: any Tokenizers.Tokenizer] = [:]
    private var recent: [URL] = []
    private static let capacity = 2

    func tokenizer(for folder: URL) async throws -> any Tokenizers.Tokenizer {
        let key = folder.standardizedFileURL
        if let cached = entries[key] {
            recent.removeAll { $0 == key }
            recent.append(key)
            return cached
        }
        guard FileManager.default.fileExists(atPath: key.appending(path: "tokenizer_config.json").path(percentEncoded: false))
            || FileManager.default.fileExists(atPath: key.appending(path: "tokenizer.json").path(percentEncoded: false))
        else { throw PromptTools.ToolError.notInstalled }
        let tokenizer = try await AutoTokenizer.from(modelFolder: key)
        entries[key] = tokenizer
        recent.removeAll { $0 == key }
        recent.append(key)
        while recent.count > Self.capacity {
            entries[recent.removeFirst()] = nil
        }
        return tokenizer
    }

    /// Forgets a model's tokenizer, e.g. after the model is deleted.
    func remove(folder: URL) {
        let key = folder.standardizedFileURL
        entries[key] = nil
        recent.removeAll { $0 == key }
    }
}

/// Chat template overrides the user wrote for a model, saved as `.jinja` files in Application Support.
enum ChatTemplateStore {
    private static var folder: URL {
        URL.applicationSupportDirectory.appending(path: "ChatTemplates", directoryHint: .isDirectory)
    }

    private static func file(for modelID: String) -> URL {
        folder.appending(path: modelID.replacingOccurrences(of: "/", with: "__") + ".jinja")
    }

    /// The user's template for `modelID`, or `nil` to use the model's own.
    static func template(for modelID: String) -> String? {
        guard let data = try? Data(contentsOf: file(for: modelID)) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func save(_ template: String, for modelID: String) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data(template.utf8).write(to: file(for: modelID), options: .atomic)
    }

    static func remove(for modelID: String) {
        try? FileManager.default.removeItem(at: file(for: modelID))
    }
}

/// The template the engine's tokenizer should use instead of the model's own. Set before each reply,
/// so an edited template takes effect without reloading the model.
final class ChatTemplateOverride: Sendable {
    private let value = Mutex<String?>(nil)

    var template: String? {
        get { value.withLock { $0 } }
        set { value.withLock { $0 = newValue } }
    }
}

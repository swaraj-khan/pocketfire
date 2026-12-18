#if !targetEnvironment(simulator)
import Foundation
import MLXLMCommon
import Tokenizers

/// Loads a model folder's tokenizer with swift-transformers and adapts it to MLX's `Tokenizer` protocol.
///
/// This is the same bridge mlx-swift-lm's `#huggingFaceTokenizerLoader()` macro generates, written out by
/// hand so the project doesn't depend on a compiler macro plug-in.
struct TransformersTokenizerLoader: MLXLMCommon.TokenizerLoader {
    /// A chat template the user wrote, used instead of the model's own when set.
    let templateOverride: ChatTemplateOverride

    func load(from directory: URL) async throws -> any MLXLMCommon.Tokenizer {
        let upstream = try await TokenizerCache.shared.tokenizer(for: directory)
        return TokenizerBridge(upstream: upstream, templateOverride: templateOverride)
    }
}

private struct TokenizerBridge: MLXLMCommon.Tokenizer {
    let upstream: any Tokenizers.Tokenizer
    let templateOverride: ChatTemplateOverride

    func encode(text: String, addSpecialTokens: Bool) -> [Int] {
        upstream.encode(text: text, addSpecialTokens: addSpecialTokens)
    }

    func decode(tokenIds: [Int], skipSpecialTokens: Bool) -> String {
        upstream.decode(tokens: tokenIds, skipSpecialTokens: skipSpecialTokens)
    }

    func convertTokenToId(_ token: String) -> Int? { upstream.convertTokenToId(token) }
    func convertIdToToken(_ id: Int) -> String? { upstream.convertIdToToken(id) }

    var bosToken: String? { upstream.bosToken }
    var eosToken: String? { upstream.eosToken }
    var unknownToken: String? { upstream.unknownToken }

    func applyChatTemplate(
        messages: [[String: any Sendable]],
        tools: [[String: any Sendable]]?,
        additionalContext: [String: any Sendable]?
    ) throws -> [Int] {
        do {
            return try upstream.applyChatTemplate(
                messages: messages,
                chatTemplate: templateOverride.template.map { .literal($0) },
                addGenerationPrompt: true,
                truncation: false,
                maxLength: nil,
                tools: tools,
                additionalContext: additionalContext
            )
        } catch Tokenizers.TokenizerError.missingChatTemplate {
            throw MLXLMCommon.TokenizerError.missingChatTemplate
        }
    }
}
#endif

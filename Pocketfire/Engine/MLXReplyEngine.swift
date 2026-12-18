#if !targetEnvironment(simulator)
import Foundation
import MLX
import MLXLLM
import MLXLMCommon
import MLXVLM
import ModelHub
import os
import Tokenizers
import UIKit

/// Runs downloaded MLX models on the iPhone's GPU.
///
/// One model stays loaded and is reused across replies; switching models unloads the previous one first,
/// because two models rarely fit in an app's memory budget at once.
@MainActor
final class MLXReplyEngine: ReplyEngine {
    enum EngineError: LocalizedError {
        case notEnoughMemory(needed: Int64, available: Int64)

        var errorDescription: String? {
            switch self {
            case .notEnoughMemory(let needed, let available):
                let format = { ByteCountFormatter.string(fromByteCount: $0, countStyle: .memory) }
                return "This model needs about \(format(needed)) of memory, but only \(format(available)) is free. Close other apps or choose a smaller model."
            }
        }
    }

    private let logger = Logger(subsystem: "com.swarajkhan.pocketfire", category: "Engine")
    private var container: ModelContainer?
    private var loadedModelID: String?
    private var isGenerating = false
    /// The user's chat template for the loaded model, read by its tokenizer on every reply.
    private let templateOverride = ChatTemplateOverride()

    init() {
        // Keep MLX's buffer cache small so freed memory goes back to the system quickly.
        Memory.cacheLimit = 32 * 1024 * 1024
        Task { [weak self] in
            for await _ in NotificationCenter.default.notifications(named: UIApplication.didReceiveMemoryWarningNotification) {
                guard let self else { return }
                Memory.clearCache()
                if !self.isGenerating { self.unload() }
            }
        }
    }

    func unload() {
        container = nil
        loadedModelID = nil
        Memory.clearCache()
    }

    func reply(to request: ReplyRequest) -> AsyncThrowingStream<ReplyEvent, Error> {
        AsyncThrowingStream { continuation in
            let task = Task { @MainActor in
                self.isGenerating = true
                defer { self.isGenerating = false }
                do {
                    let container = try await self.loadIfNeeded(request) { continuation.yield(.loadingModel) }
                    self.templateOverride.template = ChatTemplateStore.template(for: request.modelID)
                    let (history, prompt) = request.trimmedHistory()
                    self.logger.info("Generating with \(request.modelID, privacy: .public): \(history.count) earlier messages, \(request.images.count) images")

                    // Top-k 20 follows Qwen's recommendation for non-thinking mode and keeps small models
                    // on topic; the chat's temperature and top-p (default 0.8) set how varied replies are.
                    let parameters = GenerateParameters(
                        maxTokens: request.maxTokens,
                        temperature: Float(request.temperature),
                        topP: Float(request.topP),
                        topK: 20
                    )
                    let session = ChatSession(
                        container,
                        history: [.system(request.systemPrompt)] + history.map { Self.chatMessage(role: $0.role, text: $0.text) },
                        generateParameters: parameters,
                        additionalContext: ReplyRequest.templateContext
                    )

                    var filter = ThinkingFilter()
                    var tokensPerSecond: Double?
                    var tokenCount: Int?
                    var reply = ""
                    let images = request.images.map { UserInput.Image.url($0) }
                    for try await generation in session.streamDetails(to: prompt, images: images) {
                        switch generation {
                        case .chunk(let chunk):
                            reply = filter.append(chunk)
                            continuation.yield(.text(reply))
                        case .info(let info):
                            tokenCount = info.generationTokenCount
                            if info.generateTime > 0 {
                                tokensPerSecond = Double(info.generationTokenCount) / info.generateTime
                            }
                        default:
                            break
                        }
                    }
                    self.logger.info("Reply finished at \(tokensPerSecond ?? 0, format: .fixed(precision: 1)) tok/s")
                    #if DEBUG
                    // Development builds only: shows the start of each reply in Xcode's console.
                    self.logger.debug("Reply: \(String(reply.prefix(300)), privacy: .public)")
                    #endif
                    continuation.yield(.finished(tokensPerSecond: tokensPerSecond, tokenCount: tokenCount))
                    continuation.finish()
                } catch {
                    self.logger.error("Reply failed: \(String(describing: error), privacy: .public)")
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    private func loadIfNeeded(_ request: ReplyRequest, onLoading: () -> Void) async throws -> ModelContainer {
        if let container, loadedModelID == request.modelID { return container }

        onLoading()
        unload()

        let needed = Int64(DeviceProfile.estimatedRuntimeBytes(forWeights: request.weightsBytes))
        let available = Int64(os_proc_available_memory())
        if available > 0, needed > available {
            throw EngineError.notEnoughMemory(needed: needed, available: available)
        }

        logger.info("Loading \(request.modelID, privacy: .public) from \(request.folder.path(percentEncoded: false), privacy: .public)")
        let start = ContinuousClock.now
        let loader = TransformersTokenizerLoader(templateOverride: templateOverride)
        let loaded: ModelContainer
        if request.isVisionModel {
            loaded = try await VLMModelFactory.shared.loadContainer(from: request.folder, using: loader)
        } else {
            do {
                loaded = try await LLMModelFactory.shared.loadContainer(from: request.folder, using: loader)
            } catch {
                // Some repos (e.g. Gemma 3 4B) ship a vision architecture even when used for text.
                loaded = try await VLMModelFactory.shared.loadContainer(from: request.folder, using: loader)
            }
        }
        logger.info("Loaded \(request.modelID, privacy: .public) in \(String(describing: ContinuousClock.now - start), privacy: .public)")
        container = loaded
        loadedModelID = request.modelID
        return loaded
    }

    private static func chatMessage(role: ChatMessage.Role, text: String) -> Chat.Message {
        switch role {
        case .user: .user(text)
        case .assistant: .assistant(text)
        }
    }
}
#endif

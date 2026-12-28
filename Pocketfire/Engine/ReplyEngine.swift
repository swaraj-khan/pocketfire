import Foundation
import ModelHub

/// Everything the engine needs to answer the last user message in a chat.
struct ReplyRequest: Sendable {
    let modelID: String
    let modelName: String
    let isVisionModel: Bool
    let weightsBytes: Int64
    let folder: URL
    /// The LoRA adapter to apply on top of the model, if one is active.
    let adapterFolder: URL?
    /// How strongly the adapter applies, from 0.1 to 1 (as trained).
    let adapterStrength: Double
    let systemPrompt: String
    /// The whole conversation so far; the last message is the user's new prompt.
    let messages: [ChatMessage]
    let temperature: Double
    /// Nucleus sampling: only tokens within this share of probability are considered.
    let topP: Double
    let maxTokens: Int
    let contextTokens: Int
    /// Photos attached to the new prompt, for models that can see images.
    let images: [URL]
}

enum ReplyEvent: Sendable {
    /// The model is being loaded into memory (first reply, or after switching models).
    case loadingModel
    /// The visible answer so far (thinking blocks removed).
    case text(String)
    /// `tokenCount` is how many tokens the reply used; at `maxTokens` the reply was cut off.
    case finished(tokensPerSecond: Double?, tokenCount: Int?)
}

/// Produces replies. `MLXReplyEngine` runs real models on the iPhone's GPU; `StubReplyEngine`
/// streams canned text where MLX can't run (Simulator, SwiftUI previews).
@MainActor
protocol ReplyEngine: AnyObject {
    func reply(to request: ReplyRequest) -> AsyncThrowingStream<ReplyEvent, Error>
    /// Answers the last user message with `tools` available; tool calls run on the iPhone.
    func runTools(_ request: ReplyRequest, tools: [PlaygroundTool]) -> AsyncThrowingStream<ToolRunEvent, Error>
    /// Frees the loaded model's memory (e.g. after it's deleted).
    func unload()
}

extension ReplyRequest {
    /// The prompt plus as much recent history as fits the context window, leaving room for the reply.
    /// History comes back as the text the model reads (attachments included).
    /// Uses ~4 characters per token, which is close for English and errs on the safe side.
    func trimmedHistory() -> (history: [(role: ChatMessage.Role, text: String)], prompt: String) {
        guard let last = messages.last(where: { $0.role == .user }) else { return ([], "") }
        // Attachments on the new prompt get whatever room the reply and system prompt leave.
        let promptRoomCharacters = (contextTokens - maxTokens) * 4 - systemPrompt.count - last.text.count - 400
        let prompt = last.modelText(attachmentCharacterLimit: max(promptRoomCharacters, 1_000))

        let earlier = messages.dropLast().filter { !$0.text.isEmpty || !$0.attachments.isEmpty }
        var budget = contextTokens - maxTokens - (systemPrompt.count + prompt.count) / 4
        var kept: [(role: ChatMessage.Role, text: String)] = []
        for message in earlier.reversed() {
            let text = message.modelText()
            let cost = text.count / 4 + 4
            guard budget - cost > 0 else { break }
            budget -= cost
            kept.insert((message.role, text), at: 0)
        }
        // Histories should start with a user turn; drop a leading orphaned reply.
        if kept.first?.role == .assistant { kept.removeFirst() }
        return (kept, prompt)
    }
}

// MARK: - Stub

/// Canned replies, streamed word by word. Used on the Simulator and in previews.
@MainActor
final class StubReplyEngine: ReplyEngine {
    func reply(to request: ReplyRequest) -> AsyncThrowingStream<ReplyEvent, Error> {
        AsyncThrowingStream { continuation in
            let replyIndex = request.messages.filter { $0.role == .assistant }.count
            let words = MockData.cannedReply(index: replyIndex).split(separator: " ").map(String.init)
            let task = Task {
                do {
                    try await Task.sleep(for: .milliseconds(300))
                    let start = ContinuousClock.now
                    var text = ""
                    // Stops at the length limit like a real model, so "Continue" can be tried here.
                    for word in words.prefix(request.maxTokens) {
                        try await Task.sleep(for: .milliseconds(45))
                        text += (text.isEmpty ? "" : " ") + word
                        continuation.yield(.text(text))
                    }
                    let seconds = (ContinuousClock.now - start) / .seconds(1)
                    let count = min(words.count, request.maxTokens)
                    continuation.yield(.finished(tokensPerSecond: seconds > 0 ? Double(count) / seconds : nil, tokenCount: count))
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    /// Pretends to call the tool that best matches the prompt, so the playground can be tried here.
    func runTools(_ request: ReplyRequest, tools: [PlaygroundTool]) -> AsyncThrowingStream<ToolRunEvent, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    let prompt = request.messages.last { $0.role == .user }?.text.lowercased() ?? ""
                    try await Task.sleep(for: .milliseconds(300))
                    let tool = tools.first { tool in
                        tool.name.split(separator: "_").contains { $0.count > 3 && prompt.contains($0) }
                    } ?? (prompt.contains(where: \.isNumber) ? tools.first { $0.name == "calculate" } : nil)
                    var answer = "I can answer that without a tool."
                    if let tool {
                        // "17.5% of 2,340" → "17.5% * 2340".
                        let digits = prompt.replacingOccurrences(of: " of ", with: " * ")
                            .filter { $0.isNumber || "+-*/().% ".contains($0) }
                            .trimmingCharacters(in: .whitespaces)
                        // Encoded rather than interpolated, so quotes or backslashes in the prompt stay valid JSON.
                        let arguments = tool.parameters.first
                            .flatMap { parameter in
                                try? JSONSerialization.data(withJSONObject: [parameter.name: parameter.name == "expression" ? digits : prompt])
                            }
                            .map { String(decoding: $0, as: UTF8.self) } ?? "{}"
                        continuation.yield(.toolCall(name: tool.name, arguments: arguments))
                        let result = await tool.run(arguments)
                        continuation.yield(.toolResult(name: tool.name, result: result))
                        answer = "Using \(tool.name), I found: \(result)"
                    }
                    var text = ""
                    for word in answer.split(separator: " ") {
                        try await Task.sleep(for: .milliseconds(40))
                        text += (text.isEmpty ? "" : " ") + word
                        continuation.yield(.text(text))
                    }
                    continuation.yield(.finished(tokensPerSecond: nil))
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    func unload() {}
}

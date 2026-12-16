import Foundation
import ModelHub

/// Everything the engine needs to answer the last user message in a chat.
struct ReplyRequest: Sendable {
    let modelID: String
    let modelName: String
    let isVisionModel: Bool
    let weightsBytes: Int64
    let folder: URL
    let systemPrompt: String
    /// The whole conversation so far; the last message is the user's new prompt.
    let messages: [ChatMessage]
    let temperature: Double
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
    case finished(tokensPerSecond: Double?)
}

/// Produces replies. `MLXReplyEngine` runs real models on the iPhone's GPU; `StubReplyEngine`
/// streams canned text where MLX can't run (Simulator, SwiftUI previews).
@MainActor
protocol ReplyEngine: AnyObject {
    func reply(to request: ReplyRequest) -> AsyncThrowingStream<ReplyEvent, Error>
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
                    for word in words {
                        try await Task.sleep(for: .milliseconds(45))
                        text += (text.isEmpty ? "" : " ") + word
                        continuation.yield(.text(text))
                    }
                    let seconds = (ContinuousClock.now - start) / .seconds(1)
                    continuation.yield(.finished(tokensPerSecond: seconds > 0 ? Double(words.count) / seconds : nil))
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

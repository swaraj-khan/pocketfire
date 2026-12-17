import DesignSystem
import Foundation
import Observation

/// A chat thread. Saved to disk by `StateStore`; becomes a SwiftData model in Milestone 3.
@Observable
@MainActor
final class Conversation: Identifiable {
    let id: UUID
    var title: String
    /// The model this chat uses. `nil` means "use the app's default model".
    var modelID: String?
    var messages: [ChatMessage]
    var pinned: Bool
    var updatedAt: Date
    /// Per-chat system prompt. `nil` means "use the default from Settings".
    var systemPrompt: String?
    /// Sampling temperature for the engine (0 = deterministic, 2 = very creative).
    var temperature: Double
    /// Maximum length of one reply, in tokens.
    var maxTokens: Int
    /// Text to place in the composer when the chat opens (from Shortcuts). Not saved.
    var pendingDraft: String?
    /// Attachments to place in the composer when the chat opens (from the Library). Not saved.
    var pendingAttachments: [Attachment] = []
    /// Needs Face ID to open, and its preview is hidden in the chats list.
    var isLocked: Bool
    /// A temporary chat: never written to disk, and deleted as soon as the user leaves it.
    let isEphemeral: Bool

    static let defaultTemperature = 0.7
    static let defaultMaxTokens = 1024

    init(
        id: UUID = UUID(), title: String = "New chat", modelID: String? = nil,
        messages: [ChatMessage] = [], pinned: Bool = false, updatedAt: Date = .now,
        systemPrompt: String? = nil, temperature: Double = Conversation.defaultTemperature,
        maxTokens: Int = Conversation.defaultMaxTokens, isLocked: Bool = false, isEphemeral: Bool = false
    ) {
        self.id = id
        self.title = title
        self.modelID = modelID
        self.messages = messages
        self.pinned = pinned
        self.updatedAt = updatedAt
        self.systemPrompt = systemPrompt
        self.temperature = temperature
        self.maxTokens = maxTokens
        self.isLocked = isLocked
        self.isEphemeral = isEphemeral
    }

    /// One-line summary for the chats list: the latest message text.
    var preview: String {
        guard let last = messages.last(where: { !$0.text.isEmpty || !$0.attachments.isEmpty }) else {
            return "No messages yet"
        }
        return last.text.isEmpty ? last.attachments.map(\.name).joined(separator: ", ") : Self.plainText(last.text)
    }

    /// Markdown reduced to plain text for one-line previews (`**bold**` → `bold`).
    private static func plainText(_ markdown: String) -> String {
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        guard let attributed = try? AttributedString(markdown: markdown, options: options) else { return markdown }
        return String(attributed.characters)
    }

    /// The chat as a Markdown document, for sharing and export.
    func markdownTranscript(modelName: String?) -> String {
        var lines = ["# \(title)", ""]
        if let modelName {
            lines.append("_Generated on-device with \(modelName) in Pocketfire._")
            lines.append("")
        }
        for message in messages where !message.text.isEmpty || !message.attachments.isEmpty {
            let speaker = message.role == .user ? "You" : "Pocketfire"
            lines.append("**\(speaker):**")
            lines.append("")
            if !message.attachments.isEmpty {
                lines.append("_Attached: \(message.attachments.map(\.name).joined(separator: ", "))_")
                lines.append("")
            }
            if !message.text.isEmpty {
                lines.append(message.text)
                lines.append("")
            }
        }
        return lines.joined(separator: "\n")
    }
}

struct ChatMessage: Identifiable, Hashable, Sendable, Codable {
    enum Role: String, Sendable, Codable {
        case user
        case assistant
    }

    let id: UUID
    let role: Role
    var text: String
    /// Generation speed, filled in when an assistant reply finishes.
    var tokensPerSecond: Double?
    /// Seconds from sending until the first token of the reply appeared.
    var timeToFirstToken: Double?
    /// Files and photos the user sent with this message.
    var attachments: [Attachment]

    init(
        id: UUID = UUID(), role: Role, text: String, attachments: [Attachment] = [],
        tokensPerSecond: Double? = nil, timeToFirstToken: Double? = nil
    ) {
        self.id = id
        self.role = role
        self.text = text
        self.attachments = attachments
        self.tokensPerSecond = tokensPerSecond
        self.timeToFirstToken = timeToFirstToken
    }

    private enum CodingKeys: String, CodingKey {
        case id, role, text, tokensPerSecond, timeToFirstToken, attachments
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        role = try container.decode(Role.self, forKey: .role)
        text = try container.decode(String.self, forKey: .text)
        tokensPerSecond = try container.decodeIfPresent(Double.self, forKey: .tokensPerSecond)
        timeToFirstToken = try container.decodeIfPresent(Double.self, forKey: .timeToFirstToken)
        // Chats saved before attachments existed have no key.
        attachments = try container.decodeIfPresent([Attachment].self, forKey: .attachments) ?? []
    }

    var bubbleRole: BubbleRole { role == .user ? .user : .assistant }
}

/// A suggestion shown in an empty chat. Tapping it fills the composer.
struct PromptStarter: Identifiable, Sendable {
    let id: String
    let symbol: String
    let title: String
    let subtitle: String
    let prompt: String

    static let all: [PromptStarter] = [
        PromptStarter(
            id: "summarize", symbol: "text.append", title: "Summarize",
            subtitle: "Condense text into key points", prompt: "Summarize the following in a few bullet points:\n\n"
        ),
        PromptStarter(
            id: "brainstorm", symbol: "lightbulb", title: "Brainstorm",
            subtitle: "Generate fresh ideas", prompt: "Give me 10 creative ideas for "
        ),
        PromptStarter(
            id: "explain", symbol: "graduationcap", title: "Explain simply",
            subtitle: "Make a topic easy to grasp", prompt: "Explain this like I'm new to the topic: "
        ),
        PromptStarter(
            id: "draft", symbol: "envelope", title: "Draft a message",
            subtitle: "Write an email or text", prompt: "Write a short, friendly message to "
        ),
    ]
}

enum MockData {
    /// Replies streamed by the stub engine until MLX is wired up.
    static let cannedReplies: [String] = [
        """
        Happy to help. Everything I write is generated **right here on your iPhone**, so this \
        conversation never leaves the device. Ask me to summarize, brainstorm, explain a concept \
        or draft a message.
        """,
        """
        Here's a quick plan:

        1. Break the problem into small steps.
        2. Tackle the riskiest step first.
        3. Check the result before moving on.

        Want me to go deeper on any of these?
        """,
    ]

    static func cannedReply(index: Int) -> String {
        cannedReplies[index % cannedReplies.count]
    }

    @MainActor
    static func sampleConversations(modelID: String?) -> [Conversation] {
        [
            Conversation(
                title: "Packing list for Iceland",
                modelID: modelID,
                messages: [
                    ChatMessage(role: .user, text: "What should I pack for a week in Iceland in March?"),
                    ChatMessage(
                        role: .assistant,
                        text: "Layers are key: a waterproof shell, a warm fleece, thermal base layers, "
                            + "wool socks, waterproof boots, a hat and gloves. Add microspikes for icy trails.",
                        tokensPerSecond: 38.4
                    ),
                ],
                pinned: true,
                updatedAt: .now.addingTimeInterval(-3_600)
            ),
            Conversation(
                title: "Explain recursion",
                modelID: modelID,
                messages: [
                    ChatMessage(role: .user, text: "Explain recursion like I'm five."),
                    ChatMessage(
                        role: .assistant,
                        text: "Imagine a stack of nesting dolls. To find the smallest one, you open a doll "
                            + "and do the same thing again, until there's nothing left to open.",
                        tokensPerSecond: 41.2
                    ),
                ],
                updatedAt: .now.addingTimeInterval(-86_400 * 2)
            ),
        ]
    }

    static let sampleDocuments: [Attachment] = [
        Attachment(
            kind: .document, name: "Lease agreement.pdf",
            text: "This lease begins on 1 March. Rent is due on the first of each month.",
            pageCount: 12, addedAt: .now.addingTimeInterval(-86_400)
        ),
        Attachment(
            kind: .document, name: "Trip notes.md",
            text: "Day 1: Reykjavik. Day 2: Golden Circle.", addedAt: .now.addingTimeInterval(-86_400 * 5)
        ),
    ]
}

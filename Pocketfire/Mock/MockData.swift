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
    /// Nucleus sampling: the model picks only among the most likely tokens that add up to this share.
    var topP: Double = Conversation.defaultTopP
    /// Text to place in the composer when the chat opens (from Shortcuts). Not saved.
    var pendingDraft: String?
    /// Attachments to place in the composer when the chat opens (from the Library). Not saved.
    var pendingAttachments: [Attachment] = []
    /// Reply format: normal text, or JSON (optionally with a preset shape).
    var outputFormat: OutputFormat = .text
    /// The persona last applied to this chat, shown in chat settings.
    var personaName: String?
    /// Needs Face ID to open, and its preview is hidden in the chats list.
    var isLocked: Bool
    /// A temporary chat: never written to disk, and deleted as soon as the user leaves it.
    let isEphemeral: Bool

    static let defaultTemperature = 0.7
    static let defaultMaxTokens = 1024
    /// Qwen's recommended value for non-thinking mode; works well for the other small models too.
    static let defaultTopP = 0.8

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

    /// Applies a persona's prompt, model, sampling and output format to this chat.
    func apply(_ persona: Persona) {
        systemPrompt = persona.systemPrompt
        if let modelID = persona.modelID { self.modelID = modelID }
        temperature = persona.temperature
        maxTokens = persona.maxTokens
        outputFormat = persona.outputFormat
        personaName = persona.name
    }

    /// Branch switching: shows version `index` of the user message at `messageIndex`, putting the
    /// current tail of the chat away into that message's version list.
    func showVersion(_ index: Int, ofMessageAt messageIndex: Int) {
        guard messages.indices.contains(messageIndex) else { return }
        let head = messages[messageIndex]
        guard var versions = head.versions, versions.indices.contains(index),
              let current = head.versionIndex, current != index else { return }
        var currentTail = Array(messages[messageIndex...])
        currentTail[0].versions = nil
        currentTail[0].versionIndex = nil
        versions[current] = currentTail
        var newTail = versions[index]
        guard !newTail.isEmpty else { return }
        versions[index] = []
        newTail[0].versions = versions
        newTail[0].versionIndex = index
        messages.replaceSubrange(messageIndex..., with: newTail)
    }

    /// Replaces the message at `messageIndex` (and everything after it) with `newMessage`, keeping the old
    /// tail as another version, so editing never loses an earlier branch of the chat.
    func branch(at messageIndex: Int, with newMessage: ChatMessage) {
        guard messages.indices.contains(messageIndex) else {
            messages.append(newMessage)
            return
        }
        let head = messages[messageIndex]
        var oldTail = Array(messages[messageIndex...])
        oldTail[0].versions = nil
        oldTail[0].versionIndex = nil
        var versions = head.versions ?? [[]]
        versions[head.versionIndex ?? 0] = oldTail
        versions.append([])
        var message = newMessage
        message.versions = versions
        message.versionIndex = versions.count - 1
        messages.replaceSubrange(messageIndex..., with: [message])
    }

    /// The chat as JSON, for export: title, settings and the messages currently shown.
    func jsonTranscript(modelName: String?) -> Data {
        struct Export: Encodable {
            struct Message: Encodable {
                let role: String
                let text: String
                let attachments: [String]?
                let tokensPerSecond: Double?
            }
            let title: String
            let model: String?
            let systemPrompt: String?
            let temperature: Double
            let outputFormat: String
            let exportedAt: Date
            let messages: [Message]
        }
        let export = Export(
            title: title,
            model: modelName,
            systemPrompt: systemPrompt,
            temperature: temperature,
            outputFormat: outputFormat.rawValue,
            exportedAt: .now,
            messages: messages.filter { !$0.text.isEmpty || !$0.attachments.isEmpty }.map {
                Export.Message(
                    role: $0.role.rawValue,
                    text: $0.text,
                    attachments: $0.attachments.isEmpty ? nil : $0.attachments.map(\.name),
                    tokensPerSecond: $0.tokensPerSecond
                )
            }
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .iso8601
        return (try? encoder.encode(export)) ?? Data("{}".utf8)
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
    /// Conversation branches, kept on a user message that was edited and resent. Each entry is a whole
    /// alternative tail of the chat (this message's other version plus the replies after it). The slot at
    /// `versionIndex` is the branch currently shown, and is left empty because it lives in the chat itself.
    var versions: [[ChatMessage]]?
    /// Which of `versions` is showing.
    var versionIndex: Int?
    /// True for replies generated while the chat was in a JSON reply format, so only those get a JSON badge.
    var isJSONReply: Bool?
    /// True when the reply stopped at the length limit, so it can be continued.
    var wasCutOff: Bool?
    /// The model that wrote this reply, so a report names it even after the chat switches models.
    /// `nil` for user messages and replies saved before this was recorded.
    var modelID: String?

    /// Number of versions of this message, or 1 if it was never edited.
    var versionCount: Int { versions?.count ?? 1 }

    /// Attachments on this message and on every hidden version kept under it.
    var attachmentsIncludingVersions: [Attachment] {
        attachments + (versions ?? []).flatMap { $0.flatMap(\.attachmentsIncludingVersions) }
    }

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
        case id, role, text, tokensPerSecond, timeToFirstToken, attachments, versions, versionIndex, isJSONReply, wasCutOff, modelID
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
        versions = try container.decodeIfPresent([[ChatMessage]].self, forKey: .versions)
        versionIndex = try container.decodeIfPresent(Int.self, forKey: .versionIndex)
        isJSONReply = try container.decodeIfPresent(Bool.self, forKey: .isJSONReply)
        wasCutOff = try container.decodeIfPresent(Bool.self, forKey: .wasCutOff)
        modelID = try container.decodeIfPresent(String.self, forKey: .modelID)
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

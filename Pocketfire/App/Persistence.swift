import Foundation
import ModelHub
import OSLog

/// Everything Pocketfire saves between launches. A JSON stand-in until SwiftData arrives in Milestone 3.
struct PersistedState: Codable, Sendable {
    var conversations: [ConversationSnapshot]
    var installedModelIDs: [String]
    var defaultModelID: String?
    var acceptedLicenses: [String]
    /// The user's own personas. Optional so older saves still load.
    var personas: [Persona]?
    /// Library documents. Optional so state saved before the Library worked still loads.
    var documents: [Attachment]?
    /// Models the user added from Hugging Face (outside the curated catalog). Optional for older saves.
    var customModels: [CatalogModel]?
    /// LoRA adapters and which one each model uses. Optional for older saves.
    var adapters: [LoRAAdapter]?
    var activeAdapterIDs: [String: UUID]?
}

/// A value copy of `Conversation` that can be encoded.
struct ConversationSnapshot: Codable, Sendable {
    var id: UUID
    var title: String
    var modelID: String?
    var messages: [ChatMessage]
    var pinned: Bool
    var updatedAt: Date
    var systemPrompt: String?
    var temperature: Double?
    var maxTokens: Int?
    var topP: Double?
    /// Optional so chats saved before chat locks existed still load.
    var isLocked: Bool?
    var outputFormat: OutputFormat?
    var personaName: String?
}

extension Conversation {
    convenience init(snapshot: ConversationSnapshot) {
        self.init(
            id: snapshot.id,
            title: snapshot.title,
            modelID: snapshot.modelID,
            // Drop empty replies left behind if the app quit mid-generation.
            messages: snapshot.messages.filter { $0.role == .user || !$0.text.isEmpty },
            pinned: snapshot.pinned,
            updatedAt: snapshot.updatedAt,
            systemPrompt: snapshot.systemPrompt,
            temperature: snapshot.temperature ?? Conversation.defaultTemperature,
            maxTokens: snapshot.maxTokens ?? Conversation.defaultMaxTokens,
            isLocked: snapshot.isLocked ?? false
        )
        outputFormat = snapshot.outputFormat ?? .text
        topP = snapshot.topP ?? Conversation.defaultTopP
        personaName = snapshot.personaName
    }

    var snapshot: ConversationSnapshot {
        ConversationSnapshot(
            id: id, title: title, modelID: modelID, messages: messages, pinned: pinned,
            updatedAt: updatedAt, systemPrompt: systemPrompt, temperature: temperature, maxTokens: maxTokens,
            topP: topP == Conversation.defaultTopP ? nil : topP,
            isLocked: isLocked ? true : nil,
            outputFormat: outputFormat == .text ? nil : outputFormat,
            personaName: personaName
        )
    }
}

/// Reads and writes `PersistedState` as a JSON file in Application Support.
enum StateStore {
    private static let logger = Logger(subsystem: "com.swarajkhan.pocketfire", category: "StateStore")

    static var fileURL: URL {
        URL.applicationSupportDirectory.appending(path: "pocketfire-state.json")
    }

    static func load() -> PersistedState? {
        let url = fileURL
        guard FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) else { return nil }
        do {
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            return try decoder.decode(PersistedState.self, from: Data(contentsOf: url))
        } catch {
            logger.error("Failed to load saved state: \(error.localizedDescription)")
            return nil
        }
    }

    static func save(_ state: PersistedState) {
        do {
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            let data = try encoder.encode(state)
            try FileManager.default.createDirectory(
                at: URL.applicationSupportDirectory, withIntermediateDirectories: true
            )
            // Readable after the first unlock, so saves while the phone is locked (e.g. during
            // background downloads) still succeed. Still encrypted at rest.
            try data.write(to: fileURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        } catch {
            logger.error("Failed to save state: \(error.localizedDescription)")
        }
    }
}

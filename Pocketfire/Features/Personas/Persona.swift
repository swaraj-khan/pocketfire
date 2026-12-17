import CoreTransferable
import Foundation
import UniformTypeIdentifiers

/// How the model should format its replies. JSON formats add an instruction to the system prompt,
/// and replies are checked so the chat can show whether they're valid JSON.
///
/// This is prompt-based: small models follow it well but not perfectly, which is why every reply is
/// validated. Grammar-constrained decoding is a possible follow-up.
enum OutputFormat: String, Codable, CaseIterable, Identifiable, Sendable {
    case text
    case json
    case keyPoints
    case contacts
    case sentiment
    case todos

    var id: Self { self }

    var title: String {
        switch self {
        case .text: "Normal text"
        case .json: "JSON"
        case .keyPoints: "Key points (JSON)"
        case .contacts: "Extract contacts (JSON)"
        case .sentiment: "Sentiment (JSON)"
        case .todos: "To-do list (JSON)"
        }
    }

    var isJSON: Bool { self != .text }

    /// The shape replies should follow, shown to the model as an example.
    private var schemaExample: String? {
        switch self {
        case .text, .json: nil
        case .keyPoints: #"{"title": "string", "points": ["string"]}"#
        case .contacts: #"{"contacts": [{"name": "string", "email": "string or null", "phone": "string or null"}]}"#
        case .sentiment: #"{"sentiment": "positive | neutral | negative", "confidence": 0.0, "reason": "string"}"#
        case .todos: #"{"todos": [{"task": "string", "due": "string or null", "done": false}]}"#
        }
    }

    /// Added to the end of the system prompt. `nil` for normal text.
    var instruction: String? {
        guard isJSON else { return nil }
        var text = "Reply with a single valid JSON value and nothing else: no explanation, no Markdown, no code fences."
        if let schemaExample {
            text += " Use exactly this shape: \(schemaExample)"
        }
        return text
    }

    /// Pulls the JSON out of a reply (models sometimes wrap it in a code fence or add a sentence) and
    /// returns it pretty-printed, or `nil` if there's no valid JSON in it.
    static func extractJSON(from reply: String) -> String? {
        var candidate = reply.trimmingCharacters(in: .whitespacesAndNewlines)
        if let fenceStart = candidate.range(of: "```") {
            let afterFence = candidate[fenceStart.upperBound...]
            let body = afterFence.drop { $0 != "\n" }
            if let fenceEnd = body.range(of: "```") {
                candidate = String(body[..<fenceEnd.lowerBound])
            }
        }
        if let start = candidate.firstIndex(where: { $0 == "{" || $0 == "[" }),
           let end = candidate.lastIndex(where: { $0 == "}" || $0 == "]" }), start <= end {
            candidate = String(candidate[start...end])
        }
        guard let data = candidate.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]),
              let pretty = try? JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]),
              let string = String(data: pretty, encoding: .utf8)
        else { return nil }
        return string
    }
}

/// A saved assistant: a system prompt plus the model, sampling and output format to use with it.
/// Applying a persona to a chat copies these settings into the chat.
struct Persona: Identifiable, Codable, Hashable, Sendable {
    var id: UUID
    var name: String
    var symbol: String
    var systemPrompt: String
    /// `nil` uses the app's default model.
    var modelID: String?
    var temperature: Double
    var maxTokens: Int
    var outputFormat: OutputFormat

    init(
        id: UUID = UUID(), name: String, symbol: String = "person.crop.circle", systemPrompt: String,
        modelID: String? = nil, temperature: Double = 0.7, maxTokens: Int = 1024, outputFormat: OutputFormat = .text
    ) {
        self.id = id
        self.name = name
        self.symbol = symbol
        self.systemPrompt = systemPrompt
        self.modelID = modelID
        self.temperature = temperature
        self.maxTokens = maxTokens
        self.outputFormat = outputFormat
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, symbol, systemPrompt, modelID, temperature, maxTokens, outputFormat
    }

    /// Lenient, so preset files written by hand or by older versions still import.
    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        name = try container.decode(String.self, forKey: .name)
        symbol = try container.decodeIfPresent(String.self, forKey: .symbol) ?? "person.crop.circle"
        systemPrompt = try container.decode(String.self, forKey: .systemPrompt)
        modelID = try container.decodeIfPresent(String.self, forKey: .modelID)
        temperature = min(max(try container.decodeIfPresent(Double.self, forKey: .temperature) ?? 0.7, 0), 2)
        maxTokens = min(max(try container.decodeIfPresent(Int.self, forKey: .maxTokens) ?? 1024, 64), 8192)
        outputFormat = (try? container.decodeIfPresent(OutputFormat.self, forKey: .outputFormat)) ?? .text
    }

    var isBuiltIn: Bool { Self.builtIns.contains { $0.id == id } }

    /// Symbols offered in the persona editor.
    static let symbols = [
        "person.crop.circle", "sparkles", "graduationcap", "chevron.left.forwardslash.chevron.right",
        "globe", "pencil.and.scribble", "briefcase", "heart.text.square", "curlybraces", "lightbulb",
    ]

    static let builtIns: [Persona] = [
        Persona(
            id: UUID(uuidString: "6F1C2A10-0000-4000-8000-000000000001")!,
            name: "Translator", symbol: "globe",
            systemPrompt: "You are a translator. Translate the user's text into English, or into the language they ask for. Keep the meaning, tone and formatting. Reply with only the translation.",
            temperature: 0.2
        ),
        Persona(
            id: UUID(uuidString: "6F1C2A10-0000-4000-8000-000000000002")!,
            name: "Coding helper", symbol: "chevron.left.forwardslash.chevron.right",
            systemPrompt: "You are a senior software engineer. Give correct, concise code with a short explanation. Use fenced code blocks with the language name. Point out bugs and edge cases.",
            temperature: 0.3, maxTokens: 2048
        ),
        Persona(
            id: UUID(uuidString: "6F1C2A10-0000-4000-8000-000000000003")!,
            name: "Tutor", symbol: "graduationcap",
            systemPrompt: "You are a patient tutor. Explain step by step with simple examples, check understanding with a short question at the end, and never just hand over answers to homework.",
            temperature: 0.6
        ),
        Persona(
            id: UUID(uuidString: "6F1C2A10-0000-4000-8000-000000000004")!,
            name: "Writing editor", symbol: "pencil.and.scribble",
            systemPrompt: "You are an editor. Improve the user's text for clarity, grammar and flow while keeping their voice. Return the edited text, then a short list of the main changes.",
            temperature: 0.4
        ),
        Persona(
            id: UUID(uuidString: "6F1C2A10-0000-4000-8000-000000000005")!,
            name: "JSON extractor", symbol: "curlybraces",
            systemPrompt: "You turn the user's text into structured data. Extract only facts present in the text; use null for anything missing.",
            temperature: 0.0, outputFormat: .json
        ),
    ]
}

/// A file of personas, for sharing presets between devices or people.
struct PersonaFile: Codable, Transferable {
    var format = "pocketfire-personas"
    var version = 1
    var personas: [Persona]

    static var transferRepresentation: some TransferRepresentation {
        CodableRepresentation(contentType: .json)
            .suggestedFileName("Pocketfire Personas.json")
    }

    func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(self)
    }

    /// Reads a file of personas (or a single persona). Imported personas get new ids, so importing twice
    /// doesn't overwrite anything.
    static func decodePersonas(from data: Data) throws -> [Persona] {
        let decoder = JSONDecoder()
        let personas: [Persona]
        if let file = try? decoder.decode(PersonaFile.self, from: data) {
            personas = file.personas
        } else if let list = try? decoder.decode([Persona].self, from: data) {
            personas = list
        } else {
            personas = [try decoder.decode(Persona.self, from: data)]
        }
        return personas.map { persona in
            var copy = persona
            copy.id = UUID()
            return copy
        }
    }
}

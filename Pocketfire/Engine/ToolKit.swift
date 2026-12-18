import Foundation
import UIKit

/// A function the model may call in the tool playground. Pocketfire runs it on the iPhone and gives
/// the result back to the model, which then writes its answer.
struct PlaygroundTool: Sendable, Identifiable {
    struct Parameter: Sendable {
        let name: String
        /// JSON Schema type: "string", "number", "integer" or "boolean".
        let type: String
        let description: String
        var isRequired = true
    }

    var id: String { name }
    let name: String
    let description: String
    let parameters: [Parameter]
    /// Runs the tool with the model's arguments (a JSON object) and returns the result as text.
    let run: @Sendable (_ argumentsJSON: String) async -> String

    /// The OpenAI-style function description chat templates expect.
    var spec: [String: any Sendable] {
        var properties: [String: any Sendable] = [:]
        for parameter in parameters {
            properties[parameter.name] = ["type": parameter.type, "description": parameter.description] as [String: any Sendable]
        }
        return [
            "type": "function",
            "function": [
                "name": name,
                "description": description,
                "parameters": [
                    "type": "object",
                    "properties": properties,
                    "required": parameters.filter(\.isRequired).map(\.name),
                ] as [String: any Sendable],
            ] as [String: any Sendable],
        ]
    }

    /// Reads one argument from the model's JSON, accepting numbers written as strings.
    static func argument(_ name: String, in json: String) -> Any? {
        guard let data = json.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return nil }
        return object[name]
    }
}

/// What happens while the model works with tools, for the playground's transcript.
enum ToolRunEvent: Sendable {
    case loadingModel
    /// The answer text so far.
    case text(String)
    case toolCall(name: String, arguments: String)
    case toolResult(name: String, result: String)
    case finished(tokensPerSecond: Double?)
}

extension PlaygroundTool {
    /// Built-in tools. They only read information already on the iPhone, so the playground stays offline.
    @MainActor
    static func builtIns(appModel: AppModel) -> [PlaygroundTool] {
        [
            PlaygroundTool(
                name: "get_current_time",
                description: "Gets the current date, time and time zone on the user's iPhone.",
                parameters: []
            ) { _ in
                Date.now.formatted(date: .complete, time: .shortened) + " (\(TimeZone.current.identifier))"
            },
            PlaygroundTool(
                name: "calculate",
                description: "Evaluates an arithmetic expression with + - * / ^ and parentheses, e.g. \"2340 * 0.175\".",
                parameters: [Parameter(name: "expression", type: "string", description: "The expression to evaluate")]
            ) { json in
                guard let expression = argument("expression", in: json).map({ "\($0)" }) else {
                    return "Error: missing \"expression\"."
                }
                do {
                    let value = try Calculator.evaluate(expression)
                    return value.formatted(.number.precision(.significantDigits(1...12)).grouping(.never))
                } catch {
                    return "Error: \(error.localizedDescription)"
                }
            },
            PlaygroundTool(
                name: "get_device_status",
                description: "Gets the iPhone's battery level, charging state, Low Power Mode and temperature.",
                parameters: []
            ) { _ in
                await MainActor.run {
                    let health = appModel.health
                    let battery = health.batteryLevel.map { "\(Int(($0 * 100).rounded()))%" } ?? "unknown"
                    return "Battery: \(battery)\(health.isCharging ? ", charging" : ""). Low Power Mode: \(health.isLowPowerMode ? "on" : "off"). Temperature: \(health.thermalLabel ?? "normal")."
                }
            },
            PlaygroundTool(
                name: "search_chats",
                description: "Searches the titles and messages of the user's saved Pocketfire chats and returns matching chat titles.",
                parameters: [Parameter(name: "query", type: "string", description: "Words to look for")]
            ) { json in
                let query = (argument("query", in: json).map { "\($0)" } ?? "").lowercased()
                return await MainActor.run {
                    guard !query.isEmpty else { return "Error: missing \"query\"." }
                    let matches = appModel.conversations.filter { conversation in
                        !conversation.isLocked && (conversation.title.lowercased().contains(query)
                            || conversation.messages.contains { $0.text.lowercased().contains(query) })
                    }
                    guard !matches.isEmpty else { return "No chats mention \"\(query)\"." }
                    return matches.prefix(10).map { "- \($0.title) (\($0.updatedAt.formatted(date: .abbreviated, time: .omitted)))" }
                        .joined(separator: "\n")
                }
            },
        ]
    }

    /// A tool the user makes up in the playground: it always returns `response`, so you can see how a
    /// model decides to call a tool and uses what it gets back.
    static func custom(name: String, description: String, response: String) -> PlaygroundTool {
        PlaygroundTool(
            name: name,
            description: description,
            parameters: [Parameter(name: "input", type: "string", description: "Anything the tool needs", isRequired: false)]
        ) { _ in response }
    }
}

/// Evaluates arithmetic safely (no `NSExpression`, which can crash on bad input).
enum Calculator {
    enum CalculatorError: LocalizedError {
        case invalid(String)
        var errorDescription: String? {
            if case .invalid(let reason) = self { return reason }
            return nil
        }
    }

    static func evaluate(_ expression: String) throws -> Double {
        var parser = Parser(Array(expression.replacingOccurrences(of: ",", with: "").replacingOccurrences(of: "×", with: "*").replacingOccurrences(of: "÷", with: "/")))
        let value = try parser.parseExpression()
        parser.skipSpaces()
        guard parser.isAtEnd else { throw CalculatorError.invalid("Unexpected \"\(parser.current)\".") }
        guard value.isFinite else { throw CalculatorError.invalid("The result isn't a finite number.") }
        return value
    }

    private struct Parser {
        let characters: [Character]
        var index = 0

        init(_ characters: [Character]) { self.characters = characters }

        var isAtEnd: Bool { index >= characters.count }
        var current: Character { isAtEnd ? " " : characters[index] }

        mutating func skipSpaces() {
            while !isAtEnd, characters[index].isWhitespace { index += 1 }
        }

        // expression := term (("+" | "-") term)*
        mutating func parseExpression() throws -> Double {
            var value = try parseTerm()
            skipSpaces()
            while current == "+" || current == "-" {
                let isAddition = current == "+"
                index += 1
                let term = try parseTerm()
                value = isAddition ? value + term : value - term
                skipSpaces()
            }
            return value
        }

        // term := unary (("*" | "/") unary)*
        mutating func parseTerm() throws -> Double {
            var value = try parseUnary()
            skipSpaces()
            while current == "*" || current == "/" {
                let isMultiplication = current == "*"
                index += 1
                let operand = try parseUnary()
                if isMultiplication {
                    value *= operand
                } else {
                    guard operand != 0 else { throw CalculatorError.invalid("Division by zero.") }
                    value /= operand
                }
                skipSpaces()
            }
            return value
        }

        // unary := ("-" | "+") unary | power
        // Signs bind looser than "^", so "-2^2" is -4 as in ordinary math.
        mutating func parseUnary() throws -> Double {
            skipSpaces()
            if current == "-" { index += 1; return -(try parseUnary()) }
            if current == "+" { index += 1; return try parseUnary() }
            return try parsePower()
        }

        // power := percent ("^" unary)?
        mutating func parsePower() throws -> Double {
            let base = try parsePercent()
            skipSpaces()
            if current == "^" {
                index += 1
                return pow(base, try parseUnary())
            }
            return base
        }

        // percent := primary "%"?
        mutating func parsePercent() throws -> Double {
            var value = try parsePrimary()
            skipSpaces()
            if current == "%" { index += 1; value /= 100 }
            return value
        }

        // primary := number | "(" expression ")"
        mutating func parsePrimary() throws -> Double {
            skipSpaces()
            if current == "(" {
                index += 1
                let value = try parseExpression()
                skipSpaces()
                guard current == ")" else { throw CalculatorError.invalid("Missing \")\".") }
                index += 1
                return value
            }
            let start = index
            while !isAtEnd, characters[index].isNumber || characters[index] == "." { index += 1 }
            guard index > start, let value = Double(String(characters[start..<index])) else {
                throw CalculatorError.invalid(isAtEnd ? "The expression ends too early." : "Unexpected \"\(current)\".")
            }
            return value
        }
    }
}

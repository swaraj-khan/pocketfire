import Foundation
import Synchronization

/// A LoRA training run: the examples (already formatted with the model's chat template) and settings.
struct FineTuneJob: Sendable {
    let modelFolder: URL
    let examples: [String]
    let validation: [String]
    let iterations: Int
    let learningRate: Double
    let rank: Int
    let layers: Int
    let batchSize: Int
    /// Where `adapter_config.json` and `adapters.safetensors` are written.
    let outputFolder: URL
}

enum FineTuneEvent: Sendable {
    case loadingModel
    case step(iteration: Int, total: Int, loss: Double, tokensPerSecond: Double)
    case validation(iteration: Int, loss: Double)
    case saving
    /// Training ended (finished or stopped early) and the adapter was saved.
    case finished(finalLoss: Double?, completedIterations: Int)
}

/// Trains LoRA adapters on the iPhone. `MLXFineTuner` on devices; `StubFineTuner` on the Simulator.
@MainActor
protocol FineTuner: AnyObject {
    func train(_ job: FineTuneJob) -> AsyncThrowingStream<FineTuneEvent, Error>
}

/// What an on-device adapter was trained with, saved as `training.json` next to its weights.
struct TrainingRecord: Codable, Sendable {
    struct LossPoint: Codable, Sendable, Hashable, Identifiable {
        var step: Int
        var loss: Double
        var id: Int { step }
    }

    var examples: [TrainingExample]
    var plannedIterations: Int
    var completedIterations: Int
    var learningRate: Double
    var rank: Int
    var layers: Int
    var batchSize: Int
    /// Examples held back to check the adapter on text it didn't train on (0: it was checked on the training set).
    var validationCount: Int
    var trainingLoss: [LossPoint]
    var validationLoss: [LossPoint]
    var duration: TimeInterval?
}

/// Picks training lengths that teach without memorizing.
enum TrainingPlan {
    static let stepRange = 10...300
    /// Passes over the examples that usually teach a style without copying the examples word for word.
    static let targetPasses = 4.0
    /// More passes than this and the model is likely to repeat its examples whatever it's asked.
    static let memorizingPasses = 10.0

    static func batchSize(trainingCount: Int) -> Int { max(1, min(2, trainingCount)) }

    /// Examples used for training once some are held back for validation (see `validationCount`).
    static func trainingCount(examples: Int) -> Int { examples - validationCount(examples: examples) }

    /// About a fifth (at least one) once there are 5 or more examples; fewer are all used for training.
    static func validationCount(examples: Int) -> Int { examples >= 5 ? max(1, examples / 5) : 0 }

    /// Steps for about `targetPasses` passes over the training examples.
    static func recommendedSteps(examples: Int) -> Int {
        let training = trainingCount(examples: examples)
        guard training > 0 else { return stepRange.lowerBound }
        let steps = Int((targetPasses * Double(training) / Double(batchSize(trainingCount: training))).rounded())
        return min(max(steps, stepRange.lowerBound), stepRange.upperBound)
    }

    /// "1e-4", as the trainer's learning rate picker writes it.
    static func learningRateText(_ rate: Double) -> String {
        guard rate > 0 else { return "0" }
        let exponent = Int(floor(log10(rate)))
        let mantissa = rate / pow(10, Double(exponent))
        let rounded = (mantissa * 10).rounded() / 10
        let mantissaText = rounded == rounded.rounded() ? String(Int(rounded)) : String(rounded)
        return "\(mantissaText)e\(exponent)"
    }

    /// How many times training goes over each example.
    static func passes(steps: Int, examples: Int) -> Double {
        let training = trainingCount(examples: examples)
        guard training > 0 else { return 0 }
        return Double(steps * batchSize(trainingCount: training)) / Double(training)
    }
}

/// One thing the model should learn to answer, and how.
struct TrainingExample: Identifiable, Hashable, Codable, Sendable {
    var id = UUID()
    var prompt: String
    var response: String

    var messages: [[String: String]] {
        [["role": "user", "content": prompt], ["role": "assistant", "content": response]]
    }
}

enum TrainingData {
    /// Longer examples use a lot of memory while training, so text past this is cut.
    static let maxCharactersPerExample = 2_000

    /// Pairs of a question and the reply that followed it in saved chats (locked chats are skipped).
    @MainActor
    static func examples(from conversations: [Conversation], limit: Int = 50) -> [TrainingExample] {
        var examples: [TrainingExample] = []
        var seen = Set<String>()
        for conversation in conversations where !conversation.isLocked && !conversation.isEphemeral {
            let messages = conversation.messages
            for (user, reply) in zip(messages, messages.dropFirst())
            where user.role == .user && reply.role == .assistant && !user.text.isEmpty && !reply.text.isEmpty {
                // The same question and answer twice would only weigh it double.
                guard seen.insert(user.text + "\u{0}" + reply.text).inserted else { continue }
                examples.append(TrainingExample(prompt: user.text, response: reply.text))
                if examples.count >= limit { return examples }
            }
        }
        return examples
    }

    /// Reads JSON Lines in two of the formats mlx-lm accepts: `{"prompt", "completion"}` and
    /// `{"messages": [...]}` (the first user and assistant turns). Plain `{"text"}` lines and anything
    /// else are skipped, because examples need a message and a reply.
    static func examples(fromJSONL text: String) -> [TrainingExample] {
        text.split(whereSeparator: \.isNewline).compactMap { line in
            guard let data = line.data(using: .utf8),
                  let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
            else { return nil }
            if let prompt = object["prompt"] as? String, let completion = object["completion"] as? String {
                return TrainingExample(prompt: prompt, response: completion)
            }
            if let messages = object["messages"] as? [[String: Any]],
               let prompt = messages.first(where: { $0["role"] as? String == "user" })?["content"] as? String,
               let response = messages.first(where: { $0["role"] as? String == "assistant" })?["content"] as? String {
                return TrainingExample(prompt: prompt, response: response)
            }
            return nil
        }
    }

    /// Formats examples with the model's chat template (or the user's override from `ChatTemplateStore`,
    /// when set), so training matches how chats are sent.
    static func render(_ examples: [TrainingExample], folder: URL, template: String? = nil) async throws -> [String] {
        let tokenizer = try await TokenizerCache.shared.tokenizer(for: folder)
        return try examples.map { example in
            let trimmed = TrainingExample(
                prompt: String(example.prompt.prefix(maxCharactersPerExample)),
                response: String(example.response.prefix(maxCharactersPerExample))
            )
            let tokens = try tokenizer.applyChatTemplate(
                messages: trimmed.messages, chatTemplate: template.map { .literal($0) }, addGenerationPrompt: false,
                truncation: false, maxLength: nil, tools: nil, additionalContext: ReplyRequest.templateContext
            )
            return tokenizer.decode(tokens: tokens, skipSpecialTokens: false)
        }
    }
}

/// Lets the UI stop a training run between steps.
final class StopFlag: Sendable {
    private let value = Mutex(false)
    var isSet: Bool { value.withLock { $0 } }
    func set() { value.withLock { $0 = true } }
}

/// Pretends to train, so the fine-tuning screens work on the Simulator. Writes a placeholder adapter
/// that the Simulator's stub engine never loads.
@MainActor
final class StubFineTuner: FineTuner {
    func train(_ job: FineTuneJob) -> AsyncThrowingStream<FineTuneEvent, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    continuation.yield(.loadingModel)
                    try await Task.sleep(for: .milliseconds(500))
                    var loss = 3.2
                    for iteration in 0..<job.iterations {
                        try await Task.sleep(for: .milliseconds(120))
                        loss = max(0.4, loss * 0.97 + Double.random(in: -0.05...0.05))
                        continuation.yield(.step(iteration: iteration, total: job.iterations, loss: loss, tokensPerSecond: 180))
                        if (iteration + 1) % max(job.iterations / 4, 1) == 0 {
                            continuation.yield(.validation(iteration: iteration, loss: loss + 0.15))
                        }
                    }
                    continuation.yield(.saving)
                    try FileManager.default.createDirectory(at: job.outputFolder, withIntermediateDirectories: true)
                    try Data(#"{"fine_tune_type":"lora","num_layers":\#(job.layers),"lora_parameters":{"rank":\#(job.rank),"scale":20.0}}"#.utf8)
                        .write(to: job.outputFolder.appending(path: "adapter_config.json"))
                    try Data().write(to: job.outputFolder.appending(path: "adapters.safetensors"))
                    continuation.yield(.finished(finalLoss: loss, completedIterations: job.iterations))
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
}

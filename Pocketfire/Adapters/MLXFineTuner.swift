#if !targetEnvironment(simulator)
import Foundation
import MLX
import MLXLLM
import MLXLMCommon
import MLXOptimizers
import os

/// Trains a LoRA adapter on the iPhone's GPU with mlx-swift-lm's `LoRATrain`.
///
/// The base model is loaded fresh, frozen, and LoRA layers are added to its last `layers` blocks; only
/// those small layers learn. The chat engine's model should be unloaded first, so both don't need memory.
@MainActor
final class MLXFineTuner: FineTuner {
    private let logger = Logger(subsystem: "com.swarajkhan.pocketfire", category: "FineTune")

    func train(_ job: FineTuneJob) -> AsyncThrowingStream<FineTuneEvent, Error> {
        let logger = logger
        return AsyncThrowingStream { continuation in
            let stop = StopFlag()
            let task = Task.detached(priority: .userInitiated) {
                do {
                    continuation.yield(.loadingModel)
                    let container = try await LLMModelFactory.shared.loadContainer(
                        from: job.modelFolder, using: TransformersTokenizerLoader(templateOverride: ChatTemplateOverride())
                    )
                    let result = try await container.perform(values: job) { context, job in
                        try Self.run(job: job, context: context, stop: stop, continuation: continuation)
                    }
                    continuation.yield(.finished(finalLoss: result.loss, completedIterations: result.iterations))
                    continuation.finish()
                } catch {
                    logger.error("Fine-tuning failed: \(String(describing: error), privacy: .public)")
                    continuation.finish(throwing: error)
                }
                Memory.clearCache()
            }
            continuation.onTermination = { _ in
                stop.set()
                task.cancel()
            }
        }
    }

    private struct RunResult: Sendable {
        let loss: Double?
        let iterations: Int
    }

    private nonisolated static func run(
        job: FineTuneJob, context: ModelContext, stop: StopFlag,
        continuation: AsyncThrowingStream<FineTuneEvent, Error>.Continuation
    ) throws -> RunResult {
        let configuration = LoRAConfiguration(
            numLayers: job.layers, fineTuneType: .lora,
            loraParameters: .init(rank: job.rank, scale: 20)
        )
        // Freezes the base weights and adds trainable LoRA layers.
        _ = try LoRAContainer.from(model: context.model, configuration: configuration)
        let optimizer = Adam(learningRate: Float(job.learningRate))
        var lastLoss: Double?
        var completed = 0
        try LoRATrain.train(
            model: context.model, train: job.examples, validate: job.validation, optimizer: optimizer,
            tokenizer: context.tokenizer,
            parameters: LoRATrain.Parameters(
                batchSize: job.batchSize, iterations: job.iterations, stepsPerReport: 1,
                stepsPerEval: max(job.iterations / 4, 1), validationBatches: 2, saveEvery: Int.max
            )
        ) { progress in
            switch progress {
            case .train(let iteration, let loss, _, let tokensPerSecond):
                lastLoss = Double(loss)
                completed = iteration + 1
                continuation.yield(.step(iteration: iteration, total: job.iterations, loss: Double(loss), tokensPerSecond: tokensPerSecond))
            case .validation(let iteration, let loss, _):
                continuation.yield(.validation(iteration: iteration, loss: Double(loss)))
            case .save:
                break
            }
            return stop.isSet ? .stop : .more
        }
        // The stop flag is only set when the UI stopped listening (Stop, or the screen closed). It has
        // already deleted the output folder and won't record an adapter, so writing one would leave
        // orphaned files on disk.
        if stop.isSet { throw CancellationError() }
        continuation.yield(.saving)
        try FileManager.default.createDirectory(at: job.outputFolder, withIntermediateDirectories: true)
        try LoRATrain.saveLoRAWeights(model: context.model, url: job.outputFolder.appending(path: "adapters.safetensors"))
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(configuration).write(to: job.outputFolder.appending(path: "adapter_config.json"))
        return RunResult(loss: lastLoss, iterations: completed)
    }
}
#endif

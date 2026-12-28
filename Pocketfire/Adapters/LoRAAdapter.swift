import Foundation
import ModelHub

/// A LoRA adapter: a small set of extra weights that changes how a downloaded model writes, without
/// changing the model itself. Downloaded from Hugging Face or trained on the iPhone.
struct LoRAAdapter: Codable, Identifiable, Hashable, Sendable {
    enum Source: Codable, Hashable, Sendable {
        case huggingFace(repo: String)
        case trainedOnDevice(examples: Int, iterations: Int, finalLoss: Double?)
    }

    let id: UUID
    var name: String
    /// The model the adapter was made for. Adapters only fit the exact model they were trained on.
    let baseModelID: String
    let source: Source
    let createdAt: Date
    /// How strongly the adapter changes the model, from 0.1 to 1 (as trained). `nil` in older saves means 1.
    var strength: Double?

    init(id: UUID = UUID(), name: String, baseModelID: String, source: Source, createdAt: Date = .now) {
        self.id = id
        self.name = name
        self.baseModelID = baseModelID
        self.source = source
        self.createdAt = createdAt
    }

    var folder: URL { AdapterStore.folder(for: id) }

    static let strengthRange = 0.1...1.0
    var effectiveStrength: Double { min(max(strength ?? 1, Self.strengthRange.lowerBound), Self.strengthRange.upperBound) }

    var isTrainedOnDevice: Bool {
        if case .trainedOnDevice = source { true } else { false }
    }

    var sourceLabel: String {
        switch source {
        case .huggingFace(let repo): "From \(repo)"
        case .trainedOnDevice(let examples, let iterations, _):
            "Trained on this iPhone · \(examples) examples · \(iterations) steps"
        }
    }
}

/// Where adapters are kept: Application Support/Adapters/<id>/ with `adapter_config.json` and the weights
/// (`adapters.safetensors` from mlx-lm, or `adapter_model.safetensors` from PEFT).
enum AdapterStore {
    enum StoreError: LocalizedError {
        case notAnAdapter(String)

        var errorDescription: String? {
            switch self {
            case .notAnAdapter(let repo):
                "\(repo) doesn't look like a LoRA adapter. It needs adapter_config.json and adapters.safetensors (MLX) or adapter_model.safetensors (PEFT)."
            }
        }
    }

    static var root: URL {
        URL.applicationSupportDirectory.appending(path: "Adapters", directoryHint: .isDirectory)
    }

    static func folder(for id: UUID) -> URL {
        root.appending(path: id.uuidString, directoryHint: .isDirectory)
    }

    static let weightFileNames = ["adapters.safetensors", "adapter_model.safetensors"]

    /// Downloads an adapter repo's config and weights. Returns the base model named in its config, if any.
    static func download(repo: String, into id: UUID, token: String?) async throws -> String? {
        try NetworkPolicy.ensureAllowed()
        let client = HuggingFaceClient()
        try await client.ensureAllowed(repo: repo, token: token, isAdapter: true)
        let files = try await client.listFiles(repo: repo, token: token)
        let names = Set(files.map(\.path))
        guard names.contains("adapter_config.json"), let weights = weightFileNames.first(where: names.contains) else {
            throw StoreError.notAnAdapter(repo)
        }
        let folder = folder(for: id)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        do {
            for name in ["adapter_config.json", weights] {
                let request = HuggingFaceClient.authorize(URLRequest(url: ModelFiles.downloadURL(repo: repo, path: name)), token: token)
                let (temporary, response) = try await URLSession.shared.download(for: request)
                guard (response as? HTTPURLResponse)?.statusCode == 200 else {
                    throw HuggingFaceError.badResponse(statusCode: (response as? HTTPURLResponse)?.statusCode ?? 0)
                }
                let destination = folder.appending(path: name)
                try? FileManager.default.removeItem(at: destination)
                try FileManager.default.moveItem(at: temporary, to: destination)
            }
        } catch {
            delete(id)
            throw error
        }
        return baseModel(in: folder)
    }

    /// The base model an adapter's config names (`base_model_name_or_path` in PEFT, `model` in mlx-lm).
    static func baseModel(in folder: URL) -> String? {
        guard let data = try? Data(contentsOf: folder.appending(path: "adapter_config.json")),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return nil }
        return (root["base_model_name_or_path"] as? String) ?? (root["model"] as? String)
    }

    /// Loosely compares the base model an adapter names with a downloaded model: the organization,
    /// a local path and the quantization don't count, so a PEFT adapter for `Qwen/Qwen3-0.6B` matches
    /// `mlx-community/Qwen3-0.6B-4bit`.
    static func isSameBaseModel(_ declared: String, _ modelID: String) -> Bool {
        func core(_ id: String) -> String {
            let name = id.split(separator: "/").last.map(String.init) ?? id
            return ModelVariants.baseName(of: name)
                .lowercased()
                .replacingOccurrences(of: "-instruct", with: "")
                .replacingOccurrences(of: "-mlx", with: "")
        }
        let declaredCore = core(declared)
        let modelCore = core(modelID)
        return !declaredCore.isEmpty && (declaredCore == modelCore || modelCore.hasPrefix(declaredCore) || declaredCore.hasPrefix(modelCore))
    }

    // MARK: Training details

    static func trainingRecordURL(for id: UUID) -> URL {
        folder(for: id).appending(path: "training.json")
    }

    /// Saves what an on-device adapter was trained with, so it can be shown and trained again later.
    static func saveTrainingRecord(_ record: TrainingRecord, for id: UUID) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(record).write(to: trainingRecordURL(for: id), options: .atomic)
    }

    /// The training details, or `nil` for downloaded adapters and ones trained before details were saved.
    static func trainingRecord(for id: UUID) -> TrainingRecord? {
        guard let data = try? Data(contentsOf: trainingRecordURL(for: id)) else { return nil }
        return try? JSONDecoder().decode(TrainingRecord.self, from: data)
    }

    /// The LoRA settings in an adapter's config, from mlx-lm (`lora_parameters`) or PEFT (`r`, `lora_alpha`).
    static func configSummary(for id: UUID) -> ConfigSummary? {
        guard let data = try? Data(contentsOf: folder(for: id).appending(path: "adapter_config.json")),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return nil }
        if let parameters = root["lora_parameters"] as? [String: Any] {
            return ConfigSummary(
                format: "MLX", rank: parameters["rank"] as? Int, layers: root["num_layers"] as? Int,
                scale: (parameters["scale"] as? NSNumber)?.doubleValue
            )
        }
        let rank = root["r"] as? Int
        let alpha = (root["lora_alpha"] as? NSNumber)?.doubleValue
        return ConfigSummary(
            format: "PEFT", rank: rank, layers: nil,
            scale: alpha.flatMap { alpha in rank.map { alpha / Double(max($0, 1)) } }
        )
    }

    struct ConfigSummary {
        let format: String
        let rank: Int?
        let layers: Int?
        let scale: Double?
    }

    static func size(of id: UUID) -> Int64 {
        let urls = (try? FileManager.default.contentsOfDirectory(at: folder(for: id), includingPropertiesForKeys: [.fileSizeKey])) ?? []
        return urls.reduce(0) { $0 + Int64((try? $1.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0) }
    }

    static func delete(_ id: UUID) {
        try? FileManager.default.removeItem(at: folder(for: id))
    }
}

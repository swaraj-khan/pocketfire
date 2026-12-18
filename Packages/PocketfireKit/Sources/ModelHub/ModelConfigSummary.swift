import Foundation

/// The parts of a model's `config.json` Pocketfire needs before downloading: which architecture it
/// uses, how it's quantized, how long its context is, and enough shape to estimate memory.
public struct ModelConfigSummary: Sendable, Equatable {
    /// `model_type`, e.g. `qwen3`. Must be an architecture MLX Swift implements.
    public let modelType: String
    /// The language model's own type for vision models (`text_config.model_type`), if different.
    public let textModelType: String?
    public let hasVision: Bool
    /// Bits per weight from the `quantization` block; `nil` for unquantized (16-bit) weights.
    public let quantizationBits: Int?
    public let contextLength: Int?
    public let layerCount: Int?
    public let kvHeadCount: Int?
    public let headDimension: Int?

    public init(
        modelType: String, textModelType: String? = nil, hasVision: Bool = false, quantizationBits: Int? = nil,
        contextLength: Int? = nil, layerCount: Int? = nil, kvHeadCount: Int? = nil, headDimension: Int? = nil
    ) {
        self.modelType = modelType
        self.textModelType = textModelType
        self.hasVision = hasVision
        self.quantizationBits = quantizationBits
        self.contextLength = contextLength
        self.layerCount = layerCount
        self.kvHeadCount = kvHeadCount
        self.headDimension = headDimension
    }

    public enum ParseError: LocalizedError {
        case notAModelConfig

        public var errorDescription: String? { "This repo's config.json doesn't describe a language model." }
    }

    public static func parse(_ data: Data) throws -> ModelConfigSummary {
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let modelType = root["model_type"] as? String
        else { throw ParseError.notAModelConfig }
        // Vision models keep the language model's settings in `text_config`.
        let text = root["text_config"] as? [String: Any]
        func int(_ key: String) -> Int? {
            (root[key] as? Int) ?? (text?[key] as? Int)
        }
        let quantization = (root["quantization"] as? [String: Any]) ?? (root["quantization_config"] as? [String: Any])
        let hidden = int("hidden_size")
        let heads = int("num_attention_heads")
        let headDim = int("head_dim") ?? {
            guard let hidden, let heads, heads > 0 else { return nil }
            return hidden / heads
        }()
        return ModelConfigSummary(
            modelType: modelType,
            textModelType: text?["model_type"] as? String,
            hasVision: root["vision_config"] != nil || root["vision_tower"] != nil,
            quantizationBits: quantization?["bits"] as? Int,
            contextLength: int("max_position_embeddings") ?? int("max_sequence_length") ?? int("seq_length"),
            layerCount: int("num_hidden_layers") ?? int("n_layers"),
            kvHeadCount: int("num_key_value_heads") ?? heads,
            headDimension: headDim
        )
    }

    /// "4-bit", "8-bit" or "16-bit".
    public var quantizationLabel: String {
        quantizationBits.map { "\($0)-bit" } ?? "16-bit"
    }

    /// Parameter count estimated from the weight files' size and the bits per weight.
    /// Quantized files also store scales, so this slightly overestimates (a few percent).
    public func estimatedParameters(weightsBytes: Int64) -> Double {
        let bitsPerWeight = Double(quantizationBits ?? 16) + (quantizationBits == nil ? 0 : 0.5)
        return Double(weightsBytes) * 8 / bitsPerWeight
    }

    /// "1.7B" or "600M".
    public static func formatParameters(_ count: Double) -> String {
        if count >= 1e9 {
            let billions = count / 1e9
            return billions >= 10 ? "\(Int(billions.rounded()))B" : "\((billions * 10).rounded() / 10)B"
        }
        return "\(Int((count / 1e6).rounded()))M"
    }

    /// Bytes the key/value cache needs for `tokens` tokens at 16-bit precision, or `nil` when the
    /// config doesn't give the shape.
    public func kvCacheBytes(tokens: Int) -> Int64? {
        guard let layerCount, let kvHeadCount, let headDimension else { return nil }
        return Int64(2 * layerCount * kvHeadCount * headDimension * 2) * Int64(tokens)
    }
}

extension CatalogModel {
    /// Builds a model entry for a repo that isn't in the curated catalog, from what Hugging Face says
    /// about it. Used when someone adds a model by search or by pasting a link.
    public static func fromHub(
        repo: String, info: HubModelInfo?, config: ModelConfigSummary, files: [RepoFile]
    ) -> CatalogModel {
        let parts = repo.split(separator: "/").map(String.init)
        let name = parts.last ?? repo
        let weightsBytes = files.filter { $0.path.hasSuffix(".safetensors") }.reduce(0) { $0 + $1.size }
        let totalBytes = files.reduce(0) { $0 + $1.size }
        var capabilities: [ModelCapability] = [.text]
        if config.hasVision { capabilities.append(.vision) }
        let lowerName = name.lowercased()
        if ["thinking", "-r1", "reason", "qwq"].contains(where: lowerName.contains) { capabilities.append(.reasoning) }
        let nameParameters = name.range(of: #"\d+(\.\d+)?[BbMm]"#, options: .regularExpression).map { String(name[$0]).uppercased() }
        let quantization = ModelVariants.quantizationLabel(ofName: name) ?? config.quantizationLabel
        return CatalogModel(
            id: repo,
            // The precision is part of the name, so "Qwen3 1.7B · 8-bit" isn't mistaken for a staff pick.
            name: ModelVariants.baseName(of: name).replacingOccurrences(of: "-", with: " ") + " · " + quantization,
            publisher: parts.first ?? "Hugging Face",
            parameters: nameParameters ?? ModelConfigSummary.formatParameters(config.estimatedParameters(weightsBytes: weightsBytes)),
            quantization: quantization,
            sizeBytes: totalBytes,
            capabilities: capabilities,
            license: info?.license ?? "See model card",
            requiresLicenseAcceptance: info?.isGated ?? false,
            summary: "Added from Hugging Face. Architecture: \(config.modelType).",
            contextLength: config.contextLength,
            generalPurpose: false
        )
    }
}

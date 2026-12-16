import Foundation

/// What a model can do. Drives capability chips and which composer actions are enabled.
public enum ModelCapability: String, Codable, Sendable, CaseIterable, Hashable {
    case text
    case vision
    case reasoning
    case embedding

    public var displayName: String {
        switch self {
        case .text: "Text"
        case .vision: "Vision"
        case .reasoning: "Reasoning"
        case .embedding: "Embedding"
        }
    }
}

/// A downloadable model, as described by the curated catalog or a Hugging Face search result.
public struct CatalogModel: Codable, Sendable, Hashable, Identifiable {
    /// Hugging Face repo id, e.g. `mlx-community/Qwen3-1.7B-4bit`.
    public let id: String
    public let name: String
    public let publisher: String
    public let parameters: String
    public let quantization: String
    /// Total size of the weight files on disk.
    public let sizeBytes: Int64
    public let capabilities: [ModelCapability]
    /// SPDX id or model-family license key (`llama3.2`, `gemma`).
    public let license: String
    /// True when the license has terms the user must accept before downloading.
    public let requiresLicenseAcceptance: Bool
    public let summary: String
    /// Maximum context window the model was trained for, in tokens. Optional in the catalog JSON.
    public let contextLength: Int?
    /// An everyday chat model that makes a good first download. Coding and reasoning specialists
    /// leave this out, so onboarding never suggests them. Optional in the catalog JSON.
    public let generalPurpose: Bool?

    /// Context length assumed when the catalog doesn't say.
    public static let fallbackContextLength = 4_096

    public init(
        id: String, name: String, publisher: String, parameters: String, quantization: String,
        sizeBytes: Int64, capabilities: [ModelCapability], license: String,
        requiresLicenseAcceptance: Bool, summary: String, contextLength: Int? = nil,
        generalPurpose: Bool? = nil
    ) {
        self.id = id
        self.name = name
        self.publisher = publisher
        self.parameters = parameters
        self.quantization = quantization
        self.sizeBytes = sizeBytes
        self.capabilities = capabilities
        self.license = license
        self.requiresLicenseAcceptance = requiresLicenseAcceptance
        self.summary = summary
        self.contextLength = contextLength
        self.generalPurpose = generalPurpose
    }

    /// See `generalPurpose`.
    public var isGeneralPurpose: Bool { generalPurpose ?? false }

    /// `contextLength`, or a conservative default when the catalog omits it.
    public var contextTokens: Int { contextLength ?? Self.fallbackContextLength }

    public func has(_ capability: ModelCapability) -> Bool { capabilities.contains(capability) }

    public var huggingFaceURL: URL { URL(string: "https://huggingface.co/\(id)")! }

    public var formattedSize: String {
        ByteCountFormatter.string(fromByteCount: sizeBytes, countStyle: .file)
    }

    public var sizeTier: SizeTier { SizeTier(bytes: sizeBytes) }
}

/// Grouping used by the Discover screen.
public enum SizeTier: Int, Sendable, CaseIterable, Comparable, Identifiable {
    case tiny, small, medium, large

    public var id: Int { rawValue }

    init(bytes: Int64) {
        let gb = Double(bytes) / 1_000_000_000
        switch gb {
        case ..<1.0: self = .tiny
        case ..<2.5: self = .small
        case ..<5.0: self = .medium
        default: self = .large
        }
    }

    public var title: String {
        switch self {
        case .tiny: "Tiny · under 1 GB"
        case .small: "Small · 1–2.5 GB"
        case .medium: "Medium · 2.5–5 GB"
        case .large: "Large · over 5 GB"
        }
    }

    public static func < (lhs: SizeTier, rhs: SizeTier) -> Bool { lhs.rawValue < rhs.rawValue }
}

import Foundation
import ModelHub
import MLXLLM
import MLXVLM

/// Checks whether this build of MLX Swift implements a model's architecture, before anything is
/// downloaded. A repo being in MLX format isn't enough: each architecture (`model_type`) needs its own
/// implementation in mlx-swift-lm.
enum ModelSupport {
    enum Result: Equatable {
        /// Runs as a text model, or as a vision model when `vision` is true.
        case supported(vision: Bool)
        case unsupported(modelType: String)

        var isSupported: Bool {
            if case .supported = self { true } else { false }
        }
    }

    static func check(_ config: ModelConfigSummary) async -> Result {
        if config.hasVision, await isVisionArchitecture(config.modelType) {
            return .supported(vision: true)
        }
        if await isTextArchitecture(config.modelType) {
            return .supported(vision: false)
        }
        // Some vision repos can still run as text-only models through their language model.
        if let textType = config.textModelType, await isTextArchitecture(textType) {
            return .supported(vision: false)
        }
        return .unsupported(modelType: config.modelType)
    }

    private static func isTextArchitecture(_ type: String) async -> Bool {
        await LLMTypeRegistry.shared.contains(type)
    }

    private static func isVisionArchitecture(_ type: String) async -> Bool {
        await VLMTypeRegistry.shared.contains(type)
    }
}

/// Everything Pocketfire learns about a Hugging Face repo before offering to download it.
struct RepoInspection: Equatable {
    let model: CatalogModel
    let config: ModelConfigSummary
    let support: ModelSupport.Result
    /// Same model at other quantizations, from mlx-community.
    var variants: [HubModelSummary]

    /// Recent inspections, so going back and forth between search results and variants doesn't
    /// fetch the same repo details and config again.
    @MainActor private static var cache: [String: (inspection: RepoInspection, loadedAt: Date)] = [:]
    private static let cacheLifetime: TimeInterval = 10 * 60

    /// Loads the repo's details, file list and config, and checks the architecture. Results are reused
    /// for 10 minutes. Throws `ContentPolicy.BlockedError` for uncensored and adult models.
    @MainActor
    static func load(repo: String, appModel: AppModel) async throws -> RepoInspection {
        if let cached = cache[repo], Date.now.timeIntervalSince(cached.loadedAt) < cacheLifetime {
            return cached.inspection
        }
        let inspection = try await fetch(repo: repo, appModel: appModel)
        cache[repo] = (inspection, .now)
        return inspection
    }

    @MainActor
    private static func fetch(repo: String, appModel: AppModel) async throws -> RepoInspection {
        // The name alone is enough to refuse, without asking Hugging Face anything.
        guard !ContentPolicy.isBlocked(repo: repo) else { throw ContentPolicy.BlockedError() }
        try NetworkPolicy.ensureAllowed()
        let client = HuggingFaceClient()
        let token = appModel.huggingFace.token
        async let infoTask = try? client.modelInfo(repo: repo, token: token)
        async let filesTask = client.listFiles(repo: repo, token: token)
        async let configTask = client.fetchConfig(repo: repo, token: token)
        let info = await infoTask
        if info?.looksUncensored == true { throw ContentPolicy.BlockedError() }
        let files = ModelFiles.required(from: try await filesTask)
        guard files.contains(where: { $0.path.hasSuffix(".safetensors") }) else { throw ModelStore.StoreError.noWeights }
        let config = try ModelConfigSummary.parse(try await configTask)
        var model = CatalogModel.fromHub(repo: repo, info: info, config: config, files: files)
        let support = await ModelSupport.check(config)
        // A vision repo whose vision part isn't implemented still runs as text only.
        if case .supported(vision: false) = support, model.has(.vision) {
            model = model.withCapabilities(model.capabilities.filter { $0 != .vision })
        }
        let name = repo.split(separator: "/").last.map(String.init) ?? repo
        let siblings = (try? await client.searchModels(query: ModelVariants.baseName(of: name), limit: 40)) ?? []
        return RepoInspection(
            model: model, config: config, support: support,
            variants: ModelVariants.siblings(of: repo, in: siblings)
        )
    }
}

extension CatalogModel {
    func withCapabilities(_ capabilities: [ModelCapability]) -> CatalogModel {
        CatalogModel(
            id: id, name: name, publisher: publisher, parameters: parameters, quantization: quantization,
            sizeBytes: sizeBytes, capabilities: capabilities, license: license,
            requiresLicenseAcceptance: requiresLicenseAcceptance, summary: summary, contextLength: contextLength,
            generalPurpose: generalPurpose
        )
    }
}

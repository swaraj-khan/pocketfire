import Foundation

/// The curated model list. Bundled with the app; later refreshed from the GitHub repo.
public struct Catalog: Codable, Sendable {
    public let version: Int
    public let updated: String
    public let models: [CatalogModel]
    public let embedders: [CatalogModel]

    public init(version: Int, updated: String, models: [CatalogModel], embedders: [CatalogModel]) {
        self.version = version
        self.updated = updated
        self.models = models
        self.embedders = embedders
    }

    public static func decode(from data: Data) throws -> Catalog {
        try JSONDecoder().decode(Catalog.self, from: data)
    }

    /// The catalog shipped inside the app bundle.
    public static func bundled() throws -> Catalog {
        guard let url = Bundle.module.url(forResource: "catalog", withExtension: "json") else {
            throw CocoaError(.fileNoSuchFile)
        }
        return try decode(from: Data(contentsOf: url))
    }

    public func model(id: String) -> CatalogModel? {
        models.first { $0.id == id } ?? embedders.first { $0.id == id }
    }

    /// Models grouped by size tier, smallest first, for the Discover screen.
    /// - Parameters:
    ///   - query: Matches name, repo id or publisher. Empty matches everything.
    ///   - capabilities: Keep only models that have all of these.
    ///   - device: When set, drop models that are too large to run on it.
    public func grouped(
        matching query: String = "",
        requiring capabilities: Set<ModelCapability> = [],
        fittingOn device: DeviceProfile? = nil
    ) -> [(tier: SizeTier, models: [CatalogModel])] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let filtered = models.filter { model in
            let matchesQuery = q.isEmpty || model.name.lowercased().contains(q)
                || model.id.lowercased().contains(q) || model.publisher.lowercased().contains(q)
            let hasCapabilities = capabilities.allSatisfy(model.has)
            let fits = device.map { $0.fit(for: model) != .tooLarge } ?? true
            return matchesQuery && hasCapabilities && fits
        }
        return Dictionary(grouping: filtered, by: \.sizeTier)
            .sorted { $0.key < $1.key }
            .map { (tier: $0.key, models: $0.value.sorted { $0.sizeBytes < $1.sizeBytes }) }
    }

    /// The model onboarding suggests: the largest text model that runs well and is quick to download.
    public func recommendedStarter(for device: DeviceProfile, maxDownloadBytes: Int64 = 1_200_000_000) -> CatalogModel? {
        models
            .filter { $0.isGeneralPurpose && !$0.has(.vision) && $0.sizeBytes <= maxDownloadBytes }
            .filter { device.fit(for: $0) == .runsWell }
            .max { $0.sizeBytes < $1.sizeBytes }
    }
}

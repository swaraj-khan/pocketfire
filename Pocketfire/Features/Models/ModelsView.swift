import DesignSystem
import ModelHub
import SwiftUI

struct ModelsView: View {
    enum Segment: String, CaseIterable, Identifiable {
        case installed = "Installed"
        case discover = "Discover"
        var id: Self { self }
    }

    @Environment(AppModel.self) private var appModel
    @State private var segment: Segment = .discover
    @State private var searchText = ""
    @State private var requiredCapabilities: Set<ModelCapability> = []
    @State private var fitsDeviceOnly = false
    @State private var path = NavigationPath()
    @State private var showAddModel = false

    private var hasActiveFilters: Bool { !requiredCapabilities.isEmpty || fitsDeviceOnly }

    /// Downloaded and in-progress models, filtered by the search text.
    private var myModels: [CatalogModel] {
        appModel.catalog.models.filter { model in
            appModel.state(for: model) != .notInstalled && matchesSearch(model)
        }
    }

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 12) {
                    Picker("Section", selection: $segment) {
                        ForEach(Segment.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .padding(.bottom, 4)

                    switch segment {
                    case .installed: installedContent
                    case .discover:
                        discoverContent
                        addedModelsSection
                        if !searchText.trimmingCharacters(in: .whitespaces).isEmpty {
                            HubSearchSection(query: searchText)
                        }
                    }
                }
                .padding(.horizontal, Metrics.padding)
                .padding(.bottom, Metrics.padding)
            }
            .background(Palette.background)
            .navigationTitle("Models")
            .searchable(text: $searchText, prompt: "Search models")
            .navigationDestination(for: CatalogModel.self) { model in
                ModelDetailView(model: model)
            }
            .navigationDestination(for: HubRoute.self) { route in
                HubModelView(repo: route.repo)
            }
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button("Add from Hugging Face", systemImage: "plus") { showAddModel = true }
                }
            }
            .sheet(isPresented: $showAddModel) {
                AddModelSheet { repo in path.append(HubRoute(repo: repo)) }
            }
        }
    }

    // MARK: Installed

    @ViewBuilder
    private var installedContent: some View {
        if myModels.isEmpty {
            if searchText.isEmpty {
                ContentUnavailableView {
                    Label("No models yet", systemImage: "cpu")
                } description: {
                    Text("Download a model once and chat with it offline.")
                } actions: {
                    Button("Discover models") { segment = .discover }
                        .buttonStyle(.borderedProminent)
                }
                .padding(.top, 40)
            } else {
                ContentUnavailableView.search(text: searchText)
            }
        } else {
            Text("Using \(ByteCountFormatter.string(fromByteCount: appModel.installedBytes, countStyle: .file)) of storage")
                .font(.footnote)
                .foregroundStyle(Palette.textSecondary)
            ForEach(myModels) { modelLink($0) }
        }
    }

    // MARK: Discover

    @ViewBuilder
    private var discoverContent: some View {
        let groups = appModel.curatedCatalog.grouped(
            matching: searchText,
            requiring: requiredCapabilities,
            fittingOn: fitsDeviceOnly ? appModel.device : nil
        )
        filterBar
        if groups.isEmpty {
            if hasActiveFilters {
                ContentUnavailableView {
                    Label("No matching models", systemImage: "line.3.horizontal.decrease.circle")
                } description: {
                    Text("Try removing a filter.")
                } actions: {
                    Button("Clear filters", action: clearFilters)
                        .buttonStyle(.borderedProminent)
                }
                .padding(.top, 24)
            } else {
                // Hugging Face results follow, so a full-screen "no results" would be misleading.
                Text("No staff picks match \u{201C}\(searchText)\u{201D}.")
                    .font(.footnote)
                    .foregroundStyle(Palette.textSecondary)
            }
        } else {
            Text("Staff picks · fit estimated for \(appModel.device.formattedMemory) of memory")
                .font(.footnote)
                .foregroundStyle(Palette.textSecondary)
            ForEach(groups, id: \.tier) { group in
                Text(group.tier.title)
                    .font(.pocketfireHeadline)
                    .foregroundStyle(Palette.textPrimary)
                    .padding(.top, 12)
                    .accessibilityAddTraits(.isHeader)
                ForEach(group.models) { modelLink($0) }
            }
        }
    }

    /// Models added from Hugging Face that aren't downloaded yet, so they can be found again or removed.
    @ViewBuilder
    private var addedModelsSection: some View {
        let added = appModel.customModels.filter { appModel.state(for: $0) == .notInstalled && matchesSearch($0) }
        if !added.isEmpty {
            Text("Added by you")
                .font(.pocketfireHeadline)
                .foregroundStyle(Palette.textPrimary)
                .padding(.top, 12)
                .accessibilityAddTraits(.isHeader)
            ForEach(added) { modelLink($0) }
        }
    }

    /// Filter chips: hide models that won't run here, or require a capability.
    private var filterBar: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                FilterChip("Fits my iPhone", systemImage: "iphone", isOn: $fitsDeviceOnly)
                FilterChip("Vision", systemImage: "eye", isOn: capabilityBinding(.vision))
                FilterChip("Reasoning", systemImage: "brain", isOn: capabilityBinding(.reasoning))
                if hasActiveFilters {
                    Button("Clear", action: clearFilters)
                        .font(.subheadline)
                        .padding(.leading, 4)
                }
            }
        }
        .scrollIndicators(.hidden)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Filters")
    }

    private func capabilityBinding(_ capability: ModelCapability) -> Binding<Bool> {
        Binding(
            get: { requiredCapabilities.contains(capability) },
            set: { isOn in
                if isOn {
                    requiredCapabilities.insert(capability)
                } else {
                    requiredCapabilities.remove(capability)
                }
            }
        )
    }

    private func clearFilters() {
        requiredCapabilities = []
        fitsDeviceOnly = false
    }

    private func modelLink(_ model: CatalogModel) -> some View {
        NavigationLink(value: model) {
            ModelCard(model: model, fit: appModel.fit(for: model), state: appModel.state(for: model))
        }
        .buttonStyle(.plain)
    }

    private func matchesSearch(_ model: CatalogModel) -> Bool {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        return query.isEmpty
            || model.name.localizedStandardContains(query)
            || model.id.localizedStandardContains(query)
            || model.publisher.localizedStandardContains(query)
    }
}

#Preview("Models") {
    ModelsView()
        .environment(AppModel.preview())
        .tint(Palette.ember)
}

import DesignSystem
import ModelHub
import SwiftUI

struct ModelDetailView: View {
    @Environment(AppModel.self) private var appModel
    @AppStorage("hapticsEnabled") private var hapticsEnabled = true
    @AppStorage(NetworkPolicy.offlineModeKey) private var offlineMode = false
    @AppStorage("confirmedAdultForHubModels") private var confirmedAdult = false
    let model: CatalogModel
    /// Set for models opened from Hugging Face search or a link: the compatibility check and variants.
    var inspection: RepoInspection?

    @Environment(\.openURL) private var openURL
    @State private var confirmDelete = false
    /// Set once the user taps through to the license terms; gates the accept toggle.
    @State private var hasOpenedLicense = false
    @State private var showAgeGate = false
    @State private var confirmRemove = false
    /// Other quantizations of a curated model, loaded when the screen opens.
    @State private var loadedVariants: [HubModelSummary] = []

    private var isCurated: Bool { appModel.isCurated(model) }
    /// An uncensored or adult model added before Pocketfire blocked them. If it's already downloaded
    /// it stays usable; otherwise it can't be downloaded.
    private var isBlocked: Bool {
        !isCurated && (ContentPolicy.isBlocked(repo: model.id) || appModel.refusedModelIDs.contains(model.id))
    }
    private var isSupported: Bool { inspection?.support.isSupported ?? true }
    private var variants: [HubModelSummary] { inspection?.variants ?? loadedVariants }

    private var state: ModelInstallState { appModel.state(for: model) }
    private var fit: ModelFit { appModel.fit(for: model) }
    private var isDefault: Bool { appModel.defaultModel?.id == model.id }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                header
                if let inspection { compatibilityCard(inspection) }
                fitWarning
                diskSpaceWarning
                Text(model.summary)
                    .font(.body)
                    .foregroundStyle(Palette.textPrimary)
                infoCard
                if model.requiresLicenseAcceptance && state == .notInstalled {
                    licenseCard
                }
                actions
                    .animation(.smooth(duration: 0.35), value: state)
                if state == .installed { developerToolsCard }
                if !variants.isEmpty { variantsCard }
                Link(destination: model.huggingFaceURL) {
                    Label("View on Hugging Face", systemImage: "arrow.up.right.square")
                        .frame(maxWidth: .infinity)
                }
                .font(.subheadline.weight(.semibold))
            }
            .padding(Metrics.padding)
        }
        .background(Palette.background)
        .navigationTitle(model.name)
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { appModel.refreshDiskSpace() }
        .task { await loadVariants() }
        .confirmationDialog("Remove \(model.name) from your list?", isPresented: $confirmRemove, titleVisibility: .visible) {
            Button("Remove", role: .destructive) { appModel.removeCustomModel(model) }
        } message: {
            Text(appModel.hasPartialDownload(model)
                ? "The part already downloaded is deleted too. You can find it again in search."
                : "You can find it again in search.")
        }
        .alert("Models from Hugging Face", isPresented: $showAgeGate) {
            Button("I'm 18 or older") {
                confirmedAdult = true
                startDownload()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Models outside Pocketfire's picks come straight from Hugging Face and aren't reviewed by Pocketfire. They can give wrong, offensive or unexpected answers. Confirm you're 18 or older to download them.")
        }
        .sensoryFeedback(.success, trigger: state) { old, new in
            hapticsEnabled && old != .installed && new == .installed
        }
        .confirmationDialog(
            "Delete \(model.name)?",
            isPresented: $confirmDelete,
            titleVisibility: .visible
        ) {
            Button("Delete \(model.formattedSize)", role: .destructive) {
                appModel.delete(model)
            }
        } message: {
            Text("You can download it again later.")
        }
    }

    // MARK: Sections

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(model.name)
                .font(.pocketfireTitle)
                .foregroundStyle(Palette.textPrimary)
            Text(model.id)
                .font(.pocketfireStat)
                .foregroundStyle(Palette.textSecondary)
                .textSelection(.enabled)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 6) { badges }
                VStack(alignment: .leading, spacing: 6) { badges }
            }
        }
    }

    @ViewBuilder
    private var badges: some View {
        if isSupported {
            FitBadge(fit: fit)
            ForEach(model.capabilities, id: \.self) { CapabilityChip($0) }
        } else {
            // Fit and capabilities mean nothing for a model Pocketfire can't run.
            Label("Not supported", systemImage: "xmark.seal")
                .font(.caption.weight(.semibold))
                .foregroundStyle(Palette.danger)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(Palette.danger.opacity(0.12), in: .capsule)
        }
    }

    @ViewBuilder
    private var fitWarning: some View {
        if isSupported { fitWarningContent }
    }

    @ViewBuilder
    private var fitWarningContent: some View {
        let needed = ByteCountFormatter.string(
            fromByteCount: Int64(DeviceProfile.estimatedRuntimeBytes(forWeights: model.sizeBytes)),
            countStyle: .memory
        )
        switch fit {
        case .tooLarge:
            warningLabel(
                "Needs about \(needed) of memory, more than this iPhone (\(appModel.device.formattedMemory)) can give an app.",
                icon: "xmark.octagon.fill",
                color: Palette.danger
            )
        case .tight:
            warningLabel(
                "Needs about \(needed) of memory. It may run slowly or close other apps.",
                icon: "exclamationmark.triangle.fill",
                color: Palette.warning
            )
        case .runsWell:
            EmptyView()
        }
    }

    /// Shown when the download wouldn't fit in the free space, or would leave the iPhone almost full.
    @ViewBuilder
    private var diskSpaceWarning: some View {
        if state == .notInstalled, let diskSpace = appModel.diskSpace {
            let free = ByteCountFormatter.string(fromByteCount: diskSpace.availableBytes, countStyle: .file)
            if !appModel.hasRoomToDownload(model) {
                warningLabel(
                    "Needs \(model.formattedSize) of free space, but only \(free) is available. Free up storage to download.",
                    icon: "externaldrive.badge.exclamationmark",
                    color: Palette.danger
                )
            } else if diskSpace.availableBytes - model.sizeBytes < Self.lowSpaceThreshold {
                let left = ByteCountFormatter.string(fromByteCount: diskSpace.availableBytes - model.sizeBytes, countStyle: .file)
                warningLabel(
                    "Storage is almost full: this download leaves only \(left) free on your iPhone.",
                    icon: "externaldrive.badge.exclamationmark",
                    color: Palette.warning
                )
            }
        }
    }

    /// Below this much free space after a download, iOS starts struggling (updates, photos, caches).
    private static let lowSpaceThreshold: Int64 = 2_000_000_000

    private func compatibilityCard(_ inspection: RepoInspection) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            switch inspection.support {
            case .supported(let vision):
                Label("Runs in Pocketfire", systemImage: "checkmark.seal.fill")
                    .font(.headline)
                    .foregroundStyle(Palette.success)
                Text("MLX Swift implements this model's architecture (**\(inspection.config.modelType)**)\(vision ? ", including image input" : "").")
                    .font(.subheadline)
                    .foregroundStyle(Palette.textSecondary)
                if inspection.config.hasVision && !vision {
                    Text("Its vision part isn't supported yet, so it runs as a text model.")
                        .font(.subheadline)
                        .foregroundStyle(Palette.textSecondary)
                }
            case .unsupported(let modelType):
                Label("Can't run in Pocketfire yet", systemImage: "xmark.seal.fill")
                    .font(.headline)
                    .foregroundStyle(Palette.danger)
                Text("This model uses the **\(modelType)** architecture, which this version of MLX Swift doesn't implement. Downloading it would waste space, so it's disabled.")
                    .font(.subheadline)
                    .foregroundStyle(Palette.textSecondary)
            }
            if !isCurated {
                Text("Not one of Pocketfire's picks: quality and safety aren't reviewed.")
                    .font(.caption)
                    .foregroundStyle(Palette.textSecondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .pocketfireCard()
    }

    private var variantsCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Other versions")
                .font(.pocketfireHeadline)
                .foregroundStyle(Palette.textPrimary)
            Text("The same model at a different precision. Fewer bits means a smaller download and less memory, at slightly lower quality.")
                .font(.caption)
                .foregroundStyle(Palette.textSecondary)
            ForEach(variants) { variant in
                NavigationLink(value: HubRoute(repo: variant.id)) {
                    HStack {
                        Text(ModelVariants.quantizationLabel(ofName: variant.name) ?? variant.name)
                            .font(.subheadline.weight(.semibold))
                        Spacer()
                        Text(variant.id)
                            .font(.caption)
                            .foregroundStyle(Palette.textSecondary)
                            .lineLimit(1)
                            // The end of the name (method, date) is what tells similar versions apart.
                            .truncationMode(.head)
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Palette.textSecondary)
                    }
                    .frame(minHeight: 36)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
            }
        }
        .pocketfireCard()
    }

    /// Tokenizer and chat template tools, for installed models.
    private var developerToolsCard: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Advanced")
                .font(.pocketfireHeadline)
                .foregroundStyle(Palette.textPrimary)
                .padding(.bottom, 6)
            NavigationLink {
                TokenizerPlaygroundView(model: model)
            } label: {
                toolRow("Tokenizer playground", detail: "See how text splits into tokens", icon: "textformat.abc")
            }
            Divider()
            NavigationLink {
                AdaptersView(model: model)
            } label: {
                toolRow(
                    "Adapters",
                    detail: appModel.activeAdapter(for: model).map { "Using \($0.name)" } ?? "Add a style or skill with LoRA",
                    icon: "puzzlepiece.extension"
                )
            }
            Divider()
            NavigationLink {
                ModelFilesView(model: model)
            } label: {
                toolRow("Files", detail: "See what's stored and remove extras", icon: "folder")
            }
            Divider()
            NavigationLink {
                ChatTemplateEditorView(model: model)
            } label: {
                toolRow(
                    "Chat template",
                    detail: ChatTemplateStore.template(for: model.id) == nil ? "The model's own" : "Customized",
                    icon: "curlybraces"
                )
            }
        }
        .buttonStyle(.plain)
        .pocketfireCard()
    }

    private func toolRow(_ title: String, detail: String, icon: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .foregroundStyle(Palette.ember)
                .frame(width: 24)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Palette.textPrimary)
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(Palette.textSecondary)
            }
            Spacer()
            Image(systemName: "chevron.right")
                .font(.caption.weight(.semibold))
                .foregroundStyle(Palette.textSecondary)
                .accessibilityHidden(true)
        }
        .frame(minHeight: 44)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }

    private func loadVariants() async {
        guard inspection == nil, !offlineMode, loadedVariants.isEmpty else { return }
        let name = model.id.split(separator: "/").last.map(String.init) ?? model.id
        guard let results = try? await HuggingFaceClient().searchModels(query: ModelVariants.baseName(of: name), limit: 40)
        else { return }
        loadedVariants = ModelVariants.siblings(of: model.id, in: results)
    }

    /// Estimated memory while running: weights, overhead and the key/value cache for the context Pocketfire uses.
    private var estimatedMemory: String {
        var bytes = Int64(DeviceProfile.estimatedRuntimeBytes(forWeights: model.sizeBytes))
        if let kv = inspection?.config.kvCacheBytes(tokens: min(model.contextTokens, AppModel.maxOnDeviceContextTokens)) {
            bytes += kv
        }
        return ByteCountFormatter.string(fromByteCount: bytes, countStyle: .memory)
    }

    private func warningLabel(_ text: String, icon: String, color: Color) -> some View {
        Label(text, systemImage: icon)
            .font(.subheadline)
            .foregroundStyle(color)
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(color.opacity(0.12), in: .rect(cornerRadius: Metrics.smallCornerRadius, style: .continuous))
    }

    private var infoCard: some View {
        VStack(spacing: 10) {
            LabeledContent("Publisher", value: model.publisher)
            Divider()
            LabeledContent("Parameters", value: model.parameters)
            Divider()
            LabeledContent("Quantization", value: model.quantization)
            Divider()
            LabeledContent("Size on disk", value: model.formattedSize)
            Divider()
            LabeledContent("Memory while running", value: "≈ \(estimatedMemory)")
            Divider()
            LabeledContent("Context length", value: model.contextLength.map { "\($0.formatted()) tokens" } ?? "Unknown")
            Divider()
            LabeledContent("License", value: model.license)
        }
        .font(.subheadline)
        .foregroundStyle(Palette.textPrimary)
        .pocketfireCard()
    }

    private var licenseCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("This model's license has terms you must read and accept before downloading.")
                .font(.subheadline)
                .foregroundStyle(Palette.textSecondary)
            Button {
                openURL(model.huggingFaceURL)
                hasOpenedLicense = true
            } label: {
                Label("Read the \(model.license) license", systemImage: "doc.text")
                    .font(.subheadline.weight(.semibold))
            }
            Toggle(isOn: licenseBinding) {
                Text("I accept the \(model.license) license")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Palette.textPrimary)
            }
            .tint(Palette.ember)
            // Accepting requires opening the terms first (unless already accepted earlier).
            .disabled(!hasOpenedLicense && !appModel.acceptedLicenses.contains(model.id))
            if !hasOpenedLicense && !appModel.acceptedLicenses.contains(model.id) {
                Text("Open the license to enable this.")
                    .font(.caption)
                    .foregroundStyle(Palette.textSecondary)
            }
        }
        .pocketfireCard()
    }

    private var licenseBinding: Binding<Bool> {
        Binding(
            get: { appModel.acceptedLicenses.contains(model.id) },
            set: { accepted in
                if accepted {
                    appModel.acceptedLicenses.insert(model.id)
                } else {
                    appModel.acceptedLicenses.remove(model.id)
                }
            }
        )
    }

    /// Adds a Hugging Face model to the list (if needed) and downloads it.
    private func startDownload() {
        if !isCurated { appModel.addCustomModel(model) }
        appModel.download(model)
    }

    private var downloadButton: some View {
        Button(appModel.hasPartialDownload(model) ? "Resume download" : "Download \(model.formattedSize)") {
            if !isCurated && !confirmedAdult {
                showAgeGate = true
            } else {
                startDownload()
            }
        }
        .buttonStyle(.ember)
        .disabled(
            offlineMode || fit == .tooLarge || appModel.needsLicenseAcceptance(model)
                || !appModel.hasRoomToDownload(model) || !isSupported
        )
    }

    @ViewBuilder
    private var actions: some View {
        switch state {
        case .notInstalled:
            VStack(spacing: 8) {
                if isBlocked {
                    Label("This model isn't available in Pocketfire", systemImage: "nosign")
                        .font(.headline)
                        .foregroundStyle(Palette.textSecondary)
                        .frame(maxWidth: .infinity, minHeight: 50)
                } else {
                    downloadButton
                }
                if offlineMode && !isBlocked {
                    Label("Offline mode is on. Turn it off in Settings ▸ Privacy to download.", systemImage: "wifi.slash")
                        .font(.footnote)
                        .foregroundStyle(Palette.textSecondary)
                }
                if appModel.hasPartialDownload(model) {
                    Button("Discard partial download", role: .destructive) { appModel.discardPartialDownload(model) }
                        .font(.footnote)
                        .frame(minHeight: 44)
                }
                if !isCurated && appModel.isAdded(model) {
                    Button("Remove from my list", role: .destructive) { confirmRemove = true }
                        .font(.footnote)
                        .frame(minHeight: 44)
                }
            }

        case .downloading(let progress):
            VStack(alignment: .leading, spacing: 8) {
                ProgressView(value: progress) {
                    Text("Downloading…")
                        .font(.subheadline)
                } currentValueLabel: {
                    Text(progress, format: .percent.precision(.fractionLength(0)))
                        .font(.pocketfireStat)
                }
                .tint(Palette.ember)
                Button("Pause download") { appModel.cancelDownload(model) }
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
            .pocketfireCard()

        case .installed:
            VStack(spacing: 8) {
                if isDefault {
                    Label("Default model", systemImage: "checkmark.circle.fill")
                        .font(.headline)
                        .foregroundStyle(Palette.success)
                        .frame(maxWidth: .infinity, minHeight: 50)
                } else {
                    Button("Set as default") { appModel.defaultModelID = model.id }
                        .buttonStyle(.ember)
                }
                Button("Delete model", role: .destructive) { confirmDelete = true }
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
        }
    }
}

#Preview("Detail · not installed") {
    let appModel = AppModel.preview(withModel: false)
    NavigationStack {
        ModelDetailView(model: appModel.catalog.models[1])
    }
    .environment(appModel)
    .tint(Palette.ember)
}

#Preview("Detail · too large") {
    let appModel = AppModel(device: DeviceProfile(physicalMemoryBytes: 4 * 1_073_741_824))
    NavigationStack {
        ModelDetailView(model: appModel.catalog.models.last ?? appModel.catalog.models[0])
    }
    .environment(appModel)
    .tint(Palette.ember)
}

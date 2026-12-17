import DesignSystem
import ModelHub
import SwiftUI

struct ModelDetailView: View {
    @Environment(AppModel.self) private var appModel
    @AppStorage("hapticsEnabled") private var hapticsEnabled = true
    @AppStorage(NetworkPolicy.offlineModeKey) private var offlineMode = false
    let model: CatalogModel

    @Environment(\.openURL) private var openURL
    @State private var confirmDelete = false
    /// Set once the user taps through to the license terms; gates the accept toggle.
    @State private var hasOpenedLicense = false

    private var state: ModelInstallState { appModel.state(for: model) }
    private var fit: ModelFit { appModel.fit(for: model) }
    private var isDefault: Bool { appModel.defaultModel?.id == model.id }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                header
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
        FitBadge(fit: fit)
        ForEach(model.capabilities, id: \.self) { CapabilityChip($0) }
    }

    @ViewBuilder
    private var fitWarning: some View {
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

    /// Shown when the download wouldn't fit in the free space on this device.
    @ViewBuilder
    private var diskSpaceWarning: some View {
        if state == .notInstalled, !appModel.hasRoomToDownload(model), let diskSpace = appModel.diskSpace {
            let free = ByteCountFormatter.string(fromByteCount: diskSpace.availableBytes, countStyle: .file)
            warningLabel(
                "Needs \(model.formattedSize) of free space, but only \(free) is available. Free up storage to download.",
                icon: "externaldrive.badge.exclamationmark",
                color: Palette.danger
            )
        }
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

    @ViewBuilder
    private var actions: some View {
        switch state {
        case .notInstalled:
            VStack(spacing: 8) {
                Button(appModel.hasPartialDownload(model) ? "Resume download" : "Download \(model.formattedSize)") {
                    appModel.download(model)
                }
                    .buttonStyle(.ember)
                    .disabled(
                        offlineMode || fit == .tooLarge || appModel.needsLicenseAcceptance(model)
                            || !appModel.hasRoomToDownload(model)
                    )
                if offlineMode {
                    Label("Offline mode is on. Turn it off in Settings ▸ Privacy to download.", systemImage: "wifi.slash")
                        .font(.footnote)
                        .foregroundStyle(Palette.textSecondary)
                }
                if appModel.hasPartialDownload(model) {
                    Button("Discard partial download", role: .destructive) { appModel.discardPartialDownload(model) }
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

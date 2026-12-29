import DesignSystem
import ModelHub
import SwiftUI

enum AppLinks {
    /// Public repository.
    static let sourceCode = URL(string: "https://github.com/swaraj-khan/pocketfire")!
    /// Where support emails and reply reports go.
    static let supportEmail = "swarajkhan0007@gmail.com"
}

struct SettingsView: View {
    @Environment(AppModel.self) private var appModel

    @AppStorage(Preferences.defaultSystemPromptKey) private var systemPrompt = Preferences.defaultSystemPrompt
    @AppStorage(Preferences.showGenerationStatsKey) private var showGenerationStats = true
    @AppStorage(Preferences.appearanceKey) private var appearance: AppearancePreference = .system
    @AppStorage("allowCellularDownloads") private var allowCellularDownloads = false
    @AppStorage("hapticsEnabled") private var hapticsEnabled = true
    @AppStorage(NetworkPolicy.offlineModeKey) private var offlineMode = false
    @AppStorage(AppLock.enabledKey) private var appLockEnabled = false

    @State private var confirmDeleteChats = false
    @State private var supportEmail: SupportEmail?

    private var appVersion: String { SupportEmail.appVersion }

    private var privacyFooter: String {
        var lines: [String] = []
        if !appModel.lock.isAvailable {
            lines.append("Set a passcode on this iPhone to use the lock.")
        }
        lines.append(offlineMode
            ? "Offline mode is on: Pocketfire makes no internet connections. Turn it off to download models."
            : "Offline mode blocks every connection Pocketfire makes. Turn it on once your models are downloaded.")
        if offlineMode, #available(iOS 26, *) {
            lines.append("iOS may still finish or retry a speech model download you already approved.")
        }
        return lines.joined(separator: " ")
    }

    /// Turning the lock on or off asks for Face ID first; the switch only moves if that succeeds.
    private var appLockBinding: Binding<Bool> {
        Binding(
            get: { appLockEnabled },
            set: { newValue in
                Task {
                    if await appModel.lock.setEnabled(newValue) { appLockEnabled = newValue }
                }
            }
        )
    }

    var body: some View {
        @Bindable var appModel = appModel
        NavigationStack {
            Form {
                Section("Models") {
                    if appModel.installedModels.isEmpty {
                        LabeledContent("Default model", value: "None downloaded")
                    } else {
                        Picker("Default model", selection: $appModel.defaultModelID) {
                            ForEach(appModel.installedModels) { model in
                                Text(model.name).tag(Optional(model.id))
                            }
                        }
                    }
                    NavigationLink {
                        BenchmarkView()
                    } label: {
                        Text("Benchmark")
                    }
                    NavigationLink {
                        TranslateSetupView()
                    } label: {
                        Text("Translate any screen")
                    }
                    NavigationLink {
                        PersonasView()
                    } label: {
                        LabeledContent("Personas", value: "\(appModel.allPersonas.count)")
                    }
                    NavigationLink {
                        SystemPromptEditor(prompt: $systemPrompt)
                    } label: {
                        LabeledContent(
                            "System prompt",
                            value: systemPrompt == Preferences.defaultSystemPrompt ? "Default" : "Custom"
                        )
                    }
                }

                Section {
                    Toggle("Show generation stats", isOn: $showGenerationStats)
                } header: {
                    Text("Chat")
                } footer: {
                    Text("Shows time to first token, speed and context usage under replies.")
                }

                Section("Downloads") {
                    Toggle("Allow cellular downloads", isOn: $allowCellularDownloads)
                    NavigationLink {
                        HuggingFaceTokenView()
                    } label: {
                        LabeledContent("Hugging Face", value: appModel.huggingFace.username ?? "Not connected")
                    }
                }

                Section("Appearance") {
                    Picker("Theme", selection: $appearance) {
                        ForEach(AppearancePreference.allCases) { option in
                            Text(option.title).tag(option)
                        }
                    }
                    Toggle("Haptics", isOn: $hapticsEnabled)
                }

                Section("Storage") {
                    if let diskSpace = appModel.diskSpace {
                        StorageBar(modelBytes: appModel.installedBytes, diskSpace: diskSpace)
                            .padding(.vertical, 4)
                    }
                    LabeledContent("Device memory", value: appModel.device.formattedMemory)
                    LabeledContent("Temperature", value: appModel.health.thermalLabel ?? "Normal")
                    LabeledContent(
                        "Used by models",
                        value: ByteCountFormatter.string(fromByteCount: appModel.installedBytes, countStyle: .file)
                    )
                    NavigationLink("Manage storage") { StorageManagerView() }
                }

                Section {
                    NavigationLink {
                        ModelCompareView()
                    } label: {
                        Label("Compare models", systemImage: "square.split.2x1")
                    }
                    NavigationLink {
                        ToolPlaygroundView()
                    } label: {
                        Label("Tool calling", systemImage: "function")
                    }
                } header: {
                    Text("Developer")
                } footer: {
                    Text("Tokenizer and chat template tools are on each downloaded model's page.")
                }

                Section {
                    NavigationLink {
                        PrivacyPromiseView()
                    } label: {
                        Label("Chats never leave this iPhone", systemImage: "lock.shield")
                    }
                    Toggle(isOn: appLockBinding) {
                        Label("Lock with \(appModel.lock.methodName)", systemImage: "faceid")
                    }
                    .disabled(!appModel.lock.isAvailable && !appLockEnabled)
                    Toggle(isOn: $offlineMode) {
                        Label("Offline mode", systemImage: "wifi.slash")
                    }
                    Button("Delete all chats", role: .destructive) { confirmDeleteChats = true }
                        .disabled(appModel.conversations.isEmpty)
                } header: {
                    Text("Privacy")
                } footer: {
                    Text(privacyFooter)
                }

                Section("About") {
                    LabeledContent("Version", value: appVersion)
                    NavigationLink {
                        WhyMLXView()
                    } label: {
                        Label("Why MLX?", systemImage: "cpu")
                    }
                    NavigationLink {
                        PrivacyPolicyView()
                    } label: {
                        Label("Privacy policy", systemImage: "hand.raised")
                    }
                    Button {
                        supportEmail = .contact()
                    } label: {
                        Label("Contact support", systemImage: "envelope")
                    }
                    Link(destination: AppLinks.sourceCode) {
                        Label("Source code", systemImage: "chevron.left.forwardslash.chevron.right")
                    }
                    NavigationLink {
                        LicensesView()
                    } label: {
                        Label("Licenses", systemImage: "doc.plaintext")
                    }
                }
            }
            .tint(Palette.ember)
            .scrollContentBackground(.hidden)
            .background(Palette.background)
            .navigationTitle("Settings")
            .onAppear { appModel.refreshDiskSpace() }
            .supportEmail($supportEmail)
            // Offline mode blocks every connection, so downloads already running stop too.
            .onChange(of: offlineMode) { _, isOffline in
                if isOffline { appModel.stopAllDownloads() }
            }
            .confirmationDialog(
                "Delete all chats?",
                isPresented: $confirmDeleteChats,
                titleVisibility: .visible
            ) {
                Button("Delete \(appModel.conversations.count) chats", role: .destructive) {
                    appModel.conversations.removeAll()
                }
            } message: {
                Text("This can't be undone.")
            }
        }
    }
}

/// Full-screen editor for the default system prompt, with a way back to Pocketfire's built-in prompt.
private struct SystemPromptEditor: View {
    @Binding var prompt: String
    @State private var confirmReset = false

    private var isDefault: Bool { prompt == Preferences.defaultSystemPrompt }

    var body: some View {
        Form {
            Section {
                TextEditor(text: $prompt)
                    .font(.callout)
                    .frame(minHeight: 320)
                    .autocorrectionDisabled()
            } footer: {
                Text("Used by every chat that doesn't set its own prompt. **{{date}}** is replaced with today's date. Keep it short: small on-device models follow brief, specific instructions best.")
            }
            Section {
                Button("Restore default prompt") { confirmReset = true }
                    .disabled(isDefault)
            }
        }
        .tint(Palette.ember)
        .scrollContentBackground(.hidden)
        .background(Palette.background)
        .navigationTitle("System prompt")
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog("Restore the default prompt?", isPresented: $confirmReset, titleVisibility: .visible) {
            Button("Restore default", role: .destructive) { prompt = Preferences.defaultSystemPrompt }
        } message: {
            Text("Your edits to the prompt will be replaced.")
        }
    }
}

/// Shows the bundled `PrivacyPolicy.md`. The same file can be hosted for the App Store Connect privacy URL.
private struct PrivacyPolicyView: View {
    /// Markdown blocks (separated by blank lines) from the bundled policy.
    private let blocks: [String] = {
        guard let url = Bundle.main.url(forResource: "PrivacyPolicy", withExtension: "md"),
              let text = try? String(contentsOf: url, encoding: .utf8)
        else { return ["Privacy policy unavailable."] }
        return text.components(separatedBy: "\n\n")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                ForEach(Array(blocks.enumerated()), id: \.offset) { _, block in
                    blockView(block)
                }
            }
            .padding(Metrics.padding)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(Palette.background)
        .navigationTitle("Privacy policy")
        .navigationBarTitleDisplayMode(.inline)
    }

    @ViewBuilder
    private func blockView(_ block: String) -> some View {
        if block.hasPrefix("# ") {
            Text(block.dropFirst(2))
                .font(.pocketfireTitle)
                .foregroundStyle(Palette.textPrimary)
        } else if block.hasPrefix("## ") {
            Text(block.dropFirst(3))
                .font(.pocketfireHeadline)
                .foregroundStyle(Palette.textPrimary)
                .padding(.top, 6)
                .accessibilityAddTraits(.isHeader)
        } else {
            // Inline Markdown (bold, links) per block; list dashes become bullets.
            let text = block.replacingOccurrences(of: "- ", with: "• ")
            Text((try? AttributedString(
                markdown: text,
                options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)
            )) ?? AttributedString(text))
                .foregroundStyle(Palette.textPrimary)
        }
    }
}

/// Device storage split into Pocketfire models, everything else, and free space.
private struct StorageBar: View {
    let modelBytes: Int64
    let diskSpace: DiskSpace

    private struct Segment: Identifiable {
        let id: String
        let label: LocalizedStringKey
        let bytes: Int64
        let color: Color
    }

    private var segments: [Segment] {
        let total = max(diskSpace.totalBytes, 1)
        let free = min(diskSpace.availableBytes, total)
        let models = min(modelBytes, total - free)
        let other = max(total - free - models, 0)
        return [
            Segment(id: "models", label: "Pocketfire models", bytes: models, color: Palette.ember),
            Segment(id: "other", label: "Other", bytes: other, color: Palette.textSecondary.opacity(0.5)),
            Segment(id: "free", label: "Free", bytes: free, color: Palette.surfaceRaised),
        ]
    }

    private func format(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            GeometryReader { proxy in
                HStack(spacing: 2) {
                    ForEach(segments) { segment in
                        let fraction = Double(segment.bytes) / Double(max(diskSpace.totalBytes, 1))
                        Rectangle()
                            .fill(segment.color)
                            // Keep the models sliver visible even when it's a tiny share of the disk.
                            .frame(width: max(proxy.size.width * fraction, segment.bytes > 0 ? 3 : 0))
                    }
                }
                .frame(width: proxy.size.width, alignment: .leading)
                .clipShape(.capsule)
            }
            .frame(height: 10)

            HStack(spacing: 14) {
                ForEach(segments) { segment in
                    HStack(spacing: 5) {
                        Circle()
                            .fill(segment.color)
                            .frame(width: 8, height: 8)
                        VStack(alignment: .leading, spacing: 0) {
                            Text(segment.label)
                                .font(.caption)
                                .foregroundStyle(Palette.textSecondary)
                            Text(format(segment.bytes))
                                .font(.pocketfireStat)
                                .foregroundStyle(Palette.textPrimary)
                        }
                    }
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Storage")
        .accessibilityValue(
            "Pocketfire models \(format(segments[0].bytes)), other \(format(segments[1].bytes)), free \(format(segments[2].bytes))"
        )
    }
}

/// App, open-source package and model licenses.
private struct LicensesView: View {
    @Environment(AppModel.self) private var appModel

    var body: some View {
        List {
            Section("Pocketfire") {
                LabeledContent("App", value: "AGPL-3.0")
            }
            Section {
                ForEach(OpenSourcePackage.all) { package in
                    NavigationLink {
                        LicenseTextView(package: package)
                    } label: {
                        LabeledContent(package.name, value: package.license)
                    }
                }
            } header: {
                Text("Open-source software")
            } footer: {
                Text("Pocketfire is built with these packages. Tap one to read its license.")
            }
            Section("Models") {
                ForEach(appModel.catalog.models + appModel.catalog.embedders) { model in
                    Link(destination: model.huggingFaceURL) {
                        LabeledContent(model.name, value: model.license)
                    }
                }
            }
        }
        .navigationTitle("Licenses")
    }
}

#Preview("Settings") {
    SettingsView()
        .environment(AppModel.preview())
}

#Preview("Storage bar") {
    Form {
        StorageBar(
            modelBytes: 1_100_000_000,
            diskSpace: DiskSpace(availableBytes: 48_000_000_000, totalBytes: 128_000_000_000)
        )
    }
    .tint(Palette.ember)
}

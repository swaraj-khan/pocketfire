import DesignSystem
import ModelHub
import SwiftUI

/// First-launch flow, following the HIG's onboarding guidance: keep it brief, show the product
/// instead of describing it, ask for one real decision, and never make people wait on a download.
///
/// 1. Welcome: a live preview of a chat running in airplane mode, one line of copy, Continue.
/// 2. Why MLX: how models run on the Apple GPU, and why nothing needs the cloud.
/// 3. Choose a model: two or three options sized for this iPhone, with a sensible default selected.
struct OnboardingView: View {
    @AppStorage("hasOnboarded") private var hasOnboarded = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private enum Step { case welcome, whyMLX, chooseModel }
    @State private var step: Step = .welcome

    var body: some View {
        ZStack {
            Palette.background.ignoresSafeArea()
            switch step {
            case .welcome:
                WelcomeStep { step = .whyMLX }
                    .transition(.opacity)
            case .whyMLX:
                WhyMLXStep(onBack: { step = .welcome }, onContinue: { step = .chooseModel })
                    .transition(.opacity)
            case .chooseModel:
                ChooseModelStep(onBack: { step = .whyMLX }, onFinish: { hasOnboarded = true })
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: reduceMotion ? 0.15 : 0.3), value: step)
    }
}

// MARK: - Welcome

private struct WelcomeStep: View {
    let onContinue: () -> Void

    var body: some View {
        OnboardingPage {
            VStack(alignment: .leading, spacing: 32) {
                Wordmark()
                LiveChatPreview()
                VStack(alignment: .leading, spacing: 12) {
                    Text("An AI that lives on your iPhone.")
                        .font(.largeTitle.bold())
                        .foregroundStyle(Palette.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                    Text("It works without internet and without an account. What you write stays on this device.")
                        .font(.body)
                        .foregroundStyle(Palette.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        } actions: {
            Button("Continue", action: onContinue)
                .buttonStyle(.ember)
        }
    }
}

/// Small text wordmark. Quiet branding, so the product preview does the talking.
private struct Wordmark: View {
    var body: some View {
        Label {
            Text("Pocketfire")
                .font(.headline)
                .foregroundStyle(Palette.textPrimary)
        } icon: {
            Image(systemName: "flame.fill")
                .foregroundStyle(Palette.ember)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Pocketfire")
    }
}

/// A real chat, built from the app's own bubbles, answering while the phone is in airplane mode.
/// The reply streams in once; with Reduce Motion on it appears fully formed.
private struct LiveChatPreview: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shownWords = 0

    private static let question = "Plan three easy days in Kyoto."
    private static let reply = """
        Here's a relaxed plan:

        **Day\u{00A0}1** · Fushimi Inari early, Gion in the evening.
        **Day\u{00A0}2** · Arashiyama's bamboo grove and a riverside lunch.
        **Day\u{00A0}3** · Nishiki Market, then Kiyomizu-dera at sunset.
        """
    private static let replyWords = reply.split(separator: " ", omittingEmptySubsequences: false)

    private var visibleReply: String {
        Self.replyWords.prefix(shownWords).joined(separator: " ")
    }

    private var isStreaming: Bool { shownWords < Self.replyWords.count }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label("Airplane Mode", systemImage: "airplane")
                .font(.caption.weight(.semibold))
                .foregroundStyle(Palette.textSecondary)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(Palette.surfaceRaised, in: .capsule)
            MessageBubble(role: .user, text: Self.question)
            MessageBubble(role: .assistant, text: visibleReply, isStreaming: isStreaming)
                // Reserve the finished reply's height so nothing below it moves while it streams.
                .frame(minHeight: 120, alignment: .topLeading)
        }
        .padding(16)
        .background(Palette.surface, in: .rect(cornerRadius: 24, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .strokeBorder(Palette.separator, lineWidth: 0.5)
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Example: in airplane mode, Pocketfire plans three days in Kyoto.")
        .task {
            guard !reduceMotion else {
                shownWords = Self.replyWords.count
                return
            }
            try? await Task.sleep(for: .milliseconds(900))
            while shownWords < Self.replyWords.count, !Task.isCancelled {
                shownWords += 1
                try? await Task.sleep(for: .milliseconds(55))
            }
        }
    }
}

// MARK: - Why MLX

private struct WhyMLXStep: View {
    let onBack: () -> Void
    let onContinue: () -> Void
    @State private var showPrivacy = false

    var body: some View {
        OnboardingPage {
            VStack(alignment: .leading, spacing: 28) {
                BackButton(action: onBack)
                Text("Why MLX?")
                    .font(.largeTitle.bold())
                    .foregroundStyle(Palette.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                WhyMLXContent()
                Button("How Pocketfire keeps your data private") { showPrivacy = true }
                    .font(.subheadline.weight(.semibold))
            }
        } actions: {
            Button("Continue", action: onContinue)
                .buttonStyle(.ember)
        }
        .sheet(isPresented: $showPrivacy) {
            NavigationStack {
                PrivacyPromiseView()
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Done") { showPrivacy = false }
                        }
                    }
            }
            .tint(Palette.ember)
        }
    }
}

private struct BackButton: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "chevron.left")
                .font(.body.weight(.semibold))
                .frame(width: 44, height: 44, alignment: .leading)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .foregroundStyle(Palette.textPrimary)
        .accessibilityLabel("Back")
    }
}

// MARK: - Choose a model

private struct ChooseModelStep: View {
    @Environment(AppModel.self) private var appModel
    let onBack: () -> Void
    let onFinish: () -> Void

    @State private var selectedID: String?

    private var options: [StarterOption] {
        StarterOption.options(catalog: appModel.catalog, device: appModel.device)
    }

    private var selected: CatalogModel? {
        options.first { $0.model.id == selectedID }?.model
    }

    var body: some View {
        OnboardingPage {
            VStack(alignment: .leading, spacing: 28) {
                BackButton(action: onBack)

                VStack(alignment: .leading, spacing: 12) {
                    Text("Choose a model")
                        .font(.largeTitle.bold())
                        .foregroundStyle(Palette.textPrimary)
                        .accessibilityAddTraits(.isHeader)
                    Text(options.isEmpty
                         ? "This iPhone doesn't have enough memory for the built-in models. You can still look through the catalog."
                         : "These run well on this iPhone. Download one now and use it offline from then on.")
                        .font(.body)
                        .foregroundStyle(Palette.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                if !options.isEmpty {
                    VStack(spacing: 0) {
                        ForEach(Array(options.enumerated()), id: \.element.id) { index, option in
                            if index > 0 {
                                Divider().padding(.leading, 52)
                            }
                            OptionRow(option: option, isSelected: option.model.id == selectedID) {
                                selectedID = option.model.id
                            }
                        }
                    }
                    .background(Palette.surface, in: .rect(cornerRadius: 16, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .strokeBorder(Palette.separator, lineWidth: 0.5)
                    )

                    if let selected, selected.requiresLicenseAcceptance {
                        LicenseRow(model: selected)
                    }
                }
            }
        } actions: {
            if let selected {
                Button("Download \(selected.formattedSize)") {
                    appModel.download(selected)
                    onFinish()
                }
                .buttonStyle(.ember)
                .disabled(appModel.needsLicenseAcceptance(selected))
                .accessibilityHint("Starts the download and opens Pocketfire. You can use the app while it finishes.")
            }
            Button(options.isEmpty ? "Continue" : "Not now", action: onFinish)
                .font(.body.weight(.medium))
                .foregroundStyle(options.isEmpty ? Palette.ember : Palette.textSecondary)
                .frame(maxWidth: .infinity, minHeight: 44)
        }
        .onAppear {
            if selectedID == nil { selectedID = options.first?.model.id }
        }
    }
}

/// One choice in the model list. The recommended model comes first and is selected by default.
private struct StarterOption: Identifiable {
    let model: CatalogModel
    let label: LocalizedStringKey
    var id: String { model.id }

    /// Up to three text models that run well here: recommended, fastest, most capable.
    static func options(catalog: Catalog, device: DeviceProfile) -> [StarterOption] {
        let runnable = catalog.models
            .filter { $0.isGeneralPurpose && !$0.has(.vision) && device.fit(for: $0) == .runsWell }
            .sorted { $0.sizeBytes < $1.sizeBytes }
        guard let recommended = catalog.recommendedStarter(for: device) ?? runnable.last else { return [] }

        var result = [StarterOption(model: recommended, label: "Recommended")]
        if let fastest = runnable.first, fastest.id != recommended.id {
            result.append(StarterOption(model: fastest, label: "Fastest"))
        }
        if let capable = runnable.last, !result.contains(where: { $0.model.id == capable.id }) {
            result.append(StarterOption(model: capable, label: "Most capable"))
        }
        return result
    }
}

private struct OptionRow: View {
    let option: StarterOption
    let isSelected: Bool
    let onSelect: () -> Void

    var body: some View {
        Button(action: onSelect) {
            HStack(alignment: .top, spacing: 14) {
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(isSelected ? Palette.ember : Palette.separator)
                    .frame(width: 24)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(option.model.name)
                            .font(.headline)
                            .foregroundStyle(Palette.textPrimary)
                        Spacer(minLength: 8)
                        Text(option.model.formattedSize)
                            .font(.subheadline.monospacedDigit())
                            .foregroundStyle(Palette.textSecondary)
                    }
                    Text(option.label)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Palette.ember)
                    Text(option.model.summary)
                        .font(.subheadline)
                        .foregroundStyle(Palette.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(14)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }
}

/// Shown only when the chosen model's license must be accepted before download.
private struct LicenseRow: View {
    @Environment(AppModel.self) private var appModel
    @Environment(\.openURL) private var openURL
    let model: CatalogModel
    /// Set once the user taps through to the license terms; gates the accept toggle.
    @State private var hasOpenedLicense = false

    private var canToggle: Bool { hasOpenedLicense || appModel.acceptedLicenses.contains(model.id) }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Toggle(isOn: Binding(
                get: { appModel.acceptedLicenses.contains(model.id) },
                set: { accepted in
                    if accepted {
                        appModel.acceptedLicenses.insert(model.id)
                    } else {
                        appModel.acceptedLicenses.remove(model.id)
                    }
                }
            )) {
                Text("Accept the \(model.license) license")
                    .font(.subheadline)
                    .foregroundStyle(Palette.textPrimary)
            }
            .tint(Palette.ember)
            .disabled(!canToggle)
            // Kept outside the toggle so it stays tappable while the toggle is disabled.
            Button(canToggle ? "Read license" : "Read license to continue") {
                openURL(model.huggingFaceURL)
                hasOpenedLicense = true
            }
            .font(.caption)
        }
        .padding(.horizontal, 4)
    }
}

// MARK: - Layout

/// Shared page layout: scrolling content with actions pinned to the bottom, kept to a readable width.
private struct OnboardingPage<Content: View, Actions: View>: View {
    @ViewBuilder let content: Content
    @ViewBuilder let actions: Actions

    var body: some View {
        ScrollView {
            content
                .padding(.horizontal, 24)
                .padding(.top, 24)
                .padding(.bottom, 16)
                .frame(maxWidth: 540, alignment: .leading)
                .frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 8) {
                actions
            }
            .padding(.horizontal, 24)
            .padding(.top, 12)
            .padding(.bottom, 4)
            .frame(maxWidth: 540)
            .frame(maxWidth: .infinity)
            .background(Palette.background)
        }
    }
}

#Preview("Onboarding") {
    OnboardingView()
        .environment(AppModel.preview(withModel: false))
        .tint(Palette.ember)
}

#Preview("Onboarding · dark") {
    OnboardingView()
        .environment(AppModel.preview(withModel: false))
        .tint(Palette.ember)
        .preferredColorScheme(.dark)
}

#Preview("Choose a model · 6 GB iPhone") {
    ZStack {
        Palette.background.ignoresSafeArea()
        ChooseModelStep(onBack: {}, onFinish: {})
    }
    .environment(AppModel.preview(withModel: false).withDevice(memoryGB: 6))
    .tint(Palette.ember)
}

private extension AppModel {
    /// Previews run on a Mac with lots of memory; this shows what a real iPhone would see.
    func withDevice(memoryGB: UInt64) -> AppModel {
        AppModel(catalog: catalog, device: DeviceProfile(physicalMemoryBytes: memoryGB * 1_073_741_824))
    }
}

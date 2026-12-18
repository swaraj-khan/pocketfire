import DesignSystem
import ModelHub
import SwiftUI

/// Sends one prompt to two downloaded models and shows the replies side by side, with speed stats.
/// The models run one after the other, because two rarely fit in memory together.
struct ModelCompareView: View {
    @Environment(AppModel.self) private var appModel
    @Environment(\.horizontalSizeClass) private var sizeClass

    @State private var firstID: String?
    @State private var secondID: String?
    @State private var prompt = ""
    @State private var results: [Result] = []
    @State private var runTask: Task<Void, Never>?
    @FocusState private var focused: Bool

    struct Result: Identifiable {
        enum Phase: Equatable { case waiting, loading, generating, done, failed(String) }
        let id = UUID()
        let model: CatalogModel
        var phase: Phase = .waiting
        var text = ""
        var timeToFirstToken: Double?
        var tokensPerSecond: Double?
        var totalSeconds: Double?
    }

    private var installed: [CatalogModel] { appModel.installedModels }
    private var first: CatalogModel? { installed.first { $0.id == firstID } ?? installed.first }
    private var second: CatalogModel? {
        installed.first { $0.id == secondID } ?? installed.first { $0.id != first?.id }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if installed.count < 2 {
                    ContentUnavailableView {
                        Label("Download two models", systemImage: "square.split.2x1")
                    } description: {
                        Text("Comparing needs at least two downloaded models.")
                    } actions: {
                        Button("Browse models") { appModel.selectedTab = .models }
                            .buttonStyle(.borderedProminent)
                    }
                } else {
                    setup
                    if !results.isEmpty { resultsGrid }
                }
            }
            .padding(Metrics.padding)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Palette.background)
        .navigationTitle("Compare models")
        .navigationBarTitleDisplayMode(.inline)
        .onDisappear { runTask?.cancel() }
    }

    private var setup: some View {
        VStack(alignment: .leading, spacing: 12) {
            picker("Model A", selection: $firstID, current: first)
            picker("Model B", selection: $secondID, current: second)
            TextField("Prompt for both models", text: $prompt, axis: .vertical)
                .lineLimit(2...6)
                .focused($focused)
                .padding(12)
                .background(Palette.surface, in: .rect(cornerRadius: Metrics.smallCornerRadius))
            HStack {
                if runTask != nil {
                    Button("Stop", systemImage: "stop.fill", role: .destructive) { runTask?.cancel() }
                        .buttonStyle(.bordered)
                } else {
                    Button("Compare", systemImage: "play.fill", action: run)
                        .buttonStyle(.borderedProminent)
                        .disabled(prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || first?.id == second?.id)
                }
                Spacer()
            }
            Text("The models run one after the other, so only one is in memory at a time. Both use the default settings.")
                .font(.caption)
                .foregroundStyle(Palette.textSecondary)
        }
    }

    private func picker(_ title: String, selection: Binding<String?>, current: CatalogModel?) -> some View {
        LabeledContent(title) {
            Picker(title, selection: Binding(get: { current?.id }, set: { selection.wrappedValue = $0 })) {
                ForEach(installed) { model in
                    Text(model.name).tag(Optional(model.id))
                }
            }
            .pickerStyle(.menu)
        }
        .font(.subheadline)
    }

    @ViewBuilder
    private var resultsGrid: some View {
        if sizeClass == .regular {
            HStack(alignment: .top, spacing: 12) {
                ForEach(results) { ResultCard(result: $0).frame(maxWidth: .infinity) }
            }
        } else {
            VStack(spacing: 12) {
                ForEach(results) { ResultCard(result: $0) }
            }
        }
    }

    private func run() {
        guard let first, let second, runTask == nil else { return }
        focused = false
        let prompt = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        results = [Result(model: first), Result(model: second)]
        runTask = Task {
            for index in results.indices {
                guard !Task.isCancelled else { break }
                await generate(index: index, prompt: prompt)
            }
            runTask = nil
        }
    }

    private func generate(index: Int, prompt: String) async {
        let model = results[index].model
        let request = appModel.scratchRequest(prompt: prompt, model: model)
        let clock = ContinuousClock()
        let start = clock.now
        results[index].phase = .generating
        do {
            for try await event in appModel.engine.reply(to: request) {
                switch event {
                case .loadingModel:
                    results[index].phase = .loading
                case .text(let text):
                    if results[index].timeToFirstToken == nil, !text.isEmpty {
                        results[index].timeToFirstToken = (clock.now - start).seconds
                    }
                    results[index].phase = .generating
                    results[index].text = text
                case .finished(let rate, _):
                    results[index].tokensPerSecond = rate
                }
            }
            results[index].totalSeconds = (clock.now - start).seconds
            results[index].phase = .done
        } catch is CancellationError {
            results[index].phase = .done
        } catch {
            results[index].phase = .failed(error.localizedDescription)
        }
    }
}

private struct ResultCard: View {
    let result: ModelCompareView.Result

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(result.model.name)
                    .font(.pocketfireHeadline)
                    .foregroundStyle(Palette.textPrimary)
                Spacer()
                phaseLabel
            }
            if case .failed(let message) = result.phase {
                Label(message, systemImage: "exclamationmark.triangle")
                    .font(.footnote)
                    .foregroundStyle(Palette.danger)
            }
            if !result.text.isEmpty {
                Text(LocalizedStringKey(result.text))
                    .font(.body)
                    .foregroundStyle(Palette.textPrimary)
                    .textSelection(.enabled)
            }
            if result.phase == .done, !result.text.isEmpty {
                Text(stats)
                    .font(.pocketfireStat)
                    .foregroundStyle(Palette.textSecondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .pocketfireCard()
    }

    @ViewBuilder
    private var phaseLabel: some View {
        switch result.phase {
        case .waiting: Text("Waiting").font(.caption).foregroundStyle(Palette.textSecondary)
        case .loading: Label("Loading", systemImage: "hourglass").font(.caption).foregroundStyle(Palette.textSecondary)
        case .generating: ProgressView().controlSize(.small)
        case .done: Image(systemName: "checkmark.circle.fill").foregroundStyle(Palette.success).accessibilityLabel("Done")
        case .failed: Image(systemName: "xmark.octagon.fill").foregroundStyle(Palette.danger).accessibilityLabel("Failed")
        }
    }

    private var stats: String {
        var parts: [String] = []
        // Non-breaking spaces keep each number with its unit when the line wraps.
        if let ttft = result.timeToFirstToken { parts.append("\(ttft.formatted(.number.precision(.fractionLength(2))))\u{00A0}s\u{00A0}to\u{00A0}first\u{00A0}token") }
        if let rate = result.tokensPerSecond { parts.append("\(rate.formatted(.number.precision(.fractionLength(1))))\u{00A0}tok/s") }
        if let total = result.totalSeconds { parts.append("\(total.formatted(.number.precision(.fractionLength(1))))\u{00A0}s\u{00A0}total") }
        return parts.joined(separator: " · ")
    }
}

private extension Duration {
    var seconds: Double {
        Double(components.seconds) + Double(components.attoseconds) / 1e18
    }
}

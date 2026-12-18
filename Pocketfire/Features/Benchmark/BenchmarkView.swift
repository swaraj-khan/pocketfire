import DesignSystem
import ModelHub
import SwiftUI

/// One model's result in a benchmark run.
struct BenchmarkResult: Identifiable, Codable, Hashable, Sendable {
    var id = UUID()
    let runID: UUID
    let date: Date
    let modelID: String
    let modelName: String
    let prompt: String
    /// Generation speed reported by the engine.
    let tokensPerSecond: Double?
    /// Seconds until the first token, including loading the model if it wasn't loaded.
    let timeToFirstToken: Double?
    /// True if the model had to be loaded into memory first (a "cold" start).
    let includedLoad: Bool
    /// `ProcessInfo.ThermalState.rawValue` when the reply finished: heat slows the GPU down.
    let thermalState: Int
    /// Set when this model failed (for example, not enough memory).
    let error: String?

    var thermalLabel: String {
        switch ProcessInfo.ThermalState(rawValue: thermalState) {
        case .fair: "Warm"
        case .serious: "Hot"
        case .critical: "Very hot"
        default: "Cool"
        }
    }
}

/// Runs one prompt through several installed models, one after another, and records the speed of each.
@Observable
@MainActor
final class BenchmarkRunner {
    static let storageKey = "benchmarkResults"
    static let defaultPrompt = "Explain in three sentences why the sky is blue."
    static let maxTokens = 128

    private(set) var history: [BenchmarkResult] = []
    private(set) var isRunning = false
    /// The model being measured right now.
    private(set) var currentModelName: String?
    private var task: Task<Void, Never>?

    init() {
        if let data = UserDefaults.standard.data(forKey: Self.storageKey),
           let saved = try? JSONDecoder().decode([BenchmarkResult].self, from: data) {
            history = saved
        }
    }

    /// Results grouped by run, newest run first.
    var runs: [(id: UUID, date: Date, results: [BenchmarkResult])] {
        Dictionary(grouping: history, by: \.runID)
            .map { (id: $0.key, date: $0.value.first?.date ?? .distantPast, results: $0.value) }
            .sorted { $0.date > $1.date }
    }

    func run(prompt: String, models: [CatalogModel], appModel: AppModel) {
        guard !isRunning, !models.isEmpty else { return }
        isRunning = true
        let runID = UUID()
        task = Task {
            for model in models {
                guard !Task.isCancelled else { break }
                currentModelName = model.name
                let result = await measure(model: model, prompt: prompt, runID: runID, appModel: appModel)
                history.append(result)
                save()
                // A short pause between models so heat from one doesn't all land on the next.
                try? await Task.sleep(for: .seconds(2))
            }
            currentModelName = nil
            isRunning = false
        }
    }

    func cancel() {
        task?.cancel()
    }

    func clearHistory() {
        history = []
        save()
    }

    private func measure(model: CatalogModel, prompt: String, runID: UUID, appModel: AppModel) async -> BenchmarkResult {
        // A throwaway chat: temperature 0 so every model gets the same, repeatable task.
        let conversation = Conversation(modelID: model.id, temperature: 0, maxTokens: Self.maxTokens)
        conversation.messages = [ChatMessage(role: .user, text: prompt)]
        let request = appModel.replyRequest(
            for: conversation, model: model, systemPrompt: "You are a helpful assistant. Answer briefly."
        )
        let clock = ContinuousClock()
        let start = clock.now
        var firstToken: ContinuousClock.Instant?
        var loaded = false
        var tokensPerSecond: Double?
        var failure: String?
        do {
            for try await event in appModel.engine.reply(to: request) {
                switch event {
                case .loadingModel:
                    loaded = true
                case .text(let text):
                    if firstToken == nil, !text.isEmpty { firstToken = clock.now }
                case .finished(let rate, _):
                    tokensPerSecond = rate
                }
            }
        } catch is CancellationError {
            failure = "Cancelled"
        } catch {
            failure = error.localizedDescription
        }
        let ttft = firstToken.map { start.duration(to: $0) }.map {
            Double($0.components.seconds) + Double($0.components.attoseconds) / 1e18
        }
        return BenchmarkResult(
            runID: runID, date: .now, modelID: model.id, modelName: model.name, prompt: prompt,
            tokensPerSecond: tokensPerSecond, timeToFirstToken: ttft, includedLoad: loaded,
            thermalState: ProcessInfo.processInfo.thermalState.rawValue, error: failure
        )
    }

    private func save() {
        // Keep the most recent 100 results.
        let recent = Array(history.suffix(100))
        history = recent
        if let data = try? JSONEncoder().encode(recent) {
            UserDefaults.standard.set(data, forKey: Self.storageKey)
        }
    }

    /// Plain-text summary of one run, for sharing (e.g. in GitHub Discussions).
    static func summary(of results: [BenchmarkResult], device: DeviceProfile) -> String {
        var lines = ["Pocketfire benchmark · \(device.formattedMemory) iPhone", ""]
        if let prompt = results.first?.prompt { lines.append("Prompt: \(prompt)") }
        lines.append("")
        for result in results {
            if let error = result.error {
                lines.append("\(result.modelName): failed (\(error))")
            } else {
                let speed = result.tokensPerSecond.map { "\($0.formatted(.number.precision(.fractionLength(1)))) tok/s" } ?? "—"
                let ttft = result.timeToFirstToken.map { "\($0.formatted(.number.precision(.fractionLength(2)))) s first token" } ?? "—"
                lines.append("\(result.modelName): \(speed), \(ttft)\(result.includedLoad ? " (incl. load)" : ""), \(result.thermalLabel)")
            }
        }
        return lines.joined(separator: "\n")
    }
}

/// Settings ▸ Benchmark.
struct BenchmarkView: View {
    @Environment(AppModel.self) private var appModel
    @State private var runner = BenchmarkRunner()
    @State private var prompt = BenchmarkRunner.defaultPrompt
    @State private var selectedIDs: Set<String> = []

    private var selectedModels: [CatalogModel] {
        appModel.installedModels.filter { selectedIDs.contains($0.id) }
    }

    var body: some View {
        Form {
            Section {
                TextField("Prompt", text: $prompt, axis: .vertical)
                    .lineLimit(2...5)
                    .disabled(runner.isRunning)
            } header: {
                Text("Prompt")
            } footer: {
                Text("Each model answers this prompt with temperature 0, up to \(BenchmarkRunner.maxTokens) tokens.")
            }

            Section("Models") {
                if appModel.installedModels.isEmpty {
                    Text("Download a model first.")
                        .foregroundStyle(Palette.textSecondary)
                }
                ForEach(appModel.installedModels) { model in
                    Toggle(isOn: Binding(
                        get: { selectedIDs.contains(model.id) },
                        set: { isOn in
                            if isOn { selectedIDs.insert(model.id) } else { selectedIDs.remove(model.id) }
                        }
                    )) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(model.name)
                            Text("\(model.parameters) · \(model.formattedSize)")
                                .font(.caption)
                                .foregroundStyle(Palette.textSecondary)
                        }
                    }
                    .disabled(runner.isRunning)
                }
            }

            Section {
                if runner.isRunning {
                    HStack {
                        ProgressView()
                        Text("Running \(runner.currentModelName ?? "")…")
                            .foregroundStyle(Palette.textSecondary)
                        Spacer()
                        Button("Stop", role: .destructive) { runner.cancel() }
                    }
                } else {
                    Button("Run benchmark") {
                        runner.run(prompt: prompt, models: selectedModels, appModel: appModel)
                    }
                    .disabled(selectedModels.isEmpty || prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            } footer: {
                if appModel.health.isThrottled {
                    Text("Your iPhone is hot, which slows the GPU down. Let it cool for a few minutes for fair numbers.")
                        .foregroundStyle(Palette.danger)
                } else {
                    Text("Models run one after another. Close other apps and keep the phone cool for comparable results.")
                }
            }

            ForEach(runner.runs, id: \.id) { run in
                Section {
                    ForEach(run.results) { result in
                        BenchmarkResultRow(result: result)
                    }
                } header: {
                    HStack {
                        Text(run.date, format: .dateTime.day().month().hour().minute())
                        Spacer()
                        ShareLink(item: BenchmarkRunner.summary(of: run.results, device: appModel.device)) {
                            Label("Share", systemImage: "square.and.arrow.up")
                                .labelStyle(.iconOnly)
                        }
                        .textCase(nil)
                    }
                }
            }

            if !runner.history.isEmpty {
                Section {
                    Button("Clear results", role: .destructive) { runner.clearHistory() }
                        .disabled(runner.isRunning)
                }
            }
        }
        .tint(Palette.ember)
        .scrollContentBackground(.hidden)
        .background(Palette.background)
        .navigationTitle("Benchmark")
        .onAppear {
            if selectedIDs.isEmpty { selectedIDs = Set(appModel.installedModels.map(\.id)) }
        }
        .onDisappear { runner.cancel() }
    }
}

private struct BenchmarkResultRow: View {
    let result: BenchmarkResult

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text(result.modelName)
                    .font(.pocketfireHeadline)
                Spacer()
                if let speed = result.tokensPerSecond {
                    Text("\(speed.formatted(.number.precision(.fractionLength(1)))) tok/s")
                        .font(.pocketfireStat.weight(.semibold))
                        .foregroundStyle(Palette.ember)
                }
            }
            if let error = result.error {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(Palette.danger)
            } else {
                HStack(spacing: 6) {
                    if let ttft = result.timeToFirstToken {
                        Text("\(ttft.formatted(.number.precision(.fractionLength(2)))) s to first token\(result.includedLoad ? " (incl. load)" : "")")
                    }
                    Text("·")
                    Text(result.thermalLabel)
                }
                .font(.caption)
                .foregroundStyle(Palette.textSecondary)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

#Preview("Benchmark") {
    NavigationStack { BenchmarkView() }
        .environment(AppModel.preview())
}

import Charts
import DesignSystem
import ModelHub
import SwiftUI
import UniformTypeIdentifiers

/// Experimental: teach a small model a style or task by training a LoRA adapter on the iPhone, from
/// examples you write, pairs from your chats, or a JSON Lines file.
struct FineTuneView: View {
    @Environment(AppModel.self) private var appModel
    @Environment(\.dismiss) private var dismiss
    let model: CatalogModel

    @State private var name = "My adapter"
    @State private var examples: [TrainingExample] = []
    @State private var editing: TrainingExample?
    @State private var showImporter = false
    @State private var iterations = 100
    @State private var learningRate = 1e-4
    @State private var rank = 8
    @State private var layers = 8

    @State private var phase: Phase = .setup
    @State private var lossPoints: [LossPoint] = []
    @State private var validationPoints: [LossPoint] = []
    @State private var tokensPerSecond: Double?
    @State private var trainTask: Task<Void, Never>?
    @State private var errorMessage: String?
    @State private var savedAdapter: LoRAAdapter?

    enum Phase: Equatable { case setup, loading, training(step: Int, total: Int), saving, done }

    struct LossPoint: Identifiable {
        let id = UUID()
        let step: Int
        let loss: Double
    }

    private static let minimumExamples = 2
    private var isTraining: Bool { trainTask != nil }

    var body: some View {
        Form {
            if phase == .setup {
                introSection
                Section("Name") {
                    TextField("Adapter name", text: $name)
                }
                examplesSection
                settingsSection
                Section {
                    Button("Start training", systemImage: "play.fill", action: start)
                        .disabled(examples.count < Self.minimumExamples || name.trimmingCharacters(in: .whitespaces).isEmpty)
                } footer: {
                    if examples.count < Self.minimumExamples {
                        Text("Add at least \(Self.minimumExamples) examples. More (10–100) teach better.")
                    }
                }
            } else {
                progressSection
            }
            if let errorMessage {
                Section {
                    Label(errorMessage, systemImage: "exclamationmark.triangle")
                        .foregroundStyle(Palette.danger)
                }
            }
        }
        .navigationTitle("Train an adapter")
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(isTraining)
        // Leaving the screen stops training, so while it runs the only way out is Stop.
        .toolbar(isTraining ? .hidden : .automatic, for: .tabBar)
        .onAppear(perform: pickUniqueName)
        .sheet(item: $editing) { example in
            ExampleEditor(example: example) { updated in
                if let index = examples.firstIndex(where: { $0.id == updated.id }) {
                    examples[index] = updated
                } else {
                    examples.append(updated)
                }
            }
        }
        .fileImporter(isPresented: $showImporter, allowedContentTypes: [UTType(filenameExtension: "jsonl") ?? .json, .json, .plainText]) { result in
            importFile(result)
        }
        .onDisappear {
            trainTask?.cancel()
            UIApplication.shared.isIdleTimerDisabled = false
        }
    }

    // MARK: Setup

    private var introSection: some View {
        Section {
            Label {
                Text("Experimental. Training runs on this iPhone's GPU for a few minutes: keep Pocketfire open, and plug in if you can. Your examples never leave the device.")
                    .font(.subheadline)
            } icon: {
                Image(systemName: "flask").foregroundStyle(Palette.warning)
            }
        }
    }

    private var examplesSection: some View {
        Section {
            ForEach(examples) { example in
                Button {
                    editing = example
                } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(example.prompt).lineLimit(2).foregroundStyle(Palette.textPrimary)
                        Text(example.response).lineLimit(2).font(.caption).foregroundStyle(Palette.textSecondary)
                    }
                }
            }
            .onDelete { examples.remove(atOffsets: $0) }
            Button("Add an example", systemImage: "plus") {
                editing = TrainingExample(prompt: "", response: "")
            }
            Button("Add pairs from my chats", systemImage: "bubble.left.and.bubble.right") {
                let existing = Set(examples.map(\.prompt))
                examples += TrainingData.examples(from: appModel.conversations).filter { !existing.contains($0.prompt) }
            }
            .disabled(appModel.conversations.isEmpty)
            Button("Import a JSONL file", systemImage: "doc.badge.plus") { showImporter = true }
        } header: {
            Text("Examples (\(examples.count))")
        } footer: {
            Text("Each example is a message and the reply you want. The adapter learns the style and format of the replies. JSONL lines can use {\"prompt\", \"completion\"} or {\"messages\": […]}.")
        }
    }

    private var settingsSection: some View {
        Section {
            Stepper("Steps: \(iterations)", value: $iterations, in: 20...600, step: 20)
            Picker("Learning rate", selection: $learningRate) {
                Text("Gentle (1e-5)").tag(1e-5)
                Text("Default (1e-4)").tag(1e-4)
                Text("Fast (2e-4)").tag(2e-4)
            }
            Picker("Rank", selection: $rank) {
                ForEach([4, 8, 16], id: \.self) { Text("\($0)").tag($0) }
            }
            Picker("Layers trained", selection: $layers) {
                ForEach([4, 8, 16], id: \.self) { Text("Last \($0)").tag($0) }
            }
        } header: {
            Text("Training")
        } footer: {
            Text("More steps learn more but take longer and can overfit small example sets. Higher rank and more layers learn more and use more memory.")
        }
    }

    // MARK: Progress

    @ViewBuilder
    private var progressSection: some View {
        Section {
            switch phase {
            case .loading:
                HStack { ProgressView(); Text("Loading \(model.name)…") }
            case .training(let step, let total):
                VStack(alignment: .leading, spacing: 8) {
                    ProgressView(value: Double(step), total: Double(max(total, 1))) {
                        Text("Step \(step) of \(total)")
                    } currentValueLabel: {
                        if let tokensPerSecond {
                            Text("\(Int(tokensPerSecond)) tokens/s")
                        }
                    }
                }
            case .saving:
                HStack { ProgressView(); Text("Saving the adapter…") }
            case .done:
                Label("Saved \u{201C}\(savedAdapter?.name ?? name)\u{201D} and turned it on for \(model.name).", systemImage: "checkmark.seal.fill")
                    .foregroundStyle(Palette.success)
            case .setup:
                EmptyView()
            }
            if !lossPoints.isEmpty {
                lossChart
            }
            if isTraining {
                Button("Stop training", systemImage: "stop.fill", role: .destructive) { trainTask?.cancel() }
            }
        } header: {
            Text("Training")
        } footer: {
            if !lossPoints.isEmpty {
                Text("Loss measures how far the model's replies are from your examples. It should go down; if the validation loss rises while training loss keeps falling, the model is memorizing.")
            }
        }
        if phase == .done {
            Section {
                Button("Try it in a new chat", systemImage: "bubble.left") {
                    appModel.requestNewChat()
                }
                Button("Done", systemImage: "checkmark") { dismiss() }
            }
        }
    }

    private var lossChart: some View {
        Chart {
            ForEach(lossPoints) { point in
                LineMark(x: .value("Step", point.step), y: .value("Loss", point.loss), series: .value("Set", "Training"))
                    .foregroundStyle(by: .value("Set", "Training"))
            }
            ForEach(validationPoints) { point in
                PointMark(x: .value("Step", point.step), y: .value("Loss", point.loss))
                    .foregroundStyle(by: .value("Set", "Validation"))
            }
        }
        .chartForegroundStyleScale(["Training": Palette.ember, "Validation": Color.blue])
        .chartXAxisLabel("Step")
        .chartYAxisLabel("Loss")
        .frame(height: 180)
        .accessibilityLabel("Training loss chart")
        .accessibilityValue(lossPoints.last.map { "Latest loss \($0.loss.formatted(.number.precision(.fractionLength(2))))" } ?? "")
    }

    // MARK: Actions

    /// "My adapter", or "My adapter 2"… when that name is taken for this model.
    private func pickUniqueName() {
        let taken = Set(appModel.adapters(for: model).map(\.name))
        guard taken.contains(name) else { return }
        var number = 2
        while taken.contains("My adapter \(number)") { number += 1 }
        name = "My adapter \(number)"
    }

    private func importFile(_ result: Result<URL, Error>) {
        do {
            let url = try result.get()
            let didAccess = url.startAccessingSecurityScopedResource()
            defer { if didAccess { url.stopAccessingSecurityScopedResource() } }
            let text = try String(contentsOf: url, encoding: .utf8)
            let imported = TrainingData.examples(fromJSONL: text)
            guard !imported.isEmpty else {
                errorMessage = "No examples found. Each line should be a JSON object with \"prompt\" and \"completion\", or \"messages\"."
                return
            }
            examples += imported
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func start() {
        guard !isTraining else { return }
        errorMessage = nil
        lossPoints = []
        validationPoints = []
        phase = .loading
        // The chat model and the training copy can't both fit in memory.
        appModel.engine.unload()
        UIApplication.shared.isIdleTimerDisabled = true
        let adapterID = UUID()
        let folder = appModel.modelStore.folder(for: model.id)
        let template = ChatTemplateStore.template(for: model.id)
        let examples = examples
        let settings = (iterations, learningRate, rank, layers)
        trainTask = Task {
            defer {
                trainTask = nil
                UIApplication.shared.isIdleTimerDisabled = false
            }
            do {
                let rendered = try await TrainingData.render(examples, folder: folder, template: template)
                // Hold back about a fifth (at least one) to check the adapter on examples it didn't train on.
                let validationCount = rendered.count >= 5 ? max(1, rendered.count / 5) : 0
                let validation = validationCount > 0 ? Array(rendered.suffix(validationCount)) : rendered
                let training = validationCount > 0 ? Array(rendered.dropLast(validationCount)) : rendered
                let job = FineTuneJob(
                    modelFolder: folder, examples: training, validation: validation,
                    iterations: settings.0, learningRate: settings.1, rank: settings.2, layers: settings.3,
                    batchSize: min(2, training.count), outputFolder: AdapterStore.folder(for: adapterID)
                )
                for try await event in appModel.fineTuner.train(job) {
                    switch event {
                    case .loadingModel:
                        phase = .loading
                    case .step(let iteration, let total, let loss, let rate):
                        phase = .training(step: iteration + 1, total: total)
                        tokensPerSecond = rate
                        lossPoints.append(LossPoint(step: iteration + 1, loss: loss))
                    case .validation(let iteration, let loss):
                        validationPoints.append(LossPoint(step: iteration + 1, loss: loss))
                    case .saving:
                        phase = .saving
                    case .finished(let finalLoss, let completed):
                        let adapter = LoRAAdapter(
                            id: adapterID, name: name.trimmingCharacters(in: .whitespaces), baseModelID: model.id,
                            source: .trainedOnDevice(examples: examples.count, iterations: completed, finalLoss: finalLoss)
                        )
                        appModel.addAdapter(adapter, activate: true)
                        savedAdapter = adapter
                        phase = .done
                    }
                }
                if phase != .done {
                    // Stopped before anything was saved.
                    AdapterStore.delete(adapterID)
                    phase = .setup
                }
            } catch {
                AdapterStore.delete(adapterID)
                errorMessage = (error as? LocalizedError)?.errorDescription ?? "Training failed: \(error)"
                phase = .setup
            }
        }
    }
}

/// Edit one training example.
private struct ExampleEditor: View {
    @Environment(\.dismiss) private var dismiss
    @State var example: TrainingExample
    let onSave: (TrainingExample) -> Void

    var body: some View {
        NavigationStack {
            Form {
                Section("Message") {
                    TextField("What someone asks", text: $example.prompt, axis: .vertical)
                        .lineLimit(2...6)
                }
                Section("Reply you want") {
                    TextField("How the model should answer", text: $example.response, axis: .vertical)
                        .lineLimit(3...10)
                }
            }
            .navigationTitle("Example")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        onSave(example)
                        dismiss()
                    }
                    .disabled(example.prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                        || example.response.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
        .tint(Palette.ember)
    }
}

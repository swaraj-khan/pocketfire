import DesignSystem
import ModelHub
import SwiftUI

/// Everything about one adapter: turn it on, tune its strength, see what it was trained with, and
/// rename, export, retrain or delete it.
struct AdapterDetailView: View {
    @Environment(AppModel.self) private var appModel
    @Environment(\.dismiss) private var dismiss
    let adapterID: UUID
    let model: CatalogModel

    @State private var record: TrainingRecord?
    @State private var config: AdapterStore.ConfigSummary?
    @State private var size: Int64 = 0
    @State private var exportURL: URL?
    @State private var confirmDelete = false

    var body: some View {
        Group {
            if let adapter = appModel.adapter(id: adapterID) {
                content(adapter)
            } else {
                ContentUnavailableView("Adapter deleted", systemImage: "puzzlepiece.extension")
            }
        }
        .navigationTitle(appModel.adapter(id: adapterID)?.name ?? "Adapter")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: adapterID) { load() }
        .onDisappear {
            // An empty name would leave a blank row in the list.
            if var adapter = appModel.adapter(id: adapterID), adapter.name.trimmingCharacters(in: .whitespaces).isEmpty {
                adapter.name = "My adapter"
                appModel.updateAdapter(adapter)
            }
        }
    }

    private func content(_ adapter: LoRAAdapter) -> some View {
        Form {
            useSection(adapter)
            strengthSection(adapter)
            aboutSection(adapter)
            if adapter.isTrainedOnDevice {
                trainingSection(adapter)
                if let record, !record.examples.isEmpty {
                    examplesSection(record)
                }
            }
            actionsSection(adapter)
        }
        .tint(Palette.ember)
        .confirmationDialog("Delete \(adapter.name)?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                appModel.deleteAdapter(adapter)
                dismiss()
            }
        } message: {
            Text(adapter.isTrainedOnDevice
                 ? "Adapters trained on this iPhone can't be downloaded again."
                 : "You can download it again later.")
        }
    }

    // MARK: Sections

    private func useSection(_ adapter: LoRAAdapter) -> some View {
        Section {
            Toggle("Use with \(model.name)", isOn: Binding(
                get: { appModel.activeAdapter(for: model)?.id == adapter.id },
                set: { appModel.setActiveAdapter($0 ? adapter : nil, for: model) }
            ))
        } footer: {
            Text("When on, it applies to every chat with \(model.name). Only one adapter can be on at a time.")
        }
    }

    private func strengthSection(_ adapter: LoRAAdapter) -> some View {
        Section {
            VStack(alignment: .leading, spacing: 6) {
                LabeledContent("Strength") {
                    Text(adapter.effectiveStrength, format: .percent.precision(.fractionLength(0)))
                        .font(.pocketfireStat)
                }
                Slider(
                    value: Binding(
                        get: { adapter.effectiveStrength },
                        set: { value in
                            var updated = adapter
                            updated.strength = value
                            appModel.updateAdapter(updated)
                        }
                    ),
                    in: LoRAAdapter.strengthRange, step: 0.05
                ) {
                    Text("Strength")
                } minimumValueLabel: {
                    Text("Subtle").font(.caption2)
                } maximumValueLabel: {
                    Text("Full").font(.caption2)
                }
                .accessibilityValue(adapter.effectiveStrength.formatted(.percent.precision(.fractionLength(0))))
            }
        } footer: {
            Text("100% is how it was trained. Turn it down if replies all sound the same or ignore what you asked. Changes apply from the next reply.")
        }
    }

    private func aboutSection(_ adapter: LoRAAdapter) -> some View {
        Section("About") {
            TextField("Name", text: Binding(
                get: { adapter.name },
                set: { value in
                    var updated = adapter
                    updated.name = value
                    appModel.updateAdapter(updated)
                }
            ))
            LabeledContent("Made for", value: model.name)
            switch adapter.source {
            case .huggingFace(let repo):
                if let url = URL(string: "https://huggingface.co/\(repo)") {
                    LabeledContent("Source") {
                        Link(repo, destination: url).lineLimit(1).truncationMode(.middle)
                    }
                }
            case .trainedOnDevice:
                LabeledContent("Source", value: "Trained on this iPhone")
            }
            LabeledContent("Created", value: adapter.createdAt.formatted(date: .abbreviated, time: .shortened))
            LabeledContent("Size", value: ByteCountFormatter.string(fromByteCount: size, countStyle: .file))
            if let config {
                LabeledContent("Format", value: config.format)
                // Adapters trained here show these under Training.
                if record == nil {
                    if let rank = config.rank { LabeledContent("Rank", value: "\(rank)") }
                    if let layers = config.layers { LabeledContent("Layers", value: "Last \(layers)") }
                }
            }
        }
    }

    @ViewBuilder
    private func trainingSection(_ adapter: LoRAAdapter) -> some View {
        Section {
            if let record {
                LabeledContent("Examples", value: record.validationCount > 0
                    ? "\(record.examples.count) (\(record.validationCount) held back to check)"
                    : "\(record.examples.count)")
                LabeledContent("Steps", value: record.completedIterations == record.plannedIterations
                    ? "\(record.completedIterations)"
                    : "\(record.completedIterations) of \(record.plannedIterations)")
                LabeledContent("Passes over each example", value: TrainingPlan.passes(
                    steps: record.completedIterations, examples: record.examples.count
                ).formatted(.number.precision(.fractionLength(1))))
                LabeledContent("Learning rate", value: TrainingPlan.learningRateText(record.learningRate))
                LabeledContent("Rank", value: "\(record.rank)")
                LabeledContent("Layers trained", value: "Last \(record.layers)")
                if let duration = record.duration {
                    LabeledContent("Training time", value: Duration.seconds(duration).formatted(
                        .units(allowed: [.minutes, .seconds], width: .abbreviated)
                    ))
                }
                if let last = record.trainingLoss.last {
                    LabeledContent("Final loss", value: last.loss.formatted(.number.precision(.fractionLength(2))))
                }
                if let last = record.validationLoss.last {
                    LabeledContent("Final validation loss", value: last.loss.formatted(.number.precision(.fractionLength(2))))
                }
                if !record.trainingLoss.isEmpty {
                    LossChart(training: record.trainingLoss, validation: record.validationLoss, totalSteps: record.completedIterations)
                }
            } else if case .trainedOnDevice(let examples, let iterations, let finalLoss) = adapter.source {
                LabeledContent("Examples", value: "\(examples)")
                LabeledContent("Steps", value: "\(iterations)")
                if let finalLoss {
                    LabeledContent("Final loss", value: finalLoss.formatted(.number.precision(.fractionLength(2))))
                }
            }
        } header: {
            Text("Training")
        } footer: {
            if record == nil {
                Text("This adapter was trained before Pocketfire saved training details, so its examples and loss chart aren't available.")
            } else if let record, TrainingPlan.passes(steps: record.completedIterations, examples: record.examples.count) > TrainingPlan.memorizingPasses {
                Text("Each example was seen many times, so this adapter may repeat them whatever it's asked. Lower the strength, or train again with more examples and the automatic step count.")
            }
        }
    }

    private func examplesSection(_ record: TrainingRecord) -> some View {
        Section("Examples (\(record.examples.count))") {
            ForEach(record.examples) { example in
                NavigationLink {
                    ExampleDetailView(example: example)
                } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(example.prompt).lineLimit(2).foregroundStyle(Palette.textPrimary)
                        Text(example.response).lineLimit(2).font(.caption).foregroundStyle(Palette.textSecondary)
                    }
                }
            }
        }
    }

    private func actionsSection(_ adapter: LoRAAdapter) -> some View {
        Section {
            if let record, appModel.canFineTune(model) {
                NavigationLink {
                    FineTuneView(model: model, startingFrom: record, name: adapter.name)
                } label: {
                    Label("Train again with these examples", systemImage: "arrow.triangle.2.circlepath")
                }
            }
            if let exportURL {
                ShareLink(item: exportURL) {
                    Label("Export examples (JSONL)", systemImage: "square.and.arrow.up")
                }
            }
            Button("Delete adapter", systemImage: "trash", role: .destructive) { confirmDelete = true }
                .foregroundStyle(Palette.danger)
        } footer: {
            if record != nil {
                Text("Train again opens the trainer with these examples and settings, so you can add examples or change the steps. The new adapter is saved separately.")
            }
        }
    }

    // MARK: Loading

    private func load() {
        record = AdapterStore.trainingRecord(for: adapterID)
        config = AdapterStore.configSummary(for: adapterID)
        size = AdapterStore.size(of: adapterID)
        exportURL = record.flatMap { writeExport($0) }
    }

    /// Writes the examples as JSON Lines (`{"prompt", "completion"}`) to a temporary file to share.
    private func writeExport(_ record: TrainingRecord) -> URL? {
        guard !record.examples.isEmpty else { return nil }
        let lines = record.examples.compactMap { example -> String? in
            let object = ["prompt": example.prompt, "completion": example.response]
            guard let data = try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys, .withoutEscapingSlashes]) else { return nil }
            return String(decoding: data, as: UTF8.self)
        }
        let name = (appModel.adapter(id: adapterID)?.name ?? "adapter")
            .replacingOccurrences(of: "/", with: "-")
        let url = URL.temporaryDirectory.appending(path: "\(name) examples.jsonl")
        do {
            try Data((lines.joined(separator: "\n") + "\n").utf8).write(to: url, options: .atomic)
            return url
        } catch {
            return nil
        }
    }
}

/// One training example, in full.
private struct ExampleDetailView: View {
    let example: TrainingExample

    var body: some View {
        Form {
            Section("Message") {
                Text(example.prompt).textSelection(.enabled)
            }
            Section("Reply it learned") {
                Text(example.response).textSelection(.enabled)
            }
        }
        .navigationTitle("Example")
        .navigationBarTitleDisplayMode(.inline)
    }
}

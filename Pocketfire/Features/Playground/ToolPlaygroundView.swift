import DesignSystem
import ModelHub
import SwiftUI

/// Try tool calling: the model can call small functions that run on the iPhone (time, calculator,
/// device status, chat search, or a tool you make up) and use their results in its answer.
struct ToolPlaygroundView: View {
    @Environment(AppModel.self) private var appModel

    @State private var modelID: String?
    @State private var prompt = ""
    @State private var enabledTools: Set<String> = ["get_current_time", "calculate", "get_device_status", "search_chats"]
    @State private var useCustomTool = false
    @State private var customName = "get_weather"
    @State private var customDescription = "Gets today's weather for a city."
    @State private var customResponse = "Sunny, 24 °C, light wind from the west."
    @State private var steps: [Step] = []
    @State private var answer = ""
    @State private var runTask: Task<Void, Never>?
    @State private var status: String?
    @State private var errorMessage: String?
    @FocusState private var focused: Bool

    private static let suggestions = [
        "What time is it?",
        "What's 17.5% of 2,340?",
        "How's my battery doing?",
        "Find my chats about rent",
    ]

    /// One tool call and its result, in the order they happened.
    struct Step: Identifiable {
        let id = UUID()
        let name: String
        let arguments: String
        var result: String?
    }

    private var model: CatalogModel? {
        appModel.installedModels.first { $0.id == modelID } ?? appModel.defaultModel ?? appModel.installedModels.first
    }

    private var tools: [PlaygroundTool] {
        var tools = PlaygroundTool.builtIns(appModel: appModel).filter { enabledTools.contains($0.name) }
        let name = customName.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: " ", with: "_")
        if useCustomTool, !name.isEmpty {
            tools.append(.custom(name: name, description: customDescription, response: customResponse))
        }
        return tools
    }

    private var isRunning: Bool { runTask != nil }

    var body: some View {
        Form {
            if appModel.installedModels.isEmpty {
                Section {
                    ContentUnavailableView("No model downloaded", systemImage: "cpu", description: Text("Download a model to try tool calling."))
                }
            } else {
                setupSections
                resultSections
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle("Tool calling")
        .navigationBarTitleDisplayMode(.inline)
        .onDisappear { runTask?.cancel() }
    }

    @ViewBuilder
    private var setupSections: some View {
        Section {
            Picker("Model", selection: Binding(get: { model?.id }, set: { modelID = $0 })) {
                ForEach(appModel.installedModels) { model in
                    Text(model.name).tag(Optional(model.id))
                }
            }
        } footer: {
            Text("Tool calling works best with models trained for it, such as Qwen3. Small models sometimes answer without calling a tool.")
        }

        Section("Tools") {
            ForEach(PlaygroundTool.builtIns(appModel: appModel)) { tool in
                Toggle(isOn: Binding(
                    get: { enabledTools.contains(tool.name) },
                    set: { if $0 { enabledTools.insert(tool.name) } else { enabledTools.remove(tool.name) } }
                )) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(tool.name).font(.system(.subheadline, design: .monospaced))
                        Text(tool.description).font(.caption).foregroundStyle(Palette.textSecondary)
                    }
                }
            }
            Toggle("Add a made-up tool", isOn: $useCustomTool)
            if useCustomTool {
                labeledField("Name") {
                    TextField("get_weather", text: $customName)
                        .font(.system(.subheadline, design: .monospaced))
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }
                labeledField("What it does (the model reads this)") {
                    TextField("Gets today's weather for a city.", text: $customDescription, axis: .vertical)
                }
                labeledField("What it returns") {
                    TextField("Sunny, 24 °C", text: $customResponse, axis: .vertical)
                }
            }
        }

        Section {
            TextField("Ask something that needs a tool", text: $prompt, axis: .vertical)
                .lineLimit(2...5)
                .focused($focused)
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    ForEach(Self.suggestions, id: \.self) { suggestion in
                        Button(suggestion) { prompt = suggestion }
                            .font(.footnote)
                            .buttonStyle(.bordered)
                            .buttonBorderShape(.capsule)
                    }
                }
            }
            .scrollIndicators(.hidden)
            if isRunning {
                Button("Stop", systemImage: "stop.fill", role: .destructive) { runTask?.cancel() }
            } else {
                Button("Run", systemImage: "play.fill", action: run)
                    .disabled(prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || model == nil || tools.isEmpty)
            }
        } header: {
            Text("Prompt")
        }
    }

    @ViewBuilder
    private var resultSections: some View {
        if let status, isRunning {
            Section {
                HStack(spacing: 10) {
                    ProgressView()
                    Text(status).foregroundStyle(Palette.textSecondary)
                }
            }
        }
        if !steps.isEmpty {
            Section("Tool calls") {
                ForEach(steps) { step in
                    VStack(alignment: .leading, spacing: 6) {
                        Label(step.name, systemImage: "function")
                            .font(.system(.subheadline, design: .monospaced).weight(.semibold))
                            .foregroundStyle(Palette.ember)
                        Text(step.arguments)
                            .font(.system(.caption, design: .monospaced))
                            .textSelection(.enabled)
                        if let result = step.result {
                            Label {
                                Text(result).font(.system(.caption, design: .monospaced)).textSelection(.enabled)
                            } icon: {
                                Image(systemName: "arrow.turn.down.right")
                            }
                            .foregroundStyle(Palette.textSecondary)
                        }
                    }
                    .padding(.vertical, 2)
                }
            }
        }
        if !answer.isEmpty || errorMessage != nil {
            Section("Answer") {
                if let errorMessage {
                    Label(errorMessage, systemImage: "exclamationmark.triangle").foregroundStyle(Palette.danger)
                }
                if !answer.isEmpty {
                    Text(LocalizedStringKey(answer)).textSelection(.enabled)
                }
            }
        }
        if !isRunning, !answer.isEmpty, steps.isEmpty {
            Section {
                Text("The model answered without calling a tool.")
                    .font(.footnote)
                    .foregroundStyle(Palette.textSecondary)
            }
        }
    }

    private func labeledField(_ title: String, @ViewBuilder field: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.caption).foregroundStyle(Palette.textSecondary)
            field()
        }
    }

    private func run() {
        guard let model, !isRunning else { return }
        focused = false
        steps = []
        answer = ""
        errorMessage = nil
        status = "Thinking…"
        let request = appModel.scratchRequest(
            prompt: prompt.trimmingCharacters(in: .whitespacesAndNewlines), model: model,
            systemPrompt: "You are a helpful assistant running on the user's iPhone. Use the provided tools when they help answer. Today is {{date}}."
        )
        let tools = tools
        runTask = Task {
            do {
                for try await event in appModel.engine.runTools(request, tools: tools) {
                    switch event {
                    case .loadingModel:
                        status = "Loading \(model.name)…"
                    case .text(let text):
                        status = "Writing…"
                        answer = text
                    case .toolCall(let name, let arguments):
                        status = "Running \(name)…"
                        steps.append(Step(name: name, arguments: arguments))
                    case .toolResult(let name, let result):
                        if let index = steps.lastIndex(where: { $0.name == name && $0.result == nil }) {
                            steps[index].result = result
                        }
                        status = "Reading the result…"
                    case .finished:
                        break
                    }
                }
            } catch is CancellationError {
            } catch {
                errorMessage = error.localizedDescription
            }
            status = nil
            runTask = nil
        }
    }
}

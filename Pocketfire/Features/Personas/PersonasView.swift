import DesignSystem
import SwiftUI
import UniformTypeIdentifiers

/// Settings ▸ Personas: built-in and custom personas, with import and export of preset files.
struct PersonasView: View {
    @Environment(AppModel.self) private var appModel
    @State private var editing: Persona?
    @State private var showImporter = false
    @State private var importMessage: String?

    var body: some View {
        List {
            Section {
                ForEach(appModel.personas) { persona in
                    Button { editing = persona } label: { PersonaRow(persona: persona, appModel: appModel) }
                        .buttonStyle(.plain)
                }
                .onDelete { appModel.personas.remove(atOffsets: $0) }
                .onMove { appModel.personas.move(fromOffsets: $0, toOffset: $1) }
                Button("New persona", systemImage: "plus") {
                    editing = Persona(name: "", systemPrompt: "")
                }
            } header: {
                Text("Yours")
            } footer: {
                Text("Start a chat with a persona by pressing and holding the new chat button, or apply one in a chat's settings.")
            }

            Section("Built in") {
                ForEach(Persona.builtIns) { persona in
                    Button {
                        // Built-ins can't be changed; editing one makes an editable copy.
                        var copy = persona
                        copy.id = UUID()
                        copy.name = "\(persona.name) copy"
                        editing = copy
                    } label: {
                        PersonaRow(persona: persona, appModel: appModel)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(Palette.background)
        .navigationTitle("Personas")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Menu("Import and export", systemImage: "square.and.arrow.up.on.square") {
                    Button("Import from file", systemImage: "square.and.arrow.down") { showImporter = true }
                    ShareLink(
                        item: PersonaFile(personas: appModel.personas),
                        preview: SharePreview("Pocketfire Personas")
                    ) {
                        Label("Export my personas", systemImage: "square.and.arrow.up")
                    }
                    .disabled(appModel.personas.isEmpty)
                }
            }
            ToolbarItem(placement: .secondaryAction) { EditButton() }
        }
        .sheet(item: $editing) { persona in
            PersonaEditor(persona: persona) { saved in
                if let index = appModel.personas.firstIndex(where: { $0.id == saved.id }) {
                    appModel.personas[index] = saved
                } else {
                    appModel.personas.append(saved)
                }
            }
        }
        .fileImporter(isPresented: $showImporter, allowedContentTypes: [.json]) { result in
            importPersonas(from: result)
        }
        .alert(
            "Import personas",
            isPresented: Binding(get: { importMessage != nil }, set: { if !$0 { importMessage = nil } })
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(importMessage ?? "")
        }
    }

    private func importPersonas(from result: Result<URL, Error>) {
        do {
            let url = try result.get()
            let accessing = url.startAccessingSecurityScopedResource()
            defer { if accessing { url.stopAccessingSecurityScopedResource() } }
            let imported = try PersonaFile.decodePersonas(from: Data(contentsOf: url))
            appModel.personas += imported
            importMessage = imported.count == 1
                ? "Imported \u{201C}\(imported[0].name)\u{201D}."
                : "Imported \(imported.count) personas."
        } catch {
            importMessage = "That file isn't a Pocketfire persona file. (\(error.localizedDescription))"
        }
    }
}

private struct PersonaRow: View {
    let persona: Persona
    let appModel: AppModel

    private var detail: String {
        var parts: [String] = []
        if let modelID = persona.modelID {
            parts.append(appModel.catalog.model(id: modelID)?.name ?? modelID)
        }
        if persona.outputFormat != .text { parts.append(persona.outputFormat.title) }
        parts.append("Temp \(persona.temperature.formatted(.number.precision(.fractionLength(1))))")
        return parts.joined(separator: " · ")
    }

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: persona.symbol)
                .font(.title3)
                .foregroundStyle(Palette.ember)
                .frame(width: 30)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(persona.name)
                    .font(.pocketfireHeadline)
                    .foregroundStyle(Palette.textPrimary)
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(Palette.textSecondary)
            }
            Spacer()
        }
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}

/// Creates or edits one persona. Changes are only saved when the user taps Save.
struct PersonaEditor: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AppModel.self) private var appModel
    @State private var persona: Persona
    let onSave: (Persona) -> Void

    private static let maxTokenOptions = [256, 512, 1024, 2048, 4096]

    init(persona: Persona, onSave: @escaping (Persona) -> Void) {
        _persona = State(initialValue: persona)
        self.onSave = onSave
    }

    private var canSave: Bool {
        !persona.name.trimmingCharacters(in: .whitespaces).isEmpty
            && !persona.systemPrompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Name") {
                    TextField("e.g. Travel planner", text: $persona.name)
                    Picker("Icon", selection: $persona.symbol) {
                        ForEach(Persona.symbols, id: \.self) { symbol in
                            Image(systemName: symbol).tag(symbol)
                        }
                    }
                }
                Section {
                    TextField("You are…", text: $persona.systemPrompt, axis: .vertical)
                        .lineLimit(4...12)
                } header: {
                    Text("System prompt")
                } footer: {
                    Text("**{{date}}** is replaced with today's date. Short, specific instructions work best with small models.")
                }
                Section("Model and replies") {
                    Picker("Model", selection: $persona.modelID) {
                        Text("App default").tag(String?.none)
                        ForEach(appModel.catalog.models) { model in
                            Text(model.name).tag(Optional(model.id))
                        }
                    }
                    VStack(alignment: .leading) {
                        LabeledContent("Temperature") {
                            Text(persona.temperature, format: .number.precision(.fractionLength(1)))
                                .font(.pocketfireStat)
                        }
                        Slider(value: $persona.temperature, in: 0...2, step: 0.1)
                    }
                    Picker("Max reply length", selection: $persona.maxTokens) {
                        // Imported files may use a length that isn't one of the presets.
                        ForEach(Array(Set(Self.maxTokenOptions + [persona.maxTokens])).sorted(), id: \.self) {
                            Text("\($0) tokens").tag($0)
                        }
                    }
                    Picker("Reply format", selection: $persona.outputFormat) {
                        ForEach(OutputFormat.allCases) { Text($0.title).tag($0) }
                    }
                }
            }
            .tint(Palette.ember)
            .navigationTitle(persona.name.isEmpty ? "New persona" : persona.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        persona.name = persona.name.trimmingCharacters(in: .whitespaces)
                        onSave(persona)
                        dismiss()
                    }
                    .disabled(!canSave)
                }
            }
        }
    }
}

#Preview("Personas") {
    NavigationStack { PersonasView() }
        .environment(AppModel.preview())
        .tint(Palette.ember)
}

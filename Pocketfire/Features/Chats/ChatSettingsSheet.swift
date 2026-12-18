import DesignSystem
import SwiftUI

/// Per-chat options: title, system prompt and generation settings.
/// The values are saved with the chat and used by the MLX engine in Milestone 3.
struct ChatSettingsSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AppModel.self) private var appModel
    @State private var savedPersonaName: String?
    @AppStorage(Preferences.defaultSystemPromptKey) private var defaultSystemPrompt = Preferences.defaultSystemPrompt
    @Bindable var conversation: Conversation

    private static let maxTokenOptions = [256, 512, 1024, 2048, 4096]

    /// Edits the chat's own prompt; starts from the Settings default until the user changes it.
    private var systemPromptBinding: Binding<String> {
        Binding(
            get: { conversation.systemPrompt ?? defaultSystemPrompt },
            set: { conversation.systemPrompt = $0 == defaultSystemPrompt ? nil : $0 }
        )
    }

    private func saveAsPersona() {
        var base = conversation.personaName ?? conversation.title
        // "Tutor 2" → "Tutor", so the next copy is "Tutor 3", not "Tutor 2 2".
        if let range = base.range(of: #" \d+$"#, options: .regularExpression) {
            base.removeSubrange(range)
        }
        if base.trimmingCharacters(in: .whitespaces).isEmpty { base = "My persona" }
        // Avoid two personas with the same name: "Tutor", "Tutor 2", …
        let taken = Set(appModel.allPersonas.map(\.name))
        var name = base
        var number = 2
        while taken.contains(name) {
            name = "\(base) \(number)"
            number += 1
        }
        let persona = Persona(
            name: name,
            systemPrompt: conversation.systemPrompt ?? defaultSystemPrompt,
            modelID: conversation.modelID,
            temperature: conversation.temperature,
            maxTokens: conversation.maxTokens,
            outputFormat: conversation.outputFormat
        )
        appModel.personas.append(persona)
        conversation.personaName = persona.name
        savedPersonaName = persona.name
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Title") {
                    TextField("Chat title", text: $conversation.title)
                }

                Section {
                    Menu {
                        ForEach(appModel.allPersonas) { persona in
                            Button(persona.name, systemImage: persona.symbol) { conversation.apply(persona) }
                        }
                    } label: {
                        LabeledContent("Persona", value: conversation.personaName ?? "None")
                    }
                    Button("Save these settings as a persona", systemImage: "square.and.arrow.down") {
                        saveAsPersona()
                    }
                } header: {
                    Text("Persona")
                } footer: {
                    if let savedPersonaName {
                        Text("Saved as \u{201C}\(savedPersonaName)\u{201D}. Find it in Settings ▸ Personas.")
                    } else {
                        Text("A persona sets the prompt, model, temperature and reply format in one tap.")
                    }
                }

                Section {
                    TextField("System prompt", text: systemPromptBinding, axis: .vertical)
                        .lineLimit(3...8)
                    if conversation.systemPrompt != nil {
                        Button("Use default prompt", systemImage: "arrow.uturn.backward") {
                            conversation.systemPrompt = nil
                        }
                    }
                } header: {
                    Text("System prompt")
                } footer: {
                    Text(conversation.systemPrompt == nil
                         ? "Using the default from Settings."
                         : "This chat uses its own prompt.")
                }

                Section {
                    VStack(alignment: .leading, spacing: 6) {
                        LabeledContent("Temperature") {
                            Text(conversation.temperature, format: .number.precision(.fractionLength(2)))
                                .font(.pocketfireStat)
                        }
                        Slider(value: $conversation.temperature, in: 0...2, step: 0.1) {
                            Text("Temperature")
                        } minimumValueLabel: {
                            Text("Precise").font(.caption2)
                        } maximumValueLabel: {
                            Text("Creative").font(.caption2)
                        }
                        .accessibilityValue(conversation.temperature.formatted(.number.precision(.fractionLength(1))))
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        LabeledContent("Top-p") {
                            Text(conversation.topP, format: .number.precision(.fractionLength(2)))
                                .font(.pocketfireStat)
                        }
                        Slider(value: $conversation.topP, in: 0.05...1, step: 0.05) {
                            Text("Top-p")
                        } minimumValueLabel: {
                            Text("Narrow").font(.caption2)
                        } maximumValueLabel: {
                            Text("Wide").font(.caption2)
                        }
                        .accessibilityValue(conversation.topP.formatted(.number.precision(.fractionLength(2))))
                    }
                    Picker("Max reply length", selection: $conversation.maxTokens) {
                        ForEach(Array(Set(Self.maxTokenOptions + [conversation.maxTokens])).sorted(), id: \.self) { tokens in
                            Text("\(tokens) tokens").tag(tokens)
                        }
                    }
                    Picker("Reply format", selection: $conversation.outputFormat) {
                        ForEach(OutputFormat.allCases) { format in
                            Text(format.title).tag(format)
                        }
                    }
                    Button("Reset to defaults") {
                        conversation.temperature = Conversation.defaultTemperature
                        conversation.maxTokens = Conversation.defaultMaxTokens
                        conversation.topP = Conversation.defaultTopP
                    }
                    .disabled(
                        conversation.temperature == Conversation.defaultTemperature
                            && conversation.maxTokens == Conversation.defaultMaxTokens
                            && conversation.topP == Conversation.defaultTopP
                    )
                } header: {
                    Text("Generation")
                } footer: {
                    Text("Lower temperature gives focused, repeatable answers. Higher gives more varied ones. Top-p limits each word to the most likely choices: lower stays on topic, higher allows surprises. JSON formats ask the model for JSON and check each reply.")
                }
            }
            .tint(Palette.ember)
            .navigationTitle("Chat settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .onDisappear {
            if conversation.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                conversation.title = "New chat"
            }
        }
    }
}

#Preview("Chat settings") {
    ChatSettingsSheet(conversation: MockData.sampleConversations(modelID: nil)[0])
        .environment(AppModel.preview())
}

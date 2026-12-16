import DesignSystem
import SwiftUI

/// Per-chat options: title, system prompt and generation settings.
/// The values are saved with the chat and used by the MLX engine in Milestone 3.
struct ChatSettingsSheet: View {
    @Environment(\.dismiss) private var dismiss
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

    var body: some View {
        NavigationStack {
            Form {
                Section("Title") {
                    TextField("Chat title", text: $conversation.title)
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
                            Text(conversation.temperature, format: .number.precision(.fractionLength(1)))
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
                    Picker("Max reply length", selection: $conversation.maxTokens) {
                        ForEach(Self.maxTokenOptions, id: \.self) { tokens in
                            Text("\(tokens) tokens").tag(tokens)
                        }
                    }
                    Button("Reset to defaults") {
                        conversation.temperature = Conversation.defaultTemperature
                        conversation.maxTokens = Conversation.defaultMaxTokens
                    }
                    .disabled(
                        conversation.temperature == Conversation.defaultTemperature
                            && conversation.maxTokens == Conversation.defaultMaxTokens
                    )
                } header: {
                    Text("Generation")
                } footer: {
                    Text("Lower temperature gives focused, repeatable answers. Higher gives more varied ones.")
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
}

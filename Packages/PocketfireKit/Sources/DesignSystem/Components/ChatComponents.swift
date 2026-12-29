import SwiftUI

public enum BubbleRole: Sendable {
    case user
    case assistant
}

/// A chat message. User messages are right-aligned ember bubbles; assistant replies are full-width text.
public struct MessageBubble: View {
    let role: BubbleRole
    let text: String
    let isStreaming: Bool

    public init(role: BubbleRole, text: String, isStreaming: Bool = false) {
        self.role = role
        self.text = text
        self.isStreaming = isStreaming
    }

    public var body: some View {
        switch role {
        case .user:
            HStack {
                Spacer(minLength: 48)
                Text(text)
                    .foregroundStyle(.white)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(Palette.emberDeep, in: .rect(cornerRadius: 18, style: .continuous))
                    .textSelection(.enabled)
            }
            .accessibilityLabel("You said: \(text)")
        case .assistant:
            VStack(alignment: .leading, spacing: 6) {
                if text.isEmpty && isStreaming {
                    EmberPulse()
                        .transition(.opacity)
                } else {
                    Text(LocalizedStringKey(text))
                        .foregroundStyle(Palette.textPrimary)
                        .textSelection(.enabled)
                        .transition(.opacity)
                }
            }
            .animation(.easeOut(duration: 0.2), value: text.isEmpty)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            .accessibilityLabel(isStreaming ? "Pocketfire is replying" : "Pocketfire said: \(text)")
        }
    }
}

/// "Thinking" indicator: three embers that glow in turn. Static when Reduce Motion is on.
public struct EmberPulse: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var phase = 0

    public init() {}

    public var body: some View {
        HStack(spacing: 6) {
            ForEach(0..<3, id: \.self) { index in
                Circle()
                    .fill(Palette.ember)
                    .frame(width: 8, height: 8)
                    .opacity(reduceMotion ? 0.7 : (phase == index ? 1 : 0.3))
                    .scaleEffect(reduceMotion ? 1 : (phase == index ? 1.2 : 0.9))
            }
        }
        .padding(.vertical, 6)
        .task {
            guard !reduceMotion else { return }
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(350))
                withAnimation(.easeInOut(duration: 0.3)) { phase = (phase + 1) % 3 }
            }
        }
        .accessibilityLabel("Thinking")
    }
}

/// The message composer: one rounded card with the message on top and the controls underneath.
/// Attachments (rendered by the app through `attachments`) sit above the text inside the card.
public struct Composer<Attachments: View, Accessory: View>: View {
    @Binding var text: String
    let placeholder: String
    let isGenerating: Bool
    /// Allows sending with no text, e.g. when only a file is attached.
    let hasAttachments: Bool
    /// False while an attachment is still being read.
    let isReady: Bool
    let onSend: () -> Void
    let onStop: () -> Void
    let onAttach: (() -> Void)?
    let isInputEnabled: Bool
    let accessory: Accessory
    let attachments: Attachments

    @FocusState private var isFocused: Bool

    public init(
        text: Binding<String>,
        placeholder: String = "Message Pocketfire",
        isGenerating: Bool,
        hasAttachments: Bool = false,
        isReady: Bool = true,
        onSend: @escaping () -> Void,
        onStop: @escaping () -> Void,
        onAttach: (() -> Void)? = nil,
        isInputEnabled: Bool = true,
        @ViewBuilder accessory: () -> Accessory = { EmptyView() },
        @ViewBuilder attachments: () -> Attachments
    ) {
        _text = text
        self.placeholder = placeholder
        self.isGenerating = isGenerating
        self.hasAttachments = hasAttachments
        self.isReady = isReady
        self.onSend = onSend
        self.onStop = onStop
        self.onAttach = onAttach
        self.isInputEnabled = isInputEnabled
        self.accessory = accessory()
        self.attachments = attachments()
    }

    private var canSend: Bool {
        isInputEnabled && isReady && (hasAttachments || !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            attachments

            Group {
                if isInputEnabled || text.isEmpty {
                    TextField(placeholder, text: $text, axis: .vertical)
                        .lineLimit(1...8)
                        .focused($isFocused)
                        .disabled(!isInputEnabled)
                } else {
                    // Keep the same height limit and follow the latest words without a caret.
                    Text(text).lineLimit(8).hidden()
                        .frame(maxWidth: .infinity)
                        .overlay {
                            ScrollView {
                                Text(text).frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .defaultScrollAnchor(.bottom)
                        }
                }
            }
            .foregroundStyle(Palette.textPrimary)
            .padding(.horizontal, 4)
            .padding(.top, 4)

            HStack(spacing: 10) {
                if let onAttach {
                    Button(action: onAttach) {
                        Image(systemName: "plus")
                            .font(.system(size: 17, weight: .medium))
                            .foregroundStyle(Palette.textPrimary)
                            .frame(width: 34, height: 34)
                            .overlay(Circle().strokeBorder(Palette.separator, lineWidth: 1))
                            .contentShape(.circle)
                    }
                    .buttonStyle(.plain)
                    .disabled(!isInputEnabled)
                    .accessibilityLabel("Add photos or files")
                }
                Spacer(minLength: 0)
                accessory
                sendOrStop
            }
        }
        .padding(.horizontal, 12)
        .padding(.top, 10)
        .padding(.bottom, 10)
        .background(Palette.surface, in: .rect(cornerRadius: 26, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 26, style: .continuous)
                .strokeBorder(Palette.separator, lineWidth: 0.5)
        )
        .shadow(color: .black.opacity(0.06), radius: 10, y: 2)
        // Tapping anywhere on the card (not just the text line) starts typing.
        .contentShape(.rect(cornerRadius: 26))
        .onTapGesture { if isInputEnabled { isFocused = true } }
        .onChange(of: isInputEnabled) { _, enabled in
            if !enabled { isFocused = false }
        }
        .padding(.horizontal, 10)
        .padding(.top, 6)
        .padding(.bottom, 6)
        .background(
            LinearGradient(
                colors: [Palette.background.opacity(0), Palette.background],
                startPoint: .top, endPoint: .init(x: 0.5, y: 0.3)
            )
        )
        .sensoryFeedback(.impact(weight: .light), trigger: isGenerating)
    }

    @ViewBuilder
    private var sendOrStop: some View {
        Group {
            if isGenerating {
                Button(action: onStop) {
                    Image(systemName: "stop.fill")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(Palette.background)
                        .frame(width: 34, height: 34)
                        .background(Palette.textPrimary, in: .circle)
                }
                .accessibilityLabel("Stop")
            } else {
                Button(action: onSend) {
                    Image(systemName: "arrow.up")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(canSend ? .white : Palette.textSecondary)
                        .frame(width: 34, height: 34)
                        .background(canSend ? Palette.emberDeep : Palette.surfaceRaised, in: .circle)
                }
                .disabled(!canSend)
                .accessibilityLabel("Send")
            }
        }
        .buttonStyle(.plain)
        .animation(.snappy(duration: 0.2), value: isGenerating)
        .animation(.snappy(duration: 0.2), value: canSend)
    }
}

extension Composer where Attachments == EmptyView, Accessory == EmptyView {
    public init(
        text: Binding<String>, placeholder: String = "Message Pocketfire", isGenerating: Bool,
        onSend: @escaping () -> Void, onStop: @escaping () -> Void, onAttach: (() -> Void)? = nil
    ) {
        self.init(
            text: text, placeholder: placeholder, isGenerating: isGenerating,
            onSend: onSend, onStop: onStop, onAttach: onAttach
        ) { EmptyView() }
    }
}

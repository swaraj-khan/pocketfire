import DesignSystem
import ModelHub
import SwiftUI

/// Type text and see how a model splits it into tokens, with each token's id.
struct TokenizerPlaygroundView: View {
    @Environment(AppModel.self) private var appModel
    let model: CatalogModel

    @State private var text = "Pocketfire runs language models on your iPhone. Ünïcödé, emoji 🔥 and code `let x = 42` tokenize differently."
    @State private var tokens: [PromptTools.Token] = []
    @State private var showIDs = false
    @State private var errorMessage: String?

    var body: some View {
        Form {
            Section("Text") {
                TextField("Type something", text: $text, axis: .vertical)
                    .lineLimit(3...10)
            }
            Section {
                if let errorMessage {
                    Label(errorMessage, systemImage: "exclamationmark.triangle")
                        .foregroundStyle(Palette.warning)
                } else {
                    LabeledContent("Tokens", value: tokens.count.formatted())
                    LabeledContent("Characters", value: text.count.formatted())
                    if !tokens.isEmpty {
                        LabeledContent(
                            "Characters per token",
                            value: (Double(text.count) / Double(tokens.count)).formatted(.number.precision(.fractionLength(1)))
                        )
                    }
                }
            } header: {
                Text("Count")
            } footer: {
                Text("Pocketfire estimates about 4 characters per token for English. Other languages and code often use more tokens.")
            }
            if !tokens.isEmpty {
                Section {
                    Toggle("Show token ids", isOn: $showIDs)
                    FlowLayout(spacing: 4) {
                        ForEach(tokens) { token in
                            TokenChip(token: token, showID: showIDs)
                        }
                    }
                    .padding(.vertical, 4)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(tokens.count) tokens")
                    .accessibilityValue(tokens.prefix(50).map(\.text).joined(separator: ", "))
                } header: {
                    Text("Tokens")
                } footer: {
                    Text("␣ is a space and ↵ a new line. � is part of a character, such as an emoji, that spans several tokens. Colors alternate so you can see where each token starts.")
                }
            }
        }
        .navigationTitle("Tokenizer")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: text) { await tokenize() }
    }

    private func tokenize() async {
        // Wait for typing to pause.
        guard (try? await Task.sleep(for: .milliseconds(200))) != nil else { return }
        do {
            tokens = try await PromptTools.tokenize(text, folder: appModel.modelStore.folder(for: model.id))
            errorMessage = nil
        } catch {
            tokens = []
            errorMessage = error.localizedDescription
        }
    }
}

private struct TokenChip: View {
    let token: PromptTools.Token
    let showID: Bool

    /// Spaces and new lines made visible.
    private var visibleText: String {
        token.text.replacingOccurrences(of: " ", with: "␣").replacingOccurrences(of: "\n", with: "↵")
    }

    var body: some View {
        VStack(spacing: 1) {
            Text(visibleText.isEmpty ? "∅" : visibleText)
                .font(.system(.callout, design: .monospaced))
                .foregroundStyle(Palette.textPrimary)
            if showID {
                Text(token.tokenID, format: .number.grouping(.never))
                    .font(.system(.caption2, design: .monospaced))
                    .foregroundStyle(Palette.textSecondary)
            }
        }
        .padding(.horizontal, 4)
        .padding(.vertical, 2)
        .background(
            (token.id.isMultiple(of: 2) ? Palette.ember : Palette.amber).opacity(0.2),
            in: .rect(cornerRadius: 4)
        )
    }
}

/// Lays children out left to right, wrapping onto new lines.
struct FlowLayout: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(width: proposal.width ?? .infinity, subviews: subviews)
        let width = rows.map(\.width).max() ?? 0
        let height = rows.reduce(0) { $0 + $1.height } + spacing * CGFloat(max(rows.count - 1, 0))
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in arrange(width: bounds.width, subviews: subviews) {
            var x = bounds.minX
            for index in row.indices {
                let size = subviews[index].sizeThatFits(.unspecified)
                subviews[index].place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
            y += row.height + spacing
        }
    }

    private struct Row {
        var indices: [Int] = []
        var width: CGFloat = 0
        var height: CGFloat = 0
    }

    private func arrange(width: CGFloat, subviews: Subviews) -> [Row] {
        var rows: [Row] = [Row()]
        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(.unspecified)
            let needed = rows[rows.count - 1].indices.isEmpty ? size.width : rows[rows.count - 1].width + spacing + size.width
            if needed > width, !rows[rows.count - 1].indices.isEmpty {
                rows.append(Row())
            }
            var row = rows[rows.count - 1]
            row.width = row.indices.isEmpty ? size.width : row.width + spacing + size.width
            row.height = max(row.height, size.height)
            row.indices.append(index)
            rows[rows.count - 1] = row
        }
        return rows.filter { !$0.indices.isEmpty }
    }
}

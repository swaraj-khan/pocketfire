import DesignSystem
import SwiftUI

struct ChatsListView: View {
    @Environment(AppModel.self) private var appModel
    @State private var path: [Conversation.ID] = []
    @State private var searchText = ""
    @State private var renameTarget: Conversation?
    @State private var renameText = ""

    /// A titled group of chats in the list.
    private struct ChatSection: Identifiable {
        let id: String
        let title: LocalizedStringKey
        let conversations: [Conversation]
    }

    /// Chats matching the search, most recent first.
    private var visibleConversations: [Conversation] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        return appModel.conversations
            .filter { conversation in
                query.isEmpty
                    || conversation.title.localizedStandardContains(query)
                    || conversation.messages.contains { $0.text.localizedStandardContains(query) }
            }
            .sorted { $0.updatedAt > $1.updatedAt }
    }

    /// Pinned chats first, then Today / Yesterday / Previous 7 days / Older. Empty sections are omitted.
    private var sections: [ChatSection] {
        let calendar = Calendar.current
        let startOfToday = calendar.startOfDay(for: .now)
        let weekAgo = calendar.date(byAdding: .day, value: -7, to: startOfToday) ?? startOfToday

        var pinned: [Conversation] = [], today: [Conversation] = [], yesterday: [Conversation] = []
        var week: [Conversation] = [], older: [Conversation] = []
        for conversation in visibleConversations {
            let date = conversation.updatedAt
            if conversation.pinned {
                pinned.append(conversation)
            } else if calendar.isDateInToday(date) {
                today.append(conversation)
            } else if calendar.isDateInYesterday(date) {
                yesterday.append(conversation)
            } else if date >= weekAgo {
                week.append(conversation)
            } else {
                older.append(conversation)
            }
        }
        return [
            ChatSection(id: "pinned", title: "Pinned", conversations: pinned),
            ChatSection(id: "today", title: "Today", conversations: today),
            ChatSection(id: "yesterday", title: "Yesterday", conversations: yesterday),
            ChatSection(id: "week", title: "Previous 7 days", conversations: week),
            ChatSection(id: "older", title: "Older", conversations: older),
        ].filter { !$0.conversations.isEmpty }
    }

    var body: some View {
        NavigationStack(path: $path) {
            content
                .navigationTitle("Chats")
                .searchable(text: $searchText, prompt: "Search chats")
                .toolbar {
                    ToolbarItem(placement: .primaryAction) {
                        Button("New chat", systemImage: "square.and.pencil") { startNewChat() }
                    }
                }
                .navigationDestination(for: Conversation.ID.self) { id in
                    if let conversation = appModel.conversation(id: id) {
                        ChatView(conversation: conversation)
                    } else {
                        ContentUnavailableView("Chat deleted", systemImage: "trash")
                    }
                }
                .alert("Rename chat", isPresented: renameAlertBinding) {
                    TextField("Title", text: $renameText)
                    Button("Cancel", role: .cancel) {}
                    Button("Rename", action: commitRename)
                }
        }
        .onChange(of: appModel.newChatRequest, initial: true) { _, request in
            guard let request else { return }
            appModel.newChatRequest = nil
            startNewChat(prompt: request.prompt, attachments: request.attachments)
        }
    }

    @ViewBuilder
    private var content: some View {
        if appModel.conversations.isEmpty {
            ContentUnavailableView {
                Label("No chats yet", systemImage: "bubble.left.and.bubble.right")
            } description: {
                Text("Start a conversation. It runs entirely on this iPhone.")
            } actions: {
                Button("New chat") { startNewChat() }
                    .buttonStyle(.borderedProminent)
            }
            .background(Palette.background)
        } else if visibleConversations.isEmpty {
            ContentUnavailableView.search(text: searchText)
        } else {
            List {
                ForEach(sections) { section in
                    Section(section.title) {
                        ForEach(section.conversations) { conversation in
                            row(conversation)
                        }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(Palette.background)
        }
    }

    private func row(_ conversation: Conversation) -> some View {
        NavigationLink(value: conversation.id) {
            ConversationRow(conversation: conversation)
        }
        .listRowBackground(Palette.surface)
        .swipeActions(edge: .leading) {
            Button(
                conversation.pinned ? "Unpin" : "Pin",
                systemImage: conversation.pinned ? "pin.slash" : "pin"
            ) {
                withAnimation { conversation.pinned.toggle() }
            }
            .tint(Palette.amber)
        }
        .swipeActions(edge: .trailing) {
            Button("Delete", systemImage: "trash", role: .destructive) {
                withAnimation { appModel.deleteConversation(conversation) }
            }
        }
        .contextMenu {
            Button("Rename", systemImage: "pencil") {
                renameText = conversation.title
                renameTarget = conversation
            }
            Button(
                conversation.pinned ? "Unpin" : "Pin",
                systemImage: conversation.pinned ? "pin.slash" : "pin"
            ) {
                withAnimation { conversation.pinned.toggle() }
            }
            ShareLink(
                item: conversation.markdownTranscript(modelName: modelName(for: conversation)),
                subject: Text(conversation.title),
                preview: SharePreview(conversation.title)
            ) {
                Label("Export as Markdown", systemImage: "square.and.arrow.up")
            }
            .disabled(conversation.messages.isEmpty)
            Divider()
            Button("Delete", systemImage: "trash", role: .destructive) {
                withAnimation { appModel.deleteConversation(conversation) }
            }
        }
    }

    private func modelName(for conversation: Conversation) -> String? {
        (conversation.modelID.flatMap(appModel.catalog.model(id:)) ?? appModel.defaultModel)?.name
    }

    private var renameAlertBinding: Binding<Bool> {
        Binding(get: { renameTarget != nil }, set: { if !$0 { renameTarget = nil } })
    }

    private func commitRename() {
        let title = renameText.trimmingCharacters(in: .whitespacesAndNewlines)
        if let renameTarget, !title.isEmpty {
            renameTarget.title = title
        }
        renameTarget = nil
    }

    private func startNewChat(prompt: String? = nil, attachments: [Attachment] = []) {
        let conversation = appModel.newConversation()
        conversation.pendingDraft = prompt
        conversation.pendingAttachments = attachments
        searchText = ""
        path = [conversation.id]
    }
}

private struct ConversationRow: View {
    let conversation: Conversation

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                if conversation.pinned {
                    Image(systemName: "pin.fill")
                        .font(.caption)
                        .foregroundStyle(Palette.ember)
                        .accessibilityLabel("Pinned")
                }
                Text(conversation.title)
                    .font(.pocketfireHeadline)
                    .foregroundStyle(Palette.textPrimary)
                    .lineLimit(1)
                Spacer()
                Text(conversation.updatedAt, format: .relative(presentation: .named))
                    .font(.caption)
                    .foregroundStyle(Palette.textSecondary)
            }
            Text(conversation.preview)
                .font(.subheadline)
                .foregroundStyle(Palette.textSecondary)
                .lineLimit(2)
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }
}

#Preview("Chats") {
    ChatsListView()
        .environment(AppModel.preview())
        .tint(Palette.ember)
}

#Preview("Chats · empty") {
    ChatsListView()
        .environment(AppModel())
        .tint(Palette.ember)
}

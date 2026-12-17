import DesignSystem
import SwiftUI

struct ChatsListView: View {
    @Environment(AppModel.self) private var appModel
    @Environment(\.scenePhase) private var scenePhase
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
                    // Locked chats are only found by title, so search can't reveal what's inside them.
                    || (!conversation.isLocked && conversation.messages.contains { $0.text.localizedStandardContains(query) })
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
                        // Tap for a new chat; press and hold for a temporary one.
                        Menu {
                            Button("New chat", systemImage: "square.and.pencil") { startNewChat() }
                            Button("New temporary chat", systemImage: "timer") { startNewChat(ephemeral: true) }
                            Menu("With persona", systemImage: "person.crop.circle") {
                                ForEach(appModel.allPersonas) { persona in
                                    Button(persona.name, systemImage: persona.symbol) { startNewChat(persona: persona) }
                                }
                            }
                        } label: {
                            Label("New chat", systemImage: "square.and.pencil")
                        } primaryAction: {
                            startNewChat()
                        }
                    }
                }
                .navigationDestination(for: Conversation.ID.self) { id in
                    if let conversation = appModel.conversation(id: id) {
                        LockedChatGate(conversation: conversation)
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
        .onChange(of: path) { old, new in
            // A temporary chat is deleted as soon as the user navigates away from it.
            for id in Set(old).subtracting(new) {
                appModel.discardIfEphemeral(id)
            }
        }
        .onChange(of: scenePhase) { _, phase in
            // Close locked chats when leaving the app, so they ask for Face ID again.
            if phase == .background {
                path.removeAll { id in appModel.conversation(id: id)?.isLocked == true }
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

    @ViewBuilder
    private func rowLink(_ conversation: Conversation) -> some View {
        if conversation.isLocked {
            // Locked chats ask for Face ID before they're pushed.
            Button {
                Task {
                    if await appModel.lock.unlockChat(conversation.id) { path.append(conversation.id) }
                }
            } label: {
                HStack {
                    ConversationRow(conversation: conversation)
                    Image(systemName: "chevron.right")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.tertiary)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
        } else {
            NavigationLink(value: conversation.id) {
                ConversationRow(conversation: conversation)
            }
        }
    }

    private func row(_ conversation: Conversation) -> some View {
        rowLink(conversation)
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
            Button(
                conversation.isLocked ? "Unlock chat" : "Lock chat",
                systemImage: conversation.isLocked ? "lock.open" : "lock"
            ) {
                toggleLock(conversation)
            }
            .disabled(!appModel.lock.isAvailable)
            if !conversation.isLocked {
                ShareLink(
                    item: conversation.markdownTranscript(modelName: modelName(for: conversation)),
                    subject: Text(conversation.title),
                    preview: SharePreview(conversation.title)
                ) {
                    Label("Export as Markdown", systemImage: "square.and.arrow.up")
                }
                .disabled(conversation.messages.isEmpty)
            }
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

    /// Locking needs no prompt; unlocking (removing the lock) asks for Face ID first.
    private func toggleLock(_ conversation: Conversation) {
        Task {
            if conversation.isLocked {
                guard await appModel.lock.authenticate(reason: "Remove the lock from this chat") else { return }
                withAnimation { conversation.isLocked = false }
            } else {
                withAnimation { conversation.isLocked = true }
                appModel.lock.relock(chat: conversation.id)
            }
        }
    }

    private func startNewChat(
        prompt: String? = nil, attachments: [Attachment] = [], ephemeral: Bool = false, persona: Persona? = nil
    ) {
        let conversation = appModel.newConversation(ephemeral: ephemeral)
        if let persona {
            conversation.apply(persona)
            conversation.title = persona.name
        }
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
                if conversation.isLocked {
                    Image(systemName: "lock.fill")
                        .font(.caption)
                        .foregroundStyle(Palette.textSecondary)
                        .accessibilityLabel("Locked")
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
            Text(conversation.isLocked ? "Locked with Face ID" : conversation.preview)
                .font(.subheadline)
                .foregroundStyle(Palette.textSecondary)
                .lineLimit(2)
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }
}

/// Shows a chat only if it isn't locked, or has been unlocked this session. Covers every way of
/// reaching a chat (list, Shortcuts, restored navigation), not just taps in the list.
private struct LockedChatGate: View {
    @Environment(AppModel.self) private var appModel
    let conversation: Conversation

    var body: some View {
        if !conversation.isLocked || appModel.lock.isChatUnlocked(conversation.id) {
            ChatView(conversation: conversation)
        } else {
            ContentUnavailableView {
                Label("Locked chat", systemImage: "lock.fill")
            } description: {
                Text("Use \(appModel.lock.methodName) to open this chat.")
            } actions: {
                Button("Unlock") {
                    Task { _ = await appModel.lock.unlockChat(conversation.id) }
                }
                .buttonStyle(.borderedProminent)
            }
            .background(Palette.background)
        }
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

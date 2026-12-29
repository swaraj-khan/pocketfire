import DesignSystem
import ModelHub
import PhotosUI
import SwiftUI
import VoiceComposer

struct ChatView: View {
    @Environment(AppModel.self) private var appModel
    @AppStorage(Preferences.showGenerationStatsKey) private var showGenerationStats = true
    @AppStorage(Preferences.defaultSystemPromptKey) private var defaultSystemPrompt = Preferences.defaultSystemPrompt
    let conversation: Conversation

    @State private var draft = ""
    @StateObject private var dictation = DictationSession()
    @State private var streamTask: Task<Void, Never>?
    @State private var streamingMessageID: ChatMessage.ID?
    @State private var showModelPicker = false
    @State private var showChatSettings = false
    @State private var inspectedRequest: InspectedRequest?
    @State private var draftAttachments: [DraftAttachment] = []
    @State private var showAttachSheet = false
    /// The picker chosen in the attach sheet, opened once the sheet has closed.
    @State private var pendingSource: AttachSource?
    @State private var showCamera = false
    @State private var showScanner = false
    @State private var showPhotoPicker = false
    @State private var showFileImporter = false
    @State private var pickedPhotos: [PhotosPickerItem] = []
    @State private var attachmentError: String?
    /// Set while the engine loads a model into memory before the first token.
    @State private var loadingModelName: String?
    @State private var replyError: String?
    /// The user message being edited. Sending creates a new branch from it instead of replacing it.
    @State private var editingMessageID: ChatMessage.ID?
    /// The reply being reported, while the reasons to pick from are showing.
    @State private var reportedMessage: ChatMessage?
    @State private var reportEmail: SupportEmail?

    private var isDictating: Bool { dictation.state != .idle }
    private var isGenerating: Bool { streamingMessageID != nil }

    /// The chat's own model if it's still installed, otherwise the app default.
    private var activeModel: CatalogModel? {
        if let id = conversation.modelID,
           let model = appModel.installedModels.first(where: { $0.id == id }) {
            return model
        }
        return appModel.defaultModel ?? appModel.installedModels.first
    }

    /// The system prompt this chat sends to the engine, with placeholders like `{{date}}` filled in.
    private var effectiveSystemPrompt: String {
        let prompt = SystemPrompt.render(conversation.systemPrompt ?? defaultSystemPrompt)
        guard let instruction = conversation.outputFormat.instruction else { return prompt }
        return prompt + "\n\n" + instruction
    }

    var body: some View {
        messageList
            .animation(.smooth(duration: 0.3), value: conversation.messages.isEmpty)
            .background(Palette.background)
            .navigationBarTitleDisplayMode(.inline)
            .safeAreaInset(edge: .top) {
                VStack(spacing: 6) {
                    if conversation.isEphemeral { ephemeralBanner }
                    DeviceStatusBanner(
                        health: appModel.health,
                        isLongGeneration: isGenerating || conversation.maxTokens >= 2048,
                        reducedContext: activeModel.flatMap {
                            appModel.isContextReduced(for: $0) ? appModel.contextTokens(for: $0) : nil
                        }
                    )
                }
            }
            .toolbar {
                ToolbarItem(placement: .principal) { modelPill.disabled(isDictating) }
                ToolbarItem(placement: .primaryAction) { chatMenu.disabled(isDictating) }
            }
            .safeAreaInset(edge: .bottom) {
                VStack(spacing: 6) {
                    // Sits just above the composer, where the chat already leaves room as replies stream.
                    if isGenerating {
                        GenerationStatusBar()
                            .transition(.opacity)
                    }
                    composer
                }
                .animation(.smooth(duration: 0.25), value: isGenerating)
            }
            .sheet(isPresented: $showAttachSheet, onDismiss: openPendingSource) {
                AttachSheet { pendingSource = $0 }
            }
            .fullScreenCover(isPresented: $showCamera) {
                CameraPicker { image in
                    addAttachment(kind: .image, name: "Photo") { try await AttachmentReader.readImage(image) }
                }
                .ignoresSafeArea()
            }
            .fullScreenCover(isPresented: $showScanner) {
                DocumentScanner { pages in
                    let name = "Scan \(Date.now.formatted(date: .abbreviated, time: .shortened))"
                    addAttachment(kind: .document, name: name) { try await AttachmentReader.readScan(pages, name: name) }
                }
                .ignoresSafeArea()
            }
            .photosPicker(
                isPresented: $showPhotoPicker, selection: $pickedPhotos,
                maxSelectionCount: 5, matching: .images, photoLibrary: .shared()
            )
            .onChange(of: pickedPhotos) { _, items in
                guard !items.isEmpty else { return }
                pickedPhotos = []
                for item in items {
                    addAttachment(kind: .image, name: "Photo") {
                        guard let data = try await item.loadTransferable(type: Data.self) else {
                            throw AttachmentReader.ReadError.unreadable("this photo")
                        }
                        return try await AttachmentReader.readImage(data: data)
                    }
                }
            }
            .fileImporter(
                isPresented: $showFileImporter,
                allowedContentTypes: AttachmentReader.fileTypes,
                allowsMultipleSelection: true
            ) { result in
                switch result {
                case .success(let urls):
                    for url in urls {
                        let isImage = AttachmentReader.isImage(url)
                        addAttachment(kind: isImage ? .image : .document, name: url.lastPathComponent) {
                            try await AttachmentReader.read(fileAt: url)
                        }
                    }
                case .failure(let error):
                    attachmentError = error.localizedDescription
                }
            }
            .sheet(isPresented: $showModelPicker) {
                ModelPickerSheet(selectedID: activeModel?.id) { model in
                    conversation.modelID = model.id
                }
            }
            .sheet(isPresented: $showChatSettings) {
                ChatSettingsSheet(conversation: conversation)
            }
            .sheet(item: $inspectedRequest) { PromptInspectorView(request: $0.request) }
            .alert(
                "Couldn't attach",
                isPresented: Binding(get: { attachmentError != nil }, set: { if !$0 { attachmentError = nil } })
            ) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(attachmentError ?? "")
            }
            .alert(
                "Couldn't reply",
                isPresented: Binding(get: { replyError != nil }, set: { if !$0 { replyError = nil } })
            ) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(replyError ?? "")
            }
            .confirmationDialog(
                "Why are you reporting this reply?",
                isPresented: Binding(get: { reportedMessage != nil }, set: { if !$0 { reportedMessage = nil } }),
                titleVisibility: .visible,
                presenting: reportedMessage
            ) { message in
                ForEach(ReportReason.allCases) { reason in
                    Button(reason.rawValue) {
                        // Replies saved before the model was recorded fall back to the chat's model.
                        reportEmail = .report(reason, modelID: message.modelID ?? activeModel?.id)
                    }
                }
                Button("Cancel", role: .cancel) {}
            } message: { _ in
                Text("This opens an email to Pocketfire support with the reason, model and app version. Nothing from your chat is added. To share the reply, copy it first and paste it into the email.")
            }
            .supportEmail($reportEmail)
            .onAppear(perform: takePendingDraft)
            .onChange(of: conversation.pendingDraft) { takePendingDraft() }
            .onChange(of: conversation.pendingAttachments) { takePendingDraft() }
            .onDisappear(perform: stop)
    }

    /// The message box, with the editing notice and attachment tiles above the text field.
    private var composer: some View {
        Composer(
            text: dictation.state.preview(in: draft).map { .constant($0) } ?? $draft,
            isGenerating: isGenerating,
            hasAttachments: !draftAttachments.isEmpty,
            isReady: draftAttachments.allSatisfy { $0.attachment != nil },
            onSend: send,
            onStop: stop,
            onAttach: { showAttachSheet = true },
            isInputEnabled: !isDictating,
            accessory: { ChatDictationButton(session: dictation, draft: $draft) }
        ) {
            if editingMessageID != nil {
                HStack {
                    Label("Editing message · sends as a new version", systemImage: "arrow.triangle.branch")
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(Palette.textSecondary)
                    Spacer()
                    Button("Cancel") { cancelEdit() }
                        .disabled(isDictating)
                        .font(.footnote.weight(.semibold))
                }
                .padding(.top, 6)
            }
            if !imagePresets.isEmpty {
                imagePresetBar
            }
            if !draftAttachments.isEmpty {
                ScrollView(.horizontal) {
                    HStack(spacing: 10) {
                        ForEach(draftAttachments) { draft in
                            AttachmentTile(draft) { removeDraftAttachment(draft.id) }
                                .transition(.scale(scale: 0.9).combined(with: .opacity))
                        }
                    }
                    .padding(.top, 6)
                    .padding(.trailing, 6)
                }
                .scrollIndicators(.hidden)
                .scrollClipDisabled()
            }
        }
        .animation(.smooth(duration: 0.25), value: draftAttachments.map(\.id))
        .disabled(activeModel == nil && !isDictating)
    }

    /// One-tap prompts for attached photos, offered while the message box is empty.
    private var imagePresets: [ImagePreset] {
        guard draft.isEmpty, !isGenerating, !isDictating else { return [] }
        let images = draftAttachments.filter { $0.kind == .image }
        return ImagePreset.available(imageCount: images.count, canSee: activeModel?.has(.vision) ?? false)
    }

    private var imagePresetBar: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(imagePresets) { preset in
                    Button(preset.title, systemImage: preset.symbol) {
                        draft = preset.prompt
                        send()
                    }
                    .font(.footnote.weight(.semibold))
                    .buttonStyle(.bordered)
                    .buttonBorderShape(.capsule)
                    .controlSize(.small)
                    .accessibilityHint("Sends the photos with this request")
                }
            }
            .padding(.top, 6)
        }
        .scrollIndicators(.hidden)
        .disabled(!draftAttachments.allSatisfy { $0.attachment != nil })
    }

    /// Moves a prompt handed over by Shortcuts into the composer.
    private func takePendingDraft() {
        if let pending = conversation.pendingDraft {
            dictation.cancel()
            draft = pending
            conversation.pendingDraft = nil
        }
        if !conversation.pendingAttachments.isEmpty {
            draftAttachments += conversation.pendingAttachments.map {
                DraftAttachment(kind: $0.kind, name: $0.name, state: .ready($0))
            }
            conversation.pendingAttachments = []
        }
    }

    // MARK: Attachments

    private func openPendingSource() {
        guard let source = pendingSource else { return }
        pendingSource = nil
        switch source {
        case .camera: showCamera = true
        case .scan: showScanner = true
        case .photos: showPhotoPicker = true
        case .files: showFileImporter = true
        }
    }

    /// Shows a tile right away and fills it in once the file has been read.
    private func addAttachment(kind: Attachment.Kind, name: String, read: @escaping () async throws -> Attachment) {
        let draft = DraftAttachment(kind: kind, name: name, state: .reading)
        draftAttachments.append(draft)
        Task {
            do {
                let attachment = try await read()
                if let index = draftAttachments.firstIndex(where: { $0.id == draft.id }) {
                    draftAttachments[index].state = .ready(attachment)
                } else {
                    // Removed while it was being read.
                    AttachmentStore.delete([attachment])
                }
            } catch {
                draftAttachments.removeAll { $0.id == draft.id }
                attachmentError = error.localizedDescription
            }
        }
    }

    private func removeDraftAttachment(_ id: DraftAttachment.ID) {
        guard let index = draftAttachments.firstIndex(where: { $0.id == id }) else { return }
        let removed = draftAttachments.remove(at: index)
        // Photos taken for this draft only; Library documents keep theirs.
        if let attachment = removed.attachment, !appModel.documents.contains(where: { $0.id == attachment.id }) {
            AttachmentStore.delete([attachment])
        }
    }

    // MARK: Messages

    @ViewBuilder
    private var messageList: some View {
        if activeModel == nil {
            ContentUnavailableView {
                Label("No model downloaded", systemImage: "cpu")
            } description: {
                Text("Download a model to start chatting offline.")
            } actions: {
                Button("Browse models") { appModel.selectedTab = .models }
                    .buttonStyle(.borderedProminent)
            }
        } else if conversation.messages.isEmpty {
            emptyState
        } else {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 16) {
                    ForEach(conversation.messages) { message in
                        messageRow(message)
                    }
                    // Stays on screen while replies stream, so the layout doesn't jump when one finishes.
                    if showGenerationStats, let activeModel {
                        ContextMeter(
                            usedTokens: estimatedContextTokens,
                            totalTokens: appModel.contextTokens(for: activeModel)
                        )
                    }
                    AccuracyNotice()
                        .frame(maxWidth: .infinity)
                        .padding(.top, 4)
                }
                .padding(.horizontal, Metrics.padding)
                .padding(.vertical, 12)
            }
            // Opens at the newest message and stays pinned there as replies stream in, without
            // the per-word programmatic scrolling that made the view jitter.
            .defaultScrollAnchor(.bottom)
            .defaultScrollAnchor(.top, for: .alignment)
            .scrollDismissesKeyboard(.interactively)
        }
    }

    /// "Ask anything" plus tappable prompt starters that fill the composer.
    private var emptyState: some View {
        ScrollView {
            VStack(spacing: 28) {
                VStack(spacing: 10) {
                    Image(systemName: "flame")
                        .font(.system(size: 44, weight: .semibold))
                        .foregroundStyle(Palette.emberGradient)
                        .accessibilityHidden(true)
                    Text("Ask anything")
                        .font(.title2.bold())
                        .foregroundStyle(Palette.textPrimary)
                    Text(conversation.isEphemeral
                         ? "This chat isn't saved. It's deleted as soon as you leave it."
                         : "Replies are generated on this iPhone. Nothing leaves your device.")
                        .font(.subheadline)
                        .foregroundStyle(Palette.textSecondary)
                        .multilineTextAlignment(.center)
                    if let personaName = conversation.personaName {
                        Label(personaName, systemImage: "person.crop.circle")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(Palette.ember)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(Palette.surfaceRaised, in: .capsule)
                    }
                }
                .padding(.top, 48)

                LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 12)], spacing: 12) {
                    ForEach(PromptStarter.all) { starter in
                        Button {
                            draft = starter.prompt
                        } label: {
                            StarterCard(starter: starter)
                        }
                        .buttonStyle(.plain)
                        .disabled(isDictating)
                        .accessibilityHint("Fills the message box")
                    }
                }
                AccuracyNotice()
            }
            .padding(.horizontal, Metrics.padding)
        }
        .scrollDismissesKeyboard(.interactively)
    }

    private func messageRow(_ message: ChatMessage) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            if !message.attachments.isEmpty {
                ScrollView(.horizontal) {
                    HStack(spacing: 8) {
                        ForEach(message.attachments) { AttachmentTile($0) }
                    }
                }
                .scrollIndicators(.hidden)
                .defaultScrollAnchor(.trailing)
                .frame(maxWidth: .infinity, alignment: .trailing)
            }
            if !(message.role == .user && message.text.isEmpty) {
                MessageBubble(
                    role: message.bubbleRole,
                    text: message.text,
                    isStreaming: message.id == streamingMessageID
                )
            }
            if message.id == streamingMessageID, message.text.isEmpty, let loadingModelName {
                Text("Loading \(loadingModelName) into memory…")
                    .font(.footnote)
                    .foregroundStyle(Palette.textSecondary)
                    .transition(.opacity)
            }
            if message.role == .user, message.versionCount > 1 {
                versionSwitcher(for: message)
            }
            if message.role == .assistant, message.isJSONReply == true, message.id != streamingMessageID,
               !message.text.isEmpty {
                JSONBadge(isValid: OutputFormat.extractJSON(from: message.text) != nil)
            }
            if message.role == .assistant, message.wasCutOff == true, message.id == conversation.messages.last?.id,
               !isGenerating {
                HStack(spacing: 10) {
                    Text("Stopped at the length limit.")
                        .font(.footnote)
                        .foregroundStyle(Palette.textSecondary)
                    Button("Continue", systemImage: "text.append") { generateReply(continuing: true) }
                        .font(.footnote.weight(.semibold))
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                }
            }
            if showGenerationStats, message.role == .assistant, message.id != streamingMessageID,
               let stats = statsText(for: message) {
                Text(stats)
                    .font(.pocketfireStat)
                    .foregroundStyle(Palette.textSecondary)
            }
        }
        .contextMenu {
            if !isDictating, !message.text.isEmpty || !message.attachments.isEmpty, message.id != streamingMessageID {
                messageActions(for: message)
            }
        }
    }

    /// "‹ 2 / 3 ›" under an edited message, to move between branches of the chat.
    private func versionSwitcher(for message: ChatMessage) -> some View {
        let current = (message.versionIndex ?? 0)
        let total = message.versionCount
        let index = conversation.messages.firstIndex { $0.id == message.id }
        return HStack(spacing: 10) {
            Button {
                if let index { withAnimation(.smooth) { conversation.showVersion(current - 1, ofMessageAt: index) } }
            } label: {
                Image(systemName: "chevron.left")
                    .frame(width: 44, height: 36)
                    .contentShape(.rect)
            }
            .accessibilityLabel("Previous version")
            .disabled(current == 0 || isGenerating || editingMessageID != nil)
            Text("\(current + 1) / \(total)")
                .font(.pocketfireStat)
                .foregroundStyle(Palette.textSecondary)
            Button {
                if let index { withAnimation(.smooth) { conversation.showVersion(current + 1, ofMessageAt: index) } }
            } label: {
                Image(systemName: "chevron.right")
                    .frame(width: 44, height: 36)
                    .contentShape(.rect)
            }
            .accessibilityLabel("Next version")
            .disabled(current >= total - 1 || isGenerating || editingMessageID != nil)
        }
        .font(.footnote.weight(.semibold))
        .buttonStyle(.borderless)
        .frame(maxWidth: .infinity, alignment: .trailing)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Version \(current + 1) of \(total)")
    }

    /// "0.31 s to first token · 38.4 tok/s", or nil if the reply has no stats yet.
    private func statsText(for message: ChatMessage) -> String? {
        var parts: [String] = []
        if let ttft = message.timeToFirstToken {
            parts.append("\(ttft.formatted(.number.precision(.fractionLength(2)))) s to first token")
        }
        if let tokensPerSecond = message.tokensPerSecond {
            parts.append("\(tokensPerSecond.formatted(.number.precision(.fractionLength(1)))) tok/s")
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    @ViewBuilder
    private func messageActions(for message: ChatMessage) -> some View {
        if !message.text.isEmpty {
            Button("Copy", systemImage: "doc.on.doc") {
                UIPasteboard.general.string = message.text
            }
            ShareLink(item: message.text) {
                Label("Share", systemImage: "square.and.arrow.up")
            }
            if message.role == .assistant, message.isJSONReply == true,
               let json = OutputFormat.extractJSON(from: message.text) {
                Button("Copy JSON", systemImage: "curlybraces") {
                    UIPasteboard.general.string = json
                }
            }
        }
        switch message.role {
        case .assistant:
            if message.id == conversation.messages.last?.id {
                Button("Regenerate", systemImage: "arrow.clockwise") { regenerate() }
                    .disabled(isGenerating)
                Button("Continue", systemImage: "text.append") { generateReply(continuing: true) }
                    .disabled(isGenerating || message.text.isEmpty)
            }
            Button("Report reply", systemImage: "exclamationmark.bubble") { reportedMessage = message }
        case .user:
            Button("Edit and resend", systemImage: "pencil") { edit(message) }
                .disabled(isGenerating)
        }
    }

    /// Rough token count of everything the model sees: about 4 characters per token for English.
    private var estimatedContextTokens: Int {
        let characters = effectiveSystemPrompt.count
            + conversation.messages.reduce(0) { $0 + $1.modelText().count }
        return characters / 4
    }

    private var chatMenu: some View {
        Menu {
            Button("Chat settings", systemImage: "slider.horizontal.3") { showChatSettings = true }
            Button("Inspect raw prompt", systemImage: "chevron.left.forwardslash.chevron.right") { inspectPrompt() }
                .disabled(activeModel == nil)
            if !conversation.isEphemeral {
                Button(
                    conversation.isLocked ? "Remove lock" : "Lock with \(appModel.lock.methodName)",
                    systemImage: conversation.isLocked ? "lock.open" : "lock"
                ) {
                    toggleLock()
                }
                .disabled(!appModel.lock.isAvailable)
            }
            ShareLink(
                item: conversation.markdownTranscript(modelName: activeModel?.name),
                subject: Text(conversation.title),
                preview: SharePreview(conversation.title)
            ) {
                Label("Export as Markdown", systemImage: "square.and.arrow.up")
            }
            .disabled(conversation.messages.isEmpty)
            ShareLink(
                item: ChatJSONFile(conversation: conversation, modelName: activeModel?.name),
                preview: SharePreview(conversation.title)
            ) {
                Label("Export as JSON", systemImage: "curlybraces")
            }
            .disabled(conversation.messages.isEmpty)
        } label: {
            Label("Chat options", systemImage: "ellipsis.circle")
        }
    }

    /// Locking an open chat keeps it open for now; it asks for Face ID next time. Removing a lock asks first.
    private func toggleLock() {
        Task {
            if conversation.isLocked {
                guard await appModel.lock.authenticate(reason: "Remove the lock from this chat") else { return }
                conversation.isLocked = false
            } else {
                conversation.isLocked = true
                appModel.lock.keepOpen(chat: conversation.id)
            }
        }
    }

    private var ephemeralBanner: some View {
        Label("Temporary chat · deleted when you leave", systemImage: "timer")
            .font(.footnote.weight(.medium))
            .foregroundStyle(Palette.textSecondary)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(Palette.surfaceRaised, in: .capsule)
            .padding(.top, 4)
            .frame(maxWidth: .infinity)
    }

    private var modelPill: some View {
        Button {
            showModelPicker = true
        } label: {
            HStack(spacing: 4) {
                Text(activeModel?.name ?? "No model")
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                Image(systemName: "chevron.down")
                    .font(.caption.weight(.bold))
            }
            .foregroundStyle(Palette.textPrimary)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(Palette.surfaceRaised, in: .capsule)
        }
        .accessibilityLabel("Model: \(activeModel?.name ?? "none")")
        .accessibilityHint("Choose a different model")
    }

    // MARK: Actions

    private func send() {
        let prompt = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        let attachments = draftAttachments.compactMap(\.attachment)
        guard !prompt.isEmpty || !attachments.isEmpty, !isGenerating, !isDictating, activeModel != nil,
              attachments.count == draftAttachments.count  // still reading a file
        else { return }
        draft = ""
        draftAttachments = []

        if conversation.messages.isEmpty {
            conversation.title = String((prompt.isEmpty ? attachments[0].name : prompt).prefix(40))
        }
        let message = ChatMessage(role: .user, text: prompt, attachments: attachments)
        if let editingMessageID, let index = conversation.messages.firstIndex(where: { $0.id == editingMessageID }) {
            conversation.branch(at: index, with: message)
        } else {
            conversation.messages.append(message)
        }
        editingMessageID = nil
        generateReply()
    }

    /// Replaces the latest reply with a fresh one.
    private func regenerate() {
        guard !isGenerating, conversation.messages.last?.role == .assistant else { return }
        conversation.messages.removeLast()
        generateReply()
    }

    /// Puts the message back in the composer. Sending it starts a new branch from that point; the
    /// original message and its replies stay available as another version.
    private func edit(_ message: ChatMessage) {
        guard !isGenerating, conversation.messages.contains(where: { $0.id == message.id }) else { return }
        editingMessageID = message.id
        draft = message.text
        draftAttachments = message.attachments.map { DraftAttachment(kind: $0.kind, name: $0.name, state: .ready($0)) }
    }

    private func cancelEdit() {
        editingMessageID = nil
        draft = ""
        draftAttachments = []
    }

    // MARK: Engine

    /// The instruction sent to continue a reply that stopped early. Not shown in the chat.
    static let continuePrompt = "Continue your last reply exactly where it stopped. Don't repeat anything you already wrote, and don't add an introduction."

    /// Streams a reply from `appModel.engine`: MLX on a real iPhone, canned text on the Simulator.
    /// Normally answers the last user message; with `continuing`, extends the last reply instead.
    private func generateReply(continuing: Bool = false) {
        guard !isGenerating, let model = activeModel else { return }
        let replyID: ChatMessage.ID
        let baseText: String
        let request: ReplyRequest
        if continuing {
            guard let index = conversation.messages.indices.last, conversation.messages[index].role == .assistant,
                  !conversation.messages[index].text.isEmpty
            else { return }
            replyID = conversation.messages[index].id
            baseText = conversation.messages[index].text
            request = appModel.replyRequest(
                for: conversation, model: model, systemPrompt: effectiveSystemPrompt,
                messages: conversation.messages + [ChatMessage(role: .user, text: Self.continuePrompt)]
            )
            conversation.messages[index].wasCutOff = nil
        } else {
            guard conversation.messages.last?.role == .user else { return }
            request = appModel.replyRequest(for: conversation, model: model, systemPrompt: effectiveSystemPrompt)
            var reply = ChatMessage(role: .assistant, text: "")
            reply.isJSONReply = conversation.outputFormat.isJSON ? true : nil
            reply.modelID = model.id
            conversation.messages.append(reply)
            replyID = reply.id
            baseText = ""
        }
        conversation.updatedAt = .now
        streamingMessageID = replyID

        streamTask = Task {
            let clock = ContinuousClock()
            let start = clock.now
            var firstTokenAt: ContinuousClock.Instant?
            var tokensPerSecond: Double?
            var wasCutOff = false
            var failure: Error?
            do {
                for try await event in appModel.engine.reply(to: request) {
                    switch event {
                    case .loadingModel:
                        loadingModelName = model.name
                    case .text(let text):
                        loadingModelName = nil
                        guard !text.isEmpty,
                              let index = conversation.messages.firstIndex(where: { $0.id == replyID })
                        else { continue }
                        if firstTokenAt == nil { firstTokenAt = clock.now }
                        conversation.messages[index].text = Self.joined(baseText, text)
                    case .finished(let rate, let tokenCount):
                        tokensPerSecond = rate
                        wasCutOff = tokenCount.map { $0 >= request.maxTokens } ?? false
                    }
                }
            } catch is CancellationError {
                // Stopped by the user; keep what was generated.
            } catch {
                failure = error
            }
            finish(
                replyID: replyID,
                // A continuation's wait isn't comparable with a fresh reply's, so keep the original.
                timeToFirstToken: continuing ? nil : firstTokenAt.map { start.duration(to: $0).seconds },
                tokensPerSecond: tokensPerSecond,
                wasCutOff: wasCutOff,
                error: failure
            )
        }
    }

    /// Adds a continuation to the text it continues, with a space only where words would otherwise run together.
    static func joined(_ base: String, _ addition: String) -> String {
        guard !base.isEmpty else { return addition }
        guard let first = addition.first else { return base }
        if base.last?.isWhitespace == true || first.isWhitespace || first.isPunctuation {
            return base + addition
        }
        return base + " " + addition
    }

    private func finish(
        replyID: ChatMessage.ID, timeToFirstToken: Double?, tokensPerSecond: Double?, wasCutOff: Bool, error: Error?
    ) {
        if let index = conversation.messages.firstIndex(where: { $0.id == replyID }) {
            if conversation.messages[index].text.isEmpty {
                conversation.messages.remove(at: index)
            } else {
                if let timeToFirstToken { conversation.messages[index].timeToFirstToken = timeToFirstToken }
                if let tokensPerSecond { conversation.messages[index].tokensPerSecond = tokensPerSecond }
                conversation.messages[index].wasCutOff = wasCutOff ? true : nil
            }
        }
        if let error {
            replyError = error.localizedDescription
        }
        conversation.updatedAt = .now
        loadingModelName = nil
        streamingMessageID = nil
        streamTask = nil
    }

    /// Opens the raw prompt the model would read if the composer's text were sent now.
    private func inspectPrompt() {
        guard let model = activeModel else { return }
        let next = ChatMessage(
            role: .user,
            text: draft.isEmpty ? "(your next message)" : draft,
            attachments: draftAttachments.compactMap(\.attachment)
        )
        let request = appModel.replyRequest(
            for: conversation, model: model, systemPrompt: effectiveSystemPrompt,
            messages: conversation.messages + [next]
        )
        inspectedRequest = InspectedRequest(request: request)
    }

    private func stop() {
        streamTask?.cancel()
    }
}

/// A reply request shown in the raw prompt inspector.
private struct InspectedRequest: Identifiable {
    let id = UUID()
    let request: ReplyRequest
}

private extension Duration {
    var seconds: Double {
        Double(components.seconds) + Double(components.attoseconds) / 1e18
    }
}

/// Heat, battery and memory notices above the chat. Shows nothing when everything is fine.
private struct DeviceStatusBanner: View {
    let health: DeviceHealth
    /// A reply is running, or this chat allows long replies.
    let isLongGeneration: Bool
    /// The reduced context size, when memory pressure has lowered it.
    let reducedContext: Int?

    var body: some View {
        VStack(spacing: 6) {
            if health.isThrottled {
                notice(
                    "Your iPhone is hot, so replies are slower. Let it cool down for a few minutes: pause chatting, unplug the charger or take it out of its case.",
                    symbol: "thermometer.high", color: Palette.danger
                )
            } else if let label = health.thermalLabel {
                Label("\(label) · replies may slow down", systemImage: "thermometer.medium")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(Palette.warning)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(Palette.warning.opacity(0.12), in: .capsule)
            }
            if isLongGeneration, let warning = health.batteryWarning {
                notice(warning, symbol: "battery.25percent", color: Palette.warning)
            }
            if let reducedContext {
                notice(
                    "Memory is low, so this chat uses a shorter context (\(reducedContext.formatted(.number.notation(.compactName))) tokens) for now. Older messages may be left out.",
                    symbol: "memorychip", color: Palette.warning
                )
            }
        }
        .padding(.horizontal, Metrics.padding)
        .animation(.smooth, value: health.thermalState)
    }

    private func notice(_ text: String, symbol: String, color: Color) -> some View {
        Label(text, systemImage: symbol)
            .font(.footnote)
            .foregroundStyle(color)
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.regularMaterial, in: .rect(cornerRadius: Metrics.smallCornerRadius, style: .continuous))
    }
}

/// Shows whether a reply in JSON mode parsed as JSON.
private struct JSONBadge: View {
    let isValid: Bool

    var body: some View {
        Label(isValid ? "Valid JSON" : "Not valid JSON", systemImage: isValid ? "checkmark.seal" : "exclamationmark.triangle")
            .font(.caption.weight(.medium))
            .foregroundStyle(isValid ? Palette.success : Palette.warning)
    }
}

/// A chat exported as a `.json` file.
struct ChatJSONFile: Transferable {
    let data: Data
    let fileName: String

    @MainActor
    init(conversation: Conversation, modelName: String?) {
        data = conversation.jsonTranscript(modelName: modelName)
        let safeTitle = conversation.title.components(separatedBy: CharacterSet(charactersIn: "/\\:?%*|\"<>")).joined()
        fileName = (safeTitle.isEmpty ? "Chat" : safeTitle) + ".json"
    }

    /// Written to a temporary file so the share sheet and Files show a real `.json` file name.
    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .json) { file in
            let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let url = folder.appending(path: file.fileName)
            try file.data.write(to: url)
            return SentTransferredFile(url)
        }
    }
}

/// Reminds people that on-device models get things wrong, especially small ones.
private struct AccuracyNotice: View {
    var body: some View {
        Text("Pocketfire can make mistakes. Check important information.")
            .font(.caption)
            .foregroundStyle(Palette.textSecondary)
            .multilineTextAlignment(.center)
    }
}

/// A tappable suggestion in an empty chat.
private struct StarterCard: View {
    let starter: PromptStarter

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Image(systemName: starter.symbol)
                .font(.title3)
                .foregroundStyle(Palette.ember)
                .frame(height: 28, alignment: .leading)
                .accessibilityHidden(true)
            Text(starter.title)
                .font(.pocketfireHeadline)
                .foregroundStyle(Palette.textPrimary)
            Text(starter.subtitle)
                .font(.caption)
                .foregroundStyle(Palette.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, minHeight: 96, alignment: .topLeading)
        .padding(14)
        .background(Palette.surface, in: .rect(cornerRadius: Metrics.smallCornerRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: Metrics.smallCornerRadius, style: .continuous)
                .strokeBorder(Palette.separator, lineWidth: 0.5)
        )
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}

/// How much of the model's context window the chat fills. Turns amber, then red, as it fills up.
private struct ContextMeter: View {
    let usedTokens: Int
    let totalTokens: Int

    private var fraction: Double {
        guard totalTokens > 0 else { return 0 }
        return min(Double(usedTokens) / Double(totalTokens), 1)
    }

    private var color: Color {
        switch fraction {
        case ..<0.7: Palette.ember
        case ..<0.9: Palette.warning
        default: Palette.danger
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            ProgressView(value: fraction)
                .tint(color)
                .animation(.smooth(duration: 0.4), value: fraction)
            Text("Context: ~\(usedTokens.formatted(.number.notation(.compactName))) of \(totalTokens.formatted(.number.notation(.compactName))) tokens")
                .font(.pocketfireStat)
                .foregroundStyle(Palette.textSecondary)
        }
        .padding(.top, 4)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Context used")
        .accessibilityValue("About \(Int(fraction * 100)) percent, \(usedTokens) of \(totalTokens) tokens")
    }
}

/// Lists installed models so the user can switch the model for this chat.
private struct ModelPickerSheet: View {
    @Environment(AppModel.self) private var appModel
    @Environment(\.dismiss) private var dismiss
    let selectedID: String?
    let onSelect: (CatalogModel) -> Void

    var body: some View {
        NavigationStack {
            List {
                if appModel.installedModels.isEmpty {
                    Text("No models downloaded yet.")
                        .foregroundStyle(Palette.textSecondary)
                }
                ForEach(appModel.installedModels) { model in
                    Button {
                        onSelect(model)
                        dismiss()
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(model.name)
                                    .font(.pocketfireHeadline)
                                    .foregroundStyle(Palette.textPrimary)
                                Text("\(model.parameters) · \(model.formattedSize)")
                                    .font(.pocketfireStat)
                                    .foregroundStyle(Palette.textSecondary)
                            }
                            Spacer()
                            if model.id == selectedID {
                                Image(systemName: "checkmark")
                                    .foregroundStyle(Palette.ember)
                            }
                        }
                    }
                    .accessibilityAddTraits(model.id == selectedID ? .isSelected : [])
                }
                Section {
                    Button("Get more models") {
                        appModel.selectedTab = .models
                        dismiss()
                    }
                }
            }
            .navigationTitle("Model")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

#Preview("Chat") {
    let appModel = AppModel.preview()
    NavigationStack {
        ChatView(conversation: appModel.conversations[0])
    }
    .environment(appModel)
    .tint(Palette.ember)
}

#Preview("Chat · no model") {
    NavigationStack {
        ChatView(conversation: Conversation())
    }
    .environment(AppModel())
    .tint(Palette.ember)
}

#Preview("Chat · new") {
    let appModel = AppModel.preview()
    NavigationStack {
        ChatView(conversation: appModel.newConversation())
    }
    .environment(appModel)
    .tint(Palette.ember)
}

#Preview("Chat · attachments") {
    let appModel = AppModel.preview()
    let conversation = appModel.newConversation()
    conversation.messages = [
        ChatMessage(role: .user, text: "What does this say about rent?", attachments: [MockData.sampleDocuments[0]]),
        ChatMessage(role: .assistant, text: "Rent is due on the **first of each month**, starting 1 March."),
    ]
    conversation.pendingAttachments = [MockData.sampleDocuments[1]]
    return NavigationStack {
        ChatView(conversation: conversation)
    }
    .environment(appModel)
    .tint(Palette.ember)
}

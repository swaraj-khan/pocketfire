import DesignSystem
import Foundation
import ModelHub
import Observation
import OSLog

/// The app's tabs. Lives on `AppModel` so any screen can switch tabs (e.g. "Browse models").
enum AppTab: Hashable {
    case chats, models, library, settings
}

/// A request from outside the chats screen (Shortcuts, quick actions) to open a new chat.
struct NewChatRequest: Equatable {
    let id = UUID()
    /// Text to place in the composer. The user still taps Send.
    var prompt: String?
    /// Files to attach in the new chat (e.g. "Chat about this" in the Library).
    var attachments: [Attachment] = []
}

/// Free and total space on the device's main volume.
struct DiskSpace: Equatable, Sendable {
    let availableBytes: Int64
    let totalBytes: Int64

    /// Space available for important downloads such as models. `nil` if the system can't tell.
    static func current() -> DiskSpace? {
        let keys: Set<URLResourceKey> = [.volumeAvailableCapacityForImportantUsageKey, .volumeTotalCapacityKey]
        guard let values = try? URL.homeDirectory.resourceValues(forKeys: keys),
              let available = values.volumeAvailableCapacityForImportantUsage,
              let total = values.volumeTotalCapacity
        else { return nil }
        return DiskSpace(availableBytes: available, totalBytes: Int64(total))
    }
}

/// App-wide state shared through the environment.
/// Milestone 1 fakes downloads; Milestone 2 replaces them with the real `DownloadManager`.
@Observable
@MainActor
final class AppModel {
    /// The app's single instance, also reached by App Intents and home-screen quick actions.
    static let shared: AppModel = {
        #if DEBUG
        if let screen = DemoMode.screen { return DemoMode.makeModel(screen: screen) }
        #endif
        return AppModel(persistsState: true)
    }()

    /// Replies can't use more context than this, whatever the model supports: the KV cache for longer
    /// contexts doesn't fit in an iPhone app's memory budget. The MLX engine should use the same cap.
    static let maxOnDeviceContextTokens = 8_192

    /// The curated catalog plus models the user added from Hugging Face. Use for lookups.
    private(set) var catalog: Catalog
    /// The curated catalog only, shown as staff picks.
    let curatedCatalog: Catalog
    /// Models added from Hugging Face search or a pasted link.
    private(set) var customModels: [CatalogModel] = []
    let device: DeviceProfile

    var selectedTab: AppTab = .chats
    var installStates: [String: ModelInstallState] = [:]
    var acceptedLicenses: Set<String> = []
    /// Personas the user created or imported. Built-in ones live in `Persona.builtIns`.
    var personas: [Persona] = []
    var defaultModelID: String?
    var conversations: [Conversation]
    var documents: [Attachment]
    /// LoRA adapters downloaded or trained on this iPhone.
    var adapters: [LoRAAdapter] = []
    /// The adapter each model uses, by model id. A model without an entry runs as downloaded.
    var activeAdapterIDs: [String: UUID] = [:]
    var diskSpace: DiskSpace?
    var newChatRequest: NewChatRequest?
    /// Text to translate in the Translate sheet (from Visual Intelligence or the Translate Screen action).
    var translateRequest: TranslateRequest?
    let huggingFace: HuggingFaceAccount
    let modelStore: ModelStore
    let engine: any ReplyEngine
    /// Trains LoRA adapters (experimental).
    let fineTuner: any FineTuner
    let lock = AppLock()
    let health: DeviceHealth
    /// A problem to show the user (e.g. a failed download). Presented by `RootView`.
    var alertMessage: String?

    private var downloadTasks: [String: Task<Void, Never>] = [:]
    private let persistsState: Bool
    private var saveTask: Task<Void, Never>?

    /// - Parameter persistsState: Load saved state now and save changes automatically. Off for previews.
    init(
        catalog: Catalog = AppModel.loadBundledCatalog(),
        device: DeviceProfile = .current,
        conversations: [Conversation] = [],
        documents: [Attachment] = [],
        persistsState: Bool = false
    ) {
        self.catalog = catalog
        self.curatedCatalog = catalog
        self.device = device
        self.conversations = conversations
        self.documents = documents
        self.persistsState = persistsState
        // Previews and tests keep the token in memory instead of touching the real Keychain.
        self.huggingFace = persistsState ? HuggingFaceAccount() : HuggingFaceAccount(keychain: nil)
        self.modelStore = ModelStore()
        self.health = DeviceHealth(monitor: persistsState)
        #if targetEnvironment(simulator)
        // MLX needs a real GPU, so the Simulator and previews use canned replies.
        self.engine = StubReplyEngine()
        self.fineTuner = StubFineTuner()
        #else
        self.engine = persistsState ? MLXReplyEngine() : StubReplyEngine()
        self.fineTuner = persistsState ? MLXFineTuner() : StubFineTuner()
        #endif
        if persistsState {
            Logger(subsystem: "com.swarajkhan.pocketfire", category: "Engine")
                .info("Reply engine: \(String(describing: type(of: self.engine)), privacy: .public)")
        }
        if persistsState {
            restore()
            _ = trackedPersistedState()
            resumeBackgroundDownloads()
        }
    }

    nonisolated static func loadBundledCatalog() -> Catalog {
        do {
            return try Catalog.bundled()
        } catch {
            assertionFailure("Bundled catalog failed to load: \(error)")
            return Catalog(version: 0, updated: "", models: [], embedders: [])
        }
    }

    // MARK: Persistence

    private func restore() {
        let saved = StateStore.load()
        // Added models must be known before checking what's installed.
        setCustomModels(saved?.customModels ?? [])
        // What's actually on disk decides which models are installed.
        for model in catalog.models where modelStore.isInstalled(model.id) {
            installStates[model.id] = .installed
        }
        guard let state = saved else {
            defaultModelID = installedModels.first?.id
            return
        }
        defaultModelID = state.defaultModelID.flatMap { installStates[$0] == .installed ? $0 : nil }
            ?? installedModels.first?.id
        acceptedLicenses = Set(state.acceptedLicenses)
        personas = state.personas ?? []
        conversations = state.conversations.map(Conversation.init(snapshot:))
        removeStubReplies()
        Preferences.migrateSystemPrompt(in: conversations)
        documents = state.documents ?? []
        // Adapters whose files are gone (e.g. deleted while the app was closed) are dropped.
        adapters = (state.adapters ?? []).filter { adapter in
            AdapterStore.weightFileNames.contains { name in
                FileManager.default.fileExists(atPath: adapter.folder.appending(path: name).path(percentEncoded: false))
            }
        }
        activeAdapterIDs = (state.activeAdapterIDs ?? [:]).filter { entry in adapters.contains { $0.id == entry.value } }
        // Photos from temporary chats (or chats deleted while the app was being closed) were never saved
        // with any chat; remove them now so they don't stay on disk.
        AttachmentStore.deleteImages(keeping: photoIDsInUse)
    }

    /// Picks up downloads that kept running in the background after Pocketfire was closed.
    private func resumeBackgroundDownloads() {
        Task { [weak self] in
            guard let self else { return }
            // Offline mode: stop transfers that kept going while the app was closed instead of resuming them.
            if NetworkPolicy.isOffline() {
                await self.modelStore.stopBackgroundDownloads()
                return
            }
            let folders = await self.modelStore.modelsDownloadingInBackground()
            for model in self.catalog.models where folders.contains(ModelFiles.folderName(for: model.id)) {
                self.download(model)
            }
        }
    }

    /// Builds before the real engine saved canned placeholder replies into chats. Small models copy
    /// earlier replies, so leaving them in the history makes every new answer repeat them.
    private func removeStubReplies() {
        let canned = Set(MockData.cannedReplies)
        for conversation in conversations where conversation.messages.contains(where: { canned.contains($0.text) }) {
            conversation.messages.removeAll { $0.role == .assistant && canned.contains($0.text) }
        }
    }

    private var persistedState: PersistedState {
        PersistedState(
            // Temporary chats are never written to disk.
            conversations: conversations.filter { !$0.isEphemeral }.map(\.snapshot),
            installedModelIDs: installedModels.map(\.id),
            defaultModelID: defaultModelID,
            acceptedLicenses: acceptedLicenses.sorted(),
            personas: personas,
            documents: documents,
            customModels: customModels,
            adapters: adapters,
            activeAdapterIDs: activeAdapterIDs
        )
    }

    /// Builds the state to save and arranges for `scheduleSave()` to run when any of it changes,
    /// including edits made directly on a `Conversation` by the views.
    private func trackedPersistedState() -> PersistedState {
        withObservationTracking {
            persistedState
        } onChange: { [weak self] in
            Task { @MainActor in self?.scheduleSave() }
        }
    }

    /// Saves about half a second after the last change, so streaming replies don't write on every word.
    private func scheduleSave() {
        guard persistsState, saveTask == nil else { return }
        saveTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(500))
            guard let self, !Task.isCancelled else { return }
            self.saveTask = nil
            StateStore.save(self.trackedPersistedState())
        }
    }

    /// Writes immediately, e.g. when the app moves to the background.
    func saveNow() {
        guard persistsState else { return }
        saveTask?.cancel()
        saveTask = nil
        StateStore.save(trackedPersistedState())
    }

    // MARK: Storage

    func refreshDiskSpace() {
        diskSpace = DiskSpace.current()
    }

    /// False when the model's files won't fit in the free space on this device.
    func hasRoomToDownload(_ model: CatalogModel) -> Bool {
        guard let diskSpace else { return true }
        return model.sizeBytes <= diskSpace.availableBytes
    }

    /// The context window a chat with this model can use on this device right now. Shrinks for a few
    /// minutes after a memory warning (see `DeviceHealth.contextCap`).
    func contextTokens(for model: CatalogModel) -> Int {
        min(model.contextTokens, health.contextCap(normal: Self.maxOnDeviceContextTokens))
    }

    /// True while the context window is smaller than usual because memory is tight.
    func isContextReduced(for model: CatalogModel) -> Bool {
        contextTokens(for: model) < min(model.contextTokens, Self.maxOnDeviceContextTokens)
    }

    // MARK: Models

    func state(for model: CatalogModel) -> ModelInstallState {
        installStates[model.id] ?? .notInstalled
    }

    func fit(for model: CatalogModel) -> ModelFit {
        device.fit(for: model)
    }

    var installedModels: [CatalogModel] {
        catalog.models.filter { state(for: $0) == .installed }
    }

    var defaultModel: CatalogModel? {
        guard let defaultModelID, installStates[defaultModelID] == .installed else { return nil }
        return catalog.model(id: defaultModelID)
    }

    /// Space downloaded models take on disk (the catalog's size in previews, where nothing is downloaded).
    var installedBytes: Int64 {
        installedModels.reduce(0) { $0 + (persistsState ? modelStore.sizeOnDisk(modelID: $1.id) : $1.sizeBytes) }
    }

    func needsLicenseAcceptance(_ model: CatalogModel) -> Bool {
        model.requiresLicenseAcceptance && !acceptedLicenses.contains(model.id)
    }

    /// Downloads the model's files from Hugging Face. Progress drives `installStates`; failures
    /// reset the model to not installed and show `alertMessage`.
    func download(_ model: CatalogModel) {
        guard downloadTasks[model.id] == nil, state(for: model) == .notInstalled else { return }
        installStates[model.id] = .downloading(progress: 0)

        guard persistsState else {
            simulateDownload(model) // Previews never touch the network or disk.
            return
        }

        let allowCellular = UserDefaults.standard.bool(forKey: "allowCellularDownloads")
        downloadTasks[model.id] = Task { [weak self] in
            guard let self else { return }
            do {
                try await self.modelStore.download(
                    modelID: model.id,
                    token: self.huggingFace.token,
                    allowCellular: allowCellular,
                    checkContentPolicy: !self.isCurated(model)
                ) { [weak self] progress in
                    guard let self, case .downloading = self.installStates[model.id] else { return }
                    self.installStates[model.id] = .downloading(progress: min(progress, 0.99))
                }
                self.installStates[model.id] = .installed
                if self.defaultModel == nil {
                    self.defaultModelID = model.id
                }
            } catch is CancellationError {
                self.installStates[model.id] = .notInstalled
            } catch let error as ContentPolicy.BlockedError {
                self.installStates[model.id] = .notInstalled
                self.refusedModelIDs.insert(model.id)
                self.alertMessage = "Couldn't download \(model.name). \(error.localizedDescription)"
            } catch let error as URLError where error.code == .cancelled {
                self.installStates[model.id] = .notInstalled
            } catch {
                self.installStates[model.id] = .notInstalled
                self.alertMessage = "Couldn't download \(model.name). \(error.localizedDescription)"
            }
            self.downloadTasks[model.id] = nil
            self.refreshDiskSpace()
        }
    }

    private func simulateDownload(_ model: CatalogModel) {
        downloadTasks[model.id] = Task { [weak self] in
            for step in 1...24 {
                guard (try? await Task.sleep(for: .milliseconds(100))) != nil else { return }
                self?.installStates[model.id] = .downloading(progress: Double(step) / 24)
            }
            guard let self else { return }
            self.installStates[model.id] = .installed
            self.downloadTasks[model.id] = nil
            if self.defaultModel == nil { self.defaultModelID = model.id }
        }
    }

    /// Stops a download but keeps what arrived, so `download(_:)` resumes it later.
    func cancelDownload(_ model: CatalogModel) {
        downloadTasks[model.id]?.cancel()
        downloadTasks[model.id] = nil
        installStates[model.id] = .notInstalled
    }

    /// Pauses every download, including background transfers started before this launch. Called when
    /// offline mode is turned on, so no connection keeps running.
    func stopAllDownloads() {
        for (id, task) in downloadTasks {
            task.cancel()
            installStates[id] = .notInstalled
        }
        downloadTasks.removeAll()
        guard persistsState else { return }
        Task { await modelStore.stopBackgroundDownloads() }
    }

    /// True when a stopped download of this model can be resumed.
    func hasPartialDownload(_ model: CatalogModel) -> Bool {
        persistsState && state(for: model) == .notInstalled && modelStore.hasPartialDownload(model.id)
    }

    /// Deletes the files of a stopped download.
    func discardPartialDownload(_ model: CatalogModel) {
        guard persistsState, state(for: model) == .notInstalled else { return }
        modelStore.discardPartialDownload(model.id)
        refreshDiskSpace()
    }

    // MARK: Added models

    /// Models whose download was refused because their Hugging Face tags mark them as uncensored or
    /// adult (`ContentPolicy`). The name alone doesn't show it, so the detail screen asks here.
    private(set) var refusedModelIDs: Set<String> = []

    /// True for models from the curated catalog; false for ones added from Hugging Face.
    func isCurated(_ model: CatalogModel) -> Bool {
        curatedCatalog.model(id: model.id) != nil
    }

    func isAdded(_ model: CatalogModel) -> Bool {
        catalog.model(id: model.id) != nil
    }

    /// Remembers a model found on Hugging Face, so it can be downloaded and used like a curated one.
    func addCustomModel(_ model: CatalogModel) {
        guard !isAdded(model) else { return }
        setCustomModels(customModels + [model])
    }

    /// Forgets an added model that isn't downloaded.
    func removeCustomModel(_ model: CatalogModel) {
        guard !isCurated(model), state(for: model) == .notInstalled else { return }
        discardPartialDownload(model)
        setCustomModels(customModels.filter { $0.id != model.id })
    }

    private func setCustomModels(_ models: [CatalogModel]) {
        // A curated entry wins over an added copy of the same repo.
        customModels = models.filter { curatedCatalog.model(id: $0.id) == nil }
        catalog = Catalog(
            version: curatedCatalog.version, updated: curatedCatalog.updated,
            models: curatedCatalog.models + customModels, embedders: curatedCatalog.embedders
        )
    }

    func delete(_ model: CatalogModel) {
        cancelDownload(model)
        if persistsState {
            engine.unload()
            let folder = modelStore.folder(for: model.id)
            Task { await TokenizerCache.shared.remove(folder: folder) }
            modelStore.delete(modelID: model.id)
            refreshDiskSpace()
        }
        if defaultModelID == model.id {
            defaultModelID = installedModels.first?.id
        }
    }

    /// The request the engine needs to answer the last message in `conversation`.
    /// Pass `messages` to answer something other than the chat as it stands (e.g. a "continue" prompt).
    func replyRequest(
        for conversation: Conversation, model: CatalogModel, systemPrompt: String, messages: [ChatMessage]? = nil
    ) -> ReplyRequest {
        let messages = messages ?? conversation.messages
        return ReplyRequest(
            modelID: model.id,
            modelName: model.name,
            isVisionModel: model.has(.vision),
            weightsBytes: model.sizeBytes,
            folder: modelStore.folder(for: model.id),
            adapterFolder: activeAdapter(for: model)?.folder,
            adapterStrength: activeAdapter(for: model)?.effectiveStrength ?? 1,
            systemPrompt: systemPrompt,
            messages: messages,
            temperature: conversation.temperature,
            topP: conversation.topP,
            // A reply can't be longer than half the (possibly reduced) context window.
            maxTokens: min(conversation.maxTokens, contextTokens(for: model) / 2),
            contextTokens: contextTokens(for: model),
            // Only models that can see get the photos themselves; others read the text found in them.
            images: model.has(.vision)
                ? (messages.last { $0.role == .user }?.attachments.compactMap(\.imageURL) ?? [])
                : []
        )
    }

    // MARK: Adapters

    func adapters(for model: CatalogModel) -> [LoRAAdapter] {
        adapters.filter { $0.baseModelID == model.id }
    }

    func activeAdapter(for model: CatalogModel) -> LoRAAdapter? {
        activeAdapterIDs[model.id].flatMap { id in adapters.first { $0.id == id } }
    }

    /// Makes `adapter` the one `model` uses from the next reply on; `nil` runs the model as downloaded.
    func setActiveAdapter(_ adapter: LoRAAdapter?, for model: CatalogModel) {
        activeAdapterIDs[model.id] = adapter?.id
    }

    /// Largest model (weights on disk) Pocketfire offers to fine-tune. Training needs the weights plus
    /// gradients and optimizer state for the LoRA layers, so only small models fit on a phone.
    static let maxFineTuneBytes: Int64 = 1_600_000_000

    /// Text models small enough to train an adapter for on this iPhone.
    func canFineTune(_ model: CatalogModel) -> Bool {
        state(for: model) == .installed && !model.has(.vision) && model.sizeBytes <= Self.maxFineTuneBytes
    }

    func addAdapter(_ adapter: LoRAAdapter, activate: Bool) {
        adapters.append(adapter)
        if activate { activeAdapterIDs[adapter.baseModelID] = adapter.id }
    }

    func adapter(id: UUID) -> LoRAAdapter? {
        adapters.first { $0.id == id }
    }

    /// Saves changes to an adapter's name or strength; a new strength applies from the next reply.
    func updateAdapter(_ adapter: LoRAAdapter) {
        guard let index = adapters.firstIndex(where: { $0.id == adapter.id }) else { return }
        adapters[index] = adapter
    }

    func deleteAdapter(_ adapter: LoRAAdapter) {
        adapters.removeAll { $0.id == adapter.id }
        activeAdapterIDs = activeAdapterIDs.filter { $0.value != adapter.id }
        AdapterStore.delete(adapter.id)
    }

    /// Downloads a LoRA adapter for `model` from a Hugging Face repo.
    /// Returns the base model the adapter says it was made for when that looks like a different model;
    /// such adapters are added but not turned on, since they'd make every reply fail.
    func downloadAdapter(repo: String, for model: CatalogModel) async throws -> (adapter: LoRAAdapter, otherBaseModel: String?) {
        let id = UUID()
        let declaredBase = try await AdapterStore.download(repo: repo, into: id, token: huggingFace.token)
        let adapter = LoRAAdapter(
            id: id, name: repo.split(separator: "/").last.map(String.init) ?? repo,
            baseModelID: model.id, source: .huggingFace(repo: repo)
        )
        let mismatch = declaredBase.flatMap { AdapterStore.isSameBaseModel($0, model.id) ? nil : $0 }
        addAdapter(adapter, activate: mismatch == nil)
        return (adapter, mismatch)
    }

    /// A one-off request outside any chat (model comparison, tool playground), with default settings.
    func scratchRequest(prompt: String, model: CatalogModel, systemPrompt: String = Preferences.defaultSystemPrompt) -> ReplyRequest {
        let scratch = Conversation(messages: [ChatMessage(role: .user, text: prompt)], isEphemeral: true)
        return replyRequest(for: scratch, model: model, systemPrompt: SystemPrompt.render(systemPrompt))
    }

    /// Deletes an optional file (model card, unused config) from a downloaded model.
    func deleteFile(named name: String, of model: CatalogModel) throws {
        try modelStore.deleteFile(named: name, modelID: model.id)
        refreshDiskSpace()
    }

    // MARK: Chats

    /// Built-in personas followed by the user's own.
    var allPersonas: [Persona] { Persona.builtIns + personas }

    @discardableResult
    func newConversation(ephemeral: Bool = false) -> Conversation {
        let conversation = Conversation(
            title: ephemeral ? "Temporary chat" : "New chat", modelID: defaultModel?.id, isEphemeral: ephemeral
        )
        conversations.insert(conversation, at: 0)
        return conversation
    }

    func conversation(id: Conversation.ID) -> Conversation? {
        conversations.first { $0.id == id }
    }

    func deleteConversation(_ conversation: Conversation) {
        conversations.removeAll { $0.id == conversation.id }
        deletePhotosNoLongerUsed(conversation.messages.flatMap(\.attachmentsIncludingVersions))
    }

    func deleteDocuments(atOffsets offsets: IndexSet) {
        let removed = offsets.map { documents[$0] }
        documents.remove(atOffsets: offsets)
        deletePhotosNoLongerUsed(removed)
    }

    /// Removes saved photos, except ones still shown in a chat or the Library.
    private func deletePhotosNoLongerUsed(_ candidates: [Attachment]) {
        let inUse = photoIDsInUse
        AttachmentStore.delete(candidates.filter { !inUse.contains($0.id) })
    }

    /// Attachments still referenced by the Library or any chat, including hidden branches of edited messages.
    private var photoIDsInUse: Set<UUID> {
        Set(documents.map(\.id))
            .union(conversations.flatMap { $0.messages.flatMap { $0.attachmentsIncludingVersions.map(\.id) } })
    }

    /// Switches to the Chats tab and asks it to open a new chat, optionally with a prefilled prompt.
    func requestNewChat(prompt: String? = nil, attachments: [Attachment] = []) {
        selectedTab = .chats
        newChatRequest = NewChatRequest(prompt: prompt, attachments: attachments)
    }

    /// Deletes a temporary chat once the user has left it. Does nothing for normal chats.
    func discardIfEphemeral(_ id: Conversation.ID) {
        guard let conversation = conversation(id: id), conversation.isEphemeral else { return }
        deleteConversation(conversation)
    }
}

extension AppModel {
    /// A populated model for SwiftUI previews: one installed model, sample chats and documents.
    static func preview(withModel: Bool = true) -> AppModel {
        let model = AppModel()
        if withModel, let starter = model.catalog.recommendedStarter(for: model.device) ?? model.catalog.models.first {
            model.installStates[starter.id] = .installed
            model.defaultModelID = starter.id
        }
        model.conversations = MockData.sampleConversations(modelID: model.defaultModelID)
        model.documents = MockData.sampleDocuments
        return model
    }
}

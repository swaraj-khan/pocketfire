import DesignSystem
import ModelHub
import SwiftUI
import VoiceComposer

extension DictationSession.State {
    /// Keep the editor's draft untouched until the recognizer settles on the final words.
    func preview(in draft: String) -> String? {
        switch self {
        case .idle: nil
        case .preparing: draft
        case .listening(let text), .finishing(let text), .finished(let text, _), .failed(_, let text):
            DictationDraft.appending(text, to: draft)
        }
    }
}

struct ChatDictationButton: View {
    @ObservedObject var session: DictationSession
    @Binding var draft: String

    @Environment(\.scenePhase) private var scenePhase
    @AppStorage(NetworkPolicy.offlineModeKey) private var offline = false
    @AppStorage("hapticsEnabled") private var hapticsEnabled = true
    @State private var availability: DictationModel.Availability?
    @State private var confirmsDownload = false
    @State private var setup: Task<Void, Never>?
    @State private var message: String?

    var body: some View {
        HStack(spacing: 0) { control }
            .frame(minWidth: 34, minHeight: 34)
            .buttonStyle(.plain)
            .sensoryFeedback(.impact(weight: .light), trigger: session.state == .idle) { _, _ in hapticsEnabled }
            .task { await checkModel() }
            .onChange(of: session.state) { _, state in
                switch state {
                case .finished(let text, let reason):
                    draft = DictationDraft.appending(text, to: draft)
                    session.cancel()
                    if reason == .interrupted { message = "Dictation was interrupted. Check the last words." }
                case .failed(let error, let text):
                    draft = DictationDraft.appending(text, to: draft)
                    session.cancel()
                    message = explanation(for: error)
                    if error == .modelNotInstalled || error == .recognitionUnavailable { refresh() }
                default:
                    break
                }
            }
            .onChange(of: scenePhase) { _, phase in
                if phase == .background { session.stop() }
            }
            .onChange(of: offline) { _, isOffline in
                if isOffline {
                    confirmsDownload = false
                    refresh()
                }
            }
            .onDisappear {
                setup?.cancel()
                if let preview = session.state.preview(in: draft) { draft = preview }
                session.cancel()
            }
            .alert("Dictation", isPresented: Binding(
                get: { message != nil }, set: { if !$0 { message = nil } }
            )) { Button("OK", role: .cancel) { refresh() } } message: {
                Text(message ?? "")
            }
    }

    @ViewBuilder
    private var control: some View {
        switch session.state {
        case .preparing:
            Button("Cancel dictation", systemImage: "xmark.circle", action: session.cancel)
                .labelStyle(.iconOnly)
        case .listening:
            Button(action: session.stop) {
                HStack(spacing: 6) {
                    Text("Listening")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Palette.textPrimary)
                    Image(systemName: "stop.fill")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 34, height: 34)
                        .background(Palette.emberDeep, in: .circle)
                }
            }
            .accessibilityLabel("Stop dictation")
            .accessibilityValue("Listening")
        case .finishing:
            ProgressView().accessibilityLabel("Finishing dictation")
        case .idle, .finished, .failed:
            switch availability {
            case .installed(let model), .systemManaged(let model):
                mic { session.start(using: model) }
            case .installationRequired(let request), .installationPending(let request):
                mic {
                    if offline {
                        message = "This speech model isn’t ready. Turn off Offline mode to download it."
                    } else {
                        confirmsDownload = true
                    }
                }
                .alert("Download speech model?", isPresented: $confirmsDownload) {
                    Button("Download") { install(request) }
                    Button("Cancel", role: .cancel) {}
                } message: {
                    let language = Locale.current.localizedString(forIdentifier: request.locale.identifier) ?? request.locale.identifier
                    Text("iOS needs a speech model for \(language). Your voice stays on this iPhone. The system may retry the download later.")
                }
            case .unsupported, .unavailable:
                mic {
                    message = "On-device dictation isn’t available for your current language."
                }
            case nil:
                ProgressView().accessibilityLabel("Preparing dictation")
            }
        }
    }

    private func mic(action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: "mic.fill")
                .font(.system(size: 18, weight: .medium))
                .foregroundStyle(Palette.textPrimary)
                .frame(width: 34, height: 34)
                .contentShape(.circle)
        }
        .accessibilityLabel("Dictate message")
    }

    private func checkModel() async {
        let language = Locale.preferredLanguages.first.map { Locale(identifier: $0) } ?? .current
        let result = await DictationModel.availability(for: language)
        if !Task.isCancelled { availability = result }
    }

    private func refresh() {
        setup?.cancel()
        availability = nil
        setup = Task { await checkModel() }
    }

    private func install(_ request: DictationModel.Installation) {
        setup?.cancel()
        availability = nil
        setup = Task {
            do {
                try Task.checkCancellation()
                try NetworkPolicy.ensureAllowed()
                let model = try await request.install()
                try Task.checkCancellation()
                // Only a new mic tap should start listening after a download.
                availability = .installed(model)
            } catch {
                guard !Task.isCancelled else { return }
                let result = await request.availability()
                guard !Task.isCancelled else { return }
                availability = result
                message = (error as? DictationError).map(explanation) ?? error.localizedDescription
            }
        }
    }

    private func explanation(for error: DictationError) -> String {
        switch error {
        case .microphoneAccessDenied: "Allow microphone access in Settings to dictate."
        case .recognitionAccessDenied: "Allow speech recognition in Settings to dictate."
        case .installationFailed, .modelNotInstalled: "The speech model isn’t ready. Check your connection and try again."
        case .reservationLimitReached: "iOS can’t add another speech language right now."
        case .unsupportedLocale, .recognitionUnavailable: "On-device dictation isn’t available for this language."
        case .microphoneBusy, .audioAccessDenied, .audioInputUnavailable: "The microphone is unavailable. Try again later."
        default: "Dictation stopped. Check the text before sending."
        }
    }
}

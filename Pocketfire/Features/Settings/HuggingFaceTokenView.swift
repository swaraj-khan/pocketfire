import DesignSystem
import ModelHub
import SwiftUI

/// Add, verify or remove a Hugging Face access token.
struct HuggingFaceTokenView: View {
    @Environment(AppModel.self) private var appModel

    @State private var token = ""
    @State private var isVerifying = false
    @State private var errorMessage: String?
    @State private var confirmRemove = false

    private var account: HuggingFaceAccount { appModel.huggingFace }
    private var canSave: Bool { HuggingFaceClient.looksLikeToken(token) && !isVerifying }

    var body: some View {
        Form {
            if let username = account.username {
                connectedSection(username: username)
            } else {
                tokenEntrySection
            }

            Section("Why add a token?") {
                Label {
                    Text("Download gated models such as Llama and Gemma, after accepting their license on Hugging Face.")
                } icon: {
                    Image(systemName: "lock.open").foregroundStyle(Palette.ember)
                }
                Label {
                    Text("Get higher download limits from Hugging Face.")
                } icon: {
                    Image(systemName: "speedometer").foregroundStyle(Palette.ember)
                }
            }

            Section {
                Label("Stored in this iPhone's Keychain. Sent only to huggingface.co, and never included in backups.", systemImage: "lock.shield")
                    .foregroundStyle(Palette.textSecondary)
                    .font(.subheadline)
            }
        }
        .tint(Palette.ember)
        .scrollContentBackground(.hidden)
        .background(Palette.background)
        .navigationTitle("Hugging Face")
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog("Remove token?", isPresented: $confirmRemove, titleVisibility: .visible) {
            Button("Remove token", role: .destructive) { account.disconnect() }
        } message: {
            Text("Downloaded models stay on this iPhone. You'll need a token again to download gated models.")
        }
    }

    private func connectedSection(username: String) -> some View {
        Section {
            LabeledContent("Account") {
                Label(username, systemImage: "checkmark.seal.fill")
                    .foregroundStyle(Palette.success)
            }
            Button("Remove token", role: .destructive) { confirmRemove = true }
        } header: {
            Text("Connected")
        }
    }

    private var tokenEntrySection: some View {
        Section {
            SecureField("hf_…", text: $token)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .font(.body.monospaced())
                .submitLabel(.done)
                .onSubmit { if canSave { verifyAndSave() } }
                .onChange(of: token) { errorMessage = nil }
            Button(action: verifyAndSave) {
                HStack {
                    Text(isVerifying ? "Verifying…" : "Verify and save")
                    if isVerifying {
                        Spacer()
                        ProgressView()
                    }
                }
            }
            .disabled(!canSave)
            Link(destination: HuggingFaceClient.tokenSettingsURL) {
                Label("Create a token on Hugging Face", systemImage: "arrow.up.right.square")
            }
        } header: {
            Text("Access token")
        } footer: {
            if let errorMessage {
                Text(errorMessage).foregroundStyle(Palette.danger)
            } else {
                Text("Optional. Create a token with the **Read** role, then paste it here.")
            }
        }
    }

    private func verifyAndSave() {
        guard canSave else { return }
        isVerifying = true
        errorMessage = nil
        Task {
            do {
                try await account.connect(token: token)
                token = ""
            } catch {
                errorMessage = error.localizedDescription
            }
            isVerifying = false
        }
    }
}

#Preview("Hugging Face · not connected") {
    NavigationStack {
        HuggingFaceTokenView()
    }
    .environment(AppModel.preview())
}

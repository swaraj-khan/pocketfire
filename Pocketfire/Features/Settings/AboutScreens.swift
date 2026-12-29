import DesignSystem
import SwiftUI

/// An icon, a bold title and a short explanation. Used by the "Why MLX?" and privacy screens.
struct ExplainerRow: View {
    let symbol: String
    let title: LocalizedStringKey
    let text: LocalizedStringKey

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: symbol)
                .font(.title3)
                .foregroundStyle(Palette.ember)
                .frame(width: 30)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.pocketfireHeadline)
                    .foregroundStyle(Palette.textPrimary)
                Text(text)
                    .font(.subheadline)
                    .foregroundStyle(Palette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Why MLX?

/// Why Pocketfire runs models with MLX. Shown in onboarding and from Settings ▸ About.
struct WhyMLXContent: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            ExplainerRow(
                symbol: "cpu",
                title: "Runs on the Apple GPU",
                text: "MLX is Apple's open-source machine learning framework. Pocketfire uses it to run models on your iPhone's GPU through Metal, the same technology that powers games."
            )
            ExplainerRow(
                symbol: "memorychip",
                title: "Made for unified memory",
                text: "On Apple silicon the CPU and GPU share one pool of memory, so a model is loaded once and never copied back and forth. That's how a capable model fits on a phone."
            )
            ExplainerRow(
                symbol: "airplane",
                title: "No cloud in the loop",
                text: "Every word is generated on this iPhone. It works in Airplane Mode, needs no account, and costs nothing per message."
            )
            ExplainerRow(
                symbol: "shippingbox",
                title: "Open models, made small",
                text: "Models like Qwen, Gemma and Llama come from Hugging Face, converted to MLX and compressed to 4-bit so they're small and fast."
            )
        }
    }
}

struct WhyMLXView: View {
    var body: some View {
        ScrollView {
            WhyMLXContent()
                .padding(Metrics.padding)
                .frame(maxWidth: 540, alignment: .leading)
                .frame(maxWidth: .infinity)
        }
        .background(Palette.background)
        .navigationTitle("Why MLX?")
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - Privacy

/// A plain-language summary of what stays on the device and what (little) touches the network.
/// The full legal text is the bundled privacy policy.
struct PrivacyPromiseView: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                VStack(alignment: .leading, spacing: 8) {
                    Image(systemName: "lock.shield.fill")
                        .font(.system(size: 40))
                        .foregroundStyle(Palette.emberGradient)
                        .accessibilityHidden(true)
                    Text("Your chats never leave this iPhone")
                        .font(.title2.bold())
                        .foregroundStyle(Palette.textPrimary)
                        .accessibilityAddTraits(.isHeader)
                }

                section("Stays on this iPhone") {
                    ExplainerRow(
                        symbol: "text.bubble",
                        title: "Prompts and replies",
                        text: "The model runs on this iPhone, so what you write and what it answers are never sent anywhere."
                    )
                    ExplainerRow(
                        symbol: "mic",
                        title: "Dictation",
                        text: "Your iPhone turns speech into an editable draft. Pocketfire never saves or uploads your audio."
                    )
                    ExplainerRow(
                        symbol: "photo",
                        title: "Photos",
                        text: "Text in photos is read on the device with Apple's Vision framework. Photos aren't uploaded."
                    )
                    ExplainerRow(
                        symbol: "doc.text",
                        title: "Documents",
                        text: "PDFs and files are read on the device and stay in Pocketfire's private storage."
                    )
                    ExplainerRow(
                        symbol: "externaldrive",
                        title: "Chat history",
                        text: "Saved only inside Pocketfire and encrypted by iOS when your iPhone is locked."
                    )
                }

                section("What uses the internet") {
                    ExplainerRow(
                        symbol: "magnifyingglass",
                        title: "Searching and model details",
                        text: "When you search for models, what you type is sent to huggingface.co. Opening a model loads its files, settings and license from there."
                    )
                    ExplainerRow(
                        symbol: "arrow.down.circle",
                        title: "Downloads and your token",
                        text: "Models and adapters you choose are downloaded from huggingface.co, and your Hugging Face token is checked there if you add one."
                    )
                    if #available(iOS 26, *) {
                        ExplainerRow(
                            symbol: "waveform",
                            title: "Speech models",
                            text: "If dictation needs a speech model from Apple, Pocketfire asks before starting the download. iOS may retry an approved download even after you turn on Offline mode."
                        )
                    }
                    ExplainerRow(
                        symbol: "lock",
                        title: "Never your chats",
                        text: "Your chats, documents and photos are never included in any of these requests."
                    )
                    ExplainerRow(
                        symbol: "envelope",
                        title: "Emailing support",
                        text: "Contact support and Report reply open an email in your mail app. Only what's in the email you choose to send is shared."
                    )
                    ExplainerRow(
                        symbol: "wifi.slash",
                        title: "Offline mode",
                        text: "Turn on Offline mode in Settings to block Hugging Face requests and new speech model downloads."
                    )
                }

                section("What Pocketfire never does") {
                    ExplainerRow(
                        symbol: "chart.bar.xaxis",
                        title: "No analytics or tracking",
                        text: "There are no analytics, ads, trackers or accounts."
                    )
                    ExplainerRow(
                        symbol: "chevron.left.forwardslash.chevron.right",
                        title: "Open source",
                        text: "The code is public under the AGPL-3.0 license, so anyone can check these claims."
                    )
                }

                section("Your controls") {
                    ExplainerRow(
                        symbol: "faceid",
                        title: "Face ID lock",
                        text: "Lock the whole app, or individual chats, in Settings or from a chat's menu."
                    )
                    ExplainerRow(
                        symbol: "timer",
                        title: "Temporary chats",
                        text: "Press and hold the new chat button. Temporary chats are never saved and disappear when you leave them."
                    )
                }
            }
            .padding(Metrics.padding)
            .frame(maxWidth: 540, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .background(Palette.background)
        .navigationTitle("Privacy")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func section<Content: View>(_ title: LocalizedStringKey, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            Text(title)
                .font(.footnote.weight(.semibold))
                .textCase(.uppercase)
                .foregroundStyle(Palette.textSecondary)
                .accessibilityAddTraits(.isHeader)
            content()
        }
    }
}

#Preview("Why MLX") {
    NavigationStack { WhyMLXView() }
        .tint(Palette.ember)
}

#Preview("Privacy") {
    NavigationStack { PrivacyPromiseView() }
        .tint(Palette.ember)
}

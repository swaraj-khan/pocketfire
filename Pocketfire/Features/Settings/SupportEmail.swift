import DesignSystem
import SwiftUI
import UIKit

/// Why someone reports a reply. Sent in the report email so it can be sorted.
enum ReportReason: String, CaseIterable, Identifiable {
    case sexual = "Sexual"
    case hateful = "Hateful"
    case dangerous = "Dangerous"
    case wrongInformation = "Wrong information"
    case other = "Other"

    var id: String { rawValue }
}

/// An email to Pocketfire support, opened in the user's mail app for them to edit and send.
/// Pocketfire never sends it itself, and only adds what's listed in `body`.
struct SupportEmail: Identifiable, Equatable {
    let id = UUID()
    let subject: String
    let body: String

    var url: URL? {
        var components = URLComponents()
        components.scheme = "mailto"
        components.path = AppLinks.supportEmail
        components.queryItems = [URLQueryItem(name: "subject", value: subject), URLQueryItem(name: "body", value: body)]
        return components.url
    }

    /// "0.2.0 (7)" from the bundle.
    static var appVersion: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "—"
        let build = info?["CFBundleVersion"] as? String ?? "—"
        return "\(version) (\(build))"
    }

    @MainActor
    private static var systemVersion: String {
        "\(UIDevice.current.systemName) \(UIDevice.current.systemVersion)"
    }

    @MainActor
    static func contact() -> SupportEmail {
        SupportEmail(
            subject: "Pocketfire support",
            body: "\n\n—\nApp version: \(appVersion)\n\(systemVersion)\n"
        )
    }

    /// A report of one reply. No chat text is included; the user can paste the reply in if they want to.
    @MainActor
    static func report(_ reason: ReportReason, modelID: String?) -> SupportEmail {
        SupportEmail(
            subject: "Reply report: \(reason.rawValue)",
            body: """
            Reason: \(reason.rawValue)
            Model: \(modelID ?? "Unknown")
            App version: \(appVersion)
            \(systemVersion)

            Nothing from your chat is included. To share the reply, paste it below.


            """
        )
    }
}

extension View {
    /// Opens `email` in the mail app when it's set. Without a mail app, shows the address with a
    /// Copy button instead.
    func supportEmail(_ email: Binding<SupportEmail?>) -> some View {
        modifier(SupportEmailModifier(email: email))
    }
}

private struct SupportEmailModifier: ViewModifier {
    @Environment(\.openURL) private var openURL
    @Binding var email: SupportEmail?
    /// The email that couldn't be opened, shown as an address to copy.
    @State private var fallback: SupportEmail?

    func body(content: Content) -> some View {
        content
            .onChange(of: email) { _, newValue in
                guard let newValue else { return }
                email = nil
                guard let url = newValue.url else {
                    fallback = newValue
                    return
                }
                openURL(url) { accepted in
                    if !accepted { fallback = newValue }
                }
            }
            .alert(
                "Email Pocketfire support",
                isPresented: Binding(get: { fallback != nil }, set: { if !$0 { fallback = nil } }),
                presenting: fallback
            ) { email in
                Button("Copy address") { UIPasteboard.general.string = AppLinks.supportEmail }
                Button("Copy address and details") {
                    UIPasteboard.general.string = "\(AppLinks.supportEmail)\n\n\(email.subject)\n\n\(email.body)"
                }
                Button("Cancel", role: .cancel) {}
            } message: { _ in
                Text("There's no mail app set up on this device. Write to \(AppLinks.supportEmail) from any email account.")
            }
    }
}

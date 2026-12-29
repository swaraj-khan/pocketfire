import DesignSystem
import SwiftUI

/// A Swift package that ships inside Pocketfire, with its license (and NOTICE, if it has one) bundled
/// in `Resources/Licenses` so they can be read offline.
///
/// Keep this list in step with `Package.resolved`: when a package is added, removed or updated, copy
/// its license files from the resolved checkout. Build-time-only packages (swift-syntax, used by
/// mlx-swift-lm's macros) don't ship in the app and aren't listed.
struct OpenSourcePackage: Identifiable {
    struct Document: Identifiable {
        let title: String
        /// File name in the bundle, without the `.txt` extension.
        let resource: String
        var id: String { resource }
    }

    let name: String
    let license: String
    let repository: URL
    let documents: [Document]
    var id: String { name }

    private static func github(_ path: String) -> URL {
        URL(string: "https://github.com/\(path)")!
    }

    static let all: [OpenSourcePackage] = [
        OpenSourcePackage(
            name: "EventSource", license: "MIT", repository: github("mattt/EventSource"),
            documents: [Document(title: "License", resource: "License-EventSource")]
        ),
        OpenSourcePackage(
            name: "MLX Swift", license: "MIT", repository: github("ml-explore/mlx-swift"),
            documents: [
                Document(title: "License", resource: "License-mlx-swift"),
                Document(title: "Third-party software", resource: "Notice-mlx-swift"),
                Document(title: "MLX", resource: "License-mlx"),
                Document(title: "MLX C", resource: "License-mlx-c"),
                Document(title: "{fmt}", resource: "License-fmt"),
            ]
        ),
        OpenSourcePackage(
            name: "MLX Swift LM", license: "MIT", repository: github("ml-explore/mlx-swift-lm"),
            documents: [Document(title: "License", resource: "License-mlx-swift-lm")]
        ),
        OpenSourcePackage(
            name: "Swift ASN.1", license: "Apache 2.0", repository: github("apple/swift-asn1"),
            documents: [
                Document(title: "License", resource: "License-swift-asn1"),
                Document(title: "Notice", resource: "Notice-swift-asn1"),
            ]
        ),
        OpenSourcePackage(
            name: "Swift Collections", license: "Apache 2.0", repository: github("apple/swift-collections"),
            documents: [Document(title: "License", resource: "License-swift-collections")]
        ),
        OpenSourcePackage(
            name: "Swift Crypto", license: "Apache 2.0", repository: github("apple/swift-crypto"),
            documents: [
                Document(title: "License", resource: "License-swift-crypto"),
                Document(title: "Notice", resource: "Notice-swift-crypto"),
            ]
        ),
        OpenSourcePackage(
            name: "Swift Hugging Face", license: "Apache 2.0", repository: github("huggingface/swift-huggingface"),
            documents: [Document(title: "License", resource: "License-swift-huggingface")]
        ),
        OpenSourcePackage(
            name: "Swift Jinja", license: "Apache 2.0", repository: github("huggingface/swift-jinja"),
            documents: [Document(title: "License", resource: "License-swift-jinja")]
        ),
        OpenSourcePackage(
            name: "Swift Numerics", license: "Apache 2.0", repository: github("apple/swift-numerics"),
            documents: [Document(title: "License", resource: "License-swift-numerics")]
        ),
        OpenSourcePackage(
            name: "Swift Transformers", license: "Apache 2.0", repository: github("huggingface/swift-transformers"),
            documents: [Document(title: "License", resource: "License-swift-transformers")]
        ),
        OpenSourcePackage(
            name: "VoiceComposer", license: "MIT", repository: github("ivan-magda/swift-voice-composer"),
            documents: [Document(title: "License", resource: "License-swift-voice-composer")]
        ),
        OpenSourcePackage(
            name: "yyjson", license: "MIT", repository: github("ibireme/yyjson"),
            documents: [Document(title: "License", resource: "License-yyjson")]
        ),
    ]
}

/// One package's full license text, followed by its notices.
struct LicenseTextView: View {
    let package: OpenSourcePackage

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Link(package.repository.absoluteString.replacingOccurrences(of: "https://", with: ""), destination: package.repository)
                    .font(.footnote)
                ForEach(package.documents) { document in
                    VStack(alignment: .leading, spacing: 8) {
                        if package.documents.count > 1 {
                            Text(document.title)
                                .font(.pocketfireHeadline)
                                .foregroundStyle(Palette.textPrimary)
                                .accessibilityAddTraits(.isHeader)
                        }
                        Text(Self.text(of: document))
                            .font(.caption.monospaced())
                            .foregroundStyle(Palette.textPrimary)
                            .textSelection(.enabled)
                    }
                }
            }
            .padding(Metrics.padding)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(Palette.background)
        .navigationTitle(package.name)
        .navigationBarTitleDisplayMode(.inline)
    }

    private static func text(of document: OpenSourcePackage.Document) -> String {
        guard let url = Bundle.main.url(forResource: document.resource, withExtension: "txt"),
              let text = try? String(contentsOf: url, encoding: .utf8)
        else { return "License text unavailable." }
        return text
    }
}

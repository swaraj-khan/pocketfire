import Foundation
import Testing
@testable import ModelHub

private let gib: UInt64 = 1_073_741_824

@Suite("Catalog")
struct CatalogTests {
    @Test func bundledCatalogDecodes() throws {
        let catalog = try Catalog.bundled()
        #expect(catalog.models.count >= 6)
        #expect(!catalog.embedders.isEmpty)
        #expect(Set(catalog.models.map(\.id)).count == catalog.models.count, "ids must be unique")
        for model in catalog.models + catalog.embedders {
            #expect(model.id.contains("/"), "\(model.id) should be a Hugging Face repo id")
            #expect(model.sizeBytes > 0)
            #expect(!model.capabilities.isEmpty)
        }
    }

    @Test func groupsBySizeTierInOrder() throws {
        let groups = try Catalog.bundled().grouped()
        let tiers = groups.map(\.tier)
        #expect(tiers == tiers.sorted())
        for group in groups {
            #expect(group.models.allSatisfy { $0.sizeTier == group.tier })
        }
    }

    @Test func searchFiltersByNameAndPublisher() throws {
        let catalog = try Catalog.bundled()
        let qwen = catalog.grouped(matching: "qwen").flatMap(\.models)
        #expect(!qwen.isEmpty)
        #expect(qwen.allSatisfy { $0.id.lowercased().contains("qwen") })
        #expect(catalog.grouped(matching: "Meta").flatMap(\.models).allSatisfy { $0.publisher == "Meta" })
        #expect(catalog.grouped(matching: "zzz-no-match").isEmpty)
    }

    @Test func capabilityFilterKeepsOnlyMatchingModels() throws {
        let catalog = try Catalog.bundled()
        let vision = catalog.grouped(requiring: [.vision]).flatMap(\.models)
        #expect(!vision.isEmpty)
        #expect(vision.allSatisfy { $0.has(.vision) })
        let both = catalog.grouped(requiring: [.vision, .reasoning]).flatMap(\.models)
        #expect(both.allSatisfy { $0.has(.vision) && $0.has(.reasoning) })
    }

    @Test func deviceFilterDropsModelsThatAreTooLarge() throws {
        let catalog = try Catalog.bundled()
        let device = DeviceProfile(physicalMemoryBytes: 4 * gib)
        let fitting = catalog.grouped(fittingOn: device).flatMap(\.models)
        #expect(!fitting.isEmpty)
        #expect(fitting.allSatisfy { device.fit(for: $0) != .tooLarge })
        #expect(fitting.count < catalog.models.count, "a 4 GB phone shouldn't fit every model")
    }

    @Test func contextLengthDecodesAndFallsBack() throws {
        let catalog = try Catalog.bundled()
        #expect((catalog.models + catalog.embedders).allSatisfy { ($0.contextLength ?? 0) > 0 })

        let json = Data("""
        {"id": "a/b", "name": "B", "publisher": "A", "parameters": "1B", "quantization": "4-bit",
         "sizeBytes": 1, "capabilities": ["text"], "license": "mit",
         "requiresLicenseAcceptance": false, "summary": ""}
        """.utf8)
        let model = try JSONDecoder().decode(CatalogModel.self, from: json)
        #expect(model.contextLength == nil)
        #expect(model.contextTokens == CatalogModel.fallbackContextLength)
    }

    @Test func recommendsStarterForEightGBPhone() throws {
        let catalog = try Catalog.bundled()
        let starter = catalog.recommendedStarter(for: DeviceProfile(physicalMemoryBytes: 8 * gib))
        #expect(starter?.id == "mlx-community/Qwen3-1.7B-4bit")
    }

    @Test func starterIsAlwaysAGeneralPurposeModel() throws {
        let catalog = try Catalog.bundled()
        for gigabytes in [4, 6, 8, 12, 16] {
            let starter = catalog.recommendedStarter(for: DeviceProfile(physicalMemoryBytes: UInt64(gigabytes) * gib))
            #expect(starter?.isGeneralPurpose == true, "\(gigabytes) GB")
        }
        #expect(catalog.models.contains { !$0.isGeneralPurpose }, "specialists exist and are excluded")
    }

    @Test func recommendsSomethingEvenOnFourGBPhone() throws {
        let catalog = try Catalog.bundled()
        let starter = catalog.recommendedStarter(for: DeviceProfile(physicalMemoryBytes: 4 * gib))
        #expect(starter != nil)
        #expect(starter.map { !$0.has(.vision) } == true)
    }
}

@Suite("Device fit")
struct DeviceFitTests {
    private func model(gb: Double) -> CatalogModel {
        CatalogModel(
            id: "test/model", name: "Test", publisher: "Test", parameters: "1B", quantization: "4-bit",
            sizeBytes: Int64(gb * 1_000_000_000), capabilities: [.text], license: "mit",
            requiresLicenseAcceptance: false, summary: ""
        )
    }

    @Test func sixGBBudgetIsAboutFourGB() {
        let budget = Double(DeviceProfile(physicalMemoryBytes: 6 * gib).memoryBudgetBytes) / Double(gib)
        #expect(budget > 3.8 && budget < 4.3)
    }

    @Test(arguments: [
        (0.4, ModelFit.runsWell),
        (2.2, ModelFit.runsWell),
        (2.9, ModelFit.tight),
        (4.0, ModelFit.tooLarge),
    ])
    func fitOnSixGBPhone(weightsGB: Double, expected: ModelFit) {
        let device = DeviceProfile(physicalMemoryBytes: 6 * gib)
        #expect(device.fit(for: model(gb: weightsGB)) == expected)
    }

    @Test func biggerPhonesNeverFitWorse() {
        let small = DeviceProfile(physicalMemoryBytes: 4 * gib)
        let large = DeviceProfile(physicalMemoryBytes: 12 * gib)
        let rank: (ModelFit) -> Int = { [.runsWell: 0, .tight: 1, .tooLarge: 2][$0]! }
        for gb in stride(from: 0.2, through: 8.0, by: 0.2) {
            #expect(rank(large.fit(for: model(gb: gb))) <= rank(small.fit(for: model(gb: gb))))
        }
    }

    @Test func sizeTiers() {
        #expect(model(gb: 0.5).sizeTier == .tiny)
        #expect(model(gb: 1.8).sizeTier == .small)
        #expect(model(gb: 3.0).sizeTier == .medium)
        #expect(model(gb: 6.0).sizeTier == .large)
    }
}

@Suite("Hugging Face")
struct HuggingFaceTests {
    private let token = "hf_abcdefghijklmnopqrstuvwxyz"

    @Test func recognizesTokenShape() {
        #expect(HuggingFaceClient.looksLikeToken(token))
        #expect(HuggingFaceClient.looksLikeToken("  \(token)\n"), "surrounding whitespace is trimmed")
        #expect(!HuggingFaceClient.looksLikeToken("abc"))
        #expect(!HuggingFaceClient.looksLikeToken("hf_short"))
        #expect(!HuggingFaceClient.looksLikeToken("hf_abc defghijklmnopqrstuvwxyz"))
    }

    @Test(arguments: [
        "https://huggingface.co/api/models",
        "https://cdn-lfs.huggingface.co/repos/file.safetensors",
    ])
    func sendsTokenToHuggingFace(url: String) {
        let request = HuggingFaceClient.authorize(URLRequest(url: URL(string: url)!), token: token)
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer \(token)")
    }

    @Test(arguments: [
        "https://example.com/file",
        "https://huggingface.co.evil.com/file",
        "https://nothuggingface.co/file",
        "http://huggingface.co/api/models",
    ])
    func neverSendsTokenElsewhere(url: String) {
        let request = HuggingFaceClient.authorize(URLRequest(url: URL(string: url)!), token: token)
        #expect(request.value(forHTTPHeaderField: "Authorization") == nil)
    }
}

@Suite("Model files")
struct ModelFilesTests {
    @Test func keepsOnlyWhatMLXNeeds() {
        let files = [
            RepoFile(path: "model.safetensors", size: 300),
            RepoFile(path: "model.safetensors.index.json", size: 1),
            RepoFile(path: "config.json", size: 1),
            RepoFile(path: "tokenizer.json", size: 1),
            RepoFile(path: "tokenizer_config.json", size: 1),
            RepoFile(path: "chat_template.jinja", size: 1),
            RepoFile(path: "merges.txt", size: 1),
            RepoFile(path: "tokenizer.model", size: 1),
            RepoFile(path: "README.md", size: 1),
            RepoFile(path: ".gitattributes", size: 1),
            RepoFile(path: "LICENSE.txt", size: 1),
            RepoFile(path: "model.gguf", size: 900),
            RepoFile(path: "original/consolidated.pth", size: 900),
            RepoFile(path: "onnx/config.json", size: 1),
            RepoFile(path: "images", size: 0, type: "directory"),
        ]
        let kept = Set(ModelFiles.required(from: files).map(\.path))
        #expect(kept == [
            "model.safetensors", "model.safetensors.index.json", "config.json", "tokenizer.json",
            "tokenizer_config.json", "chat_template.jinja", "merges.txt", "tokenizer.model",
        ])
    }

    @Test func decodesTreeResponse() throws {
        let json = Data("""
        [{"type":"file","oid":"a","size":1234,"path":"config.json"},
         {"type":"file","oid":"b","size":335450000,"path":"model.safetensors","lfs":{"oid":"c","size":335450000}}]
        """.utf8)
        let files = try JSONDecoder().decode([RepoFile].self, from: json)
        #expect(files.map(\.path) == ["config.json", "model.safetensors"])
        #expect(files[1].size == 335_450_000)
    }

    @Test func picksTheRightChecksumKind() throws {
        let json = Data("""
        [{"type":"file","oid":"ABC","size":3,"path":"config.json"},
         {"type":"file","oid":"b","size":9,"path":"model.safetensors","lfs":{"oid":"DEF","size":9}}]
        """.utf8)
        let files = try JSONDecoder().decode([RepoFile].self, from: json)
        #expect(files[0].expectedChecksum == .gitBlobSHA1("abc"))
        #expect(files[1].expectedChecksum == .sha256("def"))
        #expect(RepoFile(path: "x", size: 1).expectedChecksum == nil)
    }


    @Test func buildsURLsAndFolderNames() {
        #expect(ModelFiles.downloadURL(repo: "mlx-community/Qwen3-0.6B-4bit", path: "config.json").absoluteString
                == "https://huggingface.co/mlx-community/Qwen3-0.6B-4bit/resolve/main/config.json")
        #expect(ModelFiles.treeURL(repo: "mlx-community/Qwen3-0.6B-4bit").absoluteString
                == "https://huggingface.co/api/models/mlx-community/Qwen3-0.6B-4bit/tree/main")
        #expect(ModelFiles.folderName(for: "mlx-community/Qwen3-0.6B-4bit") == "mlx-community--Qwen3-0.6B-4bit")
    }
}

@Suite("File checksums")
struct FileChecksumTests {
    private func tempFile(_ contents: String) throws -> URL {
        let url = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try Data(contents.utf8).write(to: url)
        return url
    }

    @Test func sha256MatchesKnownValue() throws {
        let url = try tempFile("hello")
        defer { try? FileManager.default.removeItem(at: url) }
        #expect(try FileChecksum.hexDigest(of: url, kind: .sha256(""))
                == "2cf24dba5fb0a30e26e83b2ac5b9e29e1b161e5c1fa7425e73043362938b9824")
    }

    @Test func gitBlobIdMatchesGit() throws {
        // `printf hello | git hash-object --stdin`
        let url = try tempFile("hello")
        defer { try? FileManager.default.removeItem(at: url) }
        #expect(try FileChecksum.hexDigest(of: url, kind: .gitBlobSHA1(""))
                == "b6fc4c620b67d95f953a5c1c1230aaab5db5a1b0")
    }

    @Test func verifyThrowsOnMismatch() throws {
        let url = try tempFile("hello")
        defer { try? FileManager.default.removeItem(at: url) }
        #expect(throws: FileChecksum.MismatchError.self) {
            try FileChecksum.verify(url, matches: .sha256(String(repeating: "0", count: 64)), fileName: "x")
        }
        try FileChecksum.verify(
            url, matches: .sha256("2cf24dba5fb0a30e26e83b2ac5b9e29e1b161e5c1fa7425e73043362938b9824"), fileName: "x"
        )
    }
}

@Suite("Thinking filter")
struct ThinkingFilterTests {
    @Test func passesPlainAnswersThrough() {
        var filter = ThinkingFilter()
        filter.append("Dante Alighieri ")
        #expect(filter.append("was a poet.") == "Dante Alighieri was a poet.")
        #expect(filter.thinking.isEmpty)
    }

    @Test func hidesThinkingWhileStreamingAndAfter() {
        var filter = ThinkingFilter()
        #expect(filter.append("<thi") == "")
        #expect(filter.append("nk>Let me recall") == "")
        #expect(filter.thinking == "Let me recall")
        #expect(filter.append(" who he is.</think>\n\nDante ") == "Dante ")
        #expect(filter.append("was a poet.") == "Dante was a poet.")
        #expect(filter.thinking == "Let me recall who he is.")
    }

    @Test func dropsEmptyThinkBlockFromNonThinkingMode() {
        var filter = ThinkingFilter()
        #expect(filter.append("<think>\n\n</think>\n\nHello") == "Hello")
    }
}

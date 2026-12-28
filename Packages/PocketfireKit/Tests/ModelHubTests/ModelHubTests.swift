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

@Suite("Files needed to run")
struct ModelFilesNeededTests {
    @Test func weightsTokenizerAndConfigsAreNeeded() {
        for name in ["model.safetensors", "model-00001-of-00002.safetensors", "config.json", "tokenizer.json",
                     "tokenizer_config.json", "chat_template.jinja", "merges.txt", "preprocessor_config.json"] {
            #expect(ModelFiles.isNeededToRun(name), "\(name)")
        }
    }

    @Test func extrasAreOptional() {
        for name in ["README.md", "LICENSE.txt", "configuration.json", "notes.txt"] {
            #expect(!ModelFiles.isNeededToRun(name), "\(name)")
        }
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

@Suite("Hub models")
struct HubModelTests {
    @Test func parsesRepoReferences() {
        #expect(RepoReference.parse("mlx-community/Qwen3-1.7B-4bit") == "mlx-community/Qwen3-1.7B-4bit")
        #expect(RepoReference.parse("https://huggingface.co/mlx-community/Qwen3-1.7B-4bit/tree/main") == "mlx-community/Qwen3-1.7B-4bit")
        #expect(RepoReference.parse("  https://hf.co/mlx-community/gemma-3-1b-it-4bit  ") == "mlx-community/gemma-3-1b-it-4bit")
        #expect(RepoReference.parse("https://huggingface.co/models/org/name") == "org/name")
        #expect(RepoReference.parse("huggingface.co/mlx-community/Qwen3-1.7B-4bit") == "mlx-community/Qwen3-1.7B-4bit")
        #expect(RepoReference.parse("hf.co/org/name/tree/main") == "org/name")
        #expect(RepoReference.parse("https://example.com/org/name") == nil)
        #expect(RepoReference.parse("just-a-name") == nil)
        #expect(RepoReference.parse("org/../etc") == nil)
        #expect(RepoReference.parse("") == nil)
    }

    @Test func groupsVariants() {
        #expect(ModelVariants.baseName(of: "Qwen3-1.7B-4bit") == "Qwen3-1.7B")
        #expect(ModelVariants.baseName(of: "Llama-3.2-1B-Instruct-bf16") == "Llama-3.2-1B-Instruct")
        #expect(ModelVariants.baseName(of: "SmolLM2") == "SmolLM2")
        #expect(ModelVariants.quantizationLabel(ofName: "Qwen3-1.7B-8bit") == "8-bit")
        #expect(ModelVariants.quantizationLabel(ofName: "Qwen3-1.7B-bf16") == "BF16")
        #expect(ModelVariants.quantizationLabel(ofName: "gpt-oss-20b-MXFP4") == "4-bit (MXFP4)")
        #expect(ModelVariants.quantizationLabel(ofName: "Qwen3-1.7B") == nil)
        #expect(ModelVariants.quantizationLabel(ofName: "Qwen3-1.7B-4bit-DWQ-053125") == "4-bit (DWQ)")
        #expect(ModelVariants.baseName(of: "Qwen3-1.7B-4bit-DWQ-053125") == "Qwen3-1.7B")
        #expect(ModelVariants.baseName(of: "Qwen3-1.7B-MLX-MXFP4") == "Qwen3-1.7B")
        #expect(ModelVariants.quantizationLabel(ofName: "Qwen3-1.7B-MLX-MXFP4") == "4-bit (MXFP4)")
        #expect(ModelVariants.baseName(of: "Qwen3-4bit") == "Qwen3")
        let results = ["mlx-community/Qwen3-1.7B-4bit", "mlx-community/Qwen3-1.7B-8bit", "mlx-community/Qwen3-1.7B-bf16",
                       "mlx-community/Qwen3-17B-4bit", "other/Qwen3-1.7B-8bit", "mlx-community/Qwen3-1.7B-MLX-MXFP4",
                       "mlx-community/Qwen3-1.7B"].map { HubModelSummary(id: $0) }
        #expect(ModelVariants.siblings(of: "mlx-community/Qwen3-1.7B-4bit", in: results).map(\.id)
            == ["mlx-community/Qwen3-1.7B-8bit", "mlx-community/Qwen3-1.7B-bf16", "mlx-community/Qwen3-1.7B-MLX-MXFP4"])
    }

    @Test func readsTextConfig() throws {
        let json = #"""
        {"model_type": "qwen3", "hidden_size": 2048, "num_attention_heads": 16, "num_key_value_heads": 8,
         "head_dim": 128, "num_hidden_layers": 28, "max_position_embeddings": 40960,
         "quantization": {"group_size": 64, "bits": 4}}
        """#
        let config = try ModelConfigSummary.parse(Data(json.utf8))
        #expect(config.modelType == "qwen3")
        #expect(!config.hasVision)
        #expect(config.quantizationLabel == "4-bit")
        #expect(config.contextLength == 40960)
        // 2 (K and V) × 28 layers × 8 heads × 128 dims × 2 bytes per token.
        #expect(config.kvCacheBytes(tokens: 1) == 114_688)
        #expect(ModelConfigSummary.formatParameters(config.estimatedParameters(weightsBytes: 960_000_000)) == "1.7B")
    }

    @Test func readsVisionConfig() throws {
        let json = #"""
        {"model_type": "gemma3", "vision_config": {"hidden_size": 1152},
         "text_config": {"model_type": "gemma3_text", "num_hidden_layers": 26, "num_key_value_heads": 1,
                         "head_dim": 256, "max_position_embeddings": 32768}}
        """#
        let config = try ModelConfigSummary.parse(Data(json.utf8))
        #expect(config.hasVision)
        #expect(config.textModelType == "gemma3_text")
        #expect(config.contextLength == 32768)
        #expect(config.quantizationLabel == "16-bit")
        #expect(throws: ModelConfigSummary.ParseError.self) { try ModelConfigSummary.parse(Data(#"{"a": 1}"#.utf8)) }
    }

    @Test func decodesGatingAndFlagsUncensored() throws {
        let gated = try JSONDecoder().decode(HubModelInfo.self, from: Data(#"{"id": "a/b", "gated": "manual", "cardData": {"license": "gemma"}}"#.utf8))
        #expect(gated.isGated && gated.license == "gemma")
        let open = try JSONDecoder().decode(HubModelInfo.self, from: Data(#"{"id": "a/b", "gated": false, "tags": ["mlx"]}"#.utf8))
        #expect(!open.isGated && !open.looksUncensored)
        #expect(HubModelSummary(id: "mlx-community/Llama-3-8B-abliterated-4bit").looksUncensored)
        #expect(!HubModelSummary(id: "a/tts", tags: ["mlx-audio"], pipelineTag: "text-to-speech").isChatModel)
        #expect(HubModelSummary(id: "a/vlm", pipelineTag: "image-text-to-text").isChatModel)
        #expect(HubModelSummary(id: "a/llm").isChatModel)
    }

    @Test func buildsModelFromHub() {
        let config = ModelConfigSummary(modelType: "qwen3", quantizationBits: 4, contextLength: 40960)
        let files = [RepoFile(path: "model.safetensors", size: 900_000_000), RepoFile(path: "config.json", size: 1_000)]
        let model = CatalogModel.fromHub(
            repo: "mlx-community/Qwen3-1.7B-4bit", info: HubModelInfo(id: "x", isGated: true, license: "apache-2.0"),
            config: config, files: files
        )
        #expect(model.name == "Qwen3 1.7B · 4-bit")
        #expect(model.parameters == "1.7B")
        #expect(model.quantization == "4-bit")
        #expect(model.sizeBytes == 900_001_000)
        #expect(model.requiresLicenseAcceptance)
        #expect(model.contextLength == 40960)
        #expect(model.capabilities == [.text])
    }
}

@Suite("Content policy")
struct ContentPolicyTests {
    @Test func blocksUncensoredAndAdultNamesAndTags() {
        for repo in [
            "mlx-community/Llama-3-8B-abliterated-4bit", "someone/Qwen3-4B-Uncensored-MLX",
            "someone/model-NSFW-4bit", "someone/Erotic-Writer-8bit", "someone/Unfiltered-Chat",
        ] {
            #expect(ContentPolicy.isBlocked(repo: repo), "\(repo) should be blocked")
        }
        #expect(ContentPolicy.isBlocked(repo: "someone/writer-4bit", tags: ["mlx", "not-for-all-audiences"]))
        #expect(ContentPolicy.isBlocked(repo: "someone/writer-4bit", tags: ["NSFW"]))
        #expect(!ContentPolicy.isBlocked(repo: "mlx-community/Qwen3-1.7B-4bit", tags: ["mlx", "text-generation"]))
        #expect(HubModelSummary(id: "a/b", tags: ["uncensored"]).looksUncensored)
        #expect(HubModelInfo(id: "a/b", tags: ["not-for-all-audiences"]).looksUncensored)
    }

    @Test func noCatalogModelIsBlocked() throws {
        let catalog = try Catalog.bundled()
        for model in catalog.models + catalog.embedders {
            #expect(!ContentPolicy.isBlocked(repo: model.id), "\(model.id) is in the catalog but blocked")
        }
    }

    @Test func otherVersionsLeaveOutBlockedModels() {
        let results = [
            HubModelSummary(id: "mlx-community/Qwen3-4B-8bit"),
            HubModelSummary(id: "mlx-community/Qwen3-4B-4bit-DWQ", tags: ["not-for-all-audiences"]),
            HubModelSummary(id: "mlx-community/Qwen3-4B-abliterated-4bit"),
        ]
        #expect(ModelVariants.siblings(of: "mlx-community/Qwen3-4B-4bit", in: results).map(\.id) == ["mlx-community/Qwen3-4B-8bit"])
    }

    @Test func blockedErrorSaysWhatIsUnavailable() {
        #expect(ContentPolicy.BlockedError().localizedDescription == "This model isn't available in Pocketfire.")
        #expect(ContentPolicy.BlockedError(isAdapter: true).localizedDescription == "This adapter isn't available in Pocketfire.")
    }

    private var stubClient: HuggingFaceClient {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubHubProtocol.self]
        return HuggingFaceClient(session: URLSession(configuration: configuration))
    }

    @Test func downloadCheckRefusesBlockedNameWithoutAskingHub() async {
        await #expect(throws: ContentPolicy.BlockedError(isAdapter: true)) {
            try await stubClient.ensureAllowed(repo: "someone/style-uncensored-lora", token: nil, isAdapter: true)
        }
    }

    @Test func downloadCheckRefusesBlockedTags() async {
        await #expect(throws: ContentPolicy.BlockedError()) {
            try await stubClient.ensureAllowed(repo: "someone/adult-tagged", token: nil)
        }
    }

    @Test func downloadCheckFallsBackToNameWhenTagsCantLoad() async throws {
        try await stubClient.ensureAllowed(repo: "someone/clean", token: nil)
        try await stubClient.ensureAllowed(repo: "someone/unreachable", token: nil)
    }
}

/// Answers `/api/models/<repo>` from the repo name, so the tests never touch the network.
private final class StubHubProtocol: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let url = request.url, let client else { return }
        let repo = url.path().replacingOccurrences(of: "/api/models/", with: "")
        if repo.hasSuffix("unreachable") {
            client.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet))
            return
        }
        let tags = repo.hasSuffix("adult-tagged") ? #"["mlx", "not-for-all-audiences"]"# : #"["mlx"]"#
        let body = Data(#"{"id": "\#(repo)", "tags": \#(tags)}"#.utf8)
        let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!
        client.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client.urlProtocol(self, didLoad: body)
        client.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

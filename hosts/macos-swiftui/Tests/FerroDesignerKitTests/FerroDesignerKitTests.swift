import XCTest
@testable import FerroDesignerKit

private struct MockAssetGenerator: AssetGenerating {
    let fixedAsset: ForgeAsset
    func generate(
        prompt: String,
        modelID: String,
        providerLabel: String,
        palette: ThemePalette,
        currentAsset: ForgeAsset?
    ) async -> ForgeAsset {
        var out = fixedAsset
        out.prompt = prompt
        out.providerLabel = providerLabel
        return out
    }
}

final class FerroDesignerKitTests: XCTestCase {
    func testAllSixPalettesPassWCAG() {
        for id in ThemePaletteID.allCases {
            let p = ThemePalette.resolve(id)
            XCTAssertTrue(p.passesWCAG, "Palette \(id.rawValue) failed WCAG threshold")
            XCTAssertGreaterThanOrEqual(p.textOnCanvasContrast, p.minimumContrastRequired)
            XCTAssertGreaterThanOrEqual(p.accentButtonContrast, p.minimumContrastRequired)
        }
    }

    func testHarnessOrderingAlphabeticalAndLatestFirst() {
        let groups = HarnessDetectorClient.defaultProviderGroups()
        let names = groups.map(\.provider)
        XCTAssertEqual(names, ["Anthropic", "Google", "Local (Ollama)", "OpenAI"])

        let openai = groups.first(where: { $0.provider == "OpenAI" })!
        XCTAssertEqual(openai.models.first?.id, "gpt-6.3-astra")
        XCTAssertEqual(openai.models[1].id, "gpt-6.2-astra")
    }

    func testPKCEAndExpandedSecretRedaction() throws {
        let ch = try PKCEHelper.generateChallenge()
        XCTAssertEqual(ch.method, "S256")
        XCTAssertFalse(ch.verifier.isEmpty)
        XCTAssertFalse(ch.challenge.isEmpty)
        XCTAssertEqual(PKCEHelper.challenge(forVerifier: ch.verifier).challenge, ch.challenge)

        let dirty = "Authorization: Bearer tok123 Basic dXNlcjpwYXNz key=sk-ant-abc999 gh=ghp_12345 pat=github_pat_xyz fig=figd_abc99 aws=AKIAIOSFODNN7EXAMPLE url=https://alice:s3cr3t@example.com/repo access_token=at123 client_secret=cs999"
        let clean = SecretRedactor.redact(dirty)
        for leak in ["tok123", "dXNlcjpwYXNz", "sk-ant-abc999", "ghp_12345", "github_pat_xyz", "figd_abc99", "AKIAIOSFODNN7EXAMPLE", "s3cr3t", "at123", "cs999"] {
            XCTAssertFalse(clean.contains(leak), "Secret leaked: \(leak) in \(clean)")
        }
        XCTAssertTrue(clean.contains("[REDACTED]"))
    }

    func testPathValidatorsRejectTraversalAndBadSlugs() {
        XCTAssertNoThrow(try PathValidator.validateSlug("ferro-core-1"))
        XCTAssertThrowsError(try PathValidator.validateSlug("../evil"))
        XCTAssertThrowsError(try PathValidator.validateSlug("Bad_Slug"))
        XCTAssertNoThrow(try PathValidator.validateRepoFullName("Helms-AI/ferro-designer"))
        XCTAssertThrowsError(try PathValidator.validateRepoFullName("Helms-AI/"))
        XCTAssertThrowsError(try PathValidator.validateRepoFullName("../etc/passwd"))

        let root = URL(fileURLWithPath: "/tmp/ferro-root", isDirectory: true)
        XCTAssertTrue(PathValidator.isContained(child: root.appendingPathComponent("systems/a.ferro-ds"), within: root))
        XCTAssertFalse(PathValidator.isContained(child: root.appendingPathComponent("../escape"), within: root))
    }

    func testPersistenceStoreEmptyRoundTripAndPermissions() throws {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("ferro-persist-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tmp) }
        let store = DiskPersistenceStore(rootURL: tmp)

        XCTAssertTrue(store.loadProjects().isEmpty)
        XCTAssertTrue(store.loadDesignSystems().isEmpty)
        XCTAssertTrue(store.loadDeadLetters().isEmpty)
        XCTAssertTrue(store.loadForgeHistory().isEmpty)

        var settings = store.loadSettings()
        settings.paletteID = .obsidian
        settings.policy.allowStorageSync = true
        try store.saveSettings(settings)
        XCTAssertEqual(store.loadSettings().paletteID, .obsidian)
        XCTAssertTrue(store.loadSettings().policy.allowStorageSync)

        let attrs = try FileManager.default.attributesOfItem(atPath: tmp.appendingPathComponent("settings.json").path)
        XCTAssertEqual((attrs[.posixPermissions] as? Int), 0o600)

        let ds = DesignSystemModel.blank(id: "acme-ui", name: "Acme UI", paletteID: .obsidian)
        let lock = try store.saveDesignSystem(ds)
        XCTAssertEqual(lock.count, 64)
        let loaded = store.loadDesignSystems()
        XCTAssertEqual(loaded.count, 1)
        XCTAssertEqual(loaded[0].id, "acme-ui")
        XCTAssertTrue(FileManager.default.fileExists(atPath: tmp.appendingPathComponent("systems/acme-ui.ferro-ds/themes/obsidian.ferro").path))

        let proj = GitHubProject(id: "my-proj", name: "My Project", designSystemId: "acme-ui", repos: [
            LinkedRepo(fullName: "org/app", platformTarget: "web-react", syncPath: "tokens.css")
        ])
        try store.saveProjects([proj])
        XCTAssertEqual(store.loadProjects().count, 1)

        try store.saveDeadLetters([DeadLetterRecord(id: "d1", providerId: "s3-compatible", designSystemId: "acme-ui", reason: "timeout", attemptCount: 2)])
        XCTAssertEqual(store.loadDeadLetters().first?.attemptCount, 2)

        let asset = ForgeAsset(id: "lamp-one", prompt: "lamp", title: "Lamp", summary: "A lamp", providerLabel: "Test", kind: .scene3d, scene3d: ForgeSceneSpec(parts: [ForgeScenePart()]))
        try store.saveForgeAsset(asset)
        XCTAssertEqual(store.loadForgeHistory().first?.id, "lamp-one")
    }

    func testDesignSystemSaveLoadBundleAndTamperDetection() throws {
        let ds = DesignSystemModel.ferroCoreDefault()
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("ferro-ds-test-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tmp) }
        let lock = try ds.saveBundle(to: tmp)
        XCTAssertEqual(lock.count, 64)
        XCTAssertTrue(FileManager.default.fileExists(atPath: tmp.appendingPathComponent("themes/ferro.ferro").path))
        let reloaded = try DesignSystemModel.loadBundle(from: tmp)
        XCTAssertEqual(reloaded.id, ds.id)

        // Tamper with lock.sha256 -> must fail verification
        try Data("0000000000000000000000000000000000000000000000000000000000000000  design-system.json\n".utf8)
            .write(to: tmp.appendingPathComponent("receipts/lock.sha256"))
        XCTAssertThrowsError(try DesignSystemModel.loadBundle(from: tmp))
    }

    func testAuditLoggerLoadRecentAndPermissions() throws {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("ferro-audit-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tmp) }
        let logger = AuditLogger(fileURL: tmp.appendingPathComponent("audit.jsonl"))
        logger.append(category: "auth", detail: "Bearer secret_token_123")
        let events = logger.loadRecent(limit: 10)
        XCTAssertEqual(events.count, 1)
        XCTAssertFalse(events[0].detail.contains("secret_token_123"))
        let attrs = try FileManager.default.attributesOfItem(atPath: logger.fileURL.path)
        XCTAssertEqual((attrs[.posixPermissions] as? Int), 0o600)
    }

    func testLiveHarnessPayloadDecodingAndFallback() {
        let fenced3D = """
        ```json
        {"kind":"scene3d","title":"Studio Lamp","summary":"Modern lamp","scene3d":{"parts":[{"shape":"cylinder","radius":0.6,"height":0.2,"colorHex":"#222"}]}}
        ```
        """
        let decoded3D = LiveHarnessAssetGenerator.decodePayload(from: fenced3D, prompt: "desk lamp", providerLabel: "Claude Opus")
        XCTAssertEqual(decoded3D?.kind, .scene3d)
        XCTAssertEqual(decoded3D?.title, "Studio Lamp")
        XCTAssertEqual(decoded3D?.scene3d?.parts.count, 1)

        let raw2D = #"{"kind":"visual2d","title":"Brand Mark","summary":"Vector logo","svg":"<svg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 100 100'><circle cx='50' cy='50' r='40'/></svg>"}"#
        let decoded2D = LiveHarnessAssetGenerator.decodePayload(from: raw2D, prompt: "logo", providerLabel: "Claude Opus")
        XCTAssertEqual(decoded2D?.kind, .visual2d)
        XCTAssertTrue(decoded2D?.svgOrHtml?.contains("<svg") == true)
    }

    @MainActor
    func testStudioStoreUndoRedoAndLiveForgeGeneration() async {
        let tmpAudit = FileManager.default.temporaryDirectory.appendingPathComponent("audit-\(UUID().uuidString).jsonl")
        defer { try? FileManager.default.removeItem(at: tmpAudit) }
        let mockAsset = ForgeAsset(
            id: "gen-lamp-1",
            prompt: "desk lamp",
            title: "Brass Desk Lamp",
            summary: "Generated multi-part lamp.",
            providerLabel: "Claude Opus",
            kind: .scene3d,
            scene3d: ForgeSceneSpec(parts: [ForgeScenePart(name: "base", shape: .cylinder)])
        )
        let store = StudioStore(
            coreBridge: FerroCoreBridge(binaryURL: nil),
            secretStore: InMemorySecretStore(),
            auditLogger: AuditLogger(fileURL: tmpAudit),
            assetGenerator: MockAssetGenerator(fixedAsset: mockAsset)
        )
        store.navigate(to: .designSystem)
        store.setPalette(.obsidian)
        XCTAssertEqual(store.paletteID, .obsidian)
        store.undo()
        XCTAssertEqual(store.paletteID, .ferro)
        store.redo()
        XCTAssertEqual(store.paletteID, .obsidian)

        store.importClaudeDesignBase(name: "Acme DS", sourceId: "ds_99", mode: .linkedBase)
        XCTAssertEqual(store.activeDesignSystem.origin?.inheritanceMode, .linkedBase)
        XCTAssertEqual(store.storageProviders.count, 9)

        store.deadLetterQueue.append(DeadLetterRecord(id: "d1", providerId: "s3-compatible", reason: "timeout", timestamp: Date()))
        XCTAssertEqual(store.retryDeadLetters(), 1)
        XCTAssertTrue(store.deadLetterQueue.isEmpty)

        store.navigate(to: .assetForge)
        store.aiInput = "Generate a brass desk lamp"
        store.submitAssistantPrompt()
        try? await Task.sleep(nanoseconds: 80_000_000)
        XCTAssertEqual(store.currentForgeAsset.id, "gen-lamp-1")
        XCTAssertEqual(store.currentForgeAsset.title, "Brass Desk Lamp")
        XCTAssertFalse(store.isForging)
    }
}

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

    func testPKCEAndSecretRedaction() {
        let ch = PKCEHelper.generateChallenge()
        XCTAssertEqual(ch.method, "S256")
        XCTAssertFalse(ch.verifier.isEmpty)
        XCTAssertFalse(ch.challenge.isEmpty)
        XCTAssertEqual(PKCEHelper.challenge(forVerifier: ch.verifier).challenge, ch.challenge)

        let dirty = "Authorization: Bearer tok123 key=sk-ant-abc999 gh=ghp_12345 o=gho_98765"
        let clean = SecretRedactor.redact(dirty)
        XCTAssertFalse(clean.contains("tok123"))
        XCTAssertFalse(clean.contains("sk-ant-abc999"))
        XCTAssertFalse(clean.contains("ghp_12345"))
        XCTAssertFalse(clean.contains("gho_98765"))
        XCTAssertTrue(clean.contains("[REDACTED]"))
    }

    func testDesignSystemSaveBundleAndLockSha256() throws {
        let ds = DesignSystemModel.ferroCoreDefault()
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("ferro-ds-test-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tmp) }
        let lock = try ds.saveBundle(to: tmp)
        XCTAssertEqual(lock.count, 64)
        XCTAssertTrue(FileManager.default.fileExists(atPath: tmp.appendingPathComponent("design-system.json").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: tmp.appendingPathComponent("tokens.dtcg.json").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: tmp.appendingPathComponent("themes/dark.ferro").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: tmp.appendingPathComponent("receipts/lock.sha256").path))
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

        let fb3D = LiveHarnessAssetGenerator.synthesizeFallbackAsset(prompt: "architectural desk lamp", providerLabel: "Test", palette: .resolve(.ferro))
        XCTAssertEqual(fb3D.kind, .scene3d)
        XCTAssertGreaterThanOrEqual(fb3D.scene3d?.parts.count ?? 0, 4)

        let fb2D = LiveHarnessAssetGenerator.synthesizeFallbackAsset(prompt: "minimal logo icon", providerLabel: "Test", palette: .resolve(.ferro))
        XCTAssertEqual(fb2D.kind, .visual2d)
        XCTAssertTrue(fb2D.svgOrHtml?.contains("<svg") == true)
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

import XCTest
@testable import FerroDesignerKit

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

    @MainActor
    func testStudioStoreUndoRedoAndForgeProgression() async {
        let tmpAudit = FileManager.default.temporaryDirectory.appendingPathComponent("audit-\(UUID().uuidString).jsonl")
        defer { try? FileManager.default.removeItem(at: tmpAudit) }
        let store = StudioStore(
            coreBridge: FerroCoreBridge(binaryURL: nil),
            secretStore: InMemorySecretStore(),
            auditLogger: AuditLogger(fileURL: tmpAudit)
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

        store.simulateLiveForge(stepDelayMs: 0)
        try? await Task.sleep(nanoseconds: 50_000_000)
        XCTAssertEqual(store.forgeStage, .parametricBinding)
        XCTAssertFalse(store.isForging)
    }
}

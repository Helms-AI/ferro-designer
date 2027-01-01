import XCTest
import CoreGraphics
import ImageIO
@testable import FerroDesignerKit
import FerroWebConnectorsKit

private struct MockAssetGenerator: AssetGenerating {
    let result: Result<ForgeAsset, ForgeGenerationError>
    func generate(
        prompt: String,
        modelID: String,
        providerLabel: String,
        palette: ThemePalette,
        currentAsset: ForgeAsset?
    ) async -> Result<ForgeAsset, ForgeGenerationError> {
        switch result {
        case .success(var asset):
            asset.prompt = prompt
            asset.providerLabel = providerLabel
            return .success(asset)
        case .failure(let err):
            return .failure(err)
        }
    }
}

private struct MockHarnessDiscovery: HarnessDiscovering {
    let snapshot: HarnessDiscoverySnapshot
    func discover() async -> HarnessDiscoverySnapshot { snapshot }
}

private struct MockAssistantEngine: AssistantServing {
    let result: Result<AssistantReply, AssistantError>
    /// How long the reply takes. Tests must wait for the turn to finish, not for a fixed time.
    var delay: Duration = .zero
    func respond(
        prompt: String,
        modelID: String,
        modelLabel: String,
        context: AssistantContext
    ) async -> Result<AssistantReply, AssistantError> {
        try? await Task.sleep(for: delay)
        return result
    }
}

private struct EmptyProcessRunner: ProcessRunning {
    func resolveExecutable(_ name: String) -> String? { nil }
    func run(executable: String, args: [String], environment: [String: String], stdinData: Data?, cwd: URL?, timeoutSeconds: TimeInterval) async -> ProcessResult {
        ProcessResult(exitCode: 127, stdout: "", stderr: "not installed")
    }
}

private struct FakeGitHubProcessRunner: ProcessRunning {
    let responses: [String: ProcessResult]
    func resolveExecutable(_ name: String) -> String? { "/usr/bin/\(name)" }
    func run(executable: String, args: [String], environment: [String: String], stdinData: Data?, cwd: URL?, timeoutSeconds: TimeInterval) async -> ProcessResult {
        let key = args.prefix(2).joined(separator: " ")
        return responses[key] ?? ProcessResult(exitCode: 0, stdout: "[]", stderr: "")
    }
}

private final class MockURLOpener: URLOpening, @unchecked Sendable {
    var openedURLs: [URL] = []
    var onOpen: (@Sendable (URL) -> Void)?
    func open(_ url: URL) -> Bool {
        openedURLs.append(url)
        onOpen?(url)
        return true
    }
}

private struct MockTokenExchanger: OAuthTokenExchanging {
    let result: Result<String, ConnectorError>
    func exchangeCode(tokenURL: URL, clientId: String, code: String, redirectURI: String, codeVerifier: String) async -> Result<String, ConnectorError> {
        result
    }
}

private struct MockClaudeAuthProcessRunner: ProcessRunning {
    let statusJSON: String
    let loginExitCode: Int32
    let loginOutput: String
    func resolveExecutable(_ name: String) -> String? { name == "claude" ? "/usr/local/bin/claude" : nil }
    func run(executable: String, args: [String], environment: [String: String], stdinData: Data?, cwd: URL?, timeoutSeconds: TimeInterval) async -> ProcessResult {
        if args == ["auth", "status"] {
            return ProcessResult(exitCode: 0, stdout: statusJSON, stderr: "")
        }
        if args.starts(with: ["auth", "login"]) {
            return ProcessResult(exitCode: loginExitCode, stdout: loginOutput, stderr: "")
        }
        return ProcessResult(exitCode: 1, stdout: "", stderr: "unexpected args")
    }
}

final class FerroDesignerKitTests: XCTestCase {
    func testAllSevenBrandNeutralPalettesPassWCAG() {
        XCTAssertEqual(
            ThemePaletteID.allCases.map(\.rawValue),
            ["ferro", "ferro-light", "obsidian", "paper", "cobalt", "cobalt-light", "high-contrast"]
        )
        for id in ThemePaletteID.allCases {
            let p = ThemePalette.resolve(id)
            XCTAssertTrue(p.passesWCAG, "Palette \(id.rawValue) failed WCAG threshold")
            XCTAssertGreaterThanOrEqual(p.textOnCanvasContrast, p.minimumContrastRequired)
            XCTAssertGreaterThanOrEqual(p.accentButtonContrast, p.minimumContrastRequired)
        }
    }

    func testHarnessDiscoveryParsesRealDictSchemaAndLatestModels() async throws {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("ferro-hd-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tmp) }
        try FileManager.default.createDirectory(at: tmp.appendingPathComponent("harnesses"), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: tmp.appendingPathComponent("models-v1"), withIntermediateDirectories: true)

        let registry = """
        {
          "detectedIds": ["claude", "codex"],
          "harnesses": {
            "claude": {"id": "claude", "displayName": "Claude Code", "detected": true, "version": "2.1.358"},
            "codex": {"id": "codex", "displayName": "OpenAI Codex", "detected": true, "version": "1.0.0"}
          }
        }
        """
        try Data(registry.utf8).write(to: tmp.appendingPathComponent("registry.json"))

        let claudeDetail = """
        {"id": "claude", "configuredMcpServers": ["mobbin", "cloudflare"], "env": {"SECRET": "MUST_NOT_READ"}}
        """
        try Data(claudeDetail.utf8).write(to: tmp.appendingPathComponent("harnesses/claude.json"))

        let oldModels = """
        {"timestamp": 100, "result": {"source": "codex.debug.models", "status": "reported", "models": [{"id": "gpt-6.1-terra", "effort": {"status": "reported", "values": ["low"], "default": "low"}}]}}
        """
        let newModels = """
        {"timestamp": 200, "result": {"source": "codex.debug.models", "status": "reported", "models": [
          {"id": "gpt-6.2-astra", "effort": {"status": "reported", "values": ["low","high"], "default": "high"}},
          {"id": "gpt-6.3-astra", "effort": {"status": "reported", "values": ["low","medium","high","persistent"], "default": "medium"}}
        ]}}
        """
        try Data(oldModels.utf8).write(to: tmp.appendingPathComponent("models-v1/old.json"))
        try Data(newModels.utf8).write(to: tmp.appendingPathComponent("models-v1/new.json"))

        let claudeModels = """
        {"timestamp": 250, "result": {"source": "claude.initialize", "status": "reported", "models": [
          {"id": "default", "resolvedId": "claude-opus-5-6", "effort": {"status": "reported", "values": ["low","medium","high"], "default": "high"}}
        ]}}
        """
        try Data(claudeModels.utf8).write(to: tmp.appendingPathComponent("models-v1/claude.json"))

        let svc = LiveHarnessDiscoveryService(configRootURL: tmp, probeOllama: false)
        let snap = await svc.discover()
        XCTAssertEqual(snap.detectedHarnessIDs, ["claude", "codex"])
        XCTAssertEqual(snap.configuredMcpServerNames, ["cloudflare", "mobbin"])
        XCTAssertEqual(snap.providerGroups.map(\.provider), ["Anthropic", "OpenAI"])
        XCTAssertEqual(snap.providerGroups[1].models.first?.id, "gpt-6.3-astra")
        XCTAssertEqual(snap.providerGroups[1].models.first?.effortValues, ["low", "medium", "high", "persistent"])
        XCTAssertEqual(snap.providerGroups[0].models.first?.id, "claude-opus-5-6")

        let routes = HarnessDetectorClient.computeRoutes(snapshot: snap)
        XCTAssertEqual(routes.first(where: { $0.specialty == "token_architecture" })?.availability, "Ready")
        XCTAssertEqual(routes.first(where: { $0.specialty == "pattern_reference" })?.availability, "Fallback")
        XCTAssertEqual(routes.first(where: { $0.specialty == "offline_fast_edit" })?.availability, "Fallback")
    }

    func testSVGSanitizerStripsActiveContentAndExternalLinks() {
        let dirty = """
        <svg xmlns="http://www.w3.org/2000/svg" onload="alert(1)">
          <script>fetch('https://evil.example')</script>
          <iframe src="https://evil.example"></iframe>
          <foreignObject><div>bad</div></foreignObject>
          <a href="javascript:alert(2)"><circle cx="10" cy="10" r="5" onclick="evil()"/></a>
          <image xlink:href="https://evil.example/x.png"/>
        </svg>
        """
        let clean = SVGSanitizer.sanitize(dirty)
        XCTAssertFalse(clean.lowercased().contains("<script"))
        XCTAssertFalse(clean.lowercased().contains("<iframe"))
        XCTAssertFalse(clean.lowercased().contains("<foreignobject"))
        XCTAssertFalse(clean.lowercased().contains("onload="))
        XCTAssertFalse(clean.lowercased().contains("onclick="))
        XCTAssertFalse(clean.lowercased().contains("javascript:"))
        XCTAssertFalse(clean.lowercased().contains("https://evil.example"))
        XCTAssertTrue(clean.contains("<circle"))
    }

    func testLiveHarnessGeneratorFailsHonestlyWithoutFallback() async {
        let gen = LiveHarnessAssetGenerator(
            processRunner: EmptyProcessRunner(),
            ollamaBaseURL: URL(string: "http://127.0.0.1:1")!,
            timeoutSeconds: 1
        )
        let res = await gen.generate(
            prompt: "a desk lamp",
            modelID: "claude-opus-5-6",
            providerLabel: "Claude Opus",
            palette: .resolve(.ferro),
            currentAsset: nil
        )
        if case .failure(let err) = res {
            XCTAssertEqual(err, .noHarnessInstalled)
        } else {
            XCTFail("Expected honest failure when no harness is installed")
        }
    }

    func testPKCEAndExpandedSecretRedaction() throws {
        let ch = try PKCEHelper.generateChallenge()
        XCTAssertEqual(ch.method, "S256")
        XCTAssertFalse(ch.verifier.isEmpty)
        XCTAssertFalse(ch.challenge.isEmpty)
        XCTAssertEqual(PKCEHelper.challenge(forVerifier: ch.verifier).challenge, ch.challenge)

        let dirty = "Authorization: Bearer tok123 Basic dXNlcjpwYXNz key=sk-ant-abc999 gh=ghp_12345 pat=github_pat_xyz fig=figd_abc99 aws=AKIAIOSFODNN7EXAMPLE url=https://alice:s3cr3t@example.com/repo access_token=at123 client_secret=cs999"
        let clean = FerroDesignerKit.SecretRedactor.redact(dirty)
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

    /// A brand or a character can use a picture that was made long ago, so the library never forgets one by itself.
    func testTheAssetLibraryKeepsEveryAssetAndFindsForgottenOnes() throws {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("ferro-library-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tmp) }
        let store = DiskPersistenceStore(rootURL: tmp)
        for number in 1...120 {
            try store.saveForgeAsset(ForgeAsset(id: "a\(number)", prompt: "p", title: "t", summary: "s", providerLabel: "Test", kind: .visual2d, svgOrHtml: "<svg/>"))
        }
        XCTAssertEqual(store.loadForgeHistory().map(\.id), (1...120).reversed().map { "a\($0)" })

        // An earlier version dropped the oldest names from the list, and left their files.
        let list = tmp.appendingPathComponent("forge-history.json")
        try Data(#"{"schemaVersion":1,"assetIds":["a120","a119"]}"#.utf8).write(to: list)
        let found = store.loadForgeHistory().map(\.id)
        XCTAssertEqual(found.count, 120)
        XCTAssertEqual(Array(found.prefix(2)), ["a120", "a119"], "the listed assets keep their places")

        try store.deleteForgeAsset(id: "a7")
        XCTAssertFalse(store.loadForgeHistory().contains { $0.id == "a7" }, "a deleted asset stays deleted")
        XCTAssertEqual(store.loadForgeHistory().count, 119)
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

    func testLiveHarnessPayloadDecodingSanitizesSVG() {
        let fenced3D = """
        ```json
        {"kind":"scene3d","title":"Studio Lamp","summary":"Modern lamp","scene3d":{"parts":[{"shape":"cylinder","radius":0.6,"height":0.2,"colorHex":"#222"}]}}
        ```
        """
        let decoded3D = LiveHarnessAssetGenerator.decodePayload(from: fenced3D, prompt: "desk lamp", providerLabel: "Claude Opus")
        XCTAssertEqual(decoded3D?.kind, .scene3d)
        XCTAssertEqual(decoded3D?.title, "Studio Lamp")
        XCTAssertEqual(decoded3D?.scene3d?.parts.count, 1)

        let raw2D = #"{"kind":"visual2d","title":"Brand Mark","summary":"Vector logo","svg":"<svg xmlns='http://www.w3.org/2000/svg'><script>alert(1)</script><circle cx='50' cy='50' r='40'/></svg>"}"#
        let decoded2D = LiveHarnessAssetGenerator.decodePayload(from: raw2D, prompt: "logo", providerLabel: "Claude Opus")
        XCTAssertEqual(decoded2D?.kind, .visual2d)
        XCTAssertFalse(decoded2D?.svgOrHtml?.contains("<script") == true)
        XCTAssertTrue(decoded2D?.svgOrHtml?.contains("<circle") == true)
    }

    @MainActor
    func testStudioStoreBootstrapCleanStateUndoRedoAndAssistant() async throws {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("ferro-store-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tmp) }
        let mockAsset = ForgeAsset(
            id: "gen-lamp-1",
            prompt: "desk lamp",
            title: "Brass Desk Lamp",
            summary: "Generated multi-part lamp.",
            providerLabel: "Claude Opus",
            kind: .scene3d,
            scene3d: ForgeSceneSpec(parts: [ForgeScenePart(name: "base", shape: .cylinder)])
        )
        let snap = HarnessDiscoverySnapshot(
            detectedHarnessIDs: ["claude"],
            configuredMcpServerNames: ["mobbin"],
            providerGroups: [
                DetectedProviderGroup(
                    provider: "Anthropic",
                    harnessName: "Claude Code",
                    authSummary: "CLI",
                    models: [DetectedModel(id: "claude-opus-5-6", label: "Claude Opus 5 6", harnessId: "claude", effortValues: ["low", "high"], defaultEffort: "high")]
                )
            ],
            ollamaReachable: false
        )
        let reply = AssistantReply(
            text: "Switched recommendation to Ferro Light.",
            modelLabel: "Claude Opus · Auto-Parallel",
            proposal: DesignProposal(id: "p1", title: "Apply Ferro Light", detail: "Light mode", targetPalette: .ferroLight)
        )
        let store = StudioStore.isolated(
            coreBridge: FerroCoreBridge(binaryURL: nil),
            secretStore: InMemorySecretStore(),
            auditLogger: AuditLogger(fileURL: tmp.appendingPathComponent("audit.jsonl")),
            persistence: DiskPersistenceStore(rootURL: tmp),
            harnessDiscovery: MockHarnessDiscovery(snapshot: snap),
            assetGenerator: MockAssetGenerator(result: .success(mockAsset)),
            assistantEngine: MockAssistantEngine(result: .success(reply), delay: .milliseconds(240)),
            processRunner: EmptyProcessRunner()
        )
        await store.bootstrap()
        XCTAssertTrue(store.projects.isEmpty)
        XCTAssertTrue(store.designSystems.isEmpty)
        XCTAssertNil(store.currentForgeAsset)
        // A clean install chooses no model for the person: the menu says Auto and the Router picks.
        XCTAssertEqual(store.selectedModelID, "")
        XCTAssertEqual(store.selectedModelDisplay, "Auto")
        XCTAssertEqual(store.aiEffort, "")
        XCTAssertEqual(store.resolvedDispatchTarget(for: .tokenArchitecture).modelID, "claude-opus-5-6")
        // Only the providers the app has code for. The five it could never sign in to are not offered.
        XCTAssertEqual(
            store.storageProviders.map(\.id),
            ["local-vault", "folder", "icloud", "nextcloud-webdav", "s3-compatible"]
        )

        store.navigate(to: .designSystem)
        store.setPalette(.obsidian)
        XCTAssertEqual(store.paletteID, .obsidian)
        store.undo()
        XCTAssertEqual(store.paletteID, .ferro)
        store.redo()
        XCTAssertEqual(store.paletteID, .obsidian)

        // Assistant proposal on non-forge screen
        store.aiInput = "Suggest a lighter palette"
        store.submitAssistantPrompt()
        let deadline = ContinuousClock.now + .seconds(5)
        while store.isAssisting && ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertFalse(store.isAssisting, "The assistant did not finish its turn")
        XCTAssertEqual(store.messages.last?.proposal?.id, "p1")
        store.applyProposal("p1")
        XCTAssertEqual(store.paletteID, .ferroLight)

        // Asset Forge live generation + persistence
        store.navigate(to: .assetForge)
        store.aiInput = "Generate a brass desk lamp"
        store.submitAssistantPrompt()
        _ = try await XCTUnwrap(store.forgeTask).value.get()
        XCTAssertEqual(store.currentForgeAsset?.id, "gen-lamp-1")
        XCTAssertEqual(store.forgeHistory.count, 1)
        XCTAssertFalse(store.isForging)
    }

    func testGitHubServiceParsingDiffAndPolicyGate() async throws {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("ferro-gh-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tmp) }
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)

        let fakeRunner = FakeGitHubProcessRunner(responses: [
            "api user": ProcessResult(exitCode: 0, stdout: #"{"login":"octocat"}"#, stderr: ""),
            "api --paginate": ProcessResult(exitCode: 0, stdout: #"{"login":"acme-org"}"# + "\n" + #"{"login":"beta-org"}"#, stderr: ""),
        ])
        let svc = LiveGitHubService(processRunner: fakeRunner, searchRoots: [])
        let user = await svc.currentUser()
        XCTAssertEqual(user, .success("octocat"))
        let orgs = await svc.listOrgs()
        XCTAssertEqual(try orgs.get().map(\.login), ["acme-org", "beta-org"])

        let ndjsonRunner = MultiArgMockProcessRunner(handler: { _, args in
            if args.contains("user/repos?per_page=100&affiliation=owner,collaborator,organization_member&sort=updated") {
                let out = [
                    #"{"nameWithOwner":"octocat/personal","owner":"octocat","defaultBranch":"main","isPrivate":false,"isArchived":false,"description":"Personal","htmlUrl":"https://github.com/octocat/personal","canPush":true}"#,
                    #"{"nameWithOwner":"acme-org/web","owner":"acme-org","defaultBranch":"develop","isPrivate":true,"isArchived":false,"description":"Web app","htmlUrl":"https://github.com/acme-org/web","canPush":true}"#,
                    #"{"nameWithOwner":"ACME-ORG/web","owner":"acme-org","defaultBranch":"develop","isPrivate":true,"isArchived":false,"description":"Duplicate","htmlUrl":"https://github.com/acme-org/web","canPush":true}"#,
                    #"{"nameWithOwner":"partner/shared","owner":"partner","defaultBranch":"main","isPrivate":true,"isArchived":false,"description":"Collab","htmlUrl":"https://github.com/partner/shared","canPush":false}"#
                ].joined(separator: "\n")
                return ProcessResult(exitCode: 0, stdout: out, stderr: "")
            }
            if args.contains("orgs/octocat/repos?per_page=100&sort=updated") {
                return ProcessResult(exitCode: 1, stdout: "", stderr: "Not Found")
            }
            if args.contains("users/octocat/repos?per_page=100&sort=updated") {
                return ProcessResult(exitCode: 0, stdout: #"{"nameWithOwner":"octocat/personal","owner":"octocat","defaultBranch":"main","isPrivate":false}"#, stderr: "")
            }
            return ProcessResult(exitCode: 0, stdout: "[]", stderr: "")
        })
        let multiSvc = LiveGitHubService(processRunner: ndjsonRunner, searchRoots: [])
        let allRepos = try await multiSvc.listRepos(owner: nil).get()
        XCTAssertEqual(allRepos.count, 3)
        XCTAssertEqual(Set(allRepos.map(\.owner)), Set(["octocat", "acme-org", "partner"]))
        XCTAssertEqual(allRepos.first(where: { $0.nameWithOwner == "acme-org/web" })?.defaultBranch, "develop")
        let fallbackRepos = try await multiSvc.listRepos(owner: "octocat").get()
        XCTAssertEqual(fallbackRepos.first?.nameWithOwner, "octocat/personal")

        let ds = DesignSystemModel.blank(id: "live-ds", name: "Live DS", paletteID: .ferro)
        let css = ds.exportTarget("web-react")
        XCTAssertTrue(css.contains("--color-accent:"))
        XCTAssertTrue(ds.exportTarget("swiftui").contains("public enum DesignTokens"))
        XCTAssertTrue(ds.exportTarget("windows-winui3").contains("<ResourceDictionary"))

        let repo = LinkedRepo(fullName: "acme-org/web", platformTarget: "web-react", syncPath: "tokens.css", localPath: tmp.path)
        let diffNew = svc.inspectRepoDiff(repo: repo, exportedContent: css)
        XCTAssertTrue(diffNew.hasChanges)
        XCTAssertTrue(diffNew.diffPreview.contains("--- /dev/null"))
        try Data(css.utf8).write(to: tmp.appendingPathComponent("tokens.css"))
        let diffClean = svc.inspectRepoDiff(repo: repo, exportedContent: css)
        XCTAssertFalse(diffClean.hasChanges)
        XCTAssertEqual(diffClean.summary, "In Sync")

        let denied = await svc.createSyncPR(repo: repo, designSystem: ds, exportedContent: css, policy: ProcessPolicy())
        if case .failure(.policyDenied) = denied {
            // Expected fail-closed behavior.
        } else {
            XCTFail("Expected policyDenied when readOnlyDefault=true")
        }
    }

    func testConnectorServiceProbingPKCEAndLocalImport() throws {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("ferro-conn-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tmp) }
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)

        let secrets = InMemorySecretStore()
        let svc = LiveConnectorService(processRunner: EmptyProcessRunner(), registry: .isolated(in: tmp), urlOpener: RecordedPageOpener())
        let unauth = svc.probeConnectors(secretStore: secrets, configuredMcpServers: ["mobbin"])
        XCTAssertEqual(unauth.first(where: { $0.id == "claude-design" })?.isConnected, false)
        XCTAssertEqual(unauth.first(where: { $0.id == "figma" })?.isConnected, false)
        XCTAssertEqual(unauth.first(where: { $0.id == "mobbin" })?.status, "Connected · MCP")

        _ = secrets.save(account: "connector.figma", secret: "tok_test")
        let withKey = svc.probeConnectors(secretStore: secrets, configuredMcpServers: [])
        XCTAssertEqual(withKey.first(where: { $0.id == "figma" })?.status, "Connected · Keychain")
        svc.disconnect(connectorId: "figma", secretStore: secrets)
        XCTAssertFalse(secrets.hasSecret(account: "connector.figma"))

        // PKCE gated by policy
        if case .failure(.policyDenied) = svc.beginPKCEAuth(connectorId: "figma", policy: ProcessPolicy()) {
        } else { XCTFail("Expected PKCE policyDenied") }
        let opted = ProcessPolicy(readOnlyDefault: false, allowStorageSync: false, allowConnectorNetwork: true, allowLocal3dTools: false)
        if case .success(let ch) = svc.beginPKCEAuth(connectorId: "figma", policy: opted) {
            XCTAssertEqual(ch.method, "S256")
        } else { XCTFail("Expected PKCE challenge") }

        // Local DTCG JSON import
        let dtcgURL = tmp.appendingPathComponent("brand.tokens.json")
        let dtcg = ##"{"semantic":{"color.accent":{"$type":"color","$value":"#ef4444"}}}"##
        try Data(dtcg.utf8).write(to: dtcgURL)
        let imported = try svc.importLocalBundle(from: dtcgURL, mode: .fork)
        XCTAssertEqual(imported.tokens.first?.value, "#ef4444")
        XCTAssertEqual(imported.origin?.connector, "local-import")
    }

    func testStorageSyncServiceLocalCopyAndPartialDLQRetry() async throws {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("ferro-sync-\(UUID().uuidString)", isDirectory: true)
        let mirrorDir = tmp.appendingPathComponent("mirror", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tmp) }
        let persistence = DiskPersistenceStore(rootURL: tmp.appendingPathComponent("data", isDirectory: true))
        let svc = LiveStorageSyncService(processRunner: EmptyProcessRunner(), iCloudRootURL: tmp.appendingPathComponent("no-icloud"))

        let ds = DesignSystemModel.blank(id: "sync-ds", name: "Sync DS", paletteID: .ferro)
        let localRes = await svc.sync(system: ds, providerId: "local-vault", config: nil, persistence: persistence, policy: ProcessPolicy())
        if case .failure = localRes { XCTFail("Local vault sync should always succeed") }

        let opted = ProcessPolicy(readOnlyDefault: false, allowStorageSync: true, allowConnectorNetwork: false, allowLocal3dTools: false)
        let dlq = [
            DeadLetterRecord(id: "ok-1", providerId: "dropbox", designSystemId: "sync-ds", reason: "offline", attemptCount: 1),
            DeadLetterRecord(id: "fail-1", providerId: "s3-compatible", designSystemId: "sync-ds", reason: "no endpoint", attemptCount: 1)
        ]
        let configs: [String: StorageProviderConfig] = [
            "dropbox": StorageProviderConfig(localFolderPath: mirrorDir.path)
        ]
        let retry = await svc.retryDeadLetters(items: dlq, systems: [ds], configs: configs, persistence: persistence, policy: opted)
        XCTAssertEqual(retry.succeeded, 1)
        XCTAssertEqual(retry.remaining.count, 1)
        XCTAssertEqual(retry.remaining[0].id, "fail-1")
        XCTAssertEqual(retry.remaining[0].attemptCount, 2)
        XCTAssertTrue(FileManager.default.fileExists(atPath: mirrorDir.appendingPathComponent("sync-ds.ferro-ds/design-system.json").path))
    }

    func testOAuthLoopbackServerHappyPathAndStateMismatch() async throws {
        // Happy path
        let server1 = OAuthLoopbackServer()
        let port1 = try server1.start()
        let waitTask1 = Task { await server1.waitForCallback(expectedState: "state-ok", timeoutSeconds: 5) }
        try await Task.sleep(nanoseconds: 50_000_000)
        let cbURL1 = URL(string: "http://127.0.0.1:\(port1)/oauth/callback?code=authcode123&state=state-ok")!
        let (data1, resp1) = try await URLSession.shared.data(from: cbURL1)
        XCTAssertEqual((resp1 as? HTTPURLResponse)?.statusCode, 200)
        XCTAssertTrue(String(decoding: data1, as: UTF8.self).contains("Connected to Ferro Designer"))
        let res1 = await waitTask1.value
        XCTAssertEqual(res1, .success(OAuthLoopbackCallback(code: "authcode123", state: "state-ok")))

        // State mismatch (CSRF protection)
        let server2 = OAuthLoopbackServer()
        let port2 = try server2.start()
        let waitTask2 = Task { await server2.waitForCallback(expectedState: "expected-state", timeoutSeconds: 5) }
        try await Task.sleep(nanoseconds: 50_000_000)
        let cbURL2 = URL(string: "http://127.0.0.1:\(port2)/oauth/callback?code=authcode123&state=wrong-state")!
        let (_, resp2) = try await URLSession.shared.data(from: cbURL2)
        XCTAssertEqual((resp2 as? HTTPURLResponse)?.statusCode, 400)
        let res2 = await waitTask2.value
        XCTAssertEqual(res2, .failure(.stateMismatch))
    }

    func testConnectorAsyncProbeDetectsClaudeAuthStatus() async {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("ferro-conn-probe-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tmp) }
        let runner = MockClaudeAuthProcessRunner(
            statusJSON: #"{"loggedIn":true,"email":"alice@example.com","authMethod":"claude.ai"}"#,
            loginExitCode: 0,
            loginOutput: ""
        )
        let svc = LiveConnectorService(processRunner: runner, registry: .isolated(in: tmp), urlOpener: RecordedPageOpener())
        let records = await svc.probeConnectorsAsync(secretStore: InMemorySecretStore(), configuredMcpServers: [], configs: [:])
        let claude = records.first(where: { $0.id == "claude-design" })
        XCTAssertEqual(claude?.isConnected, true)
        XCTAssertEqual(claude?.status, "Connected · alice@example.com")
    }

    func testConnectorBrowserPKCEFlowForAnAddedServiceAndClaude() async throws {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("ferro-conn-pkce-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tmp) }
        try? FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        let isolatedRegistry = WebConnectorRegistryBridge(configDirectory: tmp, mdmPolicyURL: nil, vault: InMemorySecretVault())
        let secrets = InMemorySecretStore()
        let opted = ProcessPolicy(readOnlyDefault: false, allowStorageSync: false, allowConnectorNetwork: true, allowLocal3dTools: false)
        _ = try isolatedRegistry.addCustomService(
            id: "acme", displayName: "Acme", issuerURL: "https://acme.example.com",
            authorizeURL: "https://acme.example.com/authorize", tokenURL: "https://acme.example.com/token", scopes: ["read"]
        )

        // 1. A service the person added, without clientId -> honest missingClientConfiguration error
        let catalogSignIn = StubConnectorAccess()
        let ownSvc = LiveConnectorService(
            processRunner: EmptyProcessRunner(),
            tokenExchanger: MockTokenExchanger(result: .success("acme_mock_token_123")),
            registry: isolatedRegistry,
            access: catalogSignIn
        )
        let missingRes = await ownSvc.authenticate(connectorId: "acme", config: nil, policy: opted, secretStore: secrets, urlOpener: MockURLOpener())
        XCTAssertEqual(missingRes, .failure(.missingClientConfiguration("acme")))

        // 2. With the person's own clientId -> opens browser PKCE URL, receives loopback callback, exchanges token, saves the sign-in once
        let opener = MockURLOpener()
        opener.onOpen = { url in
            let comps = URLComponents(url: url, resolvingAgainstBaseURL: false)
            let q = Dictionary(uniqueKeysWithValues: (comps?.queryItems ?? []).map { ($0.name, $0.value ?? "") })
            XCTAssertEqual(url.host, "acme.example.com")
            XCTAssertEqual(q["client_id"], "test-own-client")
            XCTAssertEqual(q["code_challenge_method"], "S256")
            XCTAssertFalse((q["code_challenge"] ?? "").isEmpty)
            XCTAssertFalse((q["state"] ?? "").isEmpty)
            if let redir = q["redirect_uri"], let state = q["state"],
               let cbURL = URL(string: "\(redir)?code=acme_code_99&state=\(state)") {
                Task { _ = try? await URLSession.shared.data(from: cbURL) }
            }
        }
        let ownClient = ConnectorOAuthConfig(clientId: "test-own-client")
        let ownRes = await ownSvc.authenticate(connectorId: "acme", config: ownClient, policy: opted, secretStore: secrets, urlOpener: opener)
        if case .success(let outcome) = ownRes {
            XCTAssertEqual(outcome.connectorId, "acme")
        } else {
            XCTFail("Expected browser PKCE success, got \(ownRes)")
        }
        XCTAssertTrue(catalogSignIn.requested.isEmpty, "a service the person added signs in with their own client ID")
        XCTAssertFalse(secrets.hasSecret(account: "connector.acme"), "the sign-in is saved once, in the vault")
        let account = try XCTUnwrap(isolatedRegistry.loadAccounts().first { $0.providerID == "acme" })
        let grant = try XCTUnwrap(try isolatedRegistry.grantVault.loadGrant(for: AccountHandleID(value: account.accountHandleID)))
        XCTAssertEqual(grant.accessToken.exposeUTF8(), "acme_mock_token_123")
        XCTAssertEqual(grant.clientID, "test-own-client")
        XCTAssertEqual(grant.tokenEndpoint.absoluteString, "https://acme.example.com/token")
        let probed = ownSvc.probeConnectors(secretStore: secrets, configuredMcpServers: [])
        XCTAssertEqual(probed.first(where: { $0.id == "acme" })?.status, "Connected · Keychain")

        // Signing in again replaces the saved sign-in of the same account.
        _ = await ownSvc.authenticate(connectorId: "acme", config: ownClient, policy: opted, secretStore: secrets, urlOpener: opener)
        XCTAssertEqual(isolatedRegistry.loadAccounts().filter { $0.providerID == "acme" }.count, 1)

        // 3. Claude Design via `claude auth login --claudeai`
        let claudeRunner = MockClaudeAuthProcessRunner(
            statusJSON: #"{"loggedIn":true,"email":"alice@example.com","authMethod":"claude.ai"}"#,
            loginExitCode: 0,
            loginOutput: "Opening https://claude.ai/oauth/authorize?code=true"
        )
        let claudeSvc = LiveConnectorService(processRunner: claudeRunner, registry: isolatedRegistry, urlOpener: RecordedPageOpener())
        let claudeRes = await claudeSvc.authenticate(
            connectorId: "claude-design",
            config: nil,
            policy: opted,
            secretStore: secrets,
            urlOpener: MockURLOpener()
        )
        if case .success(let outcome) = claudeRes {
            XCTAssertTrue(outcome.summary.contains("alice@example.com"))
        } else {
            XCTFail("Expected Claude auth success, got \(claudeRes)")
        }
    }

    func testClaudeDesignDiscoveryAndManifestImport() throws {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("ferro-cd-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tmp) }
        let fm = FileManager.default

        let pluginA = tmp.appendingPathComponent("plugin-a", isDirectory: true)
        let pluginB = tmp.appendingPathComponent("plugin-b/skills/brand/references", isDirectory: true)
        let pluginsDir = tmp.appendingPathComponent("plugins", isDirectory: true)
        try fm.createDirectory(at: pluginA, withIntermediateDirectories: true)
        try fm.createDirectory(at: pluginB, withIntermediateDirectories: true)
        try fm.createDirectory(at: pluginsDir, withIntermediateDirectories: true)

        let installed = """
        {
          "plugins": {
            "brand-ds@org": [{"installPath": "\(pluginA.path)", "version": "0.7.0"}],
            "visual-kit@org": [{"installPath": "\(tmp.appendingPathComponent("plugin-b").path)", "version": "1.4.0"}]
          }
        }
        """
        try Data(installed.utf8).write(to: pluginsDir.appendingPathComponent("installed_plugins.json"))

        let manifest = """
        {
          "namespace": "BrandDS",
          "components": [
            {"name": "Button", "sourcePath": "components/core/Button.jsx"},
            {"name": "SiteHeader", "sourcePath": "components/layout/SiteHeader.jsx"}
          ],
          "cards": [
            {"name": "Contrast", "subtitle": "Maintain strong contrast across all controls."}
          ],
          "tokens": [
            {"name": "--teal-500", "value": "#008878", "kind": "color", "definedIn": "tokens/colors.css"},
            {"name": "--brand-primary", "value": "var(--teal-500)", "kind": "color", "definedIn": "tokens/semantic.css"},
            {"name": "--surface-page", "value": "#ffffff", "kind": "color", "definedIn": "tokens/semantic.css"},
            {"name": "--button-radius", "value": "4px", "kind": "radius", "definedIn": "tokens/semantic.css"}
          ],
          "brandFonts": [{"family": "Poppins", "tokens": ["--font-display"]}]
        }
        """
        try Data(manifest.utf8).write(to: pluginA.appendingPathComponent("_ds_manifest.json"))

        let designMD = """
        # Visual Kit
        - Keep surfaces quiet and edges aligned.
        | Role | CSS token | Dark | Light |
        | --- | --- | --- | --- |
        | Canvas | `--bg-canvas` | `#050a17` | `#fbfdff` |
        | Accent | `--accent` | `#347cff` | `#1647ac` |
        """
        try Data(designMD.utf8).write(to: pluginB.appendingPathComponent("DESIGN.md"))

        let svc = LiveClaudeDesignDiscoveryService(claudeRootURL: tmp, processRunner: EmptyProcessRunner())
        let discovered = svc.discoverAvailableSystems(linkedRepoPaths: [])
        XCTAssertEqual(discovered.count, 2)
        let brandItem = try XCTUnwrap(discovered.first(where: { $0.name == "Brand Ds" }))
        let visualItem = try XCTUnwrap(discovered.first(where: { $0.name == "Visual Kit" }))

        let importedBrand = try svc.importDiscoveredSystem(brandItem, customName: nil, mode: .linkedBase)
        XCTAssertEqual(importedBrand.origin?.connector, "claude-design")
        XCTAssertEqual(importedBrand.resolvedColorHex(named: "color.accent", fallback: ""), "#008878")
        XCTAssertEqual(importedBrand.defaultTheme, "ferro-light")
        XCTAssertEqual(importedBrand.components.count, 2)
        XCTAssertEqual(importedBrand.principles.first, "Maintain strong contrast across all controls.")
        XCTAssertEqual(importedBrand.typeScale.first?.family, "Poppins")

        let importedVisual = try svc.importDiscoveredSystem(visualItem, customName: "Visual Foundation", mode: .fork)
        XCTAssertEqual(importedVisual.name, "Visual Foundation")
        XCTAssertEqual(importedVisual.resolvedColorHex(named: "color.accent", fallback: ""), "#347cff")
        XCTAssertEqual(importedVisual.principles.first, "Keep surfaces quiet and edges aligned.")
    }

    func testClaudeHandoffHTMLAndPasteImport() async throws {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("ferro-handoff-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tmp) }
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)

        let html = """
        <!doctype html>
        <html><head><style>
        :root {
          --bg-canvas: #0f172a;
          --surface-card: #1e293b;
          --text-primary: #f8fafc;
          --brand-primary: #008878;
        }
        </style></head><body>Hello</body></html>
        """
        let htmlURL = tmp.appendingPathComponent("marketing-handoff.html")
        try Data(html.utf8).write(to: htmlURL)

        let svc = LiveClaudeDesignDiscoveryService(claudeRootURL: tmp, processRunner: EmptyProcessRunner())
        let fromHTML = try await svc.importHandoffFileOrArchive(from: htmlURL, customName: nil, mode: .fork)
        XCTAssertEqual(fromHTML.resolvedColorHex(named: "color.canvas", fallback: ""), "#0f172a")
        XCTAssertEqual(fromHTML.resolvedColorHex(named: "color.accent", fallback: ""), "#008878")
        XCTAssertEqual(fromHTML.origin?.connector, "claude-design")

        let pastedRes = await svc.extractFromPastedContent(
            ":root { --bg-canvas: #111827; --surface-card: #1f2937; --brand-primary: #60a5fa; }",
            name: "Pasted Theme",
            mode: .linkedBase
        )
        let fromPaste = try pastedRes.get()
        XCTAssertEqual(fromPaste.name, "Pasted Theme")
        XCTAssertEqual(fromPaste.resolvedColorHex(named: "color.accent", fallback: ""), "#60a5fa")
    }

    func testRenderedDesignSystemRoundTripAndBundleAssets() throws {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("ferro-rt-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tmp) }
        let fm = FileManager.default

        // Build a Helms-style DESIGN.md plugin with sibling assets/
        let pluginRoot = tmp.appendingPathComponent("helms-plugin", isDirectory: true)
        let refDir = pluginRoot.appendingPathComponent("skills/helms-design/references", isDirectory: true)
        let assetsDir = pluginRoot.appendingPathComponent("assets", isDirectory: true)
        try fm.createDirectory(at: refDir, withIntermediateDirectories: true)
        try fm.createDirectory(at: assetsDir, withIntermediateDirectories: true)
        try Data("<svg xmlns=\"http://www.w3.org/2000/svg\" viewBox=\"0 0 16 16\"><rect width=\"16\" height=\"16\" fill=\"#347cff\"/></svg>".utf8)
            .write(to: assetsDir.appendingPathComponent("mark.svg"))

        let designMD = """
        # Helms Design
        Helms is a dark, dense interface system for agentic software with square corners and a hairline grid.

        ## Themes
        - Dark is the primary theme and the default; Light is its daylight twin.

        ## Voice
        - Write like an operator's console: short, literal, present tense.

        ## Colors
        | Role | CSS token | Dark | Light |
        | --- | --- | --- | --- |
        | Canvas | `--bg-canvas` | `#050a17` | `#fbfdff` |
        | Surface | `--bg-surface` | `#0c1428` | `#ffffff` |
        | Text | `--text-primary` | `#edf2ff` | `#080f20` |
        | Accent | `--accent` | `#347cff` | `#1647ac` |
        | Signal | `--signal` | `#ff6b16` | `#b03e08` |

        ## Type
        | Role | Spec |
        | --- | --- |
        | Hero | Space Grotesk, 600 |
        | Body | Geist, 400 |

        Mentioned component: `TelemetryCard` and `FilterMenu`.
        """
        try Data(designMD.utf8).write(to: refDir.appendingPathComponent("DESIGN.md"))

        let svc = LiveClaudeDesignDiscoveryService(claudeRootURL: tmp, processRunner: EmptyProcessRunner())
        let discoveredItem = DiscoveredDesignSystem(
            id: "helms-design",
            name: "Helms Design",
            version: "1.4.0",
            sourceKind: .claudePlugin,
            sourceLabel: "Plugin · helms-design@helms-ai",
            rootPath: refDir.appendingPathComponent("DESIGN.md").path,
            summary: "Design spec (DESIGN.md)"
        )
        let payload = try svc.importDiscoveredPayload(discoveredItem, customName: nil, mode: .linkedBase)

        // Verify Dark + Light extraction, narrative fields, motion/radius/spacing, components, and asset discovery
        XCTAssertEqual(payload.model.resolvedColorHex(named: "color.canvas", lightMode: false, fallback: ""), "#050a17")
        XCTAssertEqual(payload.model.resolvedColorHex(named: "color.canvas", lightMode: true, fallback: ""), "#fbfdff")
        XCTAssertEqual(payload.model.resolvedColorHex(named: "color.accent", lightMode: false, fallback: ""), "#347cff")
        XCTAssertEqual(payload.model.resolvedColorHex(named: "color.accent", lightMode: true, fallback: ""), "#1647ac")
        XCTAssertTrue(payload.model.tagline.lowercased().contains("dark, dense interface system"))
        XCTAssertTrue(payload.model.overview.contains("agentic software"))
        XCTAssertFalse(payload.model.themesNotes.isEmpty)
        XCTAssertFalse(payload.model.voiceGuidelines.isEmpty)
        XCTAssertTrue(payload.model.tokens.contains(where: { $0.dtcgType == "spacing" }))
        XCTAssertTrue(payload.model.tokens.contains(where: { $0.dtcgType == "radius" }))
        XCTAssertTrue(payload.model.tokens.contains(where: { $0.dtcgType == "shadow" }))
        XCTAssertTrue(payload.model.tokens.contains(where: { $0.dtcgType == "duration" }))
        XCTAssertTrue(payload.model.tokens.contains(where: { $0.dtcgType == "cubicBezier" }))
        XCTAssertTrue(payload.model.components.contains(where: { $0.name == "TelemetryCard" }))
        XCTAssertTrue(payload.model.components.contains(where: { $0.name == "FilterMenu" }))
        XCTAssertEqual(payload.model.typeScale.count, 2)
        XCTAssertTrue(payload.model.assets.contains(where: { $0.name == "mark.svg" }))
        XCTAssertTrue(payload.bundledFiles.contains(where: { $0.relativeDestPath == "assets/mark.svg" }))

        // Persist bundle + resources, then reload from fresh store instance (simulating app reopen)
        let dataRoot = tmp.appendingPathComponent("data", isDirectory: true)
        let store1 = DiskPersistenceStore(rootURL: dataRoot)
        _ = try store1.saveDesignSystem(payload.model)
        let pairs = payload.bundledFiles.map { (sourceURL: $0.sourceURL, relativeDestPath: $0.relativeDestPath) }
        try store1.copyDirectoryResources(from: pairs, intoBundle: payload.model.id)

        let store2 = DiskPersistenceStore(rootURL: dataRoot)
        let reloaded = try XCTUnwrap(store2.loadDesignSystems().first(where: { $0.id == "helms-design" }))
        XCTAssertEqual(reloaded.tagline, payload.model.tagline)
        XCTAssertEqual(reloaded.overview, payload.model.overview)
        XCTAssertEqual(reloaded.themesNotes, payload.model.themesNotes)
        XCTAssertEqual(reloaded.voiceGuidelines, payload.model.voiceGuidelines)
        XCTAssertEqual(reloaded.resolvedColorHex(named: "color.accent", lightMode: true, fallback: ""), "#1647ac")
        XCTAssertEqual(reloaded.assets, payload.model.assets)
        XCTAssertTrue(store2.listBundleFiles(for: reloaded.id).contains(where: { $0.relativePath == "assets/mark.svg" }))
    }

    func testZipHandoffRetainsAssetsUntilCopiedAndCleansUp() async throws {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("ferro-zip-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tmp) }
        let fm = FileManager.default

        let srcDir = tmp.appendingPathComponent("archive-src", isDirectory: true)
        let assetsDir = srcDir.appendingPathComponent("assets", isDirectory: true)
        try fm.createDirectory(at: assetsDir, withIntermediateDirectories: true)
        try Data("<svg xmlns=\"http://www.w3.org/2000/svg\" viewBox=\"0 0 8 8\"><circle cx=\"4\" cy=\"4\" r=\"3\"/></svg>".utf8)
            .write(to: assetsDir.appendingPathComponent("logo.svg"))
        try Data("# Zip Kit\n| Role | Token | Dark | Light |\n| --- | --- | --- | --- |\n| Canvas | `--bg-canvas` | `#050a17` | `#fbfdff` |\n| Accent | `--accent` | `#347cff` | `#1647ac` |\n".utf8)
            .write(to: srcDir.appendingPathComponent("DESIGN.md"))

        let zipURL = tmp.appendingPathComponent("zip-kit.zip")
        let runner = LiveProcessRunner()
        let zipBin = try XCTUnwrap(runner.resolveExecutable("zip"))
        let zipRes = await runner.run(executable: zipBin, args: ["-qr", zipURL.path, "DESIGN.md", "assets"], cwd: srcDir, timeoutSeconds: 15)
        XCTAssertEqual(zipRes.exitCode, 0)

        let svc = LiveClaudeDesignDiscoveryService(claudeRootURL: tmp, processRunner: runner)
        let payload = try await svc.importHandoffPayload(from: zipURL, customName: "Zip Kit", mode: .fork)
        let tempDir = try XCTUnwrap(payload.temporaryDirectoryToCleanup)
        XCTAssertTrue(fm.fileExists(atPath: tempDir.path))
        let firstAsset = try XCTUnwrap(payload.bundledFiles.first(where: { $0.relativeDestPath == "assets/logo.svg" }))
        XCTAssertTrue(fm.fileExists(atPath: firstAsset.sourceURL.path))

        let store = DiskPersistenceStore(rootURL: tmp.appendingPathComponent("store", isDirectory: true))
        _ = try store.saveDesignSystem(payload.model)
        try store.copyDirectoryResources(from: payload.bundledFiles.map { ($0.sourceURL, $0.relativeDestPath) }, intoBundle: payload.model.id)
        try fm.removeItem(at: tempDir)

        XCTAssertFalse(fm.fileExists(atPath: tempDir.path))
        XCTAssertTrue(store.listBundleFiles(for: payload.model.id).contains(where: { $0.relativePath == "assets/logo.svg" }))
    }

    func testFerroUIControlMapperCoversCanonicalAndCustomControls() {
        XCTAssertEqual(FerroUIControlMapper.controlId(forName: "Button", group: "Actions"), "UiButton")
        XCTAssertEqual(FerroUIControlMapper.controlId(forName: "SegmentedControl", group: "Actions"), "SegmentedControl")
        XCTAssertEqual(FerroUIControlMapper.controlId(forName: "InstallCommand", group: "Actions"), "InstallCommand")
        XCTAssertEqual(FerroUIControlMapper.controlId(forName: "InlineConfirm", group: "Feedback"), "InlineConfirm")
        XCTAssertEqual(FerroUIControlMapper.controlId(forName: "Switch", group: "Forms"), "UiToggle")
        XCTAssertEqual(FerroUIControlMapper.controlId(forName: "Select", group: "Forms"), "UiPicker")
        XCTAssertEqual(FerroUIControlMapper.controlId(forName: "StatusLight", group: "Status"), "StatusLight")
        XCTAssertEqual(FerroUIControlMapper.controlId(forName: "StatusNote", group: "Feedback"), "StatusBanner")
        XCTAssertEqual(FerroUIControlMapper.controlId(forName: "Tag", group: "Status"), "UiBadge")
        XCTAssertEqual(FerroUIControlMapper.controlId(forName: "Kind", group: "Status"), "KindChip")
        XCTAssertEqual(FerroUIControlMapper.controlId(forName: "Toast", group: "Feedback"), "ToastItem")
        XCTAssertEqual(FerroUIControlMapper.controlId(forName: "Skeleton", group: "Atoms"), "Skeleton")
        XCTAssertEqual(FerroUIControlMapper.controlId(forName: "Node", group: "Status"), "SignalNode")
        XCTAssertEqual(FerroUIControlMapper.controlId(forName: "Marker", group: "Console"), "RouteMarker")
        XCTAssertEqual(FerroUIControlMapper.controlId(forName: "SiteHeader", group: "Navigation"), "SiteHeader")
        XCTAssertEqual(FerroUIControlMapper.controlId(forName: "SiteFooter", group: "Layout"), "SiteFooter")
        XCTAssertEqual(FerroUIControlMapper.controlId(forName: "Breadcrumbs", group: "Molecules"), "Breadcrumbs")
        XCTAssertEqual(FerroUIControlMapper.controlId(forName: "StatusBar", group: "Navigation"), "StatusBar")
        XCTAssertEqual(FerroUIControlMapper.controlId(forName: "Label", group: "Text"), "SectionLabel")
        XCTAssertEqual(FerroUIControlMapper.controlId(forName: "Field", group: "Forms"), "FormField")
        XCTAssertEqual(FerroUIControlMapper.controlId(forName: "Textarea", group: "Forms"), "TextArea")
        XCTAssertEqual(FerroUIControlMapper.controlId(forName: "Composer", group: "Console"), "PromptComposer")
        XCTAssertEqual(FerroUIControlMapper.controlId(forName: "Panel", group: "Containers"), "UiCard")
        XCTAssertEqual(FerroUIControlMapper.controlId(forName: "ProjectCard", group: "Containers"), "ProjectCard")
        XCTAssertEqual(FerroUIControlMapper.controlId(forName: "NewsCard", group: "Cards"), "ProjectCard")
        XCTAssertEqual(FerroUIControlMapper.controlId(forName: "PillarCard", group: "Cards"), "ProjectCard")
        XCTAssertEqual(FerroUIControlMapper.controlId(forName: "ServiceCard", group: "Cards"), "ProjectCard")
        XCTAssertEqual(FerroUIControlMapper.controlId(forName: "TeamCard", group: "Cards"), "ProjectCard")
        XCTAssertEqual(FerroUIControlMapper.controlId(forName: "FeatureCard", group: "Cards"), "ProjectCard")
        XCTAssertEqual(FerroUIControlMapper.controlId(forName: "DataTable", group: "Data"), "DataTable")
        XCTAssertEqual(FerroUIControlMapper.controlId(forName: "Facts", group: "Data"), "SplitMetricStripFrame")
        XCTAssertEqual(FerroUIControlMapper.controlId(forName: "StatCounter", group: "Core"), "SplitMetricStripFrame")
        XCTAssertEqual(FerroUIControlMapper.controlId(forName: "Accordion", group: "Core"), "Accordion")
        XCTAssertEqual(FerroUIControlMapper.controlId(forName: "AttentionList", group: "Console"), "SplitAlertStackFrame")
        XCTAssertEqual(FerroUIControlMapper.controlId(forName: "BrandMark", group: "Brand"), "BrandMark")
        XCTAssertEqual(FerroUIControlMapper.controlId(forName: "Logo", group: "Brand"), "BrandMark")
        XCTAssertEqual(FerroUIControlMapper.controlId(forName: "ProductMark", group: "Brand"), "ProductMark")
        XCTAssertEqual(FerroUIControlMapper.controlId(forName: "Avatar", group: "Console"), "AvatarItem")
        XCTAssertEqual(FerroUIControlMapper.controlId(forName: "Fingerprint", group: "Console"), "FingerprintBadge")
        XCTAssertEqual(FerroUIControlMapper.controlId(forName: "Console", group: "Console"), "Console")
        XCTAssertEqual(FerroUIControlMapper.controlId(forName: "Envelope", group: "Console"), "EnvelopeCard")
        XCTAssertEqual(FerroUIControlMapper.controlId(forName: "AgentStage", group: "Brand"), "AgentStage")
        XCTAssertEqual(FerroUIControlMapper.controlId(forName: "Reveal", group: "Motion"), "RevealBlock")
        XCTAssertEqual(FerroUIControlMapper.controlId(forName: "QuantumWidget", group: "Experimental"), "GenericCard")

        let expectedDSCatalogPairs: [(String, String)] = [
            ("SegmentedControl", "segmented_control"),
            ("StatusLight", "status_light"),
            ("InstallCommand", "install_command"),
            ("InlineConfirm", "inline_confirm"),
            ("SiteHeader", "site_header"),
            ("SiteFooter", "site_footer"),
            ("ProjectCard", "project_card"),
            ("KindChip", "kind_chip"),
            ("SectionLabel", "section_label"),
            ("SignalNode", "signal_node"),
            ("RouteMarker", "route_marker"),
            ("BrandMark", "brand_mark"),
            ("ProductMark", "product_mark"),
            ("FingerprintBadge", "fingerprint_badge"),
            ("EnvelopeCard", "envelope_card"),
            ("AgentStage", "agent_stage"),
            ("RevealBlock", "reveal_block"),
            ("SplitMetricStripFrame", "stat_counter")
        ]
        XCTAssertEqual(expectedDSCatalogPairs.count, 18)
        for (ctrl, dsID) in expectedDSCatalogPairs {
            XCTAssertEqual(FerroUIControlMapper.dsCatalogId(forControlId: ctrl), dsID)
        }
        XCTAssertNil(FerroUIControlMapper.dsCatalogId(forControlId: "GenericCard"))
    }

    func testBackwardCompatibleDecodeOfLegacyDesignSystemAndAppSettings() throws {
        let legacyDSJSON = """
        {
          "id": "legacy-ds",
          "name": "Legacy System",
          "version": "1.0.0",
          "defaultTheme": "ferro",
          "principles": ["Keep it simple."],
          "tokens": [{"tier": "semantic", "name": "color.canvas", "dtcgType": "color", "value": "#0b0d12"}],
          "typeScale": [{"role": "Body", "family": "System UI", "sizePx": 14, "weight": 400, "lineHeightPct": 150}],
          "components": [{"name": "Button", "tierLabel": "atom", "states": ["default"], "collapsePx": 240, "roleContract": "button"}]
        }
        """
        let decoded = try JSONDecoder().decode(DesignSystemModel.self, from: Data(legacyDSJSON.utf8))
        XCTAssertEqual(decoded.tokens.first?.usage, "")
        XCTAssertEqual(decoded.tokens.first?.cssVar, "")
        XCTAssertEqual(decoded.typeScale.first?.fontCategory, "sans")
        XCTAssertEqual(decoded.typeScale.first?.isUppercase, false)
        XCTAssertEqual(decoded.components.first?.group, "Core")
        XCTAssertTrue(decoded.atAGlance.isEmpty)
        XCTAssertTrue(decoded.motionRules.isEmpty)
        XCTAssertTrue(decoded.motionEffects.isEmpty)
        XCTAssertTrue(decoded.darkTokenOverrides.isEmpty)
        XCTAssertTrue(decoded.lightShadowOverrides.isEmpty)
        XCTAssertNil(decoded.coverArtRelativePath)
        XCTAssertFalse(decoded.prefersSquareGeometry)

        let legacySettingsJSON = """
        {"schemaVersion": 1, "activeScreen": "designSystem", "paletteID": "ferro"}
        """
        let settings = try JSONDecoder().decode(AppSettings.self, from: Data(legacySettingsJSON.utf8))
        XCTAssertTrue(settings.designSystemLightModeByID.isEmpty)
    }

    func testDownloadsDiscoveryAndRealHelmsDesignSystemExport() async throws {
        let zipURL = URL(fileURLWithPath: "/Users/ryan/Downloads/helms.ai design system.zip")
        guard FileManager.default.fileExists(atPath: zipURL.path) else {
            throw XCTSkip("helms.ai design system.zip not present on machine")
        }
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("ferro-helms-real-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tmp) }
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)

        let svc = LiveClaudeDesignDiscoveryService(
            claudeRootURL: tmp,
            downloadsURL: URL(fileURLWithPath: "/Users/ryan/Downloads", isDirectory: true),
            processRunner: LiveProcessRunner()
        )
        let discovered = svc.discoverAvailableSystems(linkedRepoPaths: [])
        let helmsItem = try XCTUnwrap(discovered.first(where: { $0.rootPath == zipURL.path && $0.sourceKind == .downloadsArchive }))
        XCTAssertTrue(helmsItem.name.hasPrefix("helms.ai"), "Expected domain casing preserved, got \(helmsItem.name)")
        if let spiItem = discovered.first(where: { $0.rootPath.hasSuffix("Harness SPI Example.zip") }) {
            XCTAssertEqual(spiItem.name, "Harness SPI Example")
        }
        if let colorStudiesItem = discovered.first(where: { $0.rootPath.hasSuffix("Helms AI Color Studies.zip") }) {
            XCTAssertEqual(colorStudiesItem.name, "Helms AI Color Studies")
        }

        let payload = try await svc.importHandoffPayload(from: zipURL, customName: nil, mode: .fork)
        defer {
            if let dir = payload.temporaryDirectoryToCleanup { try? FileManager.default.removeItem(at: dir) }
        }
        let ds = payload.model
        XCTAssertFalse(ds.isDefaultLight)
        XCTAssertTrue(ds.prefersSquareGeometry)
        XCTAssertEqual(ds.coverArtRelativePath, "components/Cover/preview.html")
        XCTAssertEqual(ds.components.count, 30)
        XCTAssertTrue(ds.tokens.count >= 120, "Expected 120+ tokens from api/tokens.md, got \(ds.tokens.count)")
        XCTAssertEqual(ds.resolvedColorHex(named: "color.canvas", lightMode: false, fallback: ""), "#080f20")
        XCTAssertEqual(ds.resolvedColorHex(named: "color.canvas", lightMode: true, fallback: ""), "#f3f8ff")
        XCTAssertEqual(ds.resolvedColorHex(named: "color.accent", lightMode: false, fallback: ""), "#347cff")
        XCTAssertEqual(ds.resolvedColorHex(named: "color.accent", lightMode: true, fallback: ""), "#1647ac")
        XCTAssertEqual(ds.resolvedColorHex(named: "color.on.accent", lightMode: false, fallback: ""), "#080f20")
        XCTAssertEqual(ds.resolvedColorHex(named: "color.on.accent", lightMode: true, fallback: ""), "#ffffff")
        XCTAssertEqual(ds.resolvedColorHex(named: "color.signal", lightMode: false, fallback: ""), "#ff6b16")
        XCTAssertEqual(ds.resolvedColorHex(named: "color.signal", lightMode: true, fallback: ""), "#b03e08")
        XCTAssertEqual(ds.resolvedColorHex(named: "line.200", lightMode: false, fallback: ""), "#1d3360")
        XCTAssertEqual(ds.resolvedColorHex(named: "line.200", lightMode: true, fallback: ""), "#c9d8ef")
        XCTAssertFalse(ds.lightShadowOverrides.isEmpty)
        XCTAssertTrue(ds.typeScale.count >= 14)
        XCTAssertEqual(ds.fontFamilies["display"]?.contains("Space Grotesk"), true)
        XCTAssertFalse(ds.atAGlance.isEmpty)
        XCTAssertFalse(ds.motionRules.isEmpty)
        XCTAssertTrue(ds.motionEffects.count >= 25)
        XCTAssertTrue(payload.bundledFiles.count >= 100)
        XCTAssertFalse(ds.assets.isEmpty)
        let buttonComp = try XCTUnwrap(ds.components.first(where: { $0.name == "Button" }))
        XCTAssertEqual(buttonComp.ferroUIControlId, "UiButton")
        XCTAssertFalse(buttonComp.summary.contains(".."))
        XCTAssertFalse(buttonComp.summary.contains(". ."))
        XCTAssertTrue(buttonComp.summary.contains(".primary"))
        XCTAssertEqual(ds.components.first(where: { $0.name == "AgentStage" })?.ferroUIControlId, "AgentStage")
        XCTAssertNotNil(ds.components.first(where: { $0.name == "Console" })?.cardWidth)

        let ferroExport = ds.exportTarget("ferro-ui")
        XCTAssertTrue(ferroExport.contains("ThemeTokens {"))
        XCTAssertTrue(ferroExport.contains("Rgb { r: 8u8, g: 15u8, b: 32u8 }"))
        XCTAssertTrue(ferroExport.contains("radius_sm: 0u32"))
        XCTAssertTrue(ferroExport.contains("radius_md: 0u32"))
        XCTAssertTrue(ferroExport.contains("info: Rgb {"))
        XCTAssertTrue(ferroExport.contains("signal: Rgb { r: 255u8, g: 107u8, b: 22u8 }"))
        XCTAssertTrue(ferroExport.contains("signal_node: Rgb { r: 255u8, g: 107u8, b: 22u8 }"))
        XCTAssertTrue(ferroExport.contains("focus_ring: Rgb { r: 255u8, g: 107u8, b: 22u8 }"))
        XCTAssertTrue(ferroExport.contains("accent_soft: Rgb { r: 14u8, g: 36u8, b: 82u8 }"))
        XCTAssertTrue(ferroExport.contains("signal_soft: Rgb {"))
        XCTAssertTrue(ferroExport.contains("success_soft: Rgb {"))
        XCTAssertTrue(ferroExport.contains("warning_soft: Rgb {"))
        XCTAssertTrue(ferroExport.contains("danger_soft: Rgb {"))
        XCTAssertTrue(ferroExport.contains("info_soft: Rgb {"))
        XCTAssertTrue(ferroExport.contains("radius_lg: 0u32"))
        XCTAssertTrue(ferroExport.contains("space_xs:"))
        XCTAssertTrue(ferroExport.contains("space_xl:"))
        XCTAssertTrue(ferroExport.contains("font_display: \"Space Grotesk\""))
        XCTAssertTrue(ferroExport.contains("font_sans: \"Geist\""))
        XCTAssertTrue(ferroExport.contains("font_mono: \"Geist Mono\""))
        XCTAssertTrue(ferroExport.contains("dur_fast_ms: 120u32"))
        XCTAssertTrue(ferroExport.contains("dur_med_ms: 200u32"))
        XCTAssertTrue(ferroExport.contains("dur_slow_ms: 400u32"))
        XCTAssertTrue(ferroExport.contains("ease_curve: \"cubic-bezier(0.4, 0, 0.2, 1)\""))
        XCTAssertTrue(ferroExport.contains("-> DsSpecimenBundle {"))
        XCTAssertTrue(ferroExport.contains("render_ds_specimen("))
        XCTAssertTrue(ferroExport.contains("ids.push(\"agent_stage\")"))
        XCTAssertTrue(ferroExport.contains("ids.push(\"status_light\")"))
        XCTAssertTrue(ferroExport.contains("-> UiButton"))

        let catalogJSON = ds.exportTarget("widget-catalog")
        XCTAssertTrue(catalogJSON.contains("\"ds_catalog_ids\""))
        XCTAssertTrue(catalogJSON.contains("\"agent_stage\""))

        // Persist + reload round-trip
        let store = DiskPersistenceStore(rootURL: tmp.appendingPathComponent("store", isDirectory: true))
        _ = try store.saveDesignSystem(ds)
        try store.copyDirectoryResources(from: payload.bundledFiles.map { ($0.sourceURL, $0.relativeDestPath) }, intoBundle: ds.id)
        let reloaded = try XCTUnwrap(DiskPersistenceStore(rootURL: tmp.appendingPathComponent("store", isDirectory: true)).loadDesignSystems().first)
        XCTAssertEqual(reloaded.components.count, 30)
        XCTAssertEqual(reloaded.motionEffects.count, ds.motionEffects.count)
        XCTAssertEqual(reloaded.atAGlance.count, ds.atAGlance.count)
        XCTAssertTrue(reloaded.prefersSquareGeometry)
        XCTAssertTrue(store.listBundleFiles(for: reloaded.id).count >= 100)
    }

    func testRealAdaggroupLightFirstPluginImport() throws {
        let pluginURL = URL(fileURLWithPath: "/Users/ryan/.claude/plugins/cache/adaggroup/design-system/0.7.0", isDirectory: true)
        guard FileManager.default.fileExists(atPath: pluginURL.path) else {
            throw XCTSkip("adaggroup plugin 0.7.0 not present on machine")
        }
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("ferro-adag-real-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tmp) }
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)

        let svc = LiveClaudeDesignDiscoveryService(claudeRootURL: tmp, processRunner: LiveProcessRunner())
        let item = DiscoveredDesignSystem(
            id: "adag-design-system",
            name: "ADAG Design System",
            version: "0.7.0",
            sourceKind: .claudePlugin,
            sourceLabel: "Plugin · design-system@adaggroup",
            rootPath: pluginURL.path,
            summary: "Manifest"
        )
        let payload = try svc.importDiscoveredPayload(item, customName: nil, mode: .fork)
        let ds = payload.model

        XCTAssertTrue(ds.isDefaultLight)
        XCTAssertFalse(ds.prefersSquareGeometry)
        XCTAssertEqual(ds.defaultTheme, "ferro-light")
        XCTAssertEqual(ds.resolvedColorHex(named: "color.accent", lightMode: true, fallback: ""), "#008878")
        XCTAssertEqual(ds.resolvedColorHex(named: "color.accent", lightMode: false, fallback: ""), "#00a898")
        XCTAssertEqual(ds.resolvedColorHex(named: "color.canvas", lightMode: true, fallback: ""), "#ffffff")
        XCTAssertEqual(ds.resolvedColorHex(named: "color.canvas", lightMode: false, fallback: ""), "#1c1c1c")
        XCTAssertTrue(ds.components.count > 14, "Expected manifest + app/components discovery, got \(ds.components.count)")
        XCTAssertTrue(payload.bundledFiles.contains(where: { $0.relativeDestPath == "tokens/app/theme-dark.css" }))
        XCTAssertTrue(payload.bundledFiles.contains(where: { $0.relativeDestPath.hasPrefix("guidelines/") }))
        XCTAssertFalse(ds.assets.isEmpty)
        XCTAssertFalse(ds.overview.contains("1 assets"))
        XCTAssertTrue(ds.tagline.lowercased().contains("adaggroup.com"), "Expected ADAG tagline from readme.md, got: \(ds.tagline)")
        XCTAssertEqual(ds.components.first(where: { $0.name == "NewsCard" })?.ferroUIControlId, "ProjectCard")
        XCTAssertEqual(ds.components.first(where: { $0.name == "PillarCard" })?.ferroUIControlId, "ProjectCard")
        let voiceOverlap = Set(ds.voiceGuidelines).intersection(Set(ds.principles))
        XCTAssertTrue(voiceOverlap.isEmpty, "voiceGuidelines must not duplicate principles")

        // Verify generic plugin key disambiguation (design-system@adaggroup)
        let fakePluginsDir = tmp.appendingPathComponent("plugins", isDirectory: true)
        try FileManager.default.createDirectory(at: fakePluginsDir, withIntermediateDirectories: true)
        let installedJSON = """
        {"plugins":{"design-system@adaggroup":[{"installPath":"\(pluginURL.path)","version":"0.7.0"}]}}
        """
        try Data(installedJSON.utf8).write(to: fakePluginsDir.appendingPathComponent("installed_plugins.json"))
        let adagDiscovered = svc.discoverAvailableSystems(linkedRepoPaths: [])
        let adagItem = try XCTUnwrap(adagDiscovered.first(where: { $0.sourceLabel.contains("adaggroup") }))
        XCTAssertNotEqual(adagItem.name, "Design System")
        XCTAssertTrue(adagItem.name.lowercased().contains("adaggroup"))

        let ferroExport = ds.exportTarget("ferro-ui")
        XCTAssertTrue(ferroExport.contains("is_dark: false"))
        XCTAssertTrue(ferroExport.contains("Rgb { r: 0u8, g: 136u8, b: 120u8 }"))
    }

    func testRealPaletteStudiesAndDesignMDArchives() async throws {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("ferro-studies-real-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tmp) }
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        let svc = LiveClaudeDesignDiscoveryService(claudeRootURL: tmp, processRunner: LiveProcessRunner())

        let atlasURL = URL(fileURLWithPath: "/Users/ryan/Downloads/Chromatic Atlas.zip")
        if FileManager.default.fileExists(atPath: atlasURL.path) {
            let payload = try await svc.importHandoffPayload(from: atlasURL, customName: nil, mode: .fork)
            defer { if let d = payload.temporaryDirectoryToCleanup { try? FileManager.default.removeItem(at: d) } }
            XCTAssertTrue(payload.model.tokens.count >= 40)
            XCTAssertFalse(payload.model.assets.isEmpty)
            XCTAssertEqual(payload.model.coverArtRelativePath, "Chromatic Atlas.html")
            let darkCanvas = payload.model.resolvedColorHex(named: "color.canvas", lightMode: false, fallback: "")
            let lightCanvas = payload.model.resolvedColorHex(named: "color.canvas", lightMode: true, fallback: "")
            XCTAssertTrue(darkCanvas.hasPrefix("#"))
            XCTAssertTrue(lightCanvas.hasPrefix("#"))
            XCTAssertNotEqual(darkCanvas, lightCanvas, "Chromatic Atlas Dark and Light canvases must differ")
            XCTAssertTrue(PaletteRGB(hex: lightCanvas).relativeLuminance > PaletteRGB(hex: darkCanvas).relativeLuminance)
            XCTAssertTrue(payload.model.resolvedColorHex(named: "color.accent", fallback: "").hasPrefix("#"))
        }

        let studiesURL = URL(fileURLWithPath: "/Users/ryan/Downloads/Helms AI Color Studies.zip")
        if FileManager.default.fileExists(atPath: studiesURL.path) {
            let payload = try await svc.importHandoffPayload(from: studiesURL, customName: nil, mode: .fork)
            defer { if let d = payload.temporaryDirectoryToCleanup { try? FileManager.default.removeItem(at: d) } }
            XCTAssertTrue(payload.model.tokens.count >= 60)
            XCTAssertFalse(payload.model.lightTokenOverrides.isEmpty)
            XCTAssertEqual(payload.model.coverArtRelativePath, "Compare.html")
            XCTAssertTrue(payload.bundledFiles.contains(where: { $0.relativeDestPath.hasSuffix(".css") }))
        }

        for designZipName in ["Helms Design Definition.zip", "Harness SPI Example.zip"] {
            let url = URL(fileURLWithPath: "/Users/ryan/Downloads/\(designZipName)")
            if FileManager.default.fileExists(atPath: url.path) {
                let payload = try await svc.importHandoffPayload(from: url, customName: nil, mode: .fork)
                defer { if let d = payload.temporaryDirectoryToCleanup { try? FileManager.default.removeItem(at: d) } }
                XCTAssertFalse(payload.model.tagline.isEmpty)
                XCTAssertEqual(payload.model.resolvedColorHex(named: "color.canvas", lightMode: false, fallback: ""), "#080f20")
                XCTAssertEqual(payload.model.resolvedColorHex(named: "color.canvas", lightMode: true, fallback: ""), "#f3f8ff")
                XCTAssertTrue(payload.model.typeScale.count >= 3)
                XCTAssertFalse(payload.model.assets.isEmpty)
            }
        }
    }

    @MainActor
    func testStudioStorePersistsLightModePerDesignSystem() async throws {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("ferro-lightpersist-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tmp) }
        let store1 = DiskPersistenceStore(rootURL: tmp)
        let darkDS = DesignSystemModel.blank(id: "dark-sys", name: "Dark Sys", paletteID: .ferro)
        let lightDS = DesignSystemModel.blank(id: "light-sys", name: "Light Sys", paletteID: .ferroLight)
        _ = try store1.saveDesignSystem(darkDS)
        _ = try store1.saveDesignSystem(lightDS)

        let app1 = StudioStore.isolated(
            persistence: store1,
            harnessDiscovery: MockHarnessDiscovery(snapshot: HarnessDiscoverySnapshot(detectedHarnessIDs: [], configuredMcpServerNames: [], providerGroups: [], ollamaReachable: false)),
            processRunner: EmptyProcessRunner()
        )
        await app1.bootstrap()
        app1.selectDesignSystem(id: "dark-sys")
        XCTAssertFalse(app1.designSystemPreviewLightMode)
        app1.setDesignSystemPreviewLightMode(true)
        app1.selectDesignSystem(id: "light-sys")
        XCTAssertTrue(app1.designSystemPreviewLightMode)
        app1.setDesignSystemPreviewLightMode(false)

        // Simulate app reopen
        let app2 = StudioStore.isolated(
            persistence: DiskPersistenceStore(rootURL: tmp),
            harnessDiscovery: MockHarnessDiscovery(snapshot: HarnessDiscoverySnapshot(detectedHarnessIDs: [], configuredMcpServerNames: [], providerGroups: [], ollamaReachable: false)),
            processRunner: EmptyProcessRunner()
        )
        await app2.bootstrap()
        XCTAssertEqual(app2.activeDesignSystemID, "light-sys")
        XCTAssertFalse(app2.designSystemPreviewLightMode)
        app2.selectDesignSystem(id: "dark-sys")
        XCTAssertTrue(app2.designSystemPreviewLightMode)
    }

    @MainActor
    func testGitHubAccountsCloneCreateLocalDetectAndStoreDedup() async throws {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("ferro-gh2-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tmp) }
        let fm = FileManager.default

        // 1. Parse multi-account `gh auth status` strictly skipping token lines
        let authOut = """
        github.com
          ✓ Logged in to github.com account alice (keyring)
          - Active account: true
          - Token: gho_SECRET_MUST_NOT_LEAK

          ✓ Logged in to github.com account alice_work (/tmp/hosts.yml)
          - Active account: false
          - Token: gho_ANOTHER_SECRET
        """
        let accounts = LiveGitHubService.parseAuthStatusAccounts(from: authOut)
        XCTAssertEqual(accounts, [
            GitHubAuthAccount(login: "alice", isActive: true),
            GitHubAuthAccount(login: "alice_work", isActive: false)
        ])

        // 2. Local checkout & platform target detection
        let checkout = tmp.appendingPathComponent("acme-org/ferro-app", isDirectory: true)
        try fm.createDirectory(at: checkout.appendingPathComponent(".git", isDirectory: true), withIntermediateDirectories: true)
        try Data("[remote \"origin\"]\n\turl = https://github.com/Acme-Org/ferro-app.git\n".utf8)
            .write(to: checkout.appendingPathComponent(".git/config"))
        try Data("workspace {}\n".utf8).write(to: checkout.appendingPathComponent("workspace.ferro"))

        let nonGitDir = tmp.appendingPathComponent("acme-org/plain-dir", isDirectory: true)
        try fm.createDirectory(at: nonGitDir, withIntermediateDirectories: true)

        let ghRunner = MultiArgMockProcessRunner(handler: { _, args in
            if args == ["api", "user"] {
                return ProcessResult(exitCode: 0, stdout: #"{"login":"alice"}"#, stderr: "")
            }
            if args.first == "auth" && args.dropFirst().first == "status" {
                return ProcessResult(exitCode: 0, stdout: authOut, stderr: "")
            }
            if args.contains("user/orgs?per_page=100") {
                return ProcessResult(exitCode: 0, stdout: #"{"login":"Acme-Org"}"#, stderr: "")
            }
            if args.contains("user/repos?per_page=100&affiliation=owner,collaborator,organization_member&sort=updated") {
                let out = [
                    #"{"nameWithOwner":"Acme-Org/ferro-app","owner":"Acme-Org","defaultBranch":"develop","isPrivate":true}"#,
                    #"{"nameWithOwner":"partner/ui-kit","owner":"partner","defaultBranch":"main","isPrivate":false}"#
                ].joined(separator: "\n")
                return ProcessResult(exitCode: 0, stdout: out, stderr: "")
            }
            if args.first == "repo" && args.dropFirst().first == "clone" {
                return ProcessResult(exitCode: 0, stdout: "", stderr: "")
            }
            if args.first == "repo" && args.dropFirst().first == "create" {
                return ProcessResult(exitCode: 0, stdout: "https://github.com/Acme-Org/new-app", stderr: "")
            }
            return ProcessResult(exitCode: 0, stdout: "[]", stderr: "")
        })
        let svc = LiveGitHubService(processRunner: ghRunner, searchRoots: [tmp])
        let found = svc.detectLocalCheckout(for: "Acme-Org/ferro-app")
        XCTAssertEqual(found?.path, checkout.standardizedFileURL.path)
        XCTAssertEqual(svc.detectPlatformTarget(at: checkout), "ferro-ui")

        // 3. Reject cloning into existing non-git directory
        let cloneFail = await svc.cloneRepo(fullName: "Acme-Org/plain-dir", destinationParent: tmp.appendingPathComponent("acme-org", isDirectory: true))
        if case .failure(.invalidInput) = cloneFail {
            // Expected
        } else {
            XCTFail("Expected invalidInput for existing non-git dir, got \(cloneFail)")
        }

        // 4. Policy-gated createRepo
        let createDenied = await svc.createRepo(owner: "Acme-Org", name: "new-app", description: "", isPrivate: true, cloneParent: nil, policy: ProcessPolicy())
        if case .failure(.policyDenied) = createDenied {
            // Expected
        } else {
            XCTFail("Expected policyDenied for read-only createRepo")
        }
        let writePolicy = ProcessPolicy(readOnlyDefault: false, allowStorageSync: true, allowConnectorNetwork: false, allowLocal3dTools: false)
        let created = try await svc.createRepo(owner: "Acme-Org", name: "new-app", description: "New", isPrivate: true, cloneParent: nil, policy: writePolicy).get()
        XCTAssertEqual(created.repo.nameWithOwner, "Acme-Org/new-app")

        // 5. No-diff guard on createSyncPR
        let ds = DesignSystemModel.blank(id: "ds-1", name: "DS 1", paletteID: .ferro)
        let syncContent = ds.exportTarget("ferro-ui")
        let syncFile = checkout.appendingPathComponent("src/ui/themes.ferro")
        try fm.createDirectory(at: syncFile.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(syncContent.utf8).write(to: syncFile)
        let linked = LinkedRepo(fullName: "Acme-Org/ferro-app", platformTarget: "ferro-ui", syncPath: "src/ui/themes.ferro", localPath: checkout.path, defaultBranch: "develop")
        let noDiff = await svc.createSyncPR(repo: linked, designSystem: ds, exportedContent: syncContent, policy: writePolicy)
        if case .failure(.invalidInput) = noDiff {
            // Expected
        } else {
            XCTFail("Expected invalidInput when already in sync, got \(noDiff)")
        }

        // 6. StudioStore owner filters, dedup link, auto-local attach, rebind, unlink, delete project
        let storeRoot = tmp.appendingPathComponent("store", isDirectory: true)
        let app = StudioStore.isolated(
            persistence: DiskPersistenceStore(rootURL: storeRoot),
            harnessDiscovery: MockHarnessDiscovery(snapshot: HarnessDiscoverySnapshot(detectedHarnessIDs: [], configuredMcpServerNames: [], providerGroups: [], ollamaReachable: false)),
            githubService: svc,
            processRunner: ghRunner
        )
        await app.refreshGitHub()
        XCTAssertEqual(app.githubAccounts.count, 2)
        XCTAssertEqual(app.availableRepos.count, 2)
        XCTAssertEqual(app.availableRepoOwners.map(\.login), ["alice", "Acme-Org", "partner"])

        app.createBlankDesignSystem(name: "DS 1")
        app.createProject(name: "Suite", designSystemId: app.activeDesignSystemID)
        app.linkGitHubRepo(fullName: "Acme-Org/ferro-app", platformTarget: "ferro-ui", cloneDestination: nil)
        app.linkGitHubRepo(fullName: "acme-org/ferro-app", platformTarget: "ferro-ui", cloneDestination: nil)
        XCTAssertEqual(app.activeProject?.repos.count, 1)
        XCTAssertEqual(app.activeProject?.repos.first?.localPath, checkout.standardizedFileURL.path)
        XCTAssertEqual(app.activeProject?.repos.first?.defaultBranch, "develop")
        XCTAssertEqual(app.activeProject?.repos.first?.syncStatus, "In Sync")

        app.unlinkGitHubRepo(fullName: "acme-org/ferro-app")
        XCTAssertEqual(app.activeProject?.repos.count, 0)
        app.deleteProject(id: "suite")
        XCTAssertNil(app.activeProject)
    }

    @MainActor
    func testDetectRepoStackAcrossRuntimesAndUndetectedGuards() async throws {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("ferro-stack-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tmp) }
        let fm = FileManager.default
        let svc = LiveGitHubService(processRunner: EmptyProcessRunner(), searchRoots: [tmp])

        func makeRepo(_ name: String, files: [String: String]) throws -> URL {
            let dir = tmp.appendingPathComponent(name, isDirectory: true)
            try fm.createDirectory(at: dir, withIntermediateDirectories: true)
            for (rel, body) in files {
                let u = dir.appendingPathComponent(rel)
                try fm.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
                try Data(body.utf8).write(to: u)
            }
            return dir
        }

        let ferroDir = try makeRepo("ferro", files: ["workspace.ferro": "workspace {}"])
        XCTAssertEqual(svc.detectRepoStack(at: ferroDir)?.platformTarget, "ferro-ui")

        let swiftDir = try makeRepo("swift", files: ["Package.swift": "// swift-tools-version: 6.0"])
        XCTAssertEqual(svc.detectRepoStack(at: swiftDir)?.platformTarget, "macos-swiftui")

        let twDir = try makeRepo("tw", files: ["package.json": #"{"devDependencies":{"tailwindcss":"4.0.0"}}"#, "src/styles/tokens.css": ""])
        let twStack = try XCTUnwrap(svc.detectRepoStack(at: twDir))
        XCTAssertEqual(twStack.platformTarget, "tailwind-v4")
        XCTAssertEqual(twStack.syncPath, "src/styles/tokens.css")

        let reactDir = try makeRepo("react", files: ["package.json": #"{"dependencies":{"react":"19.0.0"}}"#])
        XCTAssertEqual(svc.detectRepoStack(at: reactDir)?.platformTarget, "web-react")

        let winDir = try makeRepo("win", files: ["App.csproj": "<Project/>"])
        XCTAssertEqual(svc.detectRepoStack(at: winDir)?.platformTarget, "windows-winui3")

        let gtkDir = try makeRepo("gtk", files: ["Cargo.toml": "[dependencies]\ngtk4 = \"0.9\""])
        XCTAssertEqual(svc.detectRepoStack(at: gtkDir)?.platformTarget, "linux-gtk4")

        let mobileDir = try makeRepo("mobile", files: ["pubspec.yaml": "name: app"])
        XCTAssertEqual(svc.detectRepoStack(at: mobileDir)?.platformTarget, "ios-android")

        let emptyDir = try makeRepo("empty", files: ["README.md": "# docs"])
        XCTAssertNil(svc.detectRepoStack(at: emptyDir))

        let unknownRepo = LinkedRepo(fullName: "org/docs", platformTarget: "undetected", syncPath: "", localPath: emptyDir.path)
        let diff = svc.inspectRepoDiff(repo: unknownRepo, exportedContent: ":root {}")
        XCTAssertEqual(diff.summary, "Stack undetected")
        XCTAssertFalse(diff.hasChanges)

        let ds = DesignSystemModel.blank(id: "ds", name: "DS", paletteID: .ferro)
        let writePolicy = ProcessPolicy(readOnlyDefault: false, allowStorageSync: true, allowConnectorNetwork: false, allowLocal3dTools: false)
        let prRes = await svc.createSyncPR(repo: unknownRepo, designSystem: ds, exportedContent: ":root {}", policy: writePolicy)
        if case .failure(.invalidInput) = prRes {
            // Expected honest failure
        } else {
            XCTFail("Expected invalidInput for undetected repo stack, got \(prRes)")
        }

        // StudioStore auto-detects without specifying platformTarget
        let app = StudioStore.isolated(
            persistence: DiskPersistenceStore(rootURL: tmp.appendingPathComponent("store", isDirectory: true)),
            harnessDiscovery: MockHarnessDiscovery(snapshot: HarnessDiscoverySnapshot(detectedHarnessIDs: [], configuredMcpServerNames: [], providerGroups: [], ollamaReachable: false)),
            githubService: svc,
            processRunner: EmptyProcessRunner()
        )
        app.createBlankDesignSystem(name: "DS")
        app.createProject(name: "Auto", designSystemId: app.activeDesignSystemID)
        app.linkGitHubRepo(fullName: "org/tw", cloneDestination: twDir.path)
        XCTAssertEqual(app.activeProject?.repos.first?.platformTarget, "tailwind-v4")
        XCTAssertEqual(app.activeProject?.repos.first?.syncPath, "src/styles/tokens.css")

        app.linkGitHubRepo(fullName: "org/docs", cloneDestination: emptyDir.path)
        let docsRepo = try XCTUnwrap(app.activeProject?.repos.first(where: { $0.fullName == "org/docs" }))
        XCTAssertEqual(docsRepo.platformTarget, "undetected")
        XCTAssertEqual(docsRepo.syncStatus, "Stack undetected")
    }

    // MARK: - Phase 1: Multi-Harness Intelligence & Router Execution

    func testCapabilitySpecialtyMatchesComputeRoutesAndClassifiesPrompts() {
        let snap = HarnessDiscoverySnapshot(
            detectedHarnessIDs: ["claude", "codex", "ollama"],
            configuredMcpServerNames: ["mobbin"],
            providerGroups: [],
            ollamaReachable: true
        )
        let computed = HarnessDetectorClient.computeRoutes(snapshot: snap).map(\.specialty)
        XCTAssertEqual(Set(computed), Set(CapabilitySpecialty.allCases.map(\.rawValue)))

        let multiToken3D = CapabilityDispatchResolver.classify(
            prompt: "Update the primary accent color token and generate a 3D chrome torus sculpture",
            screen: .designSystem
        )
        XCTAssertTrue(multiToken3D.contains(.tokenArchitecture))
        XCTAssertTrue(multiToken3D.contains(.model3dSpatial))
        XCTAssertGreaterThanOrEqual(multiToken3D.count, 2)

        let icon2D = CapabilityDispatchResolver.classify(
            prompt: "Design a minimalist 2D SVG emblem logo",
            screen: .assetForge
        )
        XCTAssertEqual(icon2D.first, .mockup2dImage)

        let spatial3D = CapabilityDispatchResolver.classify(
            prompt: "Build a 3D metallic cylinder lamp with chamfer",
            screen: .assetForge
        )
        XCTAssertEqual(spatial3D.first, .model3dSpatial)

        let fallbackDS = CapabilityDispatchResolver.classify(
            prompt: "Summarize this page",
            screen: .designSystem
        )
        XCTAssertEqual(fallbackDS, [.tokenArchitecture])

        let uiCode = CapabilityDispatchResolver.classify(
            prompt: "Audit visual drift and refactor the SwiftUI Button component",
            screen: .appDesigner
        )
        XCTAssertTrue(uiCode.contains(.uiDesignEye))
        XCTAssertTrue(uiCode.contains(.frontendCodegen))
    }

    func testCapabilityDispatchResolverHonorsOverridesAndFallbackChains() {
        let claudeModel = DetectedModel(id: "claude-opus-5", label: "Claude Opus 5", harnessId: "claude")
        let codexModel = DetectedModel(id: "gpt-6-astra", label: "GPT-6 Astra", harnessId: "codex")
        let ollamaModel = DetectedModel(id: "qwen3:8b", label: "qwen3:8b", harnessId: "ollama")
        let groups = [
            DetectedProviderGroup(provider: "Anthropic", harnessName: "Claude Code", authSummary: "CLI", models: [claudeModel]),
            DetectedProviderGroup(provider: "OpenAI", harnessName: "Codex", authSummary: "CLI", models: [codexModel]),
            DetectedProviderGroup(provider: "Local (Ollama)", harnessName: "Ollama", authSummary: "Local", models: [ollamaModel])
        ]
        let snap = HarnessDiscoverySnapshot(
            detectedHarnessIDs: ["claude", "codex", "ollama"],
            configuredMcpServerNames: [],
            providerGroups: groups,
            ollamaReachable: true
        )

        // Direct override routes token_architecture to ollama even when selectedModelID is claude
        let routesWithOverride = HarnessDetectorClient.computeRoutes(
            snapshot: snap,
            overrides: [CapabilitySpecialty.tokenArchitecture.rawValue: "ollama"]
        )
        let overridden = CapabilityDispatchResolver.resolveTarget(
            for: .tokenArchitecture,
            routes: routesWithOverride,
            providerGroups: groups,
            selectedModelID: claudeModel.id
        )
        XCTAssertEqual(overridden.specialty, .tokenArchitecture)
        XCTAssertEqual(overridden.providerId, "ollama")
        XCTAssertEqual(overridden.modelID, "qwen3:8b")
        XCTAssertEqual(overridden.modelLabel, "qwen3:8b")
        XCTAssertFalse(overridden.usedFallback)

        // Fallback chain kicks in when primary provider (mobbin / antigravity) has no local LLM group
        let defaultRoutes = HarnessDetectorClient.computeRoutes(snapshot: snap)
        let fallback2D = CapabilityDispatchResolver.resolveTarget(
            for: .mockup2dImage,
            routes: defaultRoutes,
            providerGroups: groups,
            selectedModelID: codexModel.id
        )
        XCTAssertEqual(fallback2D.providerId, "claude")
        XCTAssertEqual(fallback2D.modelID, "claude-opus-5")
        XCTAssertTrue(fallback2D.usedFallback)

        // computeRoutes availability must agree with resolveTarget (never report Ready when falling back)
        let snapWithAntigravityNoModel = HarnessDiscoverySnapshot(
            detectedHarnessIDs: ["antigravity", "claude", "codex", "ollama"],
            configuredMcpServerNames: ["mobbin"],
            providerGroups: groups,
            ollamaReachable: true
        )
        let syncedRoutes = HarnessDetectorClient.computeRoutes(snapshot: snapWithAntigravityNoModel)
        XCTAssertEqual(syncedRoutes.first(where: { $0.specialty == "mockup_2d_image" })?.availability, "Fallback")
        XCTAssertEqual(syncedRoutes.first(where: { $0.specialty == "pattern_reference" })?.availability, "Fallback")
        XCTAssertEqual(syncedRoutes.first(where: { $0.specialty == "token_architecture" })?.availability, "Ready")

        let emptySnapRoutes = HarnessDetectorClient.computeRoutes(
            snapshot: HarnessDiscoverySnapshot(detectedHarnessIDs: ["claude"], configuredMcpServerNames: ["mobbin"], providerGroups: [], ollamaReachable: false)
        )
        XCTAssertEqual(emptySnapRoutes.first(where: { $0.specialty == "token_architecture" })?.availability, "Unavailable")

        // Unavailable when no models exist anywhere
        let emptyTarget = CapabilityDispatchResolver.resolveTarget(
            for: .uiDesignEye,
            routes: [],
            providerGroups: [],
            selectedModelID: ""
        )
        XCTAssertNil(emptyTarget.model)
        XCTAssertEqual(emptyTarget.modelID, "")
        XCTAssertEqual(emptyTarget.modelLabel, "Unavailable")
    }

    func testAssistantContextInstructionAndMultiActionProposalParsing() throws {
        let ds = DesignSystemModel.ferroCoreDefault()
        let repo = LinkedRepo(fullName: "example-org/web-app", platformTarget: "tailwind-v4", syncPath: "src/tokens.css", syncStatus: "2 drifted tokens")
        let route = CapabilityRoute(specialty: "token_architecture", title: "Token Architecture", providerId: "ollama", fallbackChain: ["claude"], availability: "Ready")
        let ctx = AssistantContext(
            screen: .designSystem,
            executionMode: .director,
            palette: ThemePalette.resolve(.ferro),
            project: GitHubProject(id: "p1", name: "Web", designSystemId: ds.id, repos: [repo]),
            designSystem: ds,
            designSystemSectionTitle: "Colors & Tokens",
            designSystemLightMode: true,
            selectedRepo: repo,
            driftFindings: ["color.accent differs in web-app"],
            routes: [route],
            routedSpecialty: .tokenArchitecture,
            references: ["Imported Base v1"]
        )
        let instruction = LiveAssistantEngine.buildInstruction(prompt: "Align tokens", context: ctx)
        XCTAssertTrue(instruction.contains("Colors & Tokens"))
        XCTAssertTrue(instruction.contains("Light"))
        XCTAssertTrue(instruction.contains("example-org/web-app"))
        XCTAssertTrue(instruction.contains("color.accent differs in web-app"))
        XCTAssertTrue(instruction.contains("Token Architecture"))
        XCTAssertTrue(instruction.contains("Imported Base v1"))
        XCTAssertTrue(instruction.contains("DesignProposal"))
        XCTAssertTrue(instruction.contains("set_palette"))
        XCTAssertTrue(instruction.contains("update_token"))
        XCTAssertTrue(instruction.contains("upsert_component"))
        XCTAssertTrue(instruction.contains("trigger_asset_forge"))
        XCTAssertTrue(instruction.contains("run_adherence_scan"))
        XCTAssertTrue(instruction.contains("stage_repo_patch"))

        let json = """
        {
          "reply": "Prepared a multi-step plan.",
          "proposal": {
            "title": "Refresh Accent & Button",
            "detail": "Align dark/light tokens and stage CSS patch.",
            "capabilityTag": "Token Architecture",
            "actions": [
              {"type": "set_palette", "palette": "obsidian"},
              {"type": "update_token", "name": "color.accent", "darkValue": "#38bdf8", "lightValue": "#0284c7"},
              {"type": "upsert_component", "component": {"name": "ActionChip", "tierLabel": "atom", "states": ["default", "hover"], "collapsePx": 220, "roleContract": "button"}},
              {"type": "trigger_asset_forge", "prompt": "minimalist glass orb"},
              {"type": "run_adherence_scan", "repoFullName": "example-org/web-app"},
              {"type": "stage_repo_patch", "repoFullName": "example-org/web-app", "relativePath": "src/tokens.css", "summary": "Sync accent", "patchContent": "@@ -1 +1 @@\\n---accent: #dc2626\\n+++accent: #38bdf8"}
            ]
          }
        }
        """
        let reply = LiveAssistantEngine.parseReply(raw: json, modelLabel: "Claude Opus · Director")
        let prop = try XCTUnwrap(reply.proposal)
        XCTAssertEqual(prop.capabilityTag, "Token Architecture")
        XCTAssertEqual(prop.actions.count, 6)
        XCTAssertEqual(prop.actions[0], .setPalette(.obsidian))
        XCTAssertEqual(prop.actions[1], .updateToken(name: "color.accent", darkValue: "#38bdf8", lightValue: "#0284c7"))
        XCTAssertEqual(prop.actions[3], .triggerAssetForge(prompt: "minimalist glass orb"))
        XCTAssertEqual(prop.actions[4], .runAdherenceScan(repoFullName: "example-org/web-app"))
        XCTAssertFalse(prop.displaySummary.isEmpty)
        for action in prop.actions {
            XCTAssertFalse(action.displaySummary.isEmpty)
        }

        // ProposalAction Codable round-trip
        let encoded = try JSONEncoder().encode(prop)
        let decoded = try JSONDecoder().decode(DesignProposal.self, from: encoded)
        XCTAssertEqual(decoded, prop)

        // Legacy DesignProposal JSON without actions / capabilityTag still decodes cleanly
        let legacyJSON = """
        {"id":"legacy-1","title":"Old","detail":"Legacy","targetPalette":"paper","tokenUpdates":{"color.accent":"#1d4ed8"},"applied":false}
        """
        let legacy = try JSONDecoder().decode(DesignProposal.self, from: Data(legacyJSON.utf8))
        XCTAssertEqual(legacy.actions, [])
        XCTAssertNil(legacy.capabilityTag)
        XCTAssertEqual(legacy.targetPalette, .paper)
        XCTAssertEqual(legacy.tokenUpdates["color.accent"], "#1d4ed8")
    }

    @MainActor
    func testStudioStoreRouterDispatchAutoParallelAndDirectorGating() async throws {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("ferro-router-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tmp) }

        let claude = DetectedModel(id: "claude-opus-5", label: "Claude Opus 5", harnessId: "claude")
        let codex = DetectedModel(id: "gpt-6-astra", label: "GPT-6 Astra", harnessId: "codex")
        let ollama = DetectedModel(id: "qwen3:8b", label: "qwen3:8b", harnessId: "ollama")
        let snap = HarnessDiscoverySnapshot(
            detectedHarnessIDs: ["claude", "codex", "ollama"],
            configuredMcpServerNames: [],
            providerGroups: [
                DetectedProviderGroup(provider: "Anthropic", harnessName: "Claude Code", authSummary: "CLI", models: [claude]),
                DetectedProviderGroup(provider: "OpenAI", harnessName: "Codex", authSummary: "CLI", models: [codex]),
                DetectedProviderGroup(provider: "Local (Ollama)", harnessName: "Ollama", authSummary: "Local", models: [ollama])
            ],
            ollamaReachable: true
        )

        final class RecordingAssistant: AssistantServing, @unchecked Sendable {
            private let lock = NSLock()
            var calls: [(modelID: String, specialty: CapabilitySpecialty?, mode: ExecutionMode, prompt: String)] = []
            func respond(prompt: String, modelID: String, modelLabel: String, context: AssistantContext) async -> Result<AssistantReply, AssistantError> {
                lock.withLock {
                    calls.append((modelID: modelID, specialty: context.routedSpecialty, mode: context.executionMode, prompt: prompt))
                }
                // Reverse delay so we verify deterministic ordering on merge
                if context.routedSpecialty == .tokenArchitecture {
                    try? await Task.sleep(nanoseconds: 240_000_000)
                } else {
                    try? await Task.sleep(nanoseconds: 10_000_000)
                }
                let tag = context.routedSpecialty?.title ?? "General"
                return .success(AssistantReply(
                    text: "Reply for \(tag)",
                    modelLabel: "\(modelLabel) · \(context.executionMode.label)",
                    proposal: DesignProposal(
                        id: "prop-\(context.routedSpecialty?.rawValue ?? "gen")",
                        title: "Plan for \(tag)",
                        detail: "Reviewable change",
                        actions: [.setPalette(.obsidian)]
                    )
                ))
            }
        }

        final class RecordingForge: AssetGenerating, @unchecked Sendable {
            private let lock = NSLock()
            var recordedModelIDs: [String] = []
            func generate(prompt: String, modelID: String, providerLabel: String, palette: ThemePalette, currentAsset: ForgeAsset?) async -> Result<ForgeAsset, ForgeGenerationError> {
                lock.withLock {
                    recordedModelIDs.append(modelID)
                }
                return .success(ForgeAsset(
                    id: "asset-\(modelID)",
                    prompt: prompt,
                    title: "Generated",
                    summary: "OK",
                    providerLabel: providerLabel,
                    kind: .scene3d,
                    scene3d: ForgeSceneSpec(parts: [ForgeScenePart(name: "p", shape: .box)])
                ))
            }
        }

        let assistant = RecordingAssistant()
        let forge = RecordingForge()
        let store = StudioStore.isolated(
            coreBridge: FerroCoreBridge(binaryURL: nil),
            secretStore: InMemorySecretStore(),
            auditLogger: AuditLogger(fileURL: tmp.appendingPathComponent("audit.jsonl")),
            persistence: DiskPersistenceStore(rootURL: tmp),
            harnessDiscovery: MockHarnessDiscovery(snapshot: snap),
            assetGenerator: forge,
            assistantEngine: assistant,
            processRunner: EmptyProcessRunner()
        )
        await store.bootstrap()
        store.createDesignSystemFromTemplate(name: "RouterDS")
        store.setRouteOverride(specialty: CapabilitySpecialty.tokenArchitecture.rawValue, providerId: "ollama")
        store.setRouteOverride(specialty: CapabilitySpecialty.model3dSpatial.rawValue, providerId: "codex")
        store.setRouteOverride(specialty: CapabilitySpecialty.mockup2dImage.rawValue, providerId: "ollama")

        XCTAssertEqual(store.resolvedDispatchTarget(for: .tokenArchitecture).modelID, "qwen3:8b")
        XCTAssertEqual(store.resolvedDispatchTarget(for: .model3dSpatial).modelID, "gpt-6-astra")
        XCTAssertEqual(store.resolvedDispatchTarget(for: .mockup2dImage).modelID, "qwen3:8b")

        // Forge routing honors 3D vs 2D overrides
        store.navigate(to: .assetForge)
        store.generateForgeAsset(prompt: "Create a 3D chrome torus")
        _ = try await XCTUnwrap(store.forgeTask).value.get()
        store.generateForgeAsset(prompt: "Design a 2D SVG emblem icon")
        _ = try await XCTUnwrap(store.forgeTask).value.get()
        XCTAssertEqual(forge.recordedModelIDs, ["gpt-6-astra", "qwen3:8b"])

        func waitForAssistant() async throws {
            let deadline = ContinuousClock.now + .seconds(5)
            while store.isAssisting && ContinuousClock.now < deadline {
                try await Task.sleep(for: .milliseconds(10))
            }
            XCTAssertFalse(store.isAssisting, "The router did not finish the assistant turn")
        }

        // Auto-Parallel fans out concurrently across multiple capabilities with deterministic order
        store.assistantConfig.accessMode = .workspace
        store.navigate(to: .designSystem)
        store.executionMode = .autoParallel
        store.aiInput = "Update color token and design a 3D chrome torus"
        store.submitAssistantPrompt()
        try await waitForAssistant()

        let parallelReplies = store.messages.filter { !$0.isUser && $0.proposal != nil }
        XCTAssertEqual(parallelReplies.count, 2)
        // Deterministic order: token_architecture before model_3d_spatial even though token took longer
        XCTAssertEqual(parallelReplies.map { $0.proposal?.capabilityTag }, [
            CapabilitySpecialty.tokenArchitecture.title, CapabilitySpecialty.model3dSpatial.title
        ])
        XCTAssertEqual(store.paletteID, .ferro) // Not auto-mutated!

        // Director mode routes to single coordinating call and never auto-mutates before Apply
        let callsBeforeDirector = assistant.calls.count
        store.executionMode = .director
        store.aiInput = "Update color token and design a 3D chrome torus"
        store.submitAssistantPrompt()
        try await waitForAssistant()
        XCTAssertEqual(assistant.calls.count - callsBeforeDirector, 1)
        XCTAssertEqual(assistant.calls.last?.mode, .director)
        XCTAssertEqual(store.paletteID, .ferro)
    }

    @MainActor
    func testMultiActionProposalExecutionAndUndoRedoRollback() async throws {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("ferro-prop-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tmp) }

        let forgeAsset = ForgeAsset(
            id: "forge-prop-1",
            prompt: "beacon",
            title: "Beacon",
            summary: "Generated from proposal",
            providerLabel: "Mock",
            kind: .scene3d,
            scene3d: ForgeSceneSpec(parts: [ForgeScenePart(name: "core", shape: .sphere)])
        )
        let store = StudioStore.isolated(
            coreBridge: FerroCoreBridge(binaryURL: nil),
            secretStore: InMemorySecretStore(),
            auditLogger: AuditLogger(fileURL: tmp.appendingPathComponent("audit.jsonl")),
            persistence: DiskPersistenceStore(rootURL: tmp),
            harnessDiscovery: MockHarnessDiscovery(snapshot: HarnessDiscoverySnapshot()),
            assetGenerator: MockAssetGenerator(result: .success(forgeAsset)),
            processRunner: EmptyProcessRunner()
        )
        await store.bootstrap()
        store.createDesignSystemFromTemplate(name: "UndoDS")
        let originalDarkAccent = store.activeDesignSystem?.tokens.first(where: { $0.name == "color.accent" })?.value
        let originalLightAccent = store.activeDesignSystem?.lightTokenOverrides["color.accent"]
        let originalComponentCount = store.activeDesignSystem?.components.count ?? 0

        let newChip = ComponentSpec(name: "StatusChip", tierLabel: "atom", states: ["default", "active"], collapsePx: 200, roleContract: "status")
        let proposal = DesignProposal(
            id: "multi-1",
            title: "Full Alignment Plan",
            detail: "Switch palette, edit Dark+Light tokens, add component, forge asset, scan, and stage patch.",
            actions: [
                .setPalette(.obsidian),
                .updateToken(name: "color.accent", darkValue: "#38bdf8", lightValue: "#0369a1"),
                .upsertComponent(newChip),
                .triggerAssetForge(prompt: "minimal glass beacon"),
                .runAdherenceScan(repoFullName: "example-org/app"),
                .stageRepoPatch(repoFullName: "example-org/app", relativePath: "src/tokens.css", summary: "Align accent", patchContent: "+--accent: #38bdf8")
            ],
            capabilityTag: "Director"
        )
        store.messages.append(AssistantMessage(id: "m1", isUser: false, author: "AI", modelLabel: "Mock", text: "Plan ready", proposal: proposal))

        store.applyProposal("multi-1")
        try? await Task.sleep(nanoseconds: 80_000_000)

        XCTAssertEqual(store.paletteID, .obsidian)
        XCTAssertEqual(store.activeDesignSystem?.tokens.first(where: { $0.name == "color.accent" })?.value, "#38bdf8")
        XCTAssertEqual(store.activeDesignSystem?.lightTokenOverrides["color.accent"], "#0369a1")
        XCTAssertEqual(store.activeDesignSystem?.components.count, originalComponentCount + 1)
        XCTAssertEqual(store.pendingAdherenceScanRepo, "example-org/app")
        XCTAssertEqual(store.stagedRepoPatches.count, 1)
        XCTAssertEqual(store.stagedRepoPatches.first?.repoFullName, "example-org/app")
        XCTAssertEqual(store.stagedRepoPatches.first?.proposalID, "multi-1")
        XCTAssertEqual(store.messages.first?.proposal?.applied, true)
        XCTAssertEqual(store.currentForgeAsset?.id, "forge-prop-1")

        // Undo proposal cleanly rolls back palette, Dark+Light tokens, component, scan, staged patch, and applied flag
        store.undoProposal("multi-1")
        XCTAssertEqual(store.paletteID, .ferro)
        XCTAssertEqual(store.activeDesignSystem?.tokens.first(where: { $0.name == "color.accent" })?.value, originalDarkAccent)
        XCTAssertEqual(store.activeDesignSystem?.lightTokenOverrides["color.accent"], originalLightAccent)
        XCTAssertEqual(store.activeDesignSystem?.components.count, originalComponentCount)
        XCTAssertNil(store.pendingAdherenceScanRepo)
        XCTAssertTrue(store.stagedRepoPatches.isEmpty)
        XCTAssertEqual(store.messages.first?.proposal?.applied, false)

        // Redo cleanly restores applied state
        store.redo()
        XCTAssertEqual(store.paletteID, .obsidian)
        XCTAssertEqual(store.activeDesignSystem?.tokens.first(where: { $0.name == "color.accent" })?.value, "#38bdf8")
        XCTAssertEqual(store.activeDesignSystem?.lightTokenOverrides["color.accent"], "#0369a1")
        XCTAssertEqual(store.stagedRepoPatches.count, 1)
        XCTAssertEqual(store.messages.first?.proposal?.applied, true)

        // Standard undo() also rolls back
        store.undo()
        XCTAssertEqual(store.paletteID, .ferro)
        XCTAssertTrue(store.stagedRepoPatches.isEmpty)
        XCTAssertEqual(store.messages.first?.proposal?.applied, false)
    }

    // MARK: - Phase 2: Design Adherence Scanner & Live Repo Preview

    func testDesignAdherenceScannerCategoriesExclusionsAndMonotonicBaseline() throws {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("ferro-adherence-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tmp) }
        let fm = FileManager.default
        try fm.createDirectory(at: tmp.appendingPathComponent("src"), withIntermediateDirectories: true)
        try fm.createDirectory(at: tmp.appendingPathComponent("node_modules/pkg"), withIntermediateDirectories: true)
        try fm.createDirectory(at: tmp.appendingPathComponent(".build"), withIntermediateDirectories: true)
        try fm.createDirectory(at: tmp.appendingPathComponent("target"), withIntermediateDirectories: true)
        try fm.createDirectory(at: tmp.appendingPathComponent("dist"), withIntermediateDirectories: true)
        try fm.createDirectory(at: tmp.appendingPathComponent("DerivedData"), withIntermediateDirectories: true)

        // Deliberate violations: hardcoded hex, off-scale spacing, off-scale radius, low contrast pair
        let css = """
        .card {
          color: #111111;
          background-color: #222222;
          padding: 9px 15px;
          border-radius: 7px;
        }
        """
        try Data(css.utf8).write(to: tmp.appendingPathComponent("src/card.css"))

        // Excluded directories must be ignored
        let ignored = ".bad { color: #abcdef; padding: 17px; }\n"
        for dir in ["node_modules/pkg", ".build", "target", "dist", "DerivedData"] {
            try Data(ignored.utf8).write(to: tmp.appendingPathComponent("\(dir)/ignored.css"))
        }

        // Files > 512 KB must be ignored
        let huge = String(repeating: "/* pad */\n", count: 60_000) + ".x { color: #123456; }\n"
        try Data(huge.utf8).write(to: tmp.appendingPathComponent("src/huge.css"))

        // Drifted generated token file
        try Data(":root { --stale: #000000; }\n".utf8).write(to: tmp.appendingPathComponent("src/tokens.css"))

        // Square-geometry design system flags any non-zero border-radius as error
        var ds = DesignSystemModel.ferroCoreDefault()
        ds.tokens.append(DesignToken(tier: .semantic, name: "radius.control", dtcgType: "radius", value: "0px"))
        XCTAssertTrue(ds.prefersSquareGeometry)

        let expectedTokens = ds.exportTarget("tailwind-v4")
        let repo = LinkedRepo(fullName: "example-org/web", platformTarget: "tailwind-v4", syncPath: "src/tokens.css", localPath: tmp.path)

        let report1 = DesignAdherenceScanner.scan(
            repo: repo,
            designSystem: ds,
            expectedSyncedContent: expectedTokens,
            previousBaseline: nil
        )
        XCTAssertEqual(report1.scannedFiles, 1) // only src/card.css (syncPath checked for drift, excluded from literal scan)
        XCTAssertTrue(report1.violations.contains(where: { $0.category == .hardcodedColor && $0.suggestedToken != nil }))
        XCTAssertTrue(report1.violations.contains(where: { $0.category == .offScaleSpacing && $0.foundValue == "9px" }))
        XCTAssertTrue(report1.violations.contains(where: { $0.category == .offScaleSpacing && $0.foundValue == "15px" }))
        XCTAssertTrue(report1.violations.contains(where: { $0.category == .offScaleRadius && $0.severity == .error }))
        XCTAssertTrue(report1.violations.contains(where: { $0.category == .contrastFailure }))
        XCTAssertTrue(report1.violations.contains(where: { $0.category == .tokenFileDrift && $0.filePath == "src/tokens.css" }))

        // Patching a .css syncPath must emit CSS custom properties even when platformTarget is unknown/undetected
        let cssRepo = LinkedRepo(fullName: "example-org/web", platformTarget: "undetected", syncPath: "src/tokens.css", localPath: tmp.path)
        let cssPatch = RepoDriftPatchBuilder.buildPatch(repo: cssRepo, report: report1, designSystem: ds)
        let patchedTokens = try XCTUnwrap(cssPatch.fileReplacements["src/tokens.css"])
        XCTAssertTrue(patchedTokens.contains(":root {"))
        XCTAssertFalse(patchedTokens.contains("\"component\":"))
        XCTAssertEqual(report1.delta, 0)
        XCTAssertEqual(report1.baselineCount, report1.violationCount)

        // Monotonic baseline persistence in DiskPersistenceStore
        let store = DiskPersistenceStore(rootURL: tmp.appendingPathComponent("store", isDirectory: true))
        let base1 = min(report1.baselineCount, report1.violationCount)
        try store.saveAdherenceBaselines(["example-org/web": base1])
        XCTAssertEqual(store.loadAdherenceBaselines()["example-org/web"], report1.violationCount)

        // Fix most violations -> delta is negative, baseline tightens downward
        let cleanerCSS = ".card { color: #f1f5f9; background-color: #0b0d12; padding: 16px; border-radius: 0px; }\n"
        try Data(cleanerCSS.utf8).write(to: tmp.appendingPathComponent("src/card.css"))
        try Data(expectedTokens.utf8).write(to: tmp.appendingPathComponent("src/tokens.css"))

        let report2 = DesignAdherenceScanner.scan(
            repo: repo,
            designSystem: ds,
            expectedSyncedContent: expectedTokens,
            previousBaseline: store.loadAdherenceBaselines()["example-org/web"]
        )
        XCTAssertEqual(report2.violationCount, 0)
        XCTAssertLessThan(report2.delta, 0)
        let tightened = min(report2.baselineCount, report2.violationCount)
        try store.saveAdherenceBaselines(["example-org/web": tightened])
        XCTAssertEqual(store.loadAdherenceBaselines()["example-org/web"], 0)

        // Regress -> delta is positive against tightened monotonic baseline
        try Data(css.utf8).write(to: tmp.appendingPathComponent("src/card.css"))
        let report3 = DesignAdherenceScanner.scan(
            repo: repo,
            designSystem: ds,
            expectedSyncedContent: expectedTokens,
            previousBaseline: store.loadAdherenceBaselines()["example-org/web"]
        )
        XCTAssertEqual(report3.baselineCount, 0)
        XCTAssertGreaterThan(report3.delta, 0)
    }

    func testLiveRepoCommandDetectorAndNoOrphanProcessGroupTeardown() async throws {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("ferro-runner-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tmp) }
        let fm = FileManager.default

        func makeDir(_ name: String, files: [String: String]) throws -> URL {
            let dir = tmp.appendingPathComponent(name, isDirectory: true)
            try fm.createDirectory(at: dir, withIntermediateDirectories: true)
            for (rel, content) in files {
                let target = dir.appendingPathComponent(rel)
                try fm.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
                try Data(content.utf8).write(to: target)
            }
            return dir
        }

        let viteDir = try makeDir("vite", files: ["package.json": #"{"scripts":{"dev":"vite"}}"#])
        let viteCmd = LiveRepoCommandDetector.detect(repoURL: viteDir, platformTarget: "web-react")
        XCTAssertEqual(viteCmd.kind, .webDevServer)
        XCTAssertEqual(viteCmd.setting.start, "npm run dev")

        let htmlDir = try makeDir("html", files: ["index.html": "<html></html>"])
        let htmlCmd = LiveRepoCommandDetector.detect(repoURL: htmlDir, platformTarget: "web-react")
        XCTAssertEqual(htmlCmd.kind, .localHTML)
        XCTAssertNotNil(htmlCmd.entryFileURL)

        let swiftDir = try makeDir("swift", files: ["Package.swift": ".executableTarget(name: \"App\")"])
        XCTAssertEqual(LiveRepoCommandDetector.detect(repoURL: swiftDir, platformTarget: "macos-swiftui").kind, .swiftExecutable)

        let ferroDir = try makeDir("ferro", files: ["workspace.ferro": "name = \"app\""])
        XCTAssertEqual(LiveRepoCommandDetector.detect(repoURL: ferroDir, platformTarget: "ferro-ui").kind, .ferroExecutable)

        let docsDir = try makeDir("docs", files: ["README.md": "# docs"])
        XCTAssertEqual(LiveRepoCommandDetector.detect(repoURL: docsDir, platformTarget: "undetected").kind, .sourceOnly)

        XCTAssertEqual(
            LiveRepoCommandDetector.extractLocalURL(from: "  ➜  Local:   http://0.0.0.0:4173/app")?.absoluteString,
            "http://127.0.0.1:4173/app"
        )

        // Verify process-group spawn + URL detection + clean child teardown (zero orphans)
        final class CaptureBox: @unchecked Sendable {
            private let lock = NSLock()
            var detectedURL: URL?
            var childPID: Int32?
            func setURL(_ url: URL) { lock.withLock { detectedURL = url } }
            func setChild(_ pid: Int32) { lock.withLock { childPID = pid } }
            func snapshot() -> (URL?, Int32?) { lock.withLock { (detectedURL, childPID) } }
        }
        let box = CaptureBox()
        let manager = LiveRepoSessionManager()
        let cmd = DetectedRunCommand(
            kind: .webDevServer,
            executable: "/bin/sh",
            args: ["-c", "echo 'Local: http://127.0.0.1:4999/'; sleep 30 & echo CHILD:$!; wait"],
            displayCommand: "sh test server",
            workingDirectory: tmp,
            entryFileURL: nil
        )
        let pgid = try await manager.start(
            command: cmd,
            onLog: { line in
                if line.hasPrefix("CHILD:"), let pid = Int32(line.dropFirst(6).trimmingCharacters(in: .whitespacesAndNewlines)) {
                    box.setChild(pid)
                }
            },
            onURLDetected: { url in box.setURL(url) },
            onExit: { _ in }
        )
        XCTAssertGreaterThan(pgid, 0)
        await until { box.snapshot().0 != nil && box.snapshot().1 != nil }
        let (foundURL, childPID) = box.snapshot()
        XCTAssertEqual(foundURL?.absoluteString, "http://127.0.0.1:4999/")
        let spawnedChild = try XCTUnwrap(childPID)
        XCTAssertEqual(kill(spawnedChild, 0), 0)

        await manager.stop()
        await until { kill(pgid, 0) != 0 && kill(spawnedChild, 0) != 0 }
        XCTAssertNotEqual(kill(pgid, 0), 0, "Process group leader should be terminated")
        XCTAssertNotEqual(kill(spawnedChild, 0), 0, "Spawned child process should be terminated without orphans: \(listing(spawnedChild))")

        // Verify synchronous stopSync() immediately terminates PGID + child (for willTerminate / SIGTERM)
        let syncBox = CaptureBox()
        let syncPGID = try await manager.start(
            command: cmd,
            onLog: { line in
                if line.hasPrefix("CHILD:"), let pid = Int32(line.dropFirst(6).trimmingCharacters(in: .whitespacesAndNewlines)) {
                    syncBox.setChild(pid)
                }
            },
            onURLDetected: { url in syncBox.setURL(url) },
            onExit: { _ in }
        )
        await until { syncBox.snapshot().1 != nil }
        let syncChild = try XCTUnwrap(syncBox.snapshot().1)
        XCTAssertEqual(kill(syncChild, 0), 0)
        manager.stopSync()
        await until { kill(syncPGID, 0) != 0 && kill(syncChild, 0) != 0 }
        XCTAssertNotEqual(kill(syncPGID, 0), 0, "stopSync must terminate PGID immediately")
        XCTAssertNotEqual(kill(syncChild, 0), 0, "stopSync must terminate child process immediately: \(listing(syncChild))")
    }

    /// What the system says about a process: its parent, its state and its command.
    private func listing(_ pid: Int32) -> String {
        let ps = Process(), output = Pipe()
        ps.executableURL = URL(fileURLWithPath: "/bin/ps")
        ps.arguments = ["-o", "ppid=,stat=,etime=,command=", "-p", String(pid)]
        ps.standardOutput = output
        guard (try? ps.run()) != nil else { return "unknown" }
        let text = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        ps.waitUntilExit()
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Waits until `done` holds, for five seconds at most, because a busy Mac starts and ends processes slowly.
    private func until(_ done: () -> Bool) async {
        let deadline = Date().addingTimeInterval(5)
        while !done(), Date() < deadline { try? await Task.sleep(nanoseconds: 25_000_000) }
    }

    @MainActor
    func testStudioStoreAdherencePatchAndAssistantDriftContext() async throws {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("ferro-p2-store-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tmp) }
        let repoDir = tmp.appendingPathComponent("sample-web", isDirectory: true)
        try FileManager.default.createDirectory(at: repoDir, withIntermediateDirectories: true)
        try Data("<html><style>.btn { background: #e11d48; border-radius: 7px; }</style></html>".utf8)
            .write(to: repoDir.appendingPathComponent("index.html"))

        final class CapturingAssistant: AssistantServing, @unchecked Sendable {
            private let lock = NSLock()
            var lastContext: AssistantContext?
            func respond(prompt: String, modelID: String, modelLabel: String, context: AssistantContext) async -> Result<AssistantReply, AssistantError> {
                lock.withLock { lastContext = context }
                return .success(AssistantReply(text: "Reviewed drift.", modelLabel: modelLabel))
            }
        }

        let assistant = CapturingAssistant()
        let store = StudioStore.isolated(
            coreBridge: FerroCoreBridge(binaryURL: nil),
            secretStore: InMemorySecretStore(),
            auditLogger: AuditLogger(fileURL: tmp.appendingPathComponent("audit.jsonl")),
            persistence: DiskPersistenceStore(rootURL: tmp.appendingPathComponent("store", isDirectory: true)),
            harnessDiscovery: MockHarnessDiscovery(snapshot: HarnessDiscoverySnapshot()),
            assistantEngine: assistant,
            processRunner: EmptyProcessRunner()
        )
        await store.bootstrap()
        store.createDesignSystemFromTemplate(name: "DriftDS")
        store.createProject(name: "Demo", designSystemId: store.activeDesignSystemID)
        store.linkGitHubRepo(fullName: "example-org/sample-web", platformTarget: "tailwind-v4", cloneDestination: repoDir.path)

        let report = try XCTUnwrap(store.scanRepoAdherence(fullName: "example-org/sample-web"))
        XCTAssertGreaterThan(report.violationCount, 0)
        XCTAssertNotNil(store.adherenceReportsByRepo["example-org/sample-web"])

        let patch = try XCTUnwrap(store.previewDriftPatch(for: "example-org/sample-web"))
        XCTAssertFalse(patch.diffPreview.isEmpty)
        XCTAssertFalse(patch.patchedFiles.isEmpty)

        // Live localHTML preview launches cleanly and tears down on stop
        store.startLiveRepoPreview(fullName: "example-org/sample-web")
        try? await Task.sleep(nanoseconds: 120_000_000)
        XCTAssertEqual(store.selectedPreviewRepoFullName, "example-org/sample-web")
        XCTAssertEqual(store.liveRepoURL?.lastPathComponent, "index.html")

        // Assistant sees real drift findings + active App Designer preview repo
        store.navigate(to: .appDesigner)
        store.aiInput = "How should I fix the drift?"
        store.submitAssistantPrompt()
        try? await Task.sleep(nanoseconds: 100_000_000)
        XCTAssertEqual(assistant.lastContext?.selectedRepo?.fullName, "example-org/sample-web")
        XCTAssertFalse(assistant.lastContext?.driftFindings.isEmpty ?? true)

        // Proposal action .runAdherenceScan executes live scan
        let scanProposal = DesignProposal(
            id: "scan-p1",
            title: "Scan repo",
            detail: "Run adherence scan",
            actions: [.runAdherenceScan(repoFullName: "example-org/sample-web")]
        )
        store.messages.append(AssistantMessage(id: "msg-scan", isUser: false, author: "AI", modelLabel: "Mock", text: "Scan?", proposal: scanProposal))
        store.applyProposal("scan-p1")
        XCTAssertNotNil(store.adherenceReportsByRepo["example-org/sample-web"])

        store.stopLiveRepoPreview()
        try? await Task.sleep(nanoseconds: 80_000_000)
        XCTAssertEqual(store.liveRepoState, .stopped)
    }

    // MARK: - Phase 3: Design-System-Conditioned Asset Forge & Live Multi-Repo Ripple

    func testLiveHarnessAssetGeneratorConditionsPromptOnFullDesignSystem() {
        var ds = DesignSystemModel.ferroCoreDefault()
        ds.fontFamilies = ["display": "Space Grotesk", "mono": "JetBrains Mono"]
        ds.voiceGuidelines = ["Concise, literal, present-tense copy."]
        ds.tokens.append(DesignToken(tier: .semantic, name: "radius.control", dtcgType: "radius", value: "0px"))
        ds.lightTokenOverrides["color.accent"] = "#0284c7"
        ds.assets = [DesignAssetEntry(id: "brand-mark", name: "Brand Mark", relativePath: "assets/mark.svg", mimeType: "image/svg+xml", category: "brand")]

        let squarePrompt = LiveHarnessAssetGenerator.buildInstruction(
            prompt: "Generate a status beacon icon",
            palette: ThemePalette.resolve(.ferro),
            currentAsset: nil,
            designSystem: ds,
            lightMode: true
        )
        XCTAssertTrue(squarePrompt.contains(ds.name))
        XCTAssertTrue(squarePrompt.contains("Light"))
        XCTAssertTrue(squarePrompt.contains("#dc2626")) // dark accent
        XCTAssertTrue(squarePrompt.contains("#0284c7")) // light override
        XCTAssertTrue(squarePrompt.contains("chamfer: 0.0") || squarePrompt.contains("SQUARE GEOMETRY"))
        XCTAssertTrue(squarePrompt.contains("Space Grotesk"))
        XCTAssertTrue(squarePrompt.contains("JetBrains Mono"))
        XCTAssertTrue(squarePrompt.contains("Concise, literal, present-tense copy."))
        XCTAssertTrue(squarePrompt.contains("Brand Mark"))

        var roundedDS = DesignSystemModel.ferroCoreDefault()
        roundedDS.tokens.append(DesignToken(tier: .semantic, name: "radius.control", dtcgType: "radius", value: "8px"))
        let roundedPrompt = LiveHarnessAssetGenerator.buildInstruction(
            prompt: "Generate a soft card illustration",
            palette: ThemePalette.resolve(.paper),
            currentAsset: nil,
            designSystem: roundedDS,
            lightMode: false
        )
        XCTAssertTrue(roundedPrompt.contains("rounded"))
        XCTAssertTrue(roundedPrompt.contains("8px"))
    }

    @MainActor
    func testPromoteAndExportForgeAssetWithSanitizationAndAssetDirDetection() throws {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("ferro-p3-forge-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tmp) }
        let fm = FileManager.default

        let publicAssetsDir = tmp.appendingPathComponent("repo-public/public/assets", isDirectory: true)
        let srcAssetsDir = tmp.appendingPathComponent("repo-src/src/assets", isDirectory: true)
        let resAssetsDir = tmp.appendingPathComponent("repo-res/Resources/Assets", isDirectory: true)
        let fallbackRepoDir = tmp.appendingPathComponent("repo-fallback", isDirectory: true)
        try fm.createDirectory(at: publicAssetsDir, withIntermediateDirectories: true)
        try fm.createDirectory(at: srcAssetsDir, withIntermediateDirectories: true)
        try fm.createDirectory(at: resAssetsDir, withIntermediateDirectories: true)
        try fm.createDirectory(at: fallbackRepoDir, withIntermediateDirectories: true)

        let persistence = DiskPersistenceStore(rootURL: tmp.appendingPathComponent("store", isDirectory: true))
        let store = StudioStore.isolated(
            coreBridge: FerroCoreBridge(binaryURL: nil),
            secretStore: InMemorySecretStore(),
            auditLogger: AuditLogger(fileURL: tmp.appendingPathComponent("audit.jsonl")),
            persistence: persistence,
            harnessDiscovery: MockHarnessDiscovery(snapshot: HarnessDiscoverySnapshot()),
            processRunner: EmptyProcessRunner()
        )
        store.createDesignSystemFromTemplate(name: "ForgeDS")
        store.createProject(name: "Web", designSystemId: store.activeDesignSystemID)
        store.linkGitHubRepo(fullName: "example-org/repo-public", platformTarget: "tailwind-v4", cloneDestination: tmp.appendingPathComponent("repo-public").path)

        XCTAssertEqual(store.detectRepoAssetDirectory(for: tmp.appendingPathComponent("repo-public")).standardizedFileURL.path, publicAssetsDir.standardizedFileURL.path)
        XCTAssertEqual(store.detectRepoAssetDirectory(for: tmp.appendingPathComponent("repo-src")).standardizedFileURL.path, srcAssetsDir.standardizedFileURL.path)
        XCTAssertEqual(store.detectRepoAssetDirectory(for: tmp.appendingPathComponent("repo-res")).standardizedFileURL.path, resAssetsDir.standardizedFileURL.path)
        XCTAssertEqual(store.detectRepoAssetDirectory(for: fallbackRepoDir).standardizedFileURL.path, fallbackRepoDir.appendingPathComponent("assets").standardizedFileURL.path)

        // Promote 2D SVG with dangerous script stripped + variant suffix
        store.currentForgeAsset = ForgeAsset(
            id: "emblem-1",
            prompt: "emblem",
            title: "Signal Emblem",
            summary: "2D mark",
            providerLabel: "Mock",
            kind: .visual2d,
            svgOrHtml: "<svg viewBox='0 0 64 64'><script>alert(1)</script><rect width='64' height='64' fill='#dc2626'/></svg>"
        )
        let promoted2D = try store.promoteCurrentForgeAssetToDesignSystem(variant: "dark").get()
        XCTAssertEqual(promoted2D.relativePath, "assets/signal-emblem-dark.svg")
        let bundle2DURL = persistence.bundleDirectoryURL(for: store.activeDesignSystemID).appendingPathComponent(promoted2D.relativePath)
        let savedSVG = try String(contentsOf: bundle2DURL, encoding: .utf8)
        XCTAssertFalse(savedSVG.contains("<script"))
        XCTAssertTrue(savedSVG.contains("<svg"))

        // Export 2D SVG to linked repo's detected public/assets dir
        let exportedURL = try store.exportCurrentForgeAssetToLinkedRepo(fullName: "example-org/repo-public").get()
        XCTAssertTrue(exportedURL.path.contains("public/assets/signal-emblem.svg"))
        XCTAssertFalse(try String(contentsOf: exportedURL, encoding: .utf8).contains("<script"))

        // Promote 3D scene writes both JSON spec and clean preview SVG
        store.currentForgeAsset = ForgeAsset(
            id: "orb-3d",
            prompt: "orb",
            title: "Beacon Orb",
            summary: "3D scene",
            providerLabel: "Mock",
            kind: .scene3d,
            scene3d: ForgeSceneSpec(parts: [ForgeScenePart(name: "core", shape: .sphere, colorHex: "#dc2626")])
        )
        let promoted3D = try store.promoteCurrentForgeAssetToDesignSystem().get()
        XCTAssertTrue(promoted3D.relativePath.hasSuffix("-preview.svg"))
        let bundleDir = persistence.bundleDirectoryURL(for: store.activeDesignSystemID)
        XCTAssertTrue(fm.fileExists(atPath: bundleDir.appendingPathComponent("assets/beacon-orb.json").path))
        XCTAssertTrue(fm.fileExists(atPath: bundleDir.appendingPathComponent(promoted3D.relativePath).path))

        // Export fails honestly for unlinked repo
        if case .success = store.exportCurrentForgeAssetToLinkedRepo(fullName: "example-org/missing") {
            XCTFail("Expected failure for unlinked repo")
        }
    }

    @MainActor
    func testMultiRepoRippleAndBatchSyncPRs() async throws {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("ferro-p3-ripple-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tmp) }
        let fm = FileManager.default

        let repoA = tmp.appendingPathComponent("repo-a", isDirectory: true)
        let repoB = tmp.appendingPathComponent("repo-b", isDirectory: true)
        try fm.createDirectory(at: repoA.appendingPathComponent("src"), withIntermediateDirectories: true)
        try fm.createDirectory(at: repoB.appendingPathComponent("src"), withIntermediateDirectories: true)
        try Data(":root { --color-accent: #111111; }\n".utf8).write(to: repoA.appendingPathComponent("src/tokens.css"))
        try Data(":root { --color-accent: #222222; }\n".utf8).write(to: repoB.appendingPathComponent("src/tokens.css"))

        final class MockPRGitHub: GitHubServing, @unchecked Sendable {
            func currentUser() async -> Result<String, GitHubServiceError> { .success("dev") }
            func listAuthAccounts() async -> [GitHubAuthAccount] { [] }
            func switchAuthAccount(login: String) async -> Result<Void, GitHubServiceError> { .success(()) }
            func listOrgs() async -> Result<[GitHubOrg], GitHubServiceError> { .success([]) }
            func listRepos(owner: String?) async -> Result<[GitHubRepoSummary], GitHubServiceError> { .success([]) }
            func detectLocalCheckout(for fullName: String) -> URL? { nil }
            func detectRepoStack(at localURL: URL) -> DetectedRepoStack? { nil }
            func detectPlatformTarget(at repoURL: URL) -> String? { nil }
            func cloneRepo(fullName: String, destinationParent: URL) async -> Result<URL, GitHubServiceError> { .failure(.commandFailed("unused")) }
            func createRepo(owner: String, name: String, description: String, isPrivate: Bool, cloneParent: URL?, policy: ProcessPolicy) async -> Result<(repo: GitHubRepoSummary, localURL: URL?), GitHubServiceError> { .failure(.commandFailed("unused")) }
            func listOpenPRs(fullName: String) async -> Result<[GitHubPRSummary], GitHubServiceError> { .success([]) }
            func inspectRepoDiff(repo: LinkedRepo, exportedContent: String) -> RepoDiffResult {
                guard let localPath = repo.localPath else {
                    return RepoDiffResult(fullName: repo.fullName, changedLines: 0, summary: "Not cloned", hasChanges: false)
                }
                let current = (try? String(contentsOfFile: "\(localPath)/\(repo.syncPath)", encoding: .utf8)) ?? ""
                let changed = current == exportedContent ? 0 : 4
                return RepoDiffResult(fullName: repo.fullName, changedLines: changed, summary: changed > 0 ? "Modified (~\(changed))" : "In sync", hasChanges: changed > 0, diffPreview: changed > 0 ? "-\(current)+\(exportedContent)" : "")
            }
            func createSyncPR(repo: LinkedRepo, designSystem: DesignSystemModel, exportedContent: String, policy: ProcessPolicy) async -> Result<GitHubPRSummary, GitHubServiceError> {
                guard policy.allowStorageSync else { return .failure(.policyDenied("Read-only mode active")) }
                if repo.fullName == "example-org/repo-b" {
                    return .failure(.commandFailed("remote rejected"))
                }
                return .success(GitHubPRSummary(number: 42, title: "Sync \(designSystem.name)", url: "https://github.com/\(repo.fullName)/pull/42"))
            }
        }

        let store = StudioStore.isolated(
            coreBridge: FerroCoreBridge(binaryURL: nil),
            secretStore: InMemorySecretStore(),
            auditLogger: AuditLogger(fileURL: tmp.appendingPathComponent("audit.jsonl")),
            persistence: DiskPersistenceStore(rootURL: tmp.appendingPathComponent("store", isDirectory: true)),
            harnessDiscovery: MockHarnessDiscovery(snapshot: HarnessDiscoverySnapshot()),
            githubService: MockPRGitHub(),
            processRunner: EmptyProcessRunner()
        )
        await store.bootstrap()
        store.createDesignSystemFromTemplate(name: "RippleDS")
        store.createProject(name: "Multi", designSystemId: store.activeDesignSystemID)
        store.linkGitHubRepo(fullName: "example-org/repo-a", platformTarget: "web-react", cloneDestination: repoA.path)
        store.linkGitHubRepo(fullName: "example-org/repo-b", platformTarget: "web-react", cloneDestination: repoB.path)

        store.recomputeMultiRepoRippleNow()
        XCTAssertEqual(store.rippleSummary.affectedCount, 2)
        XCTAssertEqual(store.rippleSummary.totalChangedLines, 8)

        // Mutating token triggers debounced reactive ripple recompute
        store.updateActiveDesignSystem { ds in
            if let idx = ds.tokens.firstIndex(where: { $0.name == "color.accent" }) {
                ds.tokens[idx].value = "#0ea5e9"
            }
        }
        try? await Task.sleep(nanoseconds: 350_000_000)
        XCTAssertEqual(store.rippleSummary.affectedCount, 2)

        // Policy denial when allowStorageSync is false
        let denied = await store.openBatchSyncPRs(repoFullNames: ["example-org/repo-a", "example-org/repo-b"])
        XCTAssertEqual(denied.count, 2)
        XCTAssertTrue(denied.allSatisfy { !$0.succeeded && ($0.error?.contains("Read-only") == true) })

        // Partial success when allowStorageSync is true (repo-a succeeds PR #42, repo-b fails)
        store.setPolicyFlag(storageSync: true)
        let outcomes = await store.openBatchSyncPRs(repoFullNames: ["example-org/repo-a", "example-org/repo-b"])
        XCTAssertEqual(outcomes.first(where: { $0.repoFullName == "example-org/repo-a" })?.succeeded, true)
        XCTAssertEqual(outcomes.first(where: { $0.repoFullName == "example-org/repo-a" })?.prNumber, 42)
        XCTAssertEqual(outcomes.first(where: { $0.repoFullName == "example-org/repo-b" })?.succeeded, false)
        XCTAssertEqual(store.activeProject?.repos.first(where: { $0.fullName == "example-org/repo-a" })?.openPrNumber, 42)
    }

    // MARK: - Phase 4: Component Parity, Upstream Drift, Unified Releases & File Watcher

    @MainActor
    func testComponentParityScanAndScaffoldAcrossPlatforms() throws {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("ferro-p4-parity-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tmp) }
        let fm = FileManager.default

        let ferroDir = tmp.appendingPathComponent("ferro-app", isDirectory: true)
        let swiftDir = tmp.appendingPathComponent("swift-app", isDirectory: true)
        let webDir = tmp.appendingPathComponent("web-app", isDirectory: true)
        try fm.createDirectory(at: ferroDir.appendingPathComponent("src/ui"), withIntermediateDirectories: true)
        try fm.createDirectory(at: swiftDir.appendingPathComponent("Sources"), withIntermediateDirectories: true)
        try fm.createDirectory(at: webDir.appendingPathComponent("src/components"), withIntermediateDirectories: true)

        try Data("pub fn render_button() -> Node {}\n".utf8).write(to: ferroDir.appendingPathComponent("src/ui/controls.ferro"))
        try Data("public struct ButtonView: View {}\n".utf8).write(to: swiftDir.appendingPathComponent("Sources/ButtonView.swift"))
        try Data("export function MetricCard() { return null; }\n".utf8).write(to: webDir.appendingPathComponent("src/components/MetricCard.tsx"))

        let ds = DesignSystemModel.ferroCoreDefault()
        let repos = [
            LinkedRepo(fullName: "example-org/ferro-app", platformTarget: "ferro-ui", syncPath: "src/ui/themes.ferro", localPath: ferroDir.path),
            LinkedRepo(fullName: "example-org/swift-app", platformTarget: "macos-swiftui", syncPath: "Sources/DesignTokens.swift", localPath: swiftDir.path),
            LinkedRepo(fullName: "example-org/web-app", platformTarget: "web-react", syncPath: "src/tokens.css", localPath: webDir.path)
        ]

        let rows = ComponentParityService.scanParity(designSystem: ds, repos: repos)
        let btnRow = try XCTUnwrap(rows.first(where: { $0.componentName == "Button" }))
        XCTAssertEqual(btnRow.matches.first(where: { $0.repoFullName == "example-org/ferro-app" })?.status, .implemented)
        XCTAssertEqual(btnRow.matches.first(where: { $0.repoFullName == "example-org/swift-app" })?.status, .implemented)
        XCTAssertEqual(btnRow.matches.first(where: { $0.repoFullName == "example-org/web-app" })?.status, .missing)

        // Scaffold missing Button into web-app and confirm parity updates to implemented
        let buttonSpec = try XCTUnwrap(ds.components.first(where: { $0.name == "Button" }))
        let preview = ComponentParityService.scaffoldComponent(spec: buttonSpec, in: repos[2], designSystem: ds)
        XCTAssertEqual(preview.language, "tsx")
        XCTAssertFalse(preview.fileAlreadyExists)
        let writtenURL = try ComponentParityService.writeComponentScaffold(preview, repoURL: webDir).get()
        XCTAssertTrue(fm.fileExists(atPath: writtenURL.path))

        let updatedRows = ComponentParityService.scanParity(designSystem: ds, repos: repos)
        let updatedBtn = try XCTUnwrap(updatedRows.first(where: { $0.componentName == "Button" }))
        XCTAssertEqual(updatedBtn.matches.first(where: { $0.repoFullName == "example-org/web-app" })?.status, .implemented)
    }

    @MainActor
    func testUpstreamDriftThreeWayResolutionAndReferences() throws {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("ferro-p4-drift-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tmp) }

        let base = DesignSystemModel.ferroCoreDefault()
        var local = base
        local.origin = DesignSystemOrigin(
            connector: "claude-design",
            sourceId: "src-1",
            sourceName: "Base System",
            syncedAt: "2026-01-01T00:00:00Z",
            inheritanceMode: .linkedBase
        )
        // Local customized color.surface
        if let idx = local.tokens.firstIndex(where: { $0.name == "color.surface" }) {
            local.tokens[idx].value = "#101520"
        }

        // Upstream changed color.accent (clean fast-forward), color.surface (conflict), and added NewBanner component
        var upstream = base
        if let idx = upstream.tokens.firstIndex(where: { $0.name == "color.accent" }) {
            upstream.tokens[idx].value = "#0284c7"
        }
        if let idx = upstream.tokens.firstIndex(where: { $0.name == "color.surface" }) {
            upstream.tokens[idx].value = "#1f2937"
        }
        upstream.components.append(ComponentSpec(name: "StatusBanner", tierLabel: "molecule", states: ["default", "error"], collapsePx: 320, roleContract: "status"))

        let report = UpstreamDriftService.computeDrift(local: local, base: base, upstream: upstream, sourceLabel: "upstream.json")
        XCTAssertTrue(report.hasDrift)
        let accentDiff = try XCTUnwrap(report.tokenDiffs.first(where: { $0.tokenName == "color.accent" }))
        let surfaceDiff = try XCTUnwrap(report.tokenDiffs.first(where: { $0.tokenName == "color.surface" }))
        XCTAssertEqual(accentDiff.resolution, .takeUpstream) // local == base
        XCTAssertEqual(surfaceDiff.resolution, .keepLocal)   // local modified -> preserve on conflict
        XCTAssertEqual(report.componentDiffs.count, 1)

        // Apply selective resolutions
        UpstreamDriftService.applyResolutions(report: report, to: &local, upstream: upstream)
        XCTAssertEqual(local.tokens.first(where: { $0.name == "color.accent" })?.value, "#0284c7")
        XCTAssertEqual(local.tokens.first(where: { $0.name == "color.surface" })?.value, "#101520")
        XCTAssertTrue(local.components.contains(where: { $0.name == "StatusBanner" }))

        // References backward compatibility + store attach/remove
        let legacyJSON = #"{"id":"old","name":"Old","tokens":[],"typeScale":[],"components":[]}"#
        let decodedLegacy = try JSONDecoder().decode(DesignSystemModel.self, from: Data(legacyJSON.utf8))
        XCTAssertEqual(decodedLegacy.references, [])

        let persistence = DiskPersistenceStore(rootURL: tmp.appendingPathComponent("store", isDirectory: true))
        let store = StudioStore.isolated(
            coreBridge: FerroCoreBridge(binaryURL: nil),
            secretStore: InMemorySecretStore(),
            auditLogger: AuditLogger(fileURL: tmp.appendingPathComponent("audit.jsonl")),
            persistence: persistence,
            harnessDiscovery: MockHarnessDiscovery(snapshot: HarnessDiscoverySnapshot()),
            processRunner: EmptyProcessRunner()
        )
        store.createDesignSystemFromTemplate(name: "RefDS")
        let ref = DesignReferenceAttachment(
            id: "ref-1",
            source: "mobbin",
            title: "Settings Pattern",
            urlOrPath: "https://mobbin.example/flow/1",
            notes: "Clean spacing",
            targetScope: "system"
        )
        store.attachReference(ref)
        XCTAssertEqual(store.activeDesignSystem?.references.count, 1)
        store.removeReference(id: "ref-1")
        XCTAssertEqual(store.activeDesignSystem?.references.count, 0)
    }

    @MainActor
    func testUnifiedReleaseManagerVersioningReceiptsAndDLQ() async throws {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("ferro-p4-rel-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tmp) }

        XCTAssertEqual(ReleaseManagerService.bumpVersion("1.2.3", by: .patch), "1.2.4")
        XCTAssertEqual(ReleaseManagerService.bumpVersion("1.2.3", by: .minor), "1.3.0")
        XCTAssertEqual(ReleaseManagerService.bumpVersion("1.2.3", by: .major), "2.0.0")

        let persistence = DiskPersistenceStore(rootURL: tmp.appendingPathComponent("store", isDirectory: true))
        let store = StudioStore.isolated(
            coreBridge: FerroCoreBridge(binaryURL: nil),
            secretStore: InMemorySecretStore(),
            auditLogger: AuditLogger(fileURL: tmp.appendingPathComponent("audit.jsonl")),
            persistence: persistence,
            harnessDiscovery: MockHarnessDiscovery(snapshot: HarnessDiscoverySnapshot()),
            processRunner: EmptyProcessRunner()
        )
        await store.bootstrap()
        store.createDesignSystemFromTemplate(name: "ReleaseDS")
        let preview = try XCTUnwrap(store.previewRelease(bump: .patch))
        XCTAssertEqual(preview.previousVersion, "1.0.0")
        XCTAssertEqual(preview.version, "1.0.1")

        let release = try await store.cutRelease(bump: .patch, syncRepos: false).get()
        XCTAssertEqual(release.version, "1.0.1")
        XCTAssertEqual(store.activeDesignSystem?.version, "1.0.1")
        XCTAssertEqual(store.releasesForActiveSystem.count, 1)

        let receiptsURL = persistence.bundleDirectoryURL(for: store.activeDesignSystemID).appendingPathComponent("receipts/releases.json")
        XCTAssertTrue(FileManager.default.fileExists(atPath: receiptsURL.path))
        XCTAssertTrue(release.storageResults.contains(where: { $0.providerId == "local-vault" && $0.succeeded }))
    }

    func testWorkspaceFileWatcherDetectsAuditAndRepoEdits() async throws {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("ferro-p4-watch-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tmp) }
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        let auditURL = tmp.appendingPathComponent("audit.jsonl")
        let repoDir = tmp.appendingPathComponent("repo", isDirectory: true)
        try FileManager.default.createDirectory(at: repoDir, withIntermediateDirectories: true)
        try Data("{}\n".utf8).write(to: auditURL)

        let exp = expectation(description: "watcher fires on change")
        exp.assertForOverFulfill = false
        let watcher = WorkspaceFileWatcher(debounceMs: 50)
        watcher.start(auditLogURL: auditURL, repoDirectories: [repoDir]) { _ in
            exp.fulfill()
        }
        try? await Task.sleep(nanoseconds: 80_000_000)
        try Data("{\"id\":\"1\",\"timestamp\":\"now\",\"category\":\"mcp\",\"detail\":\"ok\"}\n".utf8).write(to: auditURL)
        await fulfillment(of: [exp], timeout: 3.0)
        watcher.stop()
        XCTAssertFalse(watcher.isWatching)
    }

    // MARK: - AI-Assisted Repo Recommendations & Quick-Add

    func testRepoRecommendationPreScoringFiltersLinkedArchivedDismissedAndRanksByProjectAndDesignSystem() async {
        final class MockRecGitHub: GitHubServing, @unchecked Sendable {
            let localMap: [String: URL]
            let stackMap: [String: DetectedRepoStack]
            init(localMap: [String: URL] = [:], stackMap: [String: DetectedRepoStack] = [:]) {
                self.localMap = localMap
                self.stackMap = stackMap
            }
            func currentUser() async -> Result<String, GitHubServiceError> { .success("dev") }
            func listAuthAccounts() async -> [GitHubAuthAccount] { [] }
            func switchAuthAccount(login: String) async -> Result<Void, GitHubServiceError> { .success(()) }
            func listOrgs() async -> Result<[GitHubOrg], GitHubServiceError> { .success([]) }
            func listRepos(owner: String?) async -> Result<[GitHubRepoSummary], GitHubServiceError> { .success([]) }
            func cloneRepo(fullName: String, destinationParent: URL) async -> Result<URL, GitHubServiceError> { .failure(.commandFailed("unused")) }
            func createRepo(owner: String, name: String, description: String, isPrivate: Bool, cloneParent: URL?, policy: ProcessPolicy) async -> Result<(repo: GitHubRepoSummary, localURL: URL?), GitHubServiceError> { .failure(.commandFailed("unused")) }
            func detectLocalCheckout(for fullName: String) -> URL? { localMap[fullName.lowercased()] }
            func detectRepoStack(at repoURL: URL) -> DetectedRepoStack? { stackMap[repoURL.path] }
            func detectPlatformTarget(at repoURL: URL) -> String? { stackMap[repoURL.path]?.platformTarget }
            func inspectRepoDiff(repo: LinkedRepo, exportedContent: String) -> RepoDiffResult { RepoDiffResult(fullName: repo.fullName, changedLines: 0, summary: "In Sync", hasChanges: false) }
            func listOpenPRs(fullName: String) async -> Result<[GitHubPRSummary], GitHubServiceError> { .success([]) }
            func createSyncPR(repo: LinkedRepo, designSystem: DesignSystemModel, exportedContent: String, policy: ProcessPolicy) async -> Result<GitHubPRSummary, GitHubServiceError> { .failure(.commandFailed("unused")) }
        }

        let ds = DesignSystemModel(
            id: "atlas-core",
            name: "Atlas Core",
            version: "1.0.0",
            defaultTheme: "ferro",
            tagline: "Cross-platform telemetry interface",
            principles: [],
            tokens: [],
            typeScale: [],
            components: []
        )
        let project = GitHubProject(
            id: "atlas",
            name: "Atlas",
            designSystemId: ds.id,
            repos: [LinkedRepo(fullName: "example-org/atlas-web", platformTarget: "web-react", syncPath: "src/theme/tokens.css")]
        )
        let available = [
            GitHubRepoSummary(nameWithOwner: "example-org/atlas-web", description: "Already linked"),
            GitHubRepoSummary(nameWithOwner: "example-org/atlas-old", isArchived: true, description: "Atlas legacy"),
            GitHubRepoSummary(nameWithOwner: "example-org/atlas-dismissed", description: "Atlas dismissed"),
            GitHubRepoSummary(nameWithOwner: "example-org/atlas-ios", description: "Native iOS client", updatedAt: "2026-12-29T10:00:00Z"),
            GitHubRepoSummary(nameWithOwner: "example-org/telemetry-dash", description: "Atlas Core dashboard", updatedAt: "2026-12-28T10:00:00Z"),
            GitHubRepoSummary(nameWithOwner: "other-org/unrelated-notes", description: "Cooking recipes", updatedAt: "2024-01-01T00:00:00Z")
        ]
        let iosLocal = URL(fileURLWithPath: "/tmp/mock-atlas-ios", isDirectory: true)
        let mockGH = MockRecGitHub(
            localMap: ["example-org/atlas-ios": iosLocal],
            stackMap: [iosLocal.path: DetectedRepoStack(platformTarget: "macos-swiftui", displayName: "SwiftUI", syncPath: "Sources/DesignTokens.swift", reason: "Package.swift")]
        )

        let service = LiveRepoRecommendationService(assistantEngine: MockFailingAssistant())
        let result = await service.recommend(
            project: project,
            designSystem: ds,
            availableRepos: available,
            githubService: mockGH,
            modelID: "",
            modelLabel: "",
            dismissedFullNames: Set(["example-org/atlas-dismissed"])
        )

        let names = result.recommendations.map(\.fullName)
        XCTAssertFalse(names.contains("example-org/atlas-web"))
        XCTAssertFalse(names.contains("example-org/atlas-old"))
        XCTAssertFalse(names.contains("example-org/atlas-dismissed"))
        XCTAssertFalse(names.contains("other-org/unrelated-notes"))
        XCTAssertEqual(names.first, "example-org/atlas-ios")
        XCTAssertTrue(names.contains("example-org/telemetry-dash"))
        XCTAssertEqual(result.recommendations.first?.detectedStack?.displayName, "SwiftUI")
        XCTAssertEqual(result.source, .heuristic)
    }

    func testRepoRecommendationAIAssistedParsesValidatedReposDropsHallucinationsAndEnrichesLocalStack() async {
        final class MockRecAssistant: AssistantServing, Sendable {
            func respond(prompt: String, modelID: String, modelLabel: String, context: AssistantContext) async -> Result<AssistantReply, AssistantError> {
                let json = """
                {
                  "recommendations": [
                    {"fullName": "example-org/orbit-ui", "confidence": "high", "reason": "Shared component library for Orbit apps"},
                    {"fullName": "example-org/hallucinated-repo", "confidence": "high", "reason": "Does not exist"},
                    {"fullName": "example-org/orbit-web", "confidence": "high", "reason": "Already linked"},
                    {"fullName": "example-org/orbit-dismissed", "confidence": "medium", "reason": "Dismissed by user"},
                    {"fullName": "example-org/orbit-cli", "confidence": "suggested", "reason": "Companion CLI sharing Orbit tokens"}
                  ]
                }
                """
                return .success(AssistantReply(text: json, modelLabel: modelLabel))
            }
        }
        final class MockRecGitHub: GitHubServing, @unchecked Sendable {
            let localURL = URL(fileURLWithPath: "/tmp/mock-orbit-ui", isDirectory: true)
            func currentUser() async -> Result<String, GitHubServiceError> { .success("dev") }
            func listAuthAccounts() async -> [GitHubAuthAccount] { [] }
            func switchAuthAccount(login: String) async -> Result<Void, GitHubServiceError> { .success(()) }
            func listOrgs() async -> Result<[GitHubOrg], GitHubServiceError> { .success([]) }
            func listRepos(owner: String?) async -> Result<[GitHubRepoSummary], GitHubServiceError> { .success([]) }
            func cloneRepo(fullName: String, destinationParent: URL) async -> Result<URL, GitHubServiceError> { .failure(.commandFailed("unused")) }
            func createRepo(owner: String, name: String, description: String, isPrivate: Bool, cloneParent: URL?, policy: ProcessPolicy) async -> Result<(repo: GitHubRepoSummary, localURL: URL?), GitHubServiceError> { .failure(.commandFailed("unused")) }
            func detectLocalCheckout(for fullName: String) -> URL? {
                fullName.lowercased() == "example-org/orbit-ui" ? localURL : nil
            }
            func detectRepoStack(at repoURL: URL) -> DetectedRepoStack? {
                repoURL == localURL ? DetectedRepoStack(platformTarget: "ferro-ui", displayName: "Ferro", syncPath: "src/ui/themes.ferro", reason: "workspace.ferro") : nil
            }
            func detectPlatformTarget(at repoURL: URL) -> String? { nil }
            func inspectRepoDiff(repo: LinkedRepo, exportedContent: String) -> RepoDiffResult { RepoDiffResult(fullName: repo.fullName, changedLines: 0, summary: "In Sync", hasChanges: false) }
            func listOpenPRs(fullName: String) async -> Result<[GitHubPRSummary], GitHubServiceError> { .success([]) }
            func createSyncPR(repo: LinkedRepo, designSystem: DesignSystemModel, exportedContent: String, policy: ProcessPolicy) async -> Result<GitHubPRSummary, GitHubServiceError> { .failure(.commandFailed("unused")) }
        }

        let project = GitHubProject(
            id: "orbit",
            name: "Orbit",
            designSystemId: "orbit-ds",
            repos: [LinkedRepo(fullName: "example-org/orbit-web", platformTarget: "web-react", syncPath: "src/tokens.css")]
        )
        let available = [
            GitHubRepoSummary(nameWithOwner: "example-org/orbit-web"),
            GitHubRepoSummary(nameWithOwner: "example-org/orbit-dismissed"),
            GitHubRepoSummary(nameWithOwner: "example-org/orbit-ui", description: "UI kit"),
            GitHubRepoSummary(nameWithOwner: "example-org/orbit-cli", description: "Terminal tool")
        ]

        let service = LiveRepoRecommendationService(assistantEngine: MockRecAssistant())
        let result = await service.recommend(
            project: project,
            designSystem: DesignSystemModel.blank(id: "orbit-ds", name: "Orbit DS"),
            availableRepos: available,
            githubService: MockRecGitHub(),
            modelID: "claude-sonnet",
            modelLabel: "Claude Sonnet",
            dismissedFullNames: Set(["example-org/orbit-dismissed"])
        )

        XCTAssertEqual(result.source, .aiAssisted(modelLabel: "Claude Sonnet"))
        XCTAssertEqual(result.recommendations.map(\.fullName), ["example-org/orbit-ui", "example-org/orbit-cli"])
        XCTAssertEqual(result.recommendations.first?.confidence, .high)
        XCTAssertEqual(result.recommendations.first?.localCheckoutPath, "/tmp/mock-orbit-ui")
        XCTAssertEqual(result.recommendations.first?.detectedStack?.displayName, "Ferro")
    }

    func testRepoRecommendationFallsBackHonestlyToHeuristicOnHarnessError() async {
        final class MockEmptyGitHub: GitHubServing, @unchecked Sendable {
            func currentUser() async -> Result<String, GitHubServiceError> { .success("dev") }
            func listAuthAccounts() async -> [GitHubAuthAccount] { [] }
            func switchAuthAccount(login: String) async -> Result<Void, GitHubServiceError> { .success(()) }
            func listOrgs() async -> Result<[GitHubOrg], GitHubServiceError> { .success([]) }
            func listRepos(owner: String?) async -> Result<[GitHubRepoSummary], GitHubServiceError> { .success([]) }
            func cloneRepo(fullName: String, destinationParent: URL) async -> Result<URL, GitHubServiceError> { .failure(.commandFailed("unused")) }
            func createRepo(owner: String, name: String, description: String, isPrivate: Bool, cloneParent: URL?, policy: ProcessPolicy) async -> Result<(repo: GitHubRepoSummary, localURL: URL?), GitHubServiceError> { .failure(.commandFailed("unused")) }
            func detectLocalCheckout(for fullName: String) -> URL? { nil }
            func detectRepoStack(at repoURL: URL) -> DetectedRepoStack? { nil }
            func detectPlatformTarget(at repoURL: URL) -> String? { nil }
            func inspectRepoDiff(repo: LinkedRepo, exportedContent: String) -> RepoDiffResult { RepoDiffResult(fullName: repo.fullName, changedLines: 0, summary: "In Sync", hasChanges: false) }
            func listOpenPRs(fullName: String) async -> Result<[GitHubPRSummary], GitHubServiceError> { .success([]) }
            func createSyncPR(repo: LinkedRepo, designSystem: DesignSystemModel, exportedContent: String, policy: ProcessPolicy) async -> Result<GitHubPRSummary, GitHubServiceError> { .failure(.commandFailed("unused")) }
        }

        let project = GitHubProject(id: "nova", name: "Nova", designSystemId: "nova-ds", repos: [])
        let available = [
            GitHubRepoSummary(nameWithOwner: "example-org/nova-studio", description: "Nova desktop app", updatedAt: "2026-12-30T10:00:00Z")
        ]

        let service = LiveRepoRecommendationService(assistantEngine: MockFailingAssistant())
        let result = await service.recommend(
            project: project,
            designSystem: DesignSystemModel.blank(id: "nova-ds", name: "Nova DS"),
            availableRepos: available,
            githubService: MockEmptyGitHub(),
            modelID: "claude-sonnet",
            modelLabel: "Claude Sonnet",
            dismissedFullNames: []
        )

        XCTAssertEqual(result.source, .heuristic)
        XCTAssertNotNil(result.note)
        XCTAssertEqual(result.recommendations.map(\.fullName), ["example-org/nova-studio"])
    }

    @MainActor
    func testStudioStoreQuickAddDismissAndUndoProposalForRecommendedRepos() async throws {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("ferro-rec-store-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tmp) }
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)

        final class MockListGitHub: GitHubServing, @unchecked Sendable {
            func currentUser() async -> Result<String, GitHubServiceError> { .success("dev") }
            func listAuthAccounts() async -> [GitHubAuthAccount] { [] }
            func switchAuthAccount(login: String) async -> Result<Void, GitHubServiceError> { .success(()) }
            func listOrgs() async -> Result<[GitHubOrg], GitHubServiceError> { .success([]) }
            func listRepos(owner: String?) async -> Result<[GitHubRepoSummary], GitHubServiceError> {
                .success([
                    GitHubRepoSummary(nameWithOwner: "example-org/spark-ui", description: "Spark UI kit"),
                    GitHubRepoSummary(nameWithOwner: "example-org/spark-web", description: "Spark web app"),
                    GitHubRepoSummary(nameWithOwner: "example-org/spark-docs", description: "Spark docs")
                ])
            }
            func cloneRepo(fullName: String, destinationParent: URL) async -> Result<URL, GitHubServiceError> { .failure(.commandFailed("unused")) }
            func createRepo(owner: String, name: String, description: String, isPrivate: Bool, cloneParent: URL?, policy: ProcessPolicy) async -> Result<(repo: GitHubRepoSummary, localURL: URL?), GitHubServiceError> { .failure(.commandFailed("unused")) }
            func detectLocalCheckout(for fullName: String) -> URL? { nil }
            func detectRepoStack(at repoURL: URL) -> DetectedRepoStack? { nil }
            func detectPlatformTarget(at repoURL: URL) -> String? { nil }
            func inspectRepoDiff(repo: LinkedRepo, exportedContent: String) -> RepoDiffResult { RepoDiffResult(fullName: repo.fullName, changedLines: 0, summary: "Not cloned", hasChanges: false) }
            func listOpenPRs(fullName: String) async -> Result<[GitHubPRSummary], GitHubServiceError> { .success([]) }
            func createSyncPR(repo: LinkedRepo, designSystem: DesignSystemModel, exportedContent: String, policy: ProcessPolicy) async -> Result<GitHubPRSummary, GitHubServiceError> { .failure(.commandFailed("unused")) }
        }

        final class StaticRecommender: RepoRecommending, Sendable {
            func recommend(project: GitHubProject, designSystem: DesignSystemModel?, availableRepos: [GitHubRepoSummary], githubService: any GitHubServing, modelID: String, modelLabel: String, dismissedFullNames: Set<String>) async -> RepoRecommendationResult {
                let linked = Set(project.repos.map { $0.fullName.lowercased() })
                let recs = availableRepos
                    .filter { !linked.contains($0.nameWithOwner.lowercased()) && !dismissedFullNames.contains($0.nameWithOwner.lowercased()) }
                    .map {
                        RepoRecommendation(
                            fullName: $0.nameWithOwner,
                            owner: $0.owner,
                            description: $0.description,
                            reason: "Matches \(project.name)",
                            confidence: .high,
                            score: 0.9,
                            source: .aiAssisted(modelLabel: "Mock AI")
                        )
                    }
                return RepoRecommendationResult(projectId: project.id, recommendations: recs, source: .aiAssisted(modelLabel: "Mock AI"))
            }
        }

        let persistence = DiskPersistenceStore(rootURL: tmp.appendingPathComponent("store", isDirectory: true))
        let store = StudioStore.isolated(
            coreBridge: FerroCoreBridge(binaryURL: nil),
            secretStore: InMemorySecretStore(),
            auditLogger: AuditLogger(fileURL: tmp.appendingPathComponent("audit.jsonl")),
            persistence: persistence,
            harnessDiscovery: MockHarnessDiscovery(snapshot: HarnessDiscoverySnapshot()),
            githubService: MockListGitHub(),
            repoRecommender: StaticRecommender(),
            processRunner: EmptyProcessRunner()
        )
        await store.bootstrap()
        store.createDesignSystemFromTemplate(name: "Spark Core")
        store.createProject(name: "Spark", designSystemId: store.activeDesignSystemID)
        await store.refreshRepoRecommendations(force: true)

        XCTAssertEqual(store.activeProjectRecommendations.count, 3)

        // Dismiss persists and filters immediately
        store.dismissRecommendedRepo("example-org/spark-docs")
        XCTAssertEqual(store.activeProjectRecommendations.count, 2)
        XCTAssertEqual(persistence.loadSettings().dismissedRepoRecommendationsByProject["spark"], ["example-org/spark-docs"])

        // Batch quick-add links both remaining repos and clears them from recommendations
        store.quickAddRecommendedRepos(["example-org/spark-ui", "example-org/spark-web"])
        XCTAssertEqual(store.activeProject?.repos.count, 2)
        XCTAssertTrue(store.activeProjectRecommendations.isEmpty)

        // Clear dismissed brings spark-docs back
        store.clearDismissedRecommendations()
        await store.refreshRepoRecommendations(force: true)
        XCTAssertEqual(store.activeProjectRecommendations.map(\.fullName), ["example-org/spark-docs"])

        // Proposal action .linkRecommendedRepos applies and undoes atomically
        let prop = DesignProposal(
            id: "prop-link-1",
            title: "Link recommended docs repo",
            detail: "Adds spark-docs to Spark",
            actions: [.linkRecommendedRepos(fullNames: ["example-org/spark-docs"])]
        )
        store.messages.append(AssistantMessage(id: "m1", isUser: false, author: "AI", modelLabel: "Mock", text: "Suggest linking", proposal: prop))
        store.applyProposal("prop-link-1")
        XCTAssertEqual(store.activeProject?.repos.count, 3)
        XCTAssertTrue(store.messages[0].proposal?.applied == true)

        store.undoProposal("prop-link-1")
        XCTAssertEqual(store.activeProject?.repos.count, 2)
        XCTAssertFalse(store.messages[0].proposal?.applied == true)
    }

    // MARK: - Wave 1: Color Science (OKLCH, Gamut, APCA, Contrast Auto-Fix)

    func testOklchRoundTripAccuracyAcrossPrimariesAndNeutrals() {
        let hexes = ["#000000", "#ffffff", "#808080", "#dc2626", "#1d4ed8", "#15803d", "#fbbf24", "#0b0d12", "#38bdf8", "#b91c1c"]
        for hex in hexes {
            let original = PaletteRGB(hex: hex)
            let oklch = original.toOklch()
            let roundTrip = oklch.toPaletteRGB()
            XCTAssertLessThanOrEqual(abs(Int(original.r) - Int(roundTrip.r)), 1, "Red channel mismatch for \(hex): \(roundTrip.hexString)")
            XCTAssertLessThanOrEqual(abs(Int(original.g) - Int(roundTrip.g)), 1, "Green channel mismatch for \(hex): \(roundTrip.hexString)")
            XCTAssertLessThanOrEqual(abs(Int(original.b) - Int(roundTrip.b)), 1, "Blue channel mismatch for \(hex): \(roundTrip.hexString)")
            XCTAssertEqual(OklchColor(hex: hex).l, oklch.l, accuracy: 0.0001)
            XCTAssertGreaterThanOrEqual(oklch.h, 0.0)
            XCTAssertLessThan(oklch.h, 360.0)
        }
    }

    func testOklchGamutSafeClampingPreservesLightnessAndHue() {
        let outOfGamut = OklchColor(l: 0.65, c: 0.45, h: 145.0)
        let clampedRGB = outOfGamut.toPaletteRGB()
        let recovered = clampedRGB.toOklch()
        // Gamut-safe binary search must yield a valid sRGB color preserving lightness and hue
        XCTAssertEqual(recovered.l, outOfGamut.l, accuracy: 0.03)
        let hueDiff = min(abs(recovered.h - outOfGamut.h), 360.0 - abs(recovered.h - outOfGamut.h))
        XCTAssertLessThan(hueDiff, 4.0)
        XCTAssertLessThan(recovered.c, outOfGamut.c)

        // Boundary lightness clamps
        XCTAssertEqual(OklchColor(l: 0.0, c: 0.2, h: 30.0).hexString, "#000000")
        XCTAssertEqual(OklchColor(l: 1.0, c: 0.2, h: 240.0).hexString, "#ffffff")
    }

    func testApcaContrastPolaritySignAndThresholds() {
        let black = PaletteRGB(hex: "#000000")
        let white = PaletteRGB(hex: "#ffffff")
        let darkOnLight = PaletteRGB.apcaContrast(text: black, background: white)
        let lightOnDark = PaletteRGB.apcaContrast(text: white, background: black)
        let identical = PaletteRGB.apcaContrast(text: PaletteRGB(hex: "#777777"), background: PaletteRGB(hex: "#777777"))

        // SAPC-APCA 0.0.98G-4g: BoW positive ~+106.0, WoB negative ~-107.9
        XCTAssertGreaterThan(darkOnLight, 100.0)
        XCTAssertLessThan(darkOnLight, 110.0)
        XCTAssertLessThan(lightOnDark, -100.0)
        XCTAssertGreaterThan(lightOnDark, -112.0)
        XCTAssertEqual(identical, 0.0, accuracy: 0.001)
        XCTAssertEqual(ColorScience.apcaContrast(text: black, background: white), darkOnLight, accuracy: 0.0001)
    }

    func testGenerateTonalRampProduces11MonotonicStopsAndDeltaE() {
        let ramp = ColorScience.generateTonalRamp(seedHex: "#3b82f6")
        XCTAssertEqual(ramp.map(\.step), [50, 100, 200, 300, 400, 500, 600, 700, 800, 900, 950])
        for i in 0..<(ramp.count - 1) {
            XCTAssertGreaterThan(ramp[i].oklch.l, ramp[i + 1].oklch.l, "Ramp should strictly decrease in lightness")
            XCTAssertGreaterThan(ColorScience.deltaE(a: ramp[i].oklch, b: ramp[i + 1].oklch), 0.02)
            XCTAssertTrue(ramp[i].hex.hasPrefix("#") && ramp[i].hex.count == 7)
        }
        XCTAssertEqual(ColorScience.deltaE(a: ramp[0].oklch, b: ramp[0].oklch), 0.0, accuracy: 0.00001)
    }

    func testDeriveThemeTwinsProducesAccessibleDarkLightAndHighContrastMaps() {
        // Test with a notoriously tricky bright yellow seed
        let twins = ColorScience.deriveThemeTwins(brandHex: "#facc15", neutralSeedHex: "#1e293b")
        let requiredKeys = ["color.canvas", "color.surface", "color.elevated", "color.border", "color.text.primary", "color.text.secondary", "color.accent", "color.on.accent"]
        for key in requiredKeys {
            XCTAssertNotNil(twins.dark[key], "Missing dark key \(key)")
            XCTAssertNotNil(twins.light[key], "Missing light key \(key)")
            XCTAssertNotNil(twins.highContrast[key], "Missing highContrast key \(key)")
        }

        let darkTextCanvas = PaletteRGB.wcagContrastRatio(PaletteRGB(hex: twins.dark["color.text.primary"]!), PaletteRGB(hex: twins.dark["color.canvas"]!))
        let lightTextCanvas = PaletteRGB.wcagContrastRatio(PaletteRGB(hex: twins.light["color.text.primary"]!), PaletteRGB(hex: twins.light["color.canvas"]!))
        let hcTextCanvas = PaletteRGB.wcagContrastRatio(PaletteRGB(hex: twins.highContrast["color.text.primary"]!), PaletteRGB(hex: twins.highContrast["color.canvas"]!))
        let hcAccentBtn = PaletteRGB.wcagContrastRatio(PaletteRGB(hex: twins.highContrast["color.on.accent"]!), PaletteRGB(hex: twins.highContrast["color.accent"]!))

        XCTAssertGreaterThanOrEqual(darkTextCanvas, 4.5)
        XCTAssertGreaterThanOrEqual(lightTextCanvas, 4.5)
        XCTAssertGreaterThanOrEqual(hcTextCanvas, 7.0)
        XCTAssertGreaterThanOrEqual(hcAccentBtn, 7.0)
    }

    func testSuggestFixedHexAndAutoFixContrastMatrixConverges() {
        let fg = PaletteRGB(hex: "#64748b")
        let bg = PaletteRGB(hex: "#1e293b")
        let originalH = fg.toOklch().h
        let fixedHex = ColorScience.suggestFixedHex(foreground: fg, background: bg, minWcag: 4.5, minApcaLc: 60.0)
        let fixedRGB = PaletteRGB(hex: fixedHex)
        XCTAssertGreaterThanOrEqual(PaletteRGB.wcagContrastRatio(fixedRGB, bg), 4.5)
        XCTAssertGreaterThanOrEqual(abs(ColorScience.apcaContrast(text: fixedRGB, background: bg)), 60.0)
        let hueDiff = min(abs(fixedRGB.toOklch().h - originalH), 360.0 - abs(fixedRGB.toOklch().h - originalH))
        XCTAssertLessThan(hueDiff, 6.0)

        var ds = DesignSystemModel.ferroCoreDefault()
        ds.tokens = ds.tokens.map { tok in
            if tok.name == "color.text.secondary" {
                var t = tok; t.value = "#2b3242"; return t
            }
            return tok
        }
        let beforeAudit = ColorScience.auditContrastMatrix(for: ds, lightMode: false)
        XCTAssertTrue(beforeAudit.contains(where: { $0.foregroundToken == "color.text.secondary" && (!$0.passesWCAG || !$0.passesAPCA) }))

        let fixedCount = ColorScience.autoFixFailingPairs(in: &ds, lightMode: false)
        XCTAssertGreaterThan(fixedCount, 0)

        let afterAudit = ColorScience.auditContrastMatrix(for: ds, lightMode: false)
        let secondaryAfter = afterAudit.filter { $0.foregroundToken == "color.text.secondary" }
        XCTAssertFalse(secondaryAfter.isEmpty)
        for pair in secondaryAfter {
            XCTAssertTrue(pair.passesWCAG, "Expected WCAG pass for \(pair.id), got \(pair.wcagRatio)")
            XCTAssertTrue(pair.passesAPCA, "Expected APCA pass for \(pair.id), got \(pair.apcaLc)")
        }

        // Calling auto-fix a second time is idempotent
        XCTAssertEqual(ColorScience.autoFixFailingPairs(in: &ds, lightMode: false), 0)
    }

    // MARK: - Wave 1: Craft Models, Fluid Type & Backward-Compatible Codable

    func testCraftModelsDefaultsAndLegacyBundleBackwardCompatibility() throws {
        // Legacy JSON bundle lacking all Wave 1 craft fields must decode with defaults
        let legacyDSJSON = """
        {
          "id": "legacy-ds",
          "name": "Legacy DS",
          "version": "1.0.0",
          "defaultTheme": "ferro",
          "principles": [],
          "tokens": [{"tier": "semantic", "name": "color.canvas", "dtcgType": "color", "value": "#0b0d12"}],
          "typeScale": [{"role": "Body", "family": "System UI", "sizePx": 14, "weight": 400, "lineHeightPct": 150}],
          "components": []
        }
        """
        let decoded = try JSONDecoder().decode(DesignSystemModel.self, from: Data(legacyDSJSON.utf8))
        XCTAssertEqual(decoded.surfaceElevation, SurfaceElevationStep.defaults)
        XCTAssertEqual(decoded.zIndexLayers, ZIndexLayerToken.defaults)
        XCTAssertEqual(decoded.zIndexLayers.map(\.name), ["base", "sticky", "dropdown", "popover", "modal", "toast"])
        XCTAssertEqual(decoded.zIndexLayers.map(\.value), [0, 100, 200, 300, 400, 500])
        XCTAssertEqual(decoded.layoutGrid, LayoutGridSpec.defaults)
        XCTAssertEqual(decoded.densityProfile, .default)
        XCTAssertEqual(decoded.interactionStates, InteractionStateSpec.defaults)
        XCTAssertEqual(decoded.guardrails, DesignGuardrailsPolicy.defaults)
        XCTAssertEqual(decoded.typeScale[0].fluidClamp, "")
        XCTAssertFalse(decoded.typeScale[0].tabularNums)
        XCTAssertNil(decoded.typeScale[0].maxMeasureCh)

        // Fluid clamp expression generation
        let clampExpr = TypeScaleEntry.fluidClampExpression(minPx: 16, maxPx: 32, minViewportPx: 360, maxViewportPx: 1440)
        XCTAssertTrue(clampExpr.hasPrefix("clamp(1rem,"))
        XCTAssertTrue(clampExpr.hasSuffix("2rem)"))
        XCTAssertTrue(clampExpr.contains("vw"))

        // Round-trip persistence through bundle save/load
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("ferro-craft-ds-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tmp) }
        var modified = decoded
        modified.densityProfile = .compact
        modified.guardrails.minDesktopHitTargetPx = 28
        modified.typeScale[0].fluidClamp = clampExpr
        modified.typeScale[0].tabularNums = true
        modified.typeScale[0].maxMeasureCh = 65
        _ = try modified.saveBundle(to: tmp)
        let reloaded = try DesignSystemModel.loadBundle(from: tmp)
        XCTAssertEqual(reloaded.densityProfile, .compact)
        XCTAssertEqual(reloaded.guardrails.minDesktopHitTargetPx, 28)
        XCTAssertEqual(reloaded.typeScale[0].fluidClamp, clampExpr)
        XCTAssertTrue(reloaded.typeScale[0].tabularNums)
        XCTAssertEqual(reloaded.typeScale[0].maxMeasureCh, 65)
    }

    func testGuardrailScannerDetectsPickerArrowsMultiplePrimaryCTAsTinyTargetsAndUppercasedIdentifiers() throws {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("ferro-guardrail-scan-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tmp) }
        try FileManager.default.createDirectory(at: tmp.appendingPathComponent("Sources"), withIntermediateDirectories: true)

        let swiftSource = """
        import SwiftUI
        struct SampleView: View {
            @State var selection = "a"
            var filePath = "src/main.ferro"
            var body: some View {
                VStack {
                    Picker("Mode", selection: $selection) {
                        Text("A").tag("a")
                    }
                    Picker("View", selection: $selection) {
                        Text("B").tag("b")
                    }
                    .pickerStyle(.segmented)
                    Button("Save") {}
                        .buttonStyle(.borderedProminent)
                    Button("Publish") {}
                        .buttonStyle(.borderedProminent)
                    Button("x") {}
                        .frame(width: 14, height: 14)
                    Text(filePath.uppercased())
                }
            }
        }
        """
        try Data(swiftSource.utf8).write(to: tmp.appendingPathComponent("Sources/SampleView.swift"))

        let ds = DesignSystemModel.ferroCoreDefault()
        let report = DesignAdherenceScanner.scan(repoRoot: tmp, repoFullName: "org/sample", syncPath: "", designSystem: ds)
        let guardrails = report.violations.filter { $0.category == .guardrailViolation }

        XCTAssertTrue(guardrails.contains(where: { $0.message.lowercased().contains("picker") }), "Expected double-arrow picker violation")
        XCTAssertFalse(guardrails.contains(where: { $0.snippet.contains("View") && $0.message.lowercased().contains("picker") }), "Segmented picker should not trigger double-arrow violation")
        XCTAssertTrue(guardrails.contains(where: { $0.message.lowercased().contains("primary") }), "Expected multiple primary CTA violation")
        XCTAssertTrue(guardrails.contains(where: { $0.message.lowercased().contains("hit target") }), "Expected tiny hit target violation")
        XCTAssertTrue(guardrails.contains(where: { $0.message.lowercased().contains("casing") || $0.message.lowercased().contains("uppercase") }), "Expected technical casing violation")
    }

    func testGuardrailScannerDetectsTinyHitTargetAcrossChainedModifiers() throws {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("ferro-guardrail-chain-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tmp) }
        try FileManager.default.createDirectory(at: tmp.appendingPathComponent("Sources"), withIntermediateDirectories: true)

        let swiftSource = """
        import SwiftUI
        struct ChainedView: View {
            var body: some View {
                VStack {
                    Button("Save") {}
                        .buttonStyle(.borderedProminent)
                        .padding(.horizontal, 4)
                        .frame(width: 18, height: 18)
                    Text("Caption")
                        .frame(height: 12)
                }
            }
        }
        """
        try Data(swiftSource.utf8).write(to: tmp.appendingPathComponent("Sources/ChainedView.swift"))

        let ds = DesignSystemModel.ferroCoreDefault()
        let report = DesignAdherenceScanner.scan(repoRoot: tmp, repoFullName: "org/chained", syncPath: "", designSystem: ds)
        let hitTargets = report.violations.filter {
            $0.category == .guardrailViolation && $0.message.lowercased().contains("hit target")
        }
        XCTAssertEqual(hitTargets.count, 1, "Expected exactly 1 hit target violation on chained Button, got \(hitTargets)")
        XCTAssertEqual(hitTargets.first?.line, 8)
        XCTAssertEqual(hitTargets.first?.foundValue, "18px")
    }

    @MainActor
    func testStudioStoreWave1CraftMutationsSupportUndoAndPersist() async throws {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("ferro-wave1-store-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tmp) }
        let persistence = DiskPersistenceStore(rootURL: tmp.appendingPathComponent("store", isDirectory: true))
        let store = StudioStore.isolated(
            coreBridge: FerroCoreBridge(binaryURL: nil),
            secretStore: InMemorySecretStore(),
            auditLogger: AuditLogger(fileURL: tmp.appendingPathComponent("audit.jsonl")),
            persistence: persistence,
            harnessDiscovery: MockHarnessDiscovery(snapshot: HarnessDiscoverySnapshot()),
            githubService: LiveGitHubService(processRunner: EmptyProcessRunner(), searchRoots: []),
            processRunner: EmptyProcessRunner()
        )
        await store.bootstrap()
        store.createDesignSystemFromTemplate(name: "Craft Lab")

        // OKLCH tonal ramp + undo
        store.applyOklchTonalRamp(prefix: "brand", seedHex: "#3b82f6")
        XCTAssertNotNil(store.activeDesignSystem?.tokens.first(where: { $0.name == "palette.brand.500" }))
        store.undo()
        XCTAssertNil(store.activeDesignSystem?.tokens.first(where: { $0.name == "palette.brand.500" }))

        // Theme twins + undo
        store.applyDerivedThemeTwins(brandHex: "#2563eb", neutralSeedHex: "#334155")
        XCTAssertNotNil(store.activeDesignSystem?.lightTokenOverrides["color.canvas"])
        store.undo()

        // Contrast auto-fix
        store.updateActiveDesignSystem { ds in
            if let i = ds.tokens.firstIndex(where: { $0.name == "color.text.secondary" }) {
                ds.tokens[i].value = "#252b36"
            }
        }
        let fixed = store.autoFixContrastMatrix(lightMode: false)
        XCTAssertGreaterThan(fixed, 0)

        // Density, guardrails, z-index, layout grid, interaction states, surface elevation
        store.setDensityProfile(.compact)
        XCTAssertEqual(store.activeDesignSystem?.densityProfile, DensityProfile.compact)
        store.undo()
        XCTAssertEqual(store.activeDesignSystem?.densityProfile, DensityProfile.default)

        var policy = DesignGuardrailsPolicy.defaults
        policy.maxBadgesPerRow = 1
        store.updateGuardrails(policy)
        XCTAssertEqual(store.activeDesignSystem?.guardrails.maxBadgesPerRow, 1)

        var layers = ZIndexLayerToken.defaults
        layers.append(ZIndexLayerToken(id: "tooltip", name: "tooltip", value: 600, usage: "Tooltips"))
        store.updateZIndexLayers(layers)
        XCTAssertEqual(store.activeDesignSystem?.zIndexLayers.count, 7)

        var grid = LayoutGridSpec.defaults
        grid.columns = 16
        store.updateLayoutGrid(grid)
        XCTAssertEqual(store.activeDesignSystem?.layoutGrid.columns, 16)

        var states = InteractionStateSpec.defaults
        states.disabledOpacity = 0.45
        store.updateInteractionStates(states)
        XCTAssertEqual(store.activeDesignSystem?.interactionStates.disabledOpacity, 0.45)

        var steps = SurfaceElevationStep.defaults
        steps[0].blurPx = 12
        store.updateSurfaceElevation(steps)
        XCTAssertEqual(store.activeDesignSystem?.surfaceElevation[0].blurPx, 12)

        // Verify persisted on disk
        let reloaded = persistence.loadDesignSystems().first { $0.id == store.activeDesignSystemID }
        XCTAssertEqual(reloaded?.guardrails.maxBadgesPerRow, 1)
        XCTAssertEqual(reloaded?.zIndexLayers.count, 7)
        XCTAssertEqual(reloaded?.layoutGrid.columns, 16)
        XCTAssertEqual(reloaded?.interactionStates.disabledOpacity, 0.45)
        XCTAssertEqual(reloaded?.surfaceElevation[0].blurPx, 12)
    }

    // MARK: - Wave 2: Vision Critic, Live Click-to-Inspect & Visual Regression

    func testVisualCritiqueDeterministicAnalyzerAiMergeFallbackAndFixPatch() async throws {
        var ds = DesignSystemModel.ferroCoreDefault()
        // Enforce square geometry for radius test
        if let idx = ds.tokens.firstIndex(where: { $0.name == "card.radius" }) {
            ds.tokens[idx].value = "0px"
        }

        let metrics: [DOMElementMetric] = [
            // 1. Clipped text
            DOMElementMetric(selector: ".header-title", tag: "h1", text: "Very Long Truncated Heading", xPct: 10, yPct: 5, widthPx: 200, heightPx: 32, colorHex: "#f1f5f9", bgHex: "#0b0d12", fontSizePx: 24, borderRadiusPx: 0, isClipped: true, role: "heading"),
            // 2. Low contrast + off-system color
            DOMElementMetric(selector: ".muted-note", tag: "p", text: "Subtle note", xPct: 12, yPct: 20, widthPx: 300, heightPx: 24, colorHex: "#1e293b", bgHex: "#0b0d12", fontSizePx: 14, borderRadiusPx: 0, isClipped: false, role: ""),
            // 3. Tiny hit target + non-zero radius on square geometry + primary CTA #1
            DOMElementMetric(selector: "#cta-primary", tag: "button", text: "Save", xPct: 50, yPct: 40, widthPx: 18, heightPx: 18, colorHex: "#ffffff", bgHex: "#dc2626", fontSizePx: 12, borderRadiusPx: 6, isClipped: false, role: "primary button"),
            // 4. Duplicate primary CTA #2
            DOMElementMetric(selector: "#cta-publish", tag: "button", text: "Publish", xPct: 70, yPct: 40, widthPx: 96, heightPx: 34, colorHex: "#ffffff", bgHex: "#dc2626", fontSizePx: 13, borderRadiusPx: 0, isClipped: false, role: "primary button")
        ]

        let det = VisualCritiqueService.analyzeDeterministically(
            metrics: metrics,
            viewport: .desktop1440,
            lightMode: false,
            designSystem: ds
        )
        XCTAssertTrue(det.contains(where: { $0.category == "clipping" && $0.cssSelector == ".header-title" }))
        XCTAssertTrue(det.contains(where: { $0.category == "contrast" && $0.cssSelector == ".muted-note" }))
        XCTAssertTrue(det.contains(where: { $0.category == "off_system_color" && $0.cssSelector == ".muted-note" }))
        XCTAssertTrue(det.contains(where: { $0.category == "hit_target" && $0.cssSelector == "#cta-primary" }))
        XCTAssertTrue(det.contains(where: { $0.category == "radius" && $0.cssSelector == "#cta-primary" }))
        XCTAssertTrue(det.contains(where: { $0.category == "primary_cta" && $0.cssSelector == "#cta-publish" }))

        // AI merge with deduplication
        struct MockCritiqueAssistant: AssistantServing {
            let replyText: String
            func respond(prompt: String, modelID: String, modelLabel: String, context: AssistantContext) async -> Result<AssistantReply, AssistantError> {
                .success(AssistantReply(text: replyText, modelLabel: modelLabel))
            }
        }
        let aiJSON = """
        [
          {"cssSelector": ".header-title", "category": "clipping", "severity": "error", "title": "Duplicate clipping", "detail": "Should dedupe", "xPct": 10, "yPct": 5, "suggestedFix": "wrap"},
          {"cssSelector": ".hero", "category": "hierarchy", "severity": "info", "title": "Tight vertical rhythm", "detail": "Add section spacing above hero.", "xPct": 50, "yPct": 60, "suggestedToken": "space.5", "suggestedFix": "margin-top: 24px"}
        ]
        """
        let providerGroups = [
            DetectedProviderGroup(
                provider: "claude",
                harnessName: "Claude",
                authSummary: "ok",
                models: [DetectedModel(id: "claude-sonnet", label: "Claude Sonnet", harnessId: "claude")]
            )
        ]
        let merged = await VisualCritiqueService.runCritique(
            repoFullName: "org/web",
            metrics: metrics,
            viewport: .desktop1440,
            lightMode: false,
            designSystem: ds,
            snapshotPaths: ["/tmp/snap.png"],
            assistantEngine: MockCritiqueAssistant(replyText: aiJSON),
            routes: [],
            providerGroups: providerGroups,
            selectedModelID: "claude-sonnet"
        )
        XCTAssertEqual(merged.deterministicCount, det.count)
        XCTAssertEqual(merged.annotations.count, det.count + 1)
        XCTAssertTrue(merged.aiModelLabel.contains("Claude Sonnet"))
        XCTAssertEqual(merged.annotations.map(\.index), Array(1...merged.annotations.count))

        // Graceful fallback when AI fails
        let fallback = await VisualCritiqueService.runCritique(
            repoFullName: "org/web",
            metrics: metrics,
            viewport: .split820,
            lightMode: false,
            designSystem: ds,
            snapshotPaths: [],
            assistantEngine: MockFailingAssistant(),
            routes: [],
            providerGroups: providerGroups,
            selectedModelID: "claude-sonnet"
        )
        XCTAssertEqual(fallback.annotations.count, det.count)
        XCTAssertTrue(fallback.aiModelLabel.lowercased().contains("deterministic"))

        // Fix patch generation on temp repo
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("ferro-critique-patch-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tmp) }
        try FileManager.default.createDirectory(at: tmp.appendingPathComponent("src"), withIntermediateDirectories: true)
        try Data(".muted-note { color: #1e293b; background-color: #0b0d12; }\n".utf8)
            .write(to: tmp.appendingPathComponent("src/styles.css"))
        let repo = LinkedRepo(fullName: "org/web", platformTarget: "web-react", syncPath: "src/tokens.css", localPath: tmp.path)
        let patch = VisualCritiqueService.buildCritiqueFixPatch(report: merged, repo: repo, designSystem: ds)
        XCTAssertTrue(patch.patchedFiles.contains("src/tokens.css"))
        XCTAssertTrue(patch.patchedFiles.contains("src/styles.css"))
        XCTAssertFalse(patch.diffPreview.isEmpty)
        XCTAssertFalse(patch.fileReplacements["src/styles.css"]?.contains("#1e293b") ?? true)
    }

    func testLiveInspectBridgeResolveSnapshotAndCssOverrideEscaping() {
        let ds = DesignSystemModel.ferroCoreDefault()
        XCTAssertTrue(LiveInspectBridge.DOMProbeScript.contains("scrollWidth"))
        XCTAssertTrue(LiveInspectBridge.ClickInspectScript.contains("ferroInspect"))

        let safeJS = LiveInspectBridge.cssOverrideScript(varName: "--color-accent", value: "#ff0055'); alert(1);//\n")
        XCTAssertTrue(safeJS.contains("document.documentElement.style.setProperty"))
        XCTAssertFalse(safeJS.contains("\n"))
        XCTAssertFalse(safeJS.contains("'); alert(1);//"))

        let payload = """
        {
          "selector": "#buy-btn",
          "tag": "button",
          "text": "Buy",
          "computedColorHex": "#f1f5f9",
          "computedBackgroundHex": "#123456",
          "computedRadiusPx": 13,
          "computedPadding": "8px 16px"
        }
        """
        let snap = LiveInspectBridge.resolveSnapshot(from: payload, designSystem: ds, lightMode: false)
        XCTAssertNotNil(snap)
        XCTAssertEqual(snap?.matchedTokens["color"], "color.text.primary")
        XCTAssertTrue(snap?.violatedProperties.contains("background-color") == true)
        XCTAssertTrue(snap?.violatedProperties.contains("border-radius") == true)
        XCTAssertNotNil(snap?.suggestedTokenName)
        XCTAssertNotNil(snap?.suggestedCssVar)
    }

    func testVisualRegressionPixelDiffAndReleaseSnapshotPersistence() throws {
        func makePNG(width: Int, height: Int, fillHex: String, rect: (x: Int, y: Int, w: Int, h: Int, hex: String)? = nil) throws -> Data {
            let colorSpace = CGColorSpaceCreateDeviceRGB()
            var bytes = [UInt8](repeating: 0, count: width * height * 4)
            let bg = PaletteRGB(hex: fillHex)
            for i in 0..<(width * height) {
                bytes[i * 4] = bg.r
                bytes[i * 4 + 1] = bg.g
                bytes[i * 4 + 2] = bg.b
                bytes[i * 4 + 3] = 255
            }
            if let rect {
                let fg = PaletteRGB(hex: rect.hex)
                for y in rect.y..<min(height, rect.y + rect.h) {
                    for x in rect.x..<min(width, rect.x + rect.w) {
                        let idx = (y * width + x) * 4
                        bytes[idx] = fg.r
                        bytes[idx + 1] = fg.g
                        bytes[idx + 2] = fg.b
                        bytes[idx + 3] = 255
                    }
                }
            }
            guard let provider = CGDataProvider(data: Data(bytes) as CFData),
                  let cg = CGImage(
                    width: width,
                    height: height,
                    bitsPerComponent: 8,
                    bitsPerPixel: 32,
                    bytesPerRow: width * 4,
                    space: colorSpace,
                    bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                    provider: provider,
                    decode: nil,
                    shouldInterpolate: false,
                    intent: .defaultIntent
                  ) else {
                throw NSError(domain: "TestPNG", code: 1)
            }
            let out = NSMutableData()
            guard let dest = CGImageDestinationCreateWithData(out, "public.png" as CFString, 1, nil) else {
                throw NSError(domain: "TestPNG", code: 2)
            }
            CGImageDestinationAddImage(dest, cg, nil)
            XCTAssertTrue(CGImageDestinationFinalize(dest))
            return out as Data
        }

        let base = try makePNG(width: 20, height: 20, fillHex: "#0b0d12")
        let same = try makePNG(width: 20, height: 20, fillHex: "#0b0d12")
        let altered = try makePNG(width: 20, height: 20, fillHex: "#0b0d12", rect: (x: 4, y: 6, w: 5, h: 4, hex: "#dc2626"))
        let resized = try makePNG(width: 24, height: 20, fillHex: "#0b0d12")

        let zeroDiff = VisualRegressionService.computePixelDiff(baselinePNG: base, candidatePNG: same, thresholdPercent: 2.0)
        XCTAssertEqual(zeroDiff.diffPercent, 0.0, accuracy: 0.0001)
        XCTAssertEqual(zeroDiff.changedPixels, 0)
        XCTAssertNil(zeroDiff.changedBounds)
        XCTAssertTrue(zeroDiff.passedThreshold)

        let regionDiff = VisualRegressionService.computePixelDiff(baselinePNG: base, candidatePNG: altered, thresholdPercent: 2.0)
        XCTAssertEqual(regionDiff.totalPixels, 400)
        XCTAssertEqual(regionDiff.changedPixels, 20)
        XCTAssertEqual(regionDiff.diffPercent, 5.0, accuracy: 0.01)
        XCTAssertFalse(regionDiff.passedThreshold)
        XCTAssertEqual(regionDiff.changedBounds, VisualDiffBounds(minX: 4, minY: 6, maxX: 8, maxY: 9))

        let dimDiff = VisualRegressionService.computePixelDiff(baselinePNG: base, candidatePNG: resized, thresholdPercent: 2.0)
        XCTAssertGreaterThan(dimDiff.diffPercent, 0.0)
        XCTAssertFalse(dimDiff.passedThreshold)

        // Snapshot save/load round-trip & path containment
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("ferro-visreg-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tmp) }
        let saved1 = try VisualRegressionService.saveReleaseSnapshot(pngData: base, version: "1.0.0", name: "specimen", bundleURL: tmp)
        let saved2 = try VisualRegressionService.saveReleaseSnapshot(pngData: altered, version: "1.1.0", name: "specimen", bundleURL: tmp)
        XCTAssertTrue(FileManager.default.fileExists(atPath: saved1.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: saved2.path))
        XCTAssertEqual(VisualRegressionService.listSnapshotVersions(bundleURL: tmp), ["1.1.0", "1.0.0"])
        let latest = VisualRegressionService.loadLatestBaselineSnapshot(name: "specimen", bundleURL: tmp)
        XCTAssertEqual(latest?.version, "1.1.0")
        XCTAssertEqual(latest?.data, altered)

        // Traversal attempt rejected
        XCTAssertThrowsError(try VisualRegressionService.saveReleaseSnapshot(pngData: base, version: "../../etc", name: "bad", bundleURL: tmp))
    }

    @MainActor
    func testStudioStoreWave2CritiqueInspectCommitUndoAndRegression() async throws {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("ferro-wave2-store-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tmp) }
        let repoDir = tmp.appendingPathComponent("web", isDirectory: true)
        try FileManager.default.createDirectory(at: repoDir, withIntermediateDirectories: true)
        try Data(":root { --color-accent: #dc2626; }\n".utf8).write(to: repoDir.appendingPathComponent("index.html"))

        let persistence = DiskPersistenceStore(rootURL: tmp.appendingPathComponent("store", isDirectory: true))
        let store = StudioStore.isolated(
            coreBridge: FerroCoreBridge(binaryURL: nil),
            secretStore: InMemorySecretStore(),
            auditLogger: AuditLogger(fileURL: tmp.appendingPathComponent("audit.jsonl")),
            persistence: persistence,
            harnessDiscovery: MockHarnessDiscovery(snapshot: HarnessDiscoverySnapshot()),
            githubService: LiveGitHubService(processRunner: EmptyProcessRunner(), searchRoots: []),
            processRunner: EmptyProcessRunner()
        )
        await store.bootstrap()
        store.createDesignSystemFromTemplate(name: "Wave Two")
        store.createProject(name: "W2", designSystemId: store.activeDesignSystemID)
        store.projects[0].repos = [LinkedRepo(fullName: "org/web", platformTarget: "web-react", syncPath: "tokens.css", localPath: repoDir.path)]

        // Live token override commit + undo/redo
        let beforeAccent = store.activeDesignSystem?.resolvedColorHex(named: "color.accent", lightMode: false, fallback: "")
        store.commitLiveTokenOverride(tokenName: "color.accent", value: "#2563eb", lightMode: false)
        XCTAssertEqual(store.activeDesignSystem?.resolvedColorHex(named: "color.accent", lightMode: false, fallback: ""), "#2563eb")
        store.undo()
        XCTAssertEqual(store.activeDesignSystem?.resolvedColorHex(named: "color.accent", lightMode: false, fallback: ""), beforeAccent)
        store.redo()
        XCTAssertEqual(store.activeDesignSystem?.resolvedColorHex(named: "color.accent", lightMode: false, fallback: ""), "#2563eb")

        // Visual critique + fix patch
        let metrics = [
            DOMElementMetric(selector: ".badge", tag: "span", text: "Truncated label", xPct: 15, yPct: 10, widthPx: 40, heightPx: 16, colorHex: "#2563eb", bgHex: "#0b0d12", fontSizePx: 12, borderRadiusPx: 4, isClipped: true, role: "")
        ]
        let report = await store.runVisualCritique(repoFullName: "org/web", domMetrics: metrics, lightMode: false, snapshotPaths: [])
        XCTAssertNotNil(report)
        XCTAssertEqual(store.latestVisualCritique?.annotations.count, report?.annotations.count)
        let fixPatch = store.buildCritiqueFixPatch(for: "org/web")
        XCTAssertNotNil(fixPatch)

        // Visual regression baseline save & evaluation
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        var bytes = [UInt8](repeating: 255, count: 10 * 10 * 4)
        for i in 0..<100 { bytes[i * 4] = 11; bytes[i * 4 + 1] = 13; bytes[i * 4 + 2] = 18; bytes[i * 4 + 3] = 255 }
        let provider = CGDataProvider(data: Data(bytes) as CFData)!
        let cg = CGImage(width: 10, height: 10, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: 40, space: colorSpace, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue), provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)!
        let out = NSMutableData()
        let dest = CGImageDestinationCreateWithData(out, "public.png" as CFString, 1, nil)!
        CGImageDestinationAddImage(dest, cg, nil)
        CGImageDestinationFinalize(dest)
        let png = out as Data

        let savedURL = store.saveReleaseVisualBaseline(pngData: png, version: "1.0.0")
        XCTAssertNotNil(savedURL)
        let diff = store.evaluateVisualRegression(candidatePNG: png)
        XCTAssertEqual(diff?.diffPercent ?? -1, 0.0, accuracy: 0.001)
        XCTAssertEqual(store.latestVisualRegressionBaselineVersion, "1.0.0")
    }

    func testVisualCritiquePatchEmitsValidDeduplicatedCSSAndNoAliasBraces() throws {
        var ds = DesignSystemModel.ferroCoreDefault()
        // Add a deliberate duplicate token key to ensure exporter deduplicates cleanly
        ds.tokens.append(DesignToken(tier: .semantic, name: "color.accent", dtcgType: "color", value: "#ef4444"))

        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("ferro-critique-css-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tmp) }
        try FileManager.default.createDirectory(at: tmp.appendingPathComponent("styles"), withIntermediateDirectories: true)
        try Data(":root {\n  --color-canvas: #0b0d12;\n}\n".utf8)
            .write(to: tmp.appendingPathComponent("styles/tokens.css"))

        let repo = LinkedRepo(fullName: "org/web", platformTarget: "web-react", syncPath: "styles/tokens.css", localPath: tmp.path)
        let report = VisualCritiqueReport(repoFullName: "org/web", annotations: [], deterministicCount: 0, aiModelLabel: "Deterministic only")
        let patch = VisualCritiqueService.buildCritiqueFixPatch(report: report, repo: repo, designSystem: ds)
        let css = try XCTUnwrap(patch.fileReplacements["styles/tokens.css"])

        // Must have exactly one :root { and one closing }
        XCTAssertEqual(css.components(separatedBy: ":root {").count - 1, 1)
        XCTAssertEqual(css.components(separatedBy: "}").count - 1, 1)

        // No raw DTCG {alias} braces inside any CSS declaration value
        for line in css.split(separator: "\n") {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("--") {
                XCTAssertFalse(trimmed.contains("{"), "Raw DTCG alias leaked into CSS: \(trimmed)")
                XCTAssertFalse(trimmed.contains("}"), "Raw DTCG alias brace leaked into CSS: \(trimmed)")
            }
        }
        XCTAssertTrue(css.contains("--button-primary-bg: var(--color-accent);"))

        // No duplicate CSS custom property declarations
        var seenProps = Set<String>()
        for line in css.split(separator: "\n") {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard trimmed.hasPrefix("--"), let colon = trimmed.firstIndex(of: ":") else { continue }
            let prop = String(trimmed[..<colon])
            XCTAssertTrue(seenProps.insert(prop).inserted, "Duplicate CSS property emitted: \(prop)")
        }
    }

    func testVisualCritiqueSkipsNearIdenticalColorsAndConsolidatesRepeatedOffSystemHex() {
        let ds = DesignSystemModel.ferroCoreDefault()
        // #f8fafc is visually indistinguishable from #f1f5f9 (deltaE < 0.025)
        // #12ab34 is genuinely off-system and repeated across 3 elements
        let metrics: [DOMElementMetric] = [
            DOMElementMetric(selector: "h1", tag: "h1", text: "Title", xPct: 10, yPct: 5, widthPx: 200, heightPx: 30, colorHex: "#f8fafc", bgHex: "#0b0d12"),
            DOMElementMetric(selector: "p.one", tag: "p", text: "First", xPct: 10, yPct: 20, widthPx: 200, heightPx: 24, colorHex: "#f8fafc", bgHex: "#0b0d12"),
            DOMElementMetric(selector: ".chip-a", tag: "span", text: "A", xPct: 10, yPct: 40, widthPx: 60, heightPx: 24, colorHex: "#12ab34", bgHex: "#0b0d12"),
            DOMElementMetric(selector: ".chip-b", tag: "span", text: "B", xPct: 25, yPct: 40, widthPx: 60, heightPx: 24, colorHex: "#12ab34", bgHex: "#0b0d12"),
            DOMElementMetric(selector: ".chip-c", tag: "span", text: "C", xPct: 40, yPct: 40, widthPx: 60, heightPx: 24, colorHex: "#12ab34", bgHex: "#0b0d12")
        ]
        let det = VisualCritiqueService.analyzeDeterministically(metrics: metrics, viewport: .desktop1440, lightMode: false, designSystem: ds)
        let offSystem = det.filter { $0.category == "off_system_color" }

        XCTAssertFalse(offSystem.contains(where: { $0.title.contains("#f8fafc") }), "Near-identical #f8fafc should not flood critique warnings")
        XCTAssertEqual(offSystem.filter { $0.title.contains("#12ab34") }.count, 1, "Repeated off-system hex should be consolidated into 1 high-signal finding")
    }

    // MARK: - Wave 3: Art Direction Explorer, Repo DNA Extraction & Reference DNA

    @MainActor
    func testArtDirectionExplorerProducesThreeDistinctVariantsAndPerLayerCherryPickWithUndo() async throws {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("ferro-wave3-art-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tmp) }
        let persistence = DiskPersistenceStore(rootURL: tmp.appendingPathComponent("store", isDirectory: true))
        let store = StudioStore.isolated(
            coreBridge: FerroCoreBridge(binaryURL: nil),
            secretStore: InMemorySecretStore(),
            auditLogger: AuditLogger(fileURL: tmp.appendingPathComponent("audit.jsonl")),
            persistence: persistence,
            harnessDiscovery: MockHarnessDiscovery(snapshot: HarnessDiscoverySnapshot()),
            assistantEngine: MockFailingAssistant(),
            githubService: LiveGitHubService(processRunner: EmptyProcessRunner(), searchRoots: []),
            processRunner: EmptyProcessRunner()
        )
        await store.bootstrap()
        store.createDesignSystemFromTemplate(name: "Base Studio")
        let originalAccent = store.activeDesignSystem?.resolvedColorHex(named: "color.accent", lightMode: false, fallback: "")
        let originalTypeScale = store.activeDesignSystem?.typeScale

        let result = await store.exploreArtDirections(brief: "Calm surgical developer workbench with crisp grids and clear hierarchy")
        XCTAssertNotNil(result)
        let unwrapped = try XCTUnwrap(result)
        XCTAssertEqual(unwrapped.candidates.count, 3)

        // All 3 directions must have distinct accents/titles, sanitized SVG, and honest scores
        let titles = Set(unwrapped.candidates.map(\.title))
        XCTAssertEqual(titles.count, 3)
        let accents = Set(unwrapped.candidates.map { $0.designSystem.resolvedColorHex(named: "color.accent", lightMode: false, fallback: "") })
        XCTAssertEqual(accents.count, 3)
        for cand in unwrapped.candidates {
            XCTAssertTrue(cand.emblemSVG.contains("<svg"))
            XCTAssertFalse(cand.emblemSVG.lowercased().contains("<script"))
            XCTAssertGreaterThan(cand.wcagMinRatio, 0)
            XCTAssertGreaterThan(cand.apcaMinLc, 0)
            XCTAssertGreaterThanOrEqual(cand.guardrailScore, 0)
            XCTAssertLessThanOrEqual(cand.guardrailScore, 100)
            // Must not leak base ferro-core palette.forge.600 (#dc2626) into unrelated direction primitives
            XCTAssertNil(cand.designSystem.tokens.first(where: { $0.name == "palette.forge.600" }), "Stale base primitive leaked into \(cand.title)")
        }

        // Cherry-pick ONLY .colors layer — typography must remain unchanged
        let chosen = unwrapped.candidates[2]
        let chosenAccent = chosen.designSystem.resolvedColorHex(named: "color.accent", lightMode: false, fallback: "")
        store.applyArtDirection(chosen, layers: [.colors])
        XCTAssertEqual(store.activeDesignSystem?.resolvedColorHex(named: "color.accent", lightMode: false, fallback: ""), chosenAccent)
        XCTAssertEqual(store.activeDesignSystem?.typeScale, originalTypeScale)

        // Undo rolls back colors cleanly
        store.undo()
        XCTAssertEqual(store.activeDesignSystem?.resolvedColorHex(named: "color.accent", lightMode: false, fallback: ""), originalAccent)

        // Cherry-pick .surfacesAndRadius + .brandMark persists sanitized SVG into bundle
        store.applyArtDirection(chosen, layers: [.surfacesAndRadius, .brandMark])
        XCTAssertTrue(store.activeDesignSystem?.assets.contains(where: { $0.relativePath == "assets/art-direction-emblem.svg" }) == true)
        let bundleURL = persistence.bundleDirectoryURL(for: store.activeDesignSystemID)
        let emblemPath = bundleURL.appendingPathComponent("assets/art-direction-emblem.svg")
        XCTAssertTrue(FileManager.default.fileExists(atPath: emblemPath.path))
    }

    @MainActor
    func testRepoDesignExtractorClustersOklchColorsMinesScalesAndBuildsValidMigrationPatch() async throws {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("ferro-wave3-extract-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tmp) }
        let repoDir = tmp.appendingPathComponent("messy-web", isDirectory: true)
        try FileManager.default.createDirectory(at: repoDir.appendingPathComponent("src"), withIntermediateDirectories: true)

        let css = """
        body { font-family: "Inter", sans-serif; background: #0b0d12; color: #f1f5f9; padding: 16px; gap: 8px; }
        .card { background: #131720; border-radius: 8px; padding: 24px; color: #f2f6fa; }
        .btn { background: #2563eb; border-radius: 6px; padding: 12px; color: #f1f5f9; }
        .btn-alt { background: #2462ea; color: #f2f5f9; }
        """
        let tsx = """
        export function MetricCard() { return <div className="card">42</div>; }
        export const StatusBanner = () => <div>OK</div>;
        """
        try Data(css.utf8).write(to: repoDir.appendingPathComponent("src/styles.css"))
        try Data(tsx.utf8).write(to: repoDir.appendingPathComponent("src/widgets.tsx"))

        let res = RepoDesignExtractorService.extract(
            repoRoot: repoDir,
            repoFullName: "org/messy-web",
            syncPath: "src/tokens.css",
            platformTarget: "web-react"
        )
        let extracted = try res.get()
        XCTAssertEqual(extracted.scannedFiles, 2)
        // Near-duplicate blues (#2563eb / #2462ea) and near-white inks (#f1f5f9 / #f2f6fa / #f2f5f9) must cluster together
        XCTAssertTrue(extracted.colorClusters.contains(where: { $0.memberHexes.count >= 2 }))
        XCTAssertTrue(extracted.spacingValuesPx.contains(8))
        XCTAssertTrue(extracted.spacingValuesPx.contains(16))
        XCTAssertTrue(extracted.spacingValuesPx.contains(24))
        XCTAssertTrue(extracted.radiusValuesPx.contains(6))
        XCTAssertTrue(extracted.radiusValuesPx.contains(8))
        XCTAssertTrue(extracted.fontFamilies.contains(where: { $0.lowercased().contains("inter") }))
        XCTAssertTrue(extracted.detectedComponents.contains("MetricCard"))
        XCTAssertTrue(extracted.detectedComponents.contains("StatusBanner"))

        // Generated DesignSystemModel has Dark & Light twins
        XCTAssertFalse(extracted.designSystem.lightTokenOverrides.isEmpty)

        // Migration patch emits valid CSS without raw DTCG alias braces
        let tokensCSS = try XCTUnwrap(extracted.migrationPatch.fileReplacements["src/tokens.css"])
        XCTAssertEqual(tokensCSS.components(separatedBy: ":root {").count - 1, 1)
        for line in tokensCSS.split(separator: "\n") {
            let t = line.trimmingCharacters(in: .whitespaces)
            if t.hasPrefix("--") {
                XCTAssertFalse(t.contains("{") || t.contains("}"), "Invalid CSS alias leaked: \(t)")
            }
        }

        // Adopt in StudioStore persists & binds to active project
        let persistence = DiskPersistenceStore(rootURL: tmp.appendingPathComponent("store", isDirectory: true))
        let store = StudioStore.isolated(
            coreBridge: FerroCoreBridge(binaryURL: nil),
            secretStore: InMemorySecretStore(),
            auditLogger: AuditLogger(fileURL: tmp.appendingPathComponent("audit.jsonl")),
            persistence: persistence,
            harnessDiscovery: MockHarnessDiscovery(snapshot: HarnessDiscoverySnapshot()),
            githubService: LiveGitHubService(processRunner: EmptyProcessRunner(), searchRoots: []),
            processRunner: EmptyProcessRunner()
        )
        await store.bootstrap()
        store.createProject(name: "Messy", designSystemId: "")
        store.adoptExtractedDesignSystem(extracted, bindToActiveProject: true)
        XCTAssertEqual(store.activeDesignSystemID, extracted.designSystem.id)
        XCTAssertEqual(store.activeProject?.designSystemId, extracted.designSystem.id)
        XCTAssertNotNil(persistence.loadDesignSystems().first(where: { $0.id == extracted.designSystem.id }))
    }

    @MainActor
    func testReferenceDNAExtractorSamplesRealTwoTonePNGAndCreatesUndoableProposal() async throws {
        // Generate synthetic 2-tone PNG: 75% deep slate (#0f172a), 25% vibrant coral (#f97316)
        let width = 40, height = 40
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        let bg = PaletteRGB(hex: "#0f172a")
        let fg = PaletteRGB(hex: "#f97316")
        for y in 0..<height {
            for x in 0..<width {
                let isAccent = (y >= 30) // bottom 25%
                let c = isAccent ? fg : bg
                let i = (y * width + x) * 4
                bytes[i] = c.r; bytes[i + 1] = c.g; bytes[i + 2] = c.b; bytes[i + 3] = 255
            }
        }
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let provider = try XCTUnwrap(CGDataProvider(data: Data(bytes) as CFData))
        let cg = try XCTUnwrap(CGImage(
            width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32,
            bytesPerRow: width * 4, space: colorSpace,
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
            provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent
        ))
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("ferro-wave3-dna-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tmp) }
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        let imgURL = tmp.appendingPathComponent("two-tone.png")
        let dest = try XCTUnwrap(CGImageDestinationCreateWithURL(imgURL as CFURL, "public.png" as CFString, 1, nil))
        CGImageDestinationAddImage(dest, cg, nil)
        XCTAssertTrue(CGImageDestinationFinalize(dest))

        let persistence = DiskPersistenceStore(rootURL: tmp.appendingPathComponent("store", isDirectory: true))
        let store = StudioStore.isolated(
            coreBridge: FerroCoreBridge(binaryURL: nil),
            secretStore: InMemorySecretStore(),
            auditLogger: AuditLogger(fileURL: tmp.appendingPathComponent("audit.jsonl")),
            persistence: persistence,
            harnessDiscovery: MockHarnessDiscovery(snapshot: HarnessDiscoverySnapshot()),
            assistantEngine: MockFailingAssistant(),
            githubService: LiveGitHubService(processRunner: EmptyProcessRunner(), searchRoots: []),
            processRunner: EmptyProcessRunner()
        )
        await store.bootstrap()
        store.createDesignSystemFromTemplate(name: "DNA Base")

        let dnaRes = await store.extractReferenceDNA(imageURL: imgURL, reference: nil)
        let report = try dnaRes.get()
        XCTAssertTrue(report.isDarkDominant)
        XCTAssertGreaterThanOrEqual(report.swatches.count, 2)
        // Dominant swatch recovers #0f172a (~75%) and secondary recovers #f97316 (~25%)
        let top = report.swatches[0]
        XCTAssertLessThan(ColorScience.deltaE(a: top.oklch, b: OklchColor(hex: "#0f172a")), 0.04)
        XCTAssertEqual(top.proportion, 0.75, accuracy: 0.08)
        XCTAssertTrue(report.swatches.contains(where: { ColorScience.deltaE(a: $0.oklch, b: OklchColor(hex: "#f97316")) < 0.05 }))
        XCTAssertFalse(report.proposal.effectiveActions.isEmpty)

        // Proposal appended to Assistant messages and is apply+undoable
        let msg = try XCTUnwrap(store.messages.last(where: { $0.proposal?.id == report.proposal.id }))
        let beforeAccent = store.activeDesignSystem?.resolvedColorHex(named: "color.accent", lightMode: false, fallback: "")
        store.applyProposal(msg.proposal!.id)
        XCTAssertTrue(store.messages.first(where: { $0.proposal?.id == report.proposal.id })?.proposal?.applied == true)
        store.undoProposal(msg.proposal!.id)
        XCTAssertEqual(store.activeDesignSystem?.resolvedColorHex(named: "color.accent", lightMode: false, fallback: ""), beforeAccent)
    }

    // MARK: - Wave 4A: Domain Craft Categories, DTCG 2025.10 & llms.txt

    func testIconographyAuditFlagsStrokeOffPaletteAndUnsafeMarkupAndLegacyDecode() throws {
        let spec = IconographySpec.defaults
        let goodSVG = """
        <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" width="24" height="24">
          <path d="M4 12h16" stroke="#f1f5f9" stroke-width="1.5" stroke-linecap="round" fill="none"/>
        </svg>
        """
        let cleanReport = IconographyConformanceService.auditSVG(goodSVG, spec: spec, allowedPaletteHexes: ["#f1f5f9", "#dc2626"])
        XCTAssertTrue(cleanReport.isPassing)
        XCTAssertTrue(cleanReport.issues.isEmpty)
        XCTAssertEqual(cleanReport.detectedStrokeWidth, 1.5)

        let badSVG = """
        <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 18 18" onclick="alert(1)">
          <script>alert(1)</script>
          <path d="M2 9h14" stroke="#12ab34" stroke-width="3.0" fill="none"/>
        </svg>
        """
        let badReport = IconographyConformanceService.auditSVG(badSVG, spec: spec, allowedPaletteHexes: ["#f1f5f9", "#dc2626"])
        XCTAssertFalse(badReport.isPassing)
        XCTAssertTrue(badReport.issues.contains(where: { $0.rule == "stroke_width" }))
        XCTAssertTrue(badReport.issues.contains(where: { $0.rule == "off_palette_color" }))
        XCTAssertTrue(badReport.issues.contains(where: { $0.rule == "unsafe_markup" }))
        XCTAssertTrue(badReport.issues.contains(where: { $0.rule == "grid_size" }))

        // Prompt conditioning includes active IconographySpec
        let ds = DesignSystemModel.ferroCoreDefault()
        let prompt = LiveHarnessAssetGenerator.buildInstruction(
            prompt: "gear icon",
            palette: .resolve(.ferro),
            currentAsset: nil,
            designSystem: ds,
            lightMode: false
        )
        XCTAssertTrue(prompt.contains("1.5px"))
        XCTAssertTrue(prompt.contains("stroke"))
    }

    func testMotionSpringSamplerConvergesAndReducedMotionDefaults() {
        let samples = MotionStudioService.sampleSpring(stiffness: 280, damping: 24, mass: 1.0, steps: 40)
        XCTAssertEqual(samples.count, 40)
        XCTAssertEqual(samples.first?.value ?? -1, 0.0, accuracy: 0.01)
        XCTAssertEqual(samples.last?.value ?? -1, 1.0, accuracy: 0.05)

        // Underdamped spring overshoots 1.0 briefly
        let bouncy = MotionStudioService.sampleSpring(stiffness: 400, damping: 12, mass: 1.0, steps: 40)
        XCTAssertGreaterThan(bouncy.map(\.value).max() ?? 0, 1.05)

        XCTAssertEqual(MotionStudioSpec.defaults.reducedMotion.strategy, "opacity-fade")
    }

    func testDataVizPaletteGenerationAndColorblindnessSimulation() {
        let viz = DataVizService.generatePalettes(brandHex: "#dc2626", isDark: true)
        XCTAssertEqual(viz.categoricalHexes.count, 8)
        XCTAssertEqual(viz.sequentialHexes.count, 5)
        XCTAssertEqual(viz.divergingHexes.count, 5)

        // Normal simulation is identity
        XCTAssertEqual(ColorScience.simulateColorblindness("#dc2626", mode: .normal), "#dc2626")

        // Red & green collapse closer under deuteranopia than normal vision
        let normalDist = ColorScience.deltaE(a: OklchColor(hex: "#dc2626"), b: OklchColor(hex: "#16a34a"))
        let deutRed = ColorScience.simulateColorblindness("#dc2626", mode: .deuteranopia)
        let deutGreen = ColorScience.simulateColorblindness("#16a34a", mode: .deuteranopia)
        let deutDist = ColorScience.deltaE(a: OklchColor(hex: deutRed), b: OklchColor(hex: deutGreen))
        XCTAssertLessThan(deutDist, normalDist)

        let minDE = DataVizService.minPairwiseDeltaE(hexes: viz.categoricalHexes, mode: .normal)
        XCTAssertGreaterThan(minDE, 0.05)
    }

    func testMicrocopyLinterAndScannerMicrocopyViolation() throws {
        let rules = MicrocopyRuleSpec.defaults
        let findings = MicrocopyLinter.lint(text: "Click here! Status: user__workspace_9f8a7b6c5d", rules: rules)
        XCTAssertTrue(findings.contains(where: { $0.rule == "vague_cta" }))
        XCTAssertTrue(findings.contains(where: { $0.rule == "exclamation_mark" }))
        XCTAssertTrue(findings.contains(where: { $0.rule == "machine_id" }))

        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("ferro-wave4a-microcopy-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tmp) }
        try FileManager.default.createDirectory(at: tmp.appendingPathComponent("Sources"), withIntermediateDirectories: true)
        let swift = """
        import SwiftUI
        struct Foo: View {
            var body: some View {
                VStack {
                    Button("Click here") {}
                    Text("Saved changes!")
                    Text("Ref 0123456789abcdef0123456789abcdef01234567")
                }
            }
        }
        """
        try Data(swift.utf8).write(to: tmp.appendingPathComponent("Sources/Foo.swift"))
        let report = DesignAdherenceScanner.scan(repoRoot: tmp, repoFullName: "org/foo", syncPath: "", designSystem: .ferroCoreDefault())
        let microcopyHits = report.violations.filter { $0.category == .microcopyViolation }
        XCTAssertGreaterThanOrEqual(microcopyHits.count, 3)
    }

    func testPagePatternScaffoldStackAwareAndPathContained() throws {
        XCTAssertEqual(PagePatternSpec.builtIns.count, 6)
        let ds = DesignSystemModel.ferroCoreDefault()
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("ferro-wave4a-patterns-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tmp) }
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)

        let pattern = PagePatternSpec.builtIns.first { $0.id == "master-detail-workbench" }!
        let swiftStack = DetectedRepoStack(platformTarget: "macos-swiftui", displayName: "SwiftUI", syncPath: "Sources/DesignTokens.swift", reason: "Package.swift")
        let preview = try PagePatternService.scaffold(pattern: pattern, designSystem: ds, repoRoot: tmp, detectedStack: swiftStack).get()
        XCTAssertTrue(preview.relativePath.hasSuffix(".swift"))
        XCTAssertTrue(preview.content.contains("import SwiftUI"))
        XCTAssertTrue(PathValidator.isContained(child: preview.targetURL, within: tmp))

        let tsxStack = DetectedRepoStack(platformTarget: "web-react", displayName: "Web", syncPath: "src/theme/tokens.css", reason: "package.json")
        let tsxPreview = try PagePatternService.scaffold(pattern: pattern, designSystem: ds, repoRoot: tmp, detectedStack: tsxStack).get()
        XCTAssertTrue(tsxPreview.relativePath.hasSuffix(".tsx"))
        XCTAssertTrue(tsxPreview.content.contains("var(--"))
    }

    @MainActor
    func testDTCG2025CompositeTokensAndLLMsTxtAgentContractsAndStoreUndo() async throws {
        let ds = DesignSystemModel.ferroCoreDefault()
        let dtcg2025 = ds.exportDTCG2025JSON()
        let parsed = try XCTUnwrap(try JSONSerialization.jsonObject(with: Data(dtcg2025.utf8)) as? [String: Any])
        XCTAssertNotNil(parsed["$schema"])
        let composites = try XCTUnwrap(parsed["composite"] as? [String: Any])
        XCTAssertNotNil(composites["shadow"])
        XCTAssertNotNil(composites["border"])
        XCTAssertNotNil(composites["typography"])
        XCTAssertNotNil(composites["transition"])

        let llms = DesignAgentContractGenerator.generateLLMsTxt(designSystem: ds, releaseVersion: "1.2.0", lockSha256: "abc123")
        XCTAssertTrue(llms.contains("Ferro Core"))
        XCTAssertTrue(llms.contains("1.2.0"))
        XCTAssertTrue(llms.contains("tokens.dtcg-2025.json"))

        let md = DesignAgentContractGenerator.generateDesignAgentMarkdown(designSystem: ds, releaseVersion: "1.2.0", lockSha256: "abc123")
        XCTAssertTrue(md.contains("Guardrails"))
        XCTAssertTrue(md.contains("Microcopy"))

        // Legacy DesignSystemModel JSON decodes Wave 4A fields with defaults
        let legacyJSON = """
        {"id":"old","name":"Old","version":"1.0.0","defaultTheme":"ferro","principles":[],"tokens":[],"typeScale":[],"components":[]}
        """
        let decoded = try JSONDecoder().decode(DesignSystemModel.self, from: Data(legacyJSON.utf8))
        XCTAssertEqual(decoded.iconography, IconographySpec.defaults)
        XCTAssertEqual(decoded.motionStudio, MotionStudioSpec.defaults)
        XCTAssertEqual(decoded.microcopyRules, MicrocopyRuleSpec.defaults)

        // StudioStore Wave 4A mutations + undo + release bundle contracts
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("ferro-wave4a-store-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tmp) }
        let persistence = DiskPersistenceStore(rootURL: tmp.appendingPathComponent("store", isDirectory: true))
        let store = StudioStore.isolated(
            coreBridge: FerroCoreBridge(binaryURL: nil),
            secretStore: InMemorySecretStore(),
            auditLogger: AuditLogger(fileURL: tmp.appendingPathComponent("audit.jsonl")),
            persistence: persistence,
            harnessDiscovery: MockHarnessDiscovery(snapshot: HarnessDiscoverySnapshot()),
            githubService: LiveGitHubService(processRunner: EmptyProcessRunner(), searchRoots: []),
            processRunner: EmptyProcessRunner()
        )
        await store.bootstrap()
        store.createDesignSystemFromTemplate(name: "Wave Four")

        var icon = IconographySpec.defaults
        icon.strokeWidthPx = 2.0
        store.updateIconography(icon)
        XCTAssertEqual(store.activeDesignSystem?.iconography.strokeWidthPx, 2.0)
        store.undo()
        XCTAssertEqual(store.activeDesignSystem?.iconography.strokeWidthPx, 1.5)

        var motion = MotionStudioSpec.defaults
        motion.reducedMotion.strategy = "instant"
        store.updateMotionSpec(motion)
        XCTAssertEqual(store.activeDesignSystem?.motionStudio.reducedMotion.strategy, "instant")

        store.regenerateDataVizPalettes()
        XCTAssertEqual(store.activeDesignSystem?.dataViz.categoricalHexes.count, 8)

        var mc = MicrocopyRuleSpec.defaults
        mc.forbidExclamationMarks = false
        store.updateMicrocopyRules(mc)
        XCTAssertEqual(store.activeDesignSystem?.microcopyRules.forbidExclamationMarks, false)
        XCTAssertTrue(store.lintMicrocopy("Saved!").isEmpty)

        // Release bundles llms.txt, DESIGN_AGENT.md, and tokens.dtcg-2025.json
        let rel = try await store.cutRelease(bump: .patch, syncRepos: false).get()
        let bundleURL = persistence.bundleDirectoryURL(for: store.activeDesignSystemID)
        XCTAssertTrue(FileManager.default.fileExists(atPath: bundleURL.appendingPathComponent("llms.txt").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: bundleURL.appendingPathComponent("DESIGN_AGENT.md").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: bundleURL.appendingPathComponent("tokens.dtcg-2025.json").path))
        XCTAssertEqual(rel.version, "1.0.1")

        // Pattern scaffold preview & write
        let repoDir = tmp.appendingPathComponent("web-repo", isDirectory: true)
        try FileManager.default.createDirectory(at: repoDir, withIntermediateDirectories: true)
        try Data("{}".utf8).write(to: repoDir.appendingPathComponent("package.json"))
        store.createProject(name: "P", designSystemId: store.activeDesignSystemID)
        store.projects[0].repos = [LinkedRepo(fullName: "org/web", platformTarget: "web-react", syncPath: "src/tokens.css", localPath: repoDir.path)]
        let patPreview = try store.previewPagePatternScaffold(patternId: "settings-form", repoFullName: "org/web").get()
        let writtenURL = try store.writePagePatternScaffold(patPreview, overwrite: true).get()
        XCTAssertTrue(FileManager.default.fileExists(atPath: writtenURL.path))
    }

    // MARK: - Wave 4B: Self-Building Adaptive Iterative Wizard Core

    @MainActor
    func testAdaptiveWizardIterativeSynthesisGoBackUndoAndNoPresetNames() async throws {
        let forbidden = ["Surgical Neutral", "Ember Ledger", "High-Contrast Signal", "Warm Editorial"]

        // ArtDirectionExplorerService must never emit hardcoded preset names
        let explored = await ArtDirectionExplorerService.explore(
            brief: "Dense telemetry console for maritime routing",
            baseSystem: .ferroCoreDefault(),
            assistantEngine: MockFailingAssistant()
        )
        XCTAssertEqual(explored.candidates.count, 3)
        for cand in explored.candidates {
            for bad in forbidden {
                XCTAssertFalse(cand.title.localizedCaseInsensitiveContains(bad), "Forbidden preset name '\(bad)' leaked into \(cand.title)")
            }
        }

        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("ferro-wave4b-wizard-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tmp) }
        let persistence = DiskPersistenceStore(rootURL: tmp.appendingPathComponent("store", isDirectory: true))
        let store = StudioStore.isolated(
            coreBridge: FerroCoreBridge(binaryURL: nil),
            secretStore: InMemorySecretStore(),
            auditLogger: AuditLogger(fileURL: tmp.appendingPathComponent("audit.jsonl")),
            persistence: persistence,
            harnessDiscovery: MockHarnessDiscovery(snapshot: HarnessDiscoverySnapshot()),
            assistantEngine: MockFailingAssistant(),
            githubService: LiveGitHubService(processRunner: EmptyProcessRunner(), searchRoots: []),
            processRunner: EmptyProcessRunner()
        )
        await store.bootstrap()
        store.createDesignSystemFromTemplate(name: "Adaptive Base")
        let originalAccent = store.activeDesignSystem?.resolvedColorHex(named: "color.accent", lightMode: false, fallback: "")

        // Start creativeDirection session
        let s0 = await store.startWizard(flow: .creativeDirection, goal: "Oceanic command workbench with high readability", domainTag: nil, initialDraft: nil)
        XCTAssertEqual(s0.currentStepIndex, 0)
        XCTAssertEqual(s0.steps.count, 1)
        guard case .visualOptions(_, _, _, let step0Opts) = s0.steps[0].blocks.first(where: { if case .visualOptions = $0 { return true }; return false }) else {
            return XCTFail("Expected visualOptions block on step 0")
        }
        XCTAssertGreaterThanOrEqual(step0Opts.count, 2)
        for opt in step0Opts {
            XCTAssertLessThanOrEqual(opt.metrics.count, 2)
            for bad in forbidden {
                XCTAssertFalse(opt.title.localizedCaseInsensitiveContains(bad), "Forbidden preset '\(bad)' in wizard option")
            }
        }

        // Branch A: pick option 0 -> advance -> check Step 1 reflects option 0
        let chosen0 = step0Opts[0]
        await store.advanceWizard(selection: WizardStepSelection(selectedOptionIds: [chosen0.id], controlOverrides: [:], freeformText: "sharper borders"))
        let s1A = try XCTUnwrap(store.activeWizardSession)
        XCTAssertEqual(s1A.currentStepIndex, 1)
        XCTAssertFalse(s1A.accumulatedDraft.summaryTrail.isEmpty)
        let accentAfterBranchA = s1A.accumulatedDraft.designSystem?.resolvedColorHex(named: "color.accent", lightMode: false, fallback: "")
        XCTAssertEqual(accentAfterBranchA, chosen0.stateDelta.brandHex.map { ColorScience.deriveThemeTwins(brandHex: $0).dark["color.accent"] ?? "" } ?? accentAfterBranchA)

        // Go back restores Step 0 draft non-destructively
        store.wizardGoBack()
        let backSession = try XCTUnwrap(store.activeWizardSession)
        XCTAssertEqual(backSession.currentStepIndex, 0)
        XCTAssertEqual(backSession.decisions.count, 0)

        // Branch B: pick option 1 -> Step 1 must differ measurably from Branch A
        let chosen1 = step0Opts[1]
        await store.advanceWizard(selection: WizardStepSelection(selectedOptionIds: [chosen1.id], controlOverrides: [:], freeformText: "airy spacing"))
        let s1B = try XCTUnwrap(store.activeWizardSession)
        XCTAssertNotEqual(
            s1B.accumulatedDraft.designSystem?.resolvedColorHex(named: "color.accent", lightMode: false, fallback: ""),
            accentAfterBranchA,
            "Different Step 0 choices must yield distinct Step 1 accumulated drafts"
        )
        XCTAssertNotEqual(s1B.steps[1].question, s1A.steps[1].question, "Step 1 must dynamically adapt to prior choice and steer")

        // Live control tweak mutates draft immediately
        store.updateWizardControl(key: "radiusPx", value: "0")
        XCTAssertEqual(store.activeWizardSession?.accumulatedDraft.controlValues["radiusPx"], "0")
        XCTAssertEqual(store.activeWizardSession?.accumulatedDraft.designSystem?.prefersSquareGeometry, true)

        // Advance to Step 2 (apply-ready) with freeform steer
        await store.advanceWizard(selection: WizardStepSelection(selectedOptionIds: [], controlOverrides: ["radiusPx": "0"], freeformText: "lock precision corners"))
        let s2 = try XCTUnwrap(store.activeWizardSession)
        XCTAssertEqual(s2.currentStepIndex, 2)
        XCTAssertTrue(s2.steps[2].canApply)

        // Apply commits atomically with undo snapshot & persists wizard-sessions.json
        store.applyActiveWizard()
        XCTAssertEqual(store.activeDesignSystem?.prefersSquareGeometry, true)
        XCTAssertFalse(persistence.loadWizardSessions().isEmpty)

        // Undo rolls back DesignSystem atomically
        store.undo()
        XCTAssertEqual(store.activeDesignSystem?.resolvedColorHex(named: "color.accent", lightMode: false, fallback: ""), originalAccent)
    }

    @MainActor
    func testAllTenWizardFlowsInitializeAdvancePersistAndSuggestAssetRefinements() async throws {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("ferro-wave4b-flows-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tmp) }
        let persistence = DiskPersistenceStore(rootURL: tmp.appendingPathComponent("store", isDirectory: true))
        let store = StudioStore.isolated(
            coreBridge: FerroCoreBridge(binaryURL: nil),
            secretStore: InMemorySecretStore(),
            auditLogger: AuditLogger(fileURL: tmp.appendingPathComponent("audit.jsonl")),
            persistence: persistence,
            harnessDiscovery: MockHarnessDiscovery(snapshot: HarnessDiscoverySnapshot()),
            assistantEngine: MockFailingAssistant(),
            githubService: LiveGitHubService(processRunner: EmptyProcessRunner(), searchRoots: []),
            processRunner: EmptyProcessRunner()
        )
        await store.bootstrap()
        store.createDesignSystemFromTemplate(name: "Flow Test")

        XCTAssertEqual(WizardFlowKind.allCases.count, 10)
        for flow in WizardFlowKind.allCases {
            let session = await store.startWizard(flow: flow, goal: "Goal for \(flow.rawValue)", domainTag: "iconography", initialDraft: nil)
            XCTAssertEqual(session.flow, flow)
            XCTAssertFalse(session.steps.isEmpty)
            // Freeform placeholders must obey <= 40 chars
            for block in session.steps[0].blocks {
                if case .freeformSteer(_, _, let placeholder) = block {
                    XCTAssertLessThanOrEqual(placeholder.count, 40, "Placeholder too long in \(flow.rawValue): '\(placeholder)'")
                }
            }
            let prop = AdaptiveWizardEngine.buildProposal(from: session)
            XCTAssertFalse(prop.title.isEmpty)
            await store.advanceWizard(selection: WizardStepSelection(selectedOptionIds: [], controlOverrides: [:], freeformText: "tighten"))
            XCTAssertEqual(store.activeWizardSession?.currentStepIndex, 1)
        }

        let persisted = persistence.loadWizardSessions()
        XCTAssertEqual(persisted.count, 10)

        // Asset Forge contextual next-step refinements
        let asset = ForgeAsset(
            id: "gear-icon",
            prompt: "minimal gear icon",
            title: "Settings Gear",
            summary: "Simple 24px gear icon",
            providerLabel: "Test",
            kind: .visual2d,
            svgOrHtml: "<svg viewBox=\"0 0 24 24\"><circle cx=\"12\" cy=\"12\" r=\"6\" stroke-width=\"2\"/></svg>"
        )
        store.currentForgeAsset = asset
        await store.refreshAssetForgeRefinements()
        XCTAssertGreaterThanOrEqual(store.assetForgeRefinements.count, 2)
        XCTAssertLessThanOrEqual(store.assetForgeRefinements.count, 3)

        // Regression: whole-word questions/previews (zero mid-word slicing) and clean fallback summary copy
        let copySession = await store.startWizard(flow: .creativeDirection, goal: "Explore an evolved visual direction for Ferro Core", domainTag: nil, initialDraft: nil)
        XCTAssertTrue(copySession.steps[0].question.contains("Ferro Core"), "Question must not slice 'Ferro Core' mid-word: \(copySession.steps[0].question)")
        if case .visualOptions(_, _, _, let opts) = copySession.steps[0].blocks.first(where: { if case .visualOptions = $0 { return true }; return false }) {
            for opt in opts {
                XCTAssertFalse(opt.previewText?.contains("visua") == true, "Option previewText sliced mid-word: \(opt.previewText ?? "")")
            }
        }
        await store.advanceWizard(selection: WizardStepSelection(selectedOptionIds: [], controlOverrides: [:], freeformText: ""))
        XCTAssertFalse(store.activeWizardSession?.steps[1].question.contains("Kept defaults") == true)
        XCTAssertFalse(store.activeWizardSession?.accumulatedDraft.summaryTrail.contains("Kept defaults") == true)
    }

    // MARK: - Wave 4C: 100% Assistant <-> CLI <-> MCP Parity & Live Hot-Reload

    func testCompleteAssistantCliAndMcpParityContract() {
        let allIDs = Set(StudioCapabilityID.allCases)
        let descriptors = StudioCapabilityCatalog.allDescriptors
        let descriptorIDs = Set(descriptors.map(\.id))

        XCTAssertEqual(descriptorIDs, allIDs, "Every StudioCapabilityID must have a descriptor in StudioCapabilityCatalog")
        XCTAssertEqual(descriptors.count, allIDs.count, "Duplicate descriptor detected")

        // Verify unique MCP tool names and valid CLI verbs
        let mcpNames = Set(descriptors.map(\.mcpToolName))
        XCTAssertEqual(mcpNames.count, descriptors.count, "Every capability must have a unique MCP tool name")
        for d in descriptors {
            XCTAssertFalse(d.cliVerb.isEmpty, "Missing CLI verb for \(d.id.rawValue)")
            XCTAssertFalse(d.mcpToolName.isEmpty, "Missing MCP tool name for \(d.id.rawValue)")
            XCTAssertFalse(d.summary.isEmpty, "Missing summary for \(d.id.rawValue)")
        }

        // Verify every ProposalAction maps cleanly via exhaustive switch (zero default:)
        let sampleActions: [ProposalAction] = [
            .setPalette(.obsidian),
            .updateToken(name: "color.accent", darkValue: "#38bdf8", lightValue: "#0284c7"),
            .upsertComponent(ComponentSpec(name: "Chip", tierLabel: "atom", states: ["default"], collapsePx: 200, roleContract: "status")),
            .triggerAssetForge(prompt: "logo"),
            .runAdherenceScan(repoFullName: nil),
            .stageRepoPatch(repoFullName: "org/repo", relativePath: "src/tokens.css", summary: "Sync", patchContent: ""),
            .linkRecommendedRepos(fullNames: ["org/repo"])
        ]
        for action in sampleActions {
            XCTAssertNotNil(StudioCapabilityCatalog.descriptor(for: action.capabilityID))
        }
    }

    func testExportBundleWebCssProducesCompleteDarkAndLightTokens() throws {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("ferro-wave4c-webcss-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tmp) }
        let store = DiskPersistenceStore(rootURL: tmp)
        let ds = DesignSystemModel.ferroCoreDefault()
        _ = try store.saveDesignSystem(ds)

        let res = StudioCommandExecutor.execute(
            capabilityID: .exportBundle,
            arguments: ["system": ds.id, "target": "web-css", "data_dir": tmp.path],
            bridge: FerroCoreBridge(binaryURL: nil),
            allowStorage: false,
            allowConnector: false,
            allowLocal3d: false
        )
        XCTAssertFalse(res.isError, "web-css export failed: \(res.json)")
        XCTAssertTrue(res.json.contains("html[data-theme=\\\"dark\\\"]") || res.json.contains("html[data-theme=\"dark\"]"))
        XCTAssertTrue(res.json.contains("html[data-theme=\\\"light\\\"]") || res.json.contains("html[data-theme=\"light\"]"))
        XCTAssertTrue(res.json.contains("--color-accent"))
        XCTAssertTrue(res.json.contains("--font-"))
        XCTAssertTrue(res.json.contains("--radius-"))
        XCTAssertTrue(res.json.contains("--space-"))
        XCTAssertFalse(res.json.contains("{color.accent}"), "Raw DTCG alias leaked into web-css export")
    }

    @MainActor
    func testExternalCliAndMcpMutationLiveReloadsRunningStudioStore() async throws {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("ferro-wave4c-hotreload-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tmp) }
        let dataDir = tmp.appendingPathComponent("store", isDirectory: true)
        let persistence = DiskPersistenceStore(rootURL: dataDir)
        let store = StudioStore.isolated(
            coreBridge: FerroCoreBridge(binaryURL: nil),
            secretStore: InMemorySecretStore(),
            auditLogger: AuditLogger(fileURL: dataDir.appendingPathComponent("audit.jsonl")),
            persistence: persistence,
            harnessDiscovery: MockHarnessDiscovery(snapshot: HarnessDiscoverySnapshot()),
            assistantEngine: MockFailingAssistant(),
            githubService: LiveGitHubService(processRunner: EmptyProcessRunner(), searchRoots: []),
            processRunner: EmptyProcessRunner()
        )
        await store.bootstrap()
        store.createDesignSystemFromTemplate(name: "Primary DS")
        let primaryID = store.activeDesignSystemID
        store.startWorkspaceWatcher()
        defer { store.stopWorkspaceWatcher() }

        // External MCP/CLI mutations against disk store
        let bridge = FerroCoreBridge(binaryURL: nil)
        let paletteRes = StudioCommandExecutor.execute(
            capabilityID: .studioSetPalette,
            arguments: ["palette": "obsidian", "data_dir": dataDir.path],
            bridge: bridge, allowStorage: false, allowConnector: false, allowLocal3d: false
        )
        XCTAssertFalse(paletteRes.isError)

        let tokenRes = StudioCommandExecutor.execute(
            capabilityID: .dsUpdateToken,
            arguments: ["system": primaryID, "name": "color.accent", "dark_value": "#22d3ee", "data_dir": dataDir.path],
            bridge: bridge, allowStorage: false, allowConnector: false, allowLocal3d: false
        )
        XCTAssertFalse(tokenRes.isError)

        let patchRes = StudioCommandExecutor.execute(
            capabilityID: .repoStagePatch,
            arguments: ["repo": "org/app", "relative_path": "src/tokens.css", "summary": "Sync tokens", "patch_content": ":root{}", "data_dir": dataDir.path],
            bridge: bridge, allowStorage: false, allowConnector: false, allowLocal3d: false
        )
        XCTAssertFalse(patchRes.isError)

        let createRes = StudioCommandExecutor.execute(
            capabilityID: .dsCreate,
            arguments: ["name": "Dogfood DS", "select": "true", "data_dir": dataDir.path],
            bridge: bridge, allowStorage: false, allowConnector: false, allowLocal3d: false
        )
        XCTAssertFalse(createRes.isError)

        // Wait up to 2s for DispatchSource hot-reload
        let deadline = Date().addingTimeInterval(2.5)
        while Date() < deadline {
            if store.paletteID == .obsidian
                && store.activeDesignSystemID == "dogfood-ds"
                && store.designSystems.first(where: { $0.id == primaryID })?.resolvedColorHex(named: "color.accent", lightMode: false, fallback: "") == "#22d3ee"
                && !store.stagedRepoPatches.isEmpty {
                break
            }
            try await Task.sleep(nanoseconds: 50_000_000)
        }

        XCTAssertEqual(store.paletteID, .obsidian)
        XCTAssertEqual(store.activeDesignSystemID, "dogfood-ds")
        XCTAssertEqual(store.designSystems.first(where: { $0.id == primaryID })?.resolvedColorHex(named: "color.accent", lightMode: false, fallback: ""), "#22d3ee")
        XCTAssertEqual(store.stagedRepoPatches.count, 1)
        XCTAssertNotNil(store.lastLiveSyncNotice)
    }

    @MainActor
    func testWizardSessionDrivenViaMcpLiveSyncsToStudio() async throws {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("ferro-wave4c-wizmcp-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tmp) }
        let dataDir = tmp.appendingPathComponent("store", isDirectory: true)
        let persistence = DiskPersistenceStore(rootURL: dataDir)
        let store = StudioStore.isolated(
            coreBridge: FerroCoreBridge(binaryURL: nil),
            secretStore: InMemorySecretStore(),
            auditLogger: AuditLogger(fileURL: dataDir.appendingPathComponent("audit.jsonl")),
            persistence: persistence,
            harnessDiscovery: MockHarnessDiscovery(snapshot: HarnessDiscoverySnapshot()),
            assistantEngine: MockFailingAssistant(),
            githubService: LiveGitHubService(processRunner: EmptyProcessRunner(), searchRoots: []),
            processRunner: EmptyProcessRunner()
        )
        await store.bootstrap()
        store.createDesignSystemFromTemplate(name: "Wizard Target")
        store.startWorkspaceWatcher()
        defer { store.stopWorkspaceWatcher() }

        let bridge = FerroCoreBridge(binaryURL: nil)
        let startRes = await externalToolCall(.wizardStart, ["flow": "creativeDirection", "goal": "Calm oceanic studio"], root: dataDir)
        XCTAssertFalse(startRes.isError)
        let startJSON = try XCTUnwrap(try JSONSerialization.jsonObject(with: Data(startRes.json.utf8)) as? [String: Any])
        let sessionID = try XCTUnwrap(startJSON["session_id"] as? String)

        let stepRes = await externalToolCall(.wizardStep, ["session_id": sessionID, "freeform_text": "sharp square corners"], root: dataDir)
        XCTAssertFalse(stepRes.isError)

        let applyRes = await externalToolCall(.wizardApply, ["session_id": sessionID], root: dataDir)
        XCTAssertFalse(applyRes.isError)

        let deadline = Date().addingTimeInterval(2.5)
        while Date() < deadline {
            if store.wizardSessions.contains(where: { $0.id == sessionID && $0.applied })
                && store.activeDesignSystem?.prefersSquareGeometry == true {
                break
            }
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        XCTAssertTrue(store.wizardSessions.contains(where: { $0.id == sessionID && $0.applied }))
        XCTAssertEqual(store.activeDesignSystem?.prefersSquareGeometry, true)
    }

    @MainActor
    func testWorkspaceFileWatcherRepoEditSurfacesNonIntrusiveDriftFixProposal() async throws {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("ferro-wave4c-driftprop-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tmp) }
        let dataDir = tmp.appendingPathComponent("store", isDirectory: true)
        let repoDir = tmp.appendingPathComponent("repo", isDirectory: true)
        try FileManager.default.createDirectory(at: repoDir.appendingPathComponent("src"), withIntermediateDirectories: true)
        try Data("/* clean */\n".utf8).write(to: repoDir.appendingPathComponent("src/app.tsx"))

        let persistence = DiskPersistenceStore(rootURL: dataDir)
        let store = StudioStore.isolated(
            coreBridge: FerroCoreBridge(binaryURL: nil),
            secretStore: InMemorySecretStore(),
            auditLogger: AuditLogger(fileURL: dataDir.appendingPathComponent("audit.jsonl")),
            persistence: persistence,
            harnessDiscovery: MockHarnessDiscovery(snapshot: HarnessDiscoverySnapshot()),
            assistantEngine: MockFailingAssistant(),
            githubService: LiveGitHubService(processRunner: EmptyProcessRunner(), searchRoots: []),
            processRunner: EmptyProcessRunner()
        )
        await store.bootstrap()
        store.createDesignSystemFromTemplate(name: "Watcher DS")
        store.createProject(name: "WatchProj", designSystemId: store.activeDesignSystemID)
        store.projects[0].repos = [LinkedRepo(fullName: "org/watched", platformTarget: "web-react", syncPath: "src/tokens.css", localPath: repoDir.path)]
        try persistence.saveProjects(store.projects)
        store.startWorkspaceWatcher()
        defer { store.stopWorkspaceWatcher() }

        // Simulate external repo edit (atomic save, matching editors/tools) introducing hardcoded hex + vague microcopy
        try Data("export function Foo() { return <button style={{color: '#12ab34'}}>Click here!</button>; }\n".utf8)
            .write(to: repoDir.appendingPathComponent("src/app.tsx"), options: .atomic)

        let deadline = Date().addingTimeInterval(2.5)
        while Date() < deadline {
            if store.messages.contains(where: { ($0.proposal?.title ?? "").lowercased().contains("drift") }) {
                break
            }
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        XCTAssertTrue(store.messages.contains(where: { ($0.proposal?.title ?? "").lowercased().contains("drift") }), "Expected non-intrusive drift fix proposal card")
        XCTAssertGreaterThan(store.healAllProjectDrift().count, 0)
    }

    // MARK: - MCP Dogfooding Regression Fixes

    @MainActor
    func testDogfoodFixesDsGetLiveBundleLockHashWebCssAndMaskScanner() async throws {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("ferro-dogfood-fixes-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tmp) }
        let dataDir = tmp.appendingPathComponent("data", isDirectory: true)
        let repoDir = tmp.appendingPathComponent("ferro-website", isDirectory: true)
        try FileManager.default.createDirectory(at: repoDir.appendingPathComponent("src"), withIntermediateDirectories: true)
        try Data("{}".utf8).write(to: repoDir.appendingPathComponent("package.json"))

        let store = DiskPersistenceStore(rootURL: dataDir)
        var ds = DesignSystemModel.ferroCoreDefault()
        ds.id = "ferro-web"
        ds.name = "Ferro Web"
        ds.fontFamilies = ["display": "Space Grotesk", "sans": "System UI", "mono": "IBM Plex Mono"]
        ds.lightTokenOverrides = [:] // dark-only system without light overrides
        _ = try store.saveDesignSystem(ds)

        let bridge = FerroCoreBridge(binaryURL: nil)

        // 1. ds_get returns live persisted ferro-web bundle (not ferro-designer-core fallback)
        let dsGetRes = await externalToolCall(.dsGet, ["system": "ferro-web"], root: dataDir)
        XCTAssertFalse(dsGetRes.isError)
        let dsJSON = try XCTUnwrap(try JSONSerialization.jsonObject(with: Data(dsGetRes.json.utf8)) as? [String: Any])
        XCTAssertEqual(dsJSON["id"] as? String, "ferro-web")
        XCTAssertEqual(dsJSON["name"] as? String, "Ferro Web")
        XCTAssertEqual(dsJSON["tokens_count"] as? Int, ds.tokens.count)
        XCTAssertEqual(dsJSON["components_count"] as? Int, ds.components.count)
        let lock1 = try XCTUnwrap(dsJSON["lock_sha256"] as? String)

        // Upserting a component changes lock_sha256 deterministically
        let upRes = await externalToolCall(.dsUpsertComponent, ["system": "ferro-web", "name": "PricingCard", "tier": "molecule", "role": "region"], root: dataDir)
        XCTAssertFalse(upRes.isError)
        let upJSON = try XCTUnwrap(try JSONSerialization.jsonObject(with: Data(upRes.json.utf8)) as? [String: Any])
        let lock2 = try XCTUnwrap(upJSON["lock_sha256"] as? String)
        XCTAssertNotEqual(lock1, lock2, "lock_sha256 must change when components change")

        // 2. project_link_repos accepts JSON array string AND local_path auto-detecting syncPath
        _ = StudioCommandExecutor.execute(
            capabilityID: .projectCreate,
            arguments: ["name": "Site", "system": "ferro-web", "data_dir": dataDir.path],
            bridge: bridge, allowStorage: false, allowConnector: false, allowLocal3d: false
        )
        let linkRes = StudioCommandExecutor.execute(
            capabilityID: .projectLinkRepos,
            arguments: ["project": "site", "repos": #"["Helms-AI/ferro-website"]"#, "local_path": repoDir.path, "data_dir": dataDir.path],
            bridge: bridge, allowStorage: false, allowConnector: false, allowLocal3d: false
        )
        XCTAssertFalse(linkRes.isError)
        let loadedProj = try XCTUnwrap(store.loadProjects().first(where: { $0.id == "site" }))
        let linked = try XCTUnwrap(loadedProj.repos.first)
        XCTAssertEqual(linked.fullName, "Helms-AI/ferro-website")
        XCTAssertEqual(linked.localPath, repoDir.path)
        XCTAssertEqual(linked.syncStatus, "Cloned")

        // 3. web-css formats font stacks & mirrors canvas/surface/elevated onto elevation vars coherently
        let cssRes = StudioCommandExecutor.execute(
            capabilityID: .exportBundle,
            arguments: ["system": "ferro-web", "target": "web-css", "data_dir": dataDir.path],
            bridge: bridge, allowStorage: false, allowConnector: false, allowLocal3d: false
        )
        XCTAssertFalse(cssRes.isError)
        let cssJSON = try XCTUnwrap(try JSONSerialization.jsonObject(with: Data(cssRes.json.utf8)) as? [String: Any])
        let css = try XCTUnwrap(cssJSON["content"] as? String)
        XCTAssertTrue(css.contains(#"--font-display: "Space Grotesk", sans-serif;"#), "Expected quoted display font stack in:\n\(css)")
        XCTAssertTrue(css.contains(#"--font-sans: -apple-system, BlinkMacSystemFont, "Segoe UI", sans-serif;"#), "Expected System UI stack")
        XCTAssertTrue(css.contains(#"--font-mono: "IBM Plex Mono", ui-monospace, SFMono-Regular, Menlo, monospace;"#), "Expected monospace fallback stack")
        // Dark-only bundle without lightTokenOverrides must not emit mismatched Light #f8fafc elevation
        let lightSplit = css.components(separatedBy: #"html[data-theme="light"]"#)
        XCTAssertEqual(lightSplit.count, 2)
        XCTAssertTrue(lightSplit[1].contains("--elevation-0-bg: #0b0d12;"), "Light elevation-0 must mirror resolved color.canvas")

        // 4. DesignAdherenceScanner skips hex literals inside CSS mask-image / -webkit-mask-image
        let maskCSS = """
        .glyph {
          mask-image: linear-gradient(#000, #fff);
          -webkit-mask-image: radial-gradient(circle, #000000 0%, #123456 100%);
          color: #abcdef;
        }
        """
        try Data(maskCSS.utf8).write(to: repoDir.appendingPathComponent("src/mask.css"))
        let report = DesignAdherenceScanner.scan(repoRoot: repoDir, repoFullName: "org/mask", syncPath: "", designSystem: ds)
        let colorHits = report.violations.filter { $0.category == .hardcodedColor }
        XCTAssertFalse(colorHits.contains(where: { $0.foundValue.lowercased() == "#000" || $0.foundValue.lowercased() == "#fff" || $0.foundValue.lowercased() == "#000000" || $0.foundValue.lowercased() == "#123456" }))
        XCTAssertTrue(colorHits.contains(where: { $0.foundValue.lowercased() == "#abcdef" }))
    }

    // MARK: - PR #36: Legacy Lock Compatibility, Strict --system & Font Token Propagation

    func testLoadBundleAcceptsLegacyTokensOnlyLockSha256AndUpgradesOnSave() throws {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("ferro-legacy-lock-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tmp) }
        var ds = DesignSystemModel.ferroCoreDefault()
        ds.id = "legacy-bundle"
        ds.name = "Legacy Bundle"
        let fullLock = try ds.saveBundle(to: tmp)
        let legacyLock = ds.computeLegacyTokensOnlyLockSha256()
        XCTAssertNotEqual(fullLock, legacyLock, "Full lock must cover more than legacy tokens-only lock")

        // Simulate pre-PR #35 bundle written with legacy tokens-only lock.sha256
        let lockURL = tmp.appendingPathComponent("receipts/lock.sha256")
        try Data("\(legacyLock)  design-system.json\n".utf8).write(to: lockURL, options: .atomic)

        // loadBundle must accept legacy lock without throwing
        let loaded = try DesignSystemModel.loadBundle(from: tmp, verifyLock: true)
        XCTAssertEqual(loaded.id, "legacy-bundle")
        XCTAssertEqual(loaded.name, "Legacy Bundle")

        // Truly tampered lock must still throw lockMismatch
        try Data("deadbeefdeadbeefdeadbeefdeadbeef  design-system.json\n".utf8).write(to: lockURL, options: .atomic)
        XCTAssertThrowsError(try DesignSystemModel.loadBundle(from: tmp, verifyLock: true))

        // Re-saving upgrades lock.sha256 to canonical full lock
        let upgraded = try loaded.saveBundle(to: tmp)
        XCTAssertEqual(upgraded, fullLock)
        let lockText = try String(contentsOf: lockURL, encoding: .utf8)
        XCTAssertTrue(lockText.hasPrefix(fullLock))
    }

    func testStudioCommandExecutorRejectsUnknownExplicitSystemWithoutMutatingFallback() throws {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("ferro-strict-ds-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tmp) }
        let store = DiskPersistenceStore(rootURL: tmp)
        var ds = DesignSystemModel.ferroCoreDefault()
        ds.id = "ferro-web"
        ds.name = "Ferro Web"
        ds.version = "1.0.0"
        _ = try store.saveDesignSystem(ds)

        let bridge = FerroCoreBridge(binaryURL: nil)
        let caps: [(StudioCapabilityID, [String: String])] = [
            (.releaseCut, ["system": "missing-ds", "bump": "patch", "data_dir": tmp.path]),
            (.exportBundle, ["system": "missing-ds", "target": "web-css", "data_dir": tmp.path]),
            (.dsUpdateToken, ["system": "missing-ds", "name": "color.accent", "dark_value": "#ff0000", "data_dir": tmp.path]),
            (.dsUpsertComponent, ["system": "missing-ds", "name": "GhostCard", "data_dir": tmp.path]),
            (.dsSelect, ["system": "missing-ds", "data_dir": tmp.path]),
            (.designGuardrails, ["system": "missing-ds", "data_dir": tmp.path]),
            (.dsAssets, ["system": "missing-ds", "data_dir": tmp.path]),
            (.widgetCatalogExport, ["system": "missing-ds", "data_dir": tmp.path]),
            (.dsGet, ["system": "missing-ds", "data_dir": tmp.path])
        ]
        for (cap, args) in caps {
            let res = StudioCommandExecutor.execute(
                capabilityID: cap,
                arguments: args,
                bridge: bridge, allowStorage: false, allowConnector: false, allowLocal3d: false
            )
            XCTAssertTrue(res.isError, "Expected error for unknown explicit --system on \(cap.rawValue), got: \(res.json)")
            XCTAssertTrue(res.json.contains("design system not found: missing-ds"), "Unexpected error on \(cap.rawValue): \(res.json)")
        }

        // ferro-web must remain completely untouched
        let reloaded = try XCTUnwrap(store.loadDesignSystems().first(where: { $0.id == "ferro-web" }))
        XCTAssertEqual(reloaded.version, "1.0.0")
        XCTAssertFalse(reloaded.components.contains(where: { $0.name == "GhostCard" }))
    }

    func testDsUpdateTokenFontFamiliesPropagatesToWebCssExport() throws {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("ferro-font-prop-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tmp) }
        let store = DiskPersistenceStore(rootURL: tmp)
        var ds = DesignSystemModel.ferroCoreDefault()
        ds.id = "ferro-web"
        ds.name = "Ferro Web"
        _ = try store.saveDesignSystem(ds)

        let bridge = FerroCoreBridge(binaryURL: nil)
        XCTAssertFalse(StudioCommandExecutor.execute(capabilityID: .dsUpdateToken, arguments: ["system": "ferro-web", "name": "font.display", "dark_value": "Space Grotesk", "data_dir": tmp.path], bridge: bridge, allowStorage: false, allowConnector: false, allowLocal3d: false).isError)
        XCTAssertFalse(StudioCommandExecutor.execute(capabilityID: .dsUpdateToken, arguments: ["system": "ferro-web", "name": "font.sans", "dark_value": "Geist", "data_dir": tmp.path], bridge: bridge, allowStorage: false, allowConnector: false, allowLocal3d: false).isError)
        XCTAssertFalse(StudioCommandExecutor.execute(capabilityID: .dsUpdateToken, arguments: ["system": "ferro-web", "name": "font.mono", "dark_value": "Geist Mono", "data_dir": tmp.path], bridge: bridge, allowStorage: false, allowConnector: false, allowLocal3d: false).isError)

        let reloaded = try XCTUnwrap(store.loadDesignSystems().first(where: { $0.id == "ferro-web" }))
        XCTAssertEqual(reloaded.fontFamilies["display"], "Space Grotesk")
        XCTAssertEqual(reloaded.fontFamilies["sans"], "Geist")
        XCTAssertEqual(reloaded.fontFamilies["mono"], "Geist Mono")

        let cssRes = StudioCommandExecutor.execute(capabilityID: .exportBundle, arguments: ["system": "ferro-web", "target": "web-css", "data_dir": tmp.path], bridge: bridge, allowStorage: false, allowConnector: false, allowLocal3d: false)
        XCTAssertFalse(cssRes.isError)
        let parsed = try XCTUnwrap(try JSONSerialization.jsonObject(with: Data(cssRes.json.utf8)) as? [String: Any])
        let css = try XCTUnwrap(parsed["content"] as? String)
        XCTAssertTrue(css.contains(#"--font-display: "Space Grotesk", sans-serif;"#), "Missing display font stack in:\n\(css)")
        XCTAssertTrue(css.contains(#"--font-sans: Geist, -apple-system, BlinkMacSystemFont, "Segoe UI", sans-serif;"#), "Missing sans font stack in:\n\(css)")
        XCTAssertTrue(css.contains(#"--font-mono: "Geist Mono", ui-monospace, SFMono-Regular, Menlo, monospace;"#), "Missing mono font stack in:\n\(css)")
    }

    // MARK: - PR #37: 0-Drift web-css Adherence Parity & Clean ds_create Template Prose

    func testWebCssExportScoresZeroDriftInAdherenceScannerAndDsCreateReplacesTemplateName() throws {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("ferro-pr37-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tmp) }
        let dataDir = tmp.appendingPathComponent("data", isDirectory: true)
        let repoDir = tmp.appendingPathComponent("site", isDirectory: true)
        try FileManager.default.createDirectory(at: repoDir.appendingPathComponent("src/theme"), withIntermediateDirectories: true)

        let bridge = FerroCoreBridge(binaryURL: nil)
        let createRes = StudioCommandExecutor.execute(
            capabilityID: .dsCreate,
            arguments: ["name": "Ferro Web", "select": "true", "data_dir": dataDir.path],
            bridge: bridge, allowStorage: false, allowConnector: false, allowLocal3d: false
        )
        XCTAssertFalse(createRes.isError)
        let store = DiskPersistenceStore(rootURL: dataDir)
        let ds = try XCTUnwrap(store.loadDesignSystems().first(where: { $0.id == "ferro-web" }))

        // Template prose must not leak "Ferro Core"
        XCTAssertFalse(ds.overview.contains("Ferro Core"), "overview leaked 'Ferro Core': \(ds.overview)")
        XCTAssertFalse(ds.tagline.contains("Ferro Core"), "tagline leaked 'Ferro Core': \(ds.tagline)")
        XCTAssertTrue(ds.overview.contains("Ferro Web"))

        // Export web-css verbatim into src/theme/tokens.css
        let webCSS = ds.exportTarget("web-css")
        XCTAssertTrue(webCSS.contains(#"html[data-theme="dark"]"#))
        XCTAssertTrue(webCSS.contains(#"html[data-theme="light"]"#))
        try Data(webCSS.utf8).write(to: repoDir.appendingPathComponent("src/theme/tokens.css"))

        // Adherence scan with expected web-react must accept web-css output with 0 violations
        let expected = ds.expectedTokenFileContent(platformTarget: "web-react", syncPath: "src/theme/tokens.css")
        let report = DesignAdherenceScanner.scan(
            repoRoot: repoDir,
            repoFullName: "org/site",
            syncPath: "src/theme/tokens.css",
            designSystem: ds,
            expectedSyncedContent: expected
        )
        XCTAssertEqual(report.violationCount, 0, "Expected 0 drift violations for verbatim web-css export, got: \(report.violations)")
    }

    func testMcpTrafficNarratorBurstGroupingAndReadOnlyPauseGuard() throws {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("ferro-mcp-stream-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tmp) }
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)

        let bridge = FerroCoreBridge(binaryURL: nil)
        let store = DiskPersistenceStore(rootURL: tmp)
        _ = try store.saveDesignSystem(DesignSystemModel.ferroCoreDefault())

        // Fire 3 consecutive token updates from Antigravity -> should group into 1 burst cluster
        for (name, hex) in [("color.accent", "#dc2626"), ("color.canvas", "#0d1016"), ("color.surface", "#131822")] {
            let res = StudioCommandExecutor.execute(
                capabilityID: .dsUpdateToken,
                arguments: ["data_dir": tmp.path, "system": "ferro-core", "name": name, "dark_value": hex],
                bridge: bridge, allowStorage: false, allowConnector: false, allowLocal3d: false,
                source: "mcp", clientName: "antigravity-agent"
            )
            XCTAssertFalse(res.isError)
        }

        let trafficStore = McpTrafficStore(fileURL: tmp.appendingPathComponent("mcp-events.jsonl"))
        let loaded = trafficStore.loadRecent(limit: 20)
        XCTAssertEqual(loaded.count, 3)
        XCTAssertEqual(loaded.first?.clientName, "Antigravity")
        let clusters = McpTrafficCluster.groupBursts(loaded, windowSeconds: 5.0)
        XCTAssertEqual(clusters.count, 1)
        XCTAssertTrue(clusters[0].isBurst)
        XCTAssertEqual(clusters[0].summary, "Updated 3 tokens in ferro-core.")
        XCTAssertNotNil(clusters[0].jumpTarget)

        // Secret redaction check
        trafficStore.append(McpTrafficEvent(
            toolName: "ds_get", source: "mcp", clientName: "claude",
            narration: "Token Bearer sk-test-secret-12345", mutatesDisk: false,
            outcome: .ok, durationMs: 4,
            rawArgsJSON: #"{"token":"sk-test-secret-12345"}"#, rawResultPreview: "{}"
        ))
        let latest = try XCTUnwrap(trafficStore.loadRecent(limit: 1).last)
        XCTAssertFalse(latest.rawArgsJSON.contains("sk-test-secret-12345"))
        XCTAssertFalse(latest.narration.contains("sk-test-secret-12345"))

        // Read-only pause guard blocks mutating MCP calls and records .blockedReadOnly event
        var settings = store.loadSettings()
        settings.policy.pauseExternalMcpWrites = true
        try store.saveSettings(settings)
        let blocked = StudioCommandExecutor.execute(
            capabilityID: .dsUpdateToken,
            arguments: ["data_dir": tmp.path, "system": "ferro-core", "name": "color.accent", "dark_value": "#0000ff"],
            bridge: bridge, allowStorage: false, allowConnector: false, allowLocal3d: false,
            source: "mcp", clientName: "claude"
        )
        XCTAssertTrue(blocked.isError)
        XCTAssertTrue(blocked.json.contains("\"policy_denied\":true"))
        let afterBlock = try XCTUnwrap(trafficStore.loadRecent(limit: 1).last)
        XCTAssertEqual(afterBlock.outcome, .blockedReadOnly)
        XCTAssertEqual(afterBlock.clientName, "Claude Code")
        XCTAssertTrue(afterBlock.narration.contains("Paused"))

        // Reading mcp_events returns structured events without self-logging spam
        let eventsRes = StudioCommandExecutor.execute(
            capabilityID: .mcpEvents,
            arguments: ["data_dir": tmp.path, "limit": "10"],
            bridge: bridge, allowStorage: false, allowConnector: false, allowLocal3d: false,
            source: "mcp", clientName: "antigravity"
        )
        XCTAssertFalse(eventsRes.isError)
        XCTAssertEqual(trafficStore.loadRecent(limit: 20).count, 5)
    }

    @MainActor
    func testMcpEventsStreamLiveReloadsIntoStudioStoreAndRespectsJumpTarget() async throws {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("ferro-mcp-live-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tmp) }
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)

        let persistence = DiskPersistenceStore(rootURL: tmp)
        let auditLogger = AuditLogger(fileURL: tmp.appendingPathComponent("audit.jsonl"))
        let store = StudioStore.isolated(
            coreBridge: FerroCoreBridge(binaryURL: nil),
            secretStore: InMemorySecretStore(),
            auditLogger: auditLogger,
            persistence: persistence,
            harnessDiscovery: MockHarnessDiscovery(snapshot: HarnessDiscoverySnapshot()),
            githubService: LiveGitHubService(processRunner: EmptyProcessRunner(), searchRoots: []),
            processRunner: EmptyProcessRunner()
        )
        await store.bootstrap()
        store.createDesignSystemFromTemplate(name: "Stream Target")
        let targetID = try XCTUnwrap(store.activeDesignSystemID)
        store.navigate(to: .projects)
        XCTAssertFalse(store.isMcpStreamDrawerOpen)
        XCTAssertEqual(store.unreadMcpEventCount, 0)

        // Invoke external MCP command with default policy (readOnlyDefault = true, pauseExternalMcpWrites = false)
        _ = StudioCommandExecutor.execute(
            capabilityID: .dsUpdateToken,
            arguments: ["data_dir": tmp.path, "system": targetID, "name": "color.accent", "dark_value": "#2563eb"],
            bridge: FerroCoreBridge(binaryURL: nil), allowStorage: false, allowConnector: false, allowLocal3d: false,
            source: "mcp", clientName: "antigravity"
        )
        store.reloadPersistedStateFromDisk()
        XCTAssertEqual(store.mcpTrafficEvents.count, 1)
        XCTAssertEqual(store.unreadMcpEventCount, 1)
        XCTAssertTrue(store.lastLiveSyncNotice?.contains("color.accent") == true)

        let jump = try XCTUnwrap(store.mcpTrafficEvents.first?.jumpTarget)
        store.jumpToMcpTarget(jump)
        XCTAssertEqual(store.screen, .designSystem)
        XCTAssertEqual(store.designSystemSection, 1)

        store.toggleMcpStreamDrawer()
        XCTAssertTrue(store.isMcpStreamDrawerOpen)
        XCTAssertEqual(store.unreadMcpEventCount, 0)

        store.toggleMcpReadOnlyPause()
        XCTAssertTrue(store.policy.pauseExternalMcpWrites)
        XCTAssertTrue(persistence.loadSettings().policy.pauseExternalMcpWrites)

        store.clearMcpTrafficEvents()
        XCTAssertTrue(store.mcpTrafficEvents.isEmpty)
    }

    @MainActor
    func testPerProjectAndGlobalConversationPersistenceAcrossRestartAndScopeSwitch() async throws {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("ferro-conv-persist-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tmp) }
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)

        let persistence = DiskPersistenceStore(rootURL: tmp)
        let auditLogger = AuditLogger(fileURL: tmp.appendingPathComponent("audit.jsonl"))
        let engine = CapturingMockAssistant()

        let store = StudioStore.isolated(
            coreBridge: FerroCoreBridge(binaryURL: nil),
            secretStore: InMemorySecretStore(),
            auditLogger: auditLogger,
            persistence: persistence,
            harnessDiscovery: MockHarnessDiscovery(snapshot: HarnessDiscoverySnapshot()),
            assistantEngine: engine,
            githubService: LiveGitHubService(processRunner: EmptyProcessRunner(), searchRoots: []),
            processRunner: EmptyProcessRunner()
        )
        await store.bootstrap()
        store.createProject(name: "Alpha App", designSystemId: "")
        store.createProject(name: "Beta App", designSystemId: "")
        store.selectProject(id: "alpha-app")

        // Send message inside Alpha App project scope
        store.messages.append(AssistantMessage(id: "u1", isUser: true, author: "You", modelLabel: "Claude", text: "Alpha token sk-secret-token-99999"))
        store.persistActiveConversationScope(autoTitleFrom: "Alpha token sk-secret-token-99999")
        XCTAssertEqual(store.effectiveConversationScope, .project("alpha-app"))
        XCTAssertEqual(store.messages.count, 1)

        // Verify secret redaction & containment on disk
        let convStore = ConversationPersistenceStore(rootURL: tmp)
        let alphaArchive = convStore.loadArchive(for: .project("alpha-app"))
        XCTAssertEqual(alphaArchive.threads.count, 1)
        XCTAssertFalse(alphaArchive.threads[0].messages[0].text.contains("sk-secret-token-99999"))
        XCTAssertThrowsError(try convStore.archiveURL(for: .project("../escape")))

        // Switch to Beta App — clean isolated conversation scope
        store.selectProject(id: "beta-app")
        XCTAssertEqual(store.effectiveConversationScope, .project("beta-app"))
        XCTAssertTrue(store.messages.isEmpty)
        let betaThread = store.createAssistantThread(title: "Beta Layout")
        store.messages.append(AssistantMessage(id: "b1", isUser: true, author: "You", modelLabel: "Claude", text: "Beta message"))
        store.persistActiveConversationScope()
        XCTAssertEqual(store.activeAssistantThreadID, betaThread.id)

        // Switch to Global (No Project) scope
        store.setAssistantScopePreference(.global)
        XCTAssertEqual(store.effectiveConversationScope, .global)
        XCTAssertTrue(store.messages.isEmpty)
        store.messages.append(AssistantMessage(id: "g1", isUser: true, author: "You", modelLabel: "Claude", text: "Global note"))
        store.persistActiveConversationScope(autoTitleFrom: "Global note")

        // Reboot a brand-new StudioStore and verify all 3 scopes survived restart
        let store2 = StudioStore.isolated(
            coreBridge: FerroCoreBridge(binaryURL: nil),
            secretStore: InMemorySecretStore(),
            auditLogger: auditLogger,
            persistence: persistence,
            harnessDiscovery: MockHarnessDiscovery(snapshot: HarnessDiscoverySnapshot()),
            assistantEngine: engine,
            githubService: LiveGitHubService(processRunner: EmptyProcessRunner(), searchRoots: []),
            processRunner: EmptyProcessRunner()
        )
        await store2.bootstrap()
        XCTAssertEqual(store2.effectiveConversationScope, .global)
        XCTAssertEqual(store2.messages.first?.text, "Global note")

        store2.setAssistantScopePreference(.activeProject)
        store2.selectProject(id: "alpha-app")
        XCTAssertEqual(store2.messages.count, 1)
        XCTAssertTrue(store2.messages.first?.text.contains("Alpha token") == true)

        store2.selectProject(id: "beta-app")
        XCTAssertEqual(store2.activeAssistantThread?.title, "Beta Layout")
        XCTAssertEqual(store2.messages.first?.text, "Beta message")
    }

    func testAssistantEngineDefaultsToUnrestrictedAndHonorsConfiguredAccessModes() async throws {
        // Default config must be unrestricted with cwd inheritance
        let defaultCfg = AssistantExecutionConfig()
        XCTAssertEqual(defaultCfg.accessMode, .unrestricted)
        XCTAssertTrue(defaultCfg.inheritActiveRepoCwd)

        let repoURL = URL(fileURLWithPath: "/tmp/ferro-test-repo", isDirectory: true)
        let history = [AssistantMessage(id: "h1", isUser: true, author: "You", modelLabel: "Claude", text: "Prior turn context")]

        // 1. Unrestricted Claude -> --dangerously-skip-permissions + cwd + history in prompt
        let captured = CapturedProcessBox()
        let claudeRunner = CapturingProcessRunner { exec, args, stdin, cwd in
            captured.record(exec: exec, args: args, stdin: stdin, cwd: cwd)
            return ProcessResult(exitCode: 0, stdout: "ok", stderr: "", timedOut: false)
        }
        let engine = LiveAssistantEngine(processRunner: claudeRunner)
        let unrestrictedCtx = AssistantContext(
            screen: .designSystem,
            executionMode: .autoParallel,
            palette: ThemePalette.resolve(.ferro),
            accessMode: .unrestricted,
            workingDirectory: repoURL,
            conversationHistory: history,
            timeoutSeconds: 240
        )
        let res1 = await engine.respond(prompt: "Do work", modelID: "claude-opus-4", modelLabel: "Claude Opus", context: unrestrictedCtx)
        if case .failure(let err) = res1 { XCTFail("Unexpected failure: \(err)") }
        XCTAssertTrue(captured.lastArgs.contains("--dangerously-skip-permissions"))
        XCTAssertFalse(captured.lastArgs.contains("--tools"))
        XCTAssertEqual(captured.lastCwd, repoURL)
        XCTAssertTrue(captured.lastStdin.contains("Prior turn context"))

        // 2. Workspace Claude -> acceptEdits + cwd
        let workspaceCtx = AssistantContext(screen: .designSystem, executionMode: .autoParallel, palette: ThemePalette.resolve(.ferro), accessMode: .workspace, workingDirectory: repoURL)
        _ = await engine.respond(prompt: "Edit file", modelID: "claude-sonnet-4", modelLabel: "Claude Sonnet", context: workspaceCtx)
        XCTAssertTrue(captured.lastArgs.contains("acceptEdits"))
        XCTAssertEqual(captured.lastCwd, repoURL)

        // 3. Read-Only Claude -> --tools "" + nil cwd
        let roCtx = AssistantContext(screen: .designSystem, executionMode: .autoParallel, palette: ThemePalette.resolve(.ferro), accessMode: .readOnly, workingDirectory: repoURL)
        _ = await engine.respond(prompt: "Advise", modelID: "claude-sonnet-4", modelLabel: "Claude Sonnet", context: roCtx)
        XCTAssertTrue(captured.lastArgs.contains("--tools"))
        XCTAssertNil(captured.lastCwd)

        // 4. Unrestricted Codex -> --dangerously-bypass-approvals-and-sandbox + cwd
        _ = await engine.respond(prompt: "Run codex", modelID: "gpt-5-codex", modelLabel: "Codex", context: unrestrictedCtx)
        XCTAssertTrue(captured.lastArgs.contains("--dangerously-bypass-approvals-and-sandbox"))
        XCTAssertEqual(captured.lastCwd, repoURL)

        // 5. Read-Only Codex -> -s read-only + nil cwd
        _ = await engine.respond(prompt: "Read codex", modelID: "gpt-5-codex", modelLabel: "Codex", context: roCtx)
        XCTAssertTrue(captured.lastArgs.contains("read-only"))
        XCTAssertNil(captured.lastCwd)
    }

    @MainActor
    func testWorkspaceLayoutDockPinSplitterClampAndPersistence() async throws {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("ferro-layout-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tmp) }
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)

        let persistence = DiskPersistenceStore(rootURL: tmp)
        let auditLogger = AuditLogger(fileURL: tmp.appendingPathComponent("audit.jsonl"))
        let store = StudioStore.isolated(
            coreBridge: FerroCoreBridge(binaryURL: nil),
            secretStore: InMemorySecretStore(),
            auditLogger: auditLogger,
            persistence: persistence,
            harnessDiscovery: MockHarnessDiscovery(snapshot: HarnessDiscoverySnapshot()),
            githubService: LiveGitHubService(processRunner: EmptyProcessRunner(), searchRoots: []),
            processRunner: EmptyProcessRunner()
        )
        await store.bootstrap()

        // Move dock right, unpin, resize panels, and verify clamping keeps >= 480 center width
        store.setAssistantDockEdge(.right)
        XCTAssertEqual(store.workspaceLayout.assistantDockEdge, .right)
        XCTAssertTrue(store.aiDrawerOpen)

        store.toggleAssistantPinned()
        XCTAssertFalse(store.workspaceLayout.assistantPinned)
        store.navigate(to: .projects)
        XCTAssertFalse(store.aiDrawerOpen, "Unpinned assistant must collapse on tab switch")

        // Pinned assistant stays open across tab switches
        store.toggleAssistantPinned()
        XCTAssertTrue(store.workspaceLayout.assistantPinned)
        store.aiDrawerOpen = true
        store.navigate(to: .designSystem)
        XCTAssertTrue(store.aiDrawerOpen, "Pinned assistant must remain open across tab switch")

        let clamped = WorkspaceLayoutState(assistantDockEdge: .right, assistantSideWidth: 600, mcpStreamDrawerWidth: 500)
            .clamped(viewportWidth: 900, viewportHeight: 700)
        XCTAssertLessThanOrEqual(clamped.assistantSideWidth, 900 - WorkspaceLayoutState.minCenterWidth)

        // Persist & reload layout via MCP tool
        let layoutRes = StudioCommandExecutor.execute(
            capabilityID: .layoutPanelSet,
            arguments: ["data_dir": tmp.path, "assistant_dock_edge": "left", "assistant_side_width": "410", "ds_sidebar_width": "264"],
            bridge: FerroCoreBridge(binaryURL: nil), allowStorage: false, allowConnector: false, allowLocal3d: false,
            source: "mcp", clientName: "antigravity"
        )
        XCTAssertFalse(layoutRes.isError)
        store.reloadPersistedStateFromDisk()
        XCTAssertEqual(store.workspaceLayout.assistantDockEdge, .left)
        XCTAssertEqual(store.workspaceLayout.assistantSideWidth, 410)
        XCTAssertEqual(store.workspaceLayout.designSystemSidebarWidth, 264)

        // Reset restores defaults
        store.resetWorkspaceLayout()
        XCTAssertEqual(store.workspaceLayout, WorkspaceLayoutState())

        // Legacy AppSettings JSON decodes safely with new defaults
        let legacyJSON = Data(#"{"schemaVersion":1,"activeScreen":"designSystem","paletteID":"ferro"}"#.utf8)
        let decoded = try JSONDecoder().decode(AppSettings.self, from: legacyJSON)
        XCTAssertEqual(decoded.assistantConfig.accessMode, .unrestricted)
        XCTAssertEqual(decoded.workspaceLayout.assistantDockEdge, .bottom)
        XCTAssertEqual(decoded.assistantScopePreference, .activeProject)
    }

    @MainActor
    func testCliMcpAssistantThreadAndConfigParityLiveReloads() async throws {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("ferro-mcp-assist-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tmp) }
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)

        let persistence = DiskPersistenceStore(rootURL: tmp)
        let auditLogger = AuditLogger(fileURL: tmp.appendingPathComponent("audit.jsonl"))
        let store = StudioStore.isolated(
            coreBridge: FerroCoreBridge(binaryURL: nil),
            secretStore: InMemorySecretStore(),
            auditLogger: auditLogger,
            persistence: persistence,
            harnessDiscovery: MockHarnessDiscovery(snapshot: HarnessDiscoverySnapshot()),
            githubService: LiveGitHubService(processRunner: EmptyProcessRunner(), searchRoots: []),
            processRunner: EmptyProcessRunner()
        )
        await store.bootstrap()

        let createRes = StudioCommandExecutor.execute(
            capabilityID: .assistantThreadCreate,
            arguments: ["data_dir": tmp.path, "scope": "global", "title": "MCP Thread"],
            bridge: FerroCoreBridge(binaryURL: nil), allowStorage: false, allowConnector: false, allowLocal3d: false
        )
        XCTAssertFalse(createRes.isError)
        let createObj = try XCTUnwrap(try JSONSerialization.jsonObject(with: Data(createRes.json.utf8)) as? [String: Any])
        let threadID = try XCTUnwrap(createObj["thread_id"] as? String)

        let askRes = await externalToolCall(.assistantAsk, ["scope": "global", "prompt": "Check spacing"], root: tmp)
        XCTAssertFalse(askRes.isError)

        let listRes = StudioCommandExecutor.execute(
            capabilityID: .assistantThreads,
            arguments: ["data_dir": tmp.path, "scope": "global"],
            bridge: FerroCoreBridge(binaryURL: nil), allowStorage: false, allowConnector: false, allowLocal3d: false
        )
        XCTAssertFalse(listRes.isError)
        XCTAssertTrue(listRes.json.contains("MCP Thread"))

        let selRes = StudioCommandExecutor.execute(
            capabilityID: .assistantThreadSelect,
            arguments: ["data_dir": tmp.path, "scope": "global", "thread_id": threadID],
            bridge: FerroCoreBridge(binaryURL: nil), allowStorage: false, allowConnector: false, allowLocal3d: false
        )
        XCTAssertFalse(selRes.isError)

        let cfgRes = StudioCommandExecutor.execute(
            capabilityID: .assistantConfigSet,
            arguments: ["data_dir": tmp.path, "access_mode": "workspace", "timeout_seconds": "300", "auto_apply": "true"],
            bridge: FerroCoreBridge(binaryURL: nil), allowStorage: false, allowConnector: false, allowLocal3d: false
        )
        XCTAssertFalse(cfgRes.isError)

        store.reloadPersistedStateFromDisk()
        XCTAssertEqual(store.assistantConfig.accessMode, .workspace)
        XCTAssertEqual(store.assistantConfig.timeoutSeconds, 300)
        XCTAssertTrue(store.assistantConfig.autoApplyProposals)
        XCTAssertEqual(store.activeAssistantThread?.title, "MCP Thread")
        XCTAssertEqual(store.messages.count, 2)

        let clearRes = StudioCommandExecutor.execute(
            capabilityID: .assistantThreadClear,
            arguments: ["data_dir": tmp.path, "scope": "global", "thread_id": threadID],
            bridge: FerroCoreBridge(binaryURL: nil), allowStorage: false, allowConnector: false, allowLocal3d: false
        )
        XCTAssertFalse(clearRes.isError)
        store.reloadPersistedStateFromDisk()
        XCTAssertTrue(store.messages.isEmpty)
    }
}

private final class CapturedProcessBox: @unchecked Sendable {
    private let lock = NSLock()
    private(set) var lastExec: String = ""
    private(set) var lastArgs: [String] = []
    private(set) var lastStdin: String = ""
    private(set) var lastCwd: URL? = nil

    func record(exec: String, args: [String], stdin: Data?, cwd: URL?) {
        lock.lock(); defer { lock.unlock() }
        lastExec = exec
        lastArgs = args
        lastStdin = stdin.map { String(decoding: $0, as: UTF8.self) } ?? ""
        lastCwd = cwd
    }
}

private struct CapturingProcessRunner: ProcessRunning {
    let handler: @Sendable (String, [String], Data?, URL?) -> ProcessResult
    func resolveExecutable(_ name: String) -> String? { "/usr/bin/\(name)" }
    func run(executable: String, args: [String], environment: [String: String], stdinData: Data?, cwd: URL?, timeoutSeconds: TimeInterval) async -> ProcessResult {
        handler(executable, args, stdinData, cwd)
    }
}

private struct CapturingMockAssistant: AssistantServing, Sendable {
    func respond(prompt: String, modelID: String, modelLabel: String, context: AssistantContext) async -> Result<AssistantReply, AssistantError> {
        .success(AssistantReply(text: "Mock reply to \(prompt)", modelLabel: modelLabel))
    }
}

private struct MockFailingAssistant: AssistantServing, Sendable {
    func respond(prompt: String, modelID: String, modelLabel: String, context: AssistantContext) async -> Result<AssistantReply, AssistantError> {
        .failure(.noHarnessInstalled)
    }
}

private struct MultiArgMockProcessRunner: ProcessRunning {
    let handler: @Sendable (String, [String]) -> ProcessResult
    func resolveExecutable(_ name: String) -> String? { "/usr/bin/\(name)" }
    func run(executable: String, args: [String], environment: [String: String], stdinData: Data?, cwd: URL?, timeoutSeconds: TimeInterval) async -> ProcessResult {
        handler(executable, args)
    }
}

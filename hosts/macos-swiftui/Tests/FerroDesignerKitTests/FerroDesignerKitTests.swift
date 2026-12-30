import XCTest
@testable import FerroDesignerKit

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
    func respond(
        prompt: String,
        modelID: String,
        modelLabel: String,
        context: AssistantContext
    ) async -> Result<AssistantReply, AssistantError> {
        result
    }
}

private struct EmptyProcessRunner: ProcessRunning {
    func resolveExecutable(_ name: String) -> String? { nil }
    func run(executable: String, args: [String], stdinData: Data?, cwd: URL?, timeoutSeconds: TimeInterval) async -> ProcessResult {
        ProcessResult(exitCode: 127, stdout: "", stderr: "not installed")
    }
}

private struct FakeGitHubProcessRunner: ProcessRunning {
    let responses: [String: ProcessResult]
    func resolveExecutable(_ name: String) -> String? { "/usr/bin/\(name)" }
    func run(executable: String, args: [String], stdinData: Data?, cwd: URL?, timeoutSeconds: TimeInterval) async -> ProcessResult {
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
    func run(executable: String, args: [String], stdinData: Data?, cwd: URL?, timeoutSeconds: TimeInterval) async -> ProcessResult {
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
    func testAllSixPalettesPassWCAG() {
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
        XCTAssertEqual(routes.first(where: { $0.specialty == "pattern_reference" })?.availability, "Ready")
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
    func testStudioStoreBootstrapCleanStateUndoRedoAndAssistant() async {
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
        let store = StudioStore(
            coreBridge: FerroCoreBridge(binaryURL: nil),
            secretStore: InMemorySecretStore(),
            auditLogger: AuditLogger(fileURL: tmp.appendingPathComponent("audit.jsonl")),
            persistence: DiskPersistenceStore(rootURL: tmp),
            harnessDiscovery: MockHarnessDiscovery(snapshot: snap),
            assetGenerator: MockAssetGenerator(result: .success(mockAsset)),
            assistantEngine: MockAssistantEngine(result: .success(reply)),
            processRunner: EmptyProcessRunner()
        )
        await store.bootstrap()
        XCTAssertTrue(store.projects.isEmpty)
        XCTAssertTrue(store.designSystems.isEmpty)
        XCTAssertNil(store.currentForgeAsset)
        XCTAssertEqual(store.selectedModelID, "claude-opus-5-6")
        XCTAssertEqual(store.aiEffort, "high")
        XCTAssertEqual(store.storageProviders.count, 9)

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
        try? await Task.sleep(nanoseconds: 80_000_000)
        XCTAssertEqual(store.messages.last?.proposal?.id, "p1")
        store.applyProposal("p1")
        XCTAssertEqual(store.paletteID, .ferroLight)

        // Asset Forge live generation + persistence
        store.navigate(to: .assetForge)
        store.aiInput = "Generate a brass desk lamp"
        store.submitAssistantPrompt()
        try? await Task.sleep(nanoseconds: 80_000_000)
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
            "api user/orgs": ProcessResult(exitCode: 0, stdout: #"[{"login":"acme-org","role":"admin"}]"#, stderr: ""),
            "repo list": ProcessResult(exitCode: 0, stdout: #"[{"nameWithOwner":"acme-org/web","defaultBranchRef":{"name":"main"},"isPrivate":false}]"#, stderr: "")
        ])
        let svc = LiveGitHubService(processRunner: fakeRunner)
        let user = await svc.currentUser()
        XCTAssertEqual(user, .success("octocat"))
        let orgs = await svc.listOrgs()
        XCTAssertEqual(try orgs.get().first?.login, "acme-org")
        let repos = await svc.listRepos(owner: "acme-org")
        XCTAssertEqual(try repos.get().first?.nameWithOwner, "acme-org/web")

        let ds = DesignSystemModel.blank(id: "live-ds", name: "Live DS", paletteID: .ferro)
        let css = ds.exportTarget("web-react")
        XCTAssertTrue(css.contains("--color-accent:"))
        XCTAssertTrue(ds.exportTarget("swiftui").contains("public enum DesignTokens"))
        XCTAssertTrue(ds.exportTarget("windows-winui3").contains("<ResourceDictionary"))

        let repo = LinkedRepo(fullName: "acme-org/web", platformTarget: "web-react", syncPath: "tokens.css", localPath: tmp.path)
        let diffNew = svc.inspectRepoDiff(repo: repo, exportedContent: css)
        XCTAssertTrue(diffNew.hasChanges)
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
        let svc = LiveConnectorService()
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
        let runner = MockClaudeAuthProcessRunner(
            statusJSON: #"{"loggedIn":true,"email":"alice@example.com","authMethod":"claude.ai"}"#,
            loginExitCode: 0,
            loginOutput: ""
        )
        let svc = LiveConnectorService(processRunner: runner)
        let records = await svc.probeConnectorsAsync(secretStore: InMemorySecretStore(), configuredMcpServers: [], configs: [:])
        let claude = records.first(where: { $0.id == "claude-design" })
        XCTAssertEqual(claude?.isConnected, true)
        XCTAssertEqual(claude?.status, "Connected · alice@example.com")
    }

    func testConnectorBrowserPKCEFlowForFigmaAndClaude() async {
        let secrets = InMemorySecretStore()
        let opted = ProcessPolicy(readOnlyDefault: false, allowStorageSync: false, allowConnectorNetwork: true, allowLocal3dTools: false)

        // 1. Figma without clientId -> honest missingClientConfiguration error
        let figmaSvc = LiveConnectorService(
            processRunner: EmptyProcessRunner(),
            tokenExchanger: MockTokenExchanger(result: .success("figd_mock_token_123"))
        )
        let missingRes = await figmaSvc.authenticate(connectorId: "figma", config: nil, policy: opted, secretStore: secrets, urlOpener: MockURLOpener())
        XCTAssertEqual(missingRes, .failure(.missingClientConfiguration("figma")))

        // 2. Figma with clientId -> opens browser PKCE URL, receives loopback callback, exchanges token, saves in Keychain
        let opener = MockURLOpener()
        opener.onOpen = { url in
            let comps = URLComponents(url: url, resolvingAgainstBaseURL: false)
            let q = Dictionary(uniqueKeysWithValues: (comps?.queryItems ?? []).map { ($0.name, $0.value ?? "") })
            XCTAssertEqual(url.host, "www.figma.com")
            XCTAssertEqual(q["code_challenge_method"], "S256")
            XCTAssertFalse((q["code_challenge"] ?? "").isEmpty)
            XCTAssertFalse((q["state"] ?? "").isEmpty)
            if let redir = q["redirect_uri"], let state = q["state"],
               let cbURL = URL(string: "\(redir)?code=figma_code_99&state=\(state)") {
                Task { _ = try? await URLSession.shared.data(from: cbURL) }
            }
        }
        let figmaRes = await figmaSvc.authenticate(
            connectorId: "figma",
            config: ConnectorOAuthConfig(clientId: "test-figma-client"),
            policy: opted,
            secretStore: secrets,
            urlOpener: opener
        )
        if case .success(let outcome) = figmaRes {
            XCTAssertEqual(outcome.connectorId, "figma")
        } else {
            XCTFail("Expected Figma browser PKCE success, got \(figmaRes)")
        }
        XCTAssertEqual(secrets.load(account: "connector.figma"), "figd_mock_token_123")
        let probed = figmaSvc.probeConnectors(secretStore: secrets, configuredMcpServers: [])
        XCTAssertEqual(probed.first(where: { $0.id == "figma" })?.status, "Connected · Keychain")

        // 3. Claude Design via `claude auth login --claudeai`
        let claudeRunner = MockClaudeAuthProcessRunner(
            statusJSON: #"{"loggedIn":true,"email":"alice@example.com","authMethod":"claude.ai"}"#,
            loginExitCode: 0,
            loginOutput: "Opening https://claude.ai/oauth/authorize?code=true"
        )
        let claudeSvc = LiveConnectorService(processRunner: claudeRunner)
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
        XCTAssertTrue(payload.model.tagline.contains("hard-lined"))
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
}

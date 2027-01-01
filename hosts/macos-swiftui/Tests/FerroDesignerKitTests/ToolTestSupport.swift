import XCTest
@testable import FerroDesignerKit

/// Offline fakes and a temporary store for tool tests.
struct OfflineProcessRunner: ProcessRunning {
    func resolveExecutable(_ name: String) -> String? { nil }
    func run(executable: String, args: [String], environment: [String: String], stdinData: Data?, cwd: URL?, timeoutSeconds: TimeInterval) async -> ProcessResult {
        ProcessResult(exitCode: 127, stdout: "", stderr: "not installed")
    }
}

struct OfflineHarnessDiscovery: HarnessDiscovering {
    func discover() async -> HarnessDiscoverySnapshot {
        HarnessDiscoverySnapshot(detectedHarnessIDs: [], configuredMcpServerNames: [], providerGroups: [], ollamaReachable: false)
    }
}

/// A design library that is never reached, so no test touches the network.
struct OfflineDesignMarkdownLibrary: DesignMarkdownLibrary {
    func entries() async throws -> [DesignMarkdownLibraryEntry] { throw DesignMarkdownLibraryProblem.unreadableIndex }
    func text(of entry: DesignMarkdownLibraryEntry) async throws -> String { throw DesignMarkdownLibraryProblem.unreadableIndex }
}

/// Replays scripted replies and records each context it was given.
final class ScriptedAssistant: AssistantServing, @unchecked Sendable {
    private let lock = NSLock()
    private var replies: [AssistantReply]
    private var seen: [AssistantContext] = []

    init(_ replies: [AssistantReply]) { self.replies = replies }

    var contexts: [AssistantContext] { lock.withLock { seen } }

    func respond(prompt: String, modelID: String, modelLabel: String, context: AssistantContext) async -> Result<AssistantReply, AssistantError> {
        lock.withLock {
            seen.append(context)
            return replies.isEmpty ? .failure(.failed("script ended")) : .success(replies.removeFirst())
        }
    }
}

@MainActor
struct ToolHarness {
    let root: URL
    let store: StudioStore

    /// Store with one Ferro Core system ("ferro-core") and one project ("demo") bound to it.
    init(
        assistantEngine: any AssistantServing = ScriptedAssistant([]),
        assetGenerator: any AssetGenerating = LiveHarnessAssetGenerator(processRunner: OfflineProcessRunner()),
        imageGenerator: any ImageGenerating = HarnessImageGenerator(processRunner: OfflineProcessRunner()),
        githubService: any GitHubServing = LiveGitHubService(processRunner: OfflineProcessRunner()),
        processRunner: any ProcessRunning = OfflineProcessRunner(),
        designMarkdownLibrary: any DesignMarkdownLibrary = OfflineDesignMarkdownLibrary(),
        harnessDiscovery: any HarnessDiscovering = OfflineHarnessDiscovery()
    ) throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("ferro-tools-\(UUID().uuidString)", isDirectory: true)
        let persistence = DiskPersistenceStore(rootURL: root)
        _ = try persistence.saveDesignSystem(.ferroCoreDefault())
        try persistence.saveProjects([GitHubProject(id: "demo", name: "Demo", designSystemId: "ferro-core", repos: [])])
        store = StudioStore(
            coreBridge: FerroCoreBridge(binaryURL: nil),
            secretStore: InMemorySecretStore(),
            auditLogger: AuditLogger(fileURL: root.appendingPathComponent("audit.jsonl")),
            persistence: persistence,
            harnessDiscovery: harnessDiscovery,
            assetGenerator: assetGenerator,
            imageGenerator: imageGenerator,
            assistantEngine: assistantEngine,
            githubService: githubService,
            webConnectorRegistry: WebConnectorRegistryBridge(configDirectory: root.appendingPathComponent("connectors", isDirectory: true)),
            designMarkdownLibrary: designMarkdownLibrary,
            claudeDiscovery: LiveClaudeDesignDiscoveryService(
                claudeRootURL: root.appendingPathComponent("claude", isDirectory: true),
                processRunner: OfflineProcessRunner()
            ),
            processRunner: processRunner
        )
        store.loadPersistedState()
    }

    func cleanUp() { try? FileManager.default.removeItem(at: root) }

    @discardableResult
    func call(
        _ id: StudioCapabilityID,
        _ arguments: [String: ToolValue] = [:],
        origin: StudioToolOrigin = .assistant,
        confirmed: Bool = false,
        live: Bool = true
    ) async -> (isError: Bool, body: ToolValue) {
        let result = await StudioToolDispatcher(store: store, isLiveApp: live)
            .execute(id, arguments: StudioToolArguments(arguments), origin: origin, confirmed: confirmed)
        return (result.isError, ToolValue(json: result.json) ?? .null)
    }
}

/// In-memory GitHub. File-based checks use the real service with no executables.
final class FakeGitHub: GitHubServing, @unchecked Sendable {
    private let lock = NSLock()
    private let files = LiveGitHubService(processRunner: OfflineProcessRunner(), searchRoots: [])
    private var _login = "octo"
    private var _cloned: [String] = []
    private var _synced: [String] = []
    private var _syncedContent: [String: String] = [:]
    private var _patched: [String] = []
    private var _changeSets: [RepoChangeSet] = []
    private var _compared: [String: String] = [:]
    private var _failing: Set<String> = []
    private var _cloneFails = false

    var cloned: [String] { lock.withLock { _cloned } }
    var synced: [String] { lock.withLock { _synced } }
    /// The token file each repository's sync pull request carried.
    var syncedContent: [String: String] { lock.withLock { _syncedContent } }
    /// Patch pull requests as "repository:design system".
    var patched: [String] { lock.withLock { _patched } }
    /// The pull requests opened for a set of files.
    var changeSets: [RepoChangeSet] { lock.withLock { _changeSets } }
    /// The last content each repository was compared with.
    var compared: [String: String] { lock.withLock { _compared } }
    func failSync(_ names: Set<String>) { lock.withLock { _failing = names } }
    func failClones() { lock.withLock { _cloneFails = true } }

    func currentUser() async -> Result<String, GitHubServiceError> { .success(lock.withLock { _login }) }
    func listAuthAccounts() async -> [GitHubAuthAccount] {
        let login = lock.withLock { _login }
        return ["octo", "hubot"].map { GitHubAuthAccount(login: $0, isActive: $0 == login) }
    }
    func switchAuthAccount(login: String) async -> Result<Void, GitHubServiceError> {
        guard ["octo", "hubot"].contains(login) else { return .failure(.commandFailed("no account \(login)")) }
        lock.withLock { _login = login }
        return .success(())
    }
    func listOrgs() async -> Result<[GitHubOrg], GitHubServiceError> { .success([GitHubOrg(login: "acme", canCreateRepos: true, role: "Member")]) }
    func listRepos(owner: String?) async -> Result<[GitHubRepoSummary], GitHubServiceError> {
        let names: [(String, String)] = [("acme", "web"), ("acme", "design-tokens"), ("octo", "site")]
        return .success(names.map { (owner: String, name: String) in
            GitHubRepoSummary(nameWithOwner: "\(owner)/\(name)", owner: owner, defaultBranch: "main", isPrivate: true, description: "\(name) ui", htmlUrl: "", canPush: true)
        })
    }
    func cloneRepo(fullName: String, destinationParent: URL) async -> Result<URL, GitHubServiceError> {
        if lock.withLock({ _cloneFails }) { return .failure(.commandFailed("network down")) }
        lock.withLock { _cloned.append(fullName) }
        let url = destinationParent.appendingPathComponent(String(fullName.split(separator: "/")[1]), isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        try? Data("// swift-tools-version:6.0".utf8).write(to: url.appendingPathComponent("Package.swift"))
        return .success(url)
    }
    func createRepo(owner: String, name: String, description: String, isPrivate: Bool, cloneParent: URL?, policy: ProcessPolicy) async -> Result<(repo: GitHubRepoSummary, localURL: URL?), GitHubServiceError> {
        guard policy.allowStorageSync else { return .failure(.policyDenied("Storage Sync is off")) }
        return .success((GitHubRepoSummary(nameWithOwner: "\(owner)/\(name)", owner: owner, defaultBranch: "main", isPrivate: isPrivate, description: description, htmlUrl: "", canPush: true), nil))
    }
    func detectLocalCheckout(for fullName: String) -> URL? { nil }
    func detectRepoStack(at repoURL: URL) -> DetectedRepoStack? { files.detectRepoStack(at: repoURL) }
    func detectPlatformTarget(at repoURL: URL) -> String? { files.detectPlatformTarget(at: repoURL) }
    func inspectRepoDiff(repo: LinkedRepo, exportedContent: String) -> RepoDiffResult {
        lock.withLock { _compared[repo.fullName] = exportedContent }
        return files.inspectRepoDiff(repo: repo, exportedContent: exportedContent)
    }
    func listOpenPRs(fullName: String) async -> Result<[GitHubPRSummary], GitHubServiceError> {
        .success(fullName == "acme/web" ? [GitHubPRSummary(number: 7, title: "design sync", url: "https://example.test/7")] : [])
    }
    func createSyncPR(repo: LinkedRepo, designSystem: DesignSystemModel, exportedContent: String, policy: ProcessPolicy) async -> Result<GitHubPRSummary, GitHubServiceError> {
        guard policy.allowStorageSync else { return .failure(.policyDenied("Storage Sync is off")) }
        if lock.withLock({ _failing.contains(repo.fullName) }) { return .failure(.commandFailed("remote rejected")) }
        lock.withLock {
            _synced.append("\(repo.fullName):\(designSystem.id)")
            _syncedContent[repo.fullName] = exportedContent
        }
        return .success(GitHubPRSummary(number: 42, title: "Sync", url: "https://example.test/42"))
    }
    func createPatchPR(repo: LinkedRepo, patch: RepoDriftPatch, designSystem: DesignSystemModel, policy: ProcessPolicy) async -> Result<GitHubPRSummary, GitHubServiceError> {
        lock.withLock { _patched.append("\(repo.fullName):\(designSystem.id)") }
        return .success(GitHubPRSummary(number: 43, title: "Patch", url: "https://example.test/43"))
    }
    func createChangeSetPR(repo: LinkedRepo, changeSet: RepoChangeSet, policy: ProcessPolicy) async -> Result<GitHubPRSummary, GitHubServiceError> {
        guard policy.allowStorageSync else { return .failure(.policyDenied("Storage Sync is off")) }
        lock.withLock { _changeSets.append(changeSet) }
        return .success(GitHubPRSummary(number: 44, title: changeSet.title, url: "https://example.test/44"))
    }
}

/// A checkout with a local bare remote. `gh` is a stub, so nothing leaves the machine.
struct GitFixture {
    struct Runner: ProcessRunning {
        let live = LiveProcessRunner()
        func resolveExecutable(_ name: String) -> String? { name == "gh" ? "/stub/gh" : live.resolveExecutable(name) }
        func run(executable: String, args: [String], environment: [String: String], stdinData: Data?, cwd: URL?, timeoutSeconds: TimeInterval) async -> ProcessResult {
            guard executable != "/stub/gh" else { return ProcessResult(exitCode: 0, stdout: "https://example.test/o/r/pull/7\n", stderr: "") }
            return await live.run(executable: executable, args: args, stdinData: stdinData, cwd: cwd, timeoutSeconds: timeoutSeconds)
        }
    }

    let root = FileManager.default.temporaryDirectory.appendingPathComponent("ferro-git-\(UUID().uuidString)", isDirectory: true)
    let runner = Runner()
    var checkout: URL { root.appendingPathComponent("checkout", isDirectory: true) }

    init() throws {
        try FileManager.default.createDirectory(at: checkout, withIntermediateDirectories: true)
        _ = try run("init", "-q", "-b", "main")
        _ = try run("init", "-q", "--bare", "-b", "main", "../remote.git")
        for (key, value) in ["user.name": "Test", "user.email": "test@example.test", "commit.gpgsign": "false", "core.hooksPath": "/dev/null"] {
            _ = try run("config", key, value)
        }
        _ = try run("remote", "add", "origin", "../remote.git")
        try Data("a { color: red; }\n".utf8).write(to: checkout.appendingPathComponent("app.css"))
        _ = try run("add", "app.css")
        _ = try run("commit", "-qm", "init")
        _ = try run("push", "-q", "-u", "origin", "main")
    }

    func cleanUp() { try? FileManager.default.removeItem(at: root) }

    func run(_ arguments: String...) throws -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/git")
        process.arguments = arguments
        process.currentDirectoryURL = checkout
        let pipe = Pipe()
        process.standardOutput = pipe
        try process.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw StudioToolError.failed("git \(arguments.joined(separator: " "))") }
        return String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

/// A page that records the scripts it is given and answers with scripted replies.
@MainActor
final class FakePreviewSurface: AppPreviewSurface {
    var isPageLoaded = true
    var renderedSize: CGSize? = CGSize(width: 1200, height: 800)
    var png: Data? = Data([0x89, 0x50, 0x4E, 0x47])
    var replies: [String: String] = [:]
    private(set) var scripts: [String] = []

    /// The first reply whose key appears in the script wins.
    func evaluate(_ script: String) async throws -> String {
        scripts.append(script)
        return replies.first { script.contains($0.key) }?.value ?? "ok"
    }

    func capturePNG() async -> Data? { png }
}

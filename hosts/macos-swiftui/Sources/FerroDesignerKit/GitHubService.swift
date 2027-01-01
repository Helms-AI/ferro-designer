import Foundation
import CryptoKit

// MARK: - Live GitHub Service (via authenticated `gh` & `git` CLIs)

public struct GitHubRepoSummary: Identifiable, Codable, Equatable, Sendable {
    public var id: String { nameWithOwner }
    public let nameWithOwner: String
    public let owner: String
    public let defaultBranch: String
    public let isPrivate: Bool
    public let isArchived: Bool
    public let description: String
    public let htmlUrl: String
    public let canPush: Bool
    public let updatedAt: String

    public init(
        nameWithOwner: String,
        owner: String? = nil,
        defaultBranch: String = "main",
        isPrivate: Bool = false,
        isArchived: Bool = false,
        description: String = "",
        htmlUrl: String = "",
        canPush: Bool = false,
        updatedAt: String = ""
    ) {
        self.nameWithOwner = nameWithOwner
        self.owner = owner ?? nameWithOwner.split(separator: "/").first.map(String.init) ?? ""
        self.defaultBranch = defaultBranch.isEmpty ? "main" : defaultBranch
        self.isPrivate = isPrivate
        self.isArchived = isArchived
        self.description = description
        self.htmlUrl = htmlUrl.isEmpty ? "https://github.com/\(nameWithOwner)" : htmlUrl
        self.canPush = canPush
        self.updatedAt = updatedAt
    }

    enum CodingKeys: String, CodingKey {
        case nameWithOwner, owner, defaultBranch, isPrivate, isArchived, description, htmlUrl, canPush, updatedAt
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let full = try c.decode(String.self, forKey: .nameWithOwner)
        let decodedOwner = try c.decodeIfPresent(String.self, forKey: .owner)
        let branch = try c.decodeIfPresent(String.self, forKey: .defaultBranch) ?? "main"
        let priv = try c.decodeIfPresent(Bool.self, forKey: .isPrivate) ?? false
        let archived = try c.decodeIfPresent(Bool.self, forKey: .isArchived) ?? false
        let desc = try c.decodeIfPresent(String.self, forKey: .description) ?? ""
        let url = try c.decodeIfPresent(String.self, forKey: .htmlUrl) ?? ""
        let push = try c.decodeIfPresent(Bool.self, forKey: .canPush) ?? false
        let updated = try c.decodeIfPresent(String.self, forKey: .updatedAt) ?? ""
        self.init(
            nameWithOwner: full,
            owner: decodedOwner,
            defaultBranch: branch,
            isPrivate: priv,
            isArchived: archived,
            description: desc,
            htmlUrl: url,
            canPush: push,
            updatedAt: updated
        )
    }
}

public struct GitHubAuthAccount: Identifiable, Codable, Equatable, Sendable {
    public var id: String { login }
    public let login: String
    public let isActive: Bool

    public init(login: String, isActive: Bool) {
        self.login = login
        self.isActive = isActive
    }
}

public struct GitHubOwnerFilter: Identifiable, Equatable, Sendable {
    public var id: String { login.lowercased() }
    public let login: String
    public let count: Int
    public let isPersonal: Bool

    public init(login: String, count: Int, isPersonal: Bool) {
        self.login = login
        self.count = count
        self.isPersonal = isPersonal
    }
}

/// What a sync pull request does to a repository besides changing its token file.
public struct SyncPullRequestPlan: Equatable, Sendable {
    /// The branch the pull request is opened from. The checkout stays on it.
    public let branch: String
    public let title: String
    /// Files the pull request writes next to the token file, sorted by path.
    public let companionFiles: [String]

    public init(branch: String, title: String, companionFiles: [String]) {
        self.branch = branch
        self.title = title
        self.companionFiles = companionFiles
    }
}

public extension DesignSystemModel {
    var syncPullRequestPlan: SyncPullRequestPlan {
        SyncPullRequestPlan(
            branch: "design-sync/\(PathValidator.slugify(id))-v\(PathValidator.slugify(version))",
            title: "feat(design): sync \(name) v\(version)",
            companionFiles: SyncCompanionFile.allCases.map(\.rawValue).sorted()
        )
    }
}

/// Files for a new branch of a repository, and the pull request that carries them.
public struct RepoChangeSet: Equatable, Sendable {
    public let branch: String
    public let title: String
    public let body: String
    /// Each file's path from the repository's root, and its whole new content.
    public let files: [String: String]

    public init(branch: String, title: String, body: String, files: [String: String]) {
        self.branch = branch
        self.title = title
        self.body = body
        self.files = files
    }
}

/// A file every sync pull request writes for coding agents that work in the repository.
enum SyncCompanionFile: String, CaseIterable {
    case designAgent = "DESIGN_AGENT.md"
    case llms = "llms.txt"

    func content(for designSystem: DesignSystemModel, lockSha256: String) -> String {
        switch self {
        case .designAgent:
            return DesignAgentContractGenerator.generateDesignAgentMarkdown(designSystem: designSystem, releaseVersion: designSystem.version, lockSha256: lockSha256)
        case .llms:
            return DesignAgentContractGenerator.generateLLMsTxt(designSystem: designSystem, releaseVersion: designSystem.version, lockSha256: lockSha256)
        }
    }
}

public struct RepoDiffResult: Equatable, Sendable {
    public let fullName: String
    public let changedLines: Int
    public let summary: String
    public let hasChanges: Bool
    public let diffPreview: String

    public init(fullName: String, changedLines: Int, summary: String, hasChanges: Bool, diffPreview: String = "") {
        self.fullName = fullName
        self.changedLines = changedLines
        self.summary = summary
        self.hasChanges = hasChanges
        self.diffPreview = diffPreview
    }
}

public struct GitHubPRSummary: Identifiable, Codable, Equatable, Sendable {
    public var id: Int { number }
    public let number: Int
    public let title: String
    public let url: String
}

public enum GitHubServiceError: Error, LocalizedError, Equatable, Sendable {
    case cliUnavailable(String)
    case unauthenticated(String)
    case policyDenied(String)
    case invalidInput(String)
    case commandFailed(String)

    public var errorDescription: String? {
        switch self {
        case .cliUnavailable(let tool): return "\(tool) CLI is not installed."
        case .unauthenticated(let msg): return "GitHub authentication required: \(msg)"
        case .policyDenied(let msg): return msg
        case .invalidInput(let msg): return msg
        case .commandFailed(let msg): return msg
        }
    }
}

public struct DetectedRepoStack: Equatable, Sendable {
    public let platformTarget: String
    public let displayName: String
    public let syncPath: String
    public let reason: String

    public init(platformTarget: String, displayName: String, syncPath: String, reason: String) {
        self.platformTarget = platformTarget
        self.displayName = displayName
        self.syncPath = syncPath
        self.reason = reason
    }
}

public protocol GitHubServing: Sendable {
    func currentUser() async -> Result<String, GitHubServiceError>
    func listAuthAccounts() async -> [GitHubAuthAccount]
    func switchAuthAccount(login: String) async -> Result<Void, GitHubServiceError>
    func listOrgs() async -> Result<[GitHubOrg], GitHubServiceError>
    func listRepos(owner: String?) async -> Result<[GitHubRepoSummary], GitHubServiceError>
    func cloneRepo(fullName: String, destinationParent: URL) async -> Result<URL, GitHubServiceError>
    func createRepo(
        owner: String,
        name: String,
        description: String,
        isPrivate: Bool,
        cloneParent: URL?,
        policy: ProcessPolicy
    ) async -> Result<(repo: GitHubRepoSummary, localURL: URL?), GitHubServiceError>
    func detectLocalCheckout(for fullName: String) -> URL?
    func detectRepoStack(at repoURL: URL) -> DetectedRepoStack?
    func detectPlatformTarget(at repoURL: URL) -> String?
    func inspectRepoDiff(repo: LinkedRepo, exportedContent: String) -> RepoDiffResult
    func listOpenPRs(fullName: String) async -> Result<[GitHubPRSummary], GitHubServiceError>
    func createSyncPR(
        repo: LinkedRepo,
        designSystem: DesignSystemModel,
        exportedContent: String,
        policy: ProcessPolicy
    ) async -> Result<GitHubPRSummary, GitHubServiceError>
    /// Opens a pull request that holds exactly the files in `patch`.
    func createPatchPR(
        repo: LinkedRepo,
        patch: RepoDriftPatch,
        designSystem: DesignSystemModel,
        policy: ProcessPolicy
    ) async -> Result<GitHubPRSummary, GitHubServiceError>
    /// Writes the change set's files on its branch and opens a pull request. The files must be
    /// the same in the checkout and on the base branch, so the pull request shows what was reviewed.
    func createChangeSetPR(
        repo: LinkedRepo,
        changeSet: RepoChangeSet,
        policy: ProcessPolicy
    ) async -> Result<GitHubPRSummary, GitHubServiceError>
}

public extension GitHubServing {
    func createPatchPR(
        repo: LinkedRepo,
        patch: RepoDriftPatch,
        designSystem: DesignSystemModel,
        policy: ProcessPolicy
    ) async -> Result<GitHubPRSummary, GitHubServiceError> {
        .failure(.commandFailed("This GitHub service can't open patch pull requests."))
    }

    func createChangeSetPR(
        repo: LinkedRepo,
        changeSet: RepoChangeSet,
        policy: ProcessPolicy
    ) async -> Result<GitHubPRSummary, GitHubServiceError> {
        .failure(.commandFailed("This GitHub service can't open pull requests for a set of files."))
    }
}

public struct LiveGitHubService: GitHubServing, Sendable {
    public let processRunner: any ProcessRunning
    public let searchRoots: [URL]

    private static let repoJQ = #".[] | {nameWithOwner: .full_name, owner: .owner.login, defaultBranch: (.default_branch // "main"), isPrivate: .private, isArchived: .archived, description: (.description // ""), htmlUrl: (.html_url // ""), canPush: (.permissions.push // false), updatedAt: (.updated_at // "")}"#
    private static let orgJQ = #".[] | {login: .login}"#

    public init(
        processRunner: any ProcessRunning = LiveProcessRunner(),
        searchRoots: [URL]? = nil
    ) {
        self.processRunner = processRunner
        let home = URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true)
        self.searchRoots = searchRoots ?? [
            home.appendingPathComponent("GitHub", isDirectory: true),
            home.appendingPathComponent("Developer", isDirectory: true),
            home.appendingPathComponent("Projects", isDirectory: true)
        ]
    }

    // MARK: - Auth & Accounts

    public func currentUser() async -> Result<String, GitHubServiceError> {
        guard let gh = processRunner.resolveExecutable("gh") else {
            return .failure(.cliUnavailable("gh"))
        }
        let res = await processRunner.run(executable: gh, args: ["api", "user"], timeoutSeconds: 10)
        guard res.exitCode == 0 else {
            return .failure(.unauthenticated(SecretRedactor.redact(res.stderr.trimmingCharacters(in: .whitespacesAndNewlines))))
        }
        guard let data = res.stdout.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let login = json["login"] as? String, !login.isEmpty else {
            return .failure(.commandFailed("Unable to parse GitHub user response."))
        }
        return .success(login)
    }

    public func listAuthAccounts() async -> [GitHubAuthAccount] {
        guard let gh = processRunner.resolveExecutable("gh") else { return [] }
        let res = await processRunner.run(executable: gh, args: ["auth", "status"], timeoutSeconds: 10)
        let combined = res.stdout + "\n" + res.stderr
        return Self.parseAuthStatusAccounts(from: combined)
    }

    public static func parseAuthStatusAccounts(from output: String) -> [GitHubAuthAccount] {
        var accounts: [GitHubAuthAccount] = []
        var pendingLogin: String? = nil
        var seen = Set<String>()
        let loginRegex = try? NSRegularExpression(pattern: #"account\s+([A-Za-z0-9][A-Za-z0-9_-]{0,63})\b"#)

        func flush(isActive: Bool) {
            guard let login = pendingLogin else { return }
            let key = login.lowercased()
            if !seen.contains(key) {
                seen.insert(key)
                accounts.append(GitHubAuthAccount(login: login, isActive: isActive))
            }
            pendingLogin = nil
        }

        for rawLine in output.split(whereSeparator: \.isNewline) {
            let line = String(rawLine).trimmingCharacters(in: .whitespaces)
            let lower = line.lowercased()
            // Strictly skip credential/token lines.
            if lower.contains("token:") || lower.contains("token scopes:") { continue }
            if lower.contains("logged in to"), let loginRegex {
                flush(isActive: true)
                let ns = NSRange(line.startIndex..<line.endIndex, in: line)
                if let match = loginRegex.firstMatch(in: line, range: ns),
                   let r = Range(match.range(at: 1), in: line) {
                    pendingLogin = String(line[r])
                }
            } else if lower.contains("active account:") {
                let isActive = lower.contains("true")
                flush(isActive: isActive)
            }
        }
        flush(isActive: accounts.isEmpty)
        return accounts
    }

    public func switchAuthAccount(login: String) async -> Result<Void, GitHubServiceError> {
        let trimmed = login.trimmingCharacters(in: .whitespacesAndNewlines)
        guard Self.isValidGitHubLogin(trimmed) else {
            return .failure(.invalidInput("Invalid GitHub account name."))
        }
        guard let gh = processRunner.resolveExecutable("gh") else {
            return .failure(.cliUnavailable("gh"))
        }
        let res = await processRunner.run(executable: gh, args: ["auth", "switch", "--user", trimmed], timeoutSeconds: 15)
        guard res.exitCode == 0 else {
            return .failure(.commandFailed(SecretRedactor.redact(res.stderr.trimmingCharacters(in: .whitespacesAndNewlines))))
        }
        return .success(())
    }

    // MARK: - Orgs & Full Accessible Repository Discovery

    public func listOrgs() async -> Result<[GitHubOrg], GitHubServiceError> {
        guard let gh = processRunner.resolveExecutable("gh") else {
            return .failure(.cliUnavailable("gh"))
        }
        let res = await processRunner.run(
            executable: gh,
            args: ["api", "--paginate", "user/orgs?per_page=100", "--jq", Self.orgJQ],
            timeoutSeconds: 20
        )
        guard res.exitCode == 0 else {
            return .failure(.commandFailed(SecretRedactor.redact(res.stderr.trimmingCharacters(in: .whitespacesAndNewlines))))
        }
        var seen = Set<String>()
        var orgs: [GitHubOrg] = []
        for obj in Self.parseJSONObjectsOrArray(from: res.stdout) {
            guard let login = obj["login"] as? String, !login.isEmpty else { continue }
            let key = login.lowercased()
            guard !seen.contains(key) else { continue }
            seen.insert(key)
            let role = (obj["role"] as? String)?.capitalized ?? "Member"
            orgs.append(GitHubOrg(login: login, canCreateRepos: true, role: role))
        }
        return .success(orgs)
    }

    public func listRepos(owner: String?) async -> Result<[GitHubRepoSummary], GitHubServiceError> {
        guard let gh = processRunner.resolveExecutable("gh") else {
            return .failure(.cliUnavailable("gh"))
        }

        let trimmedOwner = owner?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let res: ProcessResult
        if trimmedOwner.isEmpty {
            res = await processRunner.run(
                executable: gh,
                args: [
                    "api", "--paginate",
                    "user/repos?per_page=100&affiliation=owner,collaborator,organization_member&sort=updated",
                    "--jq", Self.repoJQ
                ],
                timeoutSeconds: 45
            )
        } else {
            guard Self.isValidGitHubLogin(trimmedOwner) else {
                return .failure(.invalidInput("Invalid GitHub owner name."))
            }
            let orgAttempt = await processRunner.run(
                executable: gh,
                args: [
                    "api", "--paginate",
                    "orgs/\(trimmedOwner)/repos?per_page=100&sort=updated",
                    "--jq", Self.repoJQ
                ],
                timeoutSeconds: 45
            )
            if orgAttempt.exitCode == 0 {
                res = orgAttempt
            } else {
                res = await processRunner.run(
                    executable: gh,
                    args: [
                        "api", "--paginate",
                        "users/\(trimmedOwner)/repos?per_page=100&sort=updated",
                        "--jq", Self.repoJQ
                    ],
                    timeoutSeconds: 45
                )
            }
        }

        guard res.exitCode == 0 else {
            return .failure(.commandFailed(SecretRedactor.redact(res.stderr.trimmingCharacters(in: .whitespacesAndNewlines))))
        }
        return .success(Self.parseRepoSummaries(from: res.stdout))
    }

    public static func parseRepoSummaries(from output: String) -> [GitHubRepoSummary] {
        var seen = Set<String>()
        var repos: [GitHubRepoSummary] = []
        for entry in parseJSONObjectsOrArray(from: output) {
            let full = (entry["nameWithOwner"] as? String) ?? (entry["full_name"] as? String) ?? ""
            guard !full.isEmpty else { continue }
            let key = full.lowercased()
            guard !seen.contains(key) else { continue }
            seen.insert(key)

            let ownerObj = entry["owner"] as? [String: Any]
            let owner = (entry["owner"] as? String)
                ?? (ownerObj?["login"] as? String)
                ?? full.split(separator: "/").first.map(String.init)
                ?? ""
            let branchRef = entry["defaultBranchRef"] as? [String: Any]
            let branch = (entry["defaultBranch"] as? String)
                ?? (entry["default_branch"] as? String)
                ?? (branchRef?["name"] as? String)
                ?? "main"
            let priv = (entry["isPrivate"] as? Bool) ?? (entry["private"] as? Bool) ?? false
            let archived = (entry["isArchived"] as? Bool) ?? (entry["archived"] as? Bool) ?? false
            let desc = (entry["description"] as? String) ?? ""
            let htmlUrl = (entry["htmlUrl"] as? String) ?? (entry["html_url"] as? String) ?? "https://github.com/\(full)"
            let perms = entry["permissions"] as? [String: Any]
            let canPush = (entry["canPush"] as? Bool) ?? (perms?["push"] as? Bool) ?? false
            let updatedAt = (entry["updatedAt"] as? String) ?? (entry["updated_at"] as? String) ?? ""

            repos.append(GitHubRepoSummary(
                nameWithOwner: full,
                owner: owner,
                defaultBranch: branch,
                isPrivate: priv,
                isArchived: archived,
                description: desc,
                htmlUrl: htmlUrl,
                canPush: canPush,
                updatedAt: updatedAt
            ))
        }
        return repos
    }

    // MARK: - Clone, Create & Local Detection

    public func cloneRepo(fullName: String, destinationParent: URL) async -> Result<URL, GitHubServiceError> {
        let validated: String
        do {
            validated = try PathValidator.validateRepoFullName(fullName)
        } catch {
            return .failure(.invalidInput(error.localizedDescription))
        }
        let repoName = validated.split(separator: "/").last.map(String.init) ?? validated
        let targetURL = destinationParent.appendingPathComponent(repoName, isDirectory: true)
        guard PathValidator.isContained(child: targetURL, within: destinationParent) else {
            return .failure(.invalidInput("Clone destination escapes selected parent folder."))
        }
        let fm = FileManager.default
        if fm.fileExists(atPath: targetURL.path) {
            if fm.fileExists(atPath: targetURL.appendingPathComponent(".git").path) {
                return .success(targetURL)
            }
            return .failure(.invalidInput("Folder already exists and is not a Git repository: \(targetURL.lastPathComponent)"))
        }
        do {
            try fm.createDirectory(at: destinationParent, withIntermediateDirectories: true)
        } catch {
            return .failure(.commandFailed("Could not create parent folder: \(error.localizedDescription)"))
        }

        // Prefer `gh repo clone` so keyring credentials work seamlessly for private org repos.
        if let gh = processRunner.resolveExecutable("gh") {
            let res = await processRunner.run(
                executable: gh,
                args: ["repo", "clone", validated, targetURL.path],
                timeoutSeconds: 120
            )
            if res.exitCode == 0 {
                return .success(targetURL)
            }
            return .failure(.commandFailed(SecretRedactor.redact(res.stderr.trimmingCharacters(in: .whitespacesAndNewlines))))
        }

        guard let git = processRunner.resolveExecutable("git") else {
            return .failure(.cliUnavailable("gh/git"))
        }
        let cloneURL = "https://github.com/\(validated).git"
        let res = await processRunner.run(
            executable: git,
            args: ["clone", "--", cloneURL, targetURL.path],
            timeoutSeconds: 120
        )
        guard res.exitCode == 0 else {
            return .failure(.commandFailed(SecretRedactor.redact(res.stderr.trimmingCharacters(in: .whitespacesAndNewlines))))
        }
        return .success(targetURL)
    }

    public func createRepo(
        owner: String,
        name: String,
        description: String,
        isPrivate: Bool,
        cloneParent: URL?,
        policy: ProcessPolicy
    ) async -> Result<(repo: GitHubRepoSummary, localURL: URL?), GitHubServiceError> {
        guard !policy.readOnlyDefault && policy.allowStorageSync else {
            return .failure(.policyDenied("Creating repositories requires enabling Storage Sync in Settings → CLI / MCP & Audit."))
        }
        let cleanOwner = owner.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let validated: String
        do {
            validated = try PathValidator.validateRepoFullName("\(cleanOwner)/\(cleanName)")
        } catch {
            return .failure(.invalidInput(error.localizedDescription))
        }
        guard let gh = processRunner.resolveExecutable("gh") else {
            return .failure(.cliUnavailable("gh"))
        }

        var args = ["repo", "create", validated, isPrivate ? "--private" : "--public"]
        let desc = description.trimmingCharacters(in: .whitespacesAndNewlines)
        if !desc.isEmpty {
            args.append(contentsOf: ["--description", desc])
        }
        let res = await processRunner.run(executable: gh, args: args, timeoutSeconds: 30)
        guard res.exitCode == 0 else {
            return .failure(.commandFailed(SecretRedactor.redact(res.stderr.trimmingCharacters(in: .whitespacesAndNewlines))))
        }

        var clonedURL: URL? = nil
        if let parent = cloneParent {
            switch await cloneRepo(fullName: validated, destinationParent: parent) {
            case .success(let url):
                clonedURL = url
            case .failure(let err):
                return .failure(err)
            }
        }
        let summary = GitHubRepoSummary(
            nameWithOwner: validated,
            owner: cleanOwner,
            defaultBranch: "main",
            isPrivate: isPrivate,
            description: desc,
            htmlUrl: "https://github.com/\(validated)",
            canPush: true
        )
        return .success((repo: summary, localURL: clonedURL))
    }

    public func detectLocalCheckout(for fullName: String) -> URL? {
        guard let validated = try? PathValidator.validateRepoFullName(fullName) else { return nil }
        let parts = validated.split(separator: "/").map(String.init)
        guard parts.count == 2 else { return nil }
        let owner = parts[0]
        let ownerLower = owner.lowercased()
        let repo = parts[1]
        let fm = FileManager.default
        let needle = "\(ownerLower)/\(repo.lowercased())"

        var candidates: [URL] = []
        for root in searchRoots {
            candidates.append(root.appendingPathComponent(ownerLower, isDirectory: true).appendingPathComponent(repo, isDirectory: true))
            if owner != ownerLower {
                candidates.append(root.appendingPathComponent(owner, isDirectory: true).appendingPathComponent(repo, isDirectory: true))
            }
            candidates.append(root.appendingPathComponent(repo, isDirectory: true))
        }

        for candidate in candidates {
            let dotGit = candidate.appendingPathComponent(".git")
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: dotGit.path, isDirectory: &isDir) else { continue }
            let configURL: URL?
            if isDir.boolValue {
                configURL = dotGit.appendingPathComponent("config")
            } else if let ptr = try? String(contentsOf: dotGit, encoding: .utf8),
                      ptr.hasPrefix("gitdir:") {
                let raw = ptr.replacingOccurrences(of: "gitdir:", with: "").trimmingCharacters(in: .whitespacesAndNewlines)
                let gitDir = raw.hasPrefix("/") ? URL(fileURLWithPath: raw) : candidate.appendingPathComponent(raw)
                configURL = gitDir.appendingPathComponent("config")
            } else {
                configURL = nil
            }
            if let cfg = configURL,
               let text = try? String(contentsOf: cfg, encoding: .utf8).lowercased(),
               text.contains("github.com/\(needle)") || text.contains("github.com:\(needle)") {
                return candidate.standardizedFileURL
            }
        }
        return nil
    }

    public func detectRepoStack(at repoURL: URL) -> DetectedRepoStack? {
        let fm = FileManager.default
        let exists: (String) -> Bool = { fm.fileExists(atPath: repoURL.appendingPathComponent($0).path) }
        let rootEntries = (try? fm.contentsOfDirectory(atPath: repoURL.path)) ?? []

        if exists("workspace.ferro") {
            return DetectedRepoStack(platformTarget: "ferro-ui", displayName: "Ferro", syncPath: "src/ui/themes.ferro", reason: "workspace.ferro")
        }
        if exists("Package.swift") {
            return DetectedRepoStack(platformTarget: "macos-swiftui", displayName: "SwiftUI", syncPath: "Sources/DesignTokens.swift", reason: "Package.swift")
        }
        if rootEntries.contains(where: { $0.hasSuffix(".xcodeproj") || $0.hasSuffix(".xcworkspace") }) {
            return DetectedRepoStack(platformTarget: "macos-swiftui", displayName: "SwiftUI", syncPath: "Sources/DesignTokens.swift", reason: "Xcode project")
        }
        if exists("package.json"),
           let data = try? Data(contentsOf: repoURL.appendingPathComponent("package.json")),
           let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            let deps = (json["dependencies"] as? [String: Any]) ?? [:]
            let devDeps = (json["devDependencies"] as? [String: Any]) ?? [:]
            let allDeps = Set(deps.keys.map { $0.lowercased() }).union(devDeps.keys.map { $0.lowercased() })
            if allDeps.contains("tailwindcss") {
                let syncPath = exists("src/styles/tokens.css") ? "src/styles/tokens.css" : "src/theme/tokens.css"
                return DetectedRepoStack(platformTarget: "tailwind-v4", displayName: "Tailwind", syncPath: syncPath, reason: "package.json (tailwindcss)")
            }
            if let fw = ["next", "react", "vite", "vue", "svelte", "astro"].first(where: { allDeps.contains($0) }) {
                return DetectedRepoStack(platformTarget: "web-react", displayName: "Web", syncPath: "src/theme/tokens.css", reason: "package.json (\(fw))")
            }
            if exists("index.html") {
                return DetectedRepoStack(platformTarget: "web-react", displayName: "Web", syncPath: "tokens.css", reason: "index.html")
            }
        }
        if exists("Package.appxmanifest") || rootEntries.contains(where: { $0.hasSuffix(".csproj") || $0.hasSuffix(".sln") }) {
            return DetectedRepoStack(platformTarget: "windows-winui3", displayName: "WinUI 3", syncPath: "Themes/DesignTokens.xaml", reason: ".NET / WinUI")
        }
        if exists("meson.build") {
            return DetectedRepoStack(platformTarget: "linux-gtk4", displayName: "GTK4", syncPath: "styles/tokens.css", reason: "meson.build")
        }
        if exists("Cargo.toml"),
           let cargo = try? String(contentsOf: repoURL.appendingPathComponent("Cargo.toml"), encoding: .utf8).lowercased(),
           cargo.contains("gtk4") || cargo.contains("libadwaita") || cargo.contains("relm4") {
            return DetectedRepoStack(platformTarget: "linux-gtk4", displayName: "GTK4", syncPath: "styles/tokens.css", reason: "Cargo.toml (GTK4)")
        }
        if exists("pubspec.yaml") {
            return DetectedRepoStack(platformTarget: "ios-android", displayName: "Mobile", syncPath: "design/tokens.json", reason: "pubspec.yaml")
        }
        if exists("build.gradle") || exists("build.gradle.kts") || exists("android/build.gradle") || exists("android/build.gradle.kts") {
            return DetectedRepoStack(platformTarget: "ios-android", displayName: "Mobile", syncPath: "design/tokens.json", reason: "Gradle")
        }
        if exists("index.html") {
            return DetectedRepoStack(platformTarget: "web-react", displayName: "Web", syncPath: "tokens.css", reason: "index.html")
        }
        return nil
    }

    public func detectPlatformTarget(at repoURL: URL) -> String? {
        detectRepoStack(at: repoURL)?.platformTarget
    }

    // MARK: - Diff Preview, Open PRs & Hardened Sync PR

    public func inspectRepoDiff(repo: LinkedRepo, exportedContent: String) -> RepoDiffResult {
        guard let localPath = repo.localPath, !localPath.isEmpty else {
            return RepoDiffResult(fullName: repo.fullName, changedLines: 0, summary: "Not cloned", hasChanges: false, diffPreview: "")
        }
        guard !repo.platformTarget.isEmpty && repo.platformTarget != "undetected" && !repo.syncPath.isEmpty else {
            return RepoDiffResult(fullName: repo.fullName, changedLines: 0, summary: "Stack undetected", hasChanges: false, diffPreview: "")
        }
        let rootURL = URL(fileURLWithPath: localPath, isDirectory: true)
        let fileURL = rootURL.appendingPathComponent(repo.syncPath)
        guard PathValidator.isContained(child: fileURL, within: rootURL) else {
            return RepoDiffResult(fullName: repo.fullName, changedLines: 0, summary: "Invalid sync path", hasChanges: false, diffPreview: "")
        }
        let newLines = exportedContent.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        guard let existingData = try? Data(contentsOf: fileURL) else {
            let previewLines = (["--- /dev/null", "+++ b/\(repo.syncPath)"] + newLines.prefix(120).map { "+\($0)" })
            let extra = newLines.count > 120 ? "\n... (\(newLines.count - 120) more lines)" : ""
            return RepoDiffResult(
                fullName: repo.fullName,
                changedLines: newLines.count,
                summary: "New file (+\(newLines.count))",
                hasChanges: true,
                diffPreview: previewLines.joined(separator: "\n") + extra
            )
        }
        let existing = String(decoding: existingData, as: UTF8.self)
        if existing == exportedContent {
            return RepoDiffResult(fullName: repo.fullName, changedLines: 0, summary: "In Sync", hasChanges: false, diffPreview: "")
        }
        let preview = UnifiedDiff.make(path: repo.syncPath, old: existing, new: exportedContent)
        let changed = UnifiedDiff.changeCount(in: preview)
        let shown = preview.split(separator: "\n", omittingEmptySubsequences: false)
        return RepoDiffResult(
            fullName: repo.fullName,
            changedLines: changed,
            summary: "\(changed) diff\(changed == 1 ? "" : "s")",
            hasChanges: true,
            diffPreview: shown.count > 400
                ? shown.prefix(400).joined(separator: "\n") + "\n... (\(shown.count - 400) more lines)"
                : preview
        )
    }

    public func listOpenPRs(fullName: String) async -> Result<[GitHubPRSummary], GitHubServiceError> {
        let validated: String
        do {
            validated = try PathValidator.validateRepoFullName(fullName)
        } catch {
            return .failure(.invalidInput(error.localizedDescription))
        }
        guard let gh = processRunner.resolveExecutable("gh") else {
            return .failure(.cliUnavailable("gh"))
        }
        let res = await processRunner.run(
            executable: gh,
            args: ["pr", "list", "--repo", validated, "--state", "open", "--limit", "10", "--json", "number,title,url"],
            timeoutSeconds: 15
        )
        guard res.exitCode == 0 else {
            return .failure(.commandFailed(SecretRedactor.redact(res.stderr.trimmingCharacters(in: .whitespacesAndNewlines))))
        }
        let prs = Self.parseJSONObjectsOrArray(from: res.stdout).compactMap { entry -> GitHubPRSummary? in
            guard let num = entry["number"] as? Int,
                  let title = entry["title"] as? String,
                  let url = entry["url"] as? String else { return nil }
            return GitHubPRSummary(number: num, title: title, url: url)
        }
        return .success(prs)
    }

    public func createSyncPR(
        repo: LinkedRepo,
        designSystem: DesignSystemModel,
        exportedContent: String,
        policy: ProcessPolicy
    ) async -> Result<GitHubPRSummary, GitHubServiceError> {
        guard !policy.readOnlyDefault && policy.allowStorageSync else {
            return .failure(.policyDenied("Sync PRs require enabling Storage Sync in Settings → CLI / MCP & Audit."))
        }
        guard let localPath = repo.localPath, !localPath.isEmpty else {
            return .failure(.invalidInput("Repository \(repo.fullName) is not cloned locally."))
        }
        guard !repo.platformTarget.isEmpty && repo.platformTarget != "undetected" && !repo.syncPath.isEmpty else {
            return .failure(.invalidInput("Could not automatically detect runtime/build system for \(repo.fullName)."))
        }
        let diff = inspectRepoDiff(repo: repo, exportedContent: exportedContent)
        guard diff.hasChanges else {
            return .failure(.invalidInput("Repository \(repo.fullName) is already in sync with \(designSystem.name)."))
        }
        let lockSha = designSystem.computeLockSha256()
        let plan = designSystem.syncPullRequestPlan
        var files = [repo.syncPath: exportedContent]
        for file in SyncCompanionFile.allCases {
            files[file.rawValue] = file.content(for: designSystem, lockSha256: lockSha)
        }
        return await publish(
            files: files,
            to: repo,
            localPath: localPath,
            branch: plan.branch,
            title: plan.title,
            body: "Automated design system sync from Ferro Designer (`\(designSystem.id)@\(designSystem.version)`, lock `\(lockSha)`).",
            // The token file keeps the checkout's layout. The two generated files do not depend on it.
            builtFromCheckout: [repo.syncPath]
        )
    }

    public func createPatchPR(
        repo: LinkedRepo,
        patch: RepoDriftPatch,
        designSystem: DesignSystemModel,
        policy: ProcessPolicy
    ) async -> Result<GitHubPRSummary, GitHubServiceError> {
        guard !policy.readOnlyDefault && policy.allowStorageSync else {
            return .failure(.policyDenied("Sync PRs require enabling Storage Sync in Settings → CLI / MCP & Audit."))
        }
        guard let localPath = repo.localPath, !localPath.isEmpty else {
            return .failure(.invalidInput("Repository \(repo.fullName) is not cloned locally."))
        }
        guard !patch.fileReplacements.isEmpty else {
            return .failure(.invalidInput("The patch for \(repo.fullName) changes no files."))
        }
        // One branch per patch content, so a different patch never overwrites this one.
        let identity = patch.fileReplacements.sorted { $0.key < $1.key }.map { "\($0.key)\0\($0.value)" }.joined(separator: "\0")
        let digest = SHA256.hash(data: Data(identity.utf8)).prefix(4).map { String(format: "%02x", $0) }.joined()
        let paths = patch.fileReplacements.keys.sorted().map { "- `\($0)`" }.joined(separator: "\n")
        return await publish(
            files: patch.fileReplacements,
            to: repo,
            localPath: localPath,
            branch: "design-fix/\(PathValidator.slugify(designSystem.id))-\(digest)",
            title: "fix(design): align with \(designSystem.name) v\(designSystem.version)",
            body: "Targeted design fixes from Ferro Designer (`\(designSystem.id)@\(designSystem.version)`).\n\n\(paths)",
            builtFromCheckout: Set(patch.fileReplacements.keys)
        )
    }

    public func createChangeSetPR(
        repo: LinkedRepo,
        changeSet: RepoChangeSet,
        policy: ProcessPolicy
    ) async -> Result<GitHubPRSummary, GitHubServiceError> {
        guard !policy.readOnlyDefault && policy.allowStorageSync else {
            return .failure(.policyDenied("Pull requests require enabling Storage Sync in Settings → CLI / MCP & Audit."))
        }
        guard let localPath = repo.localPath, !localPath.isEmpty else {
            return .failure(.invalidInput("Repository \(repo.fullName) is not cloned locally."))
        }
        guard !changeSet.files.isEmpty else {
            return .failure(.invalidInput("The change set for \(repo.fullName) has no files."))
        }
        return await publish(
            files: changeSet.files,
            to: repo,
            localPath: localPath,
            branch: changeSet.branch,
            title: changeSet.title,
            body: changeSet.body,
            // The person reviewed each file against the checkout's copy.
            builtFromCheckout: Set(changeSet.files.keys)
        )
    }

    /// Writes `files` on a fresh branch from the base branch, pushes it and opens a pull request.
    /// An attempt that fails before the branch reaches the remote leaves the checkout as it was.
    /// - Parameter builtFromCheckout: Files whose new content was made from the checkout's copy.
    ///   The base branch must hold the same copy, or publishing would undo someone else's work.
    private func publish(
        files: [String: String],
        to repo: LinkedRepo,
        localPath: String,
        branch: String,
        title: String,
        body: String,
        builtFromCheckout: Set<String>
    ) async -> Result<GitHubPRSummary, GitHubServiceError> {
        let validatedRepo: String
        do {
            validatedRepo = try PathValidator.validateRepoFullName(repo.fullName)
        } catch {
            return .failure(.invalidInput(error.localizedDescription))
        }
        guard let git = processRunner.resolveExecutable("git") else {
            return .failure(.cliUnavailable("git"))
        }
        guard let gh = processRunner.resolveExecutable("gh") else {
            return .failure(.cliUnavailable("gh"))
        }

        let repoURL = URL(fileURLWithPath: localPath, isDirectory: true)
        for path in files.keys where !PathValidator.isContained(child: repoURL.appendingPathComponent(path), within: repoURL) {
            return .failure(.invalidInput("\(path) escapes repository root."))
        }

        // A failed attempt is undone with a hard reset, which is only safe on a tree known to be clean.
        let status = await processRunner.run(executable: git, args: ["status", "--porcelain"], cwd: repoURL, timeoutSeconds: 10)
        guard status.exitCode == 0 else {
            return .failure(.commandFailed(SecretRedactor.redact(status.stderr.trimmingCharacters(in: .whitespacesAndNewlines))))
        }
        guard status.stdout.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return .failure(.invalidInput("Working tree has uncommitted changes. Commit or stash them before creating a Sync PR."))
        }

        var baseBranch = repo.defaultBranch?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if baseBranch.isEmpty {
            let sym = await processRunner.run(executable: git, args: ["symbolic-ref", "--short", "refs/remotes/origin/HEAD"], cwd: repoURL, timeoutSeconds: 10)
            let ref = sym.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
            if sym.exitCode == 0 && ref.hasPrefix("origin/") {
                baseBranch = String(ref.dropFirst("origin/".count))
            } else {
                baseBranch = "main"
            }
        }

        func currentContents() -> [String: Data] {
            builtFromCheckout.reduce(into: [:]) { $0[$1] = try? Data(contentsOf: repoURL.appendingPathComponent($1)) }
        }
        let contentsBefore = currentContents()

        func gitOutput(_ args: String...) async -> String? {
            let result = await processRunner.run(executable: git, args: args, cwd: repoURL, timeoutSeconds: 10)
            let text = result.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
            return result.exitCode == 0 && !text.isEmpty ? text : nil
        }
        // Where the checkout is now: its branch, or its commit when no branch is checked out.
        let start = await gitOutput("symbolic-ref", "--short", "-q", "HEAD")
        let startCommit = await gitOutput("rev-parse", "--verify", "-q", "HEAD")
        let branchExisted = await gitOutput("rev-parse", "--verify", "-q", "refs/heads/\(branch)") != nil

        _ = await processRunner.run(executable: git, args: ["fetch", "origin", baseBranch], cwd: repoURL, timeoutSeconds: 30)
        let checkoutRemote = await processRunner.run(executable: git, args: ["checkout", "-B", branch, "origin/\(baseBranch)"], cwd: repoURL, timeoutSeconds: 15)
        if checkoutRemote.exitCode != 0 {
            let checkoutLocal = await processRunner.run(executable: git, args: ["checkout", "-B", branch], cwd: repoURL, timeoutSeconds: 15)
            guard checkoutLocal.exitCode == 0 else {
                return .failure(.commandFailed(SecretRedactor.redact(checkoutLocal.stderr)))
            }
        }

        let created = files.keys.filter { !FileManager.default.fileExists(atPath: repoURL.appendingPathComponent($0).path) }

        /// Undoes an attempt that did not reach the remote: the files it wrote, the switch to the
        /// new branch, and the branch itself. The working tree was clean when the attempt began,
        /// so every change in it is this attempt's.
        func abandon(_ error: GitHubServiceError) async -> Result<GitHubPRSummary, GitHubServiceError> {
            _ = await processRunner.run(executable: git, args: ["reset", "-q", "--hard"], cwd: repoURL, timeoutSeconds: 15)
            for path in created {
                try? FileManager.default.removeItem(at: repoURL.appendingPathComponent(path))
            }
            if let origin = start ?? startCommit, origin != branch {
                let back = await processRunner.run(executable: git, args: ["checkout", "-q", origin], cwd: repoURL, timeoutSeconds: 15)
                if back.exitCode == 0 && !branchExisted {
                    _ = await processRunner.run(executable: git, args: ["branch", "-q", "-D", branch], cwd: repoURL, timeoutSeconds: 15)
                }
            }
            return .failure(error)
        }

        if currentContents() != contentsBefore {
            return await abandon(.invalidInput("The checkout differs from origin/\(baseBranch) in the files to change. Update the checkout, then try again."))
        }

        for (path, content) in files {
            let target = repoURL.appendingPathComponent(path)
            do {
                try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
                try Data(content.utf8).write(to: target, options: .atomic)
            } catch {
                return await abandon(.commandFailed("Failed to write \(path): \(error.localizedDescription)"))
            }
        }

        let add = await processRunner.run(executable: git, args: ["add", "--"] + files.keys.sorted(), cwd: repoURL, timeoutSeconds: 15)
        guard add.exitCode == 0 else { return await abandon(.commandFailed(SecretRedactor.redact(add.stderr))) }

        let commit = await processRunner.run(executable: git, args: ["commit", "-m", title], cwd: repoURL, timeoutSeconds: 15)
        guard commit.exitCode == 0 else {
            let reason = commit.stderr.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? commit.stdout : commit.stderr
            return await abandon(.commandFailed(SecretRedactor.redact(reason)))
        }

        let push = await processRunner.run(executable: git, args: ["push", "-u", "origin", branch], cwd: repoURL, timeoutSeconds: 60)
        guard push.exitCode == 0 else { return await abandon(.commandFailed(SecretRedactor.redact(push.stderr))) }

        let prRes = await processRunner.run(
            executable: gh,
            args: [
                "pr", "create",
                "--repo", validatedRepo,
                "--base", baseBranch,
                "--head", branch,
                "--title", title,
                "--body", body
            ],
            cwd: repoURL,
            timeoutSeconds: 30
        )
        if prRes.exitCode != 0 {
            let errLower = prRes.stderr.lowercased()
            if errLower.contains("already exists") {
                let existing = await processRunner.run(
                    executable: gh,
                    args: ["pr", "view", branch, "--repo", validatedRepo, "--json", "number,title,url"],
                    cwd: repoURL,
                    timeoutSeconds: 15
                )
                if existing.exitCode == 0,
                   let obj = Self.parseJSONObjectsOrArray(from: existing.stdout).first,
                   let num = obj["number"] as? Int,
                   let title = obj["title"] as? String,
                   let url = obj["url"] as? String {
                    return .success(GitHubPRSummary(number: num, title: title, url: url))
                }
            }
            return .failure(.commandFailed(SecretRedactor.redact(prRes.stderr.trimmingCharacters(in: .whitespacesAndNewlines))))
        }
        let urlStr = prRes.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        let prNum = Int(urlStr.split(separator: "/").last ?? "") ?? 0
        return .success(GitHubPRSummary(number: prNum, title: title, url: urlStr))
    }

    // MARK: - Helpers

    public static func isValidGitHubLogin(_ login: String) -> Bool {
        let range = NSRange(login.startIndex..<login.endIndex, in: login)
        let regex = try? NSRegularExpression(pattern: #"^[A-Za-z0-9][A-Za-z0-9_-]{0,63}$"#)
        return regex?.firstMatch(in: login, range: range) != nil
    }

    static func parseJSONObjectsOrArray(from raw: String) -> [[String: Any]] {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        if trimmed.hasPrefix("["),
           let data = trimmed.data(using: .utf8),
           let arr = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] {
            return arr
        }
        var results: [[String: Any]] = []
        for line in trimmed.split(whereSeparator: \.isNewline) {
            let s = String(line).trimmingCharacters(in: .whitespaces)
            guard s.hasPrefix("{"),
                  let data = s.data(using: .utf8),
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { continue }
            results.append(obj)
        }
        return results
    }
}

// MARK: - Live Target Exporter (Compiles Real DesignSystemModel Tokens)

public extension DesignSystemModel {
    /// The token file a repository gets when it has none. A repository that has one keeps its
    /// layout: see `tokenFileSync(for:)`.
    func expectedTokenFileContent(platformTarget: String, syncPath: String) -> String {
        let ext = URL(fileURLWithPath: syncPath).pathExtension.lowercased()
        switch ext {
        case "css", "scss":
            return platformTarget == "tailwind-v4" ? exportTarget("tailwind-v4") : exportTarget("web-react")
        case "swift":
            return exportTarget("swiftui")
        case "xaml":
            return exportTarget("windows-winui3")
        case "ferro":
            return exportTarget("ferro-ui")
        default:
            return exportTarget(platformTarget)
        }
    }

    /// The formats that `export_bundle` offers.
    static let exportFormats = [
        "ferro-ui", "dtcg-json", "dtcg-2025", "web-css", "llms-txt", "design-agent-md", "tailwind-v4", "react-ts", "swiftui", "three-3d", "html-pdf",
        "widget-catalog"
    ]

    func exportTarget(_ target: String) -> String {
        let canvas = resolvedColorHex(named: "color.canvas", fallback: "#0b0d12")
        let surface = resolvedColorHex(named: "color.surface", fallback: "#131720")
        let text = resolvedColorHex(named: "color.text.primary", fallback: "#f1f5f9")
        let accent = resolvedColorHex(named: "color.accent", fallback: "#dc2626")

        switch target {
        case "dtcg-json":
            return dtcgJSON()
        case "dtcg-2025":
            return exportDTCG2025JSON()
        case "llms-txt":
            return DesignAgentContractGenerator.generateLLMsTxt(designSystem: self)
        case "design-agent-md":
            return DesignAgentContractGenerator.generateDesignAgentMarkdown(designSystem: self)
        case "tailwind-v4":
            var lines = ["@import \"tailwindcss\";", "@theme {"]
            lines.append(contentsOf: cssCustomPropertyDeclarations())
            lines.append("}")
            return lines.joined(separator: "\n") + "\n"
        case "react-ts", "linux-gtk4", "web-react":
            var lines = [":root {"]
            lines.append(contentsOf: cssCustomPropertyDeclarations())
            lines.append("}")
            return lines.joined(separator: "\n") + "\n"
        case "web-css":
            return StudioCommandExecutor.generateWebCSS(for: self)
        case "swiftui", "macos-swiftui":
            var lines = ["// Generated by Ferro Designer for \(name) v\(version)", "import SwiftUI", "", "public enum DesignTokens {"]
            for tok in tokens {
                let swiftName = tok.name.split(separator: ".").enumerated().map { idx, part in
                    idx == 0 ? String(part) : part.capitalized
                }.joined()
                let resolved = tok.dtcgType == "color" ? resolvedColorHex(named: tok.name, fallback: tok.value) : tok.value
                lines.append("    public static let \(swiftName) = \"\(resolved)\"")
            }
            lines.append("}")
            return lines.joined(separator: "\n") + "\n"
        case "windows-winui3":
            var lines = ["<ResourceDictionary xmlns=\"http://schemas.microsoft.com/winfx/2006/xaml/presentation\">"]
            for tok in tokens where tok.dtcgType == "color" {
                let key = tok.name.replacingOccurrences(of: ".", with: "_")
                lines.append("  <Color x:Key=\"\(key)\">\(resolvedColorHex(named: tok.name, fallback: tok.value))</Color>")
            }
            lines.append("</ResourceDictionary>")
            return lines.joined(separator: "\n") + "\n"
        case "ferro-ui":
            return ferroUIThemeSource()
        case "three-3d":
            let payload: [String: String] = [
                "design_system": "\(id)@\(version)",
                "canvas": canvas,
                "surface": surface,
                "accent": accent,
                "text": text
            ]
            let data = (try? JSONSerialization.data(withJSONObject: payload, options: [.prettyPrinted, .sortedKeys])) ?? Data("{}".utf8)
            return String(decoding: data, as: UTF8.self) + "\n"
        case "html-pdf":
            return """
            <!doctype html><html><head><meta charset="utf-8"><title>\(name) v\(version)</title></head>
            <body style="background:\(canvas);color:\(text);font-family:-apple-system,sans-serif;padding:32px">
            <h1>\(name) v\(version)</h1>
            <p>Lock: \(computeLockSha256().prefix(16))</p>
            </body></html>
            """
        case "widget-catalog":
            let mappedComponents: [[String: String]] = components.map { spec in
                let ctrl = FerroUIControlMapper.controlId(for: spec)
                var row: [String: String] = [
                    "name": spec.name,
                    "group": spec.group,
                    "tier": spec.tierLabel,
                    "ferro_ui_control": ctrl
                ]
                if let dsID = FerroUIControlMapper.dsCatalogId(forControlId: ctrl) {
                    row["ds_catalog_id"] = dsID
                }
                return row
            }
            let dsCatalogIDs = Array(Set(components.compactMap { FerroUIControlMapper.dsCatalogId(for: $0) })).sorted()
            let payload: [String: Any] = [
                "schema_version": 1,
                "design_system": "\(id)@\(version)",
                "prefers_square_geometry": prefersSquareGeometry,
                "default_is_light": isDefaultLight,
                "lock_sha256": computeLockSha256(),
                "tokens_count": tokens.count,
                "components": components.map(\.name),
                "ds_catalog_ids": dsCatalogIDs,
                "component_mappings": mappedComponents
            ]
            let data = (try? JSONSerialization.data(withJSONObject: payload, options: [.prettyPrinted, .sortedKeys])) ?? Data("{}".utf8)
            return String(decoding: data, as: UTF8.self) + "\n"
        default:
            return dtcgJSON()
        }
    }

    private func cssCustomPropertyDeclarations() -> [String] {
        var declaredCSSNames = Set<String>()
        var order: [String] = []
        var values: [String: String] = [:]

        for tok in tokens {
            let cssName = "--" + tok.name.replacingOccurrences(of: ".", with: "-")
            // The first token of a name is the one the app resolves everywhere else.
            guard values[cssName] == nil else { continue }
            declaredCSSNames.insert(cssName)
            order.append(cssName)
            let raw = tok.value.trimmingCharacters(in: .whitespacesAndNewlines)
            if raw.hasPrefix("{"), raw.hasSuffix("}") {
                let ref = String(raw.dropFirst().dropLast()).trimmingCharacters(in: .whitespacesAndNewlines)
                let refCSS = "--" + ref.replacingOccurrences(of: ".", with: "-")
                if declaredCSSNames.contains(refCSS) || tokens.contains(where: { $0.name == ref }) {
                    values[cssName] = "var(\(refCSS))"
                } else {
                    values[cssName] = resolvedTokenValue(named: tok.name, fallback: raw)
                        .replacingOccurrences(of: "{", with: "")
                        .replacingOccurrences(of: "}", with: "")
                }
            } else {
                values[cssName] = raw
                    .replacingOccurrences(of: "{", with: "")
                    .replacingOccurrences(of: "}", with: "")
            }
        }

        return order.compactMap { name in
            guard let val = values[name] else { return nil }
            return "  \(name): \(val);"
        }
    }
}

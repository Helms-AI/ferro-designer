import Foundation

// MARK: - Live GitHub Service (via authenticated `gh` & `git` CLIs)

public struct GitHubRepoSummary: Identifiable, Codable, Equatable, Sendable {
    public var id: String { nameWithOwner }
    public let nameWithOwner: String
    public let defaultBranch: String
    public let isPrivate: Bool

    public init(nameWithOwner: String, defaultBranch: String = "main", isPrivate: Bool = false) {
        self.nameWithOwner = nameWithOwner
        self.defaultBranch = defaultBranch
        self.isPrivate = isPrivate
    }
}

public struct RepoDiffResult: Equatable, Sendable {
    public let fullName: String
    public let changedLines: Int
    public let summary: String
    public let hasChanges: Bool

    public init(fullName: String, changedLines: Int, summary: String, hasChanges: Bool) {
        self.fullName = fullName
        self.changedLines = changedLines
        self.summary = summary
        self.hasChanges = hasChanges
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

public protocol GitHubServing: Sendable {
    func currentUser() async -> Result<String, GitHubServiceError>
    func listOrgs() async -> Result<[GitHubOrg], GitHubServiceError>
    func listRepos(owner: String?) async -> Result<[GitHubRepoSummary], GitHubServiceError>
    func cloneRepo(fullName: String, destinationParent: URL) async -> Result<URL, GitHubServiceError>
    func inspectRepoDiff(repo: LinkedRepo, exportedContent: String) -> RepoDiffResult
    func listOpenPRs(fullName: String) async -> Result<[GitHubPRSummary], GitHubServiceError>
    func createSyncPR(
        repo: LinkedRepo,
        designSystem: DesignSystemModel,
        exportedContent: String,
        policy: ProcessPolicy
    ) async -> Result<GitHubPRSummary, GitHubServiceError>
}

public struct LiveGitHubService: GitHubServing, Sendable {
    public let processRunner: any ProcessRunning

    public init(processRunner: any ProcessRunning = LiveProcessRunner()) {
        self.processRunner = processRunner
    }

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

    public func listOrgs() async -> Result<[GitHubOrg], GitHubServiceError> {
        guard let gh = processRunner.resolveExecutable("gh") else {
            return .failure(.cliUnavailable("gh"))
        }
        let res = await processRunner.run(executable: gh, args: ["api", "user/orgs"], timeoutSeconds: 10)
        guard res.exitCode == 0 else {
            return .failure(.commandFailed(SecretRedactor.redact(res.stderr.trimmingCharacters(in: .whitespacesAndNewlines))))
        }
        guard let data = res.stdout.data(using: .utf8),
              let arr = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else {
            return .success([])
        }
        let orgs = arr.compactMap { entry -> GitHubOrg? in
            guard let login = entry["login"] as? String, !login.isEmpty else { return nil }
            let role = (entry["role"] as? String)?.capitalized ?? "Member"
            return GitHubOrg(login: login, canCreateRepos: true, role: role)
        }
        return .success(orgs)
    }

    public func listRepos(owner: String?) async -> Result<[GitHubRepoSummary], GitHubServiceError> {
        guard let gh = processRunner.resolveExecutable("gh") else {
            return .failure(.cliUnavailable("gh"))
        }
        var args = ["repo", "list"]
        if let owner, !owner.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            args.append(owner.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        args.append(contentsOf: ["--limit", "50", "--json", "nameWithOwner,defaultBranchRef,isPrivate"])
        let res = await processRunner.run(executable: gh, args: args, timeoutSeconds: 15)
        guard res.exitCode == 0 else {
            return .failure(.commandFailed(SecretRedactor.redact(res.stderr.trimmingCharacters(in: .whitespacesAndNewlines))))
        }
        guard let data = res.stdout.data(using: .utf8),
              let arr = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else {
            return .success([])
        }
        let repos = arr.compactMap { entry -> GitHubRepoSummary? in
            guard let name = entry["nameWithOwner"] as? String, !name.isEmpty else { return nil }
            let branchRef = entry["defaultBranchRef"] as? [String: Any]
            let branch = (branchRef?["name"] as? String) ?? "main"
            let priv = (entry["isPrivate"] as? Bool) ?? false
            return GitHubRepoSummary(nameWithOwner: name, defaultBranch: branch, isPrivate: priv)
        }
        return .success(repos)
    }

    public func cloneRepo(fullName: String, destinationParent: URL) async -> Result<URL, GitHubServiceError> {
        let validated: String
        do {
            validated = try PathValidator.validateRepoFullName(fullName)
        } catch {
            return .failure(.invalidInput(error.localizedDescription))
        }
        guard let git = processRunner.resolveExecutable("git") else {
            return .failure(.cliUnavailable("git"))
        }
        let repoName = validated.split(separator: "/").last.map(String.init) ?? validated
        let targetURL = destinationParent.appendingPathComponent(repoName, isDirectory: true)
        guard PathValidator.isContained(child: targetURL, within: destinationParent) else {
            return .failure(.invalidInput("Clone destination escapes selected parent folder."))
        }
        if FileManager.default.fileExists(atPath: targetURL.path) {
            return .success(targetURL)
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

    public func inspectRepoDiff(repo: LinkedRepo, exportedContent: String) -> RepoDiffResult {
        guard let localPath = repo.localPath, !localPath.isEmpty else {
            return RepoDiffResult(fullName: repo.fullName, changedLines: 0, summary: "Not cloned locally", hasChanges: false)
        }
        let rootURL = URL(fileURLWithPath: localPath, isDirectory: true)
        let fileURL = rootURL.appendingPathComponent(repo.syncPath)
        guard PathValidator.isContained(child: fileURL, within: rootURL) else {
            return RepoDiffResult(fullName: repo.fullName, changedLines: 0, summary: "Invalid sync path", hasChanges: false)
        }
        guard let existingData = try? Data(contentsOf: fileURL) else {
            let lineCount = exportedContent.split(separator: "\n", omittingEmptySubsequences: false).count
            return RepoDiffResult(fullName: repo.fullName, changedLines: lineCount, summary: "New file (+\(lineCount) lines)", hasChanges: true)
        }
        let existing = String(decoding: existingData, as: UTF8.self)
        if existing == exportedContent {
            return RepoDiffResult(fullName: repo.fullName, changedLines: 0, summary: "In Sync", hasChanges: false)
        }
        let oldLines = existing.split(separator: "\n", omittingEmptySubsequences: false)
        let newLines = exportedContent.split(separator: "\n", omittingEmptySubsequences: false)
        let maxCount = max(oldLines.count, newLines.count)
        var changed = 0
        for idx in 0..<maxCount {
            let a = idx < oldLines.count ? oldLines[idx] : nil
            let b = idx < newLines.count ? newLines[idx] : nil
            if a != b { changed += 1 }
        }
        return RepoDiffResult(fullName: repo.fullName, changedLines: changed, summary: "\(changed) diff\(changed == 1 ? "" : "s")", hasChanges: true)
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
        guard let data = res.stdout.data(using: .utf8),
              let arr = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else {
            return .success([])
        }
        let prs = arr.compactMap { entry -> GitHubPRSummary? in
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
        let targetFile = repoURL.appendingPathComponent(repo.syncPath)
        guard PathValidator.isContained(child: targetFile, within: repoURL) else {
            return .failure(.invalidInput("Sync path escapes repository root."))
        }

        let branch = "design-sync/\(PathValidator.slugify(designSystem.id))-v\(PathValidator.slugify(designSystem.version))"
        let baseBranch = repo.defaultBranch ?? "main"

        let checkout = await processRunner.run(executable: git, args: ["checkout", "-B", branch], cwd: repoURL, timeoutSeconds: 15)
        guard checkout.exitCode == 0 else {
            return .failure(.commandFailed(SecretRedactor.redact(checkout.stderr)))
        }

        do {
            try FileManager.default.createDirectory(at: targetFile.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(exportedContent.utf8).write(to: targetFile, options: .atomic)
        } catch {
            return .failure(.commandFailed("Failed to write \(repo.syncPath): \(error.localizedDescription)"))
        }

        let add = await processRunner.run(executable: git, args: ["add", "--", repo.syncPath], cwd: repoURL, timeoutSeconds: 15)
        guard add.exitCode == 0 else { return .failure(.commandFailed(SecretRedactor.redact(add.stderr))) }

        let commitMsg = "feat(design): sync \(designSystem.name) v\(designSystem.version)"
        let commit = await processRunner.run(executable: git, args: ["commit", "-m", commitMsg], cwd: repoURL, timeoutSeconds: 15)
        guard commit.exitCode == 0 else { return .failure(.commandFailed(SecretRedactor.redact(commit.stderr))) }

        let push = await processRunner.run(executable: git, args: ["push", "-u", "origin", branch], cwd: repoURL, timeoutSeconds: 60)
        guard push.exitCode == 0 else { return .failure(.commandFailed(SecretRedactor.redact(push.stderr))) }

        let prRes = await processRunner.run(
            executable: gh,
            args: [
                "pr", "create",
                "--repo", validatedRepo,
                "--base", baseBranch,
                "--head", branch,
                "--title", commitMsg,
                "--body", "Automated design system sync from Ferro Designer (`\(designSystem.id)@\(designSystem.version)`, lock `\(designSystem.computeLockSha256().prefix(12))`)."
            ],
            cwd: repoURL,
            timeoutSeconds: 30
        )
        guard prRes.exitCode == 0 else {
            return .failure(.commandFailed(SecretRedactor.redact(prRes.stderr)))
        }
        let urlStr = prRes.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        let prNum = Int(urlStr.split(separator: "/").last ?? "") ?? 0
        return .success(GitHubPRSummary(number: prNum, title: commitMsg, url: urlStr))
    }
}

// MARK: - Live Target Exporter (Compiles Real DesignSystemModel Tokens)

public extension DesignSystemModel {
    func exportTarget(_ target: String) -> String {
        let canvas = resolvedColorHex(named: "color.canvas", fallback: "#0b0d12")
        let surface = resolvedColorHex(named: "color.surface", fallback: "#131720")
        let text = resolvedColorHex(named: "color.text.primary", fallback: "#f1f5f9")
        let accent = resolvedColorHex(named: "color.accent", fallback: "#dc2626")

        switch target {
        case "dtcg-json":
            return dtcgJSON()
        case "tailwind-v4":
            var lines = ["@import \"tailwindcss\";", "@theme {"]
            for tok in tokens {
                let cssName = tok.name.replacingOccurrences(of: ".", with: "-")
                lines.append("  --\(cssName): \(tok.value);")
            }
            lines.append("}")
            return lines.joined(separator: "\n") + "\n"
        case "react-ts", "linux-gtk4", "web-react":
            var lines = [":root {"]
            for tok in tokens {
                let cssName = tok.name.replacingOccurrences(of: ".", with: "-")
                lines.append("  --\(cssName): \(tok.value);")
            }
            lines.append("}")
            return lines.joined(separator: "\n") + "\n"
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
}

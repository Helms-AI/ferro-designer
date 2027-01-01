import CryptoKit
import Foundation

/// What a repository's components are written in, and the folder they go in.
public struct ComponentSourceTarget: Equatable, Sendable {
    public let dialect: ComponentSourceDialect
    /// The folder the files go in, from the repository's root.
    public let folder: String

    public init(dialect: ComponentSourceDialect, folder: String) {
        self.dialect = dialect
        self.folder = folder
    }
}

/// One file the components become, compared with the checkout's copy.
public struct ComponentSourceFile: Identifiable, Equatable, Sendable {
    public enum Change: String, Sendable {
        case added, changed, unchanged
    }

    public var id: String { path }
    /// From the repository's root.
    public let path: String
    public let content: String
    public let change: Change
    /// A unified diff against the checkout's copy. Empty when nothing changes.
    public let diff: String

    public var changeLabel: String {
        switch change {
        case .added: return "New file"
        case .changed: return "Changes"
        case .unchanged: return "No change"
        }
    }
}

/// Everything writing the design system's components into one repository would do.
/// Making a plan reads the checkout and writes nothing.
public struct ComponentSourcePlan: Equatable, Sendable {
    public let repoFullName: String
    public let systemName: String
    public let target: ComponentSourceTarget
    /// The components written, by the names the code has for them.
    public let components: [String]
    /// Every file, sorted by path.
    public let files: [ComponentSourceFile]
    /// The branch the pull request opens from. The same files give the same branch.
    public let branch: String
    public let title: String
    let body: String

    /// The files a pull request would carry.
    public var pending: [ComponentSourceFile] { files.filter { $0.change != .unchanged } }

    public var summary: String {
        let added = pending.count { $0.change == .added }
        let changed = pending.count - added
        var parts: [String] = []
        if added > 0 { parts.append("\(added) new file\(added == 1 ? "" : "s")") }
        if changed > 0 { parts.append(changed == 1 ? "1 file changes" : "\(changed) files change") }
        return parts.isEmpty ? "The repository already has these files." : parts.joined(separator: ", ")
    }

    var changeSet: RepoChangeSet {
        RepoChangeSet(
            branch: branch, title: title, body: body,
            files: Dictionary(pending.map { ($0.path, $0.content) }, uniquingKeysWith: { first, _ in first }))
    }
}

public extension ComponentSource {
    /// The file that says where each placed component goes.
    static let placementsFileName = "DESIGN_PLACEMENTS.md"

    /// Reads a checkout to see what its components are written in. `appFolder` is the folder of
    /// the repository the app is in; empty for the root.
    static func target(in checkout: URL, appFolder: String = "") -> ComponentSourceTarget {
        let app = appFolder.isEmpty ? checkout : checkout.appendingPathComponent(appFolder, isDirectory: true)
        func has(_ path: String) -> Bool { FileManager.default.fileExists(atPath: app.appendingPathComponent(path).path) }
        func inRepository(_ folder: String) -> String { appFolder.isEmpty ? folder : "\(appFolder)/\(folder)" }

        struct Manifest: Decodable {
            var dependencies: [String: String]?
            var devDependencies: [String: String]?
            var peerDependencies: [String: String]?
        }
        let manifest = (try? Data(contentsOf: app.appendingPathComponent("package.json")))
            .flatMap { try? JSONDecoder().decode(Manifest.self, from: $0) }
        let packages = Set([manifest?.dependencies, manifest?.devDependencies, manifest?.peerDependencies].compactMap { $0 }.flatMap(\.keys))
        guard packages.contains("react") else {
            return ComponentSourceTarget(dialect: .html, folder: inRepository("design-system"))
        }
        let typed = packages.contains("typescript") || has("tsconfig.json")
        let parent = ["src/components", "components", "src"].first(where: has)
        return ComponentSourceTarget(
            dialect: typed ? .reactTypeScript : .reactJavaScript,
            folder: inRepository(parent.map { "\($0)/design-system" } ?? "design-system"))
    }

    /// A page for the person or coding agent who puts the components into the site's own code:
    /// each placement with its page, its element and the code that uses the component.
    static func placementsBrief(_ placements: [ComponentPlacement], system: DesignSystemModel, target: ComponentSourceTarget) -> String {
        let components = system.components.filter { $0.definition != nil }
        let names = Dictionary(zip(components.map(\.name), codeNames(for: components)), uniquingKeysWith: { first, _ in first })
        let known = placements.filter { names[$0.component] != nil }
        var lines = [
            "# Where the components go",
            "",
            "Ferro Designer wrote this file from the components placed in App Designer. Change the placements there, not here.",
            ""
        ]
        guard !known.isEmpty else {
            return (lines + ["No component is placed.", ""]).joined(separator: "\n")
        }
        lines += [
            "The components of the \(commentText(system.name)) design system are in `\(target.folder)`, written for \(target.dialect.label). "
                + "Each entry names a component, an element of the running page and where the component goes. "
                + "The element is the first one its CSS selector finds on that page.",
            ""
        ]
        let pages = Set(known.compactMap(\.page)).sorted().map(Optional.some) + (known.contains { $0.page == nil } ? [nil] : [])
        for page in pages {
            lines += ["## \(page.map(oneLine) ?? "Every page")", ""]
            for (index, placement) in known.filter({ $0.page == page }).enumerated() {
                guard let spec = components.first(where: { $0.name == placement.component }), let name = names[placement.component] else { continue }
                let anchor = "`\(oneLine(placement.anchor).replacingOccurrences(of: "`", with: "'"))`"
                lines += ["\(index + 1). `\(name)` \(placement.position.phrase(anchor: anchor))", "", "   ```\(target.dialect.codeFence)"]
                lines += usage(of: spec, named: name, values: placement.values, dialect: target.dialect)
                    .replacingOccurrences(of: "```", with: "` ` `")
                    .split(separator: "\n", omittingEmptySubsequences: false).map { "   \($0)" }
                lines += ["   ```", ""]
            }
        }
        return lines.joined(separator: "\n")
    }

    private static func oneLine(_ text: String) -> String {
        text.split(whereSeparator: \.isNewline).joined(separator: " ")
    }
}

public extension StudioStore {
    /// What writing the project's components into a linked repository would change.
    /// `fullName` nil means the repository App Designer shows. Nothing is written.
    func componentSourcePlan(for fullName: String? = nil, projectID: String? = nil) throws -> ComponentSourcePlan {
        guard let project = project(projectID) else { throw StudioToolError.failed("no project exists; create one with project_create") }
        guard let name = fullName ?? appPreviewRepo?.fullName else {
            throw StudioToolError.failed("no repository is selected in App Designer; call app_source_select first")
        }
        guard let repo = project.repos.first(where: { $0.fullName.lowercased() == name.lowercased() }) else {
            throw StudioToolError.failed("\(name) is not linked to \(project.name).")
        }
        guard let system = designSystem(forProject: project.id) else { throw DesignPreviewProblem.noDesignSystem }
        guard let localPath = repo.localPath, !localPath.isEmpty else {
            throw StudioToolError.failed("\(repo.fullName) is not cloned to this Mac. Clone it first.")
        }
        let components = system.components.filter { $0.definition != nil }
        guard !components.isEmpty else {
            throw StudioToolError.failed("\(system.name) has no component with markup yet. Give one markup and styles with ds_upsert_component.")
        }

        let checkout = URL(fileURLWithPath: localPath, isDirectory: true)
        let target = ComponentSource.target(in: checkout, appFolder: runPlan(for: repo)?.setting.folder ?? "")
        var contents = ComponentSource.files(for: system, dialect: target.dialect, folder: target.folder)
        let componentPaths = Set(contents.keys.filter { path in
            !["/\(ComponentSource.stylesheetName)", "/index.ts", "/index.js"].contains { path.hasSuffix($0) }
        })
        // Without placements there is nothing to say, but an older brief must not stay as it is.
        let briefExists = FileManager.default.fileExists(atPath: checkout.appendingPathComponent(ComponentSource.placementsFileName).path)
        if !repo.placements.isEmpty || briefExists {
            contents[ComponentSource.placementsFileName] = ComponentSource.placementsBrief(repo.placements, system: system, target: target)
        }

        let files = contents.keys.sorted().map { path -> ComponentSourceFile in
            let new = contents[path] ?? ""
            let old = (try? Data(contentsOf: checkout.appendingPathComponent(path))).map { String(decoding: $0, as: UTF8.self) }
            let change: ComponentSourceFile.Change = old == nil ? .added : (old == new ? .unchanged : .changed)
            return ComponentSourceFile(
                path: path, content: new, change: change, diff: change == .unchanged ? "" : UnifiedDiff.make(path: path, old: old ?? "", new: new))
        }
        let pending = files.filter { $0.change != .unchanged }
        let added = pending.count { $0.change == .added && componentPaths.contains($0.path) }
        let title: String
        if added > 0 {
            title = "feat(design): add \(added) component\(added == 1 ? "" : "s") from \(system.name)"
        } else if pending.map(\.path) == [ComponentSource.placementsFileName] {
            title = "docs(design): say where the components of \(system.name) go"
        } else {
            title = "feat(design): update components from \(system.name)"
        }
        let identity = files.map { "\($0.path)\0\($0.content)" }.joined(separator: "\0")
        let digest = SHA256.hash(data: Data(identity.utf8)).prefix(4).map { String(format: "%02x", $0) }.joined()
        let listed = pending.map { "- `\($0.path)` (\($0.change == .added ? "new" : "changed"))" }.joined(separator: "\n")
        let brief = contents[ComponentSource.placementsFileName] == nil
            ? "This pull request does not change a page."
            : "`\(ComponentSource.placementsFileName)` says where each component goes on the site's pages. This pull request does not change a page."
        return ComponentSourcePlan(
            repoFullName: repo.fullName, systemName: system.name, target: target,
            components: ComponentSource.codeNames(for: components), files: files,
            branch: "design-components/\(PathValidator.slugify(system.id))-\(digest)", title: title,
            body: "Components of the design system, written by Ferro Designer (`\(system.id)@\(system.version)`) for \(target.dialect.label).\n\n\(listed)\n\n\(brief)")
    }

    /// Opens a pull request with the files of the plan that change, and nothing else.
    func openComponentSourcePR(for fullName: String? = nil, projectID: String? = nil) async -> Result<GitHubPRSummary, GitHubServiceError> {
        let plan: ComponentSourcePlan
        do {
            plan = try componentSourcePlan(for: fullName, projectID: projectID)
        } catch {
            return .failure(.invalidInput(error.localizedDescription))
        }
        guard !policy.readOnlyDefault && policy.allowStorageSync else {
            return .failure(.policyDenied("Pull requests require enabling Storage Sync in Settings → CLI / MCP & Audit."))
        }
        guard !plan.pending.isEmpty else {
            return .failure(.invalidInput("\(plan.repoFullName) already has these files. There is nothing to open a pull request for."))
        }
        guard let repo = project(projectID)?.repos.first(where: { $0.fullName == plan.repoFullName }) else {
            return .failure(.invalidInput("\(plan.repoFullName) is not linked to the project."))
        }
        let result = await githubService.createChangeSetPR(repo: repo, changeSet: plan.changeSet, policy: policy)
        switch result {
        case .success(let pr):
            lastSyncMessage = "Opened PR for \(repo.fullName)"
            log("github", "Opened components PR for \(repo.fullName): \(pr.url)")
        case .failure(let error):
            lastSyncMessage = error.errorDescription ?? "The pull request was not opened."
            log("github_error", lastSyncMessage)
        }
        return result
    }
}

import Foundation

/// From linked repositories to a running website.
public enum SiteTools: StudioToolModule {
    public static let tools: [StudioTool] = [
        StudioTool(StudioCapabilityDescriptor(
            id: .repoBrief, cliVerb: "repo", cliSubverb: "brief", category: "projects",
            summary: "Read cloned repositories and return what a website can say about them: purpose, highlights, numbers, commands, pictures, colors and fonts. Each statement names its file and line. Use it before you write any copy",
            mutatesDisk: false,
            inputProperties: [
                "project": ToolInput.project,
                "repos": ToolInput.list("Repositories as owner/name (default: every cloned repository of the project)")
            ])) { ctx in
                let project = try ctx.project()
                let names = ctx.arguments.textList("repos")
                let repos = try names.map { names in
                    try names.map { name in
                        guard let repo = project.repos.first(where: { $0.fullName.lowercased() == name.lowercased() }) else {
                            throw StudioToolError.notFound(kind: "linked repository", id: name)
                        }
                        return repo
                    }
                } ?? project.repos
                guard !repos.isEmpty else { throw StudioToolError.failed("the project has no repositories; link one with repo_clone") }
                let cloned = repos.compactMap { repo in repo.localPath.flatMap { $0.isEmpty ? nil : (repo.fullName, URL(fileURLWithPath: $0, isDirectory: true)) } }
                let missing = repos.map(\.fullName).filter { name in !cloned.contains { $0.0 == name } }
                guard !cloned.isEmpty else { throw StudioToolError.failed("not cloned on this Mac: \(missing.joined(separator: ", ")); use repo_clone first") }
                let briefs = try await Task.detached { try cloned.map { try RepoBriefService.read(repo: $0.0, at: $0.1) } }.value
                return ["briefs": try ToolValue(encoding: briefs), "not_cloned": .strings(missing)]
            },
        StudioTool(StudioCapabilityDescriptor(
            id: .siteCreate, cliVerb: "site", cliSubverb: "create", category: "projects",
            summary: "Create a website or the design of an app screen in a new local folder and link it to the project, with the design system's values. A website gets a scroll engine and documentation pages. Edit its files, then run it with app_preview_start. Nothing is sent to GitHub",
            mutatesDisk: true,
            inputProperties: [
                "name": ToolInput.text("Name of the site, such as Acme Launch"),
                "starter": ToolInput.text("story for scroll-driven HTML and CSS (default), scene to add WebGPU 3D, or app for one screen of a desktop or mobile app"),
                "system": ToolInput.text("Design system ID (default: the project's)"),
                "project": ToolInput.project,
                "parent_dir": ToolInput.text("Absolute folder for the new site folder (default: Ferro Designer's sites folder)")
            ], requiredInputs: ["name"])) { ctx in
                let project = try ctx.project()
                let title = try ctx.arguments.requiredText("name")
                let kind = try ctx.arguments.choice("starter", SiteStarterKind.self) ?? .story
                let system: DesignSystemModel
                if ctx.arguments.text("system") == nil, let own = ctx.store.designSystems.first(where: { $0.id == project.designSystemId }) { system = own } else {
                    system = try ctx.designSystem()
                }
                let parent = try ctx.arguments.text("parent_dir").map { path in
                    guard path.hasPrefix("/") else { throw StudioToolError.invalidArgument(name: "parent_dir", reason: "use an absolute path") }
                    return URL(fileURLWithPath: path, isDirectory: true)
                }
                let site = try ctx.store.createSite(title: title, kind: kind, designSystem: system, projectID: project.id, parent: parent)
                return [
                    "repo": .string(site.fullName), "folder": .text(site.localPath), "starter": .string(kind.rawValue), "design_system": .string(system.id),
                    "next": "Read SITE.md, edit the files, then call app_preview_start with this repo"
                ]
            }
    ]
}

public extension StudioStore {
    /// Writes a new site folder and links it. `local/` marks a site that is not on GitHub.
    func createSite(title: String, kind: SiteStarterKind, designSystem: DesignSystemModel, projectID: String, parent: URL?) throws -> LinkedRepo {
        let slug = SiteStarter.slug(title)
        guard !slug.isEmpty else { throw StudioToolError.invalidArgument(name: "name", reason: "use at least one letter or number") }
        guard let index = projects.firstIndex(where: { $0.id == projectID }) else { throw StudioToolError.notFound(kind: "project", id: projectID) }
        let name = "local/\(slug)"
        guard !projects[index].repos.contains(where: { $0.fullName.lowercased() == name }) else {
            throw StudioToolError.failed("\(name) already exists in this project; choose another name")
        }
        let folder = (parent ?? persistence.rootURL.appendingPathComponent("sites", isDirectory: true)).appendingPathComponent(slug, isDirectory: true)
        let manager = FileManager.default
        guard !manager.fileExists(atPath: folder.path) else { throw StudioToolError.failed("\(folder.path) already exists; choose another name or folder") }

        let linked = projects[index].repos.map(\.fullName).filter { !$0.hasPrefix("local/") }
        // A project can hold many products. The repository that carries this one's name is its source.
        let named = linked.filter { name in
            let repo = SiteStarter.slug(name.split(separator: "/").last.map(String.init) ?? name)
            return slug == repo || slug.hasPrefix(repo + "-")
        }
        let sources = named.max { $0.count < $1.count }.map { [$0] } ?? linked
        let starter = SiteStarter(title: title, slug: slug, kind: kind, designSystem: designSystem, sources: sources, brand: brand(for: designSystem.id))
        do {
            for (path, text) in starter.files {
                let file = folder.appendingPathComponent(path)
                try manager.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
                try Data(text.utf8).write(to: file, options: .atomic)
            }
            let site = LinkedRepo(fullName: name, platformTarget: "web-react", syncPath: "src/tokens.css", localPath: folder.path, syncStatus: "Local only")
            var updated = projects
            updated[index].repos.append(site)
            try persistence.saveProjects(updated)
            projects = updated
            log("site_create", "Created \(name) at \(folder.path)")
            return site
        } catch {
            // The folder did not exist before this call, so all of it is ours to remove.
            try? manager.removeItem(at: folder)
            throw error
        }
    }
}

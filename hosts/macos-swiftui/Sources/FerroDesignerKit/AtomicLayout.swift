import Foundation

public extension ComponentTier {
    /// The name atomic design gives the tier's folder, such as `molecules`.
    var folderName: String { "\(rawValue)s" }

    /// The tier as a heading, such as "Molecules".
    var pluralLabel: String { folderName.prefix(1).uppercased() + folderName.dropFirst() }
}

/// A component a site has in one of its tier folders.
public struct SiteComponent: Identifiable, Equatable, Sendable {
    /// The name code uses for it, such as `SiteHeader`.
    public let name: String
    public let tier: ComponentTier
    /// The file, from the repository's root.
    public let path: String
    /// True when Ferro Designer wrote the file from a design system. False for the site's own.
    public let isFromDesignSystem: Bool

    public var id: String { path }

    public init(name: String, tier: ComponentTier, path: String, isFromDesignSystem: Bool = false) {
        self.name = name
        self.tier = tier
        self.path = path
        self.isFromDesignSystem = isFromDesignSystem
    }
}

/// A site that keeps its components in folders named after the tiers of atomic design.
public struct AtomicLayout: Equatable, Sendable {
    /// The folder the tier folders are in, from the repository's root. Empty for the root.
    public let parent: String
    /// The folder of each tier the site has one for, from the repository's root.
    public let folders: [ComponentTier: String]
    /// The components in those folders, by tier from the smallest and then by name.
    public let components: [SiteComponent]

    public init(parent: String, folders: [ComponentTier: String], components: [SiteComponent] = []) {
        self.parent = parent
        self.folders = folders
        self.components = components
    }

    /// The folder a component of this tier goes in. A tier the site has no folder for yet gets
    /// one next to the others.
    public func folder(for tier: ComponentTier) -> String {
        folders[tier] ?? (parent.isEmpty ? tier.folderName : "\(parent)/\(tier.folderName)")
    }

    public func components(in tier: ComponentTier) -> [SiteComponent] {
        components.filter { $0.tier == tier }
    }

    /// The component of this name the site wrote itself in the tier's folder. Writing a file of
    /// the same name there would replace the site's code.
    public func sitesOwn(_ name: String, in tier: ComponentTier) -> SiteComponent? {
        components.first { $0.tier == tier && !$0.isFromDesignSystem && $0.name.lowercased() == name.lowercased() }
    }

    /// Reads a checkout. Nil when the site does not use atomic design. `appFolder` is the folder
    /// of the repository the app is in; empty for the root.
    public static func detect(in checkout: URL, appFolder: String = "") -> AtomicLayout? {
        AtomicLayoutReader(checkout: checkout, appFolder: appFolder).layout()
    }
}

public extension StudioStore {
    /// The tier folders of a linked repository's checkout and the components in them. Nil when
    /// the site does not use atomic design. `fullName` nil means the repository App Designer
    /// shows. Reads the checkout and writes nothing.
    func siteLayout(for fullName: String? = nil, projectID: String? = nil) throws -> AtomicLayout? {
        guard let project = project(projectID) else { throw StudioToolError.failed("no project exists; create one with project_create") }
        guard let name = fullName ?? appPreviewRepo?.fullName else {
            throw StudioToolError.failed("no repository is selected in App Designer; call app_source_select first")
        }
        guard let repo = project.repos.first(where: { $0.fullName.lowercased() == name.lowercased() }) else {
            throw StudioToolError.failed("\(name) is not linked to \(project.name).")
        }
        guard let localPath = repo.localPath, !localPath.isEmpty else {
            throw StudioToolError.failed("\(repo.fullName) is not cloned to this Mac. Clone it first.")
        }
        return AtomicLayout.detect(in: URL(fileURLWithPath: localPath, isDirectory: true), appFolder: runPlan(for: repo)?.setting.folder ?? "")
    }
}

/// Finds the tier folders of a checkout and the component files in them.
private struct AtomicLayoutReader {
    let checkout: URL
    let appFolder: String

    /// Where sites keep their tier folders, from the app's folder. The first that has them wins.
    private static let parents = [
        "src/components", "src/ui", "src/lib/components", "src/lib", "src",
        "app/components", "app/ui", "app", "components", "lib/components", "lib", "ui", ""
    ]
    /// The tiers that are parts of a page. Two of them make a site atomic; a `pages` folder does not.
    private static let parts: [ComponentTier] = [.atom, .molecule, .organism]
    /// Files that are markup by their kind.
    private static let markupKinds: Set<String> = ["tsx", "jsx", "vue", "svelte", "astro", "html"]
    /// Files that are a component only when they are named like one.
    private static let scriptKinds: Set<String> = ["ts", "js"]
    /// A word between the name and the kind that still leaves the file a component.
    private static let roles: Set<String> = ["client", "server", "component"]
    private static let componentLimit = 500

    func layout() -> AtomicLayout? {
        for candidate in Self.parents {
            let parent = Self.join(appFolder, candidate)
            var folders = tierFolders(in: parent)
            guard Self.parts.count(where: { folders[$0] != nil }) >= 2 else { continue }
            // Templates and pages are often one folder above the parts.
            if !candidate.isEmpty {
                let above = tierFolders(in: Self.join(appFolder, (candidate as NSString).deletingLastPathComponent))
                for tier in [ComponentTier.template, .page] where folders[tier] == nil {
                    folders[tier] = above[tier]
                }
            }
            var components: [SiteComponent] = []
            for tier in ComponentTier.allCases {
                guard let folder = folders[tier] else { continue }
                components += self.components(in: folder, tier: tier)
            }
            return AtomicLayout(parent: parent, folders: folders, components: Array(components.prefix(Self.componentLimit)))
        }
        return nil
    }

    private static func join(_ first: String, _ second: String) -> String {
        [first, second].filter { !$0.isEmpty }.joined(separator: "/")
    }

    private func url(_ path: String) -> URL {
        path.isEmpty ? checkout : checkout.appendingPathComponent(path)
    }

    private func entries(of folder: String) -> [(name: String, isFolder: Bool)] {
        let found = (try? FileManager.default.contentsOfDirectory(at: url(folder), includingPropertiesForKeys: [.isDirectoryKey])) ?? []
        return found
            .map { (name: $0.lastPathComponent, isFolder: (try? $0.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory ?? false) }
            .sorted { $0.name < $1.name }
    }

    /// The tier folders directly in `folder`, by the names the site gave them.
    private func tierFolders(in folder: String) -> [ComponentTier: String] {
        var folders: [ComponentTier: String] = [:]
        for entry in entries(of: folder) where entry.isFolder {
            guard let tier = ComponentTier.allCases.first(where: { $0.folderName == entry.name.lowercased() }), folders[tier] == nil else { continue }
            folders[tier] = Self.join(folder, entry.name)
        }
        return folders
    }

    private func components(in folder: String, tier: ComponentTier) -> [SiteComponent] {
        var found: [SiteComponent] = []
        for entry in entries(of: folder) where !entry.name.hasPrefix(".") && !entry.name.hasPrefix("_") {
            if entry.isFolder {
                // A component in a folder of its own: a file named like the folder, or its index.
                let inside = entries(of: Self.join(folder, entry.name)).filter { !$0.isFolder }
                let wanted = [entry.name.lowercased(), "index"]
                let file = wanted.lazy.compactMap { base in
                    inside.first { Self.base(of: $0.name)?.lowercased() == base && Self.isComponentFile($0.name, namedLikeOne: true) }
                }.first
                guard let file else { continue }
                found.append(component(named: entry.name, tier: tier, path: Self.join(Self.join(folder, entry.name), file.name)))
            } else if let base = Self.base(of: entry.name), base.lowercased() != "index", Self.isComponentFile(entry.name, namedLikeOne: false) {
                found.append(component(named: base, tier: tier, path: Self.join(folder, entry.name)))
            }
        }
        return found.sorted {
            let first = $0.name.lowercased(), second = $1.name.lowercased()
            return first == second ? $0.path < $1.path : first < second
        }
    }

    /// The part of a file's name before its first dot.
    private static func base(of file: String) -> String? {
        file.split(separator: ".", omittingEmptySubsequences: false).first.map(String.init).flatMap { $0.isEmpty ? nil : $0 }
    }

    /// True for `Button.tsx` and `button.component.ts`; false for tests, stories, styles, type
    /// declarations and helpers. `namedLikeOne` is true when the folder already names a component.
    private static func isComponentFile(_ file: String, namedLikeOne: Bool) -> Bool {
        let pieces = file.split(separator: ".", omittingEmptySubsequences: false).map(String.init)
        guard pieces.count >= 2, let base = pieces.first, let kind = pieces.last?.lowercased() else { return false }
        let between = pieces.dropFirst().dropLast().map { $0.lowercased() }
        guard between.allSatisfy(roles.contains) else { return false }
        if markupKinds.contains(kind) { return true }
        guard scriptKinds.contains(kind) else { return false }
        return namedLikeOne || between.contains("component") || base.first?.isUppercase == true
    }

    private func component(named written: String, tier: ComponentTier, path: String) -> SiteComponent {
        SiteComponent(name: ComponentNaming.codeName(written), tier: tier, path: path, isFromDesignSystem: wasWrittenByDesigner(path))
    }

    /// The files the app writes say so in their first line.
    private func wasWrittenByDesigner(_ path: String) -> Bool {
        guard let handle = try? FileHandle(forReadingFrom: url(path)) else { return false }
        defer { try? handle.close() }
        let start = (try? handle.read(upToCount: 240)) ?? Data()
        return String(decoding: start, as: UTF8.self).contains(ComponentSource.originMark)
    }
}

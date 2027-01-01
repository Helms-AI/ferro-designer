import Foundation

struct ProductHandoff: Codable, Sendable {
    let repo: String
    let id: String
    let destination: ProductDestination
}

struct ProductManifest: Codable, Sendable {
    let version: Int
    let project: String
    let brand: ProductIdentity.Revision
    let board: ProductBoard?
    let handoffs: [ProductHandoff]
    let previous: String?
    let files: [ProductAsset]

    func id() throws -> String {
        try HandoffFile.hash(Data(ToolValue(encoding: self).jsonString.utf8))
    }

    @MainActor
    func validateHandoffs(in store: StudioStore) async throws -> [String] {
        var drift: [String] = []
        var prior: DesignerHandoffRequest?
        for link in handoffs {
            try Task.checkCancellation()
            do {
                let draft = try await store.verifyDesignerHandoff(projectID: project, repo: link.repo, draftID: link.id)
                let request = draft.request
                guard draft.status == "proposed", draft.system == brand.system, draft.systemLock == brand.lock,
                      request.boardID == board?.id, board == nil || board?.thread == request.threadID,
                      request.page.hasSuffix(link.destination == .native ? ".swift" : ".tsx"),
                      prior == nil || (prior?.threadID == request.threadID && prior?.revision == request.revision &&
                                       prior?.artifactID == request.artifactID && prior?.boardID == request.boardID)
                else { throw StudioToolError.failed("Use verified drafts for the same design and the right platform.") }
                prior = request
            } catch {
                try Task.checkCancellation()
                drift.append(link.destination.rawValue + "_handoff")
            }
        }
        return drift
    }
}

/// Files are content addressed. A single local destination decision never rewrites a snapshot.
struct ProductArchive {
    private let root: HandoffCheckout
    private let project: String

    init(folder: URL, project: GitHubProject) throws {
        let data = try HandoffCheckout(path: folder.path)
        let url = try data.file("products/" + PathValidator.validateSlug(project.id))
        for repo in project.repos {
            if let path = repo.localPath, PathValidator.isContained(child: url, within: URL(fileURLWithPath: path)) {
                throw StudioToolError.failed("Keep staged products outside the linked checkout.")
            }
        }
        root = try HandoffCheckout(path: url.path)
        self.project = project.id
    }

    func folder(_ id: String) throws -> URL {
        guard id.wholeMatch(of: /[a-f0-9]{64}/) != nil else { throw StudioToolError.failed("Invalid product stage ID.") }
        return try root.file(id)
    }

    func read(_ id: String) throws -> ProductManifest {
        _ = try folder(id)
        let data = try HandoffCheckout.bytes(at: root.file(id + "/manifest.json"), limit: 256 * 1024)
        let manifest = try JSONDecoder().decode(ProductManifest.self, from: data)
        guard manifest.version == 1, manifest.project == project, try manifest.id() == id else {
            throw StudioToolError.failed("This product manifest changed or belongs to another project.")
        }
        return manifest
    }

    func save(_ manifest: ProductManifest, files: [ProductExport.File]) throws -> String {
        let id = try manifest.id()
        let destination = try folder(id)
        let fm = FileManager.default
        if fm.fileExists(atPath: destination.path) {
            _ = try read(id)
            return id
        }
        let temporary = try root.file("preparing-" + UUID().uuidString)
        try fm.createDirectory(at: temporary, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        defer { if fm.fileExists(atPath: temporary.path) { try? fm.removeItem(at: temporary) } }
        let output = try HandoffCheckout(path: temporary.path)
        for file in files {
            let target = try output.file(file.asset.path)
            try fm.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
            try file.bytes.write(to: target, options: .withoutOverwriting)
        }
        try JSONEncoder().encode(manifest).write(to: output.file("manifest.json"), options: .withoutOverwriting)
        try fm.moveItem(at: temporary, to: destination)
        return id
    }

    func drifts(_ manifest: ProductManifest) throws -> [String] {
        let id = try manifest.id()
        return manifest.files.compactMap { asset in
            guard let file = try? root.file(id + "/" + asset.path),
                  let bytes = try? HandoffCheckout.bytes(at: file, limit: 16 * 1024 * 1024),
                  HandoffFile.hash(bytes) == asset.digest else { return asset.path }
            return nil
        }
    }

    enum Decision: String, Codable { case staged, adopted, deferred }

    func decision(_ id: String, _ target: ProductDestination, update: Decision? = nil) throws -> Decision {
        _ = try folder(id)
        let url = try root.file("decisions/" + id + "/" + target.rawValue + ".json")
        if let update {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(update).write(to: url, options: .atomic)
        }
        guard FileManager.default.fileExists(atPath: url.path) else { return .staged }
        return try JSONDecoder().decode(Decision.self, from: HandoffCheckout.bytes(at: url, limit: 64))
    }
}

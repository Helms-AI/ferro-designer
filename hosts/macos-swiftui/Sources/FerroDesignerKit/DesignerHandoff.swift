import Foundation

public struct DesignerHandoffRequest: Codable, Equatable, Sendable {
    public let projectID: String
    public let repo: String
    public let threadID: String
    public let artifactID: String
    public let revision: String
    public let page: String
    public let placements: [HandoffPlacement]
    public let acceptance: [String]
    public let parentID: String?
    public let reviewID: String?
    public let boardID: String?

    public init(projectID: String, repo: String, threadID: String, artifactID: String, revision: String, page: String,
                placements: [HandoffPlacement], acceptance: [String] = [], parentID: String? = nil,
                reviewID: String? = nil, boardID: String? = nil) {
        self.projectID = projectID
        self.repo = repo
        self.threadID = threadID
        self.artifactID = artifactID
        self.revision = revision
        self.page = page
        self.placements = placements
        self.acceptance = acceptance
        self.parentID = parentID
        self.reviewID = reviewID
        self.boardID = boardID
    }

    enum CodingKeys: String, CodingKey {
        case repo, revision, page, placements, acceptance
        case projectID = "project", threadID = "thread_id", artifactID = "artifact_id"
        case parentID = "parent_id", reviewID = "review_id", boardID = "board_id"
    }
}

struct HandoffReview: Codable, Sendable {
    let feedback: String
    let cursor: Int
    let event: String
    let brief: Int
}

/// Immutable local proposal. Verification repeats every read and never writes to the checkout.
public struct DesignerHandoff: Codable, Sendable, Identifiable {
    public let id: String
    public let request: DesignerHandoffRequest
    public let status: String
    public let acceptance: [String]
    public let issues: [String]
    public let diff: String
    public let components: [HandoffComponent]
    public let references: [String]
    public let rollback: String
    let system: String
    let systemLock: String
    let checkout: String
    let head: String?
    let base: HandoffFile?
    let assets: [HandoffFile]
    let review: HandoffReview
    let imports: [String]
    let proof: HandoffProof

    enum CodingKeys: String, CodingKey {
        case id = "draft_id", systemLock = "system_lock"
        case request, status, acceptance, issues, diff, components, references, rollback
        case system, checkout, head, base, assets, review, imports, proof
    }
}

private struct HandoffArchive {
    let root: URL
    let checkout: URL

    func file(_ id: String) throws -> URL {
        guard id.wholeMatch(of: /[a-f0-9]{64}/) != nil else { throw StudioToolError.failed("Invalid draft ID.") }
        let folder = root.appendingPathComponent("handoffs")
        let path = folder.appendingPathComponent(id + ".json")
        let safe = try PathValidator.ensureContained(child: path, within: root)
        guard safe == root.resolvingSymlinksInPath().appendingPathComponent("handoffs/" + id + ".json"),
              !PathValidator.isContained(child: path, within: checkout) else {
            throw StudioToolError.failed("Handoffs must stay inside Designer data and outside the checkout.")
        }
        return safe
    }

    func read(_ id: String) throws -> DesignerHandoff {
        let data = try HandoffCheckout.bytes(at: file(id), limit: 2 * 1024 * 1024)
        let saved = try JSONDecoder().decode(DesignerHandoff.self, from: data)
        guard saved.id == id, try Self.digest(saved) == id else {
            throw StudioToolError.failed("The saved draft changed.")
        }
        return saved
    }

    static func digest(_ draft: DesignerHandoff) throws -> String {
        let encoded = try ToolValue(encoding: draft)
        guard case .object(var fields) = encoded else { throw StudioToolError.failed("Invalid draft.") }
        fields["draft_id"] = nil
        return HandoffFile.hash(Data(ToolValue.object(fields).jsonString.utf8))
    }

    func save(_ draft: DesignerHandoff) throws {
        let path = try file(draft.id)
        try FileManager.default.createDirectory(at: path.deletingLastPathComponent(), withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        let bytes = try JSONEncoder().encode(draft)
        guard bytes.count <= 2 * 1024 * 1024 else { throw StudioToolError.failed("Reduce the size of this draft.") }
        do { try bytes.write(to: path, options: .withoutOverwriting) }
        catch CocoaError.fileWriteFileExists { _ = try read(draft.id) }
    }
}

public extension StudioStore {
    func designerHandoffCatalog(projectID: String, repo: String, sources: [String]) throws -> [HandoffComponent] {
        let (checkout, system) = try handoffTarget(projectID, repo)
        guard sources.count <= 48 else { throw StudioToolError.failed("Read at most 48 component sources at once.") }
        let selected = try sources.isEmpty ? checkout.sources() : sources
        return try selected.map { try checkout.component($0, system: system) } + system.components.map(HandoffComponent.catalog)
    }

    func draftDesignerHandoff(_ request: DesignerHandoffRequest) async throws -> DesignerHandoff {
        if let parent = request.parentID {
            let previous = try await verifyDesignerHandoff(projectID: request.projectID, repo: request.repo, draftID: parent)
            guard previous.request.threadID == request.threadID && previous.request.artifactID == request.artifactID else {
                throw StudioToolError.failed("An edit must refer to the same thread and artifact.")
            }
        }
        let draft = try await proposeHandoff(request)
        let (checkout, _) = try handoffTarget(request.projectID, request.repo)
        try HandoffArchive(root: persistence.rootURL, checkout: checkout.root).save(draft)
        return draft
    }

    func verifyDesignerHandoff(projectID: String, repo: String, draftID: String) async throws -> DesignerHandoff {
        let (checkout, _) = try handoffTarget(projectID, repo)
        let draft = try HandoffArchive(root: persistence.rootURL, checkout: checkout.root).read(draftID)
        guard draft.request.projectID == projectID, draft.request.repo == repo else {
            throw StudioToolError.failed("Draft belongs to a different project or repository.")
        }
        let rebuilt = try await proposeHandoff(draft.request)
        guard rebuilt.id == draft.id else {
            throw StudioToolError.failed("The source, design system or review changed. Review a new draft.")
        }
        return rebuilt
    }

    private func handoffTarget(_ projectID: String, _ repo: String) throws -> (HandoffCheckout, DesignSystemModel) {
        guard let project = projects.first(where: { $0.id == projectID }),
              let linked = project.repos.first(where: { $0.fullName == repo }),
              let path = linked.localPath, let system = designSystems.first(where: { $0.id == project.designSystemId }) else {
            throw StudioToolError.failed("Choose a linked local repository and its project's design system.")
        }
        return (try HandoffCheckout(path: path), system)
    }

    private func proposeHandoff(_ request: DesignerHandoffRequest) async throws -> DesignerHandoff {
        let (checkout, _) = try handoffTarget(request.projectID, request.repo)
        guard (1...24).contains(request.placements.count) else { throw StudioToolError.failed("Choose 1 to 24 placements.") }
        var head: String?
        if FileManager.default.fileExists(atPath: checkout.root.appendingPathComponent(".git").path) {
            guard let git = processRunner.resolveExecutable("git") else { throw StudioToolError.failed("Git is unavailable.") }
            let result = await processRunner.run(executable: git, args: ["rev-parse", "--verify", "HEAD"],
                                                 cwd: checkout.root, timeoutSeconds: 3)
            let ref = result.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
            guard result.exitCode == 0, [40, 64].contains(ref.count), ref.allSatisfy(\.isHexDigit) else {
                throw StudioToolError.failed("Cannot verify the repository revision.")
            }
            head = ref
        }
        let (target, system) = try handoffTarget(request.projectID, request.repo)
        guard checkout.root == target.root else { throw StudioToolError.failed("Repository moved during review.") }
        let snapshot = try designerThread(projectID: request.projectID, threadID: request.threadID)
        let artifact = snapshot.events.filter { $0.artifactID == request.artifactID }
        guard let brief = snapshot.brief, let feedback = artifact.last, feedback.kind == .feedback,
              feedback.revision == request.revision,
              let update = artifact.last(where: { $0.kind == .update }), update.revision == request.revision,
              update.cursor < feedback.cursor else {
            throw StudioToolError.failed("Pin feedback to this artifact revision in the project brief first.")
        }
        let review = HandoffReview(feedback: feedback.message, cursor: feedback.cursor, event: feedback.id, brief: brief.revision)
        let proof = try HandoffProof(root: persistence.rootURL, request: request, brief: brief, system: system)
        let components = try request.placements.map { try checkout.component($0.source, system: system) }
        let page = try checkout.file(request.page)
        let supported = ["tsx", "swift"].contains(page.pathExtension) && !components.contains { $0.kind == .unsupported }
        let proposal = supported ? try HandoffProposal(checkout: checkout, page: request.page, placements: request.placements, components: components) : nil
        let issues = proposal?.issues ?? ["Place the listed components and bind their actions manually in this framework."]
        let status = !supported ? "guidance" : issues.isEmpty ? "proposed" : "blocked"
        let criteria = request.acceptance + [
            "Build the target from clean sources without preview overrides.",
            "Exercise every action using pointer and keyboard. Check labels and visible focus.",
            "Check state after reload and verify every responsive width."
        ]
        func result(_ id: String) -> DesignerHandoff {
            DesignerHandoff(id: id, request: request, status: status, acceptance: criteria, issues: issues,
                diff: proposal?.changes ?? "", components: components, references: brief.references,
                rollback: "Retain the pre-edit copy of \(request.page). Reverse only this diff after checking for later edits.",
                system: system.id, systemLock: system.computeLockSha256(),
                checkout: HandoffFile.hash(Data(checkout.root.path.utf8)), head: head,
                base: proposal.map { HandoffFile(path: request.page, digest: HandoffFile.hash(Data($0.original.utf8))) },
                assets: proposal?.assets ?? [], review: review, imports: proposal?.imports ?? [], proof: proof)
        }
        return try result(HandoffArchive.digest(result("")))
    }
}

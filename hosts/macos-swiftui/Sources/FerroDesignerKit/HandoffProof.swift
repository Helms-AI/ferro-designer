import Foundation

/// Read only the evidence attached to this artifact. The digest includes the full saved
/// choice, so replacing a reason or reusing a revision number invalidates the proposal.
struct HandoffProof: Codable, Sendable {
    private(set) var board: String?
    private(set) var report: String?
    private(set) var selections: [String: String] = [:]
    private(set) var images: [HandoffFile] = []

    private struct Board: Decodable {
        struct Choice: Decodable {
            let directionID: String
            let region: String
            let rejected: Bool
            let expiresAt: Date?
        }
        struct Brief: Decodable {
            let project: String
            let thread: String
            let revision: Int
        }
        let systemID: String
        let systemRevision: String
        let request: Brief
        let decisions: [Choice]
    }

    private struct Report: Decodable {
        struct Capture: Decodable {
            let imagePath: String
        }
        let schemaVersion: Int
        let reviewId: String
        let project: String
        let artifactId: String
        let threadId: String
        let revision: String
        let status: String
        let passed: Bool
        let cases: [Capture]
    }

    init(root: URL, request: DesignerHandoffRequest, brief: DesignerBrief, system: DesignSystemModel) throws {
        if let id = request.boardID {
            let path = try PathValidator.ensureContained(
                child: root.appendingPathComponent("designer-directions/boards.json"), within: root)
            let content = try HandoffCheckout.bytes(at: path, limit: 16 * 1024 * 1024)
            let boards = try JSONDecoder().decode(ToolValue.self, from: content)
            guard boards["schemaVersion"] == 1,
                  let record = boards["boards"]?.arrayValue?.first(where: { $0["id"]?.textValue == id }) else {
                throw StudioToolError.failed("Comparison board not found.")
            }
            let chosen = try record.decode(Board.self)
            guard chosen.request.project == request.projectID, chosen.request.thread == request.threadID,
                  chosen.request.revision == brief.revision, chosen.systemID == system.id,
                  chosen.systemRevision == system.computeLockSha256() else {
                throw StudioToolError.failed("The selected board is for another brief or design system.")
            }
            var regions = Set<String>()
            for decision in chosen.decisions.reversed() where !decision.rejected && regions.insert(decision.region).inserted {
                if let expiry = decision.expiresAt, expiry <= Date() { continue }
                selections[decision.region] = decision.directionID
            }
            guard !selections.isEmpty else { throw StudioToolError.failed("Select at least one current direction.") }
            board = HandoffFile.hash(Data(record.jsonString.utf8))
        }
        if let id = request.reviewID {
            let project = try PathValidator.validateSlug(request.projectID)
            guard let uuid = UUID(uuidString: id) else { throw StudioToolError.failed("Use a review ID.") }
            let folder = try PathValidator.ensureContained(
                child: root.appendingPathComponent("reviews/\(project)/\(uuid.uuidString)"), within: root)
            let file = try PathValidator.ensureContained(child: folder.appendingPathComponent("report.json"), within: folder)
            let bytes = try HandoffCheckout.bytes(at: file, limit: 8 * 1024 * 1024)
            let decoder = JSONDecoder()
            decoder.keyDecodingStrategy = .convertFromSnakeCase
            let result = try decoder.decode(Report.self, from: bytes)
            guard result.schemaVersion == 1, result.reviewId == id, result.status == "completed", result.passed,
                  result.project == project, result.artifactId == request.artifactID,
                  result.threadId == request.threadID, result.revision == request.revision,
                  (1...48).contains(result.cases.count) else {
                throw StudioToolError.failed("Choose a passing review of the same project, thread and artifact revision.")
            }
            report = HandoffFile.hash(bytes)
            for item in result.cases {
                let url = try PathValidator.ensureContained(child: URL(fileURLWithPath: item.imagePath), within: folder)
                let png = try HandoffCheckout.bytes(at: url, limit: 24 * 1024 * 1024)
                guard png.starts(with: [137, 80, 78, 71, 13, 10, 26, 10]) else {
                    throw StudioToolError.failed("The review image is not a PNG.")
                }
                images.append(HandoffFile(path: url.lastPathComponent, digest: HandoffFile.hash(png)))
            }
        }
    }
}

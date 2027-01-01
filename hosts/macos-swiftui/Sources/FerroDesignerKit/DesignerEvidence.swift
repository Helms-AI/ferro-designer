import Foundation
import ImageIO

/// A point-in-time, read-only index. Image bytes are loaded only for the selected case.
public struct DesignerEvidence: Sendable {
    public let reviews: [DesignerEvidenceReview]
    public let drafts: [DesignerHandoff]
}

public struct DesignerEvidenceReview: Identifiable, Sendable {
    public let id: String
    public let artifact: String?
    public let revision: String
    public let saved: Date
    public let status: String
    public let passed: Bool?
    public let reason: String?
    public let baselineID: String?
    public let captures: [DesignerCapture]
}

public struct DesignerPictures: Sendable {
    public let current: Data
    public let baseline: Data?
    public let difference: VisualDiffMetric?
}

public struct DesignerCapture: Identifiable, Sendable {
    public let id: Int
    public let width: Int
    public let height: Int
    public let theme: String?
    public let findings: [ReviewFinding]
    public let manualChecks: Int
    public let savedDifference: Double?
    fileprivate let key: CaptureKey?
    fileprivate let file: URL?

    public func matches(_ other: DesignerCapture) -> Bool {
        key != nil && key == other.key && file != nil && other.file != nil &&
            file != other.file && width == other.width && height == other.height && theme == other.theme
    }

    /// Compare the exact bytes shown on screen, independently of the original report's threshold.
    public func pictures(comparing baseline: DesignerCapture? = nil) async throws -> DesignerPictures {
        let current = try image()
        guard let baseline else {
            return DesignerPictures(current: current.bytes, baseline: nil, difference: nil)
        }
        guard matches(baseline) else { throw StudioToolError.failed("Choose a matching capture.") }
        let original = try baseline.image()
        guard current.width == original.width, current.height == original.height else {
            throw StudioToolError.failed("These captures have different pixel dimensions.")
        }
        try Task.checkCancellation()
        let metric = VisualRegressionService.computePixelDiff(
            baselinePNG: original.bytes, candidatePNG: current.bytes, thresholdPercent: 0
        )
        guard metric.totalPixels == current.width * current.height else {
            throw StudioToolError.failed("Could not compare these captures.")
        }
        return DesignerPictures(current: current.bytes, baseline: original.bytes, difference: metric)
    }

    private struct Picture {
        let bytes: Data
        let width: Int
        let height: Int
    }

    private func image() throws -> Picture {
        guard let file, let data = try? EvidenceFiles.bytes(file, limit: 40 * 1024 * 1024),
              let source = CGImageSourceCreateWithData(data as CFData, nil),
              CGImageSourceGetType(source) as String? == "public.png",
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
              image.width > 0, image.height > 0, image.width <= 36_000_000 / image.height else {
            throw StudioToolError.failed("Capture unavailable")
        }
        return Picture(bytes: data, width: image.width, height: image.height)
    }
}

private struct CaptureKey: Sendable, Equatable {
    enum Source: Sendable, Equatable {
        case web(ReviewPlan, route: String, motion: String, input: ReviewInput)
        case native(pid: Int, window: Int)
    }
    let projectFolder: URL
    let thread: String
    let artifact: String?
    let scale: Double
    let source: Source
}

private struct SavedReview: Decodable {
    let schemaVersion: Int
    let reviewId: String
    let project: String
    let threadId: String?
    let artifactId: String?
    let revision: String
    let surface: String
    let status: String
    let passed: Bool?
    let reason: String?
    let baseline: String?
    let cases: [ReviewCase]?
    let width: Int?
    let height: Int?
    let pid: Int?
    let windowId: Int?
    let displayScale: Double?
    let imagePath: String?
}

private struct EvidenceFiles: Sendable {
    let root: URL
    let brief: DesignerBrief
    let repositories: [String: URL]

    static func bytes(_ file: URL, limit: Int = 2 * 1024 * 1024) throws -> Data {
        guard file.resolvingSymlinksInPath().path == file.path else {
            throw StudioToolError.failed("Select the original evidence file.")
        }
        return try HandoffCheckout.bytes(at: file, limit: limit)
    }

    private func contents(_ folder: URL) -> [URL] {
        guard folder.resolvingSymlinksInPath().path == folder.path,
              PathValidator.isContained(child: folder, within: root),
              let files = try? FileManager.default.contentsOfDirectory(
                at: folder, includingPropertiesForKeys: [.contentModificationDateKey], options: .skipsHiddenFiles
              ) else { return [] }
        // A directory listing may insert /private before /var on macOS. Keep the
        // archive's canonical parent and check every leaf before reading it.
        return files.sorted { date($0) > date($1) }.map { folder.appendingPathComponent($0.lastPathComponent) }
    }

    private func date(_ file: URL) -> Date {
        (try? file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
    }

    func load() async throws -> DesignerEvidence {
        let project = try PathValidator.validateSlug(brief.projectID)
        let reviews = contents(root.appendingPathComponent("reviews/\(project)")).compactMap(review)
        let handoffs = root.appendingPathComponent("handoffs")
        guard let checkout = repositories.values.first,
              !repositories.values.contains(where: { PathValidator.isContained(child: handoffs, within: $0) }) else {
            return DesignerEvidence(reviews: reviews, drafts: [])
        }
        // Reuse the digest and path checks used by designer_handoff. A draft can be
        // stale relative to the checkout and still be worth inspecting.
        let archive = HandoffArchive(root: root, checkout: checkout)
        let drafts = contents(handoffs).compactMap { file -> DesignerHandoff? in
            guard file.pathExtension == "json",
                  let draft = try? archive.read(file.deletingPathExtension().lastPathComponent),
                  draft.request.projectID == project, draft.request.threadID == brief.threadID,
                  repositories[draft.request.repo] != nil else { return nil }
            return draft
        }
        return DesignerEvidence(reviews: reviews, drafts: drafts)
    }

    private func review(_ folder: URL) -> DesignerEvidenceReview? {
        let file = folder.appendingPathComponent("report.json")
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        guard UUID(uuidString: folder.lastPathComponent) != nil,
              let data = try? Self.bytes(file), let saved = try? decoder.decode(SavedReview.self, from: data),
              saved.schemaVersion == 1, saved.reviewId == folder.lastPathComponent,
              saved.project == brief.projectID, saved.threadId == brief.threadID else { return nil }

        func image(_ path: String?, _ name: String) -> URL? {
            let expected = folder.appendingPathComponent(name)
            return path == expected.path ? expected : nil
        }
        func key(_ source: CaptureKey.Source, scale: Double) -> CaptureKey {
            CaptureKey(projectFolder: folder.deletingLastPathComponent(), thread: brief.threadID,
                       artifact: saved.artifactId, scale: scale, source: source)
        }

        let captures: [DesignerCapture]
        switch saved.surface {
        case "web":
            guard let cases = saved.cases, cases.count <= 12 else { return nil }
            let plan = try? JSONDecoder().decode(ReviewPlan.self, from: Self.bytes(folder.appendingPathComponent("plan.json")))
            captures = cases.enumerated().map { index, item in
                DesignerCapture(
                    id: index, width: item.width, height: item.height, theme: item.theme,
                    findings: item.findings, manualChecks: item.manualChecks, savedDifference: item.comparison?.diffPercent,
                    key: plan.map { key(.web($0, route: item.route, motion: item.motion, input: item.input), scale: item.displayScale) },
                    file: image(item.imagePath, "view-\(index).png")
                )
            }
        case "native":
            if let width = saved.width, let height = saved.height {
                var identity: CaptureKey?
                if let pid = saved.pid, let window = saved.windowId, let scale = saved.displayScale {
                    identity = key(.native(pid: pid, window: window), scale: scale)
                }
                captures = [DesignerCapture(
                    id: 0, width: width, height: height, theme: nil, findings: [], manualChecks: 0,
                    savedDifference: nil, key: identity, file: image(saved.imagePath, "window.png")
                )]
            } else {
                captures = []
            }
        default: return nil
        }
        return DesignerEvidenceReview(
            id: saved.reviewId, artifact: saved.artifactId, revision: saved.revision,
            saved: date(file), status: saved.status, passed: saved.passed, reason: saved.reason,
            baselineID: saved.baseline, captures: captures
        )
    }
}

public extension StudioStore {
    func designerEvidence(for brief: DesignerBrief) async throws -> DesignerEvidence {
        guard let project = activeProject, brief.projectID == project.id, activeDesignerBrief == brief else {
            throw StudioToolError.failed("Reopen the design brief for this project.")
        }
        var repositories: [String: URL] = [:]
        for repo in project.repos {
            if let path = repo.localPath, let checkout = try? HandoffCheckout(path: path) {
                repositories[repo.fullName] = checkout.root
            }
        }
        let files = EvidenceFiles(root: persistence.rootURL.resolvingSymlinksInPath(), brief: brief, repositories: repositories)
        return try await files.load()
    }
}

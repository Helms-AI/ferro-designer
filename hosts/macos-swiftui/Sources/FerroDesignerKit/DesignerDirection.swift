import Foundation

public enum DesignerDirectionRegion: String, Codable, CaseIterable, Sendable {
    case hero, navigation, typography, imagery, motion, interaction
    public var label: String { rawValue.capitalized }
}

/// A design proposal with the same editorial content as its siblings.
public struct DesignerDirection: Identifiable, Equatable, Codable, Sendable {
    public let id: String
    public let title: String
    public let rationale: String
    public let composition: String
    public let navigation: String
    public let typography: String
    public let imagery: String
    public let motion: String
    public let interaction: String
    public let accent: String
    public let style: Style
    public enum Style: String, Codable, CaseIterable, Sendable {
        case index, editorial, gallery
    }
}

struct DirectionRequest: Codable, Equatable, Sendable {
    let project: String
    let thread: String
    let revision: Int
    let requestID: String
    let brief: String
    let audience: String
    let headline: String
    let body: String
    let action: String
    let product: String?
    let references: [String]
    let exclusions: [String]
    let lessonIDs: [String]
    let trialIDs: [String]
    let rights: String?
    let count: Int
    let widths: [Int]
}

public struct DesignerDirectionDecision: Identifiable, Codable, Equatable, Sendable {
    public let id: String
    public let directionID: String
    public let region: DesignerDirectionRegion
    public let reason: String
    public let rejected: Bool
    public let evidence: String
    public let expiresAt: Date?
    public let supersedes: String?
}

public struct DesignerDirectionBoard: Identifiable, Codable, Equatable, Sendable {
    public let id: String
    public let systemID: String
    public let systemRevision: String
    public let brandName: String
    public let sourceBrief: DesignerBrief
    public let decisionRevision: Int
    public let voice: [String]
    public let rules: [String]
    public let directions: [DesignerDirection]
    public let lessons: [DesignLesson]
    public let trials: [DesignTrial]
    public internal(set) var warnings: [String]
    public internal(set) var decisions: [DesignerDirectionDecision] = []
    var promoted: [String: String]?

    public func remembers(_ region: DesignerDirectionRegion) -> Bool {
        guard let saved = promoted?[region.rawValue] else { return false }
        return saved == activeChoice(for: region)?.id
    }

    public func hasDirectionMemory(_ region: DesignerDirectionRegion) -> Bool {
        promoted?[region.rawValue] != nil
    }
    public internal(set) var revision = 1
    let request: DirectionRequest
    let marks: [DirectionMark]
    public var threadID: String { request.thread }
    public var projectID: String { request.project }
    public var briefRevision: Int { request.revision }
    public var brief: String {
        sourceBrief.summary == request.brief ? sourceBrief.summary : sourceBrief.summary + "\n" + request.brief
    }
    public var headline: String { request.headline }
    public var body: String { request.body }
    public var action: String { request.action }
    public var widths: [Int] { request.widths }

    public func selection(for region: DesignerDirectionRegion) -> String? {
        activeChoice(for: region)?.directionID
    }

    func activeChoice(for region: DesignerDirectionRegion) -> DesignerDirectionDecision? {
        guard let decision = decisions.last(where: { $0.region == region && !$0.rejected }),
              !decisions.contains(where: { $0.supersedes == decision.id }),
              decision.expiresAt.map({ $0 > Date() }) ?? true else { return nil }
        return decision
    }
}

struct DirectionMark: Codable, Equatable, Sendable {
    let id: String
    let role: BrandMarkRole
    let ground: BrandGround
    let revision: String
    var evidence: BrandArtworkEvidence?
}

extension StudioStore {
    @discardableResult
    public func chooseDirection(
        boardID: String, directionID: String, region: DesignerDirectionRegion, reason: String,
        reject: Bool = false, expiresAt: Date? = nil
    ) throws -> DesignerDirectionBoard {
        let note = reason.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !note.isEmpty, note.count <= 2_000, SecretRedactor.redact(note) == note else {
            throw StudioToolError.failed("Record the reason for this choice without private credentials.")
        }
        guard expiresAt.map({ $0 > Date() }) ?? true else {
            throw StudioToolError.failed("Choose a future expiration date.")
        }
        return try editDirectionBoard(id: boardID, requireCurrent: true) { board in
            guard board.directions.contains(where: { $0.id == directionID }) else {
                throw StudioToolError.failed("Choose a direction from this comparison.")
            }
            let previous = board.activeChoice(for: region)
            let superseded = reject && previous?.directionID != directionID ? nil : previous?.id
            let evidence = [board.id, String(board.revision), directionID, region.rawValue].joined(separator: "/")
            board.decisions.append(DesignerDirectionDecision(
                id: UUID().uuidString, directionID: directionID, region: region, reason: note, rejected: reject,
                evidence: evidence, expiresAt: expiresAt, supersedes: superseded))
        }
    }

    @discardableResult
    public func forgetDirection(boardID: String, region: DesignerDirectionRegion) throws -> DesignerDirectionBoard {
        try editDirectionBoard(id: boardID, requireCurrent: false) { board in
            guard !board.hasDirectionMemory(region) else {
                throw StudioToolError.failed("Remove this region from Memories first.")
            }
            guard board.decisions.contains(where: { $0.region == region }) else {
                throw StudioToolError.failed("This region has no saved decisions.")
            }
            board.decisions.removeAll { $0.region == region }
        }
    }

    func editDirectionBoard(
        id: String, requireCurrent: Bool, edit: (inout DesignerDirectionBoard) throws -> Void
    ) throws -> DesignerDirectionBoard {
        guard let observed = directionBoards.first(where: { $0.id == id }) else {
            throw StudioToolError.notFound(kind: "comparison board", id: id)
        }
        let sources = try DirectionSources(store: self, request: observed.request)
        guard sources.system.id == observed.systemID else { throw StudioToolError.failed("The design system changed.") }
        if requireCurrent, sources.system.computeLockSha256() != observed.systemRevision ||
            sources.artwork.map(\.mark) != observed.marks {
            throw StudioToolError.failed("The design system or artwork changed. Start a fresh comparison.")
        }
        if requireCurrent, try !isCurrentDirectionBoard(observed) {
            throw StudioToolError.failed("The brief changed. Start a fresh comparison.")
        }
        directionBoards = try directionArchive.update { boards in
            guard let index = boards.firstIndex(where: { $0.id == id }), boards[index].revision == observed.revision else {
                throw StudioToolError.failed("Someone changed this comparison. Review it before saving.")
            }
            try edit(&boards[index])
            boards[index].revision += 1
        }
        guard let board = directionBoards.first(where: { $0.id == id }) else {
            throw StudioToolError.failed("Could not read this comparison.")
        }
        return board
    }
}

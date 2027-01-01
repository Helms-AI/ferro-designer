import Foundation

public enum DesignerJobState: String, Codable, Sendable {
    case queued, running, paused, completed, cancelled, failed, interrupted
    case waitingForInput = "waiting_for_input"
    case waitingForApproval = "waiting_for_approval"

    public var label: String {
        switch self {
        case .waitingForInput: "Waiting for input"
        case .waitingForApproval: "Waiting for approval"
        default: rawValue.capitalized
        }
    }

    public var isTerminal: Bool { [.completed, .failed, .cancelled, .interrupted].contains(self) }
    public var canPause: Bool { [.queued, .running, .waitingForApproval].contains(self) }
    public var canResume: Bool { self == .paused || self == .waitingForInput }
}

public enum DesignerJobCommand: String, CaseIterable, Codable, Sendable {
    case pause, resume, cancel
    case takeOver = "take_over"
}

struct DesignerJobBrief: Equatable, Sendable {
    let revision: Int
    let decision: Int
    let instructions: String
}

@MainActor
protocol DesignerJobThreads {
    func brief(store: StudioStore, project: String, thread: String) throws -> DesignerJobBrief
    func publish(_ job: DesignerJob, in store: StudioStore) throws
}

struct LiveDesignerJobThreads: DesignerJobThreads {
    func brief(store: StudioStore, project: String, thread: String) throws -> DesignerJobBrief {
        let snapshot = try store.designerThread(projectID: project, threadID: thread)
        guard let brief = snapshot.brief, brief.projectID == project, brief.threadID == thread else {
            throw StudioToolError.failed("Create a project brief in this conversation before delegating.")
        }
        let feedback = snapshot.events.filter { $0.kind == .feedback }.suffix(12).map(\.message)
        let instructions = ([brief.summary] + feedback.map { "Direction from the person in Designer — " + $0 })
            .joined(separator: "\n")
        return DesignerJobBrief(revision: brief.revision, decision: snapshot.decisionRevision, instructions: instructions)
    }

    func publish(_ job: DesignerJob, in store: StudioStore) throws {
        guard let result = job.result else { throw StudioToolError.failed("No draft is ready.") }
        try store.postDesignerJobUpdate(
            projectID: job.projectID, threadID: job.threadID, jobID: job.id,
            requestID: job.id + "-result", message: result)
    }
}

struct DesignerJobRequest: Codable, Equatable, Sendable {
    let project: String
    let thread: String
    let caller: String
    let requestID: String
    let task: String
    let revision: Int
    let acceptance: [String]
    let requiresApproval: Bool
    let timeout: Int
    let maxSpendUSD: Double?
    var specialist: DesignerSpecialist? = nil
    var review: DesignerReviewLimits? = nil
}

struct DesignerDraftBudget: Sendable {
    let maxSpendUSD: Double?
}

public struct DesignerJobApproval: Identifiable, Codable, Equatable, Sendable {
    public let id: String
    public let jobID: String
    public let summary: String
    public let expiresAt: Date
    let scope: DesignerJobScope
    let request: DesignerJobRequest
}

struct DesignerJobScope: Codable, Equatable, Sendable {
    var instructionsDigest: String? = nil
    let systemID: String
    let systemVersion: String
    let decision: Int
    let model: String
    let harness: String
    let directorReview: Bool
}

public struct DesignerJobCheckpoint: Codable, Equatable, Sendable {
    public let cursor: Int
    public let state: DesignerJobState
    public let message: String
    public let timestamp: Date
}

public struct DesignerJob: Identifiable, Codable, Equatable, Sendable {
    public let id: String
    let request: DesignerJobRequest
    let scope: DesignerJobScope
    public var projectID: String { request.project }
    public var threadID: String { request.thread }
    public var task: String { request.task }
    public var state: DesignerJobState { checkpoints.last?.state ?? .queued }
    public var message: String { checkpoints.last?.message ?? "" }
    public internal(set) var checkpoints: [DesignerJobCheckpoint] = []
    public internal(set) var result: String?
    public internal(set) var comparison: DesignerComparison?
    public internal(set) var pendingApproval: DesignerJobApproval?
    var approved: DesignerJobApproval?
    var startedAt: Date?
    var draft: String?
    var controls: [DesignerJobControl] = []
    var publicationPending = false

    /// A reader and the next journal writer must agree on the event and its cursor.
    public func resolvingApproval(at date: Date) -> DesignerJob {
        guard state == .waitingForApproval, let approval = pendingApproval, approval.expiresAt <= date else {
            return self
        }
        var job = self
        job.approved = nil
        job.end(.interrupted, "Approval expired. Request a new draft.", at: approval.expiresAt)
        return job
    }

    mutating func record(_ state: DesignerJobState, _ message: String, at date: Date = Date()) {
        checkpoints.append(DesignerJobCheckpoint(
            cursor: checkpoints.count + 1, state: state, message: message, timestamp: date))
    }
}

struct DesignerJobControl: Codable, Equatable, Sendable {
    let requestID: String
    let caller: String
    let command: DesignerJobCommand
    let cursor: Int
}

struct DesignerJobReceipt {
    let jobID: String
    let requestID: String
    let checkpoint: DesignerJobCheckpoint
}

extension DesignerJob {
    mutating func prepare() {
        guard request.requiresApproval || scope.directorReview else {
            record(.queued, "Waiting for a model.")
            return
        }
        let cap = request.maxSpendUSD.map { " Spending limit of $\($0)." } ?? ""
        let summary = request.review.map { review in
            let revisions = review.passes == 1 ? "1 revision" : "\(review.passes) revisions"
            return "Local draft by \(scope.model). Review by \(review.reviewers.joined(separator: " and ")). Up to \(revisions), \(review.calls) calls and \(request.timeout) seconds total."
        } ?? "Send this brief and task to \(scope.model) for one read-only draft, up to \(request.timeout) seconds." + cap
        pendingApproval = DesignerJobApproval(
            id: UUID().uuidString, jobID: id,
            summary: summary,
            expiresAt: Date().addingTimeInterval(15 * 60), scope: scope, request: request)
        record(.waitingForApproval, "Review the model request in Designer.")
    }

    mutating func end(_ state: DesignerJobState, _ message: String, at date: Date = Date()) {
        pendingApproval = nil
        draft = nil
        record(state, message, at: date)
    }
}

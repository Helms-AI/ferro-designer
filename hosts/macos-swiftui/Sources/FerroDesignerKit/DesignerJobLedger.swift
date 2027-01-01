import Darwin
import Foundation

/// A local worker holds its file description across suspension. The kernel drops it on exit.
/// The separate journal lock covers only a short, synchronous read/modify/write transaction.
final class DesignerJobLease {
    private let descriptor: Int32

    init?(at url: URL) throws {
        let fd = open(url.path, O_RDWR | O_CREAT | O_CLOEXEC | O_NOFOLLOW, 0o600)
        guard fd >= 0 else { throw StudioToolError.failed("Cannot open the Designer job lock.") }
        guard flock(fd, LOCK_EX | LOCK_NB) == 0 else {
            let reason = errno
            close(fd)
            if reason == EWOULDBLOCK { return nil }
            throw StudioToolError.failed("Cannot lock the Designer job.")
        }
        descriptor = fd
    }

    deinit { close(descriptor) }
}

struct DesignerJobLedger {
    struct Records: Codable, Equatable {
        let schemaVersion: Int
        var jobs: [DesignerJob]
        var rollouts: [String: DesignerProjectRollout]?

        func resolvingApprovals(at date: Date) -> Records {
            var snapshot = self
            snapshot.jobs = jobs.map { $0.resolvingApproval(at: date) }
            return snapshot
        }

        func rollout(_ project: String) -> DesignerProjectRollout {
            rollouts?[project] ?? DesignerProjectRollout()
        }

        mutating func save(_ rollout: DesignerProjectRollout, for project: String) {
            if rollouts == nil { rollouts = [:] }
            rollouts?[project] = rollout
        }
    }

    let root: URL
    private var folder: URL { root.appendingPathComponent("designer-jobs", isDirectory: true) }
    private var index: URL { folder.appendingPathComponent("index.json") }

    func read() throws -> [DesignerJob] {
        try records().jobs
    }

    /// Polling is read-only. Recovery and the next write commit the same expiry under the journal lock.
    func records() throws -> Records {
        try storedRecords().resolvingApprovals(at: Date())
    }

    func recoverApprovals() throws -> [DesignerJob] {
        let saved = try storedRecords()
        guard saved.jobs.contains(where: { $0.pendingApproval != nil }) else { return saved.jobs }
        return try update { _ in }
    }

    private func storedRecords() throws -> Records {
        guard FileManager.default.fileExists(atPath: index.path) else { return Records(schemaVersion: 1, jobs: []) }
        let records = try JSONDecoder().decode(Records.self, from: Data(contentsOf: index))
        guard records.schemaVersion == 1 else { throw StudioToolError.failed("Unsupported Designer job version.") }
        return records
    }

    func lease(for id: String) throws -> DesignerJobLease? {
        guard UUID(uuidString: id) != nil else { throw StudioToolError.failed("Invalid job id.") }
        return try DesignerJobLease(at: folder.appendingPathComponent(id + ".lease"))
    }

    func update(_ change: (inout [DesignerJob]) throws -> Void) throws -> [DesignerJob] {
        try transact { try change(&$0.jobs) }.jobs
    }

    func transact(_ change: (inout Records) throws -> Void) throws -> Records {
        try FileManager.default.createDirectory(
            at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        guard let lock = try DesignerJobLease(at: folder.appendingPathComponent("journal.lock")) else {
            throw StudioToolError.failed("Another Designer job is saving. Retry with the same request ID.")
        }
        defer { withExtendedLifetime(lock) {} }
        let previous = try storedRecords()
        var records = previous.resolvingApprovals(at: Date())
        try change(&records)
        if previous != records {
            let data = try JSONEncoder().encode(records)
            try data.write(to: index, options: .atomic)
        }
        return records
    }
}

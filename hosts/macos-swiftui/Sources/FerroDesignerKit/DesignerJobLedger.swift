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
    private struct Records: Codable {
        let schemaVersion: Int
        var jobs: [DesignerJob]
    }

    let root: URL
    private var folder: URL { root.appendingPathComponent("designer-jobs", isDirectory: true) }
    private var index: URL { folder.appendingPathComponent("index.json") }

    func read() throws -> [DesignerJob] {
        guard FileManager.default.fileExists(atPath: index.path) else { return [] }
        let records = try JSONDecoder().decode(Records.self, from: Data(contentsOf: index))
        guard records.schemaVersion == 1 else { throw StudioToolError.failed("Unsupported Designer job version.") }
        return records.jobs
    }

    func lease(for id: String) throws -> DesignerJobLease? {
        guard UUID(uuidString: id) != nil else { throw StudioToolError.failed("Invalid job id.") }
        return try DesignerJobLease(at: folder.appendingPathComponent(id + ".lease"))
    }

    func update(_ change: (inout [DesignerJob]) throws -> Void) throws -> [DesignerJob] {
        try FileManager.default.createDirectory(
            at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        guard let lock = try DesignerJobLease(at: folder.appendingPathComponent("journal.lock")) else {
            throw StudioToolError.failed("Another Designer job is saving. Retry with the same request ID.")
        }
        defer { withExtendedLifetime(lock) {} }
        let previous = try read()
        var records = Records(schemaVersion: 1, jobs: previous)
        try change(&records.jobs)
        if previous != records.jobs {
            let data = try JSONEncoder().encode(records)
            try data.write(to: index, options: .atomic)
        }
        return records.jobs
    }
}

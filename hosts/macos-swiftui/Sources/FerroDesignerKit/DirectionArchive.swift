import Darwin
import Foundation

/// The brief and choices are a local project record, independent of model sessions
/// and of the studio-wide library of reusable lessons.
struct DirectionArchive {
    let root: URL
    private var folder: URL { root.appendingPathComponent("designer-directions", isDirectory: true) }
    private var file: URL { folder.appendingPathComponent("boards.json") }

    private struct Saved: Codable {
        let schemaVersion: Int
        var boards: [DesignerDirectionBoard]
    }

    func read() throws -> [DesignerDirectionBoard] {
        guard FileManager.default.fileExists(atPath: file.path) else { return [] }
        let saved = try JSONDecoder().decode(Saved.self, from: Data(contentsOf: file))
        guard saved.schemaVersion == 1 else { throw StudioToolError.failed("Unsupported comparison board version.") }
        return saved.boards
    }

    func update(_ edit: (inout [DesignerDirectionBoard]) throws -> Void) throws -> [DesignerDirectionBoard] {
        try FileManager.default.createDirectory(
            at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let lock = open(folder.appendingPathComponent("boards.lock").path, O_CREAT | O_RDWR | O_CLOEXEC | O_NOFOLLOW, 0o600)
        guard lock >= 0 else { throw StudioToolError.failed("Cannot open the comparison boards.") }
        defer { close(lock) }
        guard flock(lock, LOCK_EX | LOCK_NB) == 0 else {
            throw StudioToolError.failed("Another editor is saving a board. Retry this request.")
        }
        var boards = try read()
        try edit(&boards)
        try JSONEncoder().encode(Saved(schemaVersion: 1, boards: boards)).write(to: file, options: .atomic)
        return boards
    }
}

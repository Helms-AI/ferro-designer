import XCTest
@testable import FerroDesignerKit

final class UnifiedDiffTests: XCTestCase {
    func testGitAppliesTheDiffExactly() throws {
        let long = (1...400).map { "line \($0)" }
        var edited = long
        edited[2] = "changed"
        edited.insert("added", at: 200)
        edited.removeSubrange(300..<303)
        let cases: [(String, String)] = [
            (long.joined(separator: "\n") + "\n", edited.joined(separator: "\n") + "\n"),
            (long.joined(separator: "\n") + "\n", long.map { $0 + "!" }.joined(separator: "\n") + "\n"),
            ("a\nb", "a\nc"), ("a\nb", "a\nb\n"), ("", "new\nfile\n"), ("old\n", "")
        ]
        for (index, (old, new)) in cases.enumerated() {
            let root = FileManager.default.temporaryDirectory.appendingPathComponent("diff-\(UUID().uuidString)", isDirectory: true)
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: root) }
            let file = root.appendingPathComponent("f.css")
            let patch = root.appendingPathComponent("p.diff")
            if !old.isEmpty { try old.write(to: file, atomically: true, encoding: .utf8) }
            try (UnifiedDiff.make(path: "f.css", old: old, new: new) + "\n").write(to: patch, atomically: true, encoding: .utf8)
            let git = Process()
            git.executableURL = URL(fileURLWithPath: "/usr/bin/git")
            git.arguments = ["apply", patch.path]
            git.currentDirectoryURL = root
            git.environment = ["GIT_CEILING_DIRECTORIES": root.deletingLastPathComponent().path]
            try git.run()
            git.waitUntilExit()
            XCTAssertEqual(git.terminationStatus, 0, "case \(index)")
            XCTAssertEqual((try? String(contentsOf: file, encoding: .utf8)) ?? "", new, "case \(index)")
        }
    }

    func testNoChangeGivesNoDiff() {
        XCTAssertEqual(UnifiedDiff.make(path: "f", old: "a\n", new: "a\n"), "")
    }

    func testSplitKeepsNewFilesAndLinesThatLookLikeHeaders() {
        let first = UnifiedDiff.make(path: "new.css", old: "", new: "a\n\nb\n")
        let second = UnifiedDiff.make(path: "b.sql", old: "-- a/x\n\nkeep\n", new: "\nkeep\n")
        let files = UnifiedDiff.split([first, second].joined(separator: "\n\n"))
        XCTAssertEqual(files.map(\.path), ["new.css", "b.sql"])
        XCTAssertEqual(files.map(\.diff), [first, second])
    }
}

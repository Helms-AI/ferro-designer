import XCTest
import FerroDesignerKit

final class FerroDesignerCliTests: XCTestCase {
    func testCliBinaryIntegrationWhenCoreAvailable() {
        guard let core = FerroCoreBridge.locateCoreBinary() else { return }
        let bridge = FerroCoreBridge(binaryURL: core)
        let res = bridge.run(args: ["tck", "--json"])
        XCTAssertEqual(res.exitCode, 0)
        XCTAssertTrue(res.stdout.contains("\"all_passed\":true"))
        XCTAssertTrue(res.stdout.contains("\"contracts_verified\":7"))

        let denied = bridge.run(args: ["storage-sync", "--json"])
        XCTAssertNotEqual(denied.exitCode, 0)
        XCTAssertTrue(denied.stdout.contains("\"policy_denied\":true"))

        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("ferro-cli-empty-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tmp) }
        let projects = bridge.run(args: ["projects", "--json", "--data-dir", tmp.path])
        XCTAssertEqual(projects.exitCode, 0)
        XCTAssertTrue(projects.stdout.contains("\"projects\":[]"))

        let router = bridge.run(args: ["router", "--json"])
        XCTAssertEqual(router.exitCode, 0)
        XCTAssertTrue(router.stdout.contains("\"detected_ids\":["))
    }

    func testAuditSubcommandJsonAndStrictExitCode() throws {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("ferro-cli-audit-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tmp) }
        try FileManager.default.createDirectory(at: tmp.appendingPathComponent("src"), withIntermediateDirectories: true)
        try Data(".card { color: #123456; padding: 13px; }\n".utf8)
            .write(to: tmp.appendingPathComponent("src/card.css"))

        // Locate built ferro-designer CLI binary relative to the test bundle directory
        let productsDir = Bundle(for: Self.self).bundleURL.deletingLastPathComponent()
        let cliURL = productsDir.appendingPathComponent("ferro-designer")
        XCTAssertTrue(FileManager.default.fileExists(atPath: cliURL.path), "Expected ferro-designer binary at \(cliURL.path)")

        let runCLI: ([String]) throws -> (Int32, String) = { args in
            let proc = Process()
            proc.executableURL = cliURL
            proc.arguments = args
            let outPipe = Pipe()
            proc.standardOutput = outPipe
            proc.standardError = outPipe
            try proc.run()
            proc.waitUntilExit()
            let data = outPipe.fileHandleForReading.readDataToEndOfFile()
            return (proc.terminationStatus, String(decoding: data, as: UTF8.self))
        }

        let (code, output) = try runCLI(["audit", "--repo", tmp.path, "--data-dir", tmp.appendingPathComponent("data").path, "--json"])
        XCTAssertEqual(code, 0)
        let jsonData = Data(output.utf8)
        let parsed = try XCTUnwrap(try JSONSerialization.jsonObject(with: jsonData) as? [String: Any])
        XCTAssertEqual(parsed["schema_version"] as? Int, 1)
        let count = try XCTUnwrap(parsed["violation_count"] as? Int)
        XCTAssertGreaterThan(count, 0)
        let violations = try XCTUnwrap(parsed["violations"] as? [[String: Any]])
        XCTAssertTrue(violations.first?["location"] is String)

        let (strictCode, _) = try runCLI(["audit", "--repo", tmp.path, "--data-dir", tmp.appendingPathComponent("data").path, "--json", "--strict"])
        XCTAssertNotEqual(strictCode, 0)
    }
}

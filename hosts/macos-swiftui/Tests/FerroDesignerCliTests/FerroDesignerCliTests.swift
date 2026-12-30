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
}

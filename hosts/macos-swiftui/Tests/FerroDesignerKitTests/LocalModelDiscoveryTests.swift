import XCTest
@testable import FerroDesignerKit

@MainActor
final class LocalModelDiscoveryTests: XCTestCase {
    private func snapshot(_ response: String) async throws -> HarnessDiscoverySnapshot {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root.appendingPathComponent("models-v1"), withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let report = #"{"timestamp":1,"result":{"source":"ollama.tags","status":"reported","models":[{"id":"old"},{"id":"decision"}]}}"#
        try Data(report.utf8).write(to: root.appendingPathComponent("models-v1/report.json"))
        let discovery = LiveHarnessDiscoveryService(
            configRootURL: root, ollamaBaseURL: try XCTUnwrap(URL(string: "http://127.0.0.1:1")), probeOllama: true,
            modelData: { request in
                if request.url?.path == "/api/tags" && request.httpMethod == "GET" { return Data(response.utf8) }
                struct ModelQuery: Decodable { let model: String }
                guard request.url?.path == "/api/show", request.httpMethod == "POST",
                      let body = request.httpBody else { throw URLError(.badURL) }
                switch try JSONDecoder().decode(ModelQuery.self, from: body).model {
                case "decision": return Data(#"{"capabilities":["decision"]}"#.utf8)
                case "chat": return Data(#"{"capabilities":["completion","tools"]}"#.utf8)
                case "vision": return Data(#"{"capabilities":["vision","completion"]}"#.utf8)
                case "legacy": return Data("{}".utf8)
                default: throw URLError(.badServerResponse)
                }
            })
        return await discovery.discover()
    }

    func testChatRoutesRequireCompletionAndIgnoreStaleReports() async throws {
        let result = try await snapshot(#"{"models":[{"name":"decision"},{"name":"chat"},{"name":"vision"},{"name":"legacy"},{"name":"unavailable"}]}"#)
        XCTAssertTrue(result.ollamaReachable)
        let models = result.providerGroups.flatMap(\.models)
        XCTAssertEqual(Set(models.map(\.id)), ["chat", "vision", "legacy"])
        XCTAssertEqual(models.first { $0.id == "vision" }?.tag, "Vision")
        XCTAssertEqual(models.first { $0.id == "legacy" }?.tag, "Unverified")
    }

    func testDecisionOnlyServerIsReachableWithNoChatModel() async throws {
        let result = try await snapshot(#"{"models":[{"name":"decision"}]}"#)
        XCTAssertTrue(result.ollamaReachable)
        XCTAssertTrue(result.providerGroups.flatMap(\.models).isEmpty)
    }
}

import XCTest
@testable import FerroDesignerKit

private actor RegistryFixture: ThemeTransport {
    private(set) var requests: [URLRequest] = []
    var response = #"{"id":"review-42","status":"pending"}"#

    func answer(_ json: String) { response = json }

    func send(_ request: URLRequest) async throws -> Data {
        requests.append(request)
        return Data(response.utf8)
    }
}

@MainActor
final class ThemeRegistryTests: XCTestCase {
    func testOnlyConfirmedSnapshotIsSentAndReviewIsBoundToRegistry() async throws {
        let stub = RegistryFixture()
        let nonce = UUID().uuidString
        let registry = try XCTUnwrap(ThemeRegistry(base: "https://themes.example.test", authorization: { nonce }, transport: stub))
        let package = try ThemeDraft.fixture.package(from: .ferroCoreDefault())
        let review = try registry.review(package, description: "Night palette", license: .cc0)
        do {
            _ = try await registry.submit(review, confirmed: nil)
            XCTFail("No consent")
        } catch {}
        let changed = try registry.review(package, description: "Night palette", license: .mit)
        do {
            _ = try await registry.submit(changed, confirmed: review)
            XCTFail("Different license")
        } catch {}
        let first = try await registry.submit(review, confirmed: review)
        XCTAssertEqual(first.status, .pending)
        await stub.answer(#"{"id":"review-42","status":"rejected","feedback":"Check contrast."}"#)
        let second = try await registry.status(id: first.id)
        XCTAssertEqual(second.feedback, "Check contrast.")
        let requests = await stub.requests
        XCTAssertEqual(requests.count, 2)
        XCTAssertEqual(requests.map(\.httpMethod), ["POST", "GET"])
        XCTAssertEqual(requests.map(\.url?.path), ["/v1/submissions", "/v1/submissions/review-42"])
        XCTAssertTrue(requests.allSatisfy { $0.value(forHTTPHeaderField: "Authorization") == "Bearer \(nonce)" })
        XCTAssertEqual(requests.first?.httpBody, review.data)
        XCTAssertFalse(review.json.contains(nonce))
        XCTAssertFalse(review.json.contains("ferro-core"))
        let wire = try JSONDecoder().decode(ThemeSubmission.self, from: review.data)
        XCTAssertEqual(wire.theme, package.payload)
        XCTAssertEqual(wire.license, .cc0)
        XCTAssertEqual(wire.description, "Night palette")
        await stub.answer(#"{"id":"other","status":"approved"}"#)
        do {
            _ = try await registry.status(id: first.id)
            XCTFail("Unrelated review")
        } catch {}
    }

    func testReviewLifecycleRejectsMalformedReceipts() async throws {
        let stub = RegistryFixture()
        let registry = try XCTUnwrap(ThemeRegistry(base: "https://themes.example.test", authorization: { UUID().uuidString }, transport: stub))
        for state in ["pending", "validated", "publishing", "approved", "rejected"] {
            await stub.answer(#"{"id":"r1","status":"\#(state)"}"#)
            let result = try? await registry.status(id: "r1")
            XCTAssertEqual(result?.status.rawValue, state)
        }
        await stub.answer(#"{"id":"r1","status":"rejected","feedback":"Colors: \"Ink\", \"Paper\"."}"#)
        let reply = try await registry.status(id: "r1")
        XCTAssertEqual(reply.feedback, #"Colors: "Ink", "Paper"."#)
        for body in [#"{"id":"r1","status":"approved","extra":1}"#,
                     #"{"id":"r1","status":"pending","feedback":null}"#,
                     #"{"id":"r1","status":"validated","feedback":"\u0000"}"#,
                     #"{"id":"r1","status":"unknown"}"#, #"{"status":"pending"}"#,
                     #"{"id":"r1","status":"approved", }"#,
                     #"{"id":"r1","status":"pending","status":"approved"}"#,
                     #"{"id":"r1","status":"pending","feedback":41}"#] {
            await stub.answer(body)
            let result = try? await registry.status(id: "r1")
            XCTAssertNil(result, body)
        }
    }

    func testRemoteFailsClosed() async throws {
        let stub = RegistryFixture()
        for base in [nil, "", "file:///tmp/catalog", "http://example.test", "https://example.test?target=x"] {
            XCTAssertNil(ThemeRegistry(base: base, authorization: { nil }, transport: stub))
        }
        let registry = try XCTUnwrap(ThemeRegistry(base: "https://themes.example.test", authorization: { nil }, transport: stub))
        let package = try ThemeDraft.fixture.package(from: .ferroCoreDefault())
        XCTAssertThrowsError(try registry.review(package, description: "https://example.test", license: .attribution))
        let review = try registry.review(package, description: "Night palette", license: .attribution)
        do {
            _ = try await registry.submit(review, confirmed: review)
            XCTFail("No authorization")
        } catch {}
        do {
            _ = try await registry.status(id: "../private")
            XCTFail("Invalid path")
        } catch {}
        let requests = await stub.requests
        XCTAssertTrue(requests.isEmpty)
    }
}

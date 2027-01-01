import XCTest
@testable import FerroDesigner

/// How a wrapping row breaks its children into rows. Each child keeps its own size.
final class WrappingRowTests: XCTestCase {
    private func rows(_ widths: [CGFloat], within maxWidth: CGFloat, spacing: CGFloat = 8) -> [[Int]] {
        WrappingRow.rows(of: widths.map { CGSize(width: $0, height: 20) }, within: maxWidth, spacing: spacing)
            .map(\.children)
    }

    func testChildrenThatFitShareOneRow() {
        XCTAssertEqual(rows([100, 100, 100], within: 316), [[0, 1, 2]])
    }

    func testTheChildThatDoesNotFitStartsANewRow() {
        XCTAssertEqual(rows([100, 100, 100], within: 315), [[0, 1], [2]])
        XCTAssertEqual(rows([100, 100, 100, 100, 100], within: 220), [[0, 1], [2, 3], [4]])
    }

    func testAChildWiderThanTheRowGetsARowOfItsOwn() {
        XCTAssertEqual(rows([50, 400, 50], within: 200), [[0], [1], [2]])
    }

    func testWithNoLimitEverythingIsOneRow() {
        XCTAssertEqual(rows([100, 100, 100], within: .infinity), [[0, 1, 2]])
        XCTAssertEqual(rows([], within: 100), [])
    }

    func testARowIsAsWideAsItsChildrenAndTheGapsAndAsTallAsItsTallestChild() {
        let sizes = [CGSize(width: 100, height: 20), CGSize(width: 60, height: 34), CGSize(width: 300, height: 12)]

        let rows = WrappingRow.rows(of: sizes, within: 200, spacing: 8)

        XCTAssertEqual(rows.map(\.width), [168, 300])
        XCTAssertEqual(rows.map(\.height), [34, 12])
    }
}

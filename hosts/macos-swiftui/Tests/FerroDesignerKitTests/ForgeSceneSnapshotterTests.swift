import XCTest
@testable import FerroDesignerKit

/// The small pictures of the pass filmstrip: each is a real drawing of the asset at one pass.
@MainActor
final class ForgeSceneSnapshotterTests: XCTestCase {
    private let ink = ForgeSceneInk(
        backdrop: PaletteRGB(hex: "#101014"), rim: PaletteRGB(hex: "#4f8cff"), line: PaletteRGB(hex: "#f2f2f5"), isDark: true
    )
    private let redSlab = ForgeSceneSpec(autoRotate: false, parts: [
        ForgeScenePart(
            name: "slab", shape: .box, width: 2.0, height: 0.5, length: 1.0, colorHex: "#d01010",
            metalness: 0.0, roughness: 0.6, chamfer: 0
        )
    ])

    private func snapshotter() throws -> ForgeSceneSnapshotter {
        guard let made = ForgeSceneSnapshotter(ink: ink) else { throw XCTSkip("This machine has no graphics device to draw with") }
        return made
    }

    /// True when most of the asset's pixels are clearly more red than green and blue.
    private func isRed(_ picture: ScenePicture) -> Bool {
        let red = picture.asset.filter { $0.r > $0.g + 40 && $0.r > $0.b + 40 }
        return red.count * 2 > picture.asset.count
    }

    func testTheCloseUpCameraStandsOnTheLineOfTheAssetsOwnCameraAsNearAsHoldsTheAsset() {
        var scene = redSlab
        scene.cameraPosition = [0, 0, 40]

        let placement = scene.closeUpCamera

        XCTAssertEqual(placement.position.x, 0, accuracy: 0.001)
        XCTAssertEqual(placement.position.y, 0, accuracy: 0.001)
        XCTAssertEqual(placement.position.z, scene.boundingRadius * 2.2, accuracy: 0.001, "2.2 radii back, however far the asset's own camera is")
        XCTAssertEqual(placement.up, .yUp)
    }

    func testTheCloseUpCameraOfAnAssetSeenFromAboveKeepsItsBackAtTheTop() {
        var scene = redSlab
        scene.cameraPosition = [0, 9, 0]

        XCTAssertEqual(scene.closeUpCamera.up, .backUp)
        XCTAssertEqual(scene.closeUpCamera.position.y, scene.boundingRadius * 2.2, accuracy: 0.001)
    }

    func testAPictureHasTheAskedSizeInPixels() throws {
        let image = try XCTUnwrap(try snapshotter().picture(of: redSlab, size: CGSize(width: 72, height: 46), scale: 2))

        XCTAssertEqual(image.width, 144)
        XCTAssertEqual(image.height, 92)
    }

    func testAPictureShowsTheAssetInItsOwnColours() throws {
        let image = try XCTUnwrap(try snapshotter().picture(of: redSlab, size: CGSize(width: 72, height: 46), scale: 2))
        let picture = try ScenePicture(image: image, backdrop: ink.backdrop)

        XCTAssertGreaterThan(picture.asset.count, 400, "the asset fills a good part of the picture")
        XCTAssertTrue(isRed(picture))
    }

    func testThePictureOfTheScaffoldShowsTheShapeWithoutItsColour() throws {
        let image = try XCTUnwrap(
            try snapshotter().picture(of: redSlab.at(.scaffold), size: CGSize(width: 72, height: 46), scale: 2)
        )
        let picture = try ScenePicture(image: image, backdrop: ink.backdrop)

        XCTAssertGreaterThan(picture.asset.count, 400)
        XCTAssertFalse(isRed(picture))
    }

    func testTheWholeAssetIsInsideThePicture() throws {
        let image = try XCTUnwrap(try snapshotter().picture(of: redSlab, size: CGSize(width: 72, height: 46), scale: 2))
        let picture = try ScenePicture(image: image, backdrop: ink.backdrop)

        XCTAssertLessThan(picture.extent.width, 144, "the asset is cut at the sides")
        XCTAssertLessThan(picture.extent.height, 92, "the asset is cut at the top or the bottom")
    }

    func testOneSnapshotterDrawsOneSceneAfterAnother() throws {
        let camera = try snapshotter()
        let size = CGSize(width: 72, height: 46)

        let coloured = try ScenePicture(image: try XCTUnwrap(camera.picture(of: redSlab, size: size, scale: 2)), backdrop: ink.backdrop)
        let blank = try ScenePicture(
            image: try XCTUnwrap(camera.picture(of: redSlab.at(.scaffold), size: size, scale: 2)), backdrop: ink.backdrop
        )
        let again = try ScenePicture(image: try XCTUnwrap(camera.picture(of: redSlab, size: size, scale: 2)), backdrop: ink.backdrop)

        XCTAssertTrue(isRed(coloured))
        XCTAssertFalse(isRed(blank))
        XCTAssertTrue(isRed(again))
    }

    /// A busy machine can hand back the backdrop alone, before the graphics device is ready for the asset.
    func testAnEmptyPictureIsDrawnAgain() throws {
        let camera = try snapshotter()
        let size = CGSize(width: 72, height: 46)
        let drawn = try XCTUnwrap(camera.picture(of: redSlab, size: size, scale: 2))
        let empty = try XCTUnwrap(camera.drawing(of: ForgeSceneSpec(parts: []), size: size, scale: 2))
        var answers = [empty, empty, drawn]

        let picture = ForgeSceneSnapshotter.firstWithAnAsset(pause: 0) { answers.removeFirst() }

        XCTAssertTrue(picture === drawn)
        XCTAssertTrue(answers.isEmpty)
    }

    func testAPictureThatStaysEmptyIsNotHandedOut() throws {
        let camera = try snapshotter()
        let empty = try XCTUnwrap(camera.drawing(of: ForgeSceneSpec(parts: []), size: CGSize(width: 72, height: 46), scale: 2))
        var tries = 0

        XCTAssertNil(ForgeSceneSnapshotter.firstWithAnAsset(pause: 0) { tries += 1; return empty })
        XCTAssertEqual(tries, ForgeSceneSnapshotter.mostTries)
    }

    func testASceneWithoutPartsHasItsEmptyPicture() throws {
        XCTAssertNotNil(try snapshotter().picture(of: ForgeSceneSpec(parts: []), size: CGSize(width: 72, height: 46), scale: 2))
    }
}

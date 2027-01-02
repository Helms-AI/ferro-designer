import XCTest
@testable import FerroDesignerKit

final class BuildIdentityTests: XCTestCase {
    func testDefaultDataAndKeychainBelongToThisBuild() {
        let folder = DesignerDataFolder.url(environment: [:])
        XCTAssertEqual(folder.lastPathComponent, BuildIdentity.dataFolder)
        XCTAssertEqual(KeychainSecretStore().service, BuildIdentity.bundleID)
    }

    func testAChosenDataFolderWins() {
        XCTAssertEqual(DesignerDataFolder.url(environment: ["FERRO_DESIGNER_DATA_DIR": "/tmp/x"]).path, "/tmp/x")
        XCTAssertEqual(DesignerDataFolder.url(environment: ["FERRO_DESIGNER_DATA_DIR": ""]).lastPathComponent, BuildIdentity.dataFolder)
    }

    /// The normal app must keep the folder and keychain entry that people already have.
    func testTheCommittedIdentityIsTheNormalApp() {
        XCTAssertEqual(BuildIdentity.dataFolder, "FerroDesigner")
        XCTAssertEqual(BuildIdentity.bundleID, "ai.helms.ferrodesigner")
        XCTAssertFalse(BuildIdentity.isPreview)
    }
}

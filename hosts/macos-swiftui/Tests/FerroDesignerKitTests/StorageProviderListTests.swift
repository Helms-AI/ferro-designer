import XCTest
@testable import FerroDesignerKit

/// Which storage providers a person is offered, and what each row says.
final class StorageProviderListTests: XCTestCase {
    private var root: URL!
    private var persistence: DiskPersistenceStore!
    private var service: LiveStorageSyncService!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("ferro-storage-list-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        persistence = DiskPersistenceStore(rootURL: root.appendingPathComponent("data", isDirectory: true))
        // No iCloud Drive folder, so the result is the same on every Mac.
        service = LiveStorageSyncService(iCloudRootURL: root.appendingPathComponent("no-icloud", isDirectory: true))
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: root)
    }

    private func providers(_ configs: [String: StorageProviderConfig] = [:]) -> [StorageProviderRecord] {
        service.probeProviders(configs: configs, persistence: persistence)
    }

    private func existingFolder(_ name: String) throws -> String {
        let url = root.appendingPathComponent(name, isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url.path
    }

    private static let folderOnly = ["git", "google-drive", "onedrive", "dropbox", "box"]

    // MARK: Which providers are listed

    func testOnlyProvidersTheAppHasCodeForAreListed() {
        XCTAssertEqual(providers().map(\.id), ["local-vault", "folder", "icloud", "nextcloud-webdav", "s3-compatible"])
    }

    func testTheCatalogSaysWhichProvidersHaveNoCodeOfTheirOwn() {
        XCTAssertEqual(
            StorageProviderCatalog.kinds.filter { $0.reach == .folderOnly }.map(\.id),
            Self.folderOnly
        )
        XCTAssertEqual(
            StorageProviderCatalog.kinds.filter { $0.reach == .builtIn }.map(\.id),
            ["local-vault", "folder", "icloud", "nextcloud-webdav", "s3-compatible"]
        )
        XCTAssertEqual(Set(StorageProviderCatalog.kinds.map(\.id)).count, StorageProviderCatalog.kinds.count, "each ID once")
    }

    func testAProviderWithoutCodeIsListedOnceItHasAFolder() throws {
        // An earlier version let a person give Dropbox a folder. That sync still works, so its row stays.
        let folder = try existingFolder("Dropbox/design")
        let list = providers(["dropbox": StorageProviderConfig(localFolderPath: folder)])
        XCTAssertEqual(list.map(\.id), ["local-vault", "folder", "icloud", "dropbox", "nextcloud-webdav", "s3-compatible"])

        let row = try XCTUnwrap(list.first { $0.id == "dropbox" })
        XCTAssertEqual(row.name, "Dropbox")
        XCTAssertEqual(row.protocolLabel, "Folder")
        XCTAssertEqual(row.platformNote, folder)
        XCTAssertEqual(row.status, "Folder ready")
        XCTAssertTrue(row.isConnected)
        XCTAssertFalse(row.requiresNetwork, "a copy into a folder uses no network")
    }

    func testASettingThatNothingReadsDoesNotListAProvider() {
        // The repository of the Git provider was never used to sync.
        let list = providers([
            "git": StorageProviderConfig(repository: "acme/design"),
            "box": StorageProviderConfig(localFolderPath: "   ")
        ])
        XCTAssertFalse(list.contains { $0.id == "git" })
        XCTAssertFalse(list.contains { $0.id == "box" }, "blank space is not a folder")
    }

    func testNoRowNamesASignInTheAppDoesNotHave() throws {
        let folder = try existingFolder("mirror")
        var configs: [String: StorageProviderConfig] = [:]
        for id in Self.folderOnly { configs[id] = StorageProviderConfig(localFolderPath: folder) }
        for row in providers() + providers(configs) {
            XCTAssertFalse(row.protocolLabel.contains("OAuth"), row.id)
            XCTAssertFalse(row.protocolLabel.contains("Git"), row.id)
            XCTAssertNotEqual(row.status, "Connected · Keychain", row.id)
        }
    }

    // MARK: What a row says

    func testTheFolderProviderIsReadyOnlyWhenItsFolderExists() throws {
        var row = try XCTUnwrap(providers().first { $0.id == "folder" })
        XCTAssertEqual(row.name, "Folder")
        XCTAssertEqual(row.status, "Not configured")
        XCTAssertFalse(row.isConnected)
        XCTAssertFalse(row.requiresNetwork)

        let missing = root.appendingPathComponent("gone").path
        row = try XCTUnwrap(providers(["folder": StorageProviderConfig(localFolderPath: missing)]).first { $0.id == "folder" })
        XCTAssertEqual(row.status, "Folder missing")
        XCTAssertFalse(row.isConnected)
        XCTAssertEqual(row.platformNote, missing)

        let folder = try existingFolder("design")
        row = try XCTUnwrap(providers(["folder": StorageProviderConfig(localFolderPath: folder)]).first { $0.id == "folder" })
        XCTAssertEqual(row.status, "Folder ready")
        XCTAssertTrue(row.isConnected)
        XCTAssertEqual(row.platformNote, folder)
    }

    func testAProviderWithoutCodeWhoseFolderIsGoneSaysSo() throws {
        let missing = root.appendingPathComponent("unplugged-drive").path
        let row = try XCTUnwrap(providers(["onedrive": StorageProviderConfig(localFolderPath: missing)]).first { $0.id == "onedrive" })
        XCTAssertEqual(row.status, "Folder missing")
        XCTAssertFalse(row.isConnected)
    }

    func testASavedFolderWinsSoTheRowSaysFolder() throws {
        // A sync copies into a saved folder and does not call the service, so the row must say the same.
        let folder = try existingFolder("override")
        let list = providers([
            "icloud": StorageProviderConfig(localFolderPath: folder),
            "s3-compatible": StorageProviderConfig(endpointURL: "https://example.com/bucket", localFolderPath: folder)
        ])
        for id in ["icloud", "s3-compatible"] {
            let row = try XCTUnwrap(list.first { $0.id == id })
            XCTAssertEqual(row.protocolLabel, "Folder", id)
            XCTAssertEqual(row.platformNote, folder, id)
            XCTAssertEqual(row.status, "Folder ready", id)
            XCTAssertFalse(row.requiresNetwork, id)
        }
    }

    func testProvidersWithTheirOwnCodeKeepTheirRows() throws {
        let list = providers(["nextcloud-webdav": StorageProviderConfig(endpointURL: "https://cloud.example.com/dav")])
        let vault = try XCTUnwrap(list.first { $0.id == "local-vault" })
        XCTAssertEqual(vault.status, "Connected")
        XCTAssertTrue(vault.isConnected)

        let iCloud = try XCTUnwrap(list.first { $0.id == "icloud" })
        XCTAssertEqual(iCloud.status, "Unavailable", "this test has no iCloud Drive folder")
        XCTAssertFalse(iCloud.isConnected)

        let webDAV = try XCTUnwrap(list.first { $0.id == "nextcloud-webdav" })
        XCTAssertEqual(webDAV.status, "Configured")
        XCTAssertTrue(webDAV.isConnected)
        XCTAssertTrue(webDAV.requiresNetwork)
        XCTAssertEqual(webDAV.endpointURL, "https://cloud.example.com/dav")

        let s3 = try XCTUnwrap(list.first { $0.id == "s3-compatible" })
        XCTAssertEqual(s3.status, "Not configured")
        XCTAssertFalse(s3.isConnected)
    }

    // MARK: Which settings a provider takes

    func testEachProviderTakesOnlyTheSettingsItsSyncReads() throws {
        func settings(_ id: String, _ config: StorageProviderConfig? = nil) throws -> [StorageProviderSetting] {
            StorageProviderCatalog.settings(for: try XCTUnwrap(StorageProviderCatalog.kind(id: id)), config: config)
        }
        XCTAssertEqual(try settings("local-vault"), [])
        XCTAssertEqual(try settings("folder"), [.folder])
        XCTAssertEqual(try settings("icloud"), [], "iCloud Drive needs no setting")
        XCTAssertEqual(try settings("nextcloud-webdav"), [.endpoint])
        XCTAssertEqual(try settings("s3-compatible"), [.endpoint])
        for id in Self.folderOnly {
            XCTAssertEqual(try settings(id), [.folder], id)
        }

        // A folder saved by an earlier version stays editable, so a person can remove it.
        let saved = StorageProviderConfig(localFolderPath: "/tmp/saved")
        XCTAssertEqual(try settings("icloud", saved), [.folder])
        XCTAssertEqual(try settings("s3-compatible", saved), [.endpoint, .folder])
        XCTAssertEqual(try settings("local-vault", saved), [], "the vault takes no setting at all")
    }

    // MARK: Sync

    func testTheFolderProviderCopiesTheDesignSystemIntoItsFolder() async throws {
        let allowed = ProcessPolicy(readOnlyDefault: false, allowStorageSync: true, allowConnectorNetwork: false, allowLocal3dTools: false)
        let system = DesignSystemModel.blank(id: "copy-me", name: "Copy Me", paletteID: .ferro)

        var result = await service.sync(system: system, providerId: "folder", config: nil, persistence: persistence, policy: allowed)
        XCTAssertEqual(result, .failure(.notConfigured("Choose a folder for Folder before syncing.")))

        let folder = try existingFolder("target")
        result = await service.sync(
            system: system, providerId: "folder", config: StorageProviderConfig(localFolderPath: folder),
            persistence: persistence, policy: allowed
        )
        guard case .success = result else { return XCTFail("\(result)") }
        XCTAssertTrue(FileManager.default.fileExists(atPath: folder + "/copy-me.ferro-ds/design-system.json"))

        result = await service.sync(
            system: system, providerId: "folder", config: StorageProviderConfig(localFolderPath: folder),
            persistence: persistence, policy: ProcessPolicy()
        )
        guard case .failure(.policyDenied) = result else { return XCTFail("a copy outside the vault needs Storage Sync: \(result)") }
    }
}

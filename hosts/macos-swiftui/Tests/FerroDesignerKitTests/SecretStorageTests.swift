import FerroWebConnectorsKit
import XCTest
@testable import FerroDesignerKit

final class SecretStorageTests: XCTestCase {
    func testKeychainIsTheDefault() {
        XCTAssertEqual(SecretStorage.mode(in: [:]), .keychain)
        XCTAssertEqual(SecretStorage.mode(in: ["FERRO_DESIGNER_SECRETS": ""]), .keychain)
        XCTAssertEqual(SecretStorage.mode(in: ["FERRO_DESIGNER_SECRETS": "keychain"]), .keychain)
        XCTAssertEqual(SecretStorage.mode(in: ["FERRO_DESIGNER_SECRETS": " Keychain "]), .keychain)
    }

    func testMemoryIsChosenByTheSwitch() {
        XCTAssertEqual(SecretStorage.mode(in: ["FERRO_DESIGNER_SECRETS": "memory"]), .memory)
        XCTAssertEqual(SecretStorage.mode(in: ["FERRO_DESIGNER_SECRETS": " Memory "]), .memory)
    }

    /// A person who sets the switch wants Keychain left alone, so a mistyped value must not reach it.
    func testAMistypedValueNeverReachesKeychain() {
        XCTAssertEqual(SecretStorage.mode(in: ["FERRO_DESIGNER_SECRETS": "memroy"]), .memory)
        XCTAssertEqual(SecretStorage.mode(in: ["FERRO_DESIGNER_SECRETS": "off"]), .memory)
    }

    func testMemoryStorageKeepsEverySecretOutOfKeychain() throws {
        let storage = SecretStorage(mode: .memory)
        // The test stops here when the store is not in memory, so it never writes to a real Keychain.
        let store = try XCTUnwrap(storage.store as? InMemorySecretStore)
        XCTAssertTrue(storage.vault is InMemorySecretVault)

        XCTAssertTrue(store.save(account: "connector.example", secret: "kept-in-memory"))
        XCTAssertEqual(store.load(account: "connector.example"), "kept-in-memory")
        // A second storage is another run: it starts empty.
        XCTAssertNil(SecretStorage(mode: .memory).store.load(account: "connector.example"))
    }

    func testKeychainStorageUsesKeychain() {
        let storage = SecretStorage(mode: .keychain)
        XCTAssertTrue(storage.store is KeychainSecretStore)
        XCTAssertTrue(storage.vault is KeychainSecretVault)
    }

    func testTheSettingsScreenSaysWhereSecretsAre() {
        XCTAssertEqual(SecretStorage(mode: .keychain).summary, "Shared Keychain registry")
        XCTAssertEqual(SecretStorage(mode: .memory).summary, "Secrets kept in memory for this run")
    }

    /// The switch only works when nothing else picks Keychain by itself.
    func testOnlySecretStorageChoosesKeychain() throws {
        let sources = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources", isDirectory: true)
        let files = try XCTUnwrap(FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil))
            .compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" }
        XCTAssertGreaterThan(files.count, 50)

        // With no argument, the sign-in engine's stores fall back to Keychain too.
        let keychainByItself = [
            "KeychainSecretStore(", "KeychainSecretVault(", "KeychainGrantVault()", "KeychainClientRegistrationStore()"
        ]
        let choosers = try files.filter { file in
            let code = try String(contentsOf: file, encoding: .utf8)
            return keychainByItself.contains(where: code.contains)
        }.map(\.lastPathComponent)
        XCTAssertEqual(choosers, ["SecretStorage.swift"])
    }
}

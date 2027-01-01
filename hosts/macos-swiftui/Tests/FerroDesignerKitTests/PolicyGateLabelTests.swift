import XCTest
@testable import FerroDesignerKit

/// The names a person sees for the three things the app does only after they allow it.
final class PolicyGateLabelTests: XCTestCase {
    func testEachSwitchHasAPlainNameAndSaysWhatItAllows() {
        XCTAssertEqual(StudioToolPolicyGate.switches, [.storageSync, .connectorNetwork, .localAssetGeneration])
        XCTAssertEqual(StudioToolPolicyGate.switches.map(\.title), ["Storage Sync", "Connector Network", "Local 3D Tools"])
        for gate in StudioToolPolicyGate.switches {
            XCTAssertFalse(gate.summary.isEmpty, gate.rawValue)
            XCTAssertTrue(gate.summary.hasSuffix("."), "\(gate.rawValue): a summary is a sentence")
            XCTAssertFalse(gate.summary.contains("_"), "\(gate.rawValue): the summary names no identifier")
        }
    }

    func testEachSwitchNamesTheArgumentThatAllowsOneCall() {
        // The same names that a command line or MCP caller passes for one call.
        XCTAssertEqual(
            StudioToolPolicyGate.switches.map(\.settingKey),
            ["allow_storage_sync", "allow_connector_network", "allow_local_3d_tools"]
        )
        XCTAssertEqual(
            StudioToolPolicyGate.switches.map(\.commandLineFlag),
            ["--allow-storage-sync", "--allow-connector-network", "--allow-local-3d-tools"]
        )
        XCTAssertNil(StudioToolPolicyGate.none.settingKey, "a tool without a gate has no switch")
        XCTAssertNil(StudioToolPolicyGate.none.commandLineFlag)
    }

    func testTheConnectorsScreenNamesTheSwitchAsSettingsDoes() {
        XCTAssertEqual(
            ConnectorRow.connectorNetworkIsOff,
            "Turn on \(StudioToolPolicyGate.connectorNetwork.title) in Settings"
        )
    }

    func testAPolicySaysWhetherASwitchIsOn() {
        var policy = ProcessPolicy()
        for gate in StudioToolPolicyGate.switches {
            XCTAssertFalse(policy.allows(gate), "\(gate.rawValue) is off in a new install")
        }
        XCTAssertTrue(policy.allows(.none), "a tool without a gate needs no switch")

        policy.allowConnectorNetwork = true
        XCTAssertTrue(policy.allows(.connectorNetwork))
        XCTAssertFalse(policy.allows(.storageSync))
        policy.allowStorageSync = true
        policy.allowLocal3dTools = true
        XCTAssertTrue(policy.allows(.storageSync))
        XCTAssertTrue(policy.allows(.localAssetGeneration))
    }
}

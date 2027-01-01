import XCTest
@testable import FerroDesignerKit

/// What each row of the Connectors screen says, and the one thing it lets the person do next.
final class ConnectorRowTests: XCTestCase {
    private func record(
        _ id: String = "linear", name: String = "Linear", state: ConnectorState = .notConnected,
        signIn: ConnectorSignInOffer = .oneClick, layer: String = "official", portal: String? = "https://linear.app",
        accounts: [ConnectorAccountSummary] = [], mcp: String? = nil, signedInAs: String? = nil
    ) -> ConnectorRecord {
        ConnectorRecord(
            id: id, name: name, authLabel: "OAuth 2.1", status: "", isConnected: state == .connected,
            resourcesSummary: "Issues and cycles", mcpSource: mcp, category: "issue_tracking",
            categoryDisplayName: "Issue Tracking", portalURL: portal, sourceLayer: layer,
            blockedByPolicy: state == .locked, accounts: accounts,
            defaultAccountLabel: (accounts.first(where: \.isDefault) ?? accounts.first)?.label,
            state: state, signIn: signIn, signedInAs: signedInAs
        )
    }

    private func account(_ label: String, isDefault: Bool = true) -> ConnectorAccountSummary {
        ConnectorAccountSummary(
            accountHandleID: "acct_linear_\(label)_1", providerID: "linear", label: label,
            isDefault: isDefault, status: "Connected", authSource: "oauth"
        )
    }

    private func row(
        _ record: ConnectorRecord, needsOwnClientID: Bool = false, signingIn: Bool = false,
        lastFailure: ConnectorSignInFailure? = nil, hasOldSignIn: Bool = false, signInAllowed: Bool = true
    ) -> ConnectorRow {
        ConnectorRow(
            record: record, needsOwnClientID: needsOwnClientID, signingIn: signingIn, lastFailure: lastFailure,
            hasOldSignIn: hasOldSignIn, signInAllowed: signInAllowed
        )
    }

    func testAServiceWithoutASignInOffersConnect() {
        let row = row(record())
        XCTAssertEqual(row.state, .notConnected)
        XCTAssertEqual(row.status, "Not connected")
        XCTAssertEqual(row.tone, .neutral)
        XCTAssertEqual(row.action, .connect)
        XCTAssertEqual(row.action?.title, "Connect")
        XCTAssertFalse(row.actionIsBlocked)
        XCTAssertFalse(row.isWorking)
        XCTAssertEqual(row.category, "Issue Tracking")
        XCTAssertEqual(row.detail, "Issues and cycles")
        XCTAssertNil(row.note, "A row with nothing to explain has no extra line")
        XCTAssertEqual(row.menuTitle, "More")
        XCTAssertEqual(row.menu, [.openWebsite])
    }

    func testAnOpenSignInSaysWhereToFinishAndOffersCancel() {
        let row = row(record(), signingIn: true)
        XCTAssertEqual(row.state, .connecting)
        XCTAssertEqual(row.status, "Finish signing in in your browser")
        XCTAssertEqual(row.action, .cancel)
        XCTAssertEqual(row.action?.title, "Cancel")
        XCTAssertTrue(row.isWorking)
        XCTAssertEqual(row.menu, [], "Nothing else can be done to the service while its sign-in is open")
    }

    func testASavedSignInShowsTheAccountAndAnAccountMenu() {
        let one = row(record(state: .connected, accounts: [account("default")]))
        XCTAssertEqual(one.status, "Connected", "The label of an unnamed account adds nothing")
        XCTAssertEqual(one.tone, .success)
        XCTAssertNil(one.action, "A connected service needs no button; signing out is in the menu")
        XCTAssertEqual(one.menuTitle, "Account")
        XCTAssertEqual(one.menu, [.openWebsite, .signOutAll(severalAccounts: false)])

        let named = row(record(state: .connected, accounts: [account("work")], signedInAs: "work"))
        XCTAssertEqual(named.status, "Connected · work")
    }

    func testSeveralAccountsCanBeChosenAndSignedOutOneByOne() {
        let accounts = [account("work"), account("personal", isDefault: false)]
        let row = row(record(state: .connected, accounts: accounts, signedInAs: "work"))
        XCTAssertEqual(row.menu, [
            .useAccount(account: "acct_linear_work_1", label: "work", isDefault: true),
            .useAccount(account: "acct_linear_personal_1", label: "personal", isDefault: false),
            .openWebsite,
            .signOut(account: "acct_linear_work_1", label: "work"),
            .signOutAll(severalAccounts: true),
        ])
    }

    func testASignInFromACommandLineToolHasNothingToSignOutOf() {
        let row = row(record("claude-design", name: "Claude Design", state: .connected, signedInAs: "sam@example.com"))
        XCTAssertEqual(row.status, "Connected · sam@example.com")
        XCTAssertEqual(row.menuTitle, "More")
        XCTAssertEqual(row.menu, [.openWebsite])
    }

    func testAnExpiredSignInOffersReconnect() {
        let row = row(record(state: .needsSignIn, accounts: [account("default")]))
        XCTAssertEqual(row.status, "Sign-in expired")
        XCTAssertEqual(row.tone, .warning)
        XCTAssertEqual(row.action, .reconnect)
        XCTAssertEqual(row.action?.title, "Reconnect")
        XCTAssertEqual(row.menu, [.openWebsite, .signOutAll(severalAccounts: false)])
    }

    func testARefusedSignInSaysWhyAndOffersAnotherTry() {
        let refused = ConnectorSignInFailure(code: "plan_required", message: "Your plan for this service does not include this access.")
        let row = row(record(), lastFailure: refused)
        XCTAssertEqual(row.state, .notConnected)
        XCTAssertEqual(row.status, "Sign-in failed", "The status stays short; the sentence goes under the name")
        XCTAssertEqual(row.note, "Your plan for this service does not include this access.")
        XCTAssertEqual(row.tone, .warning)
        XCTAssertEqual(row.action, .tryAgain)
        XCTAssertEqual(row.action?.title, "Try again")

        // With Connector Network off the reason stays, and the status says what to change first.
        let blocked = self.row(record(), lastFailure: refused, signInAllowed: false)
        XCTAssertEqual(blocked.status, "Turn on Connector Network in Settings")
        XCTAssertEqual(blocked.note, "Your plan for this service does not include this access.")
        XCTAssertTrue(blocked.actionIsBlocked)
    }

    func testEveryStatusIsShortEnoughForItsTag() {
        let long = ConnectorSignInFailure(
            code: "registration_refused",
            message: "The service did not accept this app. An administrator may need to allow it."
        )
        let notSetUp = ConnectorSignInFailure(
            code: "setup_unavailable", message: "Sign-in for Google Drive is not set up in this build of Ferro Designer yet."
        )
        let rows = [
            row(record()), row(record(), signingIn: true), row(record(), lastFailure: long),
            row(record(), lastFailure: notSetUp), row(record(), signInAllowed: false),
            row(record(state: .connected, accounts: [account("default")])),
            row(record(state: .needsSignIn, accounts: [account("default")])),
            row(record(state: .locked)), row(record(signIn: .notOffered)), row(record(signIn: .accessKey)),
            row(record(layer: "user_custom"), needsOwnClientID: true),
        ]
        for row in rows {
            XCTAssertLessThanOrEqual(row.status.count, 40, "\(row.status) is a sentence, not a status")
        }
    }

    func testASignInThisBuildCannotDoHasNoButton() {
        let notSetUp = ConnectorSignInFailure(
            code: "setup_unavailable", message: "Sign-in for Figma is not set up in this build of Ferro Designer yet."
        )
        let row = row(record("figma", name: "Figma"), lastFailure: notSetUp)
        XCTAssertEqual(row.state, .unavailable)
        XCTAssertEqual(row.status, "Not available")
        XCTAssertEqual(row.note, "Sign-in for Figma is not set up in this build of Ferro Designer yet.")
        XCTAssertEqual(row.tone, .neutral)
        XCTAssertNil(row.action, "Trying again cannot help, so the row offers no dead button")
    }

    func testAServiceWithNoSignInSaysNotOffered() {
        let row = row(record(signIn: .notOffered))
        XCTAssertEqual(row.state, .unavailable)
        XCTAssertEqual(row.status, "Not offered")
        XCTAssertEqual(row.tone, .neutral)
        XCTAssertNil(row.action)
    }

    func testAnAccessKeyServiceHasNoBrowserSignIn() {
        let row = row(record("s3", name: "S3-Compatible", signIn: .accessKey, portal: nil))
        XCTAssertEqual(row.status, "Uses access keys")
        XCTAssertNil(row.note, "The status already says it")
        XCTAssertNil(row.action, "There is no form for access keys yet, so the row offers no button")
        XCTAssertEqual(row.menu, [])
    }

    func testWithConnectorNetworkOffEverySignInButtonIsDisabledAndSaysWhy() {
        let blocked = "Turn on Connector Network in Settings"
        let connect = row(record(), signInAllowed: false)
        XCTAssertEqual(connect.action, .connect)
        XCTAssertTrue(connect.actionIsBlocked)
        XCTAssertEqual(connect.status, blocked)
        XCTAssertEqual(connect.tone, .neutral)

        let reconnect = row(record(state: .needsSignIn, accounts: [account("default")]), signInAllowed: false)
        XCTAssertEqual(reconnect.action, .reconnect)
        XCTAssertTrue(reconnect.actionIsBlocked)
        XCTAssertEqual(reconnect.status, blocked)

        // What needs no network stays as it is.
        let connected = row(record(state: .connected, accounts: [account("default")]), signInAllowed: false)
        XCTAssertEqual(connected.status, "Connected")
        XCTAssertFalse(connected.actionIsBlocked)
        let cancel = row(record(), signingIn: true, signInAllowed: false)
        XCTAssertEqual(cancel.action, .cancel)
        XCTAssertFalse(cancel.actionIsBlocked)
    }

    func testALockedServiceOffersNothing() {
        let row = row(record(state: .locked), signingIn: true, signInAllowed: false)
        XCTAssertEqual(row.state, .locked)
        XCTAssertEqual(row.status, "Locked by your organization")
        XCTAssertEqual(row.tone, .warning)
        XCTAssertNil(row.action)
        XCTAssertEqual(row.menu, [])
    }

    func testAnAddedServiceAsksForItsClientIDFirst() {
        let added = record("my-api", name: "My API", layer: "user_custom", portal: nil)
        let unset = row(added, needsOwnClientID: true)
        XCTAssertEqual(unset.category, "Custom")
        XCTAssertTrue(unset.isAdded)
        XCTAssertEqual(unset.status, "Needs your OAuth client ID")
        XCTAssertEqual(unset.action, .edit)
        XCTAssertEqual(unset.action?.title, "Edit…")
        XCTAssertFalse(unset.actionIsBlocked, "Editing needs no network")
        XCTAssertEqual(unset.menu, [.removeService], "Edit is the button, so the menu does not repeat it")

        let ready = row(added)
        XCTAssertEqual(ready.action, .connect)
        XCTAssertEqual(ready.menu, [.edit, .removeService])
    }

    func testAnAssistantToolsServerIsNamedWithoutCountingAsASignIn() {
        let row = row(record("mobbin", name: "Mobbin", mcp: "mobbin"))
        XCTAssertEqual(row.state, .notConnected)
        XCTAssertEqual(row.status, "Not connected")
        XCTAssertEqual(row.detail, "Issues and cycles · Your assistant tools use the mobbin MCP server")
    }

    func testATokenFromAnOlderVersionCanBeRemoved() {
        let row = row(record(), hasOldSignIn: true)
        XCTAssertEqual(row.status, "Not connected")
        XCTAssertEqual(row.menu, [.openWebsite, .removeOldSignIn])
    }

    func testEveryMenuItemAndButtonHasAPlainTitle() {
        XCTAssertEqual(ConnectorRow.Action.allCases.map(\.title), ["Connect", "Cancel", "Reconnect", "Try again", "Edit…"])
        XCTAssertEqual(ConnectorRow.MenuItem.useAccount(account: "a", label: "work", isDefault: true).title, "work (Default)")
        XCTAssertEqual(ConnectorRow.MenuItem.useAccount(account: "a", label: "work", isDefault: false).title, "work")
        XCTAssertEqual(ConnectorRow.MenuItem.openWebsite.title, "Open Website")
        XCTAssertEqual(ConnectorRow.MenuItem.edit.title, "Edit…")
        XCTAssertEqual(ConnectorRow.MenuItem.signOut(account: "a", label: "work").title, "Sign Out of work")
        XCTAssertEqual(ConnectorRow.MenuItem.signOutAll(severalAccounts: false).title, "Sign Out")
        XCTAssertEqual(ConnectorRow.MenuItem.signOutAll(severalAccounts: true).title, "Sign Out of All Accounts")
        XCTAssertEqual(ConnectorRow.MenuItem.removeOldSignIn.title, "Remove Old Saved Sign-In")
        XCTAssertEqual(ConnectorRow.MenuItem.removeService.title, "Remove Service")
    }

    func testTheMenuSetsApartWhatRemovesSomething() {
        let keeps: [ConnectorRow.MenuItem] = [.useAccount(account: "a", label: "work", isDefault: true), .openWebsite, .edit]
        let removes: [ConnectorRow.MenuItem] = [
            .signOut(account: "a", label: "work"), .signOutAll(severalAccounts: false), .removeOldSignIn, .removeService
        ]
        XCTAssertEqual(keeps.map(\.removesSomething), [false, false, false])
        XCTAssertEqual(removes.map(\.removesSomething), [true, true, true, true])

        // In every menu the items that remove something come last, so one divider is enough.
        let accounts = [account("work"), account("personal", isDefault: false)]
        let flags = row(record(state: .connected, layer: "user_custom", accounts: accounts)).menu.map(\.removesSomething)
        XCTAssertEqual(flags, [false, false, false, false, true, true, true])
    }
}

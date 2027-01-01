import Foundation

/// One row of the Connectors screen: what it says, and the one thing the person can do next.
///
/// It is made from the same facts as `ConnectorListEntry`, so the screen and `connector_list` agree on the state.
public struct ConnectorRow: Identifiable, Equatable, Sendable {
    public enum Tone: String, Sendable {
        case neutral, success, warning
    }

    /// The row's button. A row has at most one.
    public enum Action: String, CaseIterable, Sendable {
        case connect, cancel, reconnect
        case tryAgain = "try_again"
        case edit

        public var title: String {
            switch self {
            case .connect: return "Connect"
            case .cancel: return "Cancel"
            case .reconnect: return "Reconnect"
            case .tryAgain: return "Try again"
            case .edit: return "Edit…"
            }
        }

        /// True for a button that opens the browser, which Connector Network must allow.
        var startsSignIn: Bool {
            switch self {
            case .connect, .reconnect, .tryAgain: return true
            case .cancel, .edit: return false
            }
        }
    }

    /// What the row's menu offers.
    public enum MenuItem: Equatable, Sendable {
        case useAccount(account: String, label: String, isDefault: Bool)
        case openWebsite
        case edit
        case signOut(account: String, label: String)
        /// Every account of the service, and a token an older version left.
        case signOutAll(severalAccounts: Bool)
        case removeOldSignIn
        case removeService

        public var title: String {
            switch self {
            case .useAccount(_, let label, let isDefault): return isDefault ? "\(label) (Default)" : label
            case .openWebsite: return "Open Website"
            case .edit: return "Edit…"
            case .signOut(_, let label): return "Sign Out of \(label)"
            case .signOutAll(let severalAccounts): return severalAccounts ? "Sign Out of All Accounts" : "Sign Out"
            case .removeOldSignIn: return "Remove Old Saved Sign-In"
            case .removeService: return "Remove Service"
            }
        }

        /// True for an item that deletes a sign-in or a service. The menu sets these apart.
        public var removesSomething: Bool {
            switch self {
            case .signOut, .signOutAll, .removeOldSignIn, .removeService: return true
            case .useAccount, .openWebsite, .edit: return false
            }
        }
    }

    /// What a disabled sign-in button says in place of the status.
    public static let connectorNetworkIsOff = "Turn on Connector Network in Settings"

    public let id: String
    public let name: String
    /// The one category label of the row.
    public let category: String
    public let categoryKey: String
    /// True for a service the person added.
    public let isAdded: Bool
    /// Quiet supporting text: what the service brings in.
    public let detail: String
    public let state: ConnectorState
    /// The one status of the row: a few words, short enough for a tag.
    public let status: String
    /// One sentence that says why, shown under the name. Nil when the status says it all.
    public let note: String?
    public let tone: Tone
    public let action: Action?
    /// True when the button is shown disabled. `status` then says what to change.
    public let actionIsBlocked: Bool
    /// True while the sign-in page is open.
    public let isWorking: Bool
    public let menuTitle: String
    public let menu: [MenuItem]

    /// - Parameters:
    ///   - needsOwnClientID: a service the person added, before they gave its OAuth client ID.
    ///   - signingIn: the sign-in page for this service is open now.
    ///   - lastFailure: why the last sign-in in this session did not finish.
    ///   - hasOldSignIn: an older version left a token for the service in Keychain.
    ///   - signInAllowed: false while Connector Network is off.
    public init(
        record: ConnectorRecord,
        needsOwnClientID: Bool = false,
        signingIn: Bool = false,
        lastFailure: ConnectorSignInFailure? = nil,
        hasOldSignIn: Bool = false,
        signInAllowed: Bool = true
    ) {
        let entry = ConnectorListEntry(
            record: record, needsOwnClientID: needsOwnClientID, signingIn: signingIn, lastFailure: lastFailure
        )
        let isAdded = record.sourceLayer == "user_custom"
        let standing = Self.standing(of: entry, signedInAs: record.signedInAs, needsOwnClientID: needsOwnClientID)
        let blocked = !signInAllowed && (standing.action?.startsSignIn ?? false)

        id = record.id
        name = record.name
        category = isAdded ? "Custom" : record.categoryDisplayName
        categoryKey = record.category
        self.isAdded = isAdded
        detail = record.mcpSource.map { "\(record.resourcesSummary) · Your assistant tools use the \($0) MCP server" }
            ?? record.resourcesSummary
        state = entry.state
        status = blocked ? Self.connectorNetworkIsOff : standing.status
        note = standing.note
        tone = blocked ? .neutral : standing.tone
        action = standing.action
        actionIsBlocked = blocked
        isWorking = entry.state == .connecting
        menu = Self.menu(
            for: entry, isAdded: isAdded, canEdit: isAdded || record.sourceLayer == "project_override",
            editIsTheButton: standing.action == .edit, hasOldSignIn: hasOldSignIn
        )
        menuTitle = entry.accounts.isEmpty ? "More" : "Account"
    }

    private struct Standing {
        let status: String
        var note: String?
        let tone: Tone
        let action: Action?
    }

    private static func standing(of entry: ConnectorListEntry, signedInAs: String?, needsOwnClientID: Bool) -> Standing {
        switch entry.state {
        case .locked:
            return Standing(status: "Locked by your organization", tone: .warning, action: nil)
        case .connecting:
            return Standing(status: "Finish signing in in your browser", tone: .neutral, action: .cancel)
        case .connected:
            let account = signedInAs.flatMap { $0.isEmpty ? nil : $0 }
            return Standing(status: account.map { "Connected · \($0)" } ?? "Connected", tone: .success, action: nil)
        case .needsSignIn:
            return Standing(status: "Sign-in expired", tone: .warning, action: .reconnect)
        case .unavailable:
            if needsOwnClientID {
                return Standing(status: "Needs your OAuth client ID", tone: .neutral, action: .edit)
            }
            if entry.signIn == .notOffered {
                return Standing(status: "Not offered", tone: .neutral, action: nil)
            }
            // The reason is a sentence, so it goes under the name and the status stays short.
            return Standing(status: "Not available", note: entry.reason, tone: .neutral, action: nil)
        case .notConnected:
            if entry.signIn == .accessKey {
                return Standing(status: "Uses access keys", tone: .neutral, action: nil)
            }
            if entry.signIn == .commandLine {
                // The sign-in happens in Terminal, so the row has no button. The note says what to run.
                return Standing(status: "Not connected", note: entry.reason, tone: .neutral, action: nil)
            }
            // A reason here is why the last sign-in was refused. The person can try again.
            if let refused = entry.reason {
                return Standing(status: "Sign-in failed", note: refused, tone: .warning, action: .tryAgain)
            }
            return Standing(status: "Not connected", tone: .neutral, action: .connect)
        }
    }

    private static func menu(
        for entry: ConnectorListEntry, isAdded: Bool, canEdit: Bool, editIsTheButton: Bool, hasOldSignIn: Bool
    ) -> [MenuItem] {
        // A locked service offers nothing. While a sign-in is open, only Cancel applies.
        guard entry.state != .locked, entry.state != .connecting else { return [] }
        var items: [MenuItem] = []
        if entry.accounts.count > 1 {
            items += entry.accounts.map { .useAccount(account: $0.account, label: $0.label, isDefault: $0.isDefault) }
        }
        if entry.portalURL?.isEmpty == false { items.append(.openWebsite) }
        if canEdit, !editIsTheButton { items.append(.edit) }
        if entry.accounts.count > 1, let active = entry.accounts.first(where: \.isDefault) ?? entry.accounts.first {
            items.append(.signOut(account: active.account, label: active.label))
        }
        if !entry.accounts.isEmpty {
            items.append(.signOutAll(severalAccounts: entry.accounts.count > 1))
        } else if hasOldSignIn {
            items.append(.removeOldSignIn)
        }
        if isAdded { items.append(.removeService) }
        return items
    }
}

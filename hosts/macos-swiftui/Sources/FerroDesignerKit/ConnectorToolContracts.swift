import Foundation
import FerroWebConnectorsOAuth

/// Where a service stands for the person. The Connectors screen and the tools report the same value.
public enum ConnectorState: String, Codable, CaseIterable, Sendable {
    case notConnected = "not_connected"
    /// The sign-in page is open and the person has not finished.
    case connecting
    /// Ferro Designer holds a sign-in and can act as that account.
    case connected
    /// The service turned the saved sign-in down and it could not be renewed.
    case needsSignIn = "needs_sign_in"
    /// It cannot sign in as things are. The entry's `reason` says why.
    case unavailable
    /// An organization policy locks it.
    case locked
}

/// How a person signs in to a service.
public enum ConnectorSignInOffer: String, Codable, CaseIterable, Sendable {
    /// One press, then the browser.
    case oneClick = "one_click"
    case accessKey = "access_key"
    /// The person signs in with a command line tool in Terminal. Ferro Designer reads that
    /// sign-in and has no button for it.
    case commandLine = "command_line"
    case notOffered = "not_offered"
}

/// Why a sign-in did not finish. `code` is stable; `message` is written for the person.
public struct ConnectorSignInFailure: Codable, Equatable, Sendable {
    public let code: String
    public let message: String

    public init(code: String, message: String) {
        self.code = code
        self.message = message
    }

    /// An organization policy locks the service. Same code and words as ferro-web's sign-in engine.
    public static let lockedByOrganization = ConnectorSignInFailure(
        code: SignInFailure.policyDenied.code,
        message: SignInFailure.policyDenied.errorDescription ?? "Your organization has locked this service."
    )

    /// True when trying again cannot help until the setup changes.
    var blocksSignIn: Bool {
        code == SignInFailure.setupUnavailable.code || code == SignInFailure.notOffered.code
    }
}

/// One account of a service, as `connector_list` reports it. Never a token.
public struct ConnectorListAccount: Codable, Equatable, Sendable {
    public let account: String
    public let label: String
    public let isDefault: Bool
    public let status: String

    public init(account: String, label: String, isDefault: Bool, status: String) {
        self.account = account
        self.label = label
        self.isDefault = isDefault
        self.status = status
    }

    enum CodingKeys: String, CodingKey {
        case account, label, status
        case isDefault = "is_default"
    }
}

/// One service, as `connector_list` reports it.
public struct ConnectorListEntry: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public let name: String
    public let category: String
    public let categoryDisplay: String
    public let state: ConnectorState
    public let signIn: ConnectorSignInOffer
    /// Why the service is in this state, when there is something to say.
    public let reason: String?
    public let sourceLayer: String
    public let accounts: [ConnectorListAccount]
    public let defaultAccount: String?
    public let portalURL: String?
    /// An MCP server for this service that one of the person's assistant tools has.
    /// The assistant can use it. Ferro Designer does not, so it says nothing about `state`.
    public let assistantMCPServer: String?

    enum CodingKeys: String, CodingKey {
        case id, name, category, state, reason, accounts
        case categoryDisplay = "category_display"
        case signIn = "sign_in"
        case sourceLayer = "source_layer"
        case defaultAccount = "default_account"
        case portalURL = "portal_url"
        case assistantMCPServer = "assistant_mcp_server"
    }

    /// - Parameters:
    ///   - needsOwnClientID: a service the person added, before they gave its OAuth client ID.
    ///   - signingIn: the sign-in page for this service is open now.
    ///   - lastFailure: why the last sign-in in this session did not finish.
    public init(
        record: ConnectorRecord,
        needsOwnClientID: Bool = false,
        signingIn: Bool = false,
        lastFailure: ConnectorSignInFailure? = nil
    ) {
        id = record.id
        name = record.name
        category = record.category
        categoryDisplay = record.categoryDisplayName
        signIn = record.signIn
        sourceLayer = record.sourceLayer
        accounts = record.accounts.map {
            ConnectorListAccount(account: $0.accountHandleID, label: $0.label, isDefault: $0.isDefault, status: $0.status)
        }
        defaultAccount = record.defaultAccountLabel
        portalURL = record.portalURL
        assistantMCPServer = record.mcpSource
        (state, reason) = Self.standing(
            of: record, needsOwnClientID: needsOwnClientID, signingIn: signingIn, lastFailure: lastFailure
        )
    }

    /// The saved facts come first. What happened in this session only fills in when nothing is saved.
    private static func standing(
        of record: ConnectorRecord,
        needsOwnClientID: Bool,
        signingIn: Bool,
        lastFailure: ConnectorSignInFailure?
    ) -> (ConnectorState, String?) {
        switch record.state {
        case .locked:
            return (.locked, "Locked by your organization.")
        case _ where signingIn:
            return (.connecting, "Finish signing in in your browser.")
        case .connected:
            return (.connected, nil)
        case .needsSignIn:
            return (.needsSignIn, "The sign-in expired. Connect again.")
        default:
            break
        }
        switch record.signIn {
        case .notOffered:
            return (.unavailable, "\(record.name) has no sign-in from Ferro Designer.")
        case .accessKey:
            return (.notConnected, "Uses access keys, not a browser sign-in.")
        case .commandLine:
            // What the tool says, when somebody asked it. A failed browser sign-in has nothing to add here.
            return (.notConnected, record.signInNote ?? "\(record.name) signs in through its command line tool.")
        case .oneClick:
            if needsOwnClientID {
                return (.unavailable, "Needs your own OAuth client ID before it can sign in.")
            }
            guard let lastFailure else { return (.notConnected, nil) }
            return (lastFailure.blocksSignIn ? .unavailable : .notConnected, lastFailure.message)
        }
    }
}

/// The answer of `connector_list`.
public struct ConnectorListResult: Codable, Equatable, Sendable {
    public let connectorsDir: String
    public let providerCount: Int
    public let providers: [ConnectorListEntry]

    public init(connectorsDir: String, providers: [ConnectorListEntry]) {
        self.connectorsDir = connectorsDir
        self.providerCount = providers.count
        self.providers = providers
    }

    enum CodingKeys: String, CodingKey {
        case providers
        case connectorsDir = "connectors_dir"
        case providerCount = "provider_count"
    }
}

public enum ConnectorConnectStatus: String, Codable, CaseIterable, Sendable {
    /// The sign-in page is open. The person finishes there.
    case waitingForPerson = "waiting_for_person"
    case connected
    case failed
    case cancelled
}

/// The answer of `connector_connect`. `failure` is set only when `status` is `failed`.
public struct ConnectorConnectResult: Codable, Equatable, Sendable {
    public let connector: String
    public let status: ConnectorConnectStatus
    public let failure: String?
    public let message: String

    public init(connector: String, status: ConnectorConnectStatus, message: String) {
        self.connector = connector
        self.status = status
        self.failure = nil
        self.message = message
    }

    public init(connector: String, failure: ConnectorSignInFailure) {
        self.connector = connector
        self.status = .failed
        self.failure = failure.code
        self.message = failure.message
    }
}

/// What happened to one account when the person signed out.
public struct ConnectorSignOut: Codable, Equatable, Sendable {
    public let account: String
    public let outcome: DisconnectOutcome

    public init(account: String, outcome: DisconnectOutcome) {
        self.account = account
        self.outcome = outcome
    }
}

/// The answer of `connector_disconnect`.
public struct ConnectorDisconnectResult: Codable, Equatable, Sendable {
    public let connector: String
    public let accounts: [ConnectorSignOut]
    public let message: String

    /// `name` is the service's display name.
    public init(connector: String, name: String, accounts: [ConnectorSignOut]) {
        self.connector = connector
        self.accounts = accounts
        if accounts.isEmpty {
            message = "Deleted the saved sign-in for \(name) from Keychain."
        } else if accounts.allSatisfy({ $0.outcome == .revoked }) {
            message = "Signed out of \(name) on this Mac and at the service."
        } else {
            message = "Signed out of \(name) on this Mac. The service was not told, so end the session on its website too."
        }
    }
}

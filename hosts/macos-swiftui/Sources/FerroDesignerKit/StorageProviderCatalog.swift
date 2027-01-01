import Foundation

/// A setting a person can give a storage provider.
public enum StorageProviderSetting: String, CaseIterable, Equatable, Sendable {
    /// A folder on this Mac that the design system is copied into.
    case folder
    /// The HTTPS address the design system is uploaded to.
    case endpoint = "endpoint_url"
}

/// One kind of storage the app knows by ID.
public struct StorageProviderKind: Identifiable, Equatable, Sendable {
    /// What the app can do for the provider with its own code.
    public enum Reach: Equatable, Sendable {
        /// The app has code that puts a design system there.
        case builtIn
        /// The app has no code for the service. It can only copy into a folder the person chose.
        case folderOnly
    }

    public let id: String
    public let name: String
    public let reach: Reach
    /// The setting the provider's own code needs, if it needs one.
    public let ownSetting: StorageProviderSetting?

    public init(id: String, name: String, reach: Reach, ownSetting: StorageProviderSetting? = nil) {
        self.id = id
        self.name = name
        self.reach = reach
        self.ownSetting = ownSetting
    }
}

/// Every storage provider ID the app knows, and the rules for which ones a person is offered.
public enum StorageProviderCatalog {
    public static let localVaultID = "local-vault"
    public static let folderID = "folder"
    public static let iCloudID = "icloud"
    public static let webDAVID = "nextcloud-webdav"
    public static let s3ID = "s3-compatible"

    /// In the order the Storage screen lists them.
    ///
    /// The five `folderOnly` kinds are from earlier versions, which listed them as if the app could sign in to
    /// them. It never could: each one only copies into a folder, as the Folder provider does.
    public static let kinds: [StorageProviderKind] = [
        StorageProviderKind(id: localVaultID, name: "Local Vault", reach: .builtIn),
        StorageProviderKind(id: folderID, name: "Folder", reach: .builtIn, ownSetting: .folder),
        StorageProviderKind(id: iCloudID, name: "iCloud Drive", reach: .builtIn),
        StorageProviderKind(id: "git", name: "Git / GitHub", reach: .folderOnly, ownSetting: .folder),
        StorageProviderKind(id: "google-drive", name: "Google Drive", reach: .folderOnly, ownSetting: .folder),
        StorageProviderKind(id: "onedrive", name: "OneDrive", reach: .folderOnly, ownSetting: .folder),
        StorageProviderKind(id: "dropbox", name: "Dropbox", reach: .folderOnly, ownSetting: .folder),
        StorageProviderKind(id: "box", name: "Box", reach: .folderOnly, ownSetting: .folder),
        StorageProviderKind(id: webDAVID, name: "Nextcloud / WebDAV", reach: .builtIn, ownSetting: .endpoint),
        StorageProviderKind(id: s3ID, name: "S3-Compatible", reach: .builtIn, ownSetting: .endpoint)
    ]

    public static func kind(id: String) -> StorageProviderKind? {
        kinds.first { $0.id == id }
    }

    /// The folder a person saved for a provider, when they saved one.
    public static func savedFolder(in config: StorageProviderConfig?) -> String? {
        guard let folder = config?.localFolderPath?.trimmingCharacters(in: .whitespacesAndNewlines), !folder.isEmpty else {
            return nil
        }
        return folder
    }

    /// Whether a person is offered the provider.
    ///
    /// A provider without code of its own is offered only while it holds a saved folder, because that sync works.
    public static func isOffered(_ kind: StorageProviderKind, config: StorageProviderConfig?) -> Bool {
        switch kind.reach {
        case .builtIn: return true
        case .folderOnly: return savedFolder(in: config) != nil
        }
    }

    /// The settings a person can change for a provider.
    ///
    /// A sync copies into a saved folder before it looks at anything else, so a folder an earlier version saved
    /// stays editable on every provider but the vault. That lets a person remove it.
    public static func settings(for kind: StorageProviderKind, config: StorageProviderConfig?) -> [StorageProviderSetting] {
        guard kind.id != localVaultID else { return [] }
        var settings = kind.ownSetting.map { [$0] } ?? []
        if savedFolder(in: config) != nil, !settings.contains(.folder) {
            settings.append(.folder)
        }
        return settings
    }
}

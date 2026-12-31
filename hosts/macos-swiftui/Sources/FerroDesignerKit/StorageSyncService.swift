import Foundation

// MARK: - Live Storage Sync & Persistent DLQ Retry

public enum StorageSyncError: Error, LocalizedError, Equatable, Sendable {
    case policyDenied(String)
    case notConfigured(String)
    case syncFailed(String)

    public var errorDescription: String? {
        switch self {
        case .policyDenied(let msg): return msg
        case .notConfigured(let msg): return msg
        case .syncFailed(let msg): return msg
        }
    }
}

public protocol StorageSyncing: Sendable {
    func probeProviders(
        configs: [String: StorageProviderConfig],
        secretStore: any SecretStoring,
        persistence: any PersistenceStoring
    ) -> [StorageProviderRecord]

    func sync(
        system: DesignSystemModel,
        providerId: String,
        config: StorageProviderConfig?,
        persistence: any PersistenceStoring,
        policy: ProcessPolicy
    ) async -> Result<String, StorageSyncError>

    func retryDeadLetters(
        items: [DeadLetterRecord],
        systems: [DesignSystemModel],
        configs: [String: StorageProviderConfig],
        persistence: any PersistenceStoring,
        policy: ProcessPolicy
    ) async -> (succeeded: Int, remaining: [DeadLetterRecord])
}

public struct LiveStorageSyncService: StorageSyncing, Sendable {
    public let processRunner: any ProcessRunning
    public let iCloudRootURL: URL

    public init(
        processRunner: any ProcessRunning = LiveProcessRunner(),
        iCloudRootURL: URL? = nil
    ) {
        self.processRunner = processRunner
        self.iCloudRootURL = iCloudRootURL ?? URL(fileURLWithPath: NSHomeDirectory())
            .appendingPathComponent("Library/Mobile Documents/com~apple~CloudDocs", isDirectory: true)
    }

    public func probeProviders(
        configs: [String: StorageProviderConfig],
        secretStore: any SecretStoring,
        persistence: any PersistenceStoring
    ) -> [StorageProviderRecord] {
        let fm = FileManager.default
        let iCloudAvailable = fm.fileExists(atPath: iCloudRootURL.path)
        let gitCfg = configs["git"]
        let gitReady = (gitCfg?.repository?.isEmpty == false) || (gitCfg?.localFolderPath?.isEmpty == false)
        let webdavReady = configs["nextcloud-webdav"]?.endpointURL?.isEmpty == false
        let s3Ready = configs["s3-compatible"]?.endpointURL?.isEmpty == false

        func oauthStatus(_ id: String) -> (String, Bool) {
            if secretStore.hasSecret(account: "storage.\(id)") {
                return ("Connected", true)
            }
            if let folder = configs[id]?.localFolderPath, !folder.isEmpty, fm.fileExists(atPath: folder) {
                return ("Folder ready", true)
            }
            return ("Not configured", false)
        }

        let gdrive = oauthStatus("google-drive")
        let onedrive = oauthStatus("onedrive")
        let dropbox = oauthStatus("dropbox")
        let box = oauthStatus("box")

        return [
            StorageProviderRecord(
                id: "local-vault",
                name: "Local Vault",
                protocolLabel: "Filesystem",
                status: "Connected",
                isConnected: true,
                requiresNetwork: false,
                platformNote: persistence.systemsDirectoryURL.lastPathComponent
            ),
            StorageProviderRecord(
                id: "git",
                name: "Git / GitHub",
                protocolLabel: "Git HTTPS",
                status: gitReady ? "Configured" : "Not configured",
                isConnected: gitReady,
                requiresNetwork: true,
                platformNote: gitCfg?.repository ?? "Configure repo or folder",
                configuredRepo: gitCfg?.repository
            ),
            StorageProviderRecord(
                id: "icloud",
                name: "iCloud Drive",
                protocolLabel: "Container",
                status: iCloudAvailable ? "Available" : "Unavailable",
                isConnected: iCloudAvailable,
                requiresNetwork: true,
                platformNote: iCloudAvailable ? "macOS native container" : "Container not found"
            ),
            StorageProviderRecord(
                id: "google-drive",
                name: "Google Drive",
                protocolLabel: "OAuth PKCE",
                status: gdrive.0,
                isConnected: gdrive.1,
                requiresNetwork: true,
                platformNote: "drive.file scope"
            ),
            StorageProviderRecord(
                id: "onedrive",
                name: "OneDrive",
                protocolLabel: "OAuth PKCE",
                status: onedrive.0,
                isConnected: onedrive.1,
                requiresNetwork: true,
                platformNote: "App folder"
            ),
            StorageProviderRecord(
                id: "dropbox",
                name: "Dropbox",
                protocolLabel: "OAuth PKCE",
                status: dropbox.0,
                isConnected: dropbox.1,
                requiresNetwork: true,
                platformNote: "Scoped access"
            ),
            StorageProviderRecord(
                id: "box",
                name: "Box",
                protocolLabel: "OAuth PKCE",
                status: box.0,
                isConnected: box.1,
                requiresNetwork: true,
                platformNote: "Versioned"
            ),
            StorageProviderRecord(
                id: "nextcloud-webdav",
                name: "Nextcloud / WebDAV",
                protocolLabel: "HTTPS",
                status: webdavReady ? "Configured" : "Not configured",
                isConnected: webdavReady,
                requiresNetwork: true,
                platformNote: configs["nextcloud-webdav"]?.endpointURL ?? "Configure HTTPS endpoint",
                endpointURL: configs["nextcloud-webdav"]?.endpointURL
            ),
            StorageProviderRecord(
                id: "s3-compatible",
                name: "S3-Compatible",
                protocolLabel: "S3 API",
                status: s3Ready ? "Configured" : "Not configured",
                isConnected: s3Ready,
                requiresNetwork: true,
                platformNote: configs["s3-compatible"]?.endpointURL ?? "R2 · MinIO · AWS endpoint",
                endpointURL: configs["s3-compatible"]?.endpointURL
            )
        ]
    }

    public func sync(
        system: DesignSystemModel,
        providerId: String,
        config: StorageProviderConfig?,
        persistence: any PersistenceStoring,
        policy: ProcessPolicy
    ) async -> Result<String, StorageSyncError> {
        if providerId == "local-vault" {
            do {
                let lock = try persistence.saveDesignSystem(system)
                return .success("Saved \(system.id).ferro-ds (\(lock.prefix(12))…)")
            } catch {
                return .failure(.syncFailed(error.localizedDescription))
            }
        }

        guard !policy.readOnlyDefault && policy.allowStorageSync else {
            return .failure(.policyDenied("Enable Storage Sync in Settings → CLI / MCP & Audit."))
        }

        // If a local folder path is configured for any provider, perform an atomic bundle copy.
        if let folderPath = config?.localFolderPath?.trimmingCharacters(in: .whitespacesAndNewlines),
           !folderPath.isEmpty {
            let destRoot = URL(fileURLWithPath: folderPath, isDirectory: true)
            return copyBundle(system: system, into: destRoot, providerId: providerId)
        }

        switch providerId {
        case "icloud":
            guard FileManager.default.fileExists(atPath: iCloudRootURL.path) else {
                return .failure(.notConfigured("iCloud Drive container not available."))
            }
            let targetRoot = iCloudRootURL.appendingPathComponent("FerroDesigner/systems", isDirectory: true)
            return copyBundle(system: system, into: targetRoot, providerId: providerId)

        case "nextcloud-webdav", "s3-compatible":
            guard let rawEndpoint = config?.endpointURL?.trimmingCharacters(in: .whitespacesAndNewlines),
                  let baseURL = URL(string: rawEndpoint),
                  baseURL.scheme == "https" || baseURL.scheme == "http" else {
                return .failure(.notConfigured("Configure an HTTPS endpoint URL for \(providerId)."))
            }
            let targetURL = baseURL.appendingPathComponent("\(system.id)/design-system.json")
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            guard let payload = try? encoder.encode(system) else {
                return .failure(.syncFailed("Failed to encode design system JSON."))
            }
            var req = URLRequest(url: targetURL, timeoutInterval: 20)
            req.httpMethod = "PUT"
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = payload
            do {
                let (_, response) = try await URLSession.shared.data(for: req)
                guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
                    let code = (response as? HTTPURLResponse)?.statusCode ?? 0
                    return .failure(.syncFailed("HTTP \(code) from \(providerId)"))
                }
                return .success("Uploaded \(system.id) to \(providerId) (HTTP \(http.statusCode))")
            } catch {
                return .failure(.syncFailed(SecretRedactor.redact(error.localizedDescription)))
            }

        default:
            return .failure(.notConfigured("Configure folder or endpoint for \(providerId) before syncing."))
        }
    }

    public func retryDeadLetters(
        items: [DeadLetterRecord],
        systems: [DesignSystemModel],
        configs: [String: StorageProviderConfig],
        persistence: any PersistenceStoring,
        policy: ProcessPolicy
    ) async -> (succeeded: Int, remaining: [DeadLetterRecord]) {
        var succeeded = 0
        var remaining: [DeadLetterRecord] = []

        for var item in items {
            // A named system that is gone must stay queued; never upload another one in its place.
            let sys = item.designSystemId.map { id in systems.first(where: { $0.id == id }) } ?? systems.first
            guard let targetSystem = sys else {
                item.attemptCount += 1
                item.lastError = "No design system available to retry."
                remaining.append(item)
                continue
            }
            let res = await sync(
                system: targetSystem,
                providerId: item.providerId,
                config: configs[item.providerId],
                persistence: persistence,
                policy: policy
            )
            switch res {
            case .success:
                succeeded += 1
            case .failure(let err):
                item.attemptCount += 1
                item.lastError = SecretRedactor.redact(err.errorDescription ?? "Retry failed")
                remaining.append(item)
            }
        }
        return (succeeded, remaining)
    }

    private func copyBundle(system: DesignSystemModel, into rootDir: URL, providerId: String) -> Result<String, StorageSyncError> {
        guard let slug = try? PathValidator.validateSlug(system.id) else {
            return .failure(.syncFailed("Invalid design system id '\(system.id)'."))
        }
        let bundleURL = rootDir.appendingPathComponent("\(slug).ferro-ds", isDirectory: true)
        guard PathValidator.isContained(child: bundleURL, within: rootDir) else {
            return .failure(.syncFailed("Destination path escapes target directory."))
        }
        do {
            let lock = try system.saveBundle(to: bundleURL)
            return .success("Synced \(system.id).ferro-ds to \(providerId) (\(lock.prefix(12))…)")
        } catch {
            return .failure(.syncFailed(error.localizedDescription))
        }
    }
}

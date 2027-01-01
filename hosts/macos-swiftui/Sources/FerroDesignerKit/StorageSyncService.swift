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
    /// The providers a person is offered, each with what its row says.
    func probeProviders(
        configs: [String: StorageProviderConfig],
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
        persistence: any PersistenceStoring
    ) -> [StorageProviderRecord] {
        StorageProviderCatalog.kinds.compactMap { kind in
            let config = configs[kind.id]
            guard StorageProviderCatalog.isOffered(kind, config: config) else { return nil }
            return record(for: kind, config: config, persistence: persistence)
        }
    }

    /// What the row of one provider says. It follows `sync`, which copies into a saved folder before it
    /// looks at anything else.
    private func record(
        for kind: StorageProviderKind,
        config: StorageProviderConfig?,
        persistence: any PersistenceStoring
    ) -> StorageProviderRecord {
        if kind.id == StorageProviderCatalog.localVaultID {
            return StorageProviderRecord(
                id: kind.id,
                name: kind.name,
                protocolLabel: "Filesystem",
                status: "Connected",
                isConnected: true,
                requiresNetwork: false,
                platformNote: persistence.systemsDirectoryURL.lastPathComponent
            )
        }

        if let folder = StorageProviderCatalog.savedFolder(in: config) {
            var isDirectory: ObjCBool = false
            let exists = FileManager.default.fileExists(atPath: folder, isDirectory: &isDirectory) && isDirectory.boolValue
            return StorageProviderRecord(
                id: kind.id,
                name: kind.name,
                protocolLabel: kind.id == StorageProviderCatalog.folderID ? "Filesystem" : "Folder",
                status: exists ? "Folder ready" : "Folder missing",
                isConnected: exists,
                requiresNetwork: false,
                platformNote: folder
            )
        }

        switch kind.id {
        case StorageProviderCatalog.iCloudID:
            let available = FileManager.default.fileExists(atPath: iCloudRootURL.path)
            return StorageProviderRecord(
                id: kind.id,
                name: kind.name,
                protocolLabel: "Container",
                status: available ? "Available" : "Unavailable",
                isConnected: available,
                requiresNetwork: true,
                platformNote: available ? "macOS native container" : "Container not found"
            )

        case StorageProviderCatalog.webDAVID, StorageProviderCatalog.s3ID:
            let endpoint = config?.endpointURL.flatMap { $0.isEmpty ? nil : $0 }
            let isS3 = kind.id == StorageProviderCatalog.s3ID
            return StorageProviderRecord(
                id: kind.id,
                name: kind.name,
                protocolLabel: isS3 ? "S3 API" : "HTTPS",
                status: endpoint == nil ? "Not configured" : "Configured",
                isConnected: endpoint != nil,
                requiresNetwork: true,
                platformNote: endpoint ?? (isS3 ? "R2 · MinIO · AWS endpoint" : "Configure HTTPS endpoint"),
                endpointURL: endpoint
            )

        default:
            // The Folder provider before a person chose its folder. A provider without code of its own
            // never gets here, because it is listed only while it holds a folder.
            return StorageProviderRecord(
                id: kind.id,
                name: kind.name,
                protocolLabel: "Filesystem",
                status: "Not configured",
                isConnected: false,
                requiresNetwork: false,
                platformNote: "Any folder on this Mac"
            )
        }
    }

    public func sync(
        system: DesignSystemModel,
        providerId: String,
        config: StorageProviderConfig?,
        persistence: any PersistenceStoring,
        policy: ProcessPolicy
    ) async -> Result<String, StorageSyncError> {
        if providerId == StorageProviderCatalog.localVaultID {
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
        if let folderPath = StorageProviderCatalog.savedFolder(in: config) {
            let destRoot = URL(fileURLWithPath: folderPath, isDirectory: true)
            return copyBundle(system: system, into: destRoot, providerId: providerId)
        }

        switch providerId {
        case StorageProviderCatalog.iCloudID:
            guard FileManager.default.fileExists(atPath: iCloudRootURL.path) else {
                return .failure(.notConfigured("iCloud Drive container not available."))
            }
            let targetRoot = iCloudRootURL.appendingPathComponent("FerroDesigner/systems", isDirectory: true)
            return copyBundle(system: system, into: targetRoot, providerId: providerId)

        case StorageProviderCatalog.webDAVID, StorageProviderCatalog.s3ID:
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
            // Every other provider the app knows only copies into a folder, and this one has none.
            guard let kind = StorageProviderCatalog.kind(id: providerId) else {
                return .failure(.notConfigured("\(providerId) is not a storage provider."))
            }
            return .failure(.notConfigured("Choose a folder for \(kind.name) before syncing."))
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

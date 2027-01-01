import Foundation

/// What happened when a storage sync ran for one provider.
public struct StorageSyncOutcome: Equatable, Sendable {
    public let providerID: String
    public let message: String
    public let succeeded: Bool
}

public extension StudioStore {
    /// Providers a specialty can be routed to.
    nonisolated static let routableProviderIDs = ["claude", "codex", "antigravity", "ollama", "mobbin"]

    /// What a target runs. The chosen effort applies only when the target is the chosen model.
    func modelRun(for target: ResolvedDispatchTarget) -> AssistantModelRun? {
        target.model.flatMap { AssistantModelRun(model: $0, chosenEffort: $0.id == selectedModel?.id ? aiEffort : "") }
    }

    func setExecutionMode(_ mode: ExecutionMode) {
        executionMode = mode
        persistSettings()
        log("router", "Switched execution mode to \(mode.label)")
    }

    func setModelEffort(_ effort: String) {
        aiEffort = effort
        persistSettings()
    }

    /// Syncs one design system to one provider. A failure is queued for retry.
    @discardableResult
    func syncStorage(system: DesignSystemModel, providerID: String, policy: ProcessPolicy) async -> StorageSyncOutcome {
        let result = await storageSyncService.sync(
            system: system, providerId: providerID, config: storageConfigs[providerID], persistence: persistence, policy: policy
        )
        switch result {
        case .success(let message):
            lastStorageStatus = message
            log("storage", message)
            return StorageSyncOutcome(providerID: providerID, message: message, succeeded: true)
        case .failure(let error):
            let message = error.errorDescription ?? "Sync failed."
            lastStorageStatus = message
            deadLetterQueue.append(DeadLetterRecord(
                id: UUID().uuidString, providerId: providerID, designSystemId: system.id,
                reason: message, attemptCount: 1, lastError: message
            ))
            try? persistence.saveDeadLetters(deadLetterQueue)
            log("storage_dlq", "Queued retry for \(providerID): \(message)")
            return StorageSyncOutcome(providerID: providerID, message: message, succeeded: false)
        }
    }

    /// Runs now, or once the assistant has saved its current reply. Changing the open
    /// conversation mid-reply would put that reply in the wrong thread.
    /// Returns true when the operation was put off.
    @discardableResult
    func performWhenAssistantIsIdle(_ operation: @escaping @MainActor (StudioStore) -> Void) -> Bool {
        guard isAssisting else {
            operation(self)
            return false
        }
        Task { [weak self] in
            while self?.isAssisting == true { try? await Task.sleep(nanoseconds: 50_000_000) }
            if let self { operation(self) }
        }
        return true
    }
}

import Foundation

public extension StudioStore {
    var activeDesignerBrief: DesignerBrief? { activeAssistantThread?.designerSnapshot.brief }
    var activeDesignerEvents: [DesignerThreadEvent] { activeAssistantThread?.designerSnapshot.events ?? [] }
    var activeDesignerParticipants: [String] {
        let participants = activeDesignerEvents.filter { [.brief, .update, .question].contains($0.kind) }
        return Set(participants.map(\.actor)).sorted()
    }
    var activeDesignerQuestion: String? {
        activeAssistantThread?.designerSnapshot.pendingQuestion ?? activeDesignerBrief?.openQuestions.first
    }

    func designerThread(projectID: String, threadID: String) throws -> DesignerThreadSnapshot {
        guard projects.contains(where: { $0.id == projectID }) else {
            throw StudioToolError.notFound(kind: "project", id: projectID)
        }
        let archive = try conversationStore.readArchive(for: .project(projectID))
        return try archive.threads[archive.index(of: threadID)].designerSnapshot
    }

    func postDesignerFeedback(_ message: String, artifactID: String? = nil, revision: String? = nil) throws {
        let note = message.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !note.isEmpty else { throw StudioToolError.missingArgument("message") }
        let artifact = artifactID?.trimmingCharacters(in: .whitespacesAndNewlines)
        let version = revision?.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (artifact == nil && version == nil) || (artifact?.isEmpty == false && version?.isEmpty == false) else {
            throw StudioToolError.failed("Choose an artifact and revision together.")
        }
        let scope = effectiveConversationScope
        try conversationStore.updateArchive(for: scope) { archive in
            let index = try archive.index(of: activeAssistantThreadID)
            archive.threads[index].appendDesignerMessage(
                note, author: "You", metadata: DesignerMessageMetadata(
                    requestID: UUID().uuidString, kind: .feedback, artifactID: artifact.map(SecretRedactor.redact),
                    revision: version.map(SecretRedactor.redact)
                )
            )
        }
        refreshDesignerConversation(scope: scope)
    }

    @discardableResult
    func postDesignerJobUpdate(
        projectID: String, threadID: String, jobID: String, requestID: String, message: String
    ) throws -> DesignerThreadEvent {
        guard projects.contains(where: { $0.id == projectID }) else {
            throw StudioToolError.notFound(kind: "project", id: projectID)
        }
        let scope = ConversationScope.project(projectID)
        let key = try designerDigest([projectID, threadID, jobID, requestID])
        let digest = try designerDigest([message])
        let event = try conversationStore.updateArchive(for: scope) { archive -> DesignerThreadEvent in
            let index = try archive.index(of: threadID)
            var thread = archive.threads[index]
            if let (id, info) = thread.designerMetadata?.first(where: { $0.value.requestKey == key }) {
                guard info.payloadDigest == digest, let found = thread.designerSnapshot.events.first(where: { $0.id == id }) else {
                    throw StudioToolError.failed("A different job update was recorded for this request.")
                }
                return found
            }
            guard archive.retiredRequests?.contains(key) != true else {
                throw StudioToolError.failed("The job update was cleared.")
            }
            thread.appendDesignerMessage(
                message, author: "Designer", metadata: DesignerMessageMetadata(
                    requestID: requestID, kind: .job, requestKey: key, payloadDigest: digest, jobID: jobID
                )
            )
            archive.threads[index] = thread
            guard let event = thread.designerSnapshot.events.last else { throw StudioToolError.failed("Missing job event.") }
            return event
        }
        refreshDesignerConversation(scope: scope)
        return event
    }
}

extension StudioStore {
    func refreshDesignerConversation(scope: ConversationScope) {
        guard scope == effectiveConversationScope else { return }
        let inFlight = messages.filter(\.isStreaming)
        let threadID = activeAssistantThreadID
        loadConversationsForEffectiveScope()
        if threadID == activeAssistantThreadID {
            messages.append(contentsOf: inFlight.filter { item in !messages.contains(where: { $0.id == item.id }) })
        }
    }
}

/// Bound when the person sends a prompt. The visible tab can change during model execution.
struct NativeConversationTurn {
    let scope: ConversationScope
    let threadID: String
    let messageID: String
}

extension StudioStore {
    /// Apply a native change to the current on-disk thread. A stale window cannot replace
    /// messages appended by a different client, or restore a deleted conversation.
    func saveNativeConversation(firstPrompt: String?) throws {
        let scope = effectiveConversationScope
        var local = activeAssistantThread.flatMap { $0.scope == scope ? $0 : nil }
            ?? AssistantThread(title: "New conversation", scope: scope)
        let additions = messages.filter { !$0.isStreaming }
        let live = messages.filter(\.isStreaming)
        let selected = local.id
        let saved = try conversationStore.updateArchive(for: scope) { archive in
            if let index = archive.threads.firstIndex(where: { $0.id == selected }) {
                var disk = archive.threads[index]
                guard local.clearedCursor == disk.clearedCursor else { return archive }
                let known = Set(local.messages.map(\.id))
                let positions = Dictionary(disk.messages.enumerated().map { ($1.id, $0) }, uniquingKeysWith: { first, _ in first })
                for item in additions {
                    if let offset = positions[item.id] {
                        if local.messages.first(where: { $0.id == item.id }) != item { disk.messages[offset] = item }
                    } else if !known.contains(item.id) {
                        disk.messages.append(item)
                    }
                }
                if disk.messages != archive.threads[index].messages { disk.updatedAt = ConversationPersistenceStore.isoTimestamp() }
                local = disk
            } else {
                guard !persistedConversationIDs.contains(selected) else { return archive }
                local.messages = additions
            }
            if let firstPrompt, local.title == "New conversation" {
                local.title = ConversationPersistenceStore.deriveThreadTitle(from: firstPrompt)
            }
            if let index = archive.threads.firstIndex(where: { $0.id == selected }) {
                archive.threads[index] = local
            } else {
                archive.threads.insert(local, at: 0)
            }
            archive.activeThreadID = selected
            return archive
        }
        guard let active = saved.threads.first(where: { $0.id == selected }) else {
            loadConversationsForEffectiveScope()
            return
        }
        persistedConversationIDs = Set(saved.threads.map(\.id))
        assistantThreads = saved.threads
        activeAssistantThreadID = active.id
        messages = active.messages + live
    }

    /// When the person navigates away, finish only in the originating thread.
    /// Do not auto-apply a proposal to a different project.
    func finishBackgroundConversation(
        _ turn: NativeConversationTurn, results: [Result<AssistantReply, AssistantError>]
    ) -> Bool {
        guard turn.scope != effectiveConversationScope || turn.threadID != activeAssistantThreadID ||
                !messages.contains(where: { $0.id == turn.messageID }) else { return false }
        do {
            try conversationStore.updateArchive(for: turn.scope) { archive in
                guard let index = archive.threads.firstIndex(where: { $0.id == turn.threadID }),
                      archive.threads[index].messages.contains(where: { $0.id == turn.messageID }) else { return }
                for result in results {
                    switch result {
                    case .success(let reply):
                        archive.threads[index].appendDesignerMessage(
                            reply.text, author: "Designer",
                            metadata: DesignerMessageMetadata(requestID: turn.messageID, kind: .answer, replyTo: turn.messageID),
                            model: reply.modelLabel, proposal: reply.proposal, toolTraces: reply.toolTraces
                        )
                    case .failure(let error):
                        archive.threads[index].appendDesignerMessage(
                            error.localizedDescription, author: "Designer",
                            metadata: DesignerMessageMetadata(requestID: turn.messageID, kind: .failure, replyTo: turn.messageID)
                        )
                    }
                }
            }
            refreshDesignerConversation(scope: turn.scope)
        } catch {
            log("assistant_error", error.localizedDescription)
        }
        return true
    }
}

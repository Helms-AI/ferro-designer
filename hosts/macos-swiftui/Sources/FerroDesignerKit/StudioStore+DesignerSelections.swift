import Foundation

public extension StudioStore {
    /// A choice is a native direction for this exact thread, never a grant to modify a repository.
    func keepDesignerDraft(jobID: String, round: Int) throws {
        let scope = effectiveConversationScope
        guard let project = scope.projectID, let job = try designerJobLedger.read().first(where: {
            $0.id == jobID && $0.projectID == project && $0.threadID == activeAssistantThreadID
        }), job.state == .completed, !job.publicationPending,
              let comparison = job.comparison, comparison.rounds.indices.contains(round) else {
            throw StudioToolError.failed("Reopen the completed review in the original conversation.")
        }
        let revision = "Draft \(round + 1)"
        let text = comparison.rounds[round].draft
        try conversationStore.updateArchive(for: scope) { archive in
            let index = try archive.index(of: job.threadID)
            let snapshot = archive.threads[index].designerSnapshot
            guard snapshot.brief?.revision == job.request.revision,
                  snapshot.events.contains(where: { $0.kind == .job && $0.jobID == jobID }) else {
                throw StudioToolError.failed("The brief changed. Review a new draft before choosing.")
            }
            if let last = snapshot.events.last(where: { $0.kind == .feedback }),
               last.jobID == job.id, last.revision == revision { return }
            archive.threads[index].appendDesignerMessage(
                "Keep this version.\n\(text)", author: "You",
                metadata: DesignerMessageMetadata(requestID: UUID().uuidString, kind: .feedback,
                    artifactID: String(job.task.prefix(120)), revision: revision, jobID: job.id))
        }
        refreshDesignerConversation(scope: scope)
    }
}

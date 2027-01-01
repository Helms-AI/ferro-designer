import Foundation

public enum DesignerConversationTools: StudioToolModule {
    public static let tools: [StudioTool] = [
        tool(.designerBrief, "brief", "Start a project conversation or revise an existing thread's brief", [
            "outcomes": ToolInput.list("What the design should accomplish"),
            "constraints": ToolInput.list("Decisions and requirements to preserve"),
            "references": ToolInput.list("Evidence or reference descriptions"),
            "open_questions": ToolInput.list("Outstanding design questions")
        ], required: ["outcomes"]),
        tool(.designerConsult, "consult", "Ask Designer for a recommendation informed by this thread and its brief", [
            "question": ToolInput.text("Design question")
        ], required: ["thread_id", "question"]),
        tool(.designerConverse, "converse", "Post a terminal update. Only reply=true asks a model for an answer", [
            "message": ToolInput.text("Update or question"),
            "artifact_id": ToolInput.text("Artifact this message describes, paired with revision"),
            "revision": ToolInput.text("Exact artifact revision"),
            "reply": ToolInput.flag("Ask Designer for an answer (default false)")
        ], required: ["thread_id", "message"]),
        StudioTool(StudioCapabilityDescriptor(
            id: .designerProgress, cliVerb: "designer", cliSubverb: "progress", category: "assistant",
            summary: "Read the brief and ordered activity after a cursor without running a model",
            mutatesDisk: false, inputProperties: [
                "project": project, "thread_id": thread, "job_id": ToolInput.text("Job ID instead of a thread"),
                "cursor": ToolInput.integer("Last cursor received, initially 0"),
                "limit": ToolInput.integer("Page size, 1 to 200 (default 100)")
            ], requiredInputs: ["project"]
        )) { context in try await progress(context) }
    ]

    private static let project = ToolInput.text("Existing local Designer project ID")
    private static let thread = ToolInput.text("Thread ID returned by designer_brief")

    private static func tool(
        _ id: StudioCapabilityID, _ verb: String, _ summary: String,
        _ fields: [String: [String: String]], required: [String]
    ) -> StudioTool {
        let inputs = fields.merging([
            "project": project, "thread_id": thread,
            "participant": ToolInput.text("Stable terminal label for this session. Grants no permissions"),
            "request_id": ToolInput.text("Unique ID for this request. Reuse only for an identical retry")
        ]) { first, _ in first }
        return StudioTool(StudioCapabilityDescriptor(
            id: id, cliVerb: "designer", cliSubverb: verb, category: "assistant", summary: summary,
            mutatesDisk: true, inputProperties: inputs, requiredInputs: ["project", "request_id"] + required
        )) { context in try await perform(id, context) }
    }

    @MainActor
    static func progress(_ context: StudioToolContext) async throws -> StudioToolOutput {
        let args = context.arguments
        if args["job_id"] != nil { return try DesignerJobTools.progress(context) }
        let projectID = try args.requiredText("project")
        let threadID = try args.requiredText("thread_id")
        let after = try args.int("cursor", in: 0...Int.max) ?? 0
        let limit = try args.int("limit", in: 1...200) ?? 100
        let snapshot = try context.store.designerThread(projectID: projectID, threadID: threadID)
        guard after <= snapshot.nextCursor else {
            throw StudioToolError.invalidArgument(name: "cursor", reason: "past the end of this conversation")
        }
        let events = snapshot.events.lazy.filter { $0.cursor > after }.prefix(limit)
        let cursor = events.last?.cursor ?? snapshot.nextCursor
        return [
            "thread_id": .string(threadID), "project": .string(projectID), "brief": try ToolValue(encoding: snapshot.brief),
            "events": try ToolValue(encoding: Array(events)), "next_cursor": .int(cursor),
            "has_more": .bool(cursor < snapshot.nextCursor), "pending_question": .text(snapshot.pendingQuestion),
            "decision_revision": .int(snapshot.decisionRevision), "identity_version": .int(DesignerIdentity.current.version)
        ]
    }

    private struct Turn {
        let thread: AssistantThread
        let message: AssistantMessage
        let replay: Bool
    }

    /// The request is recorded before the first suspension, even when a model is unavailable.
    @MainActor
    static func perform(_ id: StudioCapabilityID, _ context: StudioToolContext) async throws -> StudioToolOutput {
        guard context.origin.isExternal else { throw StudioToolError.failed("Answer directly instead of asking Designer again.") }
        let store = context.store
        let args = context.arguments
        let legacy = id == .assistantAsk
        let scope: ConversationScope
        if legacy {
            scope = try StudioTools.conversationScope(context)
        } else {
            _ = try args.requiredText("project")
            scope = .project(try context.project().id)
        }
        let project = scope.projectID.flatMap { store.project($0) } ?? (scope.isGlobal ? store.activeProject : nil)
        let system = args.text("system") != nil && legacy
            ? try context.designSystem() : store.designSystem(forProject: project?.id)
        if system == nil, let bound = project?.designSystemId, !bound.isEmpty {
            throw StudioToolError.notFound(kind: "design system", id: bound)
        }
        let request = try DesignerRequest(id: id, scope: scope, context: context)
        let turn = try store.conversationStore.updateArchive(for: scope) { archive in
            try accept(request, in: &archive, scope: scope, activate: !store.isAssisting)
        }
        store.refreshDesignerConversation(scope: scope)
        if turn.replay || !request.ask {
            return try output(turn: turn, scope: scope, systemID: system?.id)
        }

        await context.ensureHarnesses()
        let specialty = CapabilityDispatchResolver.classify(prompt: request.message, screen: .designSystem).first ?? .uiDesignEye
        let target = store.assistantTargets(for: [specialty]).first ?? store.resolvedDispatchTarget(for: specialty)
        let snapshot = turn.thread.designerSnapshot
        var question = AssistantContext(
            screen: .designSystem, executionMode: store.executionMode, palette: store.activePalette,
            project: project, designSystem: system, routes: store.routes, routedSpecialty: specialty,
            accessMode: .readOnly,
            conversationHistory: Array(turn.thread.messages.dropLast().suffix(store.assistantConfig.maxHistoryTurns)),
            timeoutSeconds: TimeInterval(store.assistantConfig.timeoutSeconds)
        )
        question.designerBrief = snapshot.brief
        question.designerFeedback = snapshot.events.last { $0.kind == .feedback }?.message
        if let projectID = scope.projectID, let system {
            let remembered = store.brandDirectionNotes(projectID: projectID, systemID: system.id)
            if !remembered.isEmpty {
                question.designerFeedback = ([remembered] + [question.designerFeedback].compactMap { $0 }).joined(separator: "\n")
            }
        }
        let prompt = legacy ? request.message : """
        \(request.message)
        Explain the recommendation, rationale, alternatives, supporting evidence and limitations.
        If a fact has not been observed, name the check still needed. Do not claim to have performed it.
        """
        let result = await store.respondUsingTools(
            engine: store.assistantEngine, prompt: prompt, target: target, context: question,
            access: .readOnly(caller: context.origin, isLiveApp: context.isLiveApp)
        )
        let completed = try store.conversationStore.updateArchive(for: scope) { archive in
            let index = try archive.index(of: turn.thread.id)
            var thread = archive.threads[index]
            guard thread.designerMetadata?[turn.message.id]?.requestKey == request.key else {
                throw StudioToolError.failed("The conversation was cleared while Designer was answering.")
            }
            let changed = thread.designerSnapshot.decisionRevision != snapshot.decisionRevision ||
                thread.designerSnapshot.brief?.revision != snapshot.brief?.revision
            let answer: Result<AssistantReply, AssistantError> = changed
                ? .failure(.failed("The brief or user feedback changed. Ask again with the current direction.")) : result
            switch answer {
            case .success(let reply):
                thread.appendDesignerMessage(
                    reply.text, author: "Designer",
                    metadata: DesignerMessageMetadata(requestID: request.id, kind: .answer, replyTo: turn.message.id),
                    model: reply.modelLabel, proposal: reply.proposal, toolTraces: reply.toolTraces
                )
            case .failure(let error):
                thread.appendDesignerMessage(
                    error.errorDescription ?? "Designer could not answer.", author: "Designer",
                    metadata: DesignerMessageMetadata(requestID: request.id, kind: .failure, replyTo: turn.message.id)
                )
            }
            archive.threads[index] = thread
            return Turn(thread: thread, message: turn.message, replay: false)
        }
        store.refreshDesignerConversation(scope: scope)
        return try output(turn: completed, scope: scope, systemID: system?.id)
    }

    private static func accept(
        _ request: DesignerRequest, in archive: inout AssistantScopeArchive, scope: ConversationScope, activate: Bool
    ) throws -> Turn {
        guard archive.retiredRequests?.contains(request.key) != true else {
            throw StudioToolError.failed("This request was cleared. Use a new request ID.")
        }
        for thread in archive.threads {
            if let (messageID, info) = thread.designerMetadata?.first(where: { $0.value.requestKey == request.key }) {
                guard info.payloadDigest == request.digest, let message = thread.messages.first(where: { $0.id == messageID }) else {
                    throw StudioToolError.failed("That request ID was already used for different input.")
                }
                return Turn(thread: thread, message: message, replay: true)
            }
        }
        let index: Int
        if let threadID = request.threadID {
            index = try archive.index(of: threadID)
        } else if request.legacy {
            let thread = ConversationPersistenceStore.ensureActiveThread(in: &archive, scope: scope)
            index = try archive.index(of: thread.id)
        } else {
            let thread = AssistantThread(title: "New conversation", scope: scope)
            archive.threads.insert(thread, at: 0)
            if activate || archive.activeThreadID == nil { archive.activeThreadID = thread.id }
            index = 0
        }
        var thread = archive.threads[index]
        let prior = thread.designerSnapshot.brief
        var metadata = DesignerMessageMetadata(
            requestID: request.id, kind: request.kind, requestKey: request.key, payloadDigest: request.digest,
            artifactID: request.artifactID, revision: request.revision
        )
        if request.kind == .brief, let projectID = scope.projectID {
            metadata.brief = DesignerBrief(
                projectID: projectID, threadID: thread.id, revision: (prior?.revision ?? 0) + 1,
                outcomes: request.outcomes, constraints: request.constraints ?? prior?.constraints ?? [],
                references: request.references ?? prior?.references ?? [],
                openQuestions: request.openQuestions ?? prior?.openQuestions ?? []
            )
        }
        let message = thread.appendDesignerMessage(
            metadata.brief?.summary ?? request.message, author: request.actor, metadata: metadata, model: "External"
        )
        archive.threads[index] = thread
        return Turn(thread: thread, message: message, replay: false)
    }

    private static func output(turn: Turn, scope: ConversationScope, systemID: String?) throws -> StudioToolOutput {
        let snapshot = turn.thread.designerSnapshot
        guard let event = snapshot.events.first(where: { $0.id == turn.message.id }) else {
            throw StudioToolError.failed("Missing request receipt.")
        }
        var output: StudioToolOutput = [
            "thread_id": .string(turn.thread.id), "scope": .string(scope.storageKey), "project": .text(scope.projectID),
            "request_id": .string(event.requestID), "event": try ToolValue(encoding: event), "next_cursor": .int(event.cursor),
            "identity_version": .int(DesignerIdentity.current.version), "status": "accepted"
        ]
        if let brief = turn.thread.designerMetadata?[event.id]?.brief {
            output.fields["brief"] = try ToolValue(encoding: brief)
            output.fields["open_questions"] = .strings(brief.openQuestions)
        }
        guard event.kind == .question else { return output }
        guard let answer = snapshot.events.first(where: { $0.replyTo == event.id }) else {
            output.fields["status"] = "pending"
            return output
        }
        output.fields["response"] = try ToolValue(encoding: answer)
        output.fields["status"] = answer.kind == .failure ? "failed" : "completed"
        output.fields["design_system_id"] = .text(systemID)
        output.fields["prompt"] = .string(event.message)
        output.fields["summary"] = .string(answer.message)
        output.fields["model"] = .text(answer.model)
        output.fields["proposal"] = try ToolValue(encoding: turn.thread.messages.first { $0.id == answer.id }?.proposal)
        if answer.kind == .failure {
            output.fields["ok"] = false
            output.fields["error"] = .string(answer.message)
        }
        return output
    }
}

private struct DesignerRequest {
    let id: String
    let actor: String
    let key: String
    let digest: String
    let threadID: String?
    let message: String
    let artifactID: String?
    let revision: String?
    let legacy: Bool
    let kind: DesignerEventKind
    let outcomes: [String]
    let constraints: [String]?
    let references: [String]?
    let openQuestions: [String]?
    var ask: Bool { kind == .question }

    @MainActor
    init(id operation: StudioCapabilityID, scope: ConversationScope, context: StudioToolContext) throws {
        let args = context.arguments
        legacy = operation == .assistantAsk
        id = try legacy && args.text("request_id") == nil ? UUID().uuidString : args.requiredText("request_id")
        guard id.count <= 160, id == SecretRedactor.redact(id) else {
            throw StudioToolError.invalidArgument(name: "request_id", reason: "use a short, non-sensitive identifier")
        }
        let name = context.clientName.trimmingCharacters(in: .whitespacesAndNewlines)
        let reserved = ["you", "designer", "assistant", "ferro assistant"]
        let label = args.text("participant")
        if let label {
            guard !reserved.contains(label.lowercased()), label.count <= 80,
                  label.rangeOfCharacter(from: .controlCharacters) == nil else {
                throw StudioToolError.invalidArgument(name: "participant", reason: "choose a short terminal label")
            }
        }
        let fallback = name.isEmpty || reserved.contains(name.lowercased()) ? "CLI/MCP" : String(name.prefix(80))
        actor = SecretRedactor.redact(label ?? fallback)
        key = try designerDigest([scope.storageKey, context.origin.rawValue, name, label ?? "", id])
        let relevant = args.values.filter { !["data_dir", "json", "confirm"].contains($0.key) }
        digest = try designerDigest([operation.rawValue, ToolValue.object(relevant).jsonString])
        threadID = try operation == .designerBrief || legacy ? args.text("thread_id") : args.requiredText("thread_id")
        artifactID = args.text("artifact_id").map(SecretRedactor.redact)
        revision = args.text("revision").map(SecretRedactor.redact)
        guard (artifactID == nil) == (revision == nil) else {
            throw StudioToolError.failed("Specify artifact_id and revision together.")
        }
        func list(_ field: String) throws -> [String]? {
            guard let value = args[field] else { return nil }
            let items: [String]
            if case .string(let text) = value, !text.trimmingCharacters(in: .whitespaces).hasPrefix("[") {
                items = [text]
            } else if let strings = try args.decode(field, as: [String].self) {
                items = strings
            } else {
                throw StudioToolError.invalidArgument(name: field, reason: "expected a list of text")
            }
            return items.map { SecretRedactor.redact($0.trimmingCharacters(in: .whitespacesAndNewlines)) }.filter { !$0.isEmpty }
        }
        outcomes = try list("outcomes") ?? []
        constraints = try list("constraints")
        references = try list("references")
        openQuestions = try list("open_questions")
        switch operation {
        case .designerBrief:
            guard !outcomes.isEmpty else { throw StudioToolError.missingArgument("outcomes") }
            kind = .brief
            message = ""
        case .designerConverse:
            kind = try args.bool("reply") == true ? .question : .update
            message = try args.requiredText("message")
        default:
            kind = .question
            message = try args.requiredText(legacy ? "prompt" : "question")
        }
    }
}

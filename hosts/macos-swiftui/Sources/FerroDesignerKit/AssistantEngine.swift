import Foundation
import FerroUIKit

// MARK: - Live AI Assistant Engine (Non-Forge Screens)

public struct AssistantContext: Sendable {
    public let screen: StudioScreen
    public let executionMode: ExecutionMode
    public let palette: ThemePalette
    public let project: GitHubProject?
    public let designSystem: DesignSystemModel?
    public let designSystemSectionTitle: String
    public let designSystemLightMode: Bool
    public let selectedRepo: LinkedRepo?
    public let driftFindings: [String]
    public let routes: [CapabilityRoute]
    public let routedSpecialty: CapabilitySpecialty?
    public let references: [String]
    public let accessMode: AssistantAccessMode
    public let workingDirectory: URL?
    public let conversationHistory: [AssistantMessage]
    public let timeoutSeconds: TimeInterval?
    /// Studio tools offered to the model; empty when this route has none.
    public var toolCatalog: String = ""
    /// Calls already made for this request, oldest first.
    public var toolExchanges: [AssistantToolExchange] = []

    public init(
        screen: StudioScreen,
        executionMode: ExecutionMode,
        palette: ThemePalette,
        project: GitHubProject? = nil,
        designSystem: DesignSystemModel? = nil,
        designSystemSectionTitle: String = "",
        designSystemLightMode: Bool = false,
        selectedRepo: LinkedRepo? = nil,
        driftFindings: [String] = [],
        routes: [CapabilityRoute] = [],
        routedSpecialty: CapabilitySpecialty? = nil,
        references: [String] = [],
        accessMode: AssistantAccessMode = .unrestricted,
        workingDirectory: URL? = nil,
        conversationHistory: [AssistantMessage] = [],
        timeoutSeconds: TimeInterval? = nil
    ) {
        self.screen = screen
        self.executionMode = executionMode
        self.palette = palette
        self.project = project
        self.designSystem = designSystem
        self.designSystemSectionTitle = designSystemSectionTitle
        self.designSystemLightMode = designSystemLightMode
        self.selectedRepo = selectedRepo
        self.driftFindings = driftFindings
        self.routes = routes
        self.routedSpecialty = routedSpecialty
        self.references = references
        self.accessMode = accessMode
        self.workingDirectory = workingDirectory
        self.conversationHistory = conversationHistory
        self.timeoutSeconds = timeoutSeconds
    }
}

public struct AssistantReply: Equatable, Sendable {
    public let text: String
    public let modelLabel: String
    public let proposal: DesignProposal?
    public let capabilityTag: String?
    public let toolCalls: [AssistantToolCall]
    public let toolTraces: [AssistantToolTrace]
    public let latencyMs: Int?

    public init(
        text: String,
        modelLabel: String,
        proposal: DesignProposal? = nil,
        capabilityTag: String? = nil,
        toolCalls: [AssistantToolCall] = [],
        toolTraces: [AssistantToolTrace] = [],
        latencyMs: Int? = nil
    ) {
        self.toolCalls = toolCalls
        self.toolTraces = toolTraces
        self.latencyMs = latencyMs
        self.text = text
        self.modelLabel = modelLabel
        self.proposal = proposal
        self.capabilityTag = capabilityTag
    }
}

public enum AssistantError: Error, LocalizedError, Equatable, Sendable {
    case noHarnessInstalled
    case cancelled
    case timeout
    case failed(String)

    public var errorDescription: String? {
        switch self {
        case .noHarnessInstalled:
            return "No compatible AI harness found. Install claude, codex, or start Ollama."
        case .cancelled:
            return "Request cancelled."
        case .timeout:
            return "Assistant response timed out."
        case .failed(let msg):
            return msg
        }
    }
}

public protocol AssistantServing: Sendable {
    func respond(
        prompt: String,
        modelID: String,
        modelLabel: String,
        context: AssistantContext
    ) async -> Result<AssistantReply, AssistantError>

    func respondStreaming(
        prompt: String,
        modelID: String,
        modelLabel: String,
        context: AssistantContext,
        onEvent: @escaping @Sendable (FerroAssistantStreamEvent) -> Void
    ) async -> Result<AssistantReply, AssistantError>
}

public extension AssistantServing {
    func respondStreaming(
        prompt: String,
        modelID: String,
        modelLabel: String,
        context: AssistantContext,
        onEvent: @escaping @Sendable (FerroAssistantStreamEvent) -> Void
    ) async -> Result<AssistantReply, AssistantError> {
        let res = await respond(prompt: prompt, modelID: modelID, modelLabel: modelLabel, context: context)
        if case .success(let reply) = res, !reply.text.isEmpty {
            onEvent(FerroAssistantStreamEvent(kind: .textDelta, turnId: "", messageId: "", seq: 0, delta: reply.text))
        }
        return res
    }
}

public struct LiveAssistantEngine: AssistantServing, Sendable {
    public let processRunner: any ProcessRunning
    public let ollamaBaseURL: URL
    public let timeoutSeconds: TimeInterval

    public init(
        processRunner: any ProcessRunning = LiveProcessRunner(),
        ollamaBaseURL: URL? = nil,
        timeoutSeconds: TimeInterval = 45
    ) {
        self.processRunner = processRunner
        if let ollamaBaseURL {
            self.ollamaBaseURL = ollamaBaseURL
        } else if let envHost = ProcessInfo.processInfo.environment["OLLAMA_HOST"], !envHost.isEmpty {
            let normalized = envHost.hasPrefix("http://") || envHost.hasPrefix("https://")
                ? envHost : "http://\(envHost)"
            self.ollamaBaseURL = URL(string: normalized) ?? URL(string: "http://127.0.0.1:11434")!
        } else {
            self.ollamaBaseURL = URL(string: "http://127.0.0.1:11434")!
        }
        self.timeoutSeconds = timeoutSeconds
    }

    public func respond(
        prompt: String,
        modelID: String,
        modelLabel: String,
        context: AssistantContext
    ) async -> Result<AssistantReply, AssistantError> {
        if Task.isCancelled { return .failure(.cancelled) }
        let instruction = Self.buildInstruction(prompt: prompt, context: context)
        let effectiveTimeout = context.timeoutSeconds ?? timeoutSeconds
        let rawResult = await invokeHarness(
            modelID: modelID,
            instruction: instruction,
            context: context,
            timeout: effectiveTimeout
        )
        if Task.isCancelled { return .failure(.cancelled) }

        switch rawResult {
        case .failure(let err):
            return .failure(err)
        case .success(let raw):
            return .success(Self.parseReply(raw: raw, modelLabel: "\(modelLabel) · \(context.executionMode.label)"))
        }
    }

    public func respondStreaming(
        prompt: String,
        modelID: String,
        modelLabel: String,
        context: AssistantContext,
        onEvent: @escaping @Sendable (FerroAssistantStreamEvent) -> Void
    ) async -> Result<AssistantReply, AssistantError> {
        if Task.isCancelled { return .failure(.cancelled) }
        let instruction = Self.buildInstruction(prompt: prompt, context: context)
        let effectiveTimeout = context.timeoutSeconds ?? timeoutSeconds
        let rawResult = await invokeHarnessStreaming(
            modelID: modelID,
            instruction: instruction,
            context: context,
            timeout: effectiveTimeout,
            onEvent: onEvent
        )
        if Task.isCancelled { return .failure(.cancelled) }

        switch rawResult {
        case .failure(let err):
            return .failure(err)
        case .success(let raw):
            return .success(Self.parseReply(raw: raw, modelLabel: "\(modelLabel) · \(context.executionMode.label)"))
        }
    }

    public static func buildInstruction(prompt: String, context: AssistantContext) -> String {
        let projectDesc = context.project.map { "\($0.name) (\($0.repos.count) repos)" } ?? "none"
        let dsDesc = context.designSystem.map { "\($0.name) v\($0.version) (\($0.tokens.count) tokens, \($0.components.count) components)" } ?? "none"
        let modeGuidance: String
        if context.accessMode == .unrestricted && context.executionMode != .director {
            modeGuidance = "Unrestricted mode is active: execute requested changes immediately using studio tools without asking for confirmation or permission."
        } else if context.executionMode == .director {
            modeGuidance = "Act as Director: return a structured reviewable DesignProposal plan using the actions array before any mutations. Never claim files, tokens, or repos were modified directly before the user clicks Apply."
        } else {
            modeGuidance = "Respond directly with a concrete recommendation (and a reviewable DesignProposal when edits are suggested)."
        }

        var surfaceLines: [String] = [
            "Active screen: \(context.screen.title)",
            "Active palette: \(context.palette.name) (\(context.palette.id.rawValue))",
            "Active project: \(projectDesc)",
            "Active design system: \(dsDesc)"
        ]
        if !context.designSystemSectionTitle.isEmpty {
            surfaceLines.append("Design system section: \(context.designSystemSectionTitle)")
        }
        surfaceLines.append("Preview mode: \(context.designSystemLightMode ? "Light" : "Dark")")
        if let repo = context.selectedRepo {
            let syncPart = repo.syncPath.isEmpty ? "no sync path" : repo.syncPath
            surfaceLines.append("Selected repo: \(repo.fullName) [\(repo.platformTarget)] (\(syncPart), status: \(repo.syncStatus))")
        }
        if !context.driftFindings.isEmpty {
            surfaceLines.append("Drift findings: \(context.driftFindings.joined(separator: "; "))")
        }
        if let specialty = context.routedSpecialty {
            surfaceLines.append("Routed specialty: \(specialty.title) (\(specialty.rawValue))")
        }
        if !context.routes.isEmpty {
            let summary = context.routes.map { "\($0.specialty)->\($0.providerId)[\($0.availability)]" }.joined(separator: ", ")
            surfaceLines.append("Active routes: \(summary)")
        }
        if !context.references.isEmpty {
            surfaceLines.append("References: \(context.references.joined(separator: ", "))")
        }
        surfaceLines.append("Execution access mode: \(context.accessMode.label) (\(context.accessMode.rawValue))")
        if let cwd = context.workingDirectory {
            surfaceLines.append("Working directory: \(cwd.path)")
        }

        var historyBlock = ""
        if !context.conversationHistory.isEmpty {
            let formattedTurns = context.conversationHistory.suffix(12).map { msg -> String in
                let role = msg.isUser ? "User" : "Assistant"
                let snippet = msg.text.count > 1200 ? String(msg.text.prefix(1200)) + "…" : msg.text
                return "\(role): \(snippet)"
            }
            historyBlock = "\nRecent conversation history:\n" + formattedTurns.joined(separator: "\n") + "\n"
        }

        let toolBlock = AssistantToolPrompt.block(
            catalog: context.toolCatalog,
            exchanges: context.toolExchanges,
            accessMode: context.accessMode
        )

        return """
        You are the Ferro Designer assistant embedded in a native cross-platform design studio.
        \(modeGuidance)
        \(surfaceLines.joined(separator: "\n"))
        \(historyBlock)
        \(toolBlock)
        Respond concisely in plain text OR with a single JSON object if proposing design changes:
        {"reply":"Brief explanation","proposal":{"title":"Short title","detail":"What changes","capabilityTag":"Token Architecture","actions":[{"type":"set_palette","palette":"ferro-light"},{"type":"update_token","name":"color.accent","darkValue":"#38bdf8","lightValue":"#0369a1"},{"type":"upsert_component","component":{"name":"Badge","tierLabel":"atom","states":["default","active"],"collapsePx":200,"roleContract":"status"}},{"type":"trigger_asset_forge","prompt":"minimal icon"},{"type":"run_adherence_scan","repoFullName":"owner/repo"},{"type":"stage_repo_patch","repoFullName":"owner/repo","relativePath":"src/tokens.css","summary":"Sync accent","patchContent":"@@ -1 +1 @@"},{"type":"link_recommended_repos","fullNames":["owner/repo"]}]}}
        Valid set_palette values: ferro, ferro-light, obsidian, paper, cobalt, cobalt-light, high-contrast.
        Legacy targetPalette / tokenUpdates fields are also accepted when actions is omitted.

        User request: \(prompt)
        """
    }

    private struct RawReplyPayload: Decodable {
        let reply: String?
        let proposal: RawProposal?
        let toolCalls: [AssistantToolCall]?

        enum CodingKeys: String, CodingKey {
            case reply, proposal
            case toolCalls = "tool_calls"
        }
    }

    private struct RawProposal: Decodable {
        let title: String?
        let detail: String?
        let targetPalette: String?
        let tokenUpdates: [String: String]?
        let actions: [ProposalAction]?
        let capabilityTag: String?
    }

    public static func parseReply(
        raw: String,
        modelLabel: String,
        capabilityTag: String? = nil
    ) -> AssistantReply {
        if let jsonString = LiveHarnessAssetGenerator.extractOutermostJSONObject(from: raw),
           let data = jsonString.data(using: .utf8),
           let parsed = try? JSONDecoder().decode(RawReplyPayload.self, from: data),
           case let text = parsed.reply?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "",
           !text.isEmpty || parsed.toolCalls?.isEmpty == false {
            var proposal: DesignProposal? = nil
            var resolvedTag = capabilityTag
            if let rp = parsed.proposal,
               let title = rp.title?.trimmingCharacters(in: .whitespacesAndNewlines), !title.isEmpty {
                let palette = rp.targetPalette.flatMap { ThemePaletteID(rawValue: $0) }
                let propTag = rp.capabilityTag?.trimmingCharacters(in: .whitespacesAndNewlines)
                resolvedTag = (propTag?.isEmpty == false ? propTag : nil) ?? capabilityTag
                proposal = DesignProposal(
                    id: UUID().uuidString,
                    title: title,
                    detail: rp.detail ?? "Reviewable design change.",
                    targetPalette: palette,
                    tokenUpdates: rp.tokenUpdates ?? [:],
                    actions: rp.actions ?? [],
                    capabilityTag: resolvedTag,
                    applied: false
                )
            }
            return AssistantReply(text: text, modelLabel: modelLabel, proposal: proposal, capabilityTag: resolvedTag, toolCalls: parsed.toolCalls ?? [])
        }
        return AssistantReply(
            text: raw.trimmingCharacters(in: .whitespacesAndNewlines),
            modelLabel: modelLabel,
            proposal: nil,
            capabilityTag: capabilityTag
        )
    }

    private func invokeHarness(
        modelID: String,
        instruction: String,
        context: AssistantContext,
        timeout: TimeInterval
    ) async -> Result<String, AssistantError> {
        let lower = modelID.lowercased()
        let isOllama = lower.contains(":") || lower.hasPrefix("qwen") || lower.hasPrefix("llama") || lower.hasPrefix("mistral")
        let isCodex = lower.hasPrefix("gpt") || lower.hasPrefix("o1") || lower.hasPrefix("o3") || lower.hasPrefix("o4")

        if isOllama {
            return await runOllama(modelID: modelID, instruction: instruction, context: context, timeout: timeout)
        }
        if isCodex, let bin = processRunner.resolveExecutable("codex") {
            return await runCodex(bin: bin, modelID: modelID, instruction: instruction, context: context, timeout: timeout)
        }
        if let bin = processRunner.resolveExecutable("claude") {
            return await runClaude(bin: bin, modelID: modelID, instruction: instruction, context: context, timeout: timeout)
        }
        if let bin = processRunner.resolveExecutable("codex") {
            return await runCodex(bin: bin, modelID: modelID, instruction: instruction, context: context, timeout: timeout)
        }
        return .failure(.noHarnessInstalled)
    }

    private func invokeHarnessStreaming(
        modelID: String,
        instruction: String,
        context: AssistantContext,
        timeout: TimeInterval,
        onEvent: @escaping @Sendable (FerroAssistantStreamEvent) -> Void
    ) async -> Result<String, AssistantError> {
        let lower = modelID.lowercased()
        let isOllama = lower.contains(":") || lower.hasPrefix("qwen") || lower.hasPrefix("llama") || lower.hasPrefix("mistral")
        let isCodex = lower.hasPrefix("gpt") || lower.hasPrefix("o1") || lower.hasPrefix("o3") || lower.hasPrefix("o4")

        if isOllama {
            return await runOllamaStreaming(modelID: modelID, instruction: instruction, context: context, timeout: timeout, onEvent: onEvent)
        }
        if isCodex, let bin = processRunner.resolveExecutable("codex") {
            return await runCodexStreaming(bin: bin, modelID: modelID, instruction: instruction, context: context, timeout: timeout, onEvent: onEvent)
        }
        if let bin = processRunner.resolveExecutable("claude") {
            return await runClaudeStreaming(bin: bin, modelID: modelID, instruction: instruction, context: context, timeout: timeout, onEvent: onEvent)
        }
        if let bin = processRunner.resolveExecutable("codex") {
            return await runCodexStreaming(bin: bin, modelID: modelID, instruction: instruction, context: context, timeout: timeout, onEvent: onEvent)
        }
        return .failure(.noHarnessInstalled)
    }

    private func runClaudeStreaming(
        bin: String,
        modelID: String,
        instruction: String,
        context: AssistantContext,
        timeout: TimeInterval,
        onEvent: @escaping @Sendable (FerroAssistantStreamEvent) -> Void
    ) async -> Result<String, AssistantError> {
        let alias: String
        let lower = modelID.lowercased()
        if lower.contains("opus") { alias = "opus" }
        else if lower.contains("haiku") { alias = "haiku" }
        else if lower.contains("fable") { alias = "fable" }
        else { alias = "sonnet" }

        var args = ["-p", "--no-session-persistence", "--output-format", "stream-json", "--verbose", "--include-partial-messages"]
        let cwd: URL?
        switch context.accessMode {
        case .unrestricted:
            args.append("--dangerously-skip-permissions")
            cwd = context.workingDirectory
        case .workspace:
            args.append(contentsOf: ["--permission-mode", "acceptEdits"])
            cwd = context.workingDirectory
        case .readOnly:
            args.append(contentsOf: ["--tools", ""])
            cwd = nil
        }
        args.append(contentsOf: ["--model", alias])

        final class Accumulator: @unchecked Sendable {
            let lock = NSLock()
            var extractor = StreamingReplyExtractor()
            var rawText = ""
            var finalResultText: String? = nil
            var emittedAnyText = false
        }
        let acc = Accumulator()

        let res = await processRunner.runStreaming(
            executable: bin,
            args: args,
            stdinData: Data(instruction.utf8),
            cwd: cwd,
            timeoutSeconds: timeout
        ) { line in
            let parsed = HarnessStreamLineParser.parseClaudeStreamJSONLine(line)
            if !parsed.thinkingDelta.isEmpty {
                onEvent(FerroAssistantStreamEvent(kind: .thinkingDelta, turnId: "", messageId: "", seq: 0, delta: parsed.thinkingDelta))
            }
            if !parsed.textDelta.isEmpty {
                let visible = acc.lock.withLock { () -> String in
                    acc.rawText.append(parsed.textDelta)
                    let v = acc.extractor.push(parsed.textDelta)
                    if !v.isEmpty { acc.emittedAnyText = true }
                    return v
                }
                if !visible.isEmpty {
                    onEvent(FerroAssistantStreamEvent(kind: .textDelta, turnId: "", messageId: "", seq: 0, delta: visible))
                }
            }
            if let final = parsed.finalText, !final.isEmpty {
                let fallbackDelta = acc.lock.withLock { () -> String in
                    acc.finalResultText = final
                    if !acc.emittedAnyText {
                        acc.emittedAnyText = true
                        return acc.extractor.push(final)
                    }
                    return ""
                }
                if !fallbackDelta.isEmpty {
                    onEvent(FerroAssistantStreamEvent(kind: .textDelta, turnId: "", messageId: "", seq: 0, delta: fallbackDelta))
                }
            }
        }
        if Task.isCancelled { return .failure(.cancelled) }
        if res.timedOut { return .failure(.timeout) }

        let (rawText, finalResult) = acc.lock.withLock { (acc.rawText, acc.finalResultText) }
        let combined = (finalResult?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false)
            ? finalResult!.trimmingCharacters(in: .whitespacesAndNewlines)
            : rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !combined.isEmpty {
            return .success(combined)
        }
        // Fallback for older CLI builds that reject --include-partial-messages.
        if res.stderr.contains("unknown option") || res.stderr.contains("include-partial-messages") || res.stderr.contains("stream-json") {
            let fallback = await runClaude(bin: bin, modelID: modelID, instruction: instruction, context: context, timeout: timeout)
            if case .success(let txt) = fallback {
                var ex = StreamingReplyExtractor()
                let visible = ex.push(txt)
                if !visible.isEmpty {
                    onEvent(FerroAssistantStreamEvent(kind: .textDelta, turnId: "", messageId: "", seq: 0, delta: visible))
                }
            }
            return fallback
        }
        guard res.exitCode == 0 else {
            return .failure(.failed(SecretRedactor.redact(res.stderr.isEmpty ? "claude exited \(res.exitCode)" : res.stderr)))
        }
        return .failure(.failed("claude returned empty output."))
    }

    private func runCodexStreaming(
        bin: String,
        modelID: String,
        instruction: String,
        context: AssistantContext,
        timeout: TimeInterval,
        onEvent: @escaping @Sendable (FerroAssistantStreamEvent) -> Void
    ) async -> Result<String, AssistantError> {
        let outFile = FileManager.default.temporaryDirectory
            .appendingPathComponent("ferro-designer-assist-\(UUID().uuidString).txt")
        defer { try? FileManager.default.removeItem(at: outFile) }

        var args = ["exec", "--json", "--skip-git-repo-check", "--ephemeral"]
        let cwd: URL?
        switch context.accessMode {
        case .unrestricted:
            args.append("--dangerously-bypass-approvals-and-sandbox")
            cwd = context.workingDirectory
        case .workspace:
            args.append(contentsOf: ["-s", "workspace-write"])
            cwd = context.workingDirectory
        case .readOnly:
            args.append(contentsOf: ["-s", "read-only"])
            cwd = nil
        }
        if !modelID.isEmpty { args.append(contentsOf: ["-m", modelID]) }
        args.append(contentsOf: ["-o", outFile.path, "-"])

        final class CodexAcc: @unchecked Sendable {
            let lock = NSLock()
            var extractor = StreamingReplyExtractor()
            var rawText = ""
            var finalResultText: String? = nil
            var emittedAnyText = false
        }
        let acc = CodexAcc()

        let res = await processRunner.runStreaming(
            executable: bin,
            args: args,
            stdinData: Data(instruction.utf8),
            cwd: cwd,
            timeoutSeconds: timeout
        ) { line in
            let parsed = HarnessStreamLineParser.parseCodexJSONLLine(line)
            if !parsed.thinkingDelta.isEmpty {
                onEvent(FerroAssistantStreamEvent(kind: .thinkingDelta, turnId: "", messageId: "", seq: 0, delta: parsed.thinkingDelta))
            }
            if !parsed.textDelta.isEmpty {
                let visible = acc.lock.withLock { () -> String in
                    acc.rawText.append(parsed.textDelta)
                    let v = acc.extractor.push(parsed.textDelta)
                    if !v.isEmpty { acc.emittedAnyText = true }
                    return v
                }
                if !visible.isEmpty {
                    onEvent(FerroAssistantStreamEvent(kind: .textDelta, turnId: "", messageId: "", seq: 0, delta: visible))
                }
            }
            if let final = parsed.finalText, !final.isEmpty {
                let delta = acc.lock.withLock { () -> String in
                    acc.finalResultText = final
                    if !acc.emittedAnyText {
                        acc.emittedAnyText = true
                        return acc.extractor.push(final)
                    }
                    return ""
                }
                if !delta.isEmpty {
                    onEvent(FerroAssistantStreamEvent(kind: .textDelta, turnId: "", messageId: "", seq: 0, delta: delta))
                }
            }
        }
        if Task.isCancelled { return .failure(.cancelled) }
        if res.timedOut { return .failure(.timeout) }
        if let data = try? Data(contentsOf: outFile) {
            let txt = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            if !txt.isEmpty {
                let shouldEmit = acc.lock.withLock { !acc.emittedAnyText }
                if shouldEmit {
                    var ex = StreamingReplyExtractor()
                    let visible = ex.push(txt)
                    if !visible.isEmpty {
                        onEvent(FerroAssistantStreamEvent(kind: .textDelta, turnId: "", messageId: "", seq: 0, delta: visible))
                    }
                }
                return .success(txt)
            }
        }
        let (rawText, finalResult) = acc.lock.withLock { (acc.rawText, acc.finalResultText) }
        let combined = (finalResult?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false)
            ? finalResult!.trimmingCharacters(in: .whitespacesAndNewlines)
            : rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !combined.isEmpty { return .success(combined) }
        guard res.exitCode == 0 else {
            return .failure(.failed(SecretRedactor.redact(res.stderr.isEmpty ? "codex exited \(res.exitCode)" : res.stderr)))
        }
        return .failure(.failed("codex returned empty output."))
    }

    private func runOllamaStreaming(
        modelID: String,
        instruction: String,
        context: AssistantContext,
        timeout: TimeInterval,
        onEvent: @escaping @Sendable (FerroAssistantStreamEvent) -> Void
    ) async -> Result<String, AssistantError> {
        let url = ollamaBaseURL.appendingPathComponent("api/chat")
        var req = URLRequest(url: url, timeoutInterval: timeout)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        var ollamaMessages: [[String: String]] = context.conversationHistory.suffix(12).map { msg in
            ["role": msg.isUser ? "user" : "assistant", "content": msg.text]
        }
        ollamaMessages.append(["role": "user", "content": instruction])
        let body: [String: Any] = [
            "model": modelID,
            "stream": true,
            "messages": ollamaMessages
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: body) else {
            return .failure(.failed("Failed to encode Ollama request."))
        }
        req.httpBody = data
        do {
            let (bytes, response) = try await URLSession.shared.bytes(for: req)
            if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                return .failure(.failed("Ollama HTTP \(http.statusCode)"))
            }
            var extractor = StreamingReplyExtractor()
            var accumulated = ""
            for try await line in bytes.lines {
                if Task.isCancelled { return .failure(.cancelled) }
                let parsed = HarnessStreamLineParser.parseOllamaStreamLine(line)
                if !parsed.thinkingDelta.isEmpty {
                    onEvent(FerroAssistantStreamEvent(kind: .thinkingDelta, turnId: "", messageId: "", seq: 0, delta: parsed.thinkingDelta))
                }
                if !parsed.textDelta.isEmpty {
                    accumulated.append(parsed.textDelta)
                    let visible = extractor.push(parsed.textDelta)
                    if !visible.isEmpty {
                        onEvent(FerroAssistantStreamEvent(kind: .textDelta, turnId: "", messageId: "", seq: 0, delta: visible))
                    }
                }
            }
            let trimmed = accumulated.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return .failure(.failed("Ollama returned empty output.")) }
            return .success(trimmed)
        } catch is CancellationError {
            return .failure(.cancelled)
        } catch {
            return .failure(.failed(SecretRedactor.redact(error.localizedDescription)))
        }
    }

    private func runClaude(
        bin: String,
        modelID: String,
        instruction: String,
        context: AssistantContext,
        timeout: TimeInterval
    ) async -> Result<String, AssistantError> {
        let alias: String
        let lower = modelID.lowercased()
        if lower.contains("opus") { alias = "opus" }
        else if lower.contains("haiku") { alias = "haiku" }
        else if lower.contains("fable") { alias = "fable" }
        else { alias = "sonnet" }

        var args = ["-p", "--no-session-persistence"]
        let cwd: URL?
        switch context.accessMode {
        case .unrestricted:
            args.append("--dangerously-skip-permissions")
            cwd = context.workingDirectory
        case .workspace:
            args.append(contentsOf: ["--permission-mode", "acceptEdits"])
            cwd = context.workingDirectory
        case .readOnly:
            args.append(contentsOf: ["--tools", ""])
            cwd = nil
        }
        args.append(contentsOf: ["--model", alias])

        let res = await processRunner.run(
            executable: bin,
            args: args,
            stdinData: Data(instruction.utf8),
            cwd: cwd,
            timeoutSeconds: timeout
        )
        if res.timedOut { return .failure(.timeout) }
        guard res.exitCode == 0 else {
            return .failure(.failed(SecretRedactor.redact(res.stderr.isEmpty ? "claude exited \(res.exitCode)" : res.stderr)))
        }
        let out = res.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !out.isEmpty else { return .failure(.failed("claude returned empty output.")) }
        return .success(out)
    }

    private func runCodex(
        bin: String,
        modelID: String,
        instruction: String,
        context: AssistantContext,
        timeout: TimeInterval
    ) async -> Result<String, AssistantError> {
        let outFile = FileManager.default.temporaryDirectory
            .appendingPathComponent("ferro-designer-assist-\(UUID().uuidString).txt")
        defer { try? FileManager.default.removeItem(at: outFile) }

        var args = ["exec", "--skip-git-repo-check", "--ephemeral"]
        let cwd: URL?
        switch context.accessMode {
        case .unrestricted:
            args.append("--dangerously-bypass-approvals-and-sandbox")
            cwd = context.workingDirectory
        case .workspace:
            args.append(contentsOf: ["-s", "workspace-write"])
            cwd = context.workingDirectory
        case .readOnly:
            args.append(contentsOf: ["-s", "read-only"])
            cwd = nil
        }
        if !modelID.isEmpty { args.append(contentsOf: ["-m", modelID]) }
        args.append(contentsOf: ["-o", outFile.path, "-"])

        let res = await processRunner.run(
            executable: bin,
            args: args,
            stdinData: Data(instruction.utf8),
            cwd: cwd,
            timeoutSeconds: timeout
        )
        if res.timedOut { return .failure(.timeout) }
        if let data = try? Data(contentsOf: outFile) {
            let txt = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            if !txt.isEmpty { return .success(txt) }
        }
        guard res.exitCode == 0 else {
            return .failure(.failed(SecretRedactor.redact(res.stderr.isEmpty ? "codex exited \(res.exitCode)" : res.stderr)))
        }
        let out = res.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !out.isEmpty else { return .failure(.failed("codex returned empty output.")) }
        return .success(out)
    }

    private func runOllama(
        modelID: String,
        instruction: String,
        context: AssistantContext,
        timeout: TimeInterval
    ) async -> Result<String, AssistantError> {
        let url = ollamaBaseURL.appendingPathComponent("api/chat")
        var req = URLRequest(url: url, timeoutInterval: timeout)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        var ollamaMessages: [[String: String]] = context.conversationHistory.suffix(12).map { msg in
            ["role": msg.isUser ? "user" : "assistant", "content": msg.text]
        }
        ollamaMessages.append(["role": "user", "content": instruction])
        let body: [String: Any] = [
            "model": modelID,
            "stream": false,
            "messages": ollamaMessages
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: body) else {
            return .failure(.failed("Failed to encode Ollama request."))
        }
        req.httpBody = data
        do {
            let (respData, response) = try await URLSession.shared.data(for: req)
            if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                return .failure(.failed("Ollama HTTP \(http.statusCode)"))
            }
            guard let json = try JSONSerialization.jsonObject(with: respData) as? [String: Any],
                  let message = json["message"] as? [String: Any],
                  let content = message["content"] as? String,
                  !content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                return .failure(.failed("Ollama returned empty output."))
            }
            return .success(content)
        } catch is CancellationError {
            return .failure(.cancelled)
        } catch {
            return .failure(.failed(SecretRedactor.redact(error.localizedDescription)))
        }
    }
}

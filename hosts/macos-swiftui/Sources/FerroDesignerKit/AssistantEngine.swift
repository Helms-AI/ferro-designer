import Foundation

// MARK: - Live AI Assistant Engine (Non-Forge Screens)

public struct AssistantContext: Sendable {
    public let screen: StudioScreen
    public let executionMode: ExecutionMode
    public let palette: ThemePalette
    public let project: GitHubProject?
    public let designSystem: DesignSystemModel?

    public init(
        screen: StudioScreen,
        executionMode: ExecutionMode,
        palette: ThemePalette,
        project: GitHubProject? = nil,
        designSystem: DesignSystemModel? = nil
    ) {
        self.screen = screen
        self.executionMode = executionMode
        self.palette = palette
        self.project = project
        self.designSystem = designSystem
    }
}

public struct AssistantReply: Equatable, Sendable {
    public let text: String
    public let modelLabel: String
    public let proposal: DesignProposal?

    public init(text: String, modelLabel: String, proposal: DesignProposal? = nil) {
        self.text = text
        self.modelLabel = modelLabel
        self.proposal = proposal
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
        let rawResult = await invokeHarness(modelID: modelID, instruction: instruction)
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
        let dsDesc = context.designSystem.map { "\($0.name) v\($0.version) (\($0.tokens.count) tokens)" } ?? "none"
        let modeGuidance = context.executionMode == .director
            ? "Act as Director: coordinate a concise reviewable plan before any edits."
            : "Respond directly with a concrete recommendation."
        return """
        You are the Ferro Designer assistant embedded in a native cross-platform design studio.
        \(modeGuidance)
        Active screen: \(context.screen.title)
        Active palette: \(context.palette.name) (\(context.palette.id.rawValue))
        Active project: \(projectDesc)
        Active design system: \(dsDesc)

        Respond concisely in plain text OR with a single JSON object if proposing a palette or token change:
        {"reply":"Brief explanation","proposal":{"title":"Short title","detail":"What changes","targetPalette":"ferro-light","tokenUpdates":{"color.accent":"#b91c1c"}}}
        Valid targetPalette values: ferro, ferro-light, obsidian, paper, helms, high-contrast.

        User request: \(prompt)
        """
    }

    private struct RawReplyPayload: Decodable {
        let reply: String?
        let proposal: RawProposal?
    }

    private struct RawProposal: Decodable {
        let title: String?
        let detail: String?
        let targetPalette: String?
        let tokenUpdates: [String: String]?
    }

    public static func parseReply(raw: String, modelLabel: String) -> AssistantReply {
        if let jsonString = LiveHarnessAssetGenerator.extractOutermostJSONObject(from: raw),
           let data = jsonString.data(using: .utf8),
           let parsed = try? JSONDecoder().decode(RawReplyPayload.self, from: data),
           let text = parsed.reply?.trimmingCharacters(in: .whitespacesAndNewlines),
           !text.isEmpty {
            var proposal: DesignProposal? = nil
            if let rp = parsed.proposal,
               let title = rp.title?.trimmingCharacters(in: .whitespacesAndNewlines), !title.isEmpty {
                let palette = rp.targetPalette.flatMap { ThemePaletteID(rawValue: $0) }
                proposal = DesignProposal(
                    id: UUID().uuidString,
                    title: title,
                    detail: rp.detail ?? "Reviewable design change.",
                    targetPalette: palette,
                    tokenUpdates: rp.tokenUpdates ?? [:],
                    applied: false
                )
            }
            return AssistantReply(text: text, modelLabel: modelLabel, proposal: proposal)
        }
        return AssistantReply(
            text: raw.trimmingCharacters(in: .whitespacesAndNewlines),
            modelLabel: modelLabel,
            proposal: nil
        )
    }

    private func invokeHarness(modelID: String, instruction: String) async -> Result<String, AssistantError> {
        let lower = modelID.lowercased()
        let isOllama = lower.contains(":") || lower.hasPrefix("qwen") || lower.hasPrefix("llama") || lower.hasPrefix("mistral")
        let isCodex = lower.hasPrefix("gpt") || lower.hasPrefix("o1") || lower.hasPrefix("o3") || lower.hasPrefix("o4")

        if isOllama {
            return await runOllama(modelID: modelID, instruction: instruction)
        }
        if isCodex, let bin = processRunner.resolveExecutable("codex") {
            return await runCodex(bin: bin, modelID: modelID, instruction: instruction)
        }
        if let bin = processRunner.resolveExecutable("claude") {
            return await runClaude(bin: bin, modelID: modelID, instruction: instruction)
        }
        if let bin = processRunner.resolveExecutable("codex") {
            return await runCodex(bin: bin, modelID: modelID, instruction: instruction)
        }
        return .failure(.noHarnessInstalled)
    }

    private func runClaude(bin: String, modelID: String, instruction: String) async -> Result<String, AssistantError> {
        let alias: String
        let lower = modelID.lowercased()
        if lower.contains("opus") { alias = "opus" }
        else if lower.contains("haiku") { alias = "haiku" }
        else if lower.contains("fable") { alias = "fable" }
        else { alias = "sonnet" }

        let res = await processRunner.run(
            executable: bin,
            args: ["-p", "--no-session-persistence", "--tools", "", "--model", alias],
            stdinData: Data(instruction.utf8),
            cwd: nil,
            timeoutSeconds: timeoutSeconds
        )
        if res.timedOut { return .failure(.timeout) }
        guard res.exitCode == 0 else {
            return .failure(.failed(SecretRedactor.redact(res.stderr.isEmpty ? "claude exited \(res.exitCode)" : res.stderr)))
        }
        let out = res.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !out.isEmpty else { return .failure(.failed("claude returned empty output.")) }
        return .success(out)
    }

    private func runCodex(bin: String, modelID: String, instruction: String) async -> Result<String, AssistantError> {
        let outFile = FileManager.default.temporaryDirectory
            .appendingPathComponent("ferro-designer-assist-\(UUID().uuidString).txt")
        defer { try? FileManager.default.removeItem(at: outFile) }

        var args = ["exec", "--skip-git-repo-check", "--ephemeral", "-s", "read-only"]
        if !modelID.isEmpty { args.append(contentsOf: ["-m", modelID]) }
        args.append(contentsOf: ["-o", outFile.path, "-"])

        let res = await processRunner.run(
            executable: bin,
            args: args,
            stdinData: Data(instruction.utf8),
            cwd: nil,
            timeoutSeconds: timeoutSeconds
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

    private func runOllama(modelID: String, instruction: String) async -> Result<String, AssistantError> {
        let url = ollamaBaseURL.appendingPathComponent("api/chat")
        var req = URLRequest(url: url, timeoutInterval: timeoutSeconds)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let body: [String: Any] = [
            "model": modelID,
            "stream": false,
            "messages": [["role": "user", "content": instruction]]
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

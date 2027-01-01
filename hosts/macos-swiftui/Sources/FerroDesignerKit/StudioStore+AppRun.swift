import Foundation

/// What detection found for one checkout, kept until the checkout or its saved setting changes.
struct CachedRunPlans {
    let localPath: String
    let platformTarget: String
    let saved: RepoRunSetting?
    let plan: RepoRunPlan
    let candidates: [RepoRunPlan]
}

/// Collects output lines off the main thread until the store takes them.
private final class RunLogBuffer: @unchecked Sendable {
    private let lock = NSLock()
    private var lines: [String] = []

    func add(_ line: String) { lock.withLock { lines.append(line) } }

    func take() -> [String] {
        lock.withLock {
            defer { lines.removeAll() }
            return lines
        }
    }
}

enum LocalPageProbe {
    /// True when the address answers at all; any HTTP status counts.
    static func answers(_ url: URL) async -> Bool {
        var request = URLRequest(url: url)
        request.timeoutInterval = 2
        request.cachePolicy = .reloadIgnoringLocalCacheData
        return (try? await URLSession(configuration: .ephemeral).data(for: request)) != nil
    }
}

public extension StudioStore {
    // MARK: - Plan

    private func runPlans(for repo: LinkedRepo) -> CachedRunPlans? {
        guard let localPath = repo.localPath, !localPath.isEmpty else { return nil }
        if let cached = runPlanCache[repo.fullName], cached.localPath == localPath,
           cached.platformTarget == repo.platformTarget, cached.saved == repo.runSetting {
            return cached
        }
        let checkout = URL(fileURLWithPath: localPath, isDirectory: true)
        let candidates = LiveRepoCommandDetector.candidates(repoURL: checkout, platformTarget: repo.platformTarget)
        let plan = repo.runSetting.map { RepoRunPlan(setting: $0, checkoutURL: checkout.resolvingSymlinksInPath().standardizedFileURL, isSaved: true) }
            ?? candidates.first
            ?? LiveRepoCommandDetector.detect(repoURL: checkout, platformTarget: repo.platformTarget)
        let entry = CachedRunPlans(
            localPath: localPath, platformTarget: repo.platformTarget, saved: repo.runSetting, plan: plan, candidates: candidates)
        runPlanCache[repo.fullName] = entry
        return entry
    }

    /// How App Designer runs the repo: the person's saved setting, or what detection chose.
    /// Nil when the repo is not cloned.
    func runPlan(for repo: LinkedRepo) -> RepoRunPlan? {
        runPlans(for: repo)?.plan
    }

    /// Every way detection found to run the repo, best first.
    func runCandidates(for repo: LinkedRepo) -> [RepoRunPlan] {
        runPlans(for: repo)?.candidates ?? []
    }

    /// The plan for the repo on screen.
    var activeRunPlan: RepoRunPlan? {
        appPreviewRepo.flatMap { runPlan(for: $0) }
    }

    /// Saves how the repo runs. Stops a running preview, because it ran the old setting.
    @discardableResult
    func saveRunSetting(_ setting: RepoRunSetting, for fullName: String) throws -> RepoRunSetting {
        let (project, index, repo) = try linkedRepoForRunSetting(fullName)
        guard let localPath = repo.localPath, !localPath.isEmpty else {
            throw StudioToolError.failed("\(repo.fullName) is not cloned on this Mac; clone it first")
        }
        let tidy = try setting.validated(in: URL(fileURLWithPath: localPath, isDirectory: true))
        storeRunSetting(tidy, project: project, index: index)
        return tidy
    }

    /// Goes back to what detection chooses.
    func resetRunSetting(for fullName: String) throws {
        let (project, index, _) = try linkedRepoForRunSetting(fullName)
        storeRunSetting(nil, project: project, index: index)
    }

    private func linkedRepoForRunSetting(_ fullName: String) throws -> (project: Int, index: Int, repo: LinkedRepo) {
        guard let project = projects.firstIndex(where: { $0.id == activeProjectID }),
              let index = projects[project].repos.firstIndex(where: { $0.fullName.lowercased() == fullName.lowercased() }) else {
            throw StudioToolError.notFound(kind: "linked repository", id: fullName)
        }
        return (project, index, projects[project].repos[index])
    }

    private func storeRunSetting(_ setting: RepoRunSetting?, project: Int, index: Int) {
        let repo = projects[project].repos[index]
        guard repo.runSetting != setting else { return }
        if repo.fullName == appPreviewRepo?.fullName { stopAppPreview() }
        projects[project].repos[index].runSetting = setting
        runPlanCache[repo.fullName] = nil
        try? persistence.saveProjects(projects)
        log("live_preview", setting == nil
            ? "Run setting for \(repo.fullName) follows detection again"
            : "Saved run setting for \(repo.fullName)")
    }

    // MARK: - Run

    var isAppPreviewActive: Bool {
        switch liveRepoState {
        case .installing, .building, .starting, .running: return true
        case .idle, .stopped, .failed: return false
        }
    }

    func startLiveRepoPreview(fullName: String) {
        guard let repo = activeProject?.repos.first(where: { $0.fullName.lowercased() == fullName.lowercased() }),
              let localPath = repo.localPath, !localPath.isEmpty else {
            liveRepoState = .failed("Repository is not cloned locally.")
            return
        }
        liveRepoTask?.cancel()
        liveRepoBelongsToTool = false
        selectedPreviewRepoFullName = repo.fullName
        liveRepoLogs.removeAll()
        // The next site can use the same port, so the page of the last one must go.
        appDesigner.stage.close()
        liveRepoURL = nil
        liveRepoPID = nil
        liveRepoFailedStage = nil
        // Read the checkout again: files may have changed since the plan was last shown.
        runPlanCache[repo.fullName] = nil
        let runID = UUID()
        liveRepoRunID = runID
        guard let plan = runPlan(for: repo) else {
            liveRepoState = .failed("Repository is not cloned locally.")
            return
        }
        log("live_preview", "Starting \(repo.fullName): \(plan.displayCommand)")

        let manager = liveRepoManager
        switch plan.kind {
        case .localHTML:
            Task { await manager.stop() }
            guard let entry = plan.entryFileURL, FileManager.default.fileExists(atPath: entry.path) else {
                liveRepoState = .failed("The page file “\(plan.setting.page)” is not in \(plan.folderLabel).")
                return
            }
            liveRepoLogs.append("Serving local preview: \(entry.lastPathComponent)")
            liveRepoURL = entry
            liveRepoState = .running(url: entry, pid: nil, command: plan.displayCommand)
        case .sourceOnly:
            Task { await manager.stop() }
            liveRepoState = .failed("No app to run was found in this repository. Set the start command in Run Setting.")
        case .webDevServer, .swiftExecutable, .ferroExecutable, .nativeApp:
            liveRepoState = Self.state(for: plan.stages.first ?? .start, command: plan.setting.command(for: plan.stages.first ?? .start))
            liveRepoTask = Task { [weak self] in
                await self?.runStages(of: plan, runID: runID)
            }
        }
    }

    func stopLiveRepoPreview() {
        endLiveRepoRun()
        let manager = liveRepoManager
        Task {
            await manager.stop()
        }
        if let name = selectedPreviewRepoFullName {
            log("live_preview", "Stopped preview for \(name)")
        }
    }

    func stopLiveRepoPreviewSync() {
        endLiveRepoRun()
        liveRepoManager.stopSync()
        LiveRepoSessionManager.terminateAllRegisteredSync()
    }

    private func endLiveRepoRun() {
        liveRepoTask?.cancel()
        liveRepoTask = nil
        liveRepoRunID = nil
        liveRepoPID = nil
        liveRepoBelongsToTool = false
        liveRepoURL = nil
        liveRepoFailedStage = nil
        liveRepoState = .stopped
        appDesigner.stage.close()
        appDesigner.previewReport = nil
        appDesigner.previewError = nil
    }

    private static func state(for stage: RunStage, command: String) -> LiveRepoSessionState {
        switch stage {
        case .install: return .installing(command: command)
        case .build: return .building(command: command)
        case .start: return .starting(command: command)
        }
    }

    private func appendRunLog(_ lines: [String]) {
        guard !lines.isEmpty else { return }
        liveRepoLogs.append(contentsOf: lines)
        if liveRepoLogs.count > 400 {
            liveRepoLogs.removeFirst(liveRepoLogs.count - 400)
        }
    }

    private func failRun(_ reason: String, in stage: RunStage) {
        liveRepoFailedStage = stage
        liveRepoURL = nil
        liveRepoPID = nil
        liveRepoRunID = nil
        liveRepoState = .failed(reason)
        log("live_preview_error", reason)
    }

    /// Install and build run to their end, one after the other. The start command keeps running.
    private func runStages(of plan: RepoRunPlan, runID: UUID) async {
        let environment = RunEnvironment.make()
        let manager = liveRepoManager
        let buffer = RunLogBuffer()
        let record: @Sendable (String) -> Void = { [weak self] line in
            buffer.add(line)
            Task { @MainActor in
                guard let self, self.liveRepoRunID == runID else { return }
                self.appendRunLog(buffer.take())
            }
        }

        for stage in [RunStage.install, .build] where plan.stages.contains(stage) {
            let command = plan.setting.command(for: stage)
            if stage == .install, let marker = plan.satisfiedInstallMarker() {
                appendRunLog(["Install skipped: \(marker) is present."])
                continue
            }
            liveRepoState = Self.state(for: stage, command: command)
            appendRunLog(["$ \(command)"])
            let status: Int32
            do {
                status = try await manager.runToExit(command: plan.process(for: stage, environment: environment), onLog: record)
            } catch {
                if liveRepoRunID == runID { failRun("\(stage.label) could not run. \(error.localizedDescription)", in: stage) }
                return
            }
            guard liveRepoRunID == runID, !Task.isCancelled else { return }
            appendRunLog(buffer.take())
            guard status == 0 else {
                failRun("\(stage.label) failed. “\(command)” \(Self.ending(status)).", in: stage)
                return
            }
        }

        let command = plan.setting.start
        liveRepoState = .starting(command: command)
        appendRunLog(["$ \(command)"])
        do {
            let pid = try await manager.start(
                command: plan.process(for: .start, environment: environment),
                onLog: record,
                onURLDetected: { [weak self] url in
                    Task { @MainActor in
                        guard let self, self.liveRepoRunID == runID, plan.fixedPageURL == nil, self.liveRepoURL == nil else { return }
                        self.liveRepoURL = url
                        self.liveRepoState = .running(url: url, pid: self.liveRepoPID, command: command)
                    }
                },
                onExit: { [weak self] status in
                    Task { @MainActor in
                        guard let self, self.liveRepoRunID == runID else { return }
                        self.appendRunLog(buffer.take())
                        let wasRunning: Bool
                        if case .running = self.liveRepoState { wasRunning = true } else { wasRunning = false }
                        if status == 0 {
                            self.endLiveRepoRun()
                        } else {
                            self.failRun("\(wasRunning ? "The app stopped" : "Start failed"). “\(command)” \(Self.ending(status)).", in: .start)
                        }
                    }
                }
            )
            guard liveRepoRunID == runID else { return }
            liveRepoPID = pid
            if plan.kind.surface == .window {
                liveRepoState = .running(url: nil, pid: pid, command: command)
            } else if case .running(let url, _, _) = liveRepoState {
                liveRepoState = .running(url: url, pid: pid, command: command)
            }
            if let page = plan.fixedPageURL {
                await openWhenAnswering(page, command: command, runID: runID)
            }
        } catch {
            if liveRepoRunID == runID { failRun("Start could not run. \(error.localizedDescription)", in: .start) }
        }
    }

    /// Waits for a page the setting names, because such an app does not print its address.
    private func openWhenAnswering(_ page: URL, command: String, runID: UUID) async {
        for _ in 0..<pageProbeAttempts {
            guard liveRepoRunID == runID, !Task.isCancelled else { return }
            if await pageProbe(page) {
                guard liveRepoRunID == runID else { return }
                liveRepoURL = page
                liveRepoState = .running(url: page, pid: liveRepoPID, command: command)
                return
            }
            try? await Task.sleep(nanoseconds: pageProbeInterval)
        }
        guard liveRepoRunID == runID else { return }
        // The app is stopped before the failure shows, so nothing keeps running behind it.
        // The run gets a new id for the stop: the exit of the stopped app then no longer
        // counts as this run's, and "ended by a signal" cannot replace the real reason.
        let closing = UUID()
        liveRepoRunID = closing
        await liveRepoManager.stop()
        guard liveRepoRunID == closing else { return }
        failRun("The page at \(page.absoluteString) did not answer. Check the page in Run Setting.", in: .start)
    }

    private static func ending(_ status: Int32) -> String {
        status < 0 ? "was ended by a signal" : "ended with status \(status)"
    }
}

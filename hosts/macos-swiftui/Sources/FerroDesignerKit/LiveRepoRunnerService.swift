import Foundation
import Darwin

// MARK: - Live Repo Preview Detection, Process-Group Manager & Drift Patching

public enum RepoRunKind: String, Codable, Equatable, Sendable, CaseIterable {
    case webDevServer = "web_dev_server"
    case localHTML = "local_html"
    case swiftExecutable = "swift_executable"
    case ferroExecutable = "ferro_executable"
    /// Any other app that opens its own window, such as an Xcode project or a custom command.
    case nativeApp = "native_app"
    case sourceOnly = "source_only"
}

public struct DetectedRunCommand: Equatable, Sendable {
    public let kind: RepoRunKind
    public let executable: String
    public let args: [String]
    public let displayCommand: String
    public let workingDirectory: URL
    public let entryFileURL: URL?
    /// Variables set on top of this app's own environment.
    public let environment: [String: String]

    public init(
        kind: RepoRunKind,
        executable: String,
        args: [String],
        displayCommand: String,
        workingDirectory: URL,
        entryFileURL: URL? = nil,
        environment: [String: String] = [:]
    ) {
        self.kind = kind
        self.executable = executable
        self.args = args
        self.displayCommand = displayCommand
        self.workingDirectory = workingDirectory
        self.entryFileURL = entryFileURL
        self.environment = environment
    }
}

public enum LiveRepoSessionState: Equatable, Sendable {
    case idle
    case installing(command: String)
    case building(command: String)
    case starting(command: String)
    case running(url: URL?, pid: Int32?, command: String)
    case failed(String)
    case stopped
}

public struct RepoDriftPatch: Identifiable, Codable, Equatable, Sendable {
    public var id: String { "\(repoFullName):\(syncPath)" }
    public let repoFullName: String
    public let syncPath: String
    public let patchedFiles: [String]
    public let violationCount: Int
    public let diffPreview: String
    public let fileReplacements: [String: String]

    public init(
        repoFullName: String,
        syncPath: String,
        patchedFiles: [String],
        violationCount: Int,
        diffPreview: String,
        fileReplacements: [String: String]
    ) {
        self.repoFullName = repoFullName
        self.syncPath = syncPath
        self.patchedFiles = patchedFiles
        self.violationCount = violationCount
        self.diffPreview = diffPreview
        self.fileReplacements = fileReplacements
    }
}

public enum LiveRepoCommandDetector {
    private static let localURLRegex = try! NSRegularExpression(
        pattern: #"http://(?:localhost|127\.0\.0\.1|0\.0\.0\.0):[0-9]+[^\s"'<>]*"#,
        options: [.caseInsensitive]
    )

    public static func extractLocalURL(from logLine: String) -> URL? {
        let range = NSRange(logLine.startIndex..<logLine.endIndex, in: logLine)
        guard let match = localURLRegex.firstMatch(in: logLine, range: range),
              let swiftRange = Range(match.range, in: logLine) else {
            return nil
        }
        var raw = String(logLine[swiftRange])
        raw = raw.replacingOccurrences(of: "http://0.0.0.0:", with: "http://127.0.0.1:", options: [.caseInsensitive])
        return URL(string: raw)
    }
}

private final class LiveRepoProcessRegistry: @unchecked Sendable {
    static let shared = LiveRepoProcessRegistry()
    private let lock = NSLock()
    private var pgids = Set<Int32>()
    private var didRegisterAtExit = false

    func register(_ pgid: Int32) {
        guard pgid > 0 else { return }
        let shouldRegister = lock.withLock { () -> Bool in
            pgids.insert(pgid)
            if !didRegisterAtExit {
                didRegisterAtExit = true
                return true
            }
            return false
        }
        if shouldRegister {
            atexit {
                LiveRepoProcessRegistry.shared.terminateAllSync()
            }
        }
    }

    func unregister(_ pgid: Int32) {
        lock.withLock {
            _ = pgids.remove(pgid)
        }
    }

    func terminateSync(_ pgid: Int32) {
        guard pgid > 0 else { return }
        unregister(pgid)
        _ = kill(-pgid, SIGTERM)
        for _ in 0..<10 {
            var status: Int32 = 0
            let res = waitpid(pgid, &status, WNOHANG)
            if res == pgid || res == -1 {
                break
            }
            usleep(20_000)
        }
        _ = kill(-pgid, SIGKILL)
        var status: Int32 = 0
        _ = waitpid(pgid, &status, WNOHANG)
        // A shell may exit before the system has collected its children.
        let deadline = ContinuousClock.now + .seconds(1)
        while kill(-pgid, 0) == 0 && ContinuousClock.now < deadline {
            usleep(10_000)
        }
    }

    func terminateAllSync() {
        let targets = lock.withLock { () -> [Int32] in
            let list = Array(pgids)
            pgids.removeAll()
            return list
        }
        for pgid in targets {
            _ = kill(-pgid, SIGTERM)
        }
        if !targets.isEmpty {
            usleep(120_000)
            for pgid in targets {
                _ = kill(-pgid, SIGKILL)
                var status: Int32 = 0
                _ = waitpid(pgid, &status, WNOHANG)
            }
        }
    }
}

/// Tells when a process has ended and its exit has been collected. Until then its id still
/// answers to `kill`, so "ended" here means the process is really gone.
final class ProcessEnd: @unchecked Sendable {
    private let lock = NSLock()
    private var ended = false
    private var waiters: [UUID: CheckedContinuation<Bool, Never>] = [:]

    func signal() {
        let waiting = lock.withLock { () -> [CheckedContinuation<Bool, Never>] in
            ended = true
            defer { waiters.removeAll() }
            return Array(waiters.values)
        }
        for waiter in waiting { waiter.resume(returning: true) }
    }

    /// True once the process has ended. False when it still runs after `seconds`.
    /// The wait does not depend on the caller's task: a cancelled caller still waits.
    func wait(seconds: TimeInterval) async -> Bool {
        let id = UUID()
        return await withCheckedContinuation { continuation in
            let alreadyEnded = lock.withLock { () -> Bool in
                if ended { return true }
                waiters[id] = continuation
                return false
            }
            if alreadyEnded {
                continuation.resume(returning: true)
                return
            }
            DispatchQueue.global().asyncAfter(deadline: .now() + seconds) { [self] in
                lock.withLock { waiters.removeValue(forKey: id) }?.resume(returning: false)
            }
        }
    }
}

public actor LiveRepoSessionManager {
    /// What belongs to one started app. It is taken as a whole, so a stop that is still
    /// waiting never touches the app that was started after it.
    private struct RunningApp {
        let pgid: Int32
        let end: ProcessEnd
        let output: DispatchSourceRead
    }

    private let pgidBox = PGIDBox()
    private var running: RunningApp? = nil
    /// The app a stop is ending right now. A second stop waits for the same end.
    private var ending: ProcessEnd? = nil

    /// How long an app gets to end on the quit signal before it is ended by force.
    private let quitGrace: TimeInterval
    /// A forced end cannot be ignored. This bound only guards against a stuck system.
    private static let forcedEndBound: TimeInterval = 5

    private final class PGIDBox: @unchecked Sendable {
        private let lock = NSLock()
        private var value: Int32? = nil
        func set(_ newValue: Int32?) { lock.withLock { value = newValue } }
        func take() -> Int32? {
            lock.withLock {
                let current = value
                value = nil
                return current
            }
        }
    }

    public init(quitGrace: TimeInterval = 2) {
        self.quitGrace = quitGrace
    }

    public var activePID: Int32? { running?.pgid }
    public var activePGID: Int32? { running?.pgid }

    public static func terminateAllRegisteredSync() {
        LiveRepoProcessRegistry.shared.terminateAllSync()
    }

    public nonisolated func stopSync() {
        if let target = pgidBox.take(), target > 0 {
            LiveRepoProcessRegistry.shared.terminateSync(target)
        }
    }

    @discardableResult
    public func start(
        command: DetectedRunCommand,
        onLog: @escaping @Sendable (String) -> Void,
        onURLDetected: @escaping @Sendable (URL) -> Void,
        onExit: @escaping @Sendable (Int32) -> Void
    ) async throws -> Int32 {
        await stop()

        if command.kind == .localHTML, let entry = command.entryFileURL {
            onLog("Serving local preview: \(entry.lastPathComponent)")
            onURLDetected(entry)
            return 0
        }

        if command.kind == .sourceOnly {
            onLog("No runnable dev server or executable detected; showing source audit view.")
            return 0
        }

        var pipeFDs: [Int32] = [0, 0]
        guard pipe(&pipeFDs) == 0 else {
            throw NSError(domain: "LiveRepoSessionManager", code: Int(errno), userInfo: [NSLocalizedDescriptionKey: "Failed to create output pipe."])
        }
        let readFD = pipeFDs[0]
        let writeFD = pipeFDs[1]

        var fileActions: posix_spawn_file_actions_t? = nil
        posix_spawn_file_actions_init(&fileActions)
        defer { posix_spawn_file_actions_destroy(&fileActions) }
        posix_spawn_file_actions_adddup2(&fileActions, writeFD, STDOUT_FILENO)
        posix_spawn_file_actions_adddup2(&fileActions, writeFD, STDERR_FILENO)
        posix_spawn_file_actions_addclose(&fileActions, readFD)
        posix_spawn_file_actions_addclose(&fileActions, writeFD)
        posix_spawn_file_actions_addchdir_np(&fileActions, command.workingDirectory.path)

        var spawnAttrs: posix_spawnattr_t? = nil
        posix_spawnattr_init(&spawnAttrs)
        defer { posix_spawnattr_destroy(&spawnAttrs) }
        posix_spawnattr_setpgroup(&spawnAttrs, 0)
        // A new process inherits which signals its starting thread blocks, and Swift's task
        // threads block the quit signal. Without this reset the app never receives it, cannot
        // shut down in its own way, and every stop ends it by force.
        var noSignals = sigset_t()
        sigemptyset(&noSignals)
        posix_spawnattr_setsigmask(&spawnAttrs, &noSignals)
        var everySignal = sigset_t()
        sigfillset(&everySignal)
        posix_spawnattr_setsigdefault(&spawnAttrs, &everySignal)
        posix_spawnattr_setflags(&spawnAttrs, Int16(POSIX_SPAWN_SETPGROUP | POSIX_SPAWN_SETSIGMASK | POSIX_SPAWN_SETSIGDEF))

        let argvStrings = [command.executable] + command.args
        var cArgs: [UnsafeMutablePointer<CChar>?] = argvStrings.map { strdup($0) }
        cArgs.append(nil)
        defer {
            for ptr in cArgs where ptr != nil {
                free(ptr)
            }
        }

        let variables = ProcessInfo.processInfo.environment.merging(command.environment) { _, override in override }
        var cEnvironment: [UnsafeMutablePointer<CChar>?] = variables.map { strdup("\($0.key)=\($0.value)") }
        cEnvironment.append(nil)
        defer {
            for ptr in cEnvironment where ptr != nil {
                free(ptr)
            }
        }

        var childPID: pid_t = 0
        let spawnStatus = cArgs.withUnsafeMutableBufferPointer { buf in
            cEnvironment.withUnsafeMutableBufferPointer { env in
                posix_spawn(&childPID, command.executable, &fileActions, &spawnAttrs, buf.baseAddress, env.baseAddress)
            }
        }
        close(writeFD)
        guard spawnStatus == 0, childPID > 0 else {
            close(readFD)
            throw NSError(domain: "LiveRepoSessionManager", code: Int(spawnStatus), userInfo: [NSLocalizedDescriptionKey: "Failed to spawn '\(command.displayCommand)' (errno \(spawnStatus))."])
        }

        self.pgidBox.set(childPID)
        LiveRepoProcessRegistry.shared.register(childPID)

        final class LineAccumulator: @unchecked Sendable {
            private let lock = NSLock()
            private var buffer = Data()
            func append(_ chunk: Data) -> [String] {
                lock.withLock {
                    buffer.append(chunk)
                    var lines: [String] = []
                    while let nl = buffer.firstIndex(of: 0x0A) {
                        let lineData = buffer[..<nl]
                        buffer.removeSubrange(...nl)
                        let line = String(decoding: lineData, as: UTF8.self).trimmingCharacters(in: .newlines)
                        if !line.isEmpty { lines.append(line) }
                    }
                    return lines
                }
            }
            func flush() -> String? {
                lock.withLock {
                    guard !buffer.isEmpty else { return nil }
                    let s = String(decoding: buffer, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
                    buffer.removeAll()
                    return s.isEmpty ? nil : s
                }
            }
        }

        /// Opens once the output is read to its end, so the exit is reported after the last line.
        final class OutputEnd: @unchecked Sendable {
            private let condition = NSCondition()
            private var reached = false
            func signal() {
                condition.lock()
                reached = true
                condition.broadcast()
                condition.unlock()
            }
            func wait(seconds: TimeInterval) {
                let deadline = Date().addingTimeInterval(seconds)
                condition.lock()
                while !reached, condition.wait(until: deadline) {}
                condition.unlock()
            }
        }

        let acc = LineAccumulator()
        let outputEnd = OutputEnd()
        let report: @Sendable (String) -> Void = { raw in
            let line = RunLog.clean(raw)
            guard !line.trimmingCharacters(in: .whitespaces).isEmpty else { return }
            onLog(line)
            if let url = LiveRepoCommandDetector.extractLocalURL(from: line) {
                onURLDetected(url)
            }
        }
        let queue = DispatchQueue(label: "ferro.designer.live-repo.\(childPID)")
        let source = DispatchSource.makeReadSource(fileDescriptor: readFD, queue: queue)
        source.setEventHandler {
            var temp = [UInt8](repeating: 0, count: 4096)
            let n = read(readFD, &temp, temp.count)
            if n > 0 {
                let data = Data(bytes: temp, count: n)
                for line in acc.append(data) {
                    report(line)
                }
            } else {
                if let tail = acc.flush() {
                    report(tail)
                }
                outputEnd.signal()
                source.cancel()
            }
        }
        source.setCancelHandler {
            outputEnd.signal()
            close(readFD)
        }
        source.resume()

        let pidToWait = childPID
        let processEnd = ProcessEnd()
        self.running = RunningApp(pgid: childPID, end: processEnd, output: source)
        // The wait blocks until the app ends, which can be hours. It gets its own thread, so it
        // does not hold one of Swift's task threads. When it returns the app is gone, and
        // `stop()` learns that through `processEnd`.
        Thread.detachNewThread { [weak self] in
            Thread.current.name = "ferro.designer.live-repo.wait.\(pidToWait)"
            var status: Int32 = 0
            var collected = false
            while true {
                let waited = waitpid(pidToWait, &status, 0)
                if waited == pidToWait {
                    collected = true
                    break
                }
                if waited == -1 && errno != EINTR {
                    break
                }
            }
            let exitCode: Int32
            if collected, (status & 0x7f) == 0 {
                exitCode = (status >> 8) & 0xff
            } else {
                // Ended by a signal, or a synchronous stop collected the exit first.
                exitCode = -1
            }
            processEnd.signal()
            // A child that outlives the command can hold the output open, so the wait is short.
            outputEnd.wait(seconds: 0.5)
            Task {
                await self?.clearIfMatching(pid: pidToWait)
                onExit(exitCode)
            }
        }

        return pidToWait
    }

    /// Runs a command that ends by itself, such as an install or a build, and returns its exit
    /// status. `stop()` ends it early; the status is then not zero.
    public func runToExit(
        command: DetectedRunCommand,
        onLog: @escaping @Sendable (String) -> Void
    ) async throws -> Int32 {
        let (exits, exit) = AsyncStream<Int32>.makeStream()
        try await start(
            command: command,
            onLog: onLog,
            onURLDetected: { _ in },
            onExit: { code in
                exit.yield(code)
                exit.finish()
            }
        )
        for await code in exits { return code }
        return -1
    }

    private func clearIfMatching(pid: Int32) {
        LiveRepoProcessRegistry.shared.unregister(pid)
        if let app = running, app.pgid == pid {
            running = nil
            pgidBox.set(nil)
            app.output.cancel()
        }
    }

    /// Ends the running app and returns once it is gone. The app first gets the quit signal;
    /// one that does not end in time is ended by force.
    public func stop() async {
        guard let app = running else {
            // Another stop is ending the app right now. Return when it is gone, like that stop.
            if let ending { _ = await ending.wait(seconds: quitGrace + Self.forcedEndBound + 1) }
            return
        }
        running = nil
        pgidBox.set(nil)
        let groupEnd = ProcessEnd()
        ending = groupEnd
        defer {
            groupEnd.signal()
            if ending === groupEnd { ending = nil }
        }
        LiveRepoProcessRegistry.shared.unregister(app.pgid)
        _ = kill(-app.pgid, SIGTERM)
        if await !app.end.wait(seconds: quitGrace) {
            _ = kill(-app.pgid, SIGKILL)
            _ = await app.end.wait(seconds: Self.forcedEndBound)
        }
        // Processes the app started can outlive it; end the whole group.
        _ = kill(-app.pgid, SIGKILL)
        app.output.cancel()
        let deadline = ContinuousClock.now + .seconds(1)
        while kill(-app.pgid, 0) == 0 && ContinuousClock.now < deadline {
            // Cancellation of a client must not cancel cleanup.
            await withCheckedContinuation { continuation in
                DispatchQueue.global().asyncAfter(deadline: .now() + 0.01) { continuation.resume() }
            }
        }
    }
}

public enum RepoDriftPatchBuilder {
    public static func buildPatch(
        repo: LinkedRepo,
        report: RepoAdherenceReport,
        designSystem: DesignSystemModel
    ) -> RepoDriftPatch {
        var fileReplacements: [String: String] = [:]
        var diffSections: [String] = []
        var patchedFiles: [String] = []

        // 1. The token file, with the system's values written into the repository's own layout.
        if !repo.syncPath.isEmpty, let localPath = repo.localPath, !localPath.isEmpty {
            let existing = repo.currentTokenFile()
            let sync = designSystem.tokenFileSync(platformTarget: repo.platformTarget, syncPath: repo.syncPath, current: existing)
            if sync.hasChanges {
                fileReplacements[repo.syncPath] = sync.content
                patchedFiles.append(repo.syncPath)
                diffSections.append(UnifiedDiff.make(path: repo.syncPath, old: existing ?? "", new: sync.content))
            }
        }

        // 2. Targeted literal replacements grouped by file
        let byFile = Dictionary(grouping: report.violations.filter {
            $0.category != .tokenFileDrift && $0.suggestedValue != nil && $0.suggestedValue != $0.foundValue
        }, by: \.filePath)

        for filePath in byFile.keys.sorted() {
            guard let localPath = repo.localPath, !localPath.isEmpty else { continue }
            let fileURL = URL(fileURLWithPath: localPath, isDirectory: true).appendingPathComponent(filePath)
            guard let original = try? String(contentsOf: fileURL, encoding: .utf8) else { continue }
            var lines = original.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
            var changed = false
            for v in byFile[filePath] ?? [] {
                guard let replacement = v.suggestedValue else { continue }
                let idx = v.line - 1
                guard lines.indices.contains(idx) else { continue }
                if let range = lines[idx].range(of: v.foundValue) {
                    lines[idx].replaceSubrange(range, with: replacement)
                    changed = true
                }
            }
            if changed {
                let updated = lines.joined(separator: "\n")
                fileReplacements[filePath] = updated
                if !patchedFiles.contains(filePath) {
                    patchedFiles.append(filePath)
                }
                diffSections.append(UnifiedDiff.make(path: filePath, old: original, new: updated))
            }
        }

        return RepoDriftPatch(
            repoFullName: repo.fullName,
            syncPath: repo.syncPath,
            patchedFiles: patchedFiles.sorted(),
            violationCount: report.violationCount,
            diffPreview: diffSections.joined(separator: "\n\n"),
            fileReplacements: fileReplacements
        )
    }
}

import Foundation
import Darwin

// MARK: - Live Repo Preview Detection, Process-Group Manager & Drift Patching

public enum RepoRunKind: String, Codable, Equatable, Sendable {
    case webDevServer = "web_dev_server"
    case localHTML = "local_html"
    case swiftExecutable = "swift_executable"
    case ferroExecutable = "ferro_executable"
    case sourceOnly = "source_only"
}

public struct DetectedRunCommand: Equatable, Sendable {
    public let kind: RepoRunKind
    public let executable: String
    public let args: [String]
    public let displayCommand: String
    public let workingDirectory: URL
    public let entryFileURL: URL?

    public init(
        kind: RepoRunKind,
        executable: String,
        args: [String],
        displayCommand: String,
        workingDirectory: URL,
        entryFileURL: URL? = nil
    ) {
        self.kind = kind
        self.executable = executable
        self.args = args
        self.displayCommand = displayCommand
        self.workingDirectory = workingDirectory
        self.entryFileURL = entryFileURL
    }
}

public enum LiveRepoSessionState: Equatable, Sendable {
    case idle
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

    public static func detect(repoURL: URL, platformTarget: String?) -> DetectedRunCommand {
        let fm = FileManager.default
        let resolved = repoURL.resolvingSymlinksInPath().standardizedFileURL

        // 1. Node/Web package.json scripts: dev -> preview -> start
        let pkgURL = resolved.appendingPathComponent("package.json")
        if let data = try? Data(contentsOf: pkgURL),
           let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let scripts = json["scripts"] as? [String: String] {
            for script in ["dev", "preview", "start"] {
                if let val = scripts[script], !val.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    let npmBin = resolveExecutable("npm") ?? "/usr/bin/env"
                    let args = npmBin == "/usr/bin/env" ? ["npm", "run", script] : ["run", script]
                    return DetectedRunCommand(
                        kind: .webDevServer,
                        executable: npmBin,
                        args: args,
                        displayCommand: "npm run \(script)",
                        workingDirectory: resolved,
                        entryFileURL: nil
                    )
                }
            }
        }

        // 2. Direct static HTML entry
        for candidate in ["index.html", "public/index.html"] {
            let htmlURL = resolved.appendingPathComponent(candidate)
            if fm.fileExists(atPath: htmlURL.path) {
                return DetectedRunCommand(
                    kind: .localHTML,
                    executable: "",
                    args: [],
                    displayCommand: "Preview \(candidate)",
                    workingDirectory: resolved,
                    entryFileURL: htmlURL
                )
            }
        }

        // 3. Swift executable package
        let swiftPkgURL = resolved.appendingPathComponent("Package.swift")
        if let content = try? String(contentsOf: swiftPkgURL, encoding: .utf8),
           content.contains(".executableTarget") || content.contains(".executable(") {
            let swiftBin = resolveExecutable("swift") ?? "/usr/bin/swift"
            return DetectedRunCommand(
                kind: .swiftExecutable,
                executable: swiftBin,
                args: ["run"],
                displayCommand: "swift run",
                workingDirectory: resolved,
                entryFileURL: nil
            )
        }

        // 4. Ferro workspace
        let ferroURL = resolved.appendingPathComponent("workspace.ferro")
        if fm.fileExists(atPath: ferroURL.path) {
            let ferroBin = resolveExecutable("ferro") ?? "ferro"
            return DetectedRunCommand(
                kind: .ferroExecutable,
                executable: ferroBin,
                args: ["run"],
                displayCommand: "ferro run",
                workingDirectory: resolved,
                entryFileURL: nil
            )
        }

        return DetectedRunCommand(
            kind: .sourceOnly,
            executable: "",
            args: [],
            displayCommand: "Source only (no runnable target detected)",
            workingDirectory: resolved,
            entryFileURL: nil
        )
    }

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

    private static func resolveExecutable(_ name: String) -> String? {
        let fm = FileManager.default
        let searchPaths = (ProcessInfo.processInfo.environment["PATH"] ?? "/usr/local/bin:/opt/homebrew/bin:/usr/bin:/bin")
            .split(separator: ":").map(String.init)
        for dir in searchPaths {
            let full = "\(dir)/\(name)"
            if fm.isExecutableFile(atPath: full) {
                return full
            }
        }
        return nil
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

public actor LiveRepoSessionManager {
    private let pgidBox = PGIDBox()
    private var pgid: Int32? = nil
    private var stdoutSource: DispatchSourceRead? = nil
    private var stdoutReadFD: Int32 = -1
    private var waitTask: Task<Void, Never>? = nil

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

    public init() {}

    public var activePID: Int32? { pgid }
    public var activePGID: Int32? { pgid }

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
        posix_spawnattr_setflags(&spawnAttrs, Int16(POSIX_SPAWN_SETPGROUP))
        posix_spawnattr_setpgroup(&spawnAttrs, 0)

        let argvStrings = [command.executable] + command.args
        var cArgs: [UnsafeMutablePointer<CChar>?] = argvStrings.map { strdup($0) }
        cArgs.append(nil)
        defer {
            for ptr in cArgs where ptr != nil {
                free(ptr)
            }
        }

        var childPID: pid_t = 0
        let spawnStatus = cArgs.withUnsafeMutableBufferPointer { buf in
            posix_spawn(&childPID, command.executable, &fileActions, &spawnAttrs, buf.baseAddress, environ)
        }
        close(writeFD)
        guard spawnStatus == 0, childPID > 0 else {
            close(readFD)
            throw NSError(domain: "LiveRepoSessionManager", code: Int(spawnStatus), userInfo: [NSLocalizedDescriptionKey: "Failed to spawn '\(command.displayCommand)' (errno \(spawnStatus))."])
        }

        self.pgid = childPID
        self.pgidBox.set(childPID)
        LiveRepoProcessRegistry.shared.register(childPID)
        self.stdoutReadFD = readFD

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

        let acc = LineAccumulator()
        let queue = DispatchQueue(label: "ferro.designer.live-repo.\(childPID)")
        let source = DispatchSource.makeReadSource(fileDescriptor: readFD, queue: queue)
        source.setEventHandler {
            var temp = [UInt8](repeating: 0, count: 4096)
            let n = read(readFD, &temp, temp.count)
            if n > 0 {
                let data = Data(bytes: temp, count: n)
                for line in acc.append(data) {
                    onLog(line)
                    if let url = LiveRepoCommandDetector.extractLocalURL(from: line) {
                        onURLDetected(url)
                    }
                }
            } else {
                if let tail = acc.flush() {
                    onLog(tail)
                    if let url = LiveRepoCommandDetector.extractLocalURL(from: tail) {
                        onURLDetected(url)
                    }
                }
                source.cancel()
            }
        }
        source.setCancelHandler {
            close(readFD)
        }
        self.stdoutSource = source
        source.resume()

        let pidToWait = childPID
        self.waitTask = Task.detached { [weak self] in
            var status: Int32 = 0
            while true {
                let waited = waitpid(pidToWait, &status, 0)
                if waited == pidToWait {
                    break
                }
                if waited == -1 && errno != EINTR {
                    break
                }
            }
            let exitCode: Int32
            if (status & 0x7f) == 0 {
                exitCode = (status >> 8) & 0xff
            } else {
                exitCode = -1
            }
            await self?.clearIfMatching(pid: pidToWait)
            onExit(exitCode)
        }

        return pidToWait
    }

    private func clearIfMatching(pid: Int32) {
        LiveRepoProcessRegistry.shared.unregister(pid)
        if self.pgid == pid {
            self.pgid = nil
            self.pgidBox.set(nil)
            self.stdoutSource?.cancel()
            self.stdoutSource = nil
            self.stdoutReadFD = -1
            self.waitTask = nil
        }
    }

    public func stop() async {
        waitTask?.cancel()
        waitTask = nil
        let targetPGID = pgidBox.take() ?? pgid
        pgid = nil
        if let targetPGID, targetPGID > 0 {
            LiveRepoProcessRegistry.shared.unregister(targetPGID)
            _ = kill(-targetPGID, SIGTERM)
            // Poll up to 400ms for graceful process-group exit, then escalate to SIGKILL.
            var exited = false
            for _ in 0..<20 {
                var status: Int32 = 0
                let res = waitpid(targetPGID, &status, WNOHANG)
                if res == targetPGID || res == -1 {
                    exited = true
                    break
                }
                try? await Task.sleep(nanoseconds: 20_000_000)
            }
            if !exited {
                _ = kill(-targetPGID, SIGKILL)
                var status: Int32 = 0
                _ = waitpid(targetPGID, &status, WNOHANG)
            }
            // Ensure no stragglers remain in the process group.
            _ = kill(-targetPGID, SIGKILL)
        }
        if let source = stdoutSource {
            source.cancel()
            stdoutSource = nil
        }
        stdoutReadFD = -1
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

        // 1. Token sync file diff if drifted (respect syncPath file extension over fallback target)
        let expectedTokens = designSystem.expectedTokenFileContent(platformTarget: repo.platformTarget, syncPath: repo.syncPath)
        if !repo.syncPath.isEmpty,
           let localPath = repo.localPath, !localPath.isEmpty {
            let syncURL = URL(fileURLWithPath: localPath, isDirectory: true).appendingPathComponent(repo.syncPath)
            let existing = (try? String(contentsOf: syncURL, encoding: .utf8)) ?? ""
            if existing != expectedTokens {
                fileReplacements[repo.syncPath] = expectedTokens
                patchedFiles.append(repo.syncPath)
                diffSections.append(unifiedDiff(path: repo.syncPath, old: existing, new: expectedTokens))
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
                diffSections.append(unifiedDiff(path: filePath, old: original, new: updated))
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

    static func unifiedDiff(path: String, old: String, new: String, maxLines: Int = 120) -> String {
        let oldLines = old.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        let newLines = new.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        var out: [String] = ["--- a/\(path)", "+++ b/\(path)"]
        let maxCount = max(oldLines.count, newLines.count)
        var changedChunks: [String] = []
        for i in 0..<maxCount {
            let o = i < oldLines.count ? oldLines[i] : nil
            let n = i < newLines.count ? newLines[i] : nil
            if o != n {
                if let o { changedChunks.append("-\(o)") }
                if let n { changedChunks.append("+\(n)") }
            }
        }
        if !changedChunks.isEmpty {
            out.append("@@ -1,\(oldLines.count) +1,\(newLines.count) @@")
            out.append(contentsOf: changedChunks.prefix(maxLines))
            if changedChunks.count > maxLines {
                out.append("... (\(changedChunks.count - maxLines) more changed lines)")
            }
        }
        return out.joined(separator: "\n")
    }
}

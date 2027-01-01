import Foundation

public struct ProcessResult: Sendable, Equatable {
    public let exitCode: Int32
    public let stdout: String
    public let stderr: String
    public let timedOut: Bool

    public init(exitCode: Int32, stdout: String, stderr: String, timedOut: Bool = false) {
        self.exitCode = exitCode
        self.stdout = stdout
        self.stderr = stderr
        self.timedOut = timedOut
    }
}

public protocol ProcessRunning: Sendable {
    func resolveExecutable(_ name: String) -> String?
    /// Runs a program to its end.
    ///
    /// - Parameter environment: Variables added to the ones the program inherits from the app.
    ///   A variable named here replaces an inherited one of the same name.
    func run(
        executable: String,
        args: [String],
        environment: [String: String],
        stdinData: Data?,
        cwd: URL?,
        timeoutSeconds: TimeInterval
    ) async -> ProcessResult
    /// Runs a program and reports each line it prints as it arrives.
    ///
    /// - Parameter environment: As for `run`.
    func runStreaming(
        executable: String,
        args: [String],
        environment: [String: String],
        stdinData: Data?,
        cwd: URL?,
        timeoutSeconds: TimeInterval,
        onStdoutLine: @escaping @Sendable (String) -> Void
    ) async -> ProcessResult
}

public extension ProcessRunning {
    /// Runs a program with the environment it inherits from the app.
    func run(
        executable: String,
        args: [String],
        stdinData: Data? = nil,
        cwd: URL? = nil,
        timeoutSeconds: TimeInterval = 30
    ) async -> ProcessResult {
        await run(executable: executable, args: args, environment: [:], stdinData: stdinData, cwd: cwd, timeoutSeconds: timeoutSeconds)
    }

    /// Runs a program with the environment it inherits from the app, line by line.
    func runStreaming(
        executable: String,
        args: [String],
        stdinData: Data? = nil,
        cwd: URL? = nil,
        timeoutSeconds: TimeInterval = 30,
        onStdoutLine: @escaping @Sendable (String) -> Void
    ) async -> ProcessResult {
        await runStreaming(
            executable: executable, args: args, environment: [:], stdinData: stdinData, cwd: cwd,
            timeoutSeconds: timeoutSeconds, onStdoutLine: onStdoutLine
        )
    }

    /// For a runner that has no streaming of its own: runs to the end, then reports the lines.
    func runStreaming(
        executable: String,
        args: [String],
        environment: [String: String],
        stdinData: Data?,
        cwd: URL?,
        timeoutSeconds: TimeInterval,
        onStdoutLine: @escaping @Sendable (String) -> Void
    ) async -> ProcessResult {
        let res = await run(
            executable: executable, args: args, environment: environment, stdinData: stdinData, cwd: cwd, timeoutSeconds: timeoutSeconds
        )
        for line in res.stdout.split(separator: "\n", omittingEmptySubsequences: false) {
            let s = String(line)
            if !s.isEmpty { onStdoutLine(s) }
        }
        return res
    }
}

/// Async process runner that concurrently drains stdout and stderr pipes
/// (avoiding 64 KiB pipe deadlocks), pipes stdin safely, and enforces timeouts.
public struct LiveProcessRunner: ProcessRunning, Sendable {
    public init() {}

    public func resolveExecutable(_ name: String) -> String? {
        let fm = FileManager.default
        if name.contains("/") {
            return fm.isExecutableFile(atPath: name) ? name : nil
        }
        var searchDirs: [String] = []
        if let pathEnv = ProcessInfo.processInfo.environment["PATH"] {
            searchDirs.append(contentsOf: pathEnv.split(separator: ":").map(String.init))
        }
        let home = NSHomeDirectory()
        searchDirs.append(contentsOf: [
            "\(home)/.local/bin",
            "/opt/homebrew/bin",
            "/usr/local/bin",
            "/usr/bin",
            "/bin"
        ])
        for dir in searchDirs where !dir.isEmpty {
            let candidate = "\(dir)/\(name)"
            if fm.isExecutableFile(atPath: candidate) {
                return candidate
            }
        }
        return nil
    }

    public func run(
        executable: String,
        args: [String],
        environment: [String: String],
        stdinData: Data?,
        cwd: URL?,
        timeoutSeconds: TimeInterval
    ) async -> ProcessResult {
        await Task.detached(priority: .userInitiated) {
            Self.runBlocking(
                executable: executable,
                args: args,
                environment: environment,
                stdinData: stdinData,
                cwd: cwd,
                timeoutSeconds: timeoutSeconds
            )
        }.value
    }

    /// Adds `environment` to the variables `process` inherits. With nothing to add, the
    /// process keeps the app's environment as it is.
    private static func add(_ environment: [String: String], to process: Process) {
        guard !environment.isEmpty else { return }
        process.environment = ProcessInfo.processInfo.environment.merging(environment) { _, added in added }
    }

    private static func runBlocking(
        executable: String,
        args: [String],
        environment: [String: String],
        stdinData: Data?,
        cwd: URL?,
        timeoutSeconds: TimeInterval
    ) -> ProcessResult {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: executable)
        proc.arguments = args
        add(environment, to: proc)
        if let cwd {
            proc.currentDirectoryURL = cwd
        }

        let inPipe = Pipe()
        let outPipe = Pipe()
        let errPipe = Pipe()
        proc.standardInput = inPipe
        proc.standardOutput = outPipe
        proc.standardError = errPipe

        let doneSem = DispatchSemaphore(value: 0)
        proc.terminationHandler = { _ in doneSem.signal() }

        do {
            try proc.run()
        } catch {
            return ProcessResult(exitCode: 127, stdout: "", stderr: error.localizedDescription)
        }

        // Write stdin asynchronously and close so child sees EOF without blocking stdout/stderr.
        if let stdinData {
            DispatchQueue.global(qos: .userInitiated).async {
                try? inPipe.fileHandleForWriting.write(contentsOf: stdinData)
                try? inPipe.fileHandleForWriting.close()
            }
        } else {
            try? inPipe.fileHandleForWriting.close()
        }

        // Drain stdout and stderr concurrently to prevent 64 KiB pipe buffer deadlocks.
        final class DataBox: @unchecked Sendable {
            var data = Data()
        }
        let outBox = DataBox()
        let errBox = DataBox()
        let readGroup = DispatchGroup()

        readGroup.enter()
        DispatchQueue.global(qos: .userInitiated).async {
            outBox.data = outPipe.fileHandleForReading.readDataToEndOfFile()
            readGroup.leave()
        }
        readGroup.enter()
        DispatchQueue.global(qos: .userInitiated).async {
            errBox.data = errPipe.fileHandleForReading.readDataToEndOfFile()
            readGroup.leave()
        }

        let waitResult = doneSem.wait(timeout: .now() + max(0.1, timeoutSeconds))
        let timedOut = (waitResult == .timedOut)
        if timedOut {
            proc.terminate()
            _ = doneSem.wait(timeout: .now() + 2.0)
        }
        _ = readGroup.wait(timeout: .now() + 2.0)

        return ProcessResult(
            exitCode: timedOut ? 124 : proc.terminationStatus,
            stdout: String(decoding: outBox.data, as: UTF8.self),
            stderr: String(decoding: errBox.data, as: UTF8.self),
            timedOut: timedOut
        )
    }

    private final class StreamingProcessBox: @unchecked Sendable {
        private let lock = NSLock()
        private var process: Process?
        func set(_ p: Process) { lock.withLock { process = p } }
        func terminate() { lock.withLock { if process?.isRunning == true { process?.terminate() } } }
    }

    public func runStreaming(
        executable: String,
        args: [String],
        environment: [String: String],
        stdinData: Data?,
        cwd: URL?,
        timeoutSeconds: TimeInterval,
        onStdoutLine: @escaping @Sendable (String) -> Void
    ) async -> ProcessResult {
        let procBox = StreamingProcessBox()
        return await withTaskCancellationHandler {
            await Task.detached(priority: .userInitiated) {
                Self.runStreamingBlocking(
                    executable: executable,
                    args: args,
                    environment: environment,
                    stdinData: stdinData,
                    cwd: cwd,
                    timeoutSeconds: timeoutSeconds,
                    procBox: procBox,
                    onStdoutLine: onStdoutLine
                )
            }.value
        } onCancel: {
            procBox.terminate()
        }
    }

    private static func runStreamingBlocking(
        executable: String,
        args: [String],
        environment: [String: String],
        stdinData: Data?,
        cwd: URL?,
        timeoutSeconds: TimeInterval,
        procBox: StreamingProcessBox,
        onStdoutLine: @escaping @Sendable (String) -> Void
    ) -> ProcessResult {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: executable)
        proc.arguments = args
        add(environment, to: proc)
        if let cwd {
            proc.currentDirectoryURL = cwd
        }
        procBox.set(proc)

        let inPipe = Pipe()
        let outPipe = Pipe()
        let errPipe = Pipe()
        proc.standardInput = inPipe
        proc.standardOutput = outPipe
        proc.standardError = errPipe

        let doneSem = DispatchSemaphore(value: 0)
        proc.terminationHandler = { _ in doneSem.signal() }

        do {
            try proc.run()
        } catch {
            return ProcessResult(exitCode: 127, stdout: "", stderr: error.localizedDescription)
        }

        if let stdinData {
            DispatchQueue.global(qos: .userInitiated).async {
                try? inPipe.fileHandleForWriting.write(contentsOf: stdinData)
                try? inPipe.fileHandleForWriting.close()
            }
        } else {
            try? inPipe.fileHandleForWriting.close()
        }

        final class StreamCollector: @unchecked Sendable {
            let lock = NSLock()
            var outAll = Data()
            var errAll = Data()
            var lineBuf = Data()
        }
        let collector = StreamCollector()
        let outDone = DispatchSemaphore(value: 0)
        let errDone = DispatchSemaphore(value: 0)

        outPipe.fileHandleForReading.readabilityHandler = { handle in
            let chunk = handle.availableData
            if chunk.isEmpty {
                handle.readabilityHandler = nil
                var trailing: String?
                collector.lock.withLock {
                    if !collector.lineBuf.isEmpty {
                        trailing = String(decoding: collector.lineBuf, as: UTF8.self)
                        collector.lineBuf.removeAll()
                    }
                }
                if let trailing, !trailing.isEmpty { onStdoutLine(trailing) }
                outDone.signal()
                return
            }
            var linesToEmit: [String] = []
            collector.lock.withLock {
                collector.outAll.append(chunk)
                collector.lineBuf.append(chunk)
                while let nl = collector.lineBuf.firstIndex(of: 10) {
                    let lineData = collector.lineBuf[collector.lineBuf.startIndex..<nl]
                    linesToEmit.append(String(decoding: lineData, as: UTF8.self))
                    collector.lineBuf.removeSubrange(collector.lineBuf.startIndex...nl)
                }
            }
            for line in linesToEmit {
                onStdoutLine(line)
            }
        }

        DispatchQueue.global(qos: .userInitiated).async {
            let data = errPipe.fileHandleForReading.readDataToEndOfFile()
            collector.lock.withLock { collector.errAll = data }
            errDone.signal()
        }

        let waitResult = doneSem.wait(timeout: .now() + max(0.1, timeoutSeconds))
        let timedOut = (waitResult == .timedOut)
        if timedOut {
            proc.terminate()
            _ = doneSem.wait(timeout: .now() + 2.0)
        }
        _ = outDone.wait(timeout: .now() + 2.0)
        outPipe.fileHandleForReading.readabilityHandler = nil
        _ = errDone.wait(timeout: .now() + 2.0)

        let (stdout, stderr) = collector.lock.withLock {
            (String(decoding: collector.outAll, as: UTF8.self), String(decoding: collector.errAll, as: UTF8.self))
        }
        return ProcessResult(
            exitCode: timedOut ? 124 : proc.terminationStatus,
            stdout: stdout,
            stderr: stderr,
            timedOut: timedOut
        )
    }
}

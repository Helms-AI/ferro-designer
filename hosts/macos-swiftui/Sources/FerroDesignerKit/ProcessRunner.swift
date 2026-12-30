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
    func run(
        executable: String,
        args: [String],
        stdinData: Data?,
        cwd: URL?,
        timeoutSeconds: TimeInterval
    ) async -> ProcessResult
}

public extension ProcessRunning {
    func run(
        executable: String,
        args: [String],
        stdinData: Data? = nil,
        cwd: URL? = nil,
        timeoutSeconds: TimeInterval = 30
    ) async -> ProcessResult {
        await run(executable: executable, args: args, stdinData: stdinData, cwd: cwd, timeoutSeconds: timeoutSeconds)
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
        stdinData: Data?,
        cwd: URL?,
        timeoutSeconds: TimeInterval
    ) async -> ProcessResult {
        await Task.detached(priority: .userInitiated) {
            Self.runBlocking(
                executable: executable,
                args: args,
                stdinData: stdinData,
                cwd: cwd,
                timeoutSeconds: timeoutSeconds
            )
        }.value
    }

    private static func runBlocking(
        executable: String,
        args: [String],
        stdinData: Data?,
        cwd: URL?,
        timeoutSeconds: TimeInterval
    ) -> ProcessResult {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: executable)
        proc.arguments = args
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
}

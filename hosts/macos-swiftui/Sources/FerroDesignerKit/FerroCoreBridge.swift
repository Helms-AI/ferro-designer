import Foundation

public struct CoreCommandResult: Sendable {
    public let exitCode: Int32
    public let stdout: String
    public let stderr: String
}

public final class FerroCoreBridge: @unchecked Sendable {
    public let binaryURL: URL?
    private let processRunner: any ProcessRunning
    private let lock = NSLock()
    private var stdioProcess: Process?
    private var stdinHandle: FileHandle?
    private var stdoutHandle: FileHandle?
    private var stderrHandle: FileHandle?

    public init(binaryURL: URL? = nil, processRunner: any ProcessRunning = LiveProcessRunner()) {
        self.binaryURL = binaryURL ?? Self.locateCoreBinary()
        self.processRunner = processRunner
    }

    public static func locateCoreBinary() -> URL? {
        let fm = FileManager.default
        if let envPath = ProcessInfo.processInfo.environment["FERRO_DESIGNER_CORE_BIN"],
           fm.isExecutableFile(atPath: envPath) {
            return URL(fileURLWithPath: envPath)
        }
        if let bundled = Bundle.main.resourceURL?.appendingPathComponent("ferro-designer-core"),
           fm.isExecutableFile(atPath: bundled.path) {
            return bundled
        }
        let exeDir = URL(fileURLWithPath: CommandLine.arguments[0]).standardizedFileURL.deletingLastPathComponent()
        let cwd = URL(fileURLWithPath: fm.currentDirectoryPath)
        let candidates: [URL] = [
            exeDir.appendingPathComponent("ferro-designer-core-macos-arm64"),
            exeDir.appendingPathComponent("ferro-designer-core"),
            cwd.appendingPathComponent("target/release/ferro-designer-core"),
            cwd.appendingPathComponent(".build/ferro-designer-core"),
            cwd.appendingPathComponent("../target/release/ferro-designer-core"),
            cwd.appendingPathComponent("../../target/release/ferro-designer-core"),
            cwd.appendingPathComponent("../../.build/ferro-designer-core")
        ]
        for url in candidates {
            let std = url.standardizedFileURL
            if fm.isExecutableFile(atPath: std.path) {
                return std
            }
        }
        return nil
    }

    public func run(args: [String]) -> CoreCommandResult {
        guard let bin = binaryURL else {
            return CoreCommandResult(
                exitCode: 127,
                stdout: #"{"schema_version":1,"ok":false,"error":"ferro-designer-core binary not found"}"#,
                stderr: "ferro-designer-core binary not found"
            )
        }
        let proc = Process()
        proc.executableURL = bin
        proc.arguments = args
        let outPipe = Pipe()
        let errPipe = Pipe()
        proc.standardOutput = outPipe
        proc.standardError = errPipe
        do {
            try proc.run()
            final class DataBox: @unchecked Sendable { var data = Data() }
            let outBox = DataBox()
            let errBox = DataBox()
            let group = DispatchGroup()
            group.enter()
            DispatchQueue.global(qos: .userInitiated).async {
                outBox.data = outPipe.fileHandleForReading.readDataToEndOfFile()
                group.leave()
            }
            group.enter()
            DispatchQueue.global(qos: .userInitiated).async {
                errBox.data = errPipe.fileHandleForReading.readDataToEndOfFile()
                group.leave()
            }
            proc.waitUntilExit()
            group.wait()
            return CoreCommandResult(
                exitCode: proc.terminationStatus,
                stdout: String(decoding: outBox.data, as: UTF8.self),
                stderr: String(decoding: errBox.data, as: UTF8.self)
            )
        } catch {
            return CoreCommandResult(exitCode: 1, stdout: "", stderr: error.localizedDescription)
        }
    }

    public func runAsync(args: [String], timeoutSeconds: TimeInterval = 30) async -> CoreCommandResult {
        guard let bin = binaryURL else {
            return CoreCommandResult(
                exitCode: 127,
                stdout: #"{"schema_version":1,"ok":false,"error":"ferro-designer-core binary not found"}"#,
                stderr: "ferro-designer-core binary not found"
            )
        }
        let res = await processRunner.run(executable: bin.path, args: args, stdinData: nil, cwd: nil, timeoutSeconds: timeoutSeconds)
        return CoreCommandResult(exitCode: res.exitCode, stdout: res.stdout, stderr: res.stderr)
    }

    public func startStdioSession() -> String? {
        lock.lock(); defer { lock.unlock() }
        guard let bin = binaryURL else { return nil }
        if stdioProcess?.isRunning == true { return nil }
        let proc = Process()
        proc.executableURL = bin
        proc.arguments = ["--stdio"]
        let inPipe = Pipe()
        let outPipe = Pipe()
        let errPipe = Pipe()
        proc.standardInput = inPipe
        proc.standardOutput = outPipe
        proc.standardError = errPipe
        do {
            try proc.run()
            self.stdioProcess = proc
            self.stdinHandle = inPipe.fileHandleForWriting
            self.stdoutHandle = outPipe.fileHandleForReading
            self.stderrHandle = errPipe.fileHandleForReading
            // Drain stderr asynchronously so stdio never deadlocks on >64 KiB warnings.
            let errReader = errPipe.fileHandleForReading
            errReader.readabilityHandler = { handle in
                if handle.availableData.isEmpty {
                    handle.readabilityHandler = nil
                }
            }
            return readLineLocked()
        } catch {
            return nil
        }
    }

    public func sendStdioCommand(_ dict: [String: String]) -> String? {
        lock.lock(); defer { lock.unlock() }
        guard stdioProcess?.isRunning == true,
              let stdinHandle,
              let data = try? JSONSerialization.data(withJSONObject: dict, options: []),
              var line = String(data: data, encoding: .utf8) else {
            return nil
        }
        line.append("\n")
        do {
            try stdinHandle.write(contentsOf: Data(line.utf8))
        } catch {
            return nil
        }
        return readLineLocked()
    }

    public func stopStdioSession() {
        lock.lock(); defer { lock.unlock() }
        if let stdinHandle {
            try? stdinHandle.write(contentsOf: Data("{\"op\":\"quit\"}\n".utf8))
            try? stdinHandle.close()
        }
        stderrHandle?.readabilityHandler = nil
        stdioProcess?.waitUntilExit()
        stdioProcess = nil
        stdinHandle = nil
        stdoutHandle = nil
        stderrHandle = nil
    }

    private func readLineLocked() -> String? {
        guard let stdoutHandle else { return nil }
        var buffer = Data()
        while true {
            let chunk = stdoutHandle.readData(ofLength: 1)
            if chunk.isEmpty { break }
            if chunk[0] == 10 { break }
            buffer.append(chunk)
        }
        return buffer.isEmpty ? nil : String(decoding: buffer, as: UTF8.self)
    }
}

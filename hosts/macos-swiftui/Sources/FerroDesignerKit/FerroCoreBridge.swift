import Foundation

public struct CoreCommandResult: Sendable {
    public let exitCode: Int32
    public let stdout: String
    public let stderr: String
}

public final class FerroCoreBridge: @unchecked Sendable {
    public let binaryURL: URL?
    private let lock = NSLock()
    private var stdioProcess: Process?
    private var stdinHandle: FileHandle?
    private var stdoutHandle: FileHandle?

    public init(binaryURL: URL? = nil) {
        self.binaryURL = binaryURL ?? Self.locateCoreBinary()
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
            let outData = outPipe.fileHandleForReading.readDataToEndOfFile()
            let errData = errPipe.fileHandleForReading.readDataToEndOfFile()
            proc.waitUntilExit()
            return CoreCommandResult(
                exitCode: proc.terminationStatus,
                stdout: String(decoding: outData, as: UTF8.self),
                stderr: String(decoding: errData, as: UTF8.self)
            )
        } catch {
            return CoreCommandResult(exitCode: 1, stdout: "", stderr: error.localizedDescription)
        }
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
        proc.standardInput = inPipe
        proc.standardOutput = outPipe
        proc.standardError = Pipe()
        do {
            try proc.run()
            self.stdioProcess = proc
            self.stdinHandle = inPipe.fileHandleForWriting
            self.stdoutHandle = outPipe.fileHandleForReading
            return readLineLocked()
        } catch {
            return nil
        }
    }

    public func sendStdioCommand(_ dict: [String: String]) -> String? {
        lock.lock(); defer { lock.unlock() }
        guard let stdinHandle,
              let data = try? JSONSerialization.data(withJSONObject: dict, options: []),
              var line = String(data: data, encoding: .utf8) else {
            return nil
        }
        line.append("\n")
        try? stdinHandle.write(contentsOf: Data(line.utf8))
        return readLineLocked()
    }

    public func stopStdioSession() {
        lock.lock(); defer { lock.unlock() }
        if let stdinHandle {
            try? stdinHandle.write(contentsOf: Data("{\"op\":\"quit\"}\n".utf8))
            try? stdinHandle.close()
        }
        stdioProcess?.waitUntilExit()
        stdioProcess = nil
        stdinHandle = nil
        stdoutHandle = nil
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

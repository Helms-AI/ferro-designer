import Foundation
import Darwin

// MARK: - Live Workspace & Audit Log File Watcher

public final class WorkspaceFileWatcher: @unchecked Sendable {
    private let lock = NSLock()
    private let queue = DispatchQueue(label: "ferro.designer.workspace-watcher")
    private let debounceMs: Int
    private var sources: [DispatchSourceFileSystemObject] = []
    private var pendingPaths = Set<String>()
    private var pendingWork: DispatchWorkItem? = nil
    private var activeHandler: (@Sendable (Set<String>) -> Void)? = nil
    private var watching: Bool = false

    public init(debounceMs: Int = 250) {
        self.debounceMs = max(25, debounceMs)
    }

    deinit {
        stop()
    }

    public var isWatching: Bool {
        lock.withLock { watching }
    }

    public func start(
        auditLogURL: URL,
        repoDirectories: [URL],
        additionalDirectories: [URL] = [],
        onChange: @escaping @Sendable (Set<String>) -> Void
    ) {
        stop()
        lock.withLock {
            activeHandler = onChange
            watching = true
        }

        let fm = FileManager.default
        let auditDir = auditLogURL.deletingLastPathComponent()
        if !fm.fileExists(atPath: auditDir.path) {
            try? fm.createDirectory(at: auditDir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        }
        // Watch audit.jsonl directly if present, plus its parent directory so atomic renames and first-write creation fire.
        if fm.fileExists(atPath: auditLogURL.path) {
            watchPath(auditLogURL.path, tag: "audit", mask: [.write, .extend, .rename, .attrib])
        }
        watchPath(auditDir.path, tag: "store-dir", mask: [.write, .extend, .rename, .delete])

        var seenDirs = Set<String>([auditDir.resolvingSymlinksInPath().standardizedFileURL.path])
        for extraURL in additionalDirectories {
            let resolved = extraURL.resolvingSymlinksInPath().standardizedFileURL
            if !fm.fileExists(atPath: resolved.path) {
                try? fm.createDirectory(at: resolved, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            }
            guard fm.fileExists(atPath: resolved.path), !seenDirs.contains(resolved.path) else { continue }
            seenDirs.insert(resolved.path)
            watchPath(resolved.path, tag: "store-sub:\(resolved.path)", mask: [.write, .extend, .rename, .delete])
        }

        for repoURL in repoDirectories {
            let resolved = repoURL.resolvingSymlinksInPath().standardizedFileURL
            guard fm.fileExists(atPath: resolved.path) else { continue }
            for candidate in [resolved, resolved.appendingPathComponent("src", isDirectory: true)] {
                guard fm.fileExists(atPath: candidate.path), !seenDirs.contains(candidate.path) else { continue }
                seenDirs.insert(candidate.path)
                watchPath(candidate.path, tag: "repo:\(resolved.path)", mask: [.write, .extend, .rename, .delete])
            }
        }
    }

    public func stop() {
        let toCancel = lock.withLock { () -> ([DispatchSourceFileSystemObject], DispatchWorkItem?) in
            watching = false
            activeHandler = nil
            pendingPaths.removeAll()
            let existing = sources
            sources.removeAll()
            let work = pendingWork
            pendingWork = nil
            return (existing, work)
        }
        toCancel.1?.cancel()
        for src in toCancel.0 {
            src.cancel()
        }
    }

    private func watchPath(_ path: String, tag: String, mask: DispatchSource.FileSystemEvent) {
        let fd = open(path, O_EVTONLY)
        guard fd >= 0 else { return }

        let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: mask, queue: queue)
        source.setEventHandler { [weak self] in
            self?.scheduleEvent(tag: tag)
        }
        source.setCancelHandler {
            close(fd)
        }
        lock.withLock {
            sources.append(source)
        }
        source.resume()
    }

    private func scheduleEvent(tag: String) {
        let delay = DispatchTimeInterval.milliseconds(debounceMs)
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            let snapshot = self.lock.withLock { () -> (Set<String>, (@Sendable (Set<String>) -> Void)?) in
                let paths = self.pendingPaths
                self.pendingPaths.removeAll()
                self.pendingWork = nil
                return (paths, self.activeHandler)
            }
            if !snapshot.0.isEmpty {
                snapshot.1?(snapshot.0)
            }
        }

        let prev = lock.withLock { () -> DispatchWorkItem? in
            pendingPaths.insert(tag)
            let old = pendingWork
            pendingWork = work
            return old
        }
        prev?.cancel()
        queue.asyncAfter(deadline: .now() + delay, execute: work)
    }
}

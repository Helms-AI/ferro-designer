import Foundation
import Darwin

// MARK: - Persistent Per-Project & Global Conversation Store

public final class ConversationPersistenceStore: Sendable {
    public let rootURL: URL

    public var conversationsDirectoryURL: URL {
        rootURL.appendingPathComponent("conversations", isDirectory: true)
    }

    public var projectsDirectoryURL: URL {
        conversationsDirectoryURL.appendingPathComponent("projects", isDirectory: true)
    }

    public var globalArchiveURL: URL {
        conversationsDirectoryURL.appendingPathComponent("global.json", isDirectory: false)
    }

    public init(rootURL: URL? = nil) {
        if let rootURL {
            self.rootURL = rootURL
        } else {
            self.rootURL = DiskPersistenceStore().rootURL
        }
    }

    public func archiveURL(for scope: ConversationScope) throws -> URL {
        switch scope {
        case .global:
            return globalArchiveURL
        case .project(let rawID):
            let trimmed = rawID.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, !trimmed.contains(".."), !trimmed.contains("/") else {
                throw ValidationError.invalidSlug(rawID)
            }
            let slug = PathValidator.slugify(trimmed)
            let safeSlug = try PathValidator.validateSlug(slug.isEmpty ? "project" : slug)
            let candidate = projectsDirectoryURL.appendingPathComponent("\(safeSlug).json", isDirectory: false)
            return try PathValidator.ensureContained(child: candidate, within: conversationsDirectoryURL)
        }
    }

    public func loadArchive(for scope: ConversationScope) -> AssistantScopeArchive {
        (try? readArchive(for: scope)) ?? AssistantScopeArchive()
    }

    /// A failed decode must never turn a damaged or newer archive into an empty writable thread.
    func readArchive(for scope: ConversationScope) throws -> AssistantScopeArchive {
        let url = try archiveURL(for: scope)
        guard FileManager.default.fileExists(atPath: url.path) else { return AssistantScopeArchive() }
        let archive = try JSONDecoder().decode(AssistantScopeArchive.self, from: Data(contentsOf: url))
        guard (1...2).contains(archive.schemaVersion), archive.threads.allSatisfy({ $0.scope == scope }) else {
            throw StudioToolError.failed("The conversation archive belongs to a different scope or version.")
        }
        return archive
    }

    /// The lock lives beside the archive because an atomic save replaces the archive inode.
    /// No async work (especially model execution) happens inside a transaction.
    @discardableResult
    func updateArchive<Value>(for scope: ConversationScope, _ edit: (inout AssistantScopeArchive) throws -> Value) throws -> Value {
        let fm = FileManager.default
        try ensureSecureDirectory(scope.isGlobal ? conversationsDirectoryURL : projectsDirectoryURL, fileManager: fm)
        let url = try archiveURL(for: scope)
        let fd = open(url.appendingPathExtension("lock").path, O_CREAT | O_RDWR | O_CLOEXEC | O_NOFOLLOW, 0o600)
        guard fd >= 0 else { throw StudioToolError.failed("Cannot open the conversation lock.") }
        defer { close(fd) }
        guard flock(fd, LOCK_EX) == 0 else { throw StudioToolError.failed("Cannot lock the conversation.") }
        defer { flock(fd, LOCK_UN) }
        var archive = try readArchive(for: scope)
        let before = archive
        let value = try edit(&archive)
        guard before != archive else { return value }
        if before.schemaVersion == 1, fm.fileExists(atPath: url.path) {
            let backup = url.appendingPathExtension("v1-backup")
            if !fm.fileExists(atPath: backup.path) {
                try fm.copyItem(at: url, to: backup)
                try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: backup.path)
            }
        }
        archive.schemaVersion = 2
        try writeArchive(archive, to: url)
        return value
    }

    public func saveArchive(_ archive: AssistantScopeArchive, for scope: ConversationScope) throws {
        try updateArchive(for: scope) { $0 = archive }
    }

    private func writeArchive(_ archive: AssistantScopeArchive, to url: URL) throws {
        let fm = FileManager.default
        // Redact secrets across persisted message text before writing to disk
        var sanitized = archive
        sanitized.threads = archive.threads.map { thread in
            var copy = thread
            copy.title = SecretRedactor.redact(thread.title)
            copy.messages = thread.messages.map { msg in
                AssistantMessage(
                    id: msg.id,
                    isUser: msg.isUser,
                    author: msg.author,
                    modelLabel: msg.modelLabel,
                    text: SecretRedactor.redact(msg.text),
                    proposal: msg.proposal,
                    timestamp: msg.timestamp,
                    toolTraces: msg.toolTraces.map {
                        AssistantToolTrace(id: $0.id, toolName: $0.toolName, status: $0.status, durationMs: $0.durationMs)
                    },
                    latencyMs: msg.latencyMs, feedback: msg.feedback.map(SecretRedactor.redact)
                )
            }
            return copy
        }

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        let data = try encoder.encode(sanitized)
        try data.write(to: url, options: .atomic)
        try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }

    public func deleteArchive(for scope: ConversationScope) throws {
        let url = try archiveURL(for: scope)
        if FileManager.default.fileExists(atPath: url.path) {
            try FileManager.default.removeItem(at: url)
        }
    }

    public func listProjectScopeKeys() -> [String] {
        guard let entries = try? FileManager.default.contentsOfDirectory(
            at: projectsDirectoryURL,
            includingPropertiesForKeys: nil
        ) else {
            return []
        }
        return entries
            .filter { $0.pathExtension == "json" }
            .map { $0.deletingPathExtension().lastPathComponent }
            .sorted()
    }

    @discardableResult
    public static func ensureActiveThread(
        in archive: inout AssistantScopeArchive,
        scope: ConversationScope,
        defaultTitle: String = "New conversation"
    ) -> AssistantThread {
        if let activeID = archive.activeThreadID,
           let existing = archive.threads.first(where: { $0.id == activeID }) {
            return existing
        }
        if let first = archive.threads.first {
            archive.activeThreadID = first.id
            return first
        }
        let now = isoTimestamp()
        let created = AssistantThread(
            id: UUID().uuidString,
            title: defaultTitle,
            scope: scope,
            createdAt: now,
            updatedAt: now,
            messages: []
        )
        archive.threads.insert(created, at: 0)
        archive.activeThreadID = created.id
        return created
    }

    public static func deriveThreadTitle(from prompt: String, fallback: String = "New conversation") -> String {
        let collapsed = prompt
            .replacingOccurrences(of: "\n", with: " ")
            .split(whereSeparator: { $0.isWhitespace })
            .joined(separator: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !collapsed.isEmpty else { return fallback }
        if collapsed.count <= 44 { return collapsed }
        return String(collapsed.prefix(43)).trimmingCharacters(in: .whitespaces) + "…"
    }

    public static func isoTimestamp(_ date: Date = Date()) -> String {
        ISO8601DateFormatter().string(from: date)
    }

    private func ensureSecureDirectory(_ url: URL, fileManager fm: FileManager) throws {
        if !fm.fileExists(atPath: conversationsDirectoryURL.path) {
            try fm.createDirectory(at: conversationsDirectoryURL, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        }
        if !fm.fileExists(atPath: url.path) {
            try fm.createDirectory(at: url, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        }
        try? fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: conversationsDirectoryURL.path)
        try? fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: url.path)
    }
}

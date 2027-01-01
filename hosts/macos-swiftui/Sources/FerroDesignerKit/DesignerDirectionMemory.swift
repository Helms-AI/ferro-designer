import Foundation

private struct DirectionMemoryReceipt: Decodable {
    let ok: Bool
    let id: String?
    let ring: Int?
    let vaultId: String?
    let deleted: Bool?
    let error: Failure?
    struct Failure: Decodable { let code: String }
}

extension StudioStore {
    private var memoriesExecutable: String? {
        let path = ProcessInfo.processInfo.environment["FERRO_MEMORIES_BIN"] ?? "ferro-memories"
        return processRunner.resolveExecutable(path)
    }

    public var directionMemoryAvailable: Bool { memoriesExecutable != nil }

    /// Only the explicitly promoted, unexpired selection from the current brand is usable.
    func brandDirectionNotes(projectID: String, systemID: String) -> String {
        guard let system = designSystems.first(where: { $0.id == systemID }),
              projects.first(where: { $0.id == projectID })?.designSystemId == systemID,
              let boards = try? directionArchive.read() else { return "" }
        let revision = system.computeLockSha256()
        var lines: [String] = []
        for board in boards where board.projectID == projectID && board.systemID == systemID
            && board.systemRevision == revision && board.promoted?.isEmpty == false {
            for region in DesignerDirectionRegion.allCases where board.remembers(region) {
                guard let note = board.activeChoice(for: region),
                      let choice = board.directions.first(where: { $0.id == note.directionID }) else { continue }
                lines.append("Saved brand choice for \(region.label) — \(choice.title). \(note.reason)")
            }
        }
        return String(lines.prefix(12).joined(separator: "\n").prefix(4000))
    }

    /// One local Ring 0 vault per project and system. Terminal messages cannot promote a choice.
    @discardableResult
    public func setDirectionMemory(
        boardID: String, region: DesignerDirectionRegion, remember: Bool
    ) async throws -> DesignerDirectionBoard {
        guard let executable = memoriesExecutable else {
            throw StudioToolError.failed("Connect Ferro Memories to change this saved choice.")
        }
        guard let observed = directionBoards.first(where: { $0.id == boardID }) else {
            throw StudioToolError.failed("Reopen the direction board.")
        }
        let key = try designerDigest([observed.projectID, observed.systemID])
        let vault = "designer-" + key
        let root = persistence.rootURL.appendingPathComponent("direction-memories", isDirectory: true)
            .appendingPathComponent(key, isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700])
        let slot = try designerDigest([boardID, region.rawValue])
        guard let lease = try DesignerJobLease(at: root.appendingPathComponent(slot + ".lock")) else {
            throw StudioToolError.failed("This choice is already being saved.")
        }
        defer { withExtendedLifetime(lease) {} }
        guard let current = try directionArchive.read().first(where: { $0.id == boardID }),
              current == observed else { throw StudioToolError.failed("The board changed. Reopen it before saving.") }
        let choice = current.activeChoice(for: region)
        if remember {
            guard let choice, try isCurrentDirectionBoard(current),
                  try DirectionSources(store: self, request: current.request).checked(current).warnings == current.warnings,
                  projects.first(where: { $0.id == current.projectID })?.designSystemId == current.systemID,
                  designSystems.first(where: { $0.id == current.systemID })?.computeLockSha256() == current.systemRevision,
                  !choice.reason.hasPrefix("--") else {
                throw StudioToolError.failed("Keep a current direction before saving a brand decision.")
            }
        } else if !current.hasDirectionMemory(region) { return current }
        var args = [remember ? "remember" : "forget", "--store", root.appendingPathComponent("choices.json").path,
                    "--id", slot, "--json"]
        if remember, let choice {
            let expiry = choice.expiresAt.map { " Valid until " + ISO8601DateFormatter().string(from: $0) } ?? ""
            args += ["--ring", "0", "--kind", "Decision", "--vault", vault, "--repo", key,
                     "--title", "Approved \(region.label) for \(current.brandName)",
                     "--summary", choice.reason + expiry, "--path", choice.evidence]
        }
        let response = await processRunner.run(executable: executable, args: args, environment: [:],
            stdinData: nil, cwd: root, timeoutSeconds: 10)
        guard !response.timedOut, let receipt = try? JSONDecoder().decode(DirectionMemoryReceipt.self, from: Data(response.stdout.utf8)),
              (!remember && receipt.error?.code == "E_NOT_FOUND") ||
              (response.exitCode == 0 && receipt.ok && receipt.id == slot &&
               (remember ? receipt.ring == 0 && receipt.vaultId == vault : receipt.deleted == true)) else {
            throw StudioToolError.failed("Could not verify the local Memories change. Reopen the board and check this choice.")
        }
        return try editDirectionBoard(id: boardID, requireCurrent: remember) { board in
            guard board.revision == observed.revision else { throw StudioToolError.failed("The choice changed. Recheck Memories.") }
            var promoted = board.promoted ?? [:]
            promoted[region.rawValue] = remember ? choice?.id : nil
            board.promoted = promoted
        }
    }
}

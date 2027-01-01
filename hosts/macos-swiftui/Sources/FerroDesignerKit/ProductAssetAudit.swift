import Foundation

/// The manifest covers small icons and expected derivatives that a disk scan cannot identify.
struct ProductAssetAudit {
    let folder: URL
    let manifest: ProductManifest

    func report(drifts: [String], runner: any ProcessRunning) async throws -> ToolValue {
        let checkout = try HandoffCheckout(path: folder.path)
        var missing: [String] = []
        var files: [ToolValue] = []
        var copies: [String: [String]] = [:]
        var total = 0
        for asset in manifest.files {
            guard let url = try? checkout.file(asset.path) else { continue }
            guard FileManager.default.fileExists(atPath: url.path) else {
                missing.append(asset.path)
                continue
            }
            guard !drifts.contains(asset.path),
                  let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize else { continue }
            files.append(["path": .string(asset.path), "bytes": .int(size)])
            total += size
            copies[asset.digest, default: []].append(asset.path)
        }
        let duplicates = copies.values.filter { $0.count > 1 }.map { $0.sorted() }.sorted { $0[0] < $1[0] }
        var disk: ToolValue = ["status": "skipped"]
        if files.count == manifest.files.count, isExactStage() {
            disk = try await measure(runner)
        }
        return [
            "files": .array(files), "total_bytes": .int(total), "missing": .strings(missing.sorted()),
            "duplicates": .array(duplicates.map(ToolValue.strings)), "disk": disk
        ]
    }

    /// Reject unlisted entries before descending into them, including hidden directories and links.
    private func isExactStage() -> Bool {
        guard (try? folder.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) == false,
              folder.resolvingSymlinksInPath().path == folder.path else { return false }
        var paths = Set(manifest.files.map(\.path))
        paths.insert("manifest.json")
        let keys: Set<URLResourceKey> = [.isDirectoryKey, .isSymbolicLinkKey, .isRegularFileKey, .linkCountKey]
        func check(_ directory: URL, prefix: String) -> Bool {
            guard let children = try? FileManager.default.contentsOfDirectory(
                at: directory, includingPropertiesForKeys: Array(keys)) else { return false }
            for child in children {
                let path = prefix + child.lastPathComponent
                guard let info = try? child.resourceValues(forKeys: keys), info.isSymbolicLink == false else { return false }
                if info.isDirectory == true {
                    guard paths.contains(where: { $0.hasPrefix(path + "/") }),
                          check(child, prefix: path + "/") else { return false }
                } else {
                    guard info.isRegularFile == true, info.linkCount == 1, paths.remove(path) != nil else { return false }
                }
            }
            return true
        }
        return check(folder, prefix: "") && paths.isEmpty
    }

    private func measure(_ runner: any ProcessRunning) async throws -> ToolValue {
        let binary = "/Applications/FerroDisk.app/Contents/Resources/ferrodisk-mcp"
        guard runner.resolveExecutable(binary) == binary else { return ["status": "unavailable"] }
        let initialize: ToolValue = [
            "jsonrpc": "2.0", "id": 1, "method": "initialize",
            "params": ["protocolVersion": "2024-11-05", "capabilities": .object([:]),
                       "clientInfo": ["name": "ferro-designer", "version": "1"]]
        ]
        func request(_ messages: [ToolValue]) async throws -> [ToolValue] {
            try Task.checkCancellation()
            let input = messages.map(\.jsonString).joined(separator: "\n") + "\n"
            let result = await runner.run(
                executable: binary, args: [], environment: ["HOME": "/var/empty", "CFFIXED_USER_HOME": "/var/empty"],
                stdinData: Data(input.utf8), cwd: folder, timeoutSeconds: 10)
            try Task.checkCancellation()
            guard result.exitCode == 0, !result.timedOut else { return [] }
            return result.stdout.split(separator: "\n").map { ToolValue(json: String($0)) ?? .null }
        }
        func supported(_ reply: ToolValue?) -> Bool {
            reply?["id"] == 1 && reply?["result"]?["serverInfo"]?["name"] == "ferrodisk-mcp"
                && reply?["result"]?["serverInfo"]?["version"] == "0.4.0"
        }
        guard try await supported(request([initialize]).first) else { return ["status": "unsupported"] }
        guard isExactStage() else { return ["status": "skipped"] }
        let replies = try await request([
            initialize, ["jsonrpc": "2.0", "method": "notifications/initialized"],
            ["jsonrpc": "2.0", "id": 2, "method": "tools/call", "params": [
                "name": "ferro_drill_directory", "arguments": ["path": .string(folder.path), "max_entries": 4]]],
            ["jsonrpc": "2.0", "id": 3, "method": "tools/call", "params": [
                "name": "ferro_find_duplicates", "arguments": ["path": .string(folder.path), "min_kb": 1, "limit": 100, "max_seconds": 2]]]
        ])
        func payload(_ reply: ToolValue, id: Int) -> ToolValue? {
            guard reply["id"] == .int(id), reply["result"]?["isError"] != true,
                  let text = reply["result"]?["content"]?.arrayValue?.first?["text"]?.textValue,
                  let value = ToolValue(json: text), value["read_only"] == true, value["partial"] == false,
                  value["source"] == "live_scan", value["root_path"] == .string(folder.path) else { return nil }
            return value
        }
        guard replies.count == 3, supported(replies.first),
              let sizes = payload(replies[1], id: 2), sizes["skipped_count"] == 0,
              let bytes = try? sizes["total_bytes"]?.decode(Int.self), bytes >= 0,
              let duplicates = payload(replies[2], id: 3), duplicates["min_kb"] == 1,
              let clusters = duplicates["clusters"]?.arrayValue, duplicates["cluster_count"] == .int(clusters.count),
              isExactStage() else { return ["status": "incomplete"] }
        return [
            "status": "complete", "version": "0.4.0", "stage_bytes": .int(bytes),
            "duplicate_groups": .int(clusters.count), "minimum_duplicate_bytes": 1024
        ]
    }
}

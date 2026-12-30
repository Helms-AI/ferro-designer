import Foundation

// Read-only reader for ~/.config/harness-detection/ registry.
// Strict security boundary: NEVER reads API keys, auth tokens, .env files, or MCP env maps.
public enum HarnessDetectorClient {
    public static func defaultProviderGroups() -> [DetectedProviderGroup] {
        sortAndOrder([
            DetectedProviderGroup(
                provider: "OpenAI",
                harnessName: "Codex",
                authSummary: "Current CLI login",
                models: [
                    DetectedModel(id: "gpt-6.3-astra", label: "GPT-6.3 Astra", tag: "Latest", harnessId: "codex"),
                    DetectedModel(id: "gpt-6.2-astra", label: "GPT-6.2 Astra", tag: "", harnessId: "codex"),
                    DetectedModel(id: "gpt-6.2-sol", label: "GPT-6.2 Sol", tag: "", harnessId: "codex"),
                    DetectedModel(id: "gpt-6.1-terra", label: "GPT-6.1 Terra", tag: "", harnessId: "codex")
                ]
            ),
            DetectedProviderGroup(
                provider: "Local (Ollama)",
                harnessName: "Ollama",
                authSummary: "Local offline",
                models: [
                    DetectedModel(id: "qwen3.8:27b-mlx", label: "qwen3.8:27b-mlx", tag: "Latest", harnessId: "ollama"),
                    DetectedModel(id: "qwen3.8-fast:latest", label: "qwen3.8-fast:latest", tag: "Fast", harnessId: "ollama"),
                    DetectedModel(id: "qwen2.5:7b", label: "qwen2.5:7b", tag: "", harnessId: "ollama")
                ]
            ),
            DetectedProviderGroup(
                provider: "Anthropic",
                harnessName: "Claude Code",
                authSummary: "Current CLI login",
                models: [
                    DetectedModel(id: "claude-opus", label: "Claude Opus", tag: "Latest", harnessId: "claude"),
                    DetectedModel(id: "claude-fable", label: "Claude Fable", tag: "", harnessId: "claude"),
                    DetectedModel(id: "claude-sonnet", label: "Claude Sonnet", tag: "", harnessId: "claude"),
                    DetectedModel(id: "claude-haiku", label: "Claude Haiku", tag: "Fast", harnessId: "claude")
                ]
            ),
            DetectedProviderGroup(
                provider: "Google",
                harnessName: "Gemini / Nano Banana",
                authSummary: "Antigravity / Gemini CLI",
                models: [
                    DetectedModel(id: "gemini-pro-latest", label: "Gemini Pro", tag: "Latest", harnessId: "gemini-cli"),
                    DetectedModel(id: "nano-banana-pbr", label: "Nano Banana 2D/PBR", tag: "Art", harnessId: "antigravity")
                ]
            )
        ])
    }

    public static func sortAndOrder(_ groups: [DetectedProviderGroup]) -> [DetectedProviderGroup] {
        groups
            .sorted { $0.provider.localizedCaseInsensitiveCompare($1.provider) == .orderedAscending }
            .map { group in
                let sortedModels = group.models.sorted { a, b in
                    let va = extractVersionKey(a.label)
                    let vb = extractVersionKey(b.label)
                    if va != vb { return va > vb }
                    if a.tag == "Latest" && b.tag != "Latest" { return true }
                    if b.tag == "Latest" && a.tag != "Latest" { return false }
                    return a.label.localizedCaseInsensitiveCompare(b.label) == .orderedAscending
                }
                return DetectedProviderGroup(
                    provider: group.provider,
                    harnessName: group.harnessName,
                    authSummary: group.authSummary,
                    models: sortedModels
                )
            }
    }

    public static func detectInstalledHarnessIDs(registryURL: URL? = nil) -> [String] {
        let url = registryURL ?? URL(fileURLWithPath: NSHomeDirectory())
            .appendingPathComponent(".config/harness-detection/registry.json")
        guard let data = try? Data(contentsOf: url),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let harnesses = json["harnesses"] as? [[String: Any]] else {
            return []
        }
        return harnesses.compactMap { entry in
            guard (entry["detected"] as? Bool) == true,
                  let id = entry["id"] as? String else { return nil }
            return id
        }.sorted()
    }

    private static func extractVersionKey(_ label: String) -> Double {
        let pattern = #"(\d+(?:\.\d+)?)"#
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: label, range: NSRange(label.startIndex..<label.endIndex, in: label)),
              let range = Range(match.range(at: 1), in: label),
              let num = Double(label[range]) else {
            return -1.0
        }
        return num
    }
}

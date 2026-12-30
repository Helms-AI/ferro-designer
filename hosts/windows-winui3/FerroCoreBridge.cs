using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.IO.Pipes;
using System.Linq;
using System.Net.Http;
using System.Text.Json;
using System.Threading.Tasks;

namespace FerroDesigner.WinUI;

public sealed record DetectedModelEntry(string Provider, string ModelId, string Label);

public sealed class FerroCoreBridge
{
    private Process? _process;
    private StreamWriter? _stdin;
    private StreamReader? _stdout;
    private static readonly HttpClient Http = new() { Timeout = TimeSpan.FromSeconds(2) };
    public string PipeName { get; } = "ferro-designer-ipc";

    public static string? LocateCoreExecutable()
    {
        var env = Environment.GetEnvironmentVariable("FERRO_DESIGNER_CORE_BIN");
        if (!string.IsNullOrEmpty(env) && File.Exists(env)) return env;
        var local = Path.Combine(AppContext.BaseDirectory, "ferro-designer-core.exe");
        return File.Exists(local) ? local : null;
    }

    public async Task<string?> StartStdioAsync()
    {
        var exe = LocateCoreExecutable();
        if (exe is null) return null;

        var dataDir = Environment.GetEnvironmentVariable("FERRO_DESIGNER_DATA_DIR");
        var args = string.IsNullOrEmpty(dataDir) ? "--stdio" : $"--stdio --data-dir \"{dataDir}\"";

        _process = new Process
        {
            StartInfo = new ProcessStartInfo
            {
                FileName = exe,
                Arguments = args,
                RedirectStandardInput = true,
                RedirectStandardOutput = true,
                RedirectStandardError = true,
                UseShellExecute = false,
                CreateNoWindow = true
            }
        };
        // Drain stderr asynchronously to prevent 64 KiB pipe deadlocks.
        _process.ErrorDataReceived += (_, _) => { };
        _process.Start();
        _process.BeginErrorReadLine();
        _stdin = _process.StandardInput;
        _stdout = _process.StandardOutput;
        return await _stdout.ReadLineAsync();
    }

    public async Task<string?> SendCommandAsync(Dictionary<string, string> payload)
    {
        if (_stdin is null || _stdout is null) return null;
        var json = JsonSerializer.Serialize(payload);
        await _stdin.WriteLineAsync(json);
        await _stdin.FlushAsync();
        return await _stdout.ReadLineAsync();
    }

    public static async Task<IReadOnlyList<DetectedModelEntry>> DiscoverLiveModelsAsync()
    {
        var results = new List<DetectedModelEntry>();
        var home = Environment.GetFolderPath(Environment.SpecialFolder.UserProfile);
        var modelsDir = Path.Combine(home, ".config", "harness-detection", "models-v1");
        if (Directory.Exists(modelsDir))
        {
            var latest = new Dictionary<string, (double Ts, List<DetectedModelEntry> Models)>();
            foreach (var file in Directory.EnumerateFiles(modelsDir, "*.json"))
            {
                try
                {
                    using var doc = JsonDocument.Parse(File.ReadAllText(file));
                    var root = doc.RootElement;
                    if (!root.TryGetProperty("result", out var res)) continue;
                    if (!res.TryGetProperty("status", out var st) || st.GetString() != "reported") continue;
                    if (!res.TryGetProperty("source", out var srcProp)) continue;
                    var source = srcProp.GetString() ?? "";
                    var provider = source.StartsWith("claude") ? "Anthropic"
                        : source.StartsWith("codex") ? "OpenAI"
                        : source.StartsWith("gemini") ? "Google"
                        : source.StartsWith("ollama") ? "Local (Ollama)"
                        : null;
                    if (provider is null) continue;
                    var ts = root.TryGetProperty("timestamp", out var tsProp) && tsProp.TryGetDouble(out var d) ? d : 0;
                    if (latest.TryGetValue(source, out var prev) && prev.Ts >= ts) continue;
                    var list = new List<DetectedModelEntry>();
                    if (res.TryGetProperty("models", out var models) && models.ValueKind == JsonValueKind.Array)
                    {
                        foreach (var m in models.EnumerateArray())
                        {
                            var id = m.TryGetProperty("id", out var idProp) ? idProp.GetString() : null;
                            if (string.IsNullOrEmpty(id)) continue;
                            var resolved = m.TryGetProperty("resolvedId", out var rProp) ? rProp.GetString() : null;
                            var eff = (id == "default" && !string.IsNullOrEmpty(resolved)) ? resolved : id;
                            list.Add(new DetectedModelEntry(provider, eff, $"{provider} · {eff}"));
                        }
                    }
                    latest[source] = (ts, list);
                }
                catch { /* Skip unreadable snapshot files */ }
            }
            foreach (var entry in latest.Values) results.AddRange(entry.Models);
        }

        // Probe live local Ollama /api/tags (2s timeout).
        try
        {
            var host = Environment.GetEnvironmentVariable("OLLAMA_HOST") ?? "http://127.0.0.1:11434";
            if (!host.StartsWith("http://") && !host.StartsWith("https://")) host = "http://" + host;
            var json = await Http.GetStringAsync($"{host.TrimEnd('/')}/api/tags");
            using var doc = JsonDocument.Parse(json);
            if (doc.RootElement.TryGetProperty("models", out var models) && models.ValueKind == JsonValueKind.Array)
            {
                foreach (var m in models.EnumerateArray())
                {
                    var name = m.TryGetProperty("name", out var nProp) ? nProp.GetString() : null;
                    if (!string.IsNullOrEmpty(name))
                    {
                        results.Add(new DetectedModelEntry("Local (Ollama)", name, $"Local (Ollama) · {name}"));
                    }
                }
            }
        }
        catch { /* Ollama not running locally */ }

        return results
            .GroupBy(m => $"{m.Provider}|{m.ModelId}")
            .Select(g => g.First())
            .OrderBy(m => m.Provider, StringComparer.OrdinalIgnoreCase)
            .ThenByDescending(m => m.ModelId, StringComparer.OrdinalIgnoreCase)
            .ToList();
    }

    public NamedPipeServerStream CreateIpcPipe()
    {
        return new NamedPipeServerStream(PipeName, PipeDirection.InOut, 1, PipeTransmissionMode.Message, PipeOptions.Asynchronous);
    }
}

using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.IO.Pipes;
using System.Text.Json;
using System.Threading.Tasks;

namespace FerroDesigner.WinUI;

public sealed class FerroCoreBridge
{
    private Process? _process;
    private StreamWriter? _stdin;
    private StreamReader? _stdout;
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

        _process = new Process
        {
            StartInfo = new ProcessStartInfo
            {
                FileName = exe,
                Arguments = "--stdio",
                RedirectStandardInput = true,
                RedirectStandardOutput = true,
                RedirectStandardError = true,
                UseShellExecute = false,
                CreateNoWindow = true
            }
        };
        _process.Start();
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

    public NamedPipeServerStream CreateIpcPipe()
    {
        return new NamedPipeServerStream(PipeName, PipeDirection.InOut, 1, PipeTransmissionMode.Message, PipeOptions.Asynchronous);
    }
}

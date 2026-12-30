# Ferro Designer — Windows WinUI 3 Host (`windows-winui3`)

Native Windows App SDK / WinUI 3 parity host pairing with the cross-compiled `ferro-designer-core.exe` (`x86_64-pc-windows-msvc`).

- **Shell:** WinUI 3 chrome (`MainWindow.xaml`) with single top navigation bar, sandboxed `WebView2` prototype & Three.js/WebGPU 3D stage, and persistent global bottom AI assistant dock.
- **IPC:** `stdio_ndjson` core bridge + Named Pipe (`ferro-designer-ipc`) for CLI/MCP.
- **Secrets:** Windows Credential Manager via RFC 7636 PKCE (`S256`).
- **Storage:** 8 Windows backends (macOS-only `icloud` omitted) with dead-letter retry queue.

Build on Windows 10/11 with .NET 8 SDK:
```powershell
dotnet build hosts/windows-winui3/FerroDesigner.csproj -c Release -r win-x64
```

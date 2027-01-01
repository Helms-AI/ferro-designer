# Ferro Designer — Windows WinUI 3 Shell (`windows-winui3`)

**Not an app yet.** This folder holds the start of a Windows host. The macOS app in `hosts/macos-swiftui` is the only Ferro Designer you can use. No part of this folder is built or tested in CI.

## What is here

| File | Content |
| :--- | :--- |
| `MainWindow.xaml`, `MainWindow.xaml.cs` | A WinUI 3 window with four navigation buttons, an empty `WebView2` and a prompt row. A navigation button tells the core which screen is chosen. No screen is drawn |
| `FerroCoreBridge.cs` | Starts `ferro-designer-core.exe` and exchanges JSON lines with it. Can open a named pipe, `ferro-designer-ipc`; nothing connects to it |
| `StorageAndConnectorsClient.cs` | A list of storage names and a saved retry list |
| `FerroDesigner.csproj` | The project file |

## Not built

- The screens: Projects, Design System, App Designer, Asset Forge and Settings.
- The Assistant. The prompt row sends the prompt to no model.
- A page in the `WebView2`.
- Sign-in, and a secret store through Windows Credential Manager.
- Storage sync. The storage names have no code behind them.
- `ferro-designer-core.exe` itself. No Windows build of the core is made.

## Build

On Windows 10 or 11 with the .NET 8 SDK:

```powershell
dotnet build hosts/windows-winui3/FerroDesigner.csproj -c Release -r win-x64
```

This build has not been checked for this document.

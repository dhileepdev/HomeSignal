# HomeSignal for Windows

This is the native Windows client. It independently probes the network connected to this PC and stores its measurements locally. It does not connect to the Mac app or router administration. The clients share the version 1 record contract in [`../docs/DATA-CONTRACT.md`](../docs/DATA-CONTRACT.md); cross-device sync is later and opt-in.

Brand artwork is sourced from [`../Brand`](../Brand); the Windows project includes the square mark and multi-resolution `.ico` used by its app window.

## Requirements

- Windows 10 version 1809 or later; Windows 11 is recommended.
- .NET 10 SDK and Visual Studio 2026 with the WinUI application development workload, or the Windows App Development CLI 0.6+.
- Windows App SDK 2.7.2 and Microsoft.Data.Sqlite 10.0.16 are pinned in the project.

Microsoft's current setup guide uses these WinGet installs for the CLI path:

```powershell
winget install --id Microsoft.DotNet.SDK.10 --exact --source winget
winget install --id Microsoft.WinAppCli --exact --source winget
```

Enable Developer Mode and install the WinUI application development workload in Visual Studio. Then open `HomeSignal.Windows.csproj` in Visual Studio, restore packages, and run the unpackaged app. From PowerShell, build with:

```powershell
dotnet restore .\HomeSignal.Windows.csproj
dotnet build .\HomeSignal.Windows.csproj -c Debug
```

This source project was created on macOS, where the .NET and WinUI build tools are not installed; run the Windows build on a Windows development machine before distributing it.

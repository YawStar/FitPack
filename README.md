# YawStar FitPack

Select the combination of files whose total size comes as close as
possible to your Total Size limit **without going over it**, then
Copy, Cut, or Delete.

Example: `D:\Movies` has many `.mp4` / `.mkv` files and only
4.96 GB can be moved. FitPack finds the best-fitting combination
automatically.

## Avalonia app (Windows / Linux / macOS)

Requirements: .NET 10 SDK.

```powershell
dotnet run --project src/FitPack.App
```

Publish a self-contained build:

```powershell
# Windows
dotnet publish src/FitPack.App -c Release -r win-x64 --self-contained true

# Linux
dotnet publish src/FitPack.App -c Release -r linux-x64 --self-contained true
```

Run the core tests:

```powershell
dotnet run --project tests/FitPack.Core.Tests -c Release
```

## PowerShell scripts

The original PowerShell versions are in `scripts/`:

- `YawStar-FitPack-GUI.ps1` - Windows GUI (WinForms)
- `YawStar-FitPack-GUI.bat` - double-click launcher
- `YawStar-FitPack.ps1` - interactive menu (Windows / Linux)

## Features

- Source / Destination with Browse and drag-drop
- Total Size number + MB / GB / TB dropdown
- Extensions presets (All / Movies / Music / Images / Custom)
- Exclude patterns (`sample`, `*.srt`, `Old`, `Action\Old`)
- Include SubFolders toggle
- Best-combination Preview with Total / Remaining / Fill %
- Copy / Cut / Delete with progress and Cancel
- Light / Dark Mode, About dialog

Programmer: YawHackka · Organization: YawStar ·
Version: 1.0.2.6 · Released: 2.Jan.2027

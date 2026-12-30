<div align="center">

<img src="src/FitPack.App/Assets/app-icon.png" width="140" alt="YawStar FitPack icon" />

# YawStar FitPack

**Select files that fit your Total Size — without going over.**

[![Platform](https://img.shields.io/badge/Platform-Windows%20%7C%20Linux%20%7C%20macOS-blue)](#)
[![.NET](https://img.shields.io/badge/.NET-10-512BD4)](#)
[![Avalonia](https://img.shields.io/badge/UI-Avalonia-8B5CF6)](#)
[![Version](https://img.shields.io/badge/Version-1.0.2.6-green)](#)
[![Status](https://img.shields.io/badge/Status-In%20Development-orange)](#)

</div>

---

## About

YawStar FitPack finds the combination of files whose total size comes
as close as possible to your **Total Size** limit **without exceeding
it**, then lets you Copy, Cut, or Delete that combination in one go.

Example: `D:\Movies` has many `.mp4` / `.mkv` files — some 1 GB,
some 1.8 GB — but only **4.96 GB** can be moved to your USB drive.
Picking the best combination by hand is slow. FitPack calculates it
for you in seconds.

## Key Features

- **Best-combination solver** — subset-sum calculation that fills
  your Total Size as close to 100% as possible, never over the limit.
  Works even with tens of thousands of candidate files.
- **Source / Destination** — Browse buttons and drag-drop support.
- **Total Size** — number box plus MB / GB / TB dropdown
  (example: `500 MB`, `1.8 GB`, `4.96 GB`, `1 TB`).
- **Extensions filter** — All files, Movies, Music, Images presets,
  or your own custom extensions (`mp4,mkv`).
- **Exclude patterns** — skip files or folders by name or wildcard:
  `sample`, `trailer`, `*.srt`, `Old`, `Action\Old`.
- **Include SubFolders** — scan the whole folder tree or only the
  top folder.
- **Preview first** — see the selected files with Total, Remaining,
  and Fill % before anything is touched.
- **Copy / Cut / Delete** — with progress bar and Cancel.
  On Windows, progress also shows on the taskbar button
  (green running, yellow cancelled, red on failures).
  Duplicate names in the destination are renamed (`_1`, `_2`, ...)
  instead of being overwritten.
- **Light / Dark Mode** — remembered between runs.
- **Log system** — timestamped log of Preview and Copy/Cut/Delete
  results and failures, viewable from the scroll-text icon at the
  bottom-right, with Clear Log.
- **Cross-platform** — one Avalonia codebase for Windows, Linux,
  and macOS.

## How to Use

1. Choose a **Source Path** (Browse or drag-drop a folder).
2. Set **Total Size** — for example `4.96` + `GB`.
3. Optionally set **Extensions**, **Exclude**, and
   **Include SubFolders**.
4. Press **START Preview** and check the selected files and Fill %.
5. Choose a **Destination Path**, then **Copy** or **Cut** —
   or press **Delete** to remove the selected files permanently.

> **Note:** Delete is permanent. It does not use the Recycle Bin /
> Trash, so check the Preview list before confirming.

## Log Files

Logs are saved per day in the app data folder:

- Windows: `%AppData%\YawStar\YawStar FitPack\logs\fitpack-YYYY-MM-DD.log`
- Linux / macOS: `~/.config/YawStar/YawStar FitPack/logs/`

Open the Log window with the scroll-text icon at the bottom-right
of the main window. **Clear Log** clears the view and deletes the
saved log files.

## PowerShell Editions

The original PowerShell versions are kept in [`scripts/`](scripts/):

| File | Description |
| --- | --- |
| `YawStar-FitPack-GUI.ps1` | Windows GUI (WinForms) |
| `YawStar-FitPack-GUI.bat` | Double-click launcher for the GUI |
| `YawStar-FitPack.ps1` | Interactive menu version (Windows / Linux) |

Run the GUI without the `.bat` launcher:

```powershell
powershell -STA -ExecutionPolicy Bypass -File .\YawStar-FitPack-GUI.ps1
```

## Build from Source

Requirements: **.NET 10 SDK**. No Visual Studio needed.

```powershell
# Run the app
dotnet run --project src/FitPack.App

# Run the core tests
dotnet run --project tests/FitPack.Core.Tests -c Release
```

Publish a self-contained build:

```powershell
# Windows
dotnet publish src/FitPack.App -c Release -r win-x64 --self-contained true

# Linux
dotnet publish src/FitPack.App -c Release -r linux-x64 --self-contained true

# macOS (Apple Silicon)
dotnet publish src/FitPack.App -c Release -r osx-arm64 --self-contained true
```

GitHub Actions also builds Windows and Linux artifacts on every push
(see [`.github/workflows/build.yml`](.github/workflows/build.yml)).

## Project Structure

```text
FitPack/
├── src/
│   ├── FitPack.Core/        # Solver, scanner, filters, file operations
│   └── FitPack.App/         # Avalonia UI (MVVM)
│       ├── Assets/          # App icon (.ico / .png)
│       ├── Services/        # Settings, log system
│       ├── ViewModels/
│       └── Views/           # Main, About, Dialog, Log windows
├── tests/
│   └── FitPack.Core.Tests/  # Core logic tests
├── scripts/                 # PowerShell GUI + menu editions
├── PATCH_HISTORY.md         # Change history (newest first)
└── README.md
```

## Tech Stack

- **Language:** C#
- **Runtime:** .NET 10
- **UI:** Avalonia 11.3 (Fluent theme), CommunityToolkit.Mvvm
- **Icons:** [Lucide](https://lucide.dev) icon paths

## Contributing

Issues and pull requests are welcome. Please check
[`PATCH_HISTORY.md`](PATCH_HISTORY.md) for recent changes before
starting work, and add a newest-first entry there for your change.

## Support

If YawStar FitPack is useful to you, consider supporting the
developer:

- **Donate:** https://yawstardancebox.github.io/donate

## Credits

- **Programmer:** YawHackka
- **Organization:** YawStar
- **Version:** 1.0.2.6
- **Released:** 2.Jan.2027
- **GitHub:** https://github.com/YawStar/FitPack

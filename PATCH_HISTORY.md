# YawStar FitPack Patch History

## 2026-12-29 - Windows taskbar progress

- Copy/Cut/Delete now show progress on the Windows taskbar
  button (ITaskbarList3), matching the in-window progress bar:
  green while running, yellow (paused) when cancelled, red
  when some files failed, cleared on success.
- START Preview shows the indeterminate taskbar animation
  while scanning/calculating.
- No-op on Linux/macOS.

## 2026-12-24 - Destination after Preview

- Fixed the Preview selection being cleared when the Destination
  Path was chosen or typed after running START Preview. The normal
  flow (Preview first, then choose Destination, then Copy/Cut) now
  keeps the selected files.
- The selection is only cleared when the new Destination actually
  contains selected files (Destination inside Source), with a
  status message asking to run START Preview again.

## 2026-12-24 - README

- Rewrote `README.md` in YawStar style: centered app icon,
  Platform/.NET/Avalonia/Version/Status badges, About, Key
  Features, How to Use, Log Files, PowerShell Editions,
  Build from Source, Project Structure, Tech Stack,
  Contributing, Support (Donate), and Credits.

## 2026-12-24 - Log icon

- Replaced the bottom-right Log button icon from Lucide
  `scroll` to Lucide `scroll-text` (scroll with text lines).

## 2026-12-24 - Delete button colors

- Delete button text now uses the normal button text color
  (white in Dark Mode, black in Light Mode) instead of red.
- Only the trash icon stays red (`#E5484D`).

## 2026-12-24 - App icon

- Added the user-supplied app icon (`app-icon.ico` /
  `app-icon.png`, folder with caliper showing 4.96 GB) under
  `src/FitPack.App/Assets/`.
- The .ico is the application icon (exe / taskbar on Windows);
  the .png is the window icon for the main, About, dialog, and
  Log windows, and is shown in the About header.

## 2026-12-24 - Log system

- Added a log system. App start, Preview start/result,
  Copy/Cut/Delete start/result and per-file failures,
  cancellations, errors, and theme changes are logged with
  timestamps.
- Logs are saved per day under the app data folder:
  `YawStar/YawStar FitPack/logs/fitpack-YYYY-MM-DD.log`
  (on Windows: `%AppData%\YawStar\YawStar FitPack\logs\`).
- The Lucide scroll icon button at the bottom-right opens the
  Log window, which auto-scrolls to the newest entry and shows
  the current log file path.
- Clear Log in the Log window clears the view and deletes the
  saved log files, then starts a fresh log.

## 2026-12-24 - Button icons and large-scan fill fix

- Copy, Cut, Delete, and Cancel buttons now show their Lucide
  icons (copy, scissors, trash, circle-x) next to the text.
  Icon color follows the button text color in Light/Dark Mode
  and when disabled; Delete stays red.
- Fixed Preview under-filling with very large candidate counts
  (user screenshot: 53275 candidates filled only 49.56%).
  The solver now uses a bitset DP with checkpoints for large
  counts instead of coarsening the rounding unit, so the fill
  stays close to 100% (test: 20000 files fill 99.75%).

## 2026-12-24 - About link underline

- About GitHub/Donate links keep the dark blue color (`#0969DA`)
  in both Light and Dark Mode.
- Hovering a link now underlines its text (and the pointer is a
  hand); moving the pointer away removes the underline.

## 2026-12-24 - About link color

- About GitHub/Donate links now use a darker blue in Light Mode
  (`#0969DA`) so they are easy to see, and a lighter blue in
  Dark Mode (`#58A6FF`). Hover keeps the link color with the
  underline and hand pointer.

## 2026-12-24 - Startup position and Dark Mode color

- The main window now opens centered on the screen
  (`WindowStartupLocation="CenterScreen"`).
- Dark Mode background changed from pure black to the softer
  dark blue-black `#0A0A0D` from the user's reference image,
  with matching surface (`#15181F`) and input (`#11141A`)
  colors. Light Mode background is `#F0F2F5`.

## 2026-12-24 - About link fix

- About dialog: "Donate:" is now a normal bold label like "GitHub:",
  only the URL itself is shown as a link.
- GitHub and Donate links show an underline on hover and the
  pointer changes to a hand cursor.

## 2026-12-24 - Avalonia icon fix

- Fixed the distorted About info icon: redrawn exactly like the
  Lucide info SVG (circle r=10, i stem and dot) in a 24x24 canvas.
  The sun icon circle was fixed the same way, and the moon icon
  uses the same canvas.
- Header icon buttons (Light/Dark, About) now show a round hover
  and pressed background instead of a square one.
- Confirmed by the user on Windows: the Avalonia app runs and
  scans (C:\, 11353 files found), and the icon/hover fix works.

## 2026-12-24 - Avalonia prototype

- Started the C# + Avalonia cross-platform app (Windows / Linux /
  macOS) next to the PowerShell scripts.
- `src/FitPack.Core`: subset-sum solver, file scanner,
  Extensions/Exclude filters, Copy/Cut/Delete with progress and
  Cancel, duplicate rename with `_1`.
- `src/FitPack.App`: Avalonia MVVM UI matching the PowerShell GUI -
  Source/Destination Browse + drag-drop, Total Size number +
  MB/GB/TB dropdown, Extensions presets/custom, Exclude,
  Include SubFolders, Preview list with Total/Remaining/Fill %,
  Copy/Cut/Delete, Light/Dark Mode with Lucide moon/sun icons,
  About dialog (Version 1.0.2.6).
- `tests/FitPack.Core.Tests`: core tests (size parse, exclude,
  subset-sum, scan, copy) - all passing.
- GitHub Actions workflow builds Windows and Linux.
- PowerShell scripts moved to `scripts/`.

## 2026-12-24 - PowerShell GUI 1.0.2.6

- Row labels (Source/Destination/Total Size/Extensions/Exclude)
  aligned level with their input boxes.
- Total Size changed to a number box plus MB/GB/TB dropdown
  (default 4.96 GB, digits and decimal point only).
- Version set to 1.0.2.6.
- Running without the .bat launcher documented
  (`powershell -STA -ExecutionPolicy Bypass -File ...` and the
  `iex` form); an `iex` start in a non-STA shell now prints the
  correct command instead of failing.

## 2026-12-24 - PowerShell GUI fixes

- Fixed Destination Browse throwing an error when the Destination
  box was empty; both Browse buttons now open the folder dialog
  directly when their box is empty.
- Replaced the "?" About button with the Lucide info icon.
- Redrew the moon icon from the exact Lucide SVG path after the
  first approximation did not match the reference.

## 2026-12-24 - PowerShell GUI layout

- Subtitle shortened to "Select files that fit your Total Size",
  content shifted left, window starts at its minimum size
  840x660 with the layout fitted to it.
- Version set to 1.0.2.3.
- Dark Mode and Preview confirmed on Windows
  (3 files, 4.951 GB of 4.960 GB, 99.82% fill).

## 2026-12-24 - PowerShell GUI theme and About

- Added Light Mode / Dark Mode toggle with Lucide moon/sun icons;
  the choice is saved to
  `%AppData%\YawStar\YawStar FitPack\theme.txt`.
- Added About dialog: App name YawStar FitPack,
  Programmer YawHackka, Organization YawStar, Version 1.0.2.1,
  Released 2.Jan.2027, GitHub and Donate links.

## 2026-12-24 - Exclude option

- Added comma-separated Exclude patterns to both the GUI and the
  menu script (menu option 6; Preview renumbered to 7, START
  to 8). Plain words match file/folder names, wildcards such as
  `*.srt` work, and path patterns such as `Action\Old` work.

## 2026-12-24 - PowerShell GUI first version

- Windows WinForms GUI (`YawStar-FitPack-GUI.ps1`) plus
  double-click launcher (`YawStar-FitPack-GUI.bat`):
  Source/Destination Browse + drag-drop, Total Size,
  Extensions presets/custom, Include SubFolders, Preview list,
  Copy/Cut/Delete with progress and Cancel.

## 2026-12-24 - PowerShell menu script

- Interactive menu script (`YawStar-FitPack.ps1`): Source,
  Destination, Total Size (MB/GB/TB only), Extensions,
  Include SubFolders, START Preview, START with
  Copy/Cut/Delete. Works on Windows and Linux PowerShell.
- The tool selects the combination of files whose total comes
  closest to the Total Size limit without going over it
  (example: movies under `D:\Movies`, 4.96 GB limit).

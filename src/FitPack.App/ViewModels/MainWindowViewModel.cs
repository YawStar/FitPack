using System.Collections.ObjectModel;
using Avalonia;
using Avalonia.Styling;
using CommunityToolkit.Mvvm.ComponentModel;
using CommunityToolkit.Mvvm.Input;
using YawStar.FitPack.App.Services;
using YawStar.FitPack.Core;

namespace YawStar.FitPack.App.ViewModels;

public sealed record FileRow(int Index, string SizeText, string Name, string Folder, string FullPath);

public partial class MainWindowViewModel : ObservableObject
{
    private readonly SettingsService _settings;
    private SelectionResult? _selection;
    private CancellationTokenSource? _cts;

    public Func<string, string, Task>? ShowMessageAsync { get; set; }
    public Func<string, string, Task<bool>>? ConfirmAsync { get; set; }
    public Func<Task>? ShowAboutAsync { get; set; }
    public Func<Task>? ShowLogAsync { get; set; }
    public Action<TaskbarProgressState, double>? SetTaskbarProgress { get; set; }

    private void Taskbar(TaskbarProgressState state, double percent = 0) =>
        SetTaskbarProgress?.Invoke(state, percent);

    public MainWindowViewModel(SettingsService settings)
    {
        _settings = settings;
        AppLog.Info("YawStar FitPack started.");
        IsDarkTheme = Application.Current?.RequestedThemeVariant == ThemeVariant.Dark;
    }

    public string[] ExtensionPresets { get; } =
    [
        "All files",
        "Movies (.mp4,.mkv,.avi,.mov,.wmv,.webm)",
        "Music (.mp3,.flac,.wav,.m4a,.ogg)",
        "Images (.jpg,.jpeg,.png,.gif,.webp,.bmp)",
        "Custom extensions"
    ];

    public string[] Units { get; } = ["MB", "GB", "TB"];

    [ObservableProperty] private string _sourcePath = OperatingSystem.IsWindows() ? @"D:\Movies" : "";
    [ObservableProperty] private string _destinationPath = "";
    [ObservableProperty] private string _totalSizeNumber = "4.96";
    [ObservableProperty] private string _selectedUnit = "GB";
    [ObservableProperty] private int _selectedPresetIndex;
    [ObservableProperty] private string _customExtensions = "";
    [ObservableProperty] private string _excludeText = "";
    [ObservableProperty] private bool _includeSubFolders = true;
    [ObservableProperty] private bool _isBusy;
    [ObservableProperty] private bool _isDarkTheme;
    [ObservableProperty] private double _progressValue;
    [ObservableProperty] private string _summaryText = "No preview yet. Choose Source and Total Size, then START Preview.";
    [ObservableProperty] private string _statusText = "Ready.";
    [ObservableProperty] private FileRow? _selectedRow;

    public ObservableCollection<FileRow> Rows { get; } = [];

    public bool IsCustomExtensions => SelectedPresetIndex == 4;
    public bool CanAct => !IsBusy && _selection is { Files.Count: > 0 };
    public bool CanCancel => IsBusy;

    partial void OnSourcePathChanged(string value) => ClearSelection();

    // Choosing the Destination after Preview must not wipe the selection:
    // the normal flow is Preview first, then pick where to Copy/Cut to.
    // Only clear when the new Destination actually contains selected
    // files (Destination inside Source), since those files would have
    // been excluded from the scan had the Destination been set earlier.
    partial void OnDestinationPathChanged(string value)
    {
        if (IsBusy || _selection is null || _selection.Files.Count == 0)
            return;
        string destination = value.Trim();
        if (string.IsNullOrWhiteSpace(destination))
            return;
        bool containsSelected;
        try
        {
            containsSelected = _selection.Files.Any(
                file => IsSameOrInside(file.FullPath, destination));
        }
        catch
        {
            // Half-typed path; leave the selection alone.
            return;
        }
        if (!containsSelected)
            return;
        ClearSelection();
        StatusText = "Destination contains selected files. Run START Preview again.";
        AppLog.Warn(
            "Preview cleared: Destination contains selected files.");
    }
    partial void OnTotalSizeNumberChanged(string value) => ClearSelection();
    partial void OnSelectedUnitChanged(string value) => ClearSelection();
    partial void OnCustomExtensionsChanged(string value) => ClearSelection();
    partial void OnExcludeTextChanged(string value) => ClearSelection();
    partial void OnIncludeSubFoldersChanged(bool value) => ClearSelection();

    partial void OnSelectedPresetIndexChanged(int value)
    {
        OnPropertyChanged(nameof(IsCustomExtensions));
        ClearSelection();
    }

    partial void OnIsBusyChanged(bool value)
    {
        OnPropertyChanged(nameof(CanAct));
        OnPropertyChanged(nameof(CanCancel));
        PreviewCommand.NotifyCanExecuteChanged();
        CopyCommand.NotifyCanExecuteChanged();
        CutCommand.NotifyCanExecuteChanged();
        DeleteCommand.NotifyCanExecuteChanged();
        CancelCommand.NotifyCanExecuteChanged();
    }

    private void ClearSelection()
    {
        if (IsBusy) return;
        _selection = null;
        Rows.Clear();
        ProgressValue = 0;
        SummaryText = "No preview yet. Choose Source and Total Size, then START Preview.";
        OnPropertyChanged(nameof(CanAct));
        CopyCommand.NotifyCanExecuteChanged();
        CutCommand.NotifyCanExecuteChanged();
        DeleteCommand.NotifyCanExecuteChanged();
    }

    private IReadOnlyList<string> CurrentExtensions() => SelectedPresetIndex switch
    {
        1 => ExtensionFilter.Movies,
        2 => ExtensionFilter.Music,
        3 => ExtensionFilter.Images,
        4 => ExtensionFilter.Parse(CustomExtensions),
        _ => []
    };

    private async Task Message(string title, string text)
    {
        if (ShowMessageAsync is not null)
            await ShowMessageAsync(title, text);
        else
            StatusText = text;
    }

    [RelayCommand(CanExecute = nameof(CanPreview))]
    private async Task PreviewAsync()
    {
        string source = SourcePath.Trim();
        if (string.IsNullOrWhiteSpace(source) || !Directory.Exists(source))
        {
            AppLog.Warn($"Preview: Source Path does not exist: {source}");
            await Message("YawStar FitPack", "Source Path does not exist.");
            return;
        }

        long? capacity = SizeParser.CapacityFromParts(TotalSizeNumber, SelectedUnit);
        if (capacity is null)
        {
            await Message("YawStar FitPack",
                $"Invalid Total Size: {TotalSizeNumber.Trim()} {SelectedUnit}\n\n" +
                "Enter a number and choose MB, GB, or TB. Example: 4.96 GB");
            return;
        }

        IsBusy = true;
        _cts = new CancellationTokenSource();
        ProgressValue = 0;
        StatusText = "Scanning...";
        Taskbar(TaskbarProgressState.Indeterminate);
        AppLog.Info(
            $"Preview started. Source: {source} | Total Size: " +
            $"{TotalSizeNumber.Trim()} {SelectedUnit} | Extensions: " +
            $"{ExtensionPresets[SelectedPresetIndex]} | SubFolders: {IncludeSubFolders}" +
            (string.IsNullOrWhiteSpace(ExcludeText) ? "" : $" | Exclude: {ExcludeText.Trim()}"));
        try
        {
            var scanProgress = new Progress<int>(count =>
                StatusText = $"Scanning... {count} files found");
            var scan = await FileScanner.ScanAsync(
                source,
                string.IsNullOrWhiteSpace(DestinationPath) ? null : DestinationPath.Trim(),
                CurrentExtensions(),
                ExcludeMatcher.Parse(ExcludeText),
                IncludeSubFolders,
                scanProgress,
                _cts.Token);

            StatusText = $"Calculating best combination from {scan.Files.Count} files...";
            var selection = await Task.Run(
                () => SubsetSumSolver.Solve(scan.Files, capacity.Value, _cts.Token),
                _cts.Token);

            _selection = selection;
            Rows.Clear();
            int index = 1;
            foreach (var file in selection.Files)
            {
                Rows.Add(new FileRow(
                    index++,
                    SizeParser.FormatSize(file.Length),
                    file.Name,
                    file.Folder,
                    file.FullPath));
            }

            SummaryText =
                $"{selection.Files.Count} files  |  Total {SizeParser.FormatSize(selection.TotalBytes)} " +
                $"of {SizeParser.FormatSize(selection.CapacityBytes)}  |  " +
                $"Remaining {selection.RemainingBytes / (1024.0 * 1024):0.0} MB  |  " +
                $"Fill {selection.FillPercent:0.00}%";

            string extra = "";
            if (scan.ExcludedCount > 0) extra += $" {scan.ExcludedCount} excluded.";
            if (scan.UnreadableFolderCount > 0)
                extra += $" {scan.UnreadableFolderCount} folders could not be read.";

            AppLog.Info(
                $"Preview ready: {scan.Files.Count} candidate files, " +
                $"{selection.Files.Count} selected, total " +
                $"{SizeParser.FormatSize(selection.TotalBytes)} of " +
                $"{SizeParser.FormatSize(selection.CapacityBytes)}, " +
                $"fill {selection.FillPercent:0.00}%.{extra}");
            if (selection.Files.Count == 0)
            {
                StatusText = "No matching files found." + extra;
                await Message("YawStar FitPack",
                    $"No matching files found that fit within {TotalSizeNumber.Trim()} {SelectedUnit}.\n\n" +
                    "Check Extensions, Exclude, and Include SubFolders settings.");
            }
            else
            {
                StatusText = $"Preview ready: {scan.Files.Count} candidate files.{extra}";
            }
            ProgressValue = selection.FillPercent;
            Taskbar(TaskbarProgressState.NoProgress);
        }
        catch (OperationCanceledException)
        {
            StatusText = "Preview cancelled.";
            AppLog.Warn("Preview cancelled by user.");
            Taskbar(TaskbarProgressState.NoProgress);
            ClearSelection();
        }
        catch (Exception ex)
        {
            StatusText = "Preview failed.";
            AppLog.Error($"Preview failed: {ex.Message}");
            Taskbar(TaskbarProgressState.NoProgress);
            await Message("YawStar FitPack", ex.Message);
        }
        finally
        {
            IsBusy = false;
            _cts?.Dispose();
            _cts = null;
            OnPropertyChanged(nameof(CanAct));
            CopyCommand.NotifyCanExecuteChanged();
            CutCommand.NotifyCanExecuteChanged();
            DeleteCommand.NotifyCanExecuteChanged();
        }
    }

    private bool CanPreview() => !IsBusy;

    [RelayCommand(CanExecute = nameof(CanAct))]
    private Task CopyAsync() => ExecuteAsync(FileActionKind.Copy);

    [RelayCommand(CanExecute = nameof(CanAct))]
    private Task CutAsync() => ExecuteAsync(FileActionKind.Cut);

    [RelayCommand(CanExecute = nameof(CanAct))]
    private Task DeleteAsync() => ExecuteAsync(FileActionKind.Delete);

    [RelayCommand(CanExecute = nameof(CanCancel))]
    private void Cancel()
    {
        AppLog.Warn("Cancel requested.");
        _cts?.Cancel();
    }

    [RelayCommand]
    private void ToggleTheme()
    {
        IsDarkTheme = !IsDarkTheme;
        var theme = IsDarkTheme ? ThemeVariant.Dark : ThemeVariant.Light;
        if (Application.Current is not null)
            Application.Current.RequestedThemeVariant = theme;
        _settings.SaveTheme(theme);
        AppLog.Info($"Theme changed to {(IsDarkTheme ? "Dark" : "Light")} Mode.");
    }

    [RelayCommand]
    private async Task AboutAsync()
    {
        if (ShowAboutAsync is not null)
            await ShowAboutAsync();
    }

    [RelayCommand]
    private async Task LogAsync()
    {
        if (ShowLogAsync is not null)
            await ShowLogAsync();
    }

    private async Task ExecuteAsync(FileActionKind action)
    {
        if (_selection is null || _selection.Files.Count == 0) return;
        string destination = DestinationPath.Trim();
        string verb = action.ToString();

        if (action != FileActionKind.Delete)
        {
            if (string.IsNullOrWhiteSpace(destination))
            {
                await Message("YawStar FitPack", "Destination Path is required for Copy/Cut.");
                return;
            }
            if (PathsEqual(SourcePath.Trim(), destination))
            {
                await Message("YawStar FitPack", "Destination cannot be the same as Source.");
                return;
            }

            long? free = FileOperator.GetFreeSpace(destination);
            bool crossVolume = !string.Equals(
                Path.GetPathRoot(Path.GetFullPath(SourcePath.Trim())),
                Path.GetPathRoot(Path.GetFullPath(destination)),
                StringComparison.OrdinalIgnoreCase);
            if (free is not null && free.Value < _selection.TotalBytes &&
                (action == FileActionKind.Copy || crossVolume))
            {
                await Message("YawStar FitPack",
                    $"Not enough free space in Destination.\n\n" +
                    $"Needed: {SizeParser.FormatSize(_selection.TotalBytes)}\n" +
                    $"Free: {SizeParser.FormatSize(free.Value)}");
                return;
            }
        }

        string confirmText = action == FileActionKind.Delete
            ? $"Delete {_selection.Files.Count} files permanently?\n\n" +
              "This does not use the Recycle Bin / Trash."
            : $"{verb} {_selection.Files.Count} files " +
              $"({SizeParser.FormatSize(_selection.TotalBytes)}) to:\n{destination}";
        bool ok = ConfirmAsync is null || await ConfirmAsync("YawStar FitPack", confirmText);
        if (!ok)
        {
            AppLog.Info($"{verb} cancelled at confirmation.");
            return;
        }
        AppLog.Info(
            $"{verb} started: {_selection.Files.Count} files " +
            $"({SizeParser.FormatSize(_selection.TotalBytes)})" +
            (action == FileActionKind.Delete ? "." : $" to {destination}"));

        IsBusy = true;
        _cts = new CancellationTokenSource();
        ProgressValue = 0;
        Taskbar(TaskbarProgressState.Normal, 0);
        try
        {
            var progress = new Progress<OperationProgress>(p =>
            {
                ProgressValue = p.Percent;
                StatusText = $"{verb}: {p.CurrentFile}  ({p.Percent:0}%)";
                Taskbar(TaskbarProgressState.Normal, p.Percent);
            });
            var result = await FileOperator.ExecuteAsync(
                action,
                _selection.Files,
                action == FileActionKind.Delete ? null : destination,
                progress,
                _cts.Token);

            AppLog.Info(
                $"{verb} {(result.Cancelled ? "cancelled" : "finished")}: " +
                $"{result.Succeeded} succeeded, {result.Failures.Count} failed.");
            foreach (string failure in result.Failures)
                AppLog.Error($"{verb} failed: {failure}");
            StatusText = result.Cancelled
                ? $"{verb} cancelled. {result.Succeeded} files done."
                : $"{verb} finished. {result.Succeeded} files done.";
            if (result.Failures.Count > 0)
            {
                StatusText += $" {result.Failures.Count} failed.";
                await Message("YawStar FitPack",
                    "Some files failed:\n\n" + string.Join("\n", result.Failures.Take(20)));
            }
            Taskbar(
                result.Failures.Count > 0 ? TaskbarProgressState.Error
                : result.Cancelled ? TaskbarProgressState.Paused
                : TaskbarProgressState.NoProgress,
                ProgressValue);
            ClearSelectionAfterAction();
        }
        catch (Exception ex)
        {
            Taskbar(TaskbarProgressState.Error, ProgressValue);
            StatusText = $"{verb} failed.";
            AppLog.Error($"{verb} failed: {ex.Message}");
            await Message("YawStar FitPack", ex.Message);
        }
        finally
        {
            IsBusy = false;
            _cts?.Dispose();
            _cts = null;
        }
    }

    private void ClearSelectionAfterAction()
    {
        _selection = null;
        Rows.Clear();
        SummaryText = "Done. Run START Preview again for a new selection.";
        OnPropertyChanged(nameof(CanAct));
    }

    private static bool IsSameOrInside(string path, string folder)
    {
        string p = Path.GetFullPath(path)
            .TrimEnd(Path.DirectorySeparatorChar, Path.AltDirectorySeparatorChar);
        string f = Path.GetFullPath(folder)
            .TrimEnd(Path.DirectorySeparatorChar, Path.AltDirectorySeparatorChar);
        return p.Equals(f, StringComparison.OrdinalIgnoreCase) ||
               p.StartsWith(f + Path.DirectorySeparatorChar, StringComparison.OrdinalIgnoreCase) ||
               p.StartsWith(f + Path.AltDirectorySeparatorChar, StringComparison.OrdinalIgnoreCase);
    }

    private static bool PathsEqual(string a, string b)
    {
        try
        {
            return string.Equals(
                Path.GetFullPath(a).TrimEnd(Path.DirectorySeparatorChar, Path.AltDirectorySeparatorChar),
                Path.GetFullPath(b).TrimEnd(Path.DirectorySeparatorChar, Path.AltDirectorySeparatorChar),
                StringComparison.OrdinalIgnoreCase);
        }
        catch
        {
            return string.Equals(a, b, StringComparison.OrdinalIgnoreCase);
        }
    }
}

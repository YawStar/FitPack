using System.Diagnostics;
using Avalonia.Controls;
using Avalonia.Input;
using Avalonia.Interactivity;
using Avalonia.Platform.Storage;
using YawStar.FitPack.App.Services;
using YawStar.FitPack.App.ViewModels;

namespace YawStar.FitPack.App.Views;

public partial class MainWindow : Window
{
    public MainWindow()
    {
        InitializeComponent();
        DataContextChanged += OnDataContextChanged;
        SetupDragDrop(SourceBox, isSource: true);
        SetupDragDrop(DestinationBox, isSource: false);
        TotalSizeBox.TextInput += OnTotalSizeTextInput;
        Closing += OnClosing;
    }

    private MainWindowViewModel? ViewModel => DataContext as MainWindowViewModel;

    private void OnDataContextChanged(object? sender, EventArgs e)
    {
        if (ViewModel is null) return;
        ViewModel.ShowMessageAsync = async (title, message) =>
        {
            var dialog = new DialogWindow(title, message, confirm: false);
            await dialog.ShowDialog<bool>(this);
        };
        ViewModel.ConfirmAsync = async (title, message) =>
        {
            var dialog = new DialogWindow(title, message, confirm: true);
            return await dialog.ShowDialog<bool>(this);
        };
        ViewModel.ShowAboutAsync = async () =>
        {
            var about = new AboutWindow();
            await about.ShowDialog(this);
        };
        ViewModel.ShowLogAsync = async () =>
        {
            var log = new LogWindow();
            await log.ShowDialog(this);
        };
        ViewModel.SetTaskbarProgress = (state, percent) =>
            WindowsTaskbarProgress.Set(
                TryGetPlatformHandle()?.Handle ?? IntPtr.Zero, state, percent);
    }

    private async void OnBrowseSource(object? sender, RoutedEventArgs e)
    {
        string? folder = await PickFolderAsync("Select Source Path", ViewModel?.SourcePath);
        if (folder is not null && ViewModel is not null)
            ViewModel.SourcePath = folder;
    }

    private async void OnBrowseDestination(object? sender, RoutedEventArgs e)
    {
        string? folder = await PickFolderAsync("Select Destination Path", ViewModel?.DestinationPath);
        if (folder is not null && ViewModel is not null)
            ViewModel.DestinationPath = folder;
    }

    private async Task<string?> PickFolderAsync(string title, string? currentPath)
    {
        IStorageFolder? start = null;
        if (!string.IsNullOrWhiteSpace(currentPath) && Directory.Exists(currentPath))
        {
            try { start = await StorageProvider.TryGetFolderFromPathAsync(currentPath); }
            catch { }
        }

        var folders = await StorageProvider.OpenFolderPickerAsync(
            new FolderPickerOpenOptions
            {
                Title = title,
                AllowMultiple = false,
                SuggestedStartLocation = start
            });
        return folders.Count > 0 ? folders[0].TryGetLocalPath() : null;
    }

    private void SetupDragDrop(TextBox box, bool isSource)
    {
        DragDrop.SetAllowDrop(box, true);
        box.AddHandler(DragDrop.DragOverEvent, (_, e) =>
        {
            e.DragEffects = e.Data.Contains(DataFormats.Files)
                ? DragDropEffects.Copy
                : DragDropEffects.None;
            e.Handled = true;
        });
        box.AddHandler(DragDrop.DropEvent, (_, e) =>
        {
            var item = e.Data.GetFiles()?.FirstOrDefault();
            string? path = item?.TryGetLocalPath();
            if (string.IsNullOrWhiteSpace(path) || ViewModel is null) return;
            if (File.Exists(path))
                path = Path.GetDirectoryName(path) ?? path;
            if (isSource) ViewModel.SourcePath = path;
            else ViewModel.DestinationPath = path;
            e.Handled = true;
        });
    }

    private static void OnTotalSizeTextInput(object? sender, TextInputEventArgs e)
    {
        if (string.IsNullOrEmpty(e.Text)) return;
        if (e.Text.Any(c => !char.IsDigit(c) && c != '.'))
            e.Handled = true;
    }

    private void OnRowDoubleTapped(object? sender, TappedEventArgs e)
    {
        string? path = ViewModel?.SelectedRow?.FullPath;
        if (string.IsNullOrWhiteSpace(path) || !File.Exists(path)) return;
        try
        {
            if (OperatingSystem.IsWindows())
            {
                Process.Start(new ProcessStartInfo(
                    "explorer.exe", $"/select,\"{path}\"")
                { UseShellExecute = true });
            }
            else if (OperatingSystem.IsMacOS())
            {
                Process.Start("open", ["-R", path]);
            }
            else
            {
                string folder = Path.GetDirectoryName(path) ?? path;
                Process.Start(new ProcessStartInfo("xdg-open", folder)
                { UseShellExecute = true });
            }
        }
        catch { }
    }

    private void OnClosing(object? sender, WindowClosingEventArgs e)
    {
        if (ViewModel is { IsBusy: true })
        {
            e.Cancel = true;
            ViewModel.StatusText = "Please wait for the current operation, or press Cancel.";
        }
    }
}

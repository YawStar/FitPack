using System.Collections.Specialized;
using Avalonia.Controls;
using Avalonia.Interactivity;
using YawStar.FitPack.App.Services;

namespace YawStar.FitPack.App.Views;

public partial class LogWindow : Window
{
    public LogWindow()
    {
        InitializeComponent();
        LogList.ItemsSource = AppLog.Entries;
        LogPathText.Text = AppLog.CurrentLogPath;
        AppLog.Entries.CollectionChanged += OnEntriesChanged;
        Closed += (_, _) => AppLog.Entries.CollectionChanged -= OnEntriesChanged;
        ScrollToEnd();
    }

    private void OnEntriesChanged(object? sender, NotifyCollectionChangedEventArgs e) =>
        ScrollToEnd();

    private void ScrollToEnd()
    {
        if (AppLog.Entries.Count > 0)
            LogList.ScrollIntoView(AppLog.Entries[^1]);
    }

    private void OnClearLog(object? sender, RoutedEventArgs e) => AppLog.Clear();

    private void OnClose(object? sender, RoutedEventArgs e) => Close();
}

using System.Diagnostics;
using Avalonia.Controls;
using Avalonia.Interactivity;

namespace YawStar.FitPack.App.Views;

public partial class AboutWindow : Window
{
    public AboutWindow() => InitializeComponent();

    private void OnGitHub(object? sender, RoutedEventArgs e) =>
        OpenUrl("https://github.com/YawStar/FitPack");

    private void OnDonate(object? sender, RoutedEventArgs e) =>
        OpenUrl("https://yawstardancebox.github.io/donate");

    private void OnClose(object? sender, RoutedEventArgs e) => Close();

    private static void OpenUrl(string url)
    {
        try
        {
            Process.Start(new ProcessStartInfo(url) { UseShellExecute = true });
        }
        catch { }
    }
}

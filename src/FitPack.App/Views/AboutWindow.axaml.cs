using System.Diagnostics;
using Avalonia.Controls;
using Avalonia.Input;
using Avalonia.Interactivity;
using Avalonia.Media;

namespace YawStar.FitPack.App.Views;

public partial class AboutWindow : Window
{
    public AboutWindow() => InitializeComponent();

    private void OnGitHub(object? sender, RoutedEventArgs e) =>
        OpenUrl("https://github.com/YawStar/FitPack");

    private void OnDonate(object? sender, RoutedEventArgs e) =>
        OpenUrl("https://yawstardancebox.github.io/donate");

    private void OnClose(object? sender, RoutedEventArgs e) => Close();

    private void OnLinkPointerEntered(object? sender, PointerEventArgs e) =>
        SetLinkUnderline(sender, underline: true);

    private void OnLinkPointerExited(object? sender, PointerEventArgs e) =>
        SetLinkUnderline(sender, underline: false);

    private static void SetLinkUnderline(object? sender, bool underline)
    {
        if (sender is Button { Content: TextBlock text })
            text.TextDecorations = underline
                ? TextDecorations.Underline
                : new TextDecorationCollection();
    }

    private static void OpenUrl(string url)
    {
        try
        {
            Process.Start(new ProcessStartInfo(url) { UseShellExecute = true });
        }
        catch { }
    }
}

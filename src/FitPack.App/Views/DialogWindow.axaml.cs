using Avalonia.Controls;
using Avalonia.Interactivity;

namespace YawStar.FitPack.App.Views;

public partial class DialogWindow : Window
{
    public DialogWindow() => InitializeComponent();

    public DialogWindow(string title, string message, bool confirm) : this()
    {
        Title = title;
        MessageText.Text = message;
        CancelButton.IsVisible = confirm;
        OkButton.Content = confirm ? "Yes" : "OK";
    }

    private void OnOk(object? sender, RoutedEventArgs e) => Close(true);
    private void OnCancel(object? sender, RoutedEventArgs e) => Close(false);
}

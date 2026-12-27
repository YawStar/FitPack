using Avalonia;
using Avalonia.Controls.ApplicationLifetimes;
using Avalonia.Markup.Xaml;
using YawStar.FitPack.App.Services;
using YawStar.FitPack.App.ViewModels;
using YawStar.FitPack.App.Views;

namespace YawStar.FitPack.App;

public partial class App : Application
{
    public override void Initialize() => AvaloniaXamlLoader.Load(this);

    public override void OnFrameworkInitializationCompleted()
    {
        if (ApplicationLifetime is IClassicDesktopStyleApplicationLifetime desktop)
        {
            var settings = new SettingsService();
            RequestedThemeVariant = settings.LoadTheme();
            desktop.MainWindow = new MainWindow
            {
                DataContext = new MainWindowViewModel(settings)
            };
        }
        base.OnFrameworkInitializationCompleted();
    }
}

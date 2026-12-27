using Avalonia.Styling;

namespace YawStar.FitPack.App.Services;

public sealed class SettingsService
{
    private readonly string _themePath;

    public SettingsService()
    {
        string folder = Path.Combine(
            Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData),
            "YawStar", "YawStar FitPack");
        _themePath = Path.Combine(folder, "theme.txt");
    }

    public ThemeVariant LoadTheme()
    {
        try
        {
            if (File.Exists(_themePath) &&
                File.ReadAllText(_themePath).Trim().Equals(
                    "Dark", StringComparison.OrdinalIgnoreCase))
                return ThemeVariant.Dark;
        }
        catch { }
        return ThemeVariant.Light;
    }

    public void SaveTheme(ThemeVariant theme)
    {
        try
        {
            Directory.CreateDirectory(Path.GetDirectoryName(_themePath)!);
            File.WriteAllText(_themePath,
                theme == ThemeVariant.Dark ? "Dark" : "Light");
        }
        catch { }
    }
}

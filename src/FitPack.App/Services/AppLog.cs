using System.Collections.ObjectModel;
using Avalonia.Threading;

namespace YawStar.FitPack.App.Services;

public static class AppLog
{
    private static readonly object Gate = new();

    public static ObservableCollection<string> Entries { get; } = [];

    public static string LogFolder { get; } = Path.Combine(
        Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData),
        "YawStar", "YawStar FitPack", "logs");

    public static string CurrentLogPath => Path.Combine(
        LogFolder, $"fitpack-{DateTime.Now:yyyy-MM-dd}.log");

    public static void Info(string message) => Write("INFO", message);
    public static void Warn(string message) => Write("WARN", message);
    public static void Error(string message) => Write("ERROR", message);

    private static void Write(string level, string message)
    {
        string line = $"[{DateTime.Now:yyyy-MM-dd HH:mm:ss}] [{level}] {message}";
        lock (Gate)
        {
            try
            {
                Directory.CreateDirectory(LogFolder);
                File.AppendAllText(CurrentLogPath, line + Environment.NewLine);
            }
            catch { }
        }
        if (Dispatcher.UIThread.CheckAccess())
            Entries.Add(line);
        else
            Dispatcher.UIThread.Post(() => Entries.Add(line));
    }

    public static void Clear()
    {
        lock (Gate)
        {
            try
            {
                if (Directory.Exists(LogFolder))
                {
                    foreach (string file in Directory.GetFiles(LogFolder, "*.log"))
                        File.Delete(file);
                }
            }
            catch { }
        }
        Entries.Clear();
        Info("Log cleared.");
    }
}

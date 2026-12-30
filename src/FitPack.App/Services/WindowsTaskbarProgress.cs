using System.Runtime.InteropServices;

namespace YawStar.FitPack.App.Services;

public enum TaskbarProgressState
{
    NoProgress = 0,
    Indeterminate = 1,
    Normal = 2,
    Error = 4,
    Paused = 8
}

/// <summary>
/// Windows taskbar button progress (ITaskbarList3).
/// No-op on Linux/macOS.
/// </summary>
public static class WindowsTaskbarProgress
{
    private static ITaskbarList3? _taskbar;
    private static bool _failed;

    public static void Set(IntPtr windowHandle, TaskbarProgressState state,
        double percent = 0)
    {
        if (!OperatingSystem.IsWindows() || windowHandle == IntPtr.Zero || _failed)
            return;
        try
        {
            _taskbar ??= CreateTaskbar();
            if (_taskbar is null)
            {
                _failed = true;
                return;
            }
            _taskbar.SetProgressState(windowHandle, (int)state);
            if (state is TaskbarProgressState.Normal
                or TaskbarProgressState.Error
                or TaskbarProgressState.Paused)
            {
                ulong value = (ulong)Math.Clamp(Math.Round(percent), 0, 100);
                _taskbar.SetProgressValue(windowHandle, value, 100);
            }
        }
        catch
        {
            _failed = true;
        }
    }

    public static void Clear(IntPtr windowHandle) =>
        Set(windowHandle, TaskbarProgressState.NoProgress);

    private static ITaskbarList3? CreateTaskbar()
    {
        var clsid = new Guid("56FDF344-FD6D-11d0-958A-006097C9A090");
        var iid = new Guid("EA1AFB91-9E28-4B86-90E9-9E9F8A5EEFAF");
        int hr = CoCreateInstance(ref clsid, IntPtr.Zero, 1, ref iid,
            out object? instance);
        if (hr != 0 || instance is not ITaskbarList3 taskbar)
            return null;
        taskbar.HrInit();
        return taskbar;
    }

    [DllImport("ole32.dll")]
    private static extern int CoCreateInstance(
        ref Guid rclsid,
        IntPtr pUnkOuter,
        uint dwClsContext,
        ref Guid riid,
        [MarshalAs(UnmanagedType.IUnknown)] out object? ppv);

    [ComImport]
    [Guid("EA1AFB91-9E28-4B86-90E9-9E9F8A5EEFAF")]
    [InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    private interface ITaskbarList3
    {
        // ITaskbarList
        void HrInit();
        void AddTab(IntPtr hwnd);
        void DeleteTab(IntPtr hwnd);
        void ActivateTab(IntPtr hwnd);
        void SetActiveAlt(IntPtr hwnd);
        // ITaskbarList2
        void MarkFullscreenWindow(IntPtr hwnd, [MarshalAs(UnmanagedType.Bool)] bool fullscreen);
        // ITaskbarList3
        void SetProgressValue(IntPtr hwnd, ulong completed, ulong total);
        void SetProgressState(IntPtr hwnd, int state);
    }
}

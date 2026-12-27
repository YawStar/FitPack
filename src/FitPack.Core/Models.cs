namespace YawStar.FitPack.Core;

public sealed record FitPackFile(string FullPath, string Name, string Folder, long Length);

public sealed record ScanResult(
    IReadOnlyList<FitPackFile> Files,
    int ExcludedCount,
    int UnreadableFolderCount);

public sealed record SelectionResult(
    IReadOnlyList<FitPackFile> Files,
    long TotalBytes,
    long CapacityBytes)
{
    public long RemainingBytes => CapacityBytes - TotalBytes;
    public double FillPercent => CapacityBytes <= 0 ? 0 : TotalBytes * 100.0 / CapacityBytes;
}

public enum FileActionKind { Copy, Cut, Delete }

public sealed record OperationProgress(long DoneBytes, long TotalBytes, string CurrentFile)
{
    public double Percent => TotalBytes <= 0 ? 100 : DoneBytes * 100.0 / TotalBytes;
}

public sealed record OperationResult(int Succeeded, IReadOnlyList<string> Failures, bool Cancelled);

namespace YawStar.FitPack.Core;

public static class FileOperator
{
    public static async Task<OperationResult> ExecuteAsync(
        FileActionKind action,
        IReadOnlyList<FitPackFile> files,
        string? destinationPath,
        IProgress<OperationProgress>? progress = null,
        CancellationToken cancellationToken = default)
    {
        long totalBytes = files.Sum(f => f.Length);
        long doneBytes = 0;
        int succeeded = 0;
        var failures = new List<string>();
        bool cancelled = false;

        if (action != FileActionKind.Delete)
        {
            if (string.IsNullOrWhiteSpace(destinationPath))
                throw new ArgumentException("Destination is required.", nameof(destinationPath));
            Directory.CreateDirectory(destinationPath);
        }

        foreach (var file in files)
        {
            if (cancellationToken.IsCancellationRequested)
            {
                cancelled = true;
                break;
            }

            progress?.Report(new OperationProgress(doneBytes, totalBytes, file.Name));
            try
            {
                if (action == FileActionKind.Delete)
                {
                    File.Delete(file.FullPath);
                    doneBytes += file.Length;
                }
                else
                {
                    string target = UniqueTargetPath(destinationPath!, file.Name);
                    bool sameVolume = SameVolume(file.FullPath, destinationPath!);
                    if (action == FileActionKind.Cut && sameVolume)
                    {
                        File.Move(file.FullPath, target);
                        doneBytes += file.Length;
                    }
                    else
                    {
                        await CopyWithProgressAsync(
                            file, target,
                            copied => progress?.Report(new OperationProgress(
                                doneBytes + copied, totalBytes, file.Name)),
                            cancellationToken);
                        doneBytes += file.Length;
                        if (action == FileActionKind.Cut)
                            File.Delete(file.FullPath);
                    }
                }
                succeeded++;
            }
            catch (OperationCanceledException)
            {
                cancelled = true;
                break;
            }
            catch (Exception ex)
            {
                failures.Add($"{file.Name}: {ex.Message}");
                doneBytes += file.Length;
            }
            progress?.Report(new OperationProgress(doneBytes, totalBytes, file.Name));
        }

        return new OperationResult(succeeded, failures, cancelled);
    }

    private static async Task CopyWithProgressAsync(
        FitPackFile file,
        string target,
        Action<long> onCopied,
        CancellationToken cancellationToken)
    {
        try
        {
            await using var input = new FileStream(
                file.FullPath, FileMode.Open, FileAccess.Read, FileShare.Read,
                bufferSize: 1024 * 1024, useAsync: true);
            await using var output = new FileStream(
                target, FileMode.CreateNew, FileAccess.Write, FileShare.None,
                bufferSize: 1024 * 1024, useAsync: true);

            var buffer = new byte[1024 * 1024];
            long copied = 0;
            int read;
            while ((read = await input.ReadAsync(buffer, cancellationToken)) > 0)
            {
                await output.WriteAsync(buffer.AsMemory(0, read), cancellationToken);
                copied += read;
                onCopied(copied);
            }
            await output.FlushAsync(cancellationToken);
            File.SetLastWriteTime(target, File.GetLastWriteTime(file.FullPath));
        }
        catch
        {
            try { if (File.Exists(target)) File.Delete(target); } catch { }
            throw;
        }
    }

    private static string UniqueTargetPath(string destination, string fileName)
    {
        string target = Path.Combine(destination, fileName);
        if (!File.Exists(target)) return target;
        string stem = Path.GetFileNameWithoutExtension(fileName);
        string ext = Path.GetExtension(fileName);
        for (int i = 1; ; i++)
        {
            target = Path.Combine(destination, $"{stem}_{i}{ext}");
            if (!File.Exists(target)) return target;
        }
    }

    private static bool SameVolume(string sourceFile, string destination)
    {
        string? a = Path.GetPathRoot(Path.GetFullPath(sourceFile));
        string? b = Path.GetPathRoot(Path.GetFullPath(destination));
        return string.Equals(a, b, StringComparison.OrdinalIgnoreCase);
    }

    public static long? GetFreeSpace(string path)
    {
        try
        {
            string full = Path.GetFullPath(path);
            string? root = Path.GetPathRoot(full);
            if (string.IsNullOrEmpty(root)) return null;
            return new DriveInfo(root).AvailableFreeSpace;
        }
        catch
        {
            return null;
        }
    }
}

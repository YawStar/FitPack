namespace YawStar.FitPack.Core;

public static class FileScanner
{
    public static async Task<ScanResult> ScanAsync(
        string sourcePath,
        string? destinationPath,
        IReadOnlyList<string> extensions,
        ExcludeMatcher exclude,
        bool includeSubFolders,
        IProgress<int>? progress = null,
        CancellationToken cancellationToken = default)
    {
        return await Task.Run(() =>
        {
            var files = new List<FitPackFile>();
            int excluded = 0;
            int unreadable = 0;

            string sourceFull = Path.GetFullPath(sourcePath);
            string? destFull = string.IsNullOrWhiteSpace(destinationPath)
                ? null
                : Path.GetFullPath(destinationPath);

            var pending = new Stack<string>();
            pending.Push(sourceFull);

            while (pending.Count > 0)
            {
                cancellationToken.ThrowIfCancellationRequested();
                string folder = pending.Pop();

                IEnumerable<string> entries;
                try
                {
                    entries = Directory.EnumerateFileSystemEntries(folder).ToList();
                }
                catch
                {
                    unreadable++;
                    continue;
                }

                foreach (string entry in entries)
                {
                    cancellationToken.ThrowIfCancellationRequested();
                    bool isDirectory;
                    try
                    {
                        isDirectory = (File.GetAttributes(entry) & FileAttributes.Directory) != 0;
                    }
                    catch
                    {
                        continue;
                    }

                    if (isDirectory)
                    {
                        if (!includeSubFolders) continue;
                        if (destFull is not null && IsSameOrInside(entry, destFull))
                            continue;
                        pending.Push(entry);
                        continue;
                    }

                    if (extensions.Count > 0 &&
                        !extensions.Contains(Path.GetExtension(entry).ToLowerInvariant()))
                        continue;

                    if (exclude.IsExcluded(entry, sourceFull))
                    {
                        excluded++;
                        continue;
                    }

                    try
                    {
                        var info = new FileInfo(entry);
                        files.Add(new FitPackFile(
                            info.FullName,
                            info.Name,
                            info.DirectoryName ?? "",
                            info.Length));
                    }
                    catch
                    {
                        // File disappeared or cannot be read; skip it.
                    }
                }

                progress?.Report(files.Count);
            }

            files.Sort((a, b) => string.Compare(
                a.FullPath, b.FullPath, StringComparison.OrdinalIgnoreCase));
            return new ScanResult(files, excluded, unreadable);
        }, cancellationToken);
    }

    private static bool IsSameOrInside(string path, string folder)
    {
        string p = Path.GetFullPath(path)
            .TrimEnd(Path.DirectorySeparatorChar, Path.AltDirectorySeparatorChar);
        string f = Path.GetFullPath(folder)
            .TrimEnd(Path.DirectorySeparatorChar, Path.AltDirectorySeparatorChar);
        return p.Equals(f, StringComparison.OrdinalIgnoreCase) ||
               p.StartsWith(f + Path.DirectorySeparatorChar, StringComparison.OrdinalIgnoreCase);
    }
}

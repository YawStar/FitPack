using System.Text.RegularExpressions;

namespace YawStar.FitPack.Core;

public static class ExtensionFilter
{
    public static readonly string[] Movies = [".mp4", ".mkv", ".avi", ".mov", ".wmv", ".webm"];
    public static readonly string[] Music = [".mp3", ".flac", ".wav", ".m4a", ".ogg"];
    public static readonly string[] Images = [".jpg", ".jpeg", ".png", ".gif", ".webp", ".bmp"];

    public static IReadOnlyList<string> Parse(string? text)
    {
        if (string.IsNullOrWhiteSpace(text)) return [];
        var result = new List<string>();
        foreach (var token in text.Split([',', ';', '\r', '\n'],
                     StringSplitOptions.RemoveEmptyEntries | StringSplitOptions.TrimEntries))
        {
            var ext = token.Trim().Trim('"', '\'').TrimStart('*').Trim();
            if (ext.Length == 0 || ext.Equals("all", StringComparison.OrdinalIgnoreCase))
                continue;
            if (!ext.StartsWith('.')) ext = "." + ext;
            ext = ext.ToLowerInvariant();
            if (!result.Contains(ext)) result.Add(ext);
        }
        return result;
    }
}

public sealed class ExcludeMatcher
{
    private readonly List<string> _patterns;

    private ExcludeMatcher(List<string> patterns) => _patterns = patterns;

    public static ExcludeMatcher Parse(string? text)
    {
        var list = new List<string>();
        if (!string.IsNullOrWhiteSpace(text))
        {
            foreach (var token in text.Split([',', ';', '\r', '\n'],
                         StringSplitOptions.RemoveEmptyEntries | StringSplitOptions.TrimEntries))
            {
                var pattern = token.Trim().Trim('"', '\'').Trim();
                if (pattern.Length == 0) continue;
                if (pattern.Equals("none", StringComparison.OrdinalIgnoreCase) ||
                    pattern.Equals("clear", StringComparison.OrdinalIgnoreCase))
                    continue;
                if (!list.Contains(pattern, StringComparer.OrdinalIgnoreCase))
                    list.Add(pattern);
            }
        }
        return new ExcludeMatcher(list);
    }

    public bool IsExcluded(string fullPath, string sourcePath)
    {
        if (_patterns.Count == 0) return false;
        string name = Path.GetFileName(fullPath);
        string relative = name;

        string fullNorm = fullPath.Replace('\\', '/').TrimEnd('/');
        string sourceNorm = sourcePath.Replace('\\', '/').TrimEnd('/');

        if (!string.IsNullOrEmpty(sourceNorm) &&
            fullNorm.StartsWith(sourceNorm + "/", StringComparison.OrdinalIgnoreCase))
        {
            relative = fullNorm[(sourceNorm.Length + 1)..];
        }
        else
        {
            try
            {
                string prefix = Path.GetFullPath(sourcePath)
                    .TrimEnd(Path.DirectorySeparatorChar, Path.AltDirectorySeparatorChar)
                    + Path.DirectorySeparatorChar;
                if (fullPath.StartsWith(prefix, StringComparison.OrdinalIgnoreCase))
                    relative = fullPath[prefix.Length..];
            }
            catch { /* keep file name only */ }
        }

        string[] segments = relative.Split(['\\', '/'],
            StringSplitOptions.RemoveEmptyEntries);

        foreach (string pattern in _patterns)
        {
            if (pattern.Contains('\\') || pattern.Contains('/'))
            {
                string p = pattern.Replace('/', '\\').TrimEnd('\\');
                string rel = relative.Replace('/', '\\');
                string full = fullPath.Replace('/', '\\');
                if (WildcardMatch(rel, "*" + p + "*") ||
                    WildcardMatch(full, "*" + p + "*") ||
                    rel.Contains(p, StringComparison.OrdinalIgnoreCase))
                    return true;
            }
            else if (pattern.Contains('*') || pattern.Contains('?'))
            {
                if (WildcardMatch(name, pattern) || WildcardMatch(relative, pattern))
                    return true;
                if (segments.Any(s => WildcardMatch(s, pattern)))
                    return true;
            }
            else
            {
                if (name.Contains(pattern, StringComparison.OrdinalIgnoreCase))
                    return true;
                if (segments.Any(s => s.Contains(pattern, StringComparison.OrdinalIgnoreCase)))
                    return true;
            }
        }
        return false;
    }

    private static bool WildcardMatch(string value, string pattern)
    {
        string regex = "^" + Regex.Escape(pattern)
            .Replace(@"\*", ".*").Replace(@"\?", ".") + "$";
        return Regex.IsMatch(value, regex,
            RegexOptions.IgnoreCase | RegexOptions.CultureInvariant);
    }
}
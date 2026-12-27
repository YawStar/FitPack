using System.Globalization;
using System.Text.RegularExpressions;

namespace YawStar.FitPack.Core;

public static partial class SizeParser
{
    [GeneratedRegex(@"^[0-9]+(?:\.[0-9]+)?$")]
    private static partial Regex NumberRegex();

    public static long? CapacityFromParts(string? numberText, string? unit)
    {
        if (string.IsNullOrWhiteSpace(numberText) || string.IsNullOrWhiteSpace(unit))
            return null;
        numberText = numberText.Trim();
        if (!NumberRegex().IsMatch(numberText))
            return null;
        if (!double.TryParse(numberText, NumberStyles.AllowDecimalPoint,
                CultureInfo.InvariantCulture, out var value) || value <= 0)
            return null;

        long multiplier = unit.Trim().ToUpperInvariant() switch
        {
            "MB" => 1024L * 1024,
            "GB" => 1024L * 1024 * 1024,
            "TB" => 1024L * 1024 * 1024 * 1024,
            _ => 0
        };
        if (multiplier == 0) return null;
        double bytes = value * multiplier;
        if (bytes > long.MaxValue) return null;
        return (long)Math.Round(bytes);
    }

    public static string FormatSize(long bytes)
    {
        const double kb = 1024, mb = kb * 1024, gb = mb * 1024, tb = gb * 1024;
        if (bytes >= tb) return $"{bytes / tb:0.000} TB";
        if (bytes >= gb) return $"{bytes / gb:0.000} GB";
        if (bytes >= mb) return $"{bytes / mb:0.0} MB";
        if (bytes >= kb) return $"{bytes / kb:0.0} KB";
        return $"{bytes} B";
    }
}

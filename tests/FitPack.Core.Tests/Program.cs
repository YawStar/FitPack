using YawStar.FitPack.Core;

int failures = 0;
void AssertEqual<T>(T actual, T expected, string name)
{
    if (!EqualityComparer<T>.Default.Equals(actual, expected))
    {
        Console.WriteLine($"FAIL: {name} (expected {expected}, got {actual})");
        failures++;
    }
    else
    {
        Console.WriteLine($"PASS: {name}");
    }
}

const long mb = 1024L * 1024;
const long gb = mb * 1024;

AssertEqual(SizeParser.CapacityFromParts("4.96", "GB"), (long)Math.Round(4.96 * gb), "Capacity 4.96 GB");
AssertEqual(SizeParser.CapacityFromParts("195", "GB"), 195 * gb, "Capacity 195 GB");
AssertEqual(SizeParser.CapacityFromParts("500", "MB"), 500 * mb, "Capacity 500 MB");
AssertEqual(SizeParser.CapacityFromParts("abc", "GB"), (long?)null, "Reject non-numeric");
AssertEqual(string.Join(",", ExtensionFilter.Parse("mp4,mkv")), ".mp4,.mkv", "Parse extensions");
AssertEqual(ExtensionFilter.Parse("All").Count, 0, "All extensions");

var exclude = ExcludeMatcher.Parse("sample, *.srt, trailer");
AssertEqual(exclude.IsExcluded("/tmp/Movies/Action/Movie.sample.mp4", "/tmp/Movies"), true, "Exclude sample");
AssertEqual(exclude.IsExcluded("/tmp/Movies/Trailer/Movie.mp4", "/tmp/Movies"), true, "Exclude trailer folder");
AssertEqual(exclude.IsExcluded("/tmp/Movies/Movie.srt", "/tmp/Movies"), true, "Exclude *.srt");
AssertEqual(exclude.IsExcluded("/tmp/Movies/Action/Movie.mp4", "/tmp/Movies"), false, "Keep movie");

var files = new[]
{
    new FitPackFile("/tmp/a.mp4", "a.mp4", "/tmp", 180 * mb),
    new FitPackFile("/tmp/b.mkv", "b.mkv", "/tmp", 100 * mb),
    new FitPackFile("/tmp/c.mp4", "c.mp4", "/tmp", 120 * mb),
    new FitPackFile("/tmp/d.mkv", "d.mkv", "/tmp", 90 * mb),
    new FitPackFile("/tmp/e.mp4", "e.mp4", "/tmp", 150 * mb),
    new FitPackFile("/tmp/f.mkv", "f.mkv", "/tmp", 70 * mb),
    new FitPackFile("/tmp/g.mp4", "g.mp4", "/tmp", 60 * mb),
};
var selection = SubsetSumSolver.Solve(files, 496 * mb);
AssertEqual(selection.TotalBytes, 490 * mb, "Subset-sum best total 490MB of 496MB");

// Large candidate count: bitset path must still fill well.
var random = new Random(42);
var many = new List<FitPackFile>();
for (int i = 0; i < 20000; i++)
{
    long size = random.Next(1, 200) * mb / 10;
    many.Add(new FitPackFile($"/tmp/m{i}.mp4", $"m{i}.mp4", "/tmp", size));
}
var manySelection = SubsetSumSolver.Solve(many, (long)(4.96 * gb));
AssertEqual(manySelection.FillPercent > 99.0, true,
    $"Large-count fill {manySelection.FillPercent:0.00}% > 99%");
AssertEqual(manySelection.TotalBytes <= (long)(4.96 * gb), true,
    "Large-count total within capacity");

string tempRoot = Path.Combine(Path.GetTempPath(), "fitpack-tests-" + Guid.NewGuid().ToString("N"));
try
{
    string source = Path.Combine(tempRoot, "source");
    string dest = Path.Combine(tempRoot, "dest");
    Directory.CreateDirectory(Path.Combine(source, "sub"));
    Directory.CreateDirectory(dest);
    await File.WriteAllBytesAsync(Path.Combine(source, "a.mp4"), new byte[1024]);
    await File.WriteAllBytesAsync(Path.Combine(source, "sub", "b.mkv"), new byte[2048]);
    await File.WriteAllBytesAsync(Path.Combine(source, "notes.txt"), new byte[512]);
    await File.WriteAllBytesAsync(Path.Combine(dest, "a.mp4"), new byte[10]);

    var scan = await FileScanner.ScanAsync(
        source, dest, ExtensionFilter.Movies,
        ExcludeMatcher.Parse(""), includeSubFolders: true);
    AssertEqual(scan.Files.Count, 2, "Scan movies with subfolders");

    var result = await FileOperator.ExecuteAsync(
        FileActionKind.Copy, scan.Files, dest);
    AssertEqual(result.Succeeded, 2, "Copy succeeded");
    AssertEqual(File.Exists(Path.Combine(dest, "a_1.mp4")), true, "Duplicate renamed _1");
    AssertEqual(File.Exists(Path.Combine(dest, "b.mkv")), true, "Subfolder file copied");
}
finally
{
    try { Directory.Delete(tempRoot, recursive: true); } catch { }
}

Console.WriteLine(failures == 0 ? "All tests passed." : $"{failures} test(s) failed.");
return failures == 0 ? 0 : 1;

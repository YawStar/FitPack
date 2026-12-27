namespace YawStar.FitPack.Core;

public static class SubsetSumSolver
{
    public static SelectionResult Solve(
        IReadOnlyList<FitPackFile> files,
        long capacityBytes,
        CancellationToken cancellationToken = default)
    {
        var candidates = files
            .Where(f => f.Length > 0 && f.Length <= capacityBytes)
            .ToList();
        if (candidates.Count == 0 || capacityBytes <= 0)
            return new SelectionResult([], 0, capacityBytes);

        long unit = Math.Max(64L * 1024, capacityBytes / 200_000);
        // Keep the keep-table bounded for very large file counts.
        long maxUnitsByMemory = Math.Max(1_000, 50_000_000L / candidates.Count);
        unit = Math.Max(unit, capacityBytes / maxUnitsByMemory);
        if (unit <= 0) unit = 1;

        int cap = (int)Math.Min(int.MaxValue, capacityBytes / unit);
        int n = candidates.Count;
        var weights = new int[n];
        for (int i = 0; i < n; i++)
            weights[i] = (int)((candidates[i].Length + unit - 1) / unit);

        var dp = new bool[cap + 1];
        dp[0] = true;
        var keep = new bool[n, cap + 1];

        for (int i = 0; i < n; i++)
        {
            if ((i & 63) == 0) cancellationToken.ThrowIfCancellationRequested();
            int w = weights[i];
            for (int s = cap; s >= w; s--)
            {
                if (!dp[s] && dp[s - w])
                {
                    dp[s] = true;
                    keep[i, s] = true;
                }
            }
        }

        int best = cap;
        while (best > 0 && !dp[best]) best--;

        var selected = new List<FitPackFile>();
        int remaining = best;
        for (int i = n - 1; i >= 0; i--)
        {
            if (keep[i, remaining])
            {
                selected.Add(candidates[i]);
                remaining -= weights[i];
            }
        }
        selected.Reverse();
        return new SelectionResult(
            selected, selected.Sum(f => f.Length), capacityBytes);
    }
}

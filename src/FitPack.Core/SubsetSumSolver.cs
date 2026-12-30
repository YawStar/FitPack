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
        int cap = (int)Math.Min(int.MaxValue, capacityBytes / unit);
        int n = candidates.Count;
        var weights = new int[n];
        for (int i = 0; i < n; i++)
            weights[i] = (int)((candidates[i].Length + unit - 1) / unit);

        // Exact DP with a keep-table when it fits comfortably;
        // bitset DP with checkpoints for very large file counts
        // (keeps the 64 KiB rounding instead of coarsening it,
        // which used to under-fill badly with tens of thousands
        // of candidate files).
        List<int> indexes = (long)n * (cap + 1) <= 60_000_000
            ? SolveWithKeepTable(weights, cap, cancellationToken)
            : SolveWithBitset(weights, cap, cancellationToken);

        var selected = indexes.Select(i => candidates[i]).ToList();
        return new SelectionResult(
            selected, selected.Sum(f => f.Length), capacityBytes);
    }

    private static List<int> SolveWithKeepTable(
        int[] weights, int cap, CancellationToken cancellationToken)
    {
        int n = weights.Length;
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

        var selected = new List<int>();
        int remaining = best;
        for (int i = n - 1; i >= 0; i--)
        {
            if (keep[i, remaining])
            {
                selected.Add(i);
                remaining -= weights[i];
            }
        }
        selected.Reverse();
        return selected;
    }

    private static List<int> SolveWithBitset(
        int[] weights, int cap, CancellationToken cancellationToken)
    {
        int n = weights.Length;
        int words = cap / 64 + 1;
        const int segmentSize = 512;
        int segmentCount = (n + segmentSize - 1) / segmentSize;

        var checkpoints = new ulong[segmentCount][];
        var bits = new ulong[words];
        bits[0] = 1UL;

        for (int segment = 0; segment < segmentCount; segment++)
        {
            checkpoints[segment] = (ulong[])bits.Clone();
            int start = segment * segmentSize;
            int end = Math.Min(n, start + segmentSize);
            for (int i = start; i < end; i++)
            {
                if ((i & 255) == 0) cancellationToken.ThrowIfCancellationRequested();
                ShiftOr(bits, weights[i], cap);
            }
        }

        int remaining = cap;
        while (remaining > 0 && !GetBit(bits, remaining)) remaining--;

        var selected = new List<int>();
        for (int segment = segmentCount - 1; segment >= 0 && remaining > 0; segment--)
        {
            int start = segment * segmentSize;
            int end = Math.Min(n, start + segmentSize);

            // Recompute the reachable set before each item in
            // this segment, then walk it backwards.
            var before = new ulong[end - start][];
            var current = (ulong[])checkpoints[segment].Clone();
            for (int i = start; i < end; i++)
            {
                before[i - start] = (ulong[])current.Clone();
                ShiftOr(current, weights[i], cap);
            }

            for (int i = end - 1; i >= start && remaining > 0; i--)
            {
                int w = weights[i];
                if (remaining >= w && GetBit(before[i - start], remaining - w))
                {
                    selected.Add(i);
                    remaining -= w;
                }
            }
        }

        selected.Reverse();
        return selected;
    }

    private static bool GetBit(ulong[] bits, int index) =>
        (bits[index >> 6] & (1UL << (index & 63))) != 0;

    private static void ShiftOr(ulong[] bits, int shift, int cap)
    {
        if (shift > cap) return;
        int wordShift = shift >> 6;
        int bitShift = shift & 63;
        for (int i = bits.Length - 1; i >= 0; i--)
        {
            ulong value = 0;
            int source = i - wordShift;
            if (source < 0) continue;
            value = bits[source] << bitShift;
            if (bitShift != 0 && source > 0)
                value |= bits[source - 1] >> (64 - bitShift);
            bits[i] |= value;
        }
        // Mask bits above the capacity.
        int excess = bits.Length * 64 - (cap + 1);
        if (excess > 0)
            bits[^1] &= ulong.MaxValue >> excess;
    }
}

<#
.SYNOPSIS
    YawStar FitPack - interactive PowerShell menu.

.DESCRIPTION
    Scans a source folder (optionally including subfolders, with an
    optional extension filter) and selects the combination of files
    whose total size comes as close
    as possible to the Total Size limit WITHOUT going over it.
    Then you can Copy, Cut (move), or Delete the selected files.

    Total Size accepts MB, GB, or TB only. Examples: 500MB, 1GB,
    1.8GB, 4.96GB, 1TB. Sizes use the unit Windows Explorer shows
    (1 GB = 1024 MB).

    Exclude accepts comma-separated patterns. Examples:
    sample, trailer, *.srt, Old, Action\Old

.EXAMPLE
    powershell -ExecutionPolicy Bypass -File .\YawStar-FitPack.ps1

.EXAMPLE
    powershell -ExecutionPolicy Bypass -File .\YawStar-FitPack.ps1 -Source "D:\Movies" -Destination "E:\ToWatch" -TotalSize "4.96GB" -Extensions "mp4,mkv" -Exclude "sample,trailer" -IncludeSubFolders $true
#>
[CmdletBinding()]
param(
    [string]$Source = "D:\Movies",
    [string]$Destination = "",
    [string]$TotalSize = "4.96GB",
    [string]$Extensions = "All",
    [string]$Exclude = "",
    [bool]$IncludeSubFolders = $true
)

$script:SourcePath      = $Source
$script:DestinationPath = $Destination
$script:CapacityBytes   = [int64]0
$script:CapacityText    = ""
$script:SelectedFiles   = @()
$script:SelectionKey    = ""
$script:SelectedAction  = ""
$script:ExtensionList   = @()          # empty = all files
$script:ExtensionText   = "All files"
$script:ExcludeList     = @()          # empty = exclude nothing
$script:ExcludeText     = "(none)"
$script:IncludeSubFolders = $IncludeSubFolders

function Format-Size {
    param([int64]$Bytes)
    if ($Bytes -ge 1TB) { return ("{0:N3} TB" -f ($Bytes / 1TB)) }
    if ($Bytes -ge 1GB) { return ("{0:N3} GB" -f ($Bytes / 1GB)) }
    if ($Bytes -ge 1MB) { return ("{0:N1} MB" -f ($Bytes / 1MB)) }
    if ($Bytes -ge 1KB) { return ("{0:N1} KB" -f ($Bytes / 1KB)) }
    return ("{0} bytes" -f $Bytes)
}

function ConvertTo-CapacityBytes {
    param([string]$Text)
    if ([string]::IsNullOrWhiteSpace($Text)) { return $null }
    if ($Text.Trim() -notmatch '^([0-9]+(?:\.[0-9]+)?)\s*(MB|GB|TB)$') {
        return $null
    }
    $value = [double]::Parse($Matches[1], [System.Globalization.CultureInfo]::InvariantCulture)
    $unit  = $Matches[2].ToUpperInvariant()
    $multiplier = switch ($unit) {
        "MB" { 1MB }
        "GB" { 1GB }
        "TB" { 1TB }
    }
    $bytes = $value * $multiplier
    if ($bytes -le 0 -or $bytes -gt [int64]::MaxValue) { return $null }
    return [int64][math]::Round($bytes)
}

function Normalize-PathInput {
    param([string]$Text)
    if ($null -eq $Text) { return "" }
    $path = $Text.Trim().Trim('"').Trim("'").Trim()
    if ($path.Length -gt 0) {
        $path = [System.Environment]::ExpandEnvironmentVariables($path)
    }
    return $path
}


function ConvertTo-ExcludeList {
    # Comma/semicolon separated patterns. Empty = exclude nothing.
    # Examples: sample, trailer, *.srt, Old, Action\Old
    param([string]$Text)
    if ([string]::IsNullOrWhiteSpace($Text)) { return ,@() }
    $list = @()
    foreach ($token in ($Text -split '[,;\r\n]+')) {
        $pattern = $token.Trim().Trim('"').Trim("'").Trim()
        if ([string]::IsNullOrWhiteSpace($pattern)) { continue }
        if ($pattern.ToLowerInvariant() -in @("none", "clear")) { continue }
        if ($list -notcontains $pattern) { $list += $pattern }
    }
    return ,$list
}

function Test-ExcludedFile {
    # A plain word matches file/folder names containing it
    # (sample, Trailer). Wildcards match names/paths (*.srt,
    # *sample*). A pattern with \ or / matches part of the path
    # (Old\, Action\Old, D:\Movies\Old).
    param(
        $File,
        [string]$SourcePath,
        [string[]]$Patterns
    )
    if ($null -eq $Patterns -or $Patterns.Count -eq 0) { return $false }
    $full = $File.FullName
    $relative = $File.Name
    try {
        $prefix = Get-PathPrefix $SourcePath
        if ($full.StartsWith($prefix, [System.StringComparison]::OrdinalIgnoreCase)) {
            $relative = $full.Substring($prefix.Length)
        }
    }
    catch { }
    $segments = $relative -split '[\\/]+'
    foreach ($pattern in $Patterns) {
        $p = $pattern.Trim().Trim('"').Trim("'").Trim()
        if ([string]::IsNullOrWhiteSpace($p)) { continue }
        try {
            if ($p.Contains('\') -or $p.Contains('/')) {
                $pNorm = $p.Replace('/', '\').TrimEnd('\')
                $relNorm = $relative.Replace('/', '\')
                $fullNorm = $full.Replace('/', '\')
                if ($relNorm -like "*$pNorm*" -or $fullNorm -like "*$pNorm*") {
                    return $true
                }
                if ($relNorm.IndexOf($pNorm, [System.StringComparison]::OrdinalIgnoreCase) -ge 0) {
                    return $true
                }
            }
            elseif ($p.Contains('*') -or $p.Contains('?')) {
                if ($File.Name -like $p -or $relative -like $p) { return $true }
                foreach ($segment in $segments) {
                    if ($segment -like $p) { return $true }
                }
            }
            else {
                if ($File.Name.IndexOf($p, [System.StringComparison]::OrdinalIgnoreCase) -ge 0) {
                    return $true
                }
                foreach ($segment in $segments) {
                    if ($segment.IndexOf($p, [System.StringComparison]::OrdinalIgnoreCase) -ge 0) {
                        return $true
                    }
                }
            }
        }
        catch {
            if ($relative.IndexOf($p, [System.StringComparison]::OrdinalIgnoreCase) -ge 0) {
                return $true
            }
        }
    }
    return $false
}

function Get-PathPrefix {
    param([string]$Path)
    $full = [System.IO.Path]::GetFullPath($Path)
    $trimmed = $full.TrimEnd([char[]]@('\', '/'))
    return $trimmed + [System.IO.Path]::DirectorySeparatorChar
}

function Clear-Selection {
    $script:SelectedFiles  = @()
    $script:SelectionKey   = ""
    $script:SelectedAction = ""
}

function Pause-Screen {
    Write-Host ""
    [void](Read-Host "Press Enter to continue")
}

function Show-Banner {
    Write-Host "============================================================" -ForegroundColor Cyan
    Write-Host "  YAWSTAR FITPACK" -ForegroundColor Cyan
    Write-Host "  Select files that fit your Total Size - without going over" -ForegroundColor Cyan
    Write-Host "============================================================" -ForegroundColor Cyan
    Write-Host ""
}

function Show-MainMenu {
    $destDisplay = $script:DestinationPath
    if ([string]::IsNullOrWhiteSpace($destDisplay)) { $destDisplay = "(not set)" }

    $subFolderDisplay = if ($script:IncludeSubFolders) { "Yes" } else { "No" }

    Write-Host "  1. Source Path        : $script:SourcePath"
    Write-Host "  2. Destination Path   : $destDisplay"
    Write-Host "  3. Total Size         : $script:CapacityText  ($(Format-Size $script:CapacityBytes))"
    Write-Host "  4. Extensions         : $script:ExtensionText"
    Write-Host "  5. Include SubFolders : $subFolderDisplay"
    Write-Host "  6. Exclude            : $script:ExcludeText"
    Write-Host "  7. START Preview"
    Write-Host "  8. START"
    Write-Host "  0. Exit"
    Write-Host ""
    $scanScope = if ($script:IncludeSubFolders) {
        "including subfolders"
    } else {
        "top folder only, no subfolders"
    }
    $excludeScope = if ($script:ExcludeList.Count -gt 0) {
        ", excluding: $($script:ExcludeList -join ', ')"
    } else { "" }
    Write-Host "  Scan: $script:ExtensionText in Source, $scanScope$excludeScope." -ForegroundColor DarkGray
    Write-Host ""
}

function Set-SourcePath {
    Write-Host ""
    $inputPath = Normalize-PathInput (Read-Host "Source Path")
    if ([string]::IsNullOrWhiteSpace($inputPath)) {
        Write-Host "Cancelled. Source Path unchanged." -ForegroundColor Yellow
        return
    }
    if (-not (Test-Path -LiteralPath $inputPath -PathType Container)) {
        Write-Host "Folder not found: $inputPath" -ForegroundColor Red
        Write-Host "Source Path unchanged: $script:SourcePath" -ForegroundColor Yellow
        Pause-Screen
        return
    }
    $script:SourcePath = $inputPath
    Clear-Selection
    Write-Host "Source Path set to: $script:SourcePath" -ForegroundColor Green
}

function Set-DestinationPath {
    Write-Host ""
    $inputPath = Normalize-PathInput (Read-Host "Destination Path")
    if ([string]::IsNullOrWhiteSpace($inputPath)) {
        Write-Host "Cancelled. Destination Path unchanged." -ForegroundColor Yellow
        return
    }
    if ((Test-Path -LiteralPath $inputPath) -and
        -not (Test-Path -LiteralPath $inputPath -PathType Container)) {
        Write-Host "That path is a file, not a folder: $inputPath" -ForegroundColor Red
        Pause-Screen
        return
    }
    try {
        if ((Get-PathPrefix $inputPath) -eq (Get-PathPrefix $script:SourcePath)) {
            Write-Host "Destination cannot be the same as Source." -ForegroundColor Red
            Pause-Screen
            return
        }
    }
    catch { }
    $script:DestinationPath = $inputPath
    Clear-Selection
    Write-Host "Destination Path set to: $script:DestinationPath" -ForegroundColor Green
    if (-not (Test-Path -LiteralPath $inputPath -PathType Container)) {
        Write-Host "Note: this folder does not exist yet. It will be created on Copy/Cut." -ForegroundColor Yellow
    }
}

function Set-TotalSize {
    Write-Host ""
    Write-Host "Examples: 500MB, 1GB, 1.8GB, 4.96GB, 1TB  (MB, GB, TB only)"
    $inputSize = Read-Host "Total Size"
    if ([string]::IsNullOrWhiteSpace($inputSize)) {
        Write-Host "Cancelled. Total Size unchanged." -ForegroundColor Yellow
        return
    }
    $bytes = ConvertTo-CapacityBytes $inputSize
    if ($null -eq $bytes) {
        Write-Host "Invalid Total Size: $inputSize" -ForegroundColor Red
        Write-Host "Use a number with MB, GB, or TB. Example: 4.96GB" -ForegroundColor Yellow
        Pause-Screen
        return
    }
    $script:CapacityBytes = $bytes
    $script:CapacityText  = $inputSize.Trim().ToUpperInvariant() -replace '\s+', ''
    Clear-Selection
    Write-Host "Total Size set to: $script:CapacityText ($(Format-Size $script:CapacityBytes))" -ForegroundColor Green
}

function ConvertTo-ExtensionList {
    # Returns an array of extensions like @(".mp4", ".mkv").
    # An empty array means "all files". Returns $null if invalid.
    param([string]$Text)
    if ([string]::IsNullOrWhiteSpace($Text)) { return $null }
    $trimmed = $Text.Trim().ToLowerInvariant()
    if ($trimmed -in @("all", "*", "*.*", "all files")) {
        return ,@()
    }
    $list = @()
    foreach ($token in ($trimmed -split '[,;\s]+')) {
        if ([string]::IsNullOrWhiteSpace($token)) { continue }
        $ext = $token.Trim()
        if ($ext.StartsWith("*")) { $ext = $ext.Substring(1) }
        if (-not $ext.StartsWith(".")) { $ext = "." + $ext }
        if ($ext -notmatch '^\.[a-z0-9][a-z0-9_-]*$') { return $null }
        if ($list -notcontains $ext) { $list += $ext }
    }
    if ($list.Count -eq 0) { return $null }
    return ,$list
}

function Set-ExtensionState {
    param(
        [string[]]$List,
        [string]$Text
    )
    $script:ExtensionList = @($List)
    if ($script:ExtensionList.Count -eq 0) {
        $script:ExtensionText = "All files"
    }
    elseif ([string]::IsNullOrWhiteSpace($Text)) {
        $script:ExtensionText = $script:ExtensionList -join ", "
    }
    else {
        $script:ExtensionText = $Text
    }
    Clear-Selection
    Write-Host "Extensions set to: $script:ExtensionText" -ForegroundColor Green
}

function Set-Extensions {
    while ($true) {
        Write-Host ""
        Write-Host "Extensions (current: $script:ExtensionText)" -ForegroundColor Cyan
        Write-Host "  1. All files"
        Write-Host "  2. Movies  (.mp4, .mkv, .avi, .mov, .wmv, .webm)"
        Write-Host "  3. Music   (.mp3, .flac, .wav, .m4a, .ogg)"
        Write-Host "  4. Images  (.jpg, .jpeg, .png, .gif, .webp, .bmp)"
        Write-Host "  5. Custom extensions"
        Write-Host "  0. Back"
        Write-Host ""
        $choice = Read-Host "Choose Options (0 to 5)"
        if ($null -eq $choice) { return }

        switch ($choice.Trim()) {
            "1" { Set-ExtensionState -List @() -Text "All files"; return }
            "2" {
                Set-ExtensionState -List @(".mp4", ".mkv", ".avi", ".mov", ".wmv", ".webm") `
                    -Text "Movies (.mp4, .mkv, .avi, .mov, .wmv, .webm)"
                return
            }
            "3" {
                Set-ExtensionState -List @(".mp3", ".flac", ".wav", ".m4a", ".ogg") `
                    -Text "Music (.mp3, .flac, .wav, .m4a, .ogg)"
                return
            }
            "4" {
                Set-ExtensionState -List @(".jpg", ".jpeg", ".png", ".gif", ".webp", ".bmp") `
                    -Text "Images (.jpg, .jpeg, .png, .gif, .webp, .bmp)"
                return
            }
            "5" {
                Write-Host ""
                Write-Host "Examples: mp4,mkv   or   .mp4, .mkv   or   *.mp4, *.mkv"
                Write-Host "Type All for all files."
                $inputExt = Read-Host "Extensions"
                if ([string]::IsNullOrWhiteSpace($inputExt)) {
                    Write-Host "Cancelled. Extensions unchanged." -ForegroundColor Yellow
                    return
                }
                $parsed = ConvertTo-ExtensionList $inputExt
                if ($null -eq $parsed) {
                    Write-Host "Invalid extensions: $inputExt" -ForegroundColor Red
                    Write-Host "Example: mp4,mkv" -ForegroundColor Yellow
                    Pause-Screen
                    return
                }
                Set-ExtensionState -List $parsed -Text ""
                return
            }
            "0" { return }
            default {
                Write-Host "Invalid option. Choose 0 to 5." -ForegroundColor Yellow
                Pause-Screen
            }
        }
    }
}


function Set-Exclude {
    Write-Host ""
    Write-Host "Exclude (current: $script:ExcludeText)" -ForegroundColor Cyan
    Write-Host "Comma-separated patterns. Examples:"
    Write-Host "  sample, trailer     file/folder names containing these words"
    Write-Host "  *.srt, *sample*     wildcard patterns"
    Write-Host "  Old, Action\Old     folder/path patterns"
    Write-Host "Type None to clear Exclude. Empty input cancels."
    $inputExclude = Read-Host "Exclude"
    if ([string]::IsNullOrWhiteSpace($inputExclude)) {
        Write-Host "Cancelled. Exclude unchanged." -ForegroundColor Yellow
        return
    }
    if ($inputExclude.Trim().ToLowerInvariant() -in @("none", "clear")) {
        $script:ExcludeList = @()
        $script:ExcludeText = "(none)"
    }
    else {
        $script:ExcludeList = ConvertTo-ExcludeList $inputExclude
        $script:ExcludeText = $script:ExcludeList -join ", "
    }
    Clear-Selection
    Write-Host "Exclude set to: $script:ExcludeText" -ForegroundColor Green
}

function Switch-IncludeSubFolders {
    $script:IncludeSubFolders = -not $script:IncludeSubFolders
    Clear-Selection
    $state = if ($script:IncludeSubFolders) { "Yes" } else { "No" }
    Write-Host ""
    Write-Host "Include SubFolders: $state" -ForegroundColor Green
    if ($script:IncludeSubFolders) {
        Write-Host "Files in subfolders will be included in the scan."
    }
    else {
        Write-Host "Only files directly inside Source Path will be scanned."
    }
}

function Initialize-SubsetSum {
    if ('SubsetSum' -as [type]) { return }
    Add-Type -TypeDefinition @"
using System;
using System.Collections.Generic;

public static class SubsetSum
{
    // Indexes of the subset whose total is as large as possible
    // without exceeding capacityBytes. Sizes are rounded UP to
    // whole units, so the real total can never exceed the limit.
    public static int[] FindBest(long[] sizes, long capacityBytes, long unit)
    {
        int cap = (int)(capacityBytes / unit);
        int n = sizes.Length;
        int[] w = new int[n];
        for (int i = 0; i < n; i++)
            w[i] = (int)((sizes[i] + unit - 1) / unit);

        bool[] dp = new bool[cap + 1];
        dp[0] = true;
        bool[,] keep = new bool[n, cap + 1];

        for (int i = 0; i < n; i++)
        {
            for (int s = cap; s >= w[i]; s--)
            {
                if (!dp[s] && dp[s - w[i]])
                {
                    dp[s] = true;
                    keep[i, s] = true;
                }
            }
        }

        int best = cap;
        while (best > 0 && !dp[best]) best--;

        List<int> selected = new List<int>();
        int remaining = best;
        for (int i = n - 1; i >= 0; i--)
        {
            if (keep[i, remaining])
            {
                selected.Add(i);
                remaining -= w[i];
            }
        }
        selected.Reverse();
        return selected.ToArray();
    }
}
"@
}

function Get-BestSelection {
    if ([string]::IsNullOrWhiteSpace($script:SourcePath) -or
        -not (Test-Path -LiteralPath $script:SourcePath -PathType Container)) {
        Write-Host ""
        Write-Host "Source folder not found: $script:SourcePath" -ForegroundColor Red
        Write-Host "Choose 1 and set a valid Source Path first." -ForegroundColor Yellow
        Pause-Screen
        return $false
    }
    if ($script:CapacityBytes -le 0) {
        Write-Host ""
        Write-Host "Total Size is not set. Choose 3 first." -ForegroundColor Red
        Pause-Screen
        return $false
    }

    $key = "$script:SourcePath|$script:DestinationPath|$script:CapacityBytes|" +
           "$($script:ExtensionList -join ',')|$script:IncludeSubFolders|" +
           "$($script:ExcludeList -join ',')"
    if ($key -eq $script:SelectionKey -and $script:SelectedFiles.Count -gt 0) {
        return $true
    }

    $destinationPrefix = $null
    if (-not [string]::IsNullOrWhiteSpace($script:DestinationPath)) {
        try { $destinationPrefix = Get-PathPrefix $script:DestinationPath }
        catch { $destinationPrefix = $null }
    }

    Write-Host ""
    $scanScope = if ($script:IncludeSubFolders) {
        "including subfolders"
    } else {
        "top folder only"
    }
    Write-Host "Scanning $script:SourcePath ($script:ExtensionText, $scanScope) ..."
    $scanParams = @{
        LiteralPath   = $script:SourcePath
        File          = $true
        ErrorAction   = 'SilentlyContinue'
        ErrorVariable = 'scanErrors'
    }
    if ($script:IncludeSubFolders) { $scanParams.Recurse = $true }
    $scanErrors = $null
    $allMatching = @(Get-ChildItem @scanParams |
        Where-Object {
            $_.Length -gt 0 -and $_.Length -le $script:CapacityBytes -and
            ($script:ExtensionList.Count -eq 0 -or
             $script:ExtensionList -contains $_.Extension.ToLowerInvariant()) -and
            ($null -eq $destinationPrefix -or
             -not $_.FullName.StartsWith($destinationPrefix,
                 [System.StringComparison]::OrdinalIgnoreCase))
        } | Sort-Object Length -Descending)
    $files = @($allMatching |
        Where-Object { -not (Test-ExcludedFile $_ $script:SourcePath $script:ExcludeList) })
    $excludedCount = $allMatching.Count - $files.Count

    if ($null -ne $scanErrors -and $scanErrors.Count -gt 0) {
        Write-Host "Note: $($scanErrors.Count) folder(s) could not be read and were skipped." -ForegroundColor Yellow
    }
    if ($files.Count -eq 0) {
        Write-Host "No matching files found that fit within $script:CapacityText." -ForegroundColor Yellow
        Write-Host "Check Extensions (4), Include SubFolders (5), and Exclude (6) settings." -ForegroundColor Yellow
        Pause-Screen
        return $false
    }

    $excludedNote = if ($excludedCount -gt 0) { " ($excludedCount excluded)" } else { "" }
    Write-Host "Found $($files.Count) candidate file(s)$excludedNote. Calculating best combination ..."
    Initialize-SubsetSum

    $maxUnits = [math]::Floor(80000000 / [math]::Max(1, $files.Count))
    if ($maxUnits -lt 1000) { $maxUnits = 1000 }
    $unit = [int64][math]::Max(65536, [math]::Ceiling($script:CapacityBytes / $maxUnits))

    $sizes   = [long[]]($files | ForEach-Object { [int64]$_.Length })
    $indexes = @([SubsetSum]::FindBest($sizes, $script:CapacityBytes, $unit))
    $script:SelectedFiles = @($indexes | ForEach-Object { $files[$_] })
    $script:SelectionKey  = $key
    $script:SelectedAction = ""

    if ($script:SelectedFiles.Count -eq 0) {
        Write-Host "No combination fits within $script:CapacityText." -ForegroundColor Yellow
        Pause-Screen
        return $false
    }
    return $true
}

function Show-Selection {
    param([string]$Title)

    $totalBytes = ($script:SelectedFiles | Measure-Object Length -Sum).Sum
    $remaining  = $script:CapacityBytes - $totalBytes
    $fillPercent = 0
    if ($script:CapacityBytes -gt 0) {
        $fillPercent = ($totalBytes / $script:CapacityBytes) * 100
    }

    Write-Host ""
    Write-Host $Title -ForegroundColor Cyan
    Write-Host "------------------------------------------------------------"
    $sorted = @($script:SelectedFiles | Sort-Object Length -Descending)
    for ($i = 0; $i -lt $sorted.Count; $i++) {
        $file = $sorted[$i]
        Write-Host ("{0,3}. {1,12}  {2}" -f ($i + 1), (Format-Size $file.Length), $file.Name)
        if ($file.DirectoryName -ne $script:SourcePath) {
            Write-Host ("     {0}" -f $file.DirectoryName) -ForegroundColor DarkGray
        }
    }
    Write-Host "------------------------------------------------------------"
    Write-Host ("Files     : {0}" -f $sorted.Count)
    Write-Host ("Total     : {0}  ({1:N1} MB)" -f (Format-Size $totalBytes), ($totalBytes / 1MB))
    Write-Host ("Limit     : {0}  ({1})" -f $script:CapacityText, (Format-Size $script:CapacityBytes))
    Write-Host ("Remaining : {0:N1} MB unused" -f ($remaining / 1MB))
    Write-Host ("Fill      : {0:N2}%" -f $fillPercent)
}

function Invoke-Preview {
    if (Get-BestSelection) {
        Show-Selection "PREVIEW - Best combination (nothing will be changed)"
        Pause-Screen
    }
}

function Invoke-SelectedAction {
    if ([string]::IsNullOrWhiteSpace($script:SelectedAction)) {
        Write-Host ""
        Write-Host "Choose Copy, Cut, or Delete first (1, 2, or 3)." -ForegroundColor Yellow
        Pause-Screen
        return $false
    }

    $action     = $script:SelectedAction
    $totalBytes = ($script:SelectedFiles | Measure-Object Length -Sum).Sum

    if ($action -ne "Delete") {
        if ([string]::IsNullOrWhiteSpace($script:DestinationPath)) {
            Write-Host ""
            $inputPath = Normalize-PathInput (Read-Host "Destination Path")
            if ([string]::IsNullOrWhiteSpace($inputPath)) {
                Write-Host "Cancelled. No Destination Path." -ForegroundColor Yellow
                Pause-Screen
                return $false
            }
            $script:DestinationPath = $inputPath
        }
        try {
            if ((Get-PathPrefix $script:DestinationPath) -eq (Get-PathPrefix $script:SourcePath)) {
                Write-Host "Destination cannot be the same as Source." -ForegroundColor Red
                Pause-Screen
                return $false
            }
        }
        catch { }

        # Free-space check: Copy always needs space; Cut needs space
        # only when moving to a different drive.
        try {
            $destRoot   = [System.IO.Path]::GetPathRoot(
                [System.IO.Path]::GetFullPath($script:DestinationPath))
            $sourceRoot = [System.IO.Path]::GetPathRoot(
                [System.IO.Path]::GetFullPath($script:SourcePath))
            $needsSpace = ($action -eq "Copy") -or ($destRoot -ne $sourceRoot)
            if ($needsSpace -and -not [string]::IsNullOrEmpty($destRoot)) {
                $drive = New-Object System.IO.DriveInfo($destRoot)
                if ($drive.IsReady -and $drive.AvailableFreeSpace -lt $totalBytes) {
                    Write-Host ("Not enough free space on {0}: {1} free, {2} needed." -f `
                        $destRoot, (Format-Size $drive.AvailableFreeSpace),
                        (Format-Size $totalBytes)) -ForegroundColor Red
                    Pause-Screen
                    return $false
                }
            }
        }
        catch { }
    }

    Write-Host ""
    if ($action -eq "Delete") {
        Write-Host "WARNING: $($script:SelectedFiles.Count) file(s) will be DELETED permanently." -ForegroundColor Red
        $confirm = Read-Host "Type DELETE to confirm"
        if ($confirm -cne "DELETE") {
            Write-Host "Cancelled. Nothing was deleted." -ForegroundColor Yellow
            Pause-Screen
            return $false
        }
    }
    else {
        $verb = if ($action -eq "Copy") { "Copy" } else { "Cut (move)" }
        $confirm = Read-Host "$verb $($script:SelectedFiles.Count) file(s) to '$script:DestinationPath'? (Y/N)"
        if ($confirm -notmatch '^[Yy]') {
            Write-Host "Cancelled. Nothing was changed." -ForegroundColor Yellow
            Pause-Screen
            return $false
        }
        New-Item -ItemType Directory -Path $script:DestinationPath -Force | Out-Null
    }

    $doneFiles   = @()
    $failedFiles = @()
    for ($i = 0; $i -lt $script:SelectedFiles.Count; $i++) {
        $file = $script:SelectedFiles[$i]
        Write-Progress -Activity "$action files" -Status $file.Name `
            -PercentComplete ((($i + 1) / $script:SelectedFiles.Count) * 100)
        try {
            if ($action -eq "Delete") {
                Remove-Item -LiteralPath $file.FullName -Force -ErrorAction Stop
            }
            else {
                $target = Join-Path $script:DestinationPath $file.Name
                if (Test-Path -LiteralPath $target) {
                    $base = [System.IO.Path]::GetFileNameWithoutExtension($file.Name)
                    $ext  = [System.IO.Path]::GetExtension($file.Name)
                    $n = 1
                    do {
                        $target = Join-Path $script:DestinationPath ("{0}_{1}{2}" -f $base, $n, $ext)
                        $n++
                    } while (Test-Path -LiteralPath $target)
                }
                if ($action -eq "Copy") {
                    Copy-Item -LiteralPath $file.FullName -Destination $target -ErrorAction Stop
                }
                else {
                    Move-Item -LiteralPath $file.FullName -Destination $target -ErrorAction Stop
                }
            }
            $doneFiles += $file
        }
        catch {
            $failedFiles += $file
            Write-Host "FAILED: $($file.FullName) - $($_.Exception.Message)" -ForegroundColor Red
        }
    }
    Write-Progress -Activity "$action files" -Completed

    Write-Host ""
    Write-Host "Done. $action succeeded: $($doneFiles.Count), Failed: $($failedFiles.Count)" -ForegroundColor Green
    if ($action -ne "Delete") {
        Write-Host "Destination: $script:DestinationPath"
    }

    # Keep only the failed files selected so they can be retried.
    $script:SelectedFiles  = @($failedFiles)
    $script:SelectionKey   = ""
    $script:SelectedAction = ""
    Pause-Screen
    return $true
}

function Invoke-Start {
    if (-not (Get-BestSelection)) { return }

    while ($true) {
        Clear-Host
        Show-Banner
        Show-Selection "START - Best combination"
        Write-Host ""
        $markCopy   = if ($script:SelectedAction -eq "Copy")   { "  <- selected" } else { "" }
        $markCut    = if ($script:SelectedAction -eq "Cut")    { "  <- selected" } else { "" }
        $markDelete = if ($script:SelectedAction -eq "Delete") { "  <- selected" } else { "" }
        Write-Host "  1. Copy$markCopy"
        Write-Host "  2. Cut$markCut"
        Write-Host "  3. Delete$markDelete"
        Write-Host "  4. Start (Copy/Cut/Del)"
        Write-Host "  0. Back"
        Write-Host ""
        $choice = Read-Host "Choose Options (0 to 4)"
        if ($null -eq $choice) { return }

        switch ($choice.Trim()) {
            "1" { $script:SelectedAction = "Copy" }
            "2" { $script:SelectedAction = "Cut" }
            "3" { $script:SelectedAction = "Delete" }
            "4" {
                if (Invoke-SelectedAction) { return }
            }
            "0" { return }
            default {
                Write-Host "Invalid option. Choose 0 to 4." -ForegroundColor Yellow
                Pause-Screen
            }
        }
    }
}

# ---- Start ----
$initialExtensions = ConvertTo-ExtensionList $Extensions
if ($null -ne $initialExtensions) {
    $script:ExtensionList = @($initialExtensions)
    if ($script:ExtensionList.Count -gt 0) {
        $script:ExtensionText = $script:ExtensionList -join ", "
    }
}
$script:ExcludeList = ConvertTo-ExcludeList $Exclude
if ($script:ExcludeList.Count -gt 0) {
    $script:ExcludeText = $script:ExcludeList -join ", "
}
$initialBytes = ConvertTo-CapacityBytes $TotalSize
if ($null -eq $initialBytes) {
    $script:CapacityBytes = ConvertTo-CapacityBytes "4.96GB"
    $script:CapacityText  = "4.96GB"
}
else {
    $script:CapacityBytes = $initialBytes
    $script:CapacityText  = $TotalSize.Trim().ToUpperInvariant() -replace '\s+', ''
}

while ($true) {
    Clear-Host
    Show-Banner
    Show-MainMenu
    $choice = Read-Host "Choose Options (0 to 8)"
    if ($null -eq $choice) { break }

    switch ($choice.Trim()) {
        "1" { Set-SourcePath }
        "2" { Set-DestinationPath }
        "3" { Set-TotalSize }
        "4" { Set-Extensions }
        "5" { Switch-IncludeSubFolders }
        "6" { Set-Exclude }
        "7" { Invoke-Preview }
        "8" { Invoke-Start }
        "0" {
            Write-Host ""
            Write-Host "Bye." -ForegroundColor Cyan
            return
        }
        default {
            Write-Host "Invalid option. Choose 0 to 8." -ForegroundColor Yellow
            Pause-Screen
        }
    }
}

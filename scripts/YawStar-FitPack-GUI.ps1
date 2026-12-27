<#
.SYNOPSIS
    YawStar FitPack - PowerShell GUI version (Windows only).

.DESCRIPTION
    WinForms GUI built with PowerShell. Selects the combination of
    files whose total size comes as close as possible to the Total
    Size limit WITHOUT going over it, then Copy, Cut, or Delete.

    Total Size accepts MB, GB, or TB only. Examples: 500MB, 1GB,
    1.8GB, 4.96GB, 1TB.

    Exclude accepts comma-separated patterns. Examples:
    sample, trailer, *.srt, Old, Action\Old

    NOTE: This GUI version is Windows only (WinForms). For Linux,
    use the menu version YawStar-FitPack.ps1 with PowerShell 7.

.EXAMPLE
    powershell -STA -ExecutionPolicy Bypass -File .\YawStar-FitPack-GUI.ps1

.EXAMPLE
    Double-click YawStar-FitPack-GUI.bat (same folder) to launch
    without a console window.

.EXAMPLE
    Without the .bat launcher, from the script folder:
    powershell -STA -Command "iex (Get-Content -Raw .\YawStar-FitPack-GUI.ps1)"
#>
[CmdletBinding()]
param(
    [string]$Source = "D:\Movies",
    [string]$Destination = "",
    [string]$TotalSize = "4.96GB",
    [string]$Extensions = "All",
    [string]$Exclude = "",
    [bool]$IncludeSubFolders = $true,
    [switch]$SelfTest
)

$script:AppName      = "YawStar FitPack"
$script:Programmer   = "YawHackka"
$script:Organization = "YawStar"
$script:AppVersion   = "1.0.2.6"
$script:Released     = "2.Jan.2027"
$script:GitHubUrl    = "https://github.com/YawStar/FitPack"
$script:DonateUrl    = "https://yawstardancebox.github.io/donate"

$script:SelectedFiles   = @()
$script:CapacityBytes   = [int64]0
$script:Busy            = $false
$script:CancelRequested = $false
$script:Initializing    = $true

# ------------------------------------------------------------------
# Core logic (shared with the menu version)
# ------------------------------------------------------------------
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

function ConvertTo-CapacityFromParts {
    param([string]$NumberText, [string]$Unit)
    if ([string]::IsNullOrWhiteSpace($NumberText)) { return $null }
    if ($NumberText.Trim() -notmatch '^[0-9]+(?:\.[0-9]+)?$') { return $null }
    if ($Unit -notin @("MB", "GB", "TB")) { return $null }
    return ConvertTo-CapacityBytes "$($NumberText.Trim())$Unit"
}

function ConvertTo-ExtensionList {
    # Empty array = all files. $null = invalid.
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

function Initialize-SubsetSum {
    if ('SubsetSum' -as [type]) { return }
    Add-Type -TypeDefinition @"
using System;
using System.Collections.Generic;

public static class SubsetSum
{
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

if ($SelfTest) {
    $failures = 0
    function Assert-Equal {
        param($Actual, $Expected, [string]$Name)
        if ($Actual -ne $Expected) {
            Write-Host "FAIL: $Name (expected $Expected, got $Actual)" -ForegroundColor Red
            $script:failures++
        } else {
            Write-Host "PASS: $Name" -ForegroundColor Green
        }
    }
    Assert-Equal (ConvertTo-CapacityBytes "4.96GB") ([int64](4.96 * 1GB)) "Parse 4.96GB"
    Assert-Equal (ConvertTo-CapacityBytes "500MB") ([int64](500 * 1MB)) "Parse 500MB"
    Assert-Equal (ConvertTo-CapacityBytes "1TB") ([int64](1TB)) "Parse 1TB"
    Assert-Equal (ConvertTo-CapacityBytes "496") $null "Reject size without unit"
    Assert-Equal (ConvertTo-CapacityFromParts "195" "GB") ([int64](195 * 1GB)) "Capacity from 195 + GB"
    Assert-Equal (ConvertTo-CapacityFromParts "4.96" "GB") ([int64](4.96 * 1GB)) "Capacity from 4.96 + GB"
    Assert-Equal (ConvertTo-CapacityFromParts "abc" "GB") $null "Reject non-numeric size"
    Assert-Equal ((ConvertTo-ExtensionList "mp4,mkv") -join ",") ".mp4,.mkv" "Parse extensions"
    Assert-Equal ((ConvertTo-ExtensionList "All").Count) 0 "All extensions"
    Assert-Equal ((ConvertTo-ExcludeList "sample, *.srt, Old") -join "|") "sample|*.srt|Old" "Parse exclude list"
    $fake1 = [pscustomobject]@{ Name = "Movie.sample.mp4"; FullName = "/tmp/Movies/Action/Movie.sample.mp4" }
    $fake2 = [pscustomobject]@{ Name = "Movie.mp4"; FullName = "/tmp/Movies/Trailer/Movie.mp4" }
    $fake3 = [pscustomobject]@{ Name = "Movie.srt"; FullName = "/tmp/Movies/Movie.srt" }
    $fake4 = [pscustomobject]@{ Name = "Movie.mp4"; FullName = "/tmp/Movies/Action/Movie.mp4" }
    Assert-Equal (Test-ExcludedFile $fake1 "/tmp/Movies" @("sample")) $true "Exclude word in file name"
    Assert-Equal (Test-ExcludedFile $fake2 "/tmp/Movies" @("trailer")) $true "Exclude folder name"
    Assert-Equal (Test-ExcludedFile $fake3 "/tmp/Movies" @("*.srt")) $true "Exclude wildcard extension"
    Assert-Equal (Test-ExcludedFile $fake4 "/tmp/Movies" @("sample", "*.srt")) $false "Keep non-excluded file"
    Initialize-SubsetSum
    $sizes = [long[]]@(180MB, 100MB, 120MB, 90MB, 150MB, 70MB, 60MB)
    $indexes = @([SubsetSum]::FindBest($sizes, [int64](496MB), [int64]65536))
    $total = 0
    foreach ($i in $indexes) { $total += $sizes[$i] }
    Assert-Equal $total ([int64](490MB)) "Subset-sum best total 490MB of 496MB"
    if ($failures -gt 0) { exit 1 }
    Write-Host "All self-tests passed."
    exit 0
}

# ------------------------------------------------------------------
# Platform checks
# ------------------------------------------------------------------
$isWindows = [System.Environment]::OSVersion.Platform -eq [System.PlatformID]::Win32NT
if (-not $isWindows) {
    Write-Host "YawStar FitPack GUI is Windows only (WinForms)." -ForegroundColor Yellow
    Write-Host "On Linux, use the menu version: YawStar-FitPack.ps1"
    return
}

# WinForms needs an STA thread. Relaunch once if needed.
if ([System.Threading.Thread]::CurrentThread.ApartmentState -ne
        [System.Threading.ApartmentState]::STA -and
    [string]::IsNullOrEmpty($env:FITPACK_GUI_RELAUNCHED)) {
    if ([string]::IsNullOrEmpty($PSCommandPath)) {
        # Started with iex (no script file to relaunch).
        Write-Host "YawStar FitPack GUI needs an STA PowerShell." -ForegroundColor Yellow
        Write-Host "Run it like this:"
        Write-Host '  powershell -STA -Command "iex (Get-Content -Raw .\YawStar-FitPack-GUI.ps1)"'
        return
    }
    $env:FITPACK_GUI_RELAUNCHED = "1"
    $argList = @(
        "-STA", "-NoProfile", "-ExecutionPolicy", "Bypass",
        "-WindowStyle", "Hidden",
        "-File", "`"$PSCommandPath`"",
        "-Source", "`"$Source`"",
        "-Destination", "`"$Destination`"",
        "-TotalSize", "`"$TotalSize`"",
        "-Extensions", "`"$Extensions`"",
        "-Exclude", "`"$Exclude`"",
        "-IncludeSubFolders", "`$$IncludeSubFolders"
    )
    Start-Process -FilePath "powershell.exe" -ArgumentList $argList
    return
}

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
[System.Windows.Forms.Application]::EnableVisualStyles()
[System.Windows.Forms.Application]::SetCompatibleTextRenderingDefault($false)

# ------------------------------------------------------------------
# GUI helpers
# ------------------------------------------------------------------
$script:ColorHeader  = [System.Drawing.Color]::FromArgb(28, 36, 48)
$script:ColorAccent  = [System.Drawing.Color]::FromArgb(14, 124, 134)
$script:ColorAccent2 = [System.Drawing.Color]::FromArgb(18, 165, 180)
$script:ColorDanger  = [System.Drawing.Color]::FromArgb(192, 57, 43)
$script:ColorMuted   = [System.Drawing.Color]::FromArgb(90, 100, 115)
$script:FontNormal   = New-Object System.Drawing.Font("Segoe UI", 9.5)
$script:FontBold     = New-Object System.Drawing.Font("Segoe UI", 9.5, [System.Drawing.FontStyle]::Bold)
$script:FontTitle    = New-Object System.Drawing.Font("Segoe UI", 16, [System.Drawing.FontStyle]::Bold)
$script:FontSubtitle = New-Object System.Drawing.Font("Segoe UI", 9)

$script:Theme = "Light"
$script:ThemeSettingsPath = Join-Path $env:APPDATA "YawStar\YawStar FitPack\theme.txt"
try {
    if (Test-Path -LiteralPath $script:ThemeSettingsPath) {
        $savedTheme = (Get-Content -LiteralPath $script:ThemeSettingsPath -Raw).Trim()
        if ($savedTheme -in @("Light", "Dark")) { $script:Theme = $savedTheme }
    }
}
catch { }

function Save-Theme {
    try {
        $folder = Split-Path -Parent $script:ThemeSettingsPath
        New-Item -ItemType Directory -Path $folder -Force | Out-Null
        Set-Content -LiteralPath $script:ThemeSettingsPath -Value $script:Theme -Encoding ASCII
    }
    catch { }
}

function New-ThemeIcon {
    # Draws the Lucide moon/sun outline (24x24 viewBox, white stroke)
    # as a bitmap, since WinForms cannot render SVG directly.
    param([string]$Kind)
    $bitmap = New-Object System.Drawing.Bitmap(38, 38)
    $graphics = [System.Drawing.Graphics]::FromImage($bitmap)
    $pen = New-Object System.Drawing.Pen([System.Drawing.Color]::White, 2)
    $pen.StartCap = [System.Drawing.Drawing2D.LineCap]::Round
    $pen.EndCap = [System.Drawing.Drawing2D.LineCap]::Round
    $pen.LineJoin = [System.Drawing.Drawing2D.LineJoin]::Round
    try {
        $graphics.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
        $graphics.TranslateTransform(6, 6)
        $graphics.ScaleTransform(26 / 24, 26 / 24)
        if ($Kind -eq "Info") {
            # Lucide info: circle cx=12 cy=12 r=10,
            # M12 16v-4, M12 8h.01
            $graphics.DrawEllipse($pen, 2, 2, 20, 20)
            $graphics.DrawLine($pen, [float]12, [float]16, [float]12, [float]12)
            $graphics.DrawLine($pen, [float]12, [float]8, [float]12.01, [float]8)
        }
        elseif ($Kind -eq "Sun") {
            $graphics.DrawEllipse($pen, 8, 8, 8, 8)
            $rays = @(
                @(12, 2, 12, 4), @(12, 20, 12, 22),
                @(4.93, 4.93, 6.34, 6.34), @(17.66, 17.66, 19.07, 19.07),
                @(2, 12, 4, 12), @(20, 12, 22, 12),
                @(6.34, 17.66, 4.93, 19.07), @(19.07, 4.93, 17.66, 6.34)
            )
            foreach ($ray in $rays) {
                $graphics.DrawLine($pen,
                    [float]$ray[0], [float]$ray[1], [float]$ray[2], [float]$ray[3])
            }
        }
        else {
            # Exact Lucide moon path:
            # M20.985 12.486 a9 9 0 1 1-9.473-9.472
            # c.405-.022.617.46.402.803 a6 6 0 0 0 8.268 8.268
            # c.344-.215.825-.004.803.401
            $path = New-Object System.Drawing.Drawing2D.GraphicsPath
            try {
                # Outer arc: circle center (12,12), r=9,
                # from (20.985,12.486) around through bottom/left
                # to (11.512,3.014).
                $path.AddArc([float]3, [float]3, [float]18, [float]18,
                    [float]3.1, [float]263.8)
                $path.AddBezier(
                    [float]11.512, [float]3.014,
                    [float]11.917, [float]2.992,
                    [float]12.129, [float]3.474,
                    [float]11.914, [float]3.817)
                # Inner arc: circle center (17,7), r=6,
                # from (11.914,3.817) through left/bottom
                # to (20.182,12.085).
                $path.AddArc([float]11, [float]1, [float]12, [float]12,
                    [float]-148, [float]-154)
                $path.AddBezier(
                    [float]20.182, [float]12.085,
                    [float]20.526, [float]11.870,
                    [float]21.007, [float]12.081,
                    [float]20.985, [float]12.486)
                $graphics.DrawPath($pen, $path)
            }
            finally { $path.Dispose() }
        }
    }
    finally {
        $pen.Dispose()
        $graphics.Dispose()
    }
    return $bitmap
}

function Get-ThemeColors {
    if ($script:Theme -eq "Dark") {
        return @{
            Background = [System.Drawing.Color]::FromArgb(18, 24, 32)
            Header     = [System.Drawing.Color]::FromArgb(16, 22, 30)
            Surface    = [System.Drawing.Color]::FromArgb(30, 39, 50)
            Input      = [System.Drawing.Color]::FromArgb(24, 32, 42)
            Text       = [System.Drawing.Color]::FromArgb(235, 240, 245)
            Muted      = [System.Drawing.Color]::FromArgb(160, 175, 190)
            Border     = [System.Drawing.Color]::FromArgb(61, 75, 97)
            Accent     = [System.Drawing.Color]::FromArgb(18, 165, 180)
            Danger     = [System.Drawing.Color]::FromArgb(255, 120, 110)
        }
    }
    return @{
        Background = [System.Drawing.Color]::FromArgb(240, 242, 245)
        Header     = [System.Drawing.Color]::FromArgb(28, 36, 48)
        Surface    = [System.Drawing.Color]::White
        Input      = [System.Drawing.Color]::White
        Text       = [System.Drawing.Color]::FromArgb(30, 36, 48)
        Muted      = [System.Drawing.Color]::FromArgb(90, 100, 115)
        Border     = [System.Drawing.Color]::FromArgb(180, 190, 200)
        Accent     = [System.Drawing.Color]::FromArgb(14, 124, 134)
        Danger     = [System.Drawing.Color]::FromArgb(192, 57, 43)
    }
}

function Apply-Theme {
    $colors = Get-ThemeColors
    $script:Form.BackColor = $colors.Background
    if ($null -ne $script:HeaderPanel) {
        $script:HeaderPanel.BackColor = $colors.Header
    }
    foreach ($label in $script:RowLabels) {
        $label.ForeColor = $colors.Text
        $label.BackColor = $colors.Background
    }
    foreach ($box in @($script:SourceBox, $script:DestinationBox,
                       $script:TotalSizeBox, $script:CustomExtensionBox,
                       $script:ExcludeBox)) {
        $box.BackColor = $colors.Input
        $box.ForeColor = $colors.Text
        $box.BorderStyle = [System.Windows.Forms.BorderStyle]::FixedSingle
    }
    foreach ($combo in @($script:ExtensionCombo, $script:TotalSizeUnitCombo)) {
        $combo.BackColor = $colors.Input
        $combo.ForeColor = $colors.Text
        $combo.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat
    }
    $script:SubFolderCheck.BackColor = $colors.Background
    $script:SubFolderCheck.ForeColor = $colors.Text
    foreach ($button in $script:SurfaceButtons) {
        $button.BackColor = $colors.Surface
        $button.ForeColor = $colors.Text
        $button.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat
        $button.FlatAppearance.BorderColor = $colors.Border
        $button.FlatAppearance.BorderSize = 1
    }
    $script:DeleteButton.ForeColor = $colors.Danger
    $script:PreviewButton.BackColor = $colors.Accent
    $script:PreviewButton.ForeColor = [System.Drawing.Color]::White
    foreach ($button in @($script:AboutButton, $script:ThemeButton)) {
        if ($null -ne $button) {
            $button.BackColor = $colors.Header
            $button.ForeColor = [System.Drawing.Color]::White
            $button.FlatAppearance.BorderColor = $script:ColorAccent2
        }
    }
    $script:SummaryLabel.ForeColor = $colors.Text
    $script:SummaryLabel.BackColor = $colors.Background
    foreach ($label in $script:MutedLabels) {
        $label.ForeColor = $colors.Muted
        $label.BackColor = $colors.Background
    }
    $script:ListView.BackColor = $colors.Input
    $script:ListView.ForeColor = $colors.Text
    $script:ListView.BorderStyle = [System.Windows.Forms.BorderStyle]::FixedSingle

    # Light mode shows the moon (switch to Dark), and vice versa.
    if ($script:Theme -eq "Dark") {
        $script:ThemeButton.Image = $script:SunIcon
        $script:ToolTip.SetToolTip($script:ThemeButton, "Light Mode")
    }
    else {
        $script:ThemeButton.Image = $script:MoonIcon
        $script:ToolTip.SetToolTip($script:ThemeButton, "Dark Mode")
    }
    $script:Form.Refresh()
}

function New-GuiControl {
    param(
        [string]$Type,
        [int]$X, [int]$Y, [int]$Width, [int]$Height,
        [string]$Text = ""
    )
    $control = New-Object $Type
    $control.Location = New-Object System.Drawing.Point($X, $Y)
    if ($Width -gt 0 -and $Height -gt 0) {
        $control.Size = New-Object System.Drawing.Size($Width, $Height)
    }
    if ($Text -ne "") { $control.Text = $Text }
    $control.Font = $script:FontNormal
    return $control
}

function Set-Status {
    param([string]$Text)
    $script:StatusLabel.Text = $Text
    $script:StatusLabel.Refresh()
}

function Show-Message {
    param(
        [string]$Text,
        [string]$Title = "YawStar FitPack",
        [string]$Buttons = "OK",
        [string]$Icon = "Information"
    )
    return [System.Windows.Forms.MessageBox]::Show(
        $script:Form, $Text, $Title,
        [System.Windows.Forms.MessageBoxButtons]::$Buttons,
        [System.Windows.Forms.MessageBoxIcon]::$Icon)
}

function Clear-GuiSelection {
    if ($script:Initializing) { return }
    $script:SelectedFiles = @()
    $script:CapacityBytes = [int64]0
    if ($null -ne $script:ListView) { $script:ListView.Items.Clear() }
    if ($null -ne $script:SummaryLabel) {
        $script:SummaryLabel.Text = "No selection yet. Press START Preview."
    }
    foreach ($button in @($script:CopyButton, $script:CutButton, $script:DeleteButton)) {
        if ($null -ne $button) { $button.Enabled = $false }
    }
    if ($null -ne $script:ProgressBar) { $script:ProgressBar.Value = 0 }
}

function Set-Busy {
    param([bool]$Busy)
    $script:Busy = $Busy
    foreach ($control in $script:InputControls) {
        $control.Enabled = -not $Busy
    }
    if ($null -ne $script:CustomExtensionBox -and $null -ne $script:ExtensionCombo) {
        $script:CustomExtensionBox.Enabled =
            (-not $Busy) -and ($script:ExtensionCombo.SelectedIndex -eq 4)
    }
    $script:CancelButton.Enabled = $Busy
    $hasSelection = $script:SelectedFiles.Count -gt 0
    foreach ($button in @($script:CopyButton, $script:CutButton, $script:DeleteButton)) {
        $button.Enabled = (-not $Busy) -and $hasSelection
    }
    $script:Form.Cursor = if ($Busy) {
        [System.Windows.Forms.Cursors]::WaitCursor
    } else {
        [System.Windows.Forms.Cursors]::Default
    }
    [System.Windows.Forms.Application]::DoEvents()
}

function Get-GuiExtensionList {
    switch ($script:ExtensionCombo.SelectedIndex) {
        0 { return ,@() }
        1 { return ,@(".mp4", ".mkv", ".avi", ".mov", ".wmv", ".webm") }
        2 { return ,@(".mp3", ".flac", ".wav", ".m4a", ".ogg") }
        3 { return ,@(".jpg", ".jpeg", ".png", ".gif", ".webp", ".bmp") }
        4 { return ConvertTo-ExtensionList $script:CustomExtensionBox.Text }
    }
    return ,@()
}


function Show-AboutGui {
    $about = New-Object System.Windows.Forms.Form
    $about.Text = "About $script:AppName"
    $about.Size = New-Object System.Drawing.Size(480, 400)
    $about.FormBorderStyle = [System.Windows.Forms.FormBorderStyle]::FixedDialog
    $about.StartPosition = [System.Windows.Forms.FormStartPosition]::CenterParent
    $about.MinimizeBox = $false
    $about.MaximizeBox = $false
    $about.ShowInTaskbar = $false
    $about.Font = $script:FontNormal
    try { $about.Icon = $script:Form.Icon } catch { }

    $aboutHeader = New-Object System.Windows.Forms.Panel
    $aboutHeader.Dock = [System.Windows.Forms.DockStyle]::Top
    $aboutHeader.Height = 72
    $aboutHeader.BackColor = $script:ColorHeader
    $about.Controls.Add($aboutHeader)

    $aboutTitle = New-GuiControl "System.Windows.Forms.Label" 16 10 420 30 $script:AppName
    $aboutTitle.Font = $script:FontTitle
    $aboutTitle.ForeColor = [System.Drawing.Color]::White
    $aboutHeader.Controls.Add($aboutTitle)

    $aboutSubtitle = New-GuiControl "System.Windows.Forms.Label" 18 44 420 20 `
        "Select files that fit your Total Size"
    $aboutSubtitle.Font = $script:FontSubtitle
    $aboutSubtitle.ForeColor = [System.Drawing.Color]::FromArgb(170, 200, 210)
    $aboutHeader.Controls.Add($aboutSubtitle)

    $rows = @(
        @("Programmer",   $script:Programmer),
        @("Organization", $script:Organization),
        @("Version",      $script:AppVersion),
        @("Released",     $script:Released)
    )
    $y = 92
    foreach ($row in $rows) {
        $nameLabel = New-GuiControl "System.Windows.Forms.Label" 24 $y 130 24 $row[0]
        $nameLabel.Font = $script:FontBold
        $nameLabel.TextAlign = [System.Drawing.ContentAlignment]::MiddleRight
        $about.Controls.Add($nameLabel)
        $valueLabel = New-GuiControl "System.Windows.Forms.Label" 166 $y 280 24 $row[1]
        $about.Controls.Add($valueLabel)
        $y += 32
    }

    $githubLabel = New-GuiControl "System.Windows.Forms.Label" 24 $y 130 24 "GitHub"
    $githubLabel.Font = $script:FontBold
    $githubLabel.TextAlign = [System.Drawing.ContentAlignment]::MiddleRight
    $about.Controls.Add($githubLabel)
    $githubLink = New-GuiControl "System.Windows.Forms.LinkLabel" 166 ($y + 2) 290 24 $script:GitHubUrl
    $githubLink.LinkColor = $script:ColorAccent
    $githubLink.Add_LinkClicked({ Start-Process $script:GitHubUrl })
    $about.Controls.Add($githubLink)
    $y += 32

    $donateLabel = New-GuiControl "System.Windows.Forms.Label" 24 $y 130 24 "Donate"
    $donateLabel.Font = $script:FontBold
    $donateLabel.TextAlign = [System.Drawing.ContentAlignment]::MiddleRight
    $about.Controls.Add($donateLabel)
    $donateLink = New-GuiControl "System.Windows.Forms.LinkLabel" 166 ($y + 2) 290 24 $script:DonateUrl
    $donateLink.LinkColor = $script:ColorAccent
    $donateLink.Add_LinkClicked({ Start-Process $script:DonateUrl })
    $about.Controls.Add($donateLink)

    $closeButton = New-GuiControl "System.Windows.Forms.Button" 356 316 92 34 "Close"
    $closeButton.DialogResult = [System.Windows.Forms.DialogResult]::OK
    $about.Controls.Add($closeButton)
    $about.AcceptButton = $closeButton
    $about.CancelButton = $closeButton

    $aboutColors = Get-ThemeColors
    $about.BackColor = $aboutColors.Background
    $aboutHeader.BackColor = $aboutColors.Header
    foreach ($control in $about.Controls) {
        if ($control -is [System.Windows.Forms.Label] -and
            $control -isnot [System.Windows.Forms.LinkLabel]) {
            $control.ForeColor = $aboutColors.Text
            $control.BackColor = $aboutColors.Background
        }
    }
    $githubLink.LinkColor = $aboutColors.Accent
    $githubLink.BackColor = $aboutColors.Background
    $donateLink.LinkColor = $aboutColors.Accent
    $donateLink.BackColor = $aboutColors.Background
    $closeButton.BackColor = $aboutColors.Surface
    $closeButton.ForeColor = $aboutColors.Text
    $closeButton.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat
    $closeButton.FlatAppearance.BorderColor = $aboutColors.Border
    $closeButton.FlatAppearance.BorderSize = 1

    try { [void]$about.ShowDialog($script:Form) }
    finally { $about.Dispose() }
}

function Invoke-PreviewGui {
    $sourcePath = $script:SourceBox.Text.Trim().Trim('"')
    if ([string]::IsNullOrWhiteSpace($sourcePath) -or
        -not (Test-Path -LiteralPath $sourcePath -PathType Container)) {
        [void](Show-Message "Source folder not found:`n$sourcePath" -Icon "Warning")
        return
    }
    $totalSizeText = "$($script:TotalSizeBox.Text.Trim()) $($script:TotalSizeUnitCombo.SelectedItem)"
    $capacity = ConvertTo-CapacityFromParts $script:TotalSizeBox.Text `
        ([string]$script:TotalSizeUnitCombo.SelectedItem)
    if ($null -eq $capacity) {
        [void](Show-Message "Invalid Total Size: $totalSizeText`n`nEnter a number and choose MB, GB, or TB. Example: 4.96 GB" -Icon "Warning")
        return
    }
    $extensionList = Get-GuiExtensionList
    if ($null -eq $extensionList) {
        [void](Show-Message "Invalid custom extensions: $($script:CustomExtensionBox.Text)`n`nExample: mp4,mkv" -Icon "Warning")
        return
    }
    $excludeList = ConvertTo-ExcludeList $script:ExcludeBox.Text

    $destinationPath = $script:DestinationBox.Text.Trim().Trim('"')
    $destinationPrefix = $null
    if (-not [string]::IsNullOrWhiteSpace($destinationPath)) {
        try { $destinationPrefix = Get-PathPrefix $destinationPath }
        catch { $destinationPrefix = $null }
    }

    Set-Busy $true
    try {
        $scopeText = if ($script:SubFolderCheck.Checked) { "including subfolders" } else { "top folder only" }
        Set-Status "Scanning $sourcePath ($scopeText) ..."

        $scanParams = @{
            LiteralPath   = $sourcePath
            File          = $true
            ErrorAction   = 'SilentlyContinue'
            ErrorVariable = 'scanErrors'
        }
        if ($script:SubFolderCheck.Checked) { $scanParams.Recurse = $true }
        $scanErrors = $null
        $allMatching = @(Get-ChildItem @scanParams |
            Where-Object {
                $_.Length -gt 0 -and $_.Length -le $capacity -and
                ($extensionList.Count -eq 0 -or
                 $extensionList -contains $_.Extension.ToLowerInvariant()) -and
                ($null -eq $destinationPrefix -or
                 -not $_.FullName.StartsWith($destinationPrefix,
                     [System.StringComparison]::OrdinalIgnoreCase))
            } | Sort-Object Length -Descending)
        $files = @($allMatching |
            Where-Object { -not (Test-ExcludedFile $_ $sourcePath $excludeList) })
        $excludedCount = $allMatching.Count - $files.Count

        if ($files.Count -eq 0) {
            Clear-GuiSelection
            Set-Status "No matching files found."
            [void](Show-Message "No matching files found that fit within $totalSizeText.`n`nCheck Extensions, Exclude, and Include SubFolders settings." -Icon "Warning")
            return
        }

        Set-Status "Found $($files.Count) candidate file(s). Calculating best combination ..."
        Initialize-SubsetSum
        $maxUnits = [math]::Floor(80000000 / [math]::Max(1, $files.Count))
        if ($maxUnits -lt 1000) { $maxUnits = 1000 }
        $unit = [int64][math]::Max(65536, [math]::Ceiling($capacity / $maxUnits))
        $sizes   = [long[]]($files | ForEach-Object { [int64]$_.Length })
        $indexes = @([SubsetSum]::FindBest($sizes, $capacity, $unit))
        $script:SelectedFiles = @($indexes | ForEach-Object { $files[$_] } |
            Sort-Object Length -Descending)
        $script:CapacityBytes = $capacity

        $script:ListView.BeginUpdate()
        try {
            $script:ListView.Items.Clear()
            for ($i = 0; $i -lt $script:SelectedFiles.Count; $i++) {
                $file = $script:SelectedFiles[$i]
                $item = New-Object System.Windows.Forms.ListViewItem([string]($i + 1))
                [void]$item.SubItems.Add((Format-Size $file.Length))
                [void]$item.SubItems.Add($file.Name)
                [void]$item.SubItems.Add($file.DirectoryName)
                $item.Tag = $file.FullName
                [void]$script:ListView.Items.Add($item)
            }
        }
        finally { $script:ListView.EndUpdate() }

        $totalBytes = ($script:SelectedFiles | Measure-Object Length -Sum).Sum
        $remaining  = $capacity - $totalBytes
        $fill = ($totalBytes / $capacity) * 100
        $script:SummaryLabel.Text =
            "Files: $($script:SelectedFiles.Count)    Total: $(Format-Size $totalBytes)    " +
            "Limit: $(Format-Size $capacity)    Remaining: $([math]::Round($remaining / 1MB, 1)) MB    " +
            "Fill: $([math]::Round($fill, 2))%"
        $note = ""
        if ($excludedCount -gt 0) {
            $note += " ($excludedCount file(s) excluded)"
        }
        if ($null -ne $scanErrors -and $scanErrors.Count -gt 0) {
            $note += " ($($scanErrors.Count) folder(s) could not be read)"
        }
        Set-Status "Preview ready. Choose Copy, Cut, or Delete.$note"
        $script:ProgressBar.Value = 0
    }
    catch {
        [void](Show-Message "Preview failed:`n$($_.Exception.Message)" -Icon "Error")
        Set-Status "Preview failed."
    }
    finally {
        Set-Busy $false
    }
}

function Copy-FileWithProgress {
    # Returns bytes copied, or -1 if cancelled.
    param(
        [string]$SourceFile,
        [string]$TargetFile,
        [int64]$CompletedBefore,
        [int64]$TotalBytes,
        [string]$ActionName,
        [string]$FileName
    )
    $inStream  = [System.IO.File]::OpenRead($SourceFile)
    $outStream = [System.IO.File]::Create($TargetFile)
    $buffer = New-Object byte[] (1024 * 1024)
    $copied = [int64]0
    try {
        while (($read = $inStream.Read($buffer, 0, $buffer.Length)) -gt 0) {
            if ($script:CancelRequested) {
                $outStream.Dispose(); $inStream.Dispose()
                Remove-Item -LiteralPath $TargetFile -Force -ErrorAction SilentlyContinue
                return [int64](-1)
            }
            $outStream.Write($buffer, 0, $read)
            $copied += $read
            if ($TotalBytes -gt 0) {
                $percent = [int]((($CompletedBefore + $copied) / $TotalBytes) * 100)
                if ($percent -gt 100) { $percent = 100 }
                $script:ProgressBar.Value = $percent
            }
            Set-Status "$ActionName $FileName ... $(Format-Size ($CompletedBefore + $copied)) / $(Format-Size $TotalBytes)"
            [System.Windows.Forms.Application]::DoEvents()
        }
    }
    finally {
        if ($null -ne $outStream) { $outStream.Dispose() }
        if ($null -ne $inStream)  { $inStream.Dispose() }
    }
    return $copied
}

function Invoke-ActionGui {
    param([string]$Action)

    if ($script:SelectedFiles.Count -eq 0) {
        [void](Show-Message "Press START Preview first." -Icon "Warning")
        return
    }
    $sourcePath      = $script:SourceBox.Text.Trim().Trim('"')
    $destinationPath = $script:DestinationBox.Text.Trim().Trim('"')
    $totalBytes = ($script:SelectedFiles | Measure-Object Length -Sum).Sum

    if ($Action -ne "Delete") {
        if ([string]::IsNullOrWhiteSpace($destinationPath)) {
            [void](Show-Message "Destination Path is empty." -Icon "Warning")
            return
        }
        try {
            if ((Get-PathPrefix $destinationPath) -eq (Get-PathPrefix $sourcePath)) {
                [void](Show-Message "Destination cannot be the same as Source." -Icon "Warning")
                return
            }
        }
        catch { }
        try {
            $destRoot   = [System.IO.Path]::GetPathRoot([System.IO.Path]::GetFullPath($destinationPath))
            $sourceRoot = [System.IO.Path]::GetPathRoot([System.IO.Path]::GetFullPath($sourcePath))
            $needsSpace = ($Action -eq "Copy") -or ($destRoot -ne $sourceRoot)
            if ($needsSpace -and -not [string]::IsNullOrEmpty($destRoot)) {
                $drive = New-Object System.IO.DriveInfo($destRoot)
                if ($drive.IsReady -and $drive.AvailableFreeSpace -lt $totalBytes) {
                    [void](Show-Message "Not enough free space on $destRoot`n`nFree: $(Format-Size $drive.AvailableFreeSpace)`nNeeded: $(Format-Size $totalBytes)" -Icon "Warning")
                    return
                }
            }
        }
        catch { }
    }

    if ($Action -eq "Delete") {
        $result = Show-Message `
            "Delete $($script:SelectedFiles.Count) file(s) permanently?`n`nTotal: $(Format-Size $totalBytes)`nThis cannot be undone." `
            -Title "Confirm Delete" -Buttons "YesNo" -Icon "Warning"
    }
    else {
        $verb = if ($Action -eq "Copy") { "Copy" } else { "Cut (move)" }
        $result = Show-Message `
            "$verb $($script:SelectedFiles.Count) file(s) to:`n$destinationPath`n`nTotal: $(Format-Size $totalBytes)" `
            -Title "Confirm $Action" -Buttons "YesNo" -Icon "Question"
    }
    if ($result -ne [System.Windows.Forms.DialogResult]::Yes) { return }

    if ($Action -ne "Delete") {
        New-Item -ItemType Directory -Path $destinationPath -Force | Out-Null
    }

    $script:CancelRequested = $false
    Set-Busy $true
    $done = 0
    $failed = @()
    $completedBytes = [int64]0
    $cancelled = $false
    try {
        foreach ($file in $script:SelectedFiles) {
            if ($script:CancelRequested) { $cancelled = $true; break }
            try {
                if ($Action -eq "Delete") {
                    Set-Status "Deleting $($file.Name) ..."
                    [System.Windows.Forms.Application]::DoEvents()
                    Remove-Item -LiteralPath $file.FullName -Force -ErrorAction Stop
                    $completedBytes += $file.Length
                }
                else {
                    $target = Join-Path $destinationPath $file.Name
                    if (Test-Path -LiteralPath $target) {
                        $base = [System.IO.Path]::GetFileNameWithoutExtension($file.Name)
                        $ext  = [System.IO.Path]::GetExtension($file.Name)
                        $n = 1
                        do {
                            $target = Join-Path $destinationPath ("{0}_{1}{2}" -f $base, $n, $ext)
                            $n++
                        } while (Test-Path -LiteralPath $target)
                    }
                    $destRoot   = [System.IO.Path]::GetPathRoot([System.IO.Path]::GetFullPath($destinationPath))
                    $sourceRoot = [System.IO.Path]::GetPathRoot([System.IO.Path]::GetFullPath($sourcePath))
                    if ($Action -eq "Cut" -and $destRoot -eq $sourceRoot) {
                        Set-Status "Moving $($file.Name) ..."
                        [System.Windows.Forms.Application]::DoEvents()
                        Move-Item -LiteralPath $file.FullName -Destination $target -ErrorAction Stop
                        $completedBytes += $file.Length
                    }
                    else {
                        $copied = Copy-FileWithProgress -SourceFile $file.FullName `
                            -TargetFile $target -CompletedBefore $completedBytes `
                            -TotalBytes $totalBytes -ActionName $Action -FileName $file.Name
                        if ($copied -lt 0) { $cancelled = $true; break }
                        $completedBytes += $copied
                        if ($Action -eq "Cut") {
                            Remove-Item -LiteralPath $file.FullName -Force -ErrorAction Stop
                        }
                    }
                }
                $done++
                if ($totalBytes -gt 0) {
                    $script:ProgressBar.Value = [int](($completedBytes / $totalBytes) * 100)
                }
                [System.Windows.Forms.Application]::DoEvents()
            }
            catch {
                $failed += "$($file.Name): $($_.Exception.Message)"
            }
        }
    }
    finally {
        Set-Busy $false
    }

    if ($cancelled) {
        Set-Status "Cancelled. Done: $done, Failed: $($failed.Count)"
        [void](Show-Message "Cancelled.`n`nDone: $done`nFailed: $($failed.Count)" -Icon "Warning")
    }
    elseif ($failed.Count -gt 0) {
        Set-Status "Done with errors. Done: $done, Failed: $($failed.Count)"
        $detail = ($failed | Select-Object -First 10) -join "`n"
        [void](Show-Message "Done: $done`nFailed: $($failed.Count)`n`n$detail" -Icon "Warning")
    }
    else {
        $script:ProgressBar.Value = 100
        Set-Status "Done. $Action succeeded: $done file(s)."
        [void](Show-Message "Done.`n`n$Action succeeded: $done file(s).")
    }

    # Clear the selection so the same action is not repeated by accident.
    $script:Initializing = $false
    Clear-GuiSelection
    $script:SummaryLabel.Text = "Done. Press START Preview to scan again."
}

# ------------------------------------------------------------------
# Build the form
# ------------------------------------------------------------------
$form = New-Object System.Windows.Forms.Form
$form.Text = "YawStar FitPack"
$form.Size = New-Object System.Drawing.Size(840, 660)
$form.MinimumSize = New-Object System.Drawing.Size(840, 660)
$form.StartPosition = [System.Windows.Forms.FormStartPosition]::CenterScreen
$form.Font = $script:FontNormal
$form.AutoScaleMode = [System.Windows.Forms.AutoScaleMode]::Dpi
$script:Form = $form
try {
    $form.Icon = [System.Drawing.Icon]::ExtractAssociatedIcon(
        (Get-Process -Id $PID).Path)
}
catch { }

# Header
$header = New-Object System.Windows.Forms.Panel
$header.Dock = [System.Windows.Forms.DockStyle]::Top
$header.Height = 66
$header.BackColor = $script:ColorHeader
$form.Controls.Add($header)
$script:HeaderPanel = $header

$titleLabel = New-GuiControl "System.Windows.Forms.Label" 12 8 420 30 "YawStar FitPack"
$titleLabel.Font = $script:FontTitle
$titleLabel.ForeColor = [System.Drawing.Color]::White
$header.Controls.Add($titleLabel)

$subtitleLabel = New-GuiControl "System.Windows.Forms.Label" 14 40 460 20 `
    "Select files that fit your Total Size"
$subtitleLabel.Font = $script:FontSubtitle
$subtitleLabel.ForeColor = [System.Drawing.Color]::FromArgb(170, 200, 210)
$header.Controls.Add($subtitleLabel)

$aboutButton = New-GuiControl "System.Windows.Forms.Button" 770 14 38 38 ""
$aboutButton.Image = New-ThemeIcon "Info"
$aboutButton.ImageAlign = [System.Drawing.ContentAlignment]::MiddleCenter
$aboutButton.ForeColor = [System.Drawing.Color]::White
$aboutButton.BackColor = $script:ColorHeader
$aboutButton.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat
$aboutButton.FlatAppearance.BorderColor = $script:ColorAccent2
$aboutButton.FlatAppearance.BorderSize = 1
$aboutButton.Anchor = [System.Windows.Forms.AnchorStyles]"Top, Right"
$aboutButton.Cursor = [System.Windows.Forms.Cursors]::Hand
$header.Controls.Add($aboutButton)
$script:AboutButton = $aboutButton

$themeButton = New-GuiControl "System.Windows.Forms.Button" 724 14 38 38 ""
$themeButton.BackColor = $script:ColorHeader
$themeButton.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat
$themeButton.FlatAppearance.BorderColor = $script:ColorAccent2
$themeButton.FlatAppearance.BorderSize = 1
$themeButton.Anchor = [System.Windows.Forms.AnchorStyles]"Top, Right"
$themeButton.Cursor = [System.Windows.Forms.Cursors]::Hand
$themeButton.ImageAlign = [System.Drawing.ContentAlignment]::MiddleCenter
$header.Controls.Add($themeButton)
$script:ThemeButton = $themeButton
$script:MoonIcon = New-ThemeIcon "Moon"
$script:SunIcon = New-ThemeIcon "Sun"

$toolTip = New-Object System.Windows.Forms.ToolTip
$toolTip.SetToolTip($aboutButton, "About")
$script:ToolTip = $toolTip

# Input rows (absolute layout with anchors for resizing)
$labelX = 10; $labelW = 128; $inputX = 146; $browseW = 92
$inputW = 566

$script:RowLabels = @()
function New-RowLabel {
    param([int]$Y, [string]$Text)
    $label = New-GuiControl "System.Windows.Forms.Label" $labelX $Y $labelW 26 $Text
    $label.TextAlign = [System.Drawing.ContentAlignment]::MiddleRight
    $label.Font = $script:FontBold
    $form.Controls.Add($label)
    $script:RowLabels += $label
    return $label
}

# Source
[void](New-RowLabel 84 "Source Path:")
$sourceBox = New-GuiControl "System.Windows.Forms.TextBox" $inputX 84 $inputW 26 $Source
$sourceBox.Anchor = [System.Windows.Forms.AnchorStyles]"Top, Left, Right"
$form.Controls.Add($sourceBox)
$script:SourceBox = $sourceBox

$sourceBrowse = New-GuiControl "System.Windows.Forms.Button" ($inputX + $inputW + 8) 83 $browseW 28 "Browse..."
$sourceBrowse.Anchor = [System.Windows.Forms.AnchorStyles]"Top, Right"
$form.Controls.Add($sourceBrowse)

# Destination
[void](New-RowLabel 122 "Destination Path:")
$destBox = New-GuiControl "System.Windows.Forms.TextBox" $inputX 122 $inputW 26 $Destination
$destBox.Anchor = [System.Windows.Forms.AnchorStyles]"Top, Left, Right"
$form.Controls.Add($destBox)
$script:DestinationBox = $destBox

$destBrowse = New-GuiControl "System.Windows.Forms.Button" ($inputX + $inputW + 8) 121 $browseW 28 "Browse..."
$destBrowse.Anchor = [System.Windows.Forms.AnchorStyles]"Top, Right"
$form.Controls.Add($destBrowse)

# Total Size
[void](New-RowLabel 160 "Total Size:")
$totalSizeBox = New-GuiControl "System.Windows.Forms.TextBox" $inputX 160 110 26 "4.96"
$form.Controls.Add($totalSizeBox)
$script:TotalSizeBox = $totalSizeBox

$totalSizeUnitCombo = New-GuiControl "System.Windows.Forms.ComboBox" ($inputX + 118) 160 72 26
$totalSizeUnitCombo.DropDownStyle = [System.Windows.Forms.ComboBoxStyle]::DropDownList
[void]$totalSizeUnitCombo.Items.Add("MB")
[void]$totalSizeUnitCombo.Items.Add("GB")
[void]$totalSizeUnitCombo.Items.Add("TB")
$totalSizeUnitCombo.SelectedIndex = 1
$form.Controls.Add($totalSizeUnitCombo)
$script:TotalSizeUnitCombo = $totalSizeUnitCombo

$sizeHint = New-GuiControl "System.Windows.Forms.Label" ($inputX + 198) 162 420 22 `
    "Example: 500 MB, 1.8 GB, 4.96 GB, 1 TB"
$sizeHint.ForeColor = $script:ColorMuted
$form.Controls.Add($sizeHint)

# Extensions
[void](New-RowLabel 198 "Extensions:")
$extensionCombo = New-GuiControl "System.Windows.Forms.ComboBox" $inputX 198 300 26
$extensionCombo.DropDownStyle = [System.Windows.Forms.ComboBoxStyle]::DropDownList
[void]$extensionCombo.Items.Add("All files")
[void]$extensionCombo.Items.Add("Movies (.mp4, .mkv, .avi, .mov, .wmv, .webm)")
[void]$extensionCombo.Items.Add("Music (.mp3, .flac, .wav, .m4a, .ogg)")
[void]$extensionCombo.Items.Add("Images (.jpg, .jpeg, .png, .gif, .webp, .bmp)")
[void]$extensionCombo.Items.Add("Custom extensions")
$extensionCombo.SelectedIndex = 0
$form.Controls.Add($extensionCombo)
$script:ExtensionCombo = $extensionCombo

$customExtBox = New-GuiControl "System.Windows.Forms.TextBox" ($inputX + 308) 198 170 26 ""
$customExtBox.Enabled = $false
$form.Controls.Add($customExtBox)
$script:CustomExtensionBox = $customExtBox

$customHint = New-GuiControl "System.Windows.Forms.Label" ($inputX + 486) 200 180 22 "Example: mp4,mkv"
$customHint.ForeColor = $script:ColorMuted
$form.Controls.Add($customHint)

# Exclude
[void](New-RowLabel 236 "Exclude:")
$excludeBox = New-GuiControl "System.Windows.Forms.TextBox" $inputX 236 430 26 $Exclude
$form.Controls.Add($excludeBox)
$script:ExcludeBox = $excludeBox

$excludeHint = New-GuiControl "System.Windows.Forms.Label" ($inputX + 440) 238 226 22 `
    "Example: sample, *.srt, Old"
$excludeHint.ForeColor = $script:ColorMuted
$form.Controls.Add($excludeHint)

# Include SubFolders
$subFolderCheck = New-GuiControl "System.Windows.Forms.CheckBox" $inputX 272 260 26 `
    "Include SubFolders"
$subFolderCheck.Checked = $IncludeSubFolders
$form.Controls.Add($subFolderCheck)
$script:SubFolderCheck = $subFolderCheck

# Buttons
$previewButton = New-GuiControl "System.Windows.Forms.Button" $inputX 310 170 36 "START Preview"
$previewButton.BackColor = $script:ColorAccent
$previewButton.ForeColor = [System.Drawing.Color]::White
$previewButton.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat
$previewButton.FlatAppearance.BorderSize = 0
$previewButton.Font = $script:FontBold
$form.Controls.Add($previewButton)
$script:PreviewButton = $previewButton
$form.AcceptButton = $previewButton

$copyButton = New-GuiControl "System.Windows.Forms.Button" ($inputX + 178) 310 110 36 "Copy"
$copyButton.Enabled = $false
$form.Controls.Add($copyButton)
$script:CopyButton = $copyButton

$cutButton = New-GuiControl "System.Windows.Forms.Button" ($inputX + 296) 310 110 36 "Cut"
$cutButton.Enabled = $false
$form.Controls.Add($cutButton)
$script:CutButton = $cutButton

$deleteButton = New-GuiControl "System.Windows.Forms.Button" ($inputX + 414) 310 110 36 "Delete"
$deleteButton.Enabled = $false
$deleteButton.ForeColor = $script:ColorDanger
$form.Controls.Add($deleteButton)
$script:DeleteButton = $deleteButton

$cancelButton = New-GuiControl "System.Windows.Forms.Button" ($inputX + 532) 310 110 36 "Cancel"
$cancelButton.Enabled = $false
$form.Controls.Add($cancelButton)
$script:CancelButton = $cancelButton

# Summary
$summaryLabel = New-GuiControl "System.Windows.Forms.Label" 10 358 802 24 `
    "No selection yet. Press START Preview."
$summaryLabel.Font = $script:FontBold
$summaryLabel.Anchor = [System.Windows.Forms.AnchorStyles]"Top, Left, Right"
$form.Controls.Add($summaryLabel)
$script:SummaryLabel = $summaryLabel

# File list
$listView = New-GuiControl "System.Windows.Forms.ListView" 10 386 802 162
$listView.View = [System.Windows.Forms.View]::Details
$listView.FullRowSelect = $true
$listView.GridLines = $true
$listView.HideSelection = $false
$listView.Anchor = [System.Windows.Forms.AnchorStyles]"Top, Bottom, Left, Right"
[void]$listView.Columns.Add("#", 40)
[void]$listView.Columns.Add("Size", 100)
[void]$listView.Columns.Add("File Name", 340)
[void]$listView.Columns.Add("Folder", 300)
$form.Controls.Add($listView)
$script:ListView = $listView

# Progress + status
$progressBar = New-GuiControl "System.Windows.Forms.ProgressBar" 10 560 802 18
$progressBar.Minimum = 0
$progressBar.Maximum = 100
$progressBar.Anchor = [System.Windows.Forms.AnchorStyles]"Bottom, Left, Right"
$form.Controls.Add($progressBar)
$script:ProgressBar = $progressBar

$statusLabel = New-GuiControl "System.Windows.Forms.Label" 10 586 802 22 "Ready."
$statusLabel.ForeColor = $script:ColorMuted
$statusLabel.Anchor = [System.Windows.Forms.AnchorStyles]"Bottom, Left, Right"
$form.Controls.Add($statusLabel)
$script:StatusLabel = $statusLabel

$script:InputControls = @(
    $sourceBox, $sourceBrowse, $destBox, $destBrowse,
    $totalSizeBox, $totalSizeUnitCombo, $extensionCombo, $customExtBox, $excludeBox,
    $subFolderCheck, $previewButton, $aboutButton, $themeButton
)

$script:MutedLabels = @($sizeHint, $customHint, $excludeHint, $statusLabel)
$script:SurfaceButtons = @(
    $sourceBrowse, $destBrowse, $copyButton, $cutButton,
    $deleteButton, $cancelButton
)

# ------------------------------------------------------------------
# Events
# ------------------------------------------------------------------
$sourceBrowse.Add_Click({
    $dialog = New-Object System.Windows.Forms.FolderBrowserDialog
    $dialog.Description = "Select Source folder"
    if (-not [string]::IsNullOrWhiteSpace($script:SourceBox.Text) -and
        (Test-Path -LiteralPath $script:SourceBox.Text.Trim() -PathType Container)) {
        $dialog.SelectedPath = $script:SourceBox.Text.Trim()
    }
    if ($dialog.ShowDialog($script:Form) -eq [System.Windows.Forms.DialogResult]::OK) {
        $script:SourceBox.Text = $dialog.SelectedPath
    }
    $dialog.Dispose()
})

$destBrowse.Add_Click({
    $dialog = New-Object System.Windows.Forms.FolderBrowserDialog
    $dialog.Description = "Select Destination folder"
    if (-not [string]::IsNullOrWhiteSpace($script:DestinationBox.Text) -and
        (Test-Path -LiteralPath $script:DestinationBox.Text.Trim() -PathType Container)) {
        $dialog.SelectedPath = $script:DestinationBox.Text.Trim()
    }
    if ($dialog.ShowDialog($script:Form) -eq [System.Windows.Forms.DialogResult]::OK) {
        $script:DestinationBox.Text = $dialog.SelectedPath
    }
    $dialog.Dispose()
})

foreach ($box in @($sourceBox, $destBox)) {
    $box.AllowDrop = $true
    $box.Add_DragEnter({
        param($sender, $e)
        if ($e.Data.GetDataPresent([System.Windows.Forms.DataFormats]::FileDrop)) {
            $e.Effect = [System.Windows.Forms.DragDropEffects]::Copy
        }
    })
    $box.Add_DragDrop({
        param($sender, $e)
        $paths = $e.Data.GetData([System.Windows.Forms.DataFormats]::FileDrop)
        if ($null -ne $paths -and $paths.Count -gt 0) {
            $path = $paths[0]
            if (Test-Path -LiteralPath $path -PathType Leaf) {
                $path = Split-Path -Parent $path
            }
            $sender.Text = $path
        }
    })
}

foreach ($box in @($sourceBox, $destBox, $totalSizeBox, $customExtBox, $excludeBox)) {
    $box.Add_TextChanged({ Clear-GuiSelection })
}
$totalSizeUnitCombo.Add_SelectedIndexChanged({ Clear-GuiSelection })
$totalSizeBox.Add_KeyPress({
    param($sender, $e)
    if (-not [char]::IsDigit($e.KeyChar) -and $e.KeyChar -ne '.' -and
        -not [char]::IsControl($e.KeyChar)) {
        $e.Handled = $true
    }
})
$extensionCombo.Add_SelectedIndexChanged({
    $script:CustomExtensionBox.Enabled =
        ($script:ExtensionCombo.SelectedIndex -eq 4) -and (-not $script:Busy)
    Clear-GuiSelection
})
$subFolderCheck.Add_CheckedChanged({ Clear-GuiSelection })

$aboutButton.Add_Click({ Show-AboutGui })
$themeButton.Add_Click({
    $script:Theme = if ($script:Theme -eq "Dark") { "Light" } else { "Dark" }
    Apply-Theme
    Save-Theme
})
$previewButton.Add_Click({ Invoke-PreviewGui })
$copyButton.Add_Click({ Invoke-ActionGui "Copy" })
$cutButton.Add_Click({ Invoke-ActionGui "Cut" })
$deleteButton.Add_Click({ Invoke-ActionGui "Delete" })
$cancelButton.Add_Click({
    $script:CancelRequested = $true
    Set-Status "Cancelling ..."
})

$listView.Add_DoubleClick({
    if ($script:ListView.SelectedItems.Count -gt 0) {
        $path = $script:ListView.SelectedItems[0].Tag
        if (-not [string]::IsNullOrEmpty($path) -and (Test-Path -LiteralPath $path)) {
            Start-Process -FilePath "explorer.exe" -ArgumentList "/select,`"$path`""
        }
    }
})

$form.Add_FormClosing({
    param($sender, $e)
    if ($script:Busy) {
        $e.Cancel = $true
        Set-Status "Please wait, or press Cancel first."
    }
})

# Initial Total Size parameter (for example 4.96GB)
if ($TotalSize.Trim() -match '^([0-9]+(?:\.[0-9]+)?)\s*(MB|GB|TB)$') {
    $totalSizeBox.Text = $Matches[1]
    $totalSizeUnitCombo.SelectedItem = $Matches[2].ToUpperInvariant()
}

# Initial extensions parameter
$initialExtensions = ConvertTo-ExtensionList $Extensions
if ($null -ne $initialExtensions -and $initialExtensions.Count -gt 0) {
    $extensionCombo.SelectedIndex = 4
    $customExtBox.Text = ($initialExtensions -join ",").Replace(".", "")
    $customExtBox.Enabled = $true
}

Apply-Theme
$script:Initializing = $false

try {
    [void]$form.ShowDialog()
}
catch {
    try {
        [void][System.Windows.Forms.MessageBox]::Show(
            "YawStar FitPack GUI failed to start:`n$($_.Exception.Message)",
            "YawStar FitPack",
            [System.Windows.Forms.MessageBoxButtons]::OK,
            [System.Windows.Forms.MessageBoxIcon]::Error)
    }
    catch {
        Write-Host "YawStar FitPack GUI failed to start: $($_.Exception.Message)" -ForegroundColor Red
    }
}
finally {
    $form.Dispose()
}

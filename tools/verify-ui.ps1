<#
.SYNOPSIS
    Automated verification of the AppDesign checklist on the second display.
    Tests themes (light, dark, contrast), animation/transparency off, 100%/150%/200% scaling,
    very light and gray accent colors, keyboard-only navigation, Settings page, and
    re-clicking a popup while it is still opening (V3).
.PARAMETER Exe
    Path to almanac.exe or almanac-debug.exe (defaults to build/almanac-debug.exe).
.PARAMETER Display
    1-based display index to place the test window on (defaults to 2, the secondary display).
.PARAMETER KeepShots
    Keep captured PNG screenshots in build/verify-ui/shots (kept by default).
#>
[CmdletBinding()]
param(
    [string] $Exe = "$PSScriptRoot/../build/almanac-debug.exe",
    [int] $Display = 2,
    [switch] $KeepShots = $true
)

$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
Add-Type -AssemblyName UIAutomationClient
Add-Type -AssemblyName UIAutomationTypes

if (-not ('AlmanacTestWin32' -as [type])) {
    Add-Type -TypeDefinition @"
using System;
using System.Runtime.InteropServices;
public static class AlmanacTestWin32 {
    [StructLayout(LayoutKind.Sequential)]
    public struct RECT { public int Left, Top, Right, Bottom; }

    [DllImport("user32.dll", SetLastError = true)]
    public static extern bool SetWindowPos(IntPtr hWnd, IntPtr hWndInsertAfter, int X, int Y, int cx, int cy, uint uFlags);

    [DllImport("user32.dll", SetLastError = true)]
    public static extern bool GetWindowRect(IntPtr hWnd, out RECT lpRect);

    [DllImport("user32.dll", SetLastError = true)]
    public static extern bool PostMessageW(IntPtr hWnd, uint Msg, IntPtr wParam, IntPtr lParam);

    [DllImport("user32.dll", SetLastError = true)]
    public static extern IntPtr SendMessageTimeoutW(IntPtr hWnd, uint Msg, IntPtr wParam, IntPtr lParam, uint fuFlags, uint uTimeout, out IntPtr lpdwResult);

    [DllImport("user32.dll")]
    public static extern uint GetDpiForWindow(IntPtr hWnd);

    [DllImport("user32.dll")]
    public static extern bool IsWindowVisible(IntPtr hWnd);

    [DllImport("user32.dll")]
    public static extern bool IsZoomed(IntPtr hWnd);

    [DllImport("user32.dll")]
    public static extern bool ShowWindow(IntPtr hWnd, int nCmdShow);

    [DllImport("user32.dll")]
    public static extern bool SetProcessDpiAwarenessContext(IntPtr value);
}
"@
}
[void][AlmanacTestWin32]::SetProcessDpiAwarenessContext([IntPtr](-4)) # PER_MONITOR_AWARE_V2

$root = Split-Path $PSScriptRoot
$Exe = (Resolve-Path $Exe).Path
$screens = [System.Windows.Forms.Screen]::AllScreens
if ($Display -gt $screens.Count) {
    throw "Requested display $Display, but only $($screens.Count) display(s) are connected."
}
$targetScreen = if ($Display -eq 2) {
    ($screens | Where-Object { -not $_.Primary } | Select-Object -First 1)
} else {
    $screens[$Display - 1]
}
if (-not $targetScreen) { $targetScreen = $screens[$Display - 1] }
$primaryScreen = $screens | Where-Object { $_.Primary } | Select-Object -First 1

$work = "$root/build/verify-ui"
$shots = "$work/shots"
$data = "$work/data"
Remove-Item $work -Recurse -Force -ErrorAction Ignore
New-Item -ItemType Directory -Force $shots | Out-Null
Copy-Item "$root/examples/data" $data -Recurse

Write-Host "Using display $($targetScreen.DeviceName) ($($targetScreen.Bounds.X),$($targetScreen.Bounds.Y) $($targetScreen.Bounds.Width)x$($targetScreen.Bounds.Height))" -ForegroundColor Cyan

$results = [System.Collections.Generic.List[object]]::new()
$failures = [System.Collections.Generic.List[string]]::new()

function Record-Check([string] $Name, [bool] $Ok, [string] $Detail) {
    $results.Add([pscustomobject]@{ Check = $Name; Status = $(if ($Ok) { 'PASS' } else { 'FAIL' }); Detail = $Detail })
    $color = if ($Ok) { 'Green' } else { 'Red' }
    Write-Host ("[{0}] {1} - {2}" -f $(if ($Ok) { 'PASS' } else { 'FAIL' }), $Name, $Detail) -ForegroundColor $color
    if (-not $Ok) { $failures.Add("${Name}: $Detail") }
}

function Start-Almanac([string] $Look) {
    $argList = @('--hidden', '--folder', "`"$data`"")
    if ($Look) { $argList += @('--look', $Look) }
    $proc = Start-Process $Exe -ArgumentList $argList -PassThru
    $deadline = (Get-Date).AddSeconds(8)
    while ((Get-Date) -lt $deadline) {
        $proc.Refresh()
        if ($proc.HasExited) { throw "Almanac exited early ($($proc.ExitCode)) for --look $Look" }
        if ($proc.MainWindowHandle -ne [IntPtr]::Zero -and [AlmanacTestWin32]::IsWindowVisible($proc.MainWindowHandle)) {
            break
        }
        Start-Sleep -Milliseconds 50
    }
    if ($proc.MainWindowHandle -eq [IntPtr]::Zero) { throw "No window handle for --look $Look" }
    Move-ToScreen $proc.MainWindowHandle $targetScreen
    Start-Sleep -Milliseconds 350
    return $proc
}

function Move-ToScreen([IntPtr] $Hwnd, $Screen) {
    if ([AlmanacTestWin32]::IsZoomed($Hwnd)) { [void][AlmanacTestWin32]::ShowWindow($Hwnd, 4) } # SW_SHOWNOACTIVATE
    $wa = $Screen.WorkingArea
    $w = [Math]::Min(1160, $wa.Width - 20)
    $h = [Math]::Min(660, $wa.Height - 20)
    $x = $wa.X + [int](($wa.Width - $w) / 2)
    $y = $wa.Y + [int](($wa.Height - $h) / 2)
    # SWP_NOACTIVATE (0x0010) | SWP_NOZORDER (0x0004); set twice so WM_DPICHANGED does not leave it oversized
    [void][AlmanacTestWin32]::SetWindowPos($Hwnd, [IntPtr]::Zero, $x, $y, $w, $h, 0x0014)
    Start-Sleep -Milliseconds 80
    [void][AlmanacTestWin32]::SetWindowPos($Hwnd, [IntPtr]::Zero, $x, $y, $w, $h, 0x0014)
}

function Assert-Responsive([IntPtr] $Hwnd) {
    $res = [IntPtr]::Zero
    $ok = [AlmanacTestWin32]::SendMessageTimeoutW($Hwnd, 0, [IntPtr]::Zero, [IntPtr]::Zero, 2, 2000, [ref]$res)
    return $ok -ne [IntPtr]::Zero
}

function Capture-Window([IntPtr] $Hwnd, [string] $Name) {
    $rect = New-Object AlmanacTestWin32+RECT
    [void][AlmanacTestWin32]::GetWindowRect($Hwnd, [ref]$rect)
    $w = [Math]::Max(1, $rect.Right - $rect.Left)
    $h = [Math]::Max(1, $rect.Bottom - $rect.Top)
    $bmp = New-Object System.Drawing.Bitmap($w, $h)
    $gfx = [System.Drawing.Graphics]::FromImage($bmp)
    try {
        $gfx.CopyFromScreen($rect.Left, $rect.Top, 0, 0, (New-Object System.Drawing.Size($w, $h)))
        $path = Join-Path $shots "$Name.png"
        $bmp.Save($path, [System.Drawing.Imaging.ImageFormat]::Png)
        # Sample interior pixels (skip 16px border / titlebar) to compute average luminance and variance
        $sum = 0.0; $sum2 = 0.0; $n = 0
        $stepX = [Math]::Max(1, [int]($w / 40))
        $stepY = [Math]::Max(1, [int]($h / 30))
        for ($y = 48; $y -lt $h - 16; $y += $stepY) {
            for ($x = 16; $x -lt $w - 16; $x += $stepX) {
                $c = $bmp.GetPixel($x, $y)
                $lum = (0.2126 * $c.R + 0.7152 * $c.G + 0.0722 * $c.B) / 255.0
                $sum += $lum; $sum2 += $lum * $lum; $n++
            }
        }
        $mean = if ($n -gt 0) { $sum / $n } else { 0 }
        $var = if ($n -gt 0) { ($sum2 / $n) - ($mean * $mean) } else { 0 }
        return [pscustomobject]@{ Path = $path; Width = $w; Height = $h; MeanLum = $mean; Variance = $var; Rect = $rect }
    } finally {
        $gfx.Dispose()
        $bmp.Dispose()
    }
}

function Get-UiaChildren([IntPtr] $Hwnd) {
    $rootEl = [System.Windows.Automation.AutomationElement]::FromHandle($Hwnd)
    $all = $rootEl.FindAll([System.Windows.Automation.TreeScope]::Children, [System.Windows.Automation.Condition]::TrueCondition)
    $list = [System.Collections.Generic.List[object]]::new()
    for ($i = 0; $i -lt $all.Count; $i++) { $list.Add($all[$i]) }
    return $list
}

function Find-UiaByName([IntPtr] $Hwnd, [string] $Name) {
    $children = Get-UiaChildren $Hwnd
    return $children | Where-Object { $_.Current.Name -eq $Name } | Select-Object -First 1
}

function Send-Key([IntPtr] $Hwnd, [int] $Vk) {
    [void][AlmanacTestWin32]::PostMessageW($Hwnd, 0x0100, [IntPtr]$Vk, [IntPtr]::Zero) # WM_KEYDOWN
    [void][AlmanacTestWin32]::PostMessageW($Hwnd, 0x0101, [IntPtr]$Vk, [IntPtr]::Zero) # WM_KEYUP
}

function Stop-Almanac($Proc) {
    if ($Proc -and -not $Proc.HasExited) {
        $Proc.Kill()
        $Proc.WaitForExit(3000) | Out-Null
    }
}

# ---- 1. Themes, effects off, scaling (100%, 150%, 200%), light & gray accents
$cases = @(
    @{ Name = 'theme-light';          Look = 'light' }
    @{ Name = 'theme-dark';           Look = 'dark' }
    @{ Name = 'theme-contrast';       Look = 'contrast' }
    @{ Name = 'still-opaque-light';   Look = 'light,still,opaque' }
    @{ Name = 'still-opaque-dark';    Look = 'dark,still,opaque' }
    @{ Name = 'scale-100';            Look = 'light,scale=1.0' }
    @{ Name = 'scale-150';            Look = 'light,scale=1.5' }
    @{ Name = 'scale-200';            Look = 'light,scale=2.0' }
    @{ Name = 'accent-light-on-light';Look = 'light,accent=FFF8D0' }
    @{ Name = 'accent-light-on-dark'; Look = 'dark,accent=FFF8D0' }
    @{ Name = 'accent-gray-on-light'; Look = 'light,accent=808080' }
    @{ Name = 'accent-gray-on-dark';  Look = 'dark,accent=808080' }
)

$lums = @{}
foreach ($c in $cases) {
    $proc = $null
    try {
        $proc = Start-Almanac $c.Look
        $hwnd = $proc.MainWindowHandle
        $resp = Assert-Responsive $hwnd
        $shot = Capture-Window $hwnd $c.Name
        $children = Get-UiaChildren $hwnd
        $hasSettings = ($children | Where-Object { $_.Current.Name -eq 'Settings' }).Count -gt 0
        $hasToday = ($children | Where-Object { $_.Current.Name -eq 'Today' }).Count -gt 0
        $onDisplay2 = $shot.Rect.Left -ge ($targetScreen.Bounds.X - 20) -and $shot.Rect.Right -le ($targetScreen.Bounds.Right + 20)
        $lums[$c.Name] = $shot.MeanLum
        $ok = $resp -and $hasSettings -and $hasToday -and $onDisplay2 -and ($shot.Variance -gt 0.0001)
        Record-Check $c.Name $ok ("lum={0:n3} var={1:n5} uia={2} rect={3},{4} {5}x{6}" -f $shot.MeanLum, $shot.Variance, $children.Count, $shot.Rect.Left, $shot.Rect.Top, $shot.Width, $shot.Height)
    } finally {
        Stop-Almanac $proc
    }
}

# Verify light theme is visibly brighter than dark and contrast themes
$themeOrderOk = ($lums['theme-light'] -gt ($lums['theme-dark'] + 0.3)) -and ($lums['theme-light'] -gt ($lums['theme-contrast'] + 0.3))
Record-Check 'theme-luminance-separation' $themeOrderOk ("light={0:n3}, dark={1:n3}, contrast={2:n3}" -f $lums['theme-light'], $lums['theme-dark'], $lums['theme-contrast'])

# ---- 2. Keyboard-only navigation, Settings page, and monitor switching
$proc = $null
try {
    $proc = Start-Almanac 'light'
    $hwnd = $proc.MainWindowHandle

    # Keyboard-only: Tab, switch views D/W/M/A/T, open New event (N), cancel (Esc)
    foreach ($vk in @(0x09, 0x09, 0x44, 0x57, 0x4D, 0x41, 0x54)) {
        Send-Key $hwnd $vk
        Start-Sleep -Milliseconds 120
    }
    Send-Key $hwnd 0x4E # N -> New event popup
    Start-Sleep -Milliseconds 250
    $saveBtn = Find-UiaByName $hwnd 'Save'
    Send-Key $hwnd 0x1B # Esc -> close popup
    Start-Sleep -Milliseconds 250
    $saveAfterEsc = Find-UiaByName $hwnd 'Save'
    Record-Check 'keyboard-only-navigation' ($null -ne $saveBtn -and $null -eq $saveAfterEsc) "New event opened via N and closed via Esc"

    # Settings page via UIA InvokePattern
    $settingsBtn = Find-UiaByName $hwnd 'Settings'
    $settingsOk = $false
    $settingsDetail = 'Settings button not found'
    if ($settingsBtn) {
        $settingsBtn.GetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern).Invoke()
        Start-Sleep -Milliseconds 300
        $shot = Capture-Window $hwnd 'settings-page'
        $names = (Get-UiaChildren $hwnd) | ForEach-Object { $_.Current.Name }
        $expected = @('Back to calendar', 'Open folder', 'Choose folder', 'Import .ics', 'Start with Windows', 'PC name', 'Show finished to-dos', 'US holidays', 'Mexican holidays', 'Light', 'Dark', 'Nord', 'Mocha', 'Acrylic', 'Mica', 'Glass', 'Transparency', 'System accent', 'Accent blue')
        $missing = $expected | Where-Object { $_ -notin $names }
        $settingsOk = ($missing.Count -eq 0) -and ($shot.Variance -gt 0.0001)
        $settingsDetail = if ($missing.Count -eq 0) { "All $($expected.Count) controls exposed via UIA" } else { "Missing: $($missing -join ', ')" }
        Send-Key $hwnd 0x1B # Esc -> back to calendar
        Start-Sleep -Milliseconds 200
        $backAfterEsc = Find-UiaByName $hwnd 'Back to calendar'
        if ($null -ne $backAfterEsc) { $settingsOk = $false; $settingsDetail += '; Esc did not close Settings' }
    }
    Record-Check 'settings-page-uia' $settingsOk $settingsDetail

    # Clicked again while still opening (V3): invoke New event twice 40 ms apart mid-animation
    $newBtn = Find-UiaByName $hwnd 'New event (N)'
    $reclickOk = $false
    if ($newBtn) {
        $inv = $newBtn.GetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern)
        $inv.Invoke()
        Start-Sleep -Milliseconds 40
        $inv.Invoke()
        Start-Sleep -Milliseconds 400
        $reclickOk = (Assert-Responsive $hwnd) -and ($null -eq (Find-UiaByName $hwnd 'Save'))
    }
    Record-Check 'reclick-while-opening-V3' $reclickOk "Popup reversed cleanly when clicked again mid-open"

    # Moving between Display 1 and Display 2
    Move-ToScreen $hwnd $primaryScreen
    Start-Sleep -Milliseconds 200
    Move-ToScreen $hwnd $targetScreen
    Start-Sleep -Milliseconds 250
    $movedShot = Capture-Window $hwnd 'moved-back-display2'
    $moveOk = (Assert-Responsive $hwnd) -and ($movedShot.Variance -gt 0.0001)
    Record-Check 'move-between-displays' $moveOk ("dpi={0} lum={1:n3}" -f [AlmanacTestWin32]::GetDpiForWindow($hwnd), $movedShot.MeanLum)
} finally {
    Stop-Almanac $proc
}

if (-not $KeepShots) { Remove-Item $shots -Recurse -Force -ErrorAction Ignore }
Write-Host ""
Write-Host "Screenshots saved in: $shots" -ForegroundColor Cyan
if ($failures.Count -gt 0) {
    throw "UI verification failed ($($failures.Count)): $($failures -join '; ')"
}
Write-Host "==> All $($results.Count) AppDesign UI checks passed on $($targetScreen.DeviceName)" -ForegroundColor Green

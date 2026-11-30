# ChromeWindows.psm1 - finding, hiding and showing Chrome's windows (user32 P/Invoke),
# and checking for the Claude extension's native helper.

$script:TitleSuffix = 'Google Chrome'
$script:WindowClass = 'Chrome_WidgetWin_1'

function Initialize-ChromeWindows {
    param([string]$TitleSuffix = 'Google Chrome')

    $script:TitleSuffix = $TitleSuffix
    if ('CkWin' -as [type]) { return }

    Add-Type -TypeDefinition @'
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
using System.Text;

public static class CkWin {
    delegate bool EnumProc(IntPtr h, IntPtr l);
    [DllImport("user32.dll")] static extern bool EnumWindows(EnumProc cb, IntPtr l);
    [DllImport("user32.dll")] public static extern bool IsWindow(IntPtr h);
    [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
    [DllImport("user32.dll")] public static extern bool IsIconic(IntPtr h);
    [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int cmd);
    [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int GetClassName(IntPtr h, StringBuilder s, int n);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int GetWindowText(IntPtr h, StringBuilder s, int n);
    [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
    [DllImport("user32.dll")] static extern IntPtr GetWindow(IntPtr h, uint cmd);

    public static int PidOf(IntPtr h) { uint p; GetWindowThreadProcessId(h, out p); return (int)p; }
    public static string ClassOf(IntPtr h) { var s = new StringBuilder(256); GetClassName(h, s, 256); return s.ToString(); }
    public static string TitleOf(IntPtr h) { var s = new StringBuilder(512); GetWindowText(h, s, 512); return s.ToString(); }

    // Top-level, unowned windows of one class, either the visible ones or the hidden ones.
    public static long[] TopLevel(string cls, bool visible) {
        var found = new List<long>();
        EnumWindows((h, l) => {
            if (IsWindowVisible(h) == visible && GetWindow(h, 4) == IntPtr.Zero && ClassOf(h) == cls) found.Add(h.ToInt64());
            return true;
        }, IntPtr.Zero);
        return found.ToArray();
    }
}
'@
}

function Get-ChromeExe {
    param([string]$Configured)

    if ($Configured -and (Test-Path $Configured)) { return $Configured }
    foreach ($key in 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\App Paths\chrome.exe',
                     'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\App Paths\chrome.exe') {
        $p = (Get-ItemProperty -Path $key -ErrorAction SilentlyContinue).'(default)'
        if ($p -and (Test-Path $p)) { return $p }
    }
    return $null
}

function Get-ChromePids {
    return @(Get-Process -Name chrome -ErrorAction SilentlyContinue | ForEach-Object { $_.Id })
}

function Get-ChromeWindows {
    <#
    .SYNOPSIS
        Handles of Chrome's browser windows: the shown ones, or with -Hidden the hidden ones.
        A browser window is a top-level Chrome window whose title ends with the configured suffix.
    #>
    param([switch]$Hidden)

    $pids = @(Get-ChromePids)
    if (-not $pids.Count) { return @() }
    $all = [CkWin]::TopLevel($script:WindowClass, -not $Hidden)
    return @($all | Where-Object {
        $h = [IntPtr]$_
        ($pids -contains [CkWin]::PidOf($h)) -and [CkWin]::TitleOf($h).EndsWith($script:TitleSuffix)
    })
}

function Hide-ChromeWindows {
    param([long[]]$Handles = @())
    foreach ($h in $Handles) { [void][CkWin]::ShowWindow([IntPtr]$h, 0) }   # SW_HIDE
}

function Show-ChromeWindows {
    param([long[]]$Handles = @())
    foreach ($h in $Handles) {
        $p = [IntPtr]$h
        if (-not [CkWin]::IsWindow($p)) { continue }
        [void][CkWin]::ShowWindow($p, 5)                                     # SW_SHOW
        if ([CkWin]::IsIconic($p)) { [void][CkWin]::ShowWindow($p, 9) }      # SW_RESTORE
        [void][CkWin]::SetForegroundWindow($p)
    }
}

function Test-ClaudeHost {
    <#
    .SYNOPSIS
        True when the Claude extension's native helper is running, which is how the extension
        talks to Claude on this PC.
    #>
    param([string]$Pattern = 'Claude-NativeHost')

    $hosts = @(Get-CimInstance Win32_Process -Filter "Name='chrome-native-host.exe'" -ErrorAction SilentlyContinue |
        Where-Object { "$($_.ExecutablePath) $($_.CommandLine)" -match [regex]::Escape($Pattern) })
    return $hosts.Count -gt 0
}

Export-ModuleMember -Function Initialize-ChromeWindows, Get-ChromeExe, Get-ChromePids, Get-ChromeWindows, Hide-ChromeWindows, Show-ChromeWindows, Test-ClaudeHost

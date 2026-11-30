#Requires -Version 7.0
<#
.SYNOPSIS
    Keeps Google Chrome running with its windows hidden, behind an icon in the system tray.
.DESCRIPTION
    Chrome exits when its last window closes, which disconnects the Claude extension. chromekeeper
    starts Chrome when it is not running, hides the window it opens, and puts an icon by the clock
    to bring Chrome back. With no switch it runs the keeper itself (normally started hidden at
    sign-in by run-hidden.vbs).
.PARAMETER Install
    Start the keeper now and at every sign-in (a per-user Run entry; no administrator rights).
.PARAMETER Uninstall
    Stop the keeper, show any hidden Chrome windows and remove the sign-in entry.
.PARAMETER Status
    Show whether the keeper, Chrome and the Claude extension helper are running.
.PARAMETER Version
    Print the tool version and exit.
#>
param(
    [switch]$Install,
    [switch]$Uninstall,
    [switch]$Status,
    [switch]$Version
)

# Single source of truth for the tool version (Semantic Versioning 2.0.0, https://semver.org/).
$Script:ChromekeeperVersion = '0.1.0'

$ErrorActionPreference = 'Stop'

if ($Version) {
    Write-Host "chromekeeper $Script:ChromekeeperVersion"
    return
}

$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
Import-Module (Join-Path $ScriptDir 'modules\Keeper.psm1') -Force
Import-Module (Join-Path $ScriptDir 'modules\Logging.psm1') -Force
Import-Module (Join-Path $ScriptDir 'modules\ChromeWindows.psm1') -Force

$Config = Get-KeeperConfig -Path (Join-Path $ScriptDir 'config.json')
Initialize-Logging -LogDir $Config.LogDir -MaxSizeMB $Config.LogMaxSizeMB
Initialize-ChromeWindows -TitleSuffix $Config.WindowTitleSuffix

$RunKey = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'
$RunName = 'chromekeeper'
$Launcher = Join-Path $ScriptDir 'run-hidden.vbs'
$PidFile = Join-Path $Config.LogDir 'keeper.pid'
$StopFile = Join-Path $Config.LogDir 'keeper.stop'

function Get-KeeperProcess {
    if (-not (Test-Path $PidFile)) { return $null }
    $id = 0
    if (-not [int]::TryParse((Get-Content $PidFile -Raw).Trim(), [ref]$id)) { return $null }
    $p = Get-Process -Id $id -ErrorAction SilentlyContinue
    if ($p -and $p.ProcessName -match '^(pwsh|powershell)$') { return $p }
    return $null
}

function Stop-RunningKeeper {
    $p = Get-KeeperProcess
    if (-not $p) { return $false }
    Set-Content -Path $StopFile -Value 'stop'          # the keeper sees this, shows Chrome and exits
    if (-not $p.WaitForExit(10000)) {
        Stop-Process -Id $p.Id -Force
        Show-ChromeWindows (Get-ChromeWindows -Hidden) # it could not do this itself
    }
    Remove-Item $StopFile, $PidFile -ErrorAction SilentlyContinue
    return $true
}

if ($Install) {
    $chrome = Get-ChromeExe -Configured $Config.ChromeExe
    if (-not $chrome) { Write-Host 'Chrome was not found. Set chrome.exePath in config.json.' -ForegroundColor Red; exit 1 }
    New-ItemProperty -Path $RunKey -Name $RunName -Value "wscript.exe `"$Launcher`"" -PropertyType String -Force | Out-Null
    [void](Stop-RunningKeeper)
    Start-Process -FilePath 'wscript.exe' -ArgumentList "`"$Launcher`""
    Write-Log "Installed: sign-in entry written, keeper started."
    Write-Host 'chromekeeper installed. It is starting now and will start at every sign-in.'
    Write-Host 'Look for the Chrome icon by the clock (it may be under the ^ arrow).'
    return
}

if ($Uninstall) {
    $stopped = Stop-RunningKeeper
    Remove-ItemProperty -Path $RunKey -Name $RunName -ErrorAction SilentlyContinue
    Write-Log "Uninstalled: sign-in entry removed, keeper stopped=$stopped."
    Write-Host 'chromekeeper removed. Chrome itself was left running, with its windows shown.'
    return
}

if ($Status) {
    $keeper = Get-KeeperProcess
    $entry = (Get-ItemProperty -Path $RunKey -Name $RunName -ErrorAction SilentlyContinue).$RunName
    $pids = @(Get-ChromePids)
    Write-Host "chromekeeper $Script:ChromekeeperVersion"
    Write-Host ("Keeper:           " + $(if ($keeper) { "running (PID $($keeper.Id))" } else { 'not running' }))
    Write-Host ("Starts at sign-in: " + $(if ($entry) { 'yes' } else { 'no' }))
    Write-Host ("Chrome:           " + $(if ($pids.Count) { "running ($($pids.Count) processes)" } else { 'not running' }))
    Write-Host ("Chrome windows:   {0} shown, {1} hidden" -f @(Get-ChromeWindows).Count, @(Get-ChromeWindows -Hidden).Count)
    Write-Host ("Claude extension: " + $(if (Test-ClaudeHost -Pattern $Config.ClaudeHostPattern) { 'connected' } else { 'not connected' }))
    Write-Host "Log:              $(Get-LogPath)"
    if (Test-Path (Get-LogPath)) { Get-Content (Get-LogPath) -Tail 8 | ForEach-Object { Write-Host "  $_" } }
    return
}

# === THE KEEPER ===

$mutex = [System.Threading.Mutex]::new($false, 'Local\chromekeeper')
if (-not $mutex.WaitOne(0)) {
    Write-Log 'Another chromekeeper is already running; this one is exiting.' -Level WARN
    return
}

$ChromeExe = Get-ChromeExe -Configured $Config.ChromeExe
if (-not $ChromeExe) {
    Write-Log 'Chrome was not found. Set chrome.exePath in config.json.' -Level ERROR
    exit 1
}

Add-Type -AssemblyName System.Windows.Forms, System.Drawing
Set-Content -Path $PidFile -Value $PID
Remove-Item $StopFile -ErrorAction SilentlyContinue
Write-Log "chromekeeper $Script:ChromekeeperVersion starting (PID $PID)."

$script:Paused = $false
$script:Phase = 'Idle'            # 'Starting' while waiting for a just-started Chrome to show its window
$script:PhaseSince = Get-Date
$script:SeenAt = $null
$script:Starts = [System.Collections.Generic.List[datetime]]::new()
$script:Connected = $null
$script:LastExtCheck = [datetime]::MinValue
$script:Tick = 0
$script:Stopping = $false

$tray = [System.Windows.Forms.NotifyIcon]::new()
$tray.Icon = [System.Drawing.Icon]::ExtractAssociatedIcon($ChromeExe)
$tray.Text = 'chromekeeper'
$menu = [System.Windows.Forms.ContextMenuStrip]::new()
$miShow = $menu.Items.Add('Show Chrome')
$miHide = $menu.Items.Add('Hide Chrome to the tray')
[void]$menu.Items.Add('-')
$miPause = $menu.Items.Add('Pause (let Chrome stay closed)')
$miLog = $menu.Items.Add('Open log')
[void]$menu.Items.Add('-')
$miExit = $menu.Items.Add('Exit chromekeeper')
$tray.ContextMenuStrip = $menu

function Update-Tray {
    $state = if ($script:Paused) { 'paused' } elseif (@(Get-ChromePids).Count) { 'Chrome running' } else { 'Chrome not running' }
    $ext = if ($script:Connected) { 'Claude connected' } else { 'Claude not connected' }
    $tray.Text = "chromekeeper: $state, $ext"
    $miPause.Checked = $script:Paused
}

function Show-Chrome {
    $hidden = @(Get-ChromeWindows -Hidden)
    if ($hidden.Count) { Show-ChromeWindows $hidden; Write-Log "Showed $($hidden.Count) Chrome window(s)."; return }
    $shown = @(Get-ChromeWindows)
    if ($shown.Count) { Show-ChromeWindows @($shown[0]); return }
    Start-Process -FilePath $ChromeExe
    Write-Log 'Opened Chrome on request.'
}

function Hide-Chrome {
    $shown = @(Get-ChromeWindows)
    if ($shown.Count) { Hide-ChromeWindows $shown; Write-Log "Hid $($shown.Count) Chrome window(s) on request." }
}

function Stop-Keeper {
    if ($script:Stopping) { return }
    $script:Stopping = $true
    $timer.Stop()
    try { Show-ChromeWindows (Get-ChromeWindows -Hidden) } catch { }   # never strand a hidden window
    $tray.Visible = $false
    $tray.Dispose()
    Remove-Item $PidFile, $StopFile -ErrorAction SilentlyContinue
    Write-Log 'chromekeeper stopped; hidden Chrome windows were shown.'
    [System.Windows.Forms.Application]::Exit()
}

function Invoke-Safely {
    param([scriptblock]$Action)
    try { & $Action } catch { Write-Log "Error: $($_.Exception.Message)" -Level ERROR }
}

function Invoke-KeeperTick {
    if (Test-Path $StopFile) { Stop-Keeper; return }
    $script:Tick++
    $now = Get-Date
    $running = @(Get-ChromePids).Count -gt 0

    if ($script:Phase -eq 'Starting') {
        $shown = @(Get-ChromeWindows)
        if ($shown.Count) {
            if (-not $script:SeenAt) { $script:SeenAt = $now }
            elseif (($now - $script:SeenAt).TotalSeconds -ge 2) {
                Hide-ChromeWindows $shown
                Write-Log "Chrome is up; hid $($shown.Count) window(s)."
                $script:Phase = 'Idle'
            }
        }
        elseif (($now - $script:PhaseSince).TotalSeconds -ge 45) {
            Write-Log 'Chrome showed no window within 45 seconds of starting.' -Level WARN
            $script:Phase = 'Idle'
        }
    }
    elseif ($script:Tick % $Config.PollInterval -eq 0) {
        if ((Get-KeeperAction -Paused $script:Paused -ChromeRunning $running) -eq 'StartChrome') {
            if (Test-StartBudget -Starts $script:Starts -Now $now -Max $Config.MaxStarts -WindowMinutes $Config.StartWindowMinutes) {
                $script:Starts.Add($now)
                if ($Config.ChromeArguments) { Start-Process -FilePath $ChromeExe -ArgumentList $Config.ChromeArguments }
                else { Start-Process -FilePath $ChromeExe }
                Write-Log 'Chrome was not running; started it.'
                $script:Phase = 'Starting'; $script:PhaseSince = $now; $script:SeenAt = $null
            }
            else {
                $script:Paused = $true
                Write-Log "Chrome exited $($Config.MaxStarts) times in $($Config.StartWindowMinutes) minutes; pausing." -Level WARN
                $tray.ShowBalloonTip(8000, 'chromekeeper paused', 'Chrome keeps closing, so chromekeeper stopped restarting it. Untick Pause in the tray menu to resume.', [System.Windows.Forms.ToolTipIcon]::Warning)
            }
        }
    }

    if (($now - $script:LastExtCheck).TotalSeconds -ge $Config.ExtensionCheckSeconds) {
        $script:LastExtCheck = $now
        $connected = $running -and (Test-ClaudeHost -Pattern $Config.ClaudeHostPattern)
        if ($connected -ne $script:Connected) {
            Write-Log ("Claude extension helper: " + $(if ($connected) { 'connected' } else { 'not connected' })) -Level $(if ($connected) { 'INFO' } else { 'WARN' })
            $script:Connected = $connected
        }
        Update-Tray
    }
}

$timer = [System.Windows.Forms.Timer]::new()
$timer.Interval = 1000
$timer.add_Tick({ Invoke-Safely { Invoke-KeeperTick } })

$miShow.add_Click({ Invoke-Safely { Show-Chrome } })
$miHide.add_Click({ Invoke-Safely { Hide-Chrome } })
$miPause.add_Click({ Invoke-Safely { $script:Paused = -not $script:Paused; $script:Starts.Clear(); Write-Log ("Paused: " + $script:Paused); Update-Tray } })
$miLog.add_Click({ Invoke-Safely { Start-Process -FilePath 'notepad.exe' -ArgumentList "`"$(Get-LogPath)`"" } })
$miExit.add_Click({ Invoke-Safely { Stop-Keeper } })
$tray.add_MouseDoubleClick({ Invoke-Safely { Show-Chrome } })

# Graceful shutdown on sign-out, shutdown or the process being asked to end.
Register-EngineEvent -SourceIdentifier PowerShell.Exiting -Action {
    Write-Log 'Process exiting (sign-out, shutdown or console close).' -Level WARN
} | Out-Null
[System.Windows.Forms.Application]::add_ApplicationExit({ Invoke-Safely { Remove-Item $PidFile -ErrorAction SilentlyContinue } })

$tray.Visible = $true
Update-Tray
$timer.Start()
try {
    [System.Windows.Forms.Application]::Run()
}
finally {
    $mutex.ReleaseMutex()
    $mutex.Dispose()
}

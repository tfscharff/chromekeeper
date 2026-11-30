# Keeper.psm1 - configuration and the decisions the keeper makes. No Windows calls: all testable.

function Get-Setting {
    param($Object, [string]$Section, [string]$Name, $Default)
    if ($null -ne $Object -and $null -ne $Object.$Section -and $null -ne $Object.$Section.$Name -and "$($Object.$Section.$Name)" -ne '') {
        return $Object.$Section.$Name
    }
    return $Default
}

function Get-KeeperConfig {
    <#
    .SYNOPSIS
        Loads config.json. Every value has a default, so a missing file or key is not an error.
    #>
    param([string]$Path)

    $raw = $null
    if ($Path -and (Test-Path $Path)) {
        $raw = Get-Content $Path -Raw | ConvertFrom-Json
    }

    $logDir = [Environment]::ExpandEnvironmentVariables((Get-Setting $raw 'logging' 'directory' '%LOCALAPPDATA%\chromekeeper'))

    return [pscustomobject]@{
        ChromeExe             = [Environment]::ExpandEnvironmentVariables((Get-Setting $raw 'chrome' 'exePath' ''))
        ChromeArguments       = [string](Get-Setting $raw 'chrome' 'arguments' '')
        WindowTitleSuffix     = [string](Get-Setting $raw 'chrome' 'windowTitleSuffix' 'Google Chrome')
        PollInterval          = [Math]::Max(1, [int](Get-Setting $raw 'keeper' 'pollIntervalSeconds' 5))
        ExtensionCheckSeconds = [Math]::Max(5, [int](Get-Setting $raw 'keeper' 'extensionCheckSeconds' 30))
        MaxStarts             = [Math]::Max(1, [int](Get-Setting $raw 'keeper' 'maxStarts' 5))
        StartWindowMinutes    = [Math]::Max(1, [int](Get-Setting $raw 'keeper' 'startWindowMinutes' 5))
        ClaudeHostPattern     = [string](Get-Setting $raw 'keeper' 'claudeHostPattern' 'Claude-NativeHost')
        LogDir                = $logDir
        LogMaxSizeMB          = [double](Get-Setting $raw 'logging' 'maxSizeMB' 1)
    }
}

function Get-KeeperAction {
    <#
    .SYNOPSIS
        What the keeper should do on a poll: 'StartChrome' or 'None'.
    #>
    param([bool]$Paused, [bool]$ChromeRunning)

    if ($Paused) { return 'None' }
    if (-not $ChromeRunning) { return 'StartChrome' }
    return 'None'
}

function Test-StartBudget {
    <#
    .SYNOPSIS
        True if Chrome may be started again: fewer than Max starts in the last WindowMinutes.
        Stops a restart loop when Chrome keeps exiting.
    #>
    param(
        [datetime[]]$Starts = @(),
        [datetime]$Now = (Get-Date),
        [int]$Max = 5,
        [int]$WindowMinutes = 5
    )

    $recent = @($Starts | Where-Object { ($Now - $_).TotalMinutes -lt $WindowMinutes })
    return $recent.Count -lt $Max
}

Export-ModuleMember -Function Get-KeeperConfig, Get-KeeperAction, Test-StartBudget

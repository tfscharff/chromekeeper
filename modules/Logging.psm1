# Logging.psm1 - timestamped log file with rotation.

$script:LogPath = $null
$script:MaxBytes = 1MB

function Initialize-Logging {
    param(
        [Parameter(Mandatory)][string]$LogDir,
        [string]$LogFile = 'chromekeeper.log',
        [double]$MaxSizeMB = 1
    )

    if (-not (Test-Path $LogDir)) { New-Item -ItemType Directory -Force -Path $LogDir | Out-Null }
    $script:LogPath = Join-Path $LogDir $LogFile
    $script:MaxBytes = [long]($MaxSizeMB * 1MB)
}

function Get-LogPath { return $script:LogPath }

function Write-Log {
    param(
        [Parameter(Mandatory)][string]$Message,
        [ValidateSet('INFO', 'WARN', 'ERROR')][string]$Level = 'INFO'
    )

    if (-not $script:LogPath) { return }
    try {
        # Rotate: keep one previous file.
        if ((Test-Path $script:LogPath) -and (Get-Item $script:LogPath).Length -ge $script:MaxBytes) {
            Move-Item -Path $script:LogPath -Destination "$($script:LogPath).1" -Force
        }
        $line = '{0} [{1}] {2}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $Level, $Message
        Add-Content -Path $script:LogPath -Value $line -Encoding utf8
    }
    catch {
        # Logging must never take the keeper down.
    }
}

Export-ModuleMember -Function Initialize-Logging, Get-LogPath, Write-Log

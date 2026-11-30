Describe "Logging Module" {
    BeforeAll {
        Import-Module (Join-Path $PSScriptRoot "..\modules\Logging.psm1") -Force
    }

    It "Creates the folder and writes a timestamped line with its level" {
        $dir = Join-Path $TestDrive "logs"
        Initialize-Logging -LogDir $dir
        Write-Log "hello" -Level WARN
        $line = Get-Content (Get-LogPath) -Tail 1
        $line | Should -Match '^\d{4}-\d\d-\d\d \d\d:\d\d:\d\d \[WARN\] hello$'
    }

    It "Rotates to .1 once the file reaches the size limit" {
        $dir = Join-Path $TestDrive "rot"
        Initialize-Logging -LogDir $dir -MaxSizeMB 0.001   # about 1 KB
        1..40 | ForEach-Object { Write-Log ("x" * 60) }
        Test-Path "$(Get-LogPath).1" | Should -Be $true
        (Get-Item (Get-LogPath)).Length | Should -BeLessThan 2KB
    }

    It "Does nothing, without error, before it is initialised" {
        Import-Module (Join-Path $PSScriptRoot "..\modules\Logging.psm1") -Force
        { Write-Log "ignored" } | Should -Not -Throw
    }
}

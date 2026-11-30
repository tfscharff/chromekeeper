Describe "Keeper Module" {
    BeforeAll {
        Import-Module (Join-Path $PSScriptRoot "..\modules\Keeper.psm1") -Force
    }

    Context "Get-KeeperAction" {
        It "Starts Chrome when it is not running" {
            Get-KeeperAction -Paused $false -ChromeRunning $false | Should -Be 'StartChrome'
        }
        It "Does nothing when Chrome is running" {
            Get-KeeperAction -Paused $false -ChromeRunning $true | Should -Be 'None'
        }
        It "Does nothing while paused, even with Chrome closed" {
            Get-KeeperAction -Paused $true -ChromeRunning $false | Should -Be 'None'
        }
    }

    Context "Test-StartBudget" {
        It "Allows a start when there were none" {
            Test-StartBudget -Starts @() -Max 5 -WindowMinutes 5 | Should -Be $true
        }
        It "Refuses once Max starts fall inside the window" {
            $now = Get-Date
            $starts = 1..5 | ForEach-Object { $now.AddSeconds(-10 * $_) }
            Test-StartBudget -Starts $starts -Now $now -Max 5 -WindowMinutes 5 | Should -Be $false
        }
        It "Ignores starts older than the window" {
            $now = Get-Date
            $starts = 1..5 | ForEach-Object { $now.AddMinutes(-10 * $_) }
            Test-StartBudget -Starts $starts -Now $now -Max 5 -WindowMinutes 5 | Should -Be $true
        }
    }

    Context "Get-KeeperConfig" {
        It "Uses defaults when the file is missing" {
            $c = Get-KeeperConfig -Path (Join-Path $TestDrive "none.json")
            $c.PollInterval | Should -Be 5
            $c.MaxStarts | Should -Be 5
            $c.WindowTitleSuffix | Should -Be 'Google Chrome'
            $c.ClaudeHostPattern | Should -Be 'Claude-NativeHost'
            $c.LogDir | Should -Not -Match '%'
        }
        It "Reads values and expands environment variables" {
            $path = Join-Path $TestDrive "config.json"
            '{"chrome":{"exePath":"%TEMP%\\c.exe"},"keeper":{"pollIntervalSeconds":9},"logging":{"directory":"%TEMP%\\ck","maxSizeMB":2}}' | Set-Content $path
            $c = Get-KeeperConfig -Path $path
            $c.PollInterval | Should -Be 9
            $c.ChromeExe | Should -Be (Join-Path $env:TEMP 'c.exe')
            $c.LogDir | Should -Be (Join-Path $env:TEMP 'ck')
            $c.LogMaxSizeMB | Should -Be 2
        }
        It "Falls back to the default for an empty value and clamps nonsense" {
            $path = Join-Path $TestDrive "config2.json"
            '{"chrome":{"windowTitleSuffix":""},"keeper":{"pollIntervalSeconds":0}}' | Set-Content $path
            $c = Get-KeeperConfig -Path $path
            $c.WindowTitleSuffix | Should -Be 'Google Chrome'
            $c.PollInterval | Should -Be 1
        }
    }
}

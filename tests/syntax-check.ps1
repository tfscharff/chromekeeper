# Quick syntax validation of every script and module. Exits 1 on the first file with errors.
$root = Split-Path -Parent $PSScriptRoot
$failed = $false
Get-ChildItem -Path $root -Recurse -Include *.ps1, *.psm1 | ForEach-Object {
    $errors = $null
    [void][System.Management.Automation.Language.Parser]::ParseFile($_.FullName, [ref]$null, [ref]$errors)
    if ($errors.Count) {
        $failed = $true
        Write-Host "FAIL $($_.Name)" -ForegroundColor Red
        $errors | ForEach-Object { Write-Host "  line $($_.Extent.StartLineNumber): $($_.Message)" }
    }
    else {
        Write-Host "OK   $($_.Name)"
    }
}
if ($failed) { exit 1 }
exit 0

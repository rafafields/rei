<#
.SYNOPSIS
  Runs Rei's tests: every tests\*.tests.ps1 (each in its own Windows PowerShell process) and the
  installer's tests (npm test, if Node is installed). Exits 1 if anything fails.
#>
$root = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$failed = New-Object System.Collections.Generic.List[string]

foreach ($file in (Get-ChildItem -LiteralPath (Join-Path $root 'tests') -Filter '*.tests.ps1' | Sort-Object Name)) {
    Write-Host $file.Name
    & powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -File $file.FullName
    if ($LASTEXITCODE -ne 0) { $failed.Add($file.Name) }
}

if (Get-Command node -ErrorAction SilentlyContinue) {
    Write-Host 'installer (npm test)'
    Push-Location $root
    try { & npm test --silent; if ($LASTEXITCODE -ne 0) { $failed.Add('installer') } } finally { Pop-Location }
} else {
    Write-Host 'installer: skipped (Node is not installed)' -ForegroundColor Yellow
}

if ($failed.Count -gt 0) {
    Write-Host "FAILED: $($failed -join ', ')" -ForegroundColor Red
    exit 1
}
Write-Host 'all tests passed' -ForegroundColor Green

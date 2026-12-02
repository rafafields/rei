# Minimal test helpers, no dependencies (Windows PowerShell 5.1 ships Pester 3 only). ASCII only.
$script:TestFailures = 0
$script:TestCount = 0

function Test([string]$Name, [scriptblock]$Body) {
    $script:TestCount++
    try { & $Body; Write-Host "  ok    $Name" -ForegroundColor DarkGray }
    catch { $script:TestFailures++; Write-Host "  FAIL  $Name`n        $($_.Exception.Message)" -ForegroundColor Red }
}
function Assert-True($Condition, [string]$Message) { if (-not $Condition) { throw "expected true: $Message" } }
function Assert-Equal($Expected, $Actual, [string]$Message) {
    if ($Expected -ne $Actual) { throw "$Message`n        expected: $Expected`n        actual:   $Actual" }
}
function Assert-Match([string]$Pattern, $Actual, [string]$Message) {
    if ([string]$Actual -notmatch $Pattern) { throw "$Message`n        pattern: $Pattern`n        actual:  $Actual" }
}
function Assert-Null($Actual, [string]$Message) { if ($null -ne $Actual) { throw "$Message (got: $Actual)" } }
function Complete-Tests {
    $passed = $script:TestCount - $script:TestFailures
    Write-Host "  $passed/$($script:TestCount) passed"
    if ($script:TestFailures -gt 0) { exit 1 }
    exit 0
}

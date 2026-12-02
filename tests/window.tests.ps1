# Tests for scripts/window.ps1: when the check shows the Rei window, and what it logs. Run with
# scripts\test.ps1. ASCII only. No window is looked at or shown: the Win32 part needs a screen.
$ErrorActionPreference = 'Stop'
$scripts = (Resolve-Path (Join-Path $PSScriptRoot '..\scripts')).Path
. (Join-Path $PSScriptRoot 'assert.ps1')
. (Join-Path $scripts 'window.ps1')   # without -Title it only defines its functions

$t0 = [DateTime]'2026-12-02T10:00:00'
function New-Window([int]$Handle, [bool]$Visible, [bool]$Hung = $false) { [pscustomobject]@{ Handle = [IntPtr]$Handle; Visible = $Visible; Hung = $Hung } }

Test 'step: no window yet, look again' {
    $r = Get-ReiWindowStep @() @{} $t0 1500
    Assert-Equal 'none' $r.Status 'none'
    Assert-Equal 0 @($r.Show).Count 'nothing to show'
}

Test 'step: a visible window, done with nothing to show' {
    $r = Get-ReiWindowStep @(New-Window 1 $true) @{} $t0 1500
    Assert-Equal 'done' $r.Status 'done'
    Assert-Equal 0 @($r.Show).Count 'nothing to show'
}

Test 'step: a window seen hidden for the first time is not shown yet (it may be starting)' {
    $since = @{}
    $r = Get-ReiWindowStep @(New-Window 1 $false) $since $t0 1500
    Assert-Equal 'grace' $r.Status 'waits for the grace period'
    Assert-Equal 0 @($r.Show).Count 'nothing shown yet'
    Assert-Equal $t0 $since[[IntPtr]1] 'remembers when it was first seen hidden'
}

Test 'step: still hidden before the grace period ends, still waiting' {
    $since = @{}
    [void](Get-ReiWindowStep @(New-Window 1 $false) $since $t0 1500)
    $r = Get-ReiWindowStep @(New-Window 1 $false) $since $t0.AddMilliseconds(1499) 1500
    Assert-Equal 'grace' $r.Status 'one millisecond short'
    Assert-Equal $t0 $since[[IntPtr]1] 'the first time is kept'
}

Test 'step: still hidden after the grace period, shown' {
    $since = @{}
    [void](Get-ReiWindowStep @(New-Window 1 $false) $since $t0 1500)
    $r = Get-ReiWindowStep @(New-Window 1 $false) $since $t0.AddMilliseconds(1500) 1500
    Assert-Equal 'done' $r.Status 'done'
    Assert-Equal 1 @($r.Show).Count 'one window to show'
    Assert-Equal ([IntPtr]1) @($r.Show)[0] 'that window'
}

Test 'step: hidden at first, then visible, left alone' {
    $since = @{}
    [void](Get-ReiWindowStep @(New-Window 1 $false) $since $t0 1500)
    $r = Get-ReiWindowStep @(New-Window 1 $true) $since $t0.AddMilliseconds(500) 1500
    Assert-Equal 'done' $r.Status 'done'
    Assert-Equal 0 @($r.Show).Count 'nothing to show'
}

Test 'step: hidden, visible, then hidden again: a new grace period' {
    $since = @{}
    [void](Get-ReiWindowStep @(New-Window 1 $false) $since $t0 1500)
    [void](Get-ReiWindowStep @(New-Window 1 $true) $since $t0.AddMilliseconds(500) 1500)
    $r = Get-ReiWindowStep @(New-Window 1 $false) $since $t0.AddMilliseconds(1600) 1500
    Assert-Equal 'grace' $r.Status 'not shown: hidden again only just now'
    Assert-Equal $t0.AddMilliseconds(1600) $since[[IntPtr]1] 'counted from when it was hidden again'
}

Test 'step: a hidden window in its grace period holds back one that is due' {
    $since = @{ ([IntPtr]1) = $t0 }
    $r = Get-ReiWindowStep @((New-Window 1 $false), (New-Window 2 $false)) $since $t0.AddMilliseconds(2000) 1500
    Assert-Equal 'grace' $r.Status 'waits for window 2'
    $r = Get-ReiWindowStep @((New-Window 1 $false), (New-Window 2 $false)) $since $t0.AddMilliseconds(3500) 1500
    Assert-Equal 'done' $r.Status 'then done'
    Assert-Equal 2 @($r.Show).Count 'both shown together'
}

Test 'step: a visible window next to a hidden one in its grace period, still waiting' {
    $r = Get-ReiWindowStep @((New-Window 1 $true), (New-Window 2 $false)) @{} $t0 1500
    Assert-Equal 'grace' $r.Status 'waits for the hidden one'
}

Test 'step: a hung window is reported at once, not shown and not waited for' {
    $since = @{}
    $r = Get-ReiWindowStep @(New-Window 1 $false $true) $since $t0 1500
    Assert-Equal 'done' $r.Status 'done: it cannot be shown, waiting does not help'
    Assert-Equal 0 @($r.Show).Count 'not shown'
    Assert-Equal ([IntPtr]1) @($r.Hung)[0] 'reported as hung'
    Assert-True (-not $since.ContainsKey([IntPtr]1)) 'no grace period for it'
}

Test 'step: a hung window next to one that is due, both reported' {
    $since = @{ ([IntPtr]2) = $t0 }
    $r = Get-ReiWindowStep @((New-Window 1 $false $true), (New-Window 2 $false)) $since $t0.AddMilliseconds(1500) 1500
    Assert-Equal 'done' $r.Status 'done'
    Assert-Equal ([IntPtr]2) @($r.Show)[0] 'the hidden one is shown'
    Assert-Equal ([IntPtr]1) @($r.Hung)[0] 'the hung one is reported'
}

$title = 'X rei'
Test 'log: a visible window is not logged' {
    Assert-Null (Get-ReiWindowLogLine (New-ReiWindowResult -Found 1) $title $t0) 'nothing to log'
}

Test 'log: a window shown and in front' {
    Assert-Equal '2026-12-02T10:00:00 the Rei window (X rei) was hidden (the startup bug, or sent to the notification area); it is shown again, in front' (Get-ReiWindowLogLine (New-ReiWindowResult -Found 1 -Shown 1 -InFront 1) $title $t0) 'the line'
}

Test 'log: a window shown but kept behind' {
    Assert-Match 'shown again, but Windows kept it behind the active window$' (Get-ReiWindowLogLine (New-ReiWindowResult -Found 1 -Shown 1) $title $t0) 'says it is behind'
}

Test 'log: no window found' {
    Assert-Equal '2026-12-02T10:00:00 the Rei window (X rei) not found within 4 s, so not checked' (Get-ReiWindowLogLine (New-ReiWindowResult) $title $t0) 'the line'
}

Test 'log: a hung window, even if another was shown' {
    Assert-Match 'the Rei window \(X rei\) is not responding: Windows Terminal hung while creating it.*the next rei says how to close it$' (Get-ReiWindowLogLine (New-ReiWindowResult -Found 2 -Shown 1 -InFront 1 -Hung @([IntPtr]1)) $title $t0) 'the hung window comes first'
}

Test 'log: a window shown that stayed hidden' {
    Assert-Match 'was hidden and stayed hidden when shown, though it was not hung$' (Get-ReiWindowLogLine (New-ReiWindowResult -Found 1 -NotShown 1) $title $t0) 'says so'
}

Test 'log: a failed check says why, even if nothing was found' {
    Assert-Match 'the check failed: Add-Type failed$' (Get-ReiWindowLogLine (New-ReiWindowResult -Message 'Add-Type failed') $title $t0) 'the error'
}

Test 'argument: quoted, with backslashes doubled only where they count' {
    Assert-Equal '"X rei"' (ConvertTo-ReiProcessArg 'X rei') 'plain'
    Assert-Equal '"C:\code\rei\scripts\window.ps1"' (ConvertTo-ReiProcessArg 'C:\code\rei\scripts\window.ps1') 'inner backslashes kept'
    Assert-Equal '"X rei\\"' (ConvertTo-ReiProcessArg 'X rei\') 'trailing backslash doubled'
    Assert-Equal '"say \"hi\""' (ConvertTo-ReiProcessArg 'say "hi"') 'quotes escaped'
    Assert-Equal '"a\\\"b"' (ConvertTo-ReiProcessArg 'a\"b') 'backslash before a quote doubled'
}

Test 'process: always Windows PowerShell 5.1, even when rei runs under PowerShell 7' {
    $psi = New-ReiWindowCheckProcess 'X rei' $false
    $expected = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    Assert-Equal $expected $psi.FileName 'the Windows PowerShell path, not one under $PSHOME'
    Assert-True (Test-Path -LiteralPath $psi.FileName) 'it exists'
    Assert-True $psi.CreateNoWindow 'no console window'
    Assert-True (-not $psi.UseShellExecute) 'started directly'
}

Test 'argument: the background process gets the title and -NotMaximized back unchanged' {
    $dir = Join-Path $env:TEMP ('rei-window-test-' + [guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Path $dir | Out-Null
    try {
        # Stands in for window.ps1: same command line (New-ReiWindowCheckProcess), echoes what it got.
        $echo = Join-Path $dir 'echo.ps1'
        Set-Content -LiteralPath $echo -Encoding ASCII -Value 'param([string]$Title, [switch]$NotMaximized) [Console]::Out.Write([Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($Title + "|" + $NotMaximized)))'
        $cases = @('X rei', 'X rei\', 'X a\\', 'X "q"', 'X a\"b', 'X semi;colon', (([string][char]0x96F6) + ' kanji')) | ForEach-Object { @{ Title = $_; NotMaximized = $true } }
        $cases += @{ Title = 'X rei\'; NotMaximized = $false }
        foreach ($c in $cases) {
            $psi = New-ReiWindowCheckProcess $c.Title $c.NotMaximized $echo
            $psi.RedirectStandardOutput = $true
            $p = [System.Diagnostics.Process]::Start($psi)
            $out = $p.StandardOutput.ReadToEnd()
            [void]$p.WaitForExit(30000)
            $got = [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($out.Trim()))
            Assert-Equal ($c.Title + '|' + $c.NotMaximized) $got "round trip of [$($c.Title)], NotMaximized $($c.NotMaximized)"
        }
    } finally { Remove-Item -LiteralPath $dir -Recurse -Force -ErrorAction SilentlyContinue }
}

Test 'process: a background process that does not start is logged' {
    $dir = Join-Path $env:TEMP ('rei-window-test-' + [guid]::NewGuid().ToString('N'))
    try {
        $psi = New-ReiWindowCheckProcess 'X rei' $false
        $psi.FileName = Join-Path $dir 'missing.exe'
        Start-ReiWindowCheck $psi 'X rei' $dir
        $log = Join-Path $dir 'window.log'
        Assert-True (Test-Path -LiteralPath $log) 'window.log written (and its folder created)'
        Assert-Match 'the Rei window \(X rei\) the check failed: the background process did not start: ' (Get-Content -LiteralPath $log -Raw) 'says why'
    } finally { Remove-Item -LiteralPath $dir -Recurse -Force -ErrorAction SilentlyContinue }
}

Test 'log: nothing to log writes nothing' {
    $dir = Join-Path $env:TEMP ('rei-window-test-' + [guid]::NewGuid().ToString('N'))
    try {
        Write-ReiWindowLog $null $dir
        Assert-True (-not (Test-Path -LiteralPath $dir)) 'no folder, no file'
    } finally { Remove-Item -LiteralPath $dir -Recurse -Force -ErrorAction SilentlyContinue }
}

function New-TestDir { $d = Join-Path $env:TEMP ('rei-window-test-' + [guid]::NewGuid().ToString('N')); New-Item -ItemType Directory -Path $d | Out-Null; $d }

Test 'hung note: written by the check, read back while the window is still hung' {
    $dir = New-TestDir
    try {
        Set-ReiHungWindow 4242 ([IntPtr]777) $dir
        Assert-Equal '4242 777' (Get-Content -LiteralPath (Join-Path $dir 'window-hung.txt') -Raw).Trim() 'process id and handle'
        $id = Get-ReiHungWindowProcess $dir { param($h) $h -eq [IntPtr]777 } { param($h) 4242 }
        Assert-Equal 4242 $id 'the Windows Terminal process to close'
        Assert-True (Test-Path -LiteralPath (Join-Path $dir 'window-hung.txt')) 'the note stays while it holds'
    } finally { Remove-Item -LiteralPath $dir -Recurse -Force -ErrorAction SilentlyContinue }
}

Test 'hung note: removed once the window responds again' {
    $dir = New-TestDir
    try {
        Set-ReiHungWindow 4242 ([IntPtr]777) $dir
        Assert-Null (Get-ReiHungWindowProcess $dir { param($h) $false } { param($h) 4242 }) 'nothing to close'
        Assert-True (-not (Test-Path -LiteralPath (Join-Path $dir 'window-hung.txt'))) 'note removed'
    } finally { Remove-Item -LiteralPath $dir -Recurse -Force -ErrorAction SilentlyContinue }
}

Test 'hung note: removed once its process is gone (the handle belongs to another, or none)' {
    $dir = New-TestDir
    try {
        Set-ReiHungWindow 4242 ([IntPtr]777) $dir
        Assert-Null (Get-ReiHungWindowProcess $dir { param($h) $true } { param($h) 0 }) 'nothing to close'
        Assert-True (-not (Test-Path -LiteralPath (Join-Path $dir 'window-hung.txt'))) 'note removed'
    } finally { Remove-Item -LiteralPath $dir -Recurse -Force -ErrorAction SilentlyContinue }
}

Test 'hung note: none, or unreadable, means nothing to close' {
    $dir = New-TestDir
    try {
        Assert-Null (Get-ReiHungWindowProcess $dir { param($h) $true } { param($h) 1 }) 'no note'
        Set-Content -LiteralPath (Join-Path $dir 'window-hung.txt') -Value 'garbage' -Encoding ASCII
        Assert-Null (Get-ReiHungWindowProcess $dir { param($h) $true } { param($h) 1 }) 'unreadable note'
        Assert-True (-not (Test-Path -LiteralPath (Join-Path $dir 'window-hung.txt'))) 'unreadable note removed'
    } finally { Remove-Item -LiteralPath $dir -Recurse -Force -ErrorAction SilentlyContinue }
}

Complete-Tests

# Tests for scripts/window.ps1: when the check shows the Rei window, and what it logs. Run with
# scripts\test.ps1. ASCII only. No window is looked at or shown: the Win32 part needs a screen.
$ErrorActionPreference = 'Stop'
$scripts = (Resolve-Path (Join-Path $PSScriptRoot '..\scripts')).Path
. (Join-Path $PSScriptRoot 'assert.ps1')
. (Join-Path $scripts 'window.ps1')   # without -Title it only defines its functions

$t0 = [DateTime]'2026-12-02T10:00:00'
function New-Window([int]$Handle, [bool]$Visible) { [pscustomobject]@{ Handle = [IntPtr]$Handle; Visible = $Visible } }
function New-Result([int]$Found, [int]$Shown, [int]$InFront, [string]$Message) {
    [pscustomobject]@{ Found = $Found; Shown = $Shown; InFront = $InFront; Error = $(if ($Message) { $Message } else { $null }) }
}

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

$title = 'X rei'
Test 'log: a visible window is not logged' {
    Assert-Null (Get-ReiWindowLogLine (New-Result 1 0 0) $title $t0) 'nothing to log'
}

Test 'log: a window shown and in front' {
    Assert-Equal '2026-12-02T10:00:00 the Rei window (X rei) was hidden; it is shown again, in front' (Get-ReiWindowLogLine (New-Result 1 1 1) $title $t0) 'the line'
}

Test 'log: a window shown but kept behind' {
    Assert-Match 'shown again, but Windows kept it behind the active window$' (Get-ReiWindowLogLine (New-Result 1 1 0) $title $t0) 'says it is behind'
}

Test 'log: no window found' {
    Assert-Equal '2026-12-02T10:00:00 the Rei window (X rei) not found within 4 s, so not checked' (Get-ReiWindowLogLine (New-Result 0 0 0) $title $t0) 'the line'
}

Test 'log: a failed check says why, even if nothing was found' {
    Assert-Match 'the check failed: Add-Type failed$' (Get-ReiWindowLogLine (New-Result 0 0 0 'Add-Type failed') $title $t0) 'the error'
}

Complete-Tests

# Makes sure the Rei window can be seen. Keep this file ASCII-only.
#
# Sometimes Windows Terminal creates the Rei window hidden: the process and its tabs run, but nothing
# is on screen. Every later `rei` sends its tabs to that hidden window (-w rei), so rei seems to do
# nothing. It happened twice on 2026-12-02 right after running the installer, launched from Alacritty,
# and again that afternoon after a reinstall; it could not be reproduced on purpose. The third time
# showed why: the window was not only hidden but hung (not responding) since it was created, so it
# could not be shown at all, and ShowWindow on it never returned.
#
# After launching, rei looks for the Rei window. Windows Terminal cannot be asked which window is
# named rei, so rei finds it by its title: a window's title is its focused tab's, and rei has just
# focused a tab titled with the kanji and the project name. Matching that exact title, not only the
# kanji, leaves alone other windows that happen to have a tab titled with the kanji. A hidden window
# is matched by the kanji alone: a hung one keeps the title it was created with, whatever tab a later
# rei focused. A hidden window is shown; a hung one cannot be, so it is noted in data/window-hung.txt
# and the next rei says so and how to close it, instead of sending its tabs there too.
#
# rei.ps1 runs `window.ps1 -Title <tab title> -Background`, which starts this file again in a new
# process with no console and returns at once: the check can take seconds and the C# below takes a
# moment to compile, so `rei` does not wait for it. That process cannot print, so what it found is
# logged to data/window.log. Without -Background the check runs now. `window.ps1 -HungProcess` gives
# the id of a Windows Terminal process whose Rei window is still hung, if any. With none of these the
# file only defines its functions.
param([string]$Title, [switch]$NotMaximized, [switch]$Background, [switch]$HungProcess)

function Initialize-ReiWindowApi {
    if ('ReiWindowApi' -as [type]) { return }
    Add-Type -TypeDefinition @'
using System; using System.Collections.Generic; using System.Runtime.InteropServices; using System.Text;
// A Windows Terminal window found by ReiWindowApi.Find. Hung: not responding (Windows' own test,
// IsHungAppWindow: no messages handled for 5 s), so it cannot be shown.
public class ReiWindow { public IntPtr Handle; public bool Visible; public bool Hung; }
public static class ReiWindowApi {
    delegate bool EnumProc(IntPtr h, IntPtr l);
    [DllImport("user32.dll")] static extern bool EnumWindows(EnumProc p, IntPtr l);
    [DllImport("user32.dll")] static extern int GetClassName(IntPtr h, StringBuilder s, int n);
    // Reads the title Windows keeps for the window: unlike GetWindowText it never asks the window,
    // so it does not wait on a hung one.
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int InternalGetWindowText(IntPtr h, StringBuilder s, int n);
    [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
    [DllImport("user32.dll")] static extern bool IsHungAppWindow(IntPtr h);
    [DllImport("user32.dll")] static extern bool ShowWindowAsync(IntPtr h, int cmd);
    [DllImport("user32.dll")] static extern bool IsIconic(IntPtr h);
    [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
    public static bool IsHung(IntPtr h) { return IsHungAppWindow(h); }
    public static int ProcessOf(IntPtr h) { uint pid; GetWindowThreadProcessId(h, out pid); return (int)pid; }
    // Shows a hidden window: maximised, or else as it was. A window sent to the notification area was
    // minimised before Windows Terminal hid it, and SW_SHOW would leave it minimised (on the taskbar
    // only), so a minimised one is restored; any other is shown as it is, keeping a maximised one so.
    // Async: it only posts the request, so it returns even if the window is hung.
    public static void Show(IntPtr h, bool maximized) {
        ShowWindowAsync(h, maximized ? 3 : (IsIconic(h) ? 9 : 5));   // SW_SHOWMAXIMIZED, SW_RESTORE, SW_SHOW
    }
    [DllImport("user32.dll")] static extern bool SetForegroundWindow(IntPtr h);
    [DllImport("user32.dll")] static extern IntPtr GetForegroundWindow();
    // Puts the window in front and returns whether it got there. Windows may refuse this to a process
    // that is not in the foreground, as the check is; on 2026-12-02 it did not, even just after a
    // keypress, so there is no workaround. The result goes to data/window.log, to show if it ever does.
    // The switch takes a moment, so it waits up to half a second for the window to be in front.
    public static bool BringToFront(IntPtr h) {
        SetForegroundWindow(h);
        for (int i = 0; i < 10; i++) {
            if (GetForegroundWindow() == h) return true;
            System.Threading.Thread.Sleep(50);
        }
        return GetForegroundWindow() == h;
    }
    // Windows Terminal windows titled exactly $title, and hidden ones whose title starts with $prefix.
    public static List<ReiWindow> Find(string title, string prefix) {
        var found = new List<ReiWindow>();
        EnumWindows((h, l) => {
            var c = new StringBuilder(64); GetClassName(h, c, 64);
            if (c.ToString() == "CASCADIA_HOSTING_WINDOW_CLASS") {
                var t = new StringBuilder(256); InternalGetWindowText(h, t, 256);
                string s = t.ToString(); bool visible = IsWindowVisible(h);
                if (s == title || (!visible && prefix.Length > 0 && s.StartsWith(prefix, StringComparison.Ordinal)))
                    found.Add(new ReiWindow { Handle = h, Visible = visible, Hung = IsHungAppWindow(h) });
            }
            return true;
        }, IntPtr.Zero);
        return found;
    }
}
'@
}

# How long rei waits for a Rei window to appear; how long a window must stay hidden before rei shows
# it (Windows Terminal titles a new window before it first shows it, so a window seen hidden once may
# just be starting); and how long a shown window has to appear on screen before rei looks at why it
# did not (longer than the 5 s after which Windows calls a window hung).
$script:ReiWindowWaitMs = 4000
$script:ReiWindowGraceMs = 1500
$script:ReiWindowAppearMs = 6000
# The start of every Rei tab title: the kanji and a space.
$script:ReiWindowTitlePrefix = ([string][char]0x96F6) + ' '

# One look at the windows titled like the Rei window: what to do next. $Windows have Handle, Visible
# and Hung (ReiWindowApi.Find); $HiddenSince maps a handle to when it was first seen hidden, and is
# updated. Status is 'none' (no window yet: look again until the wait is over), 'grace' (a hidden
# window not yet hidden for $GraceMs: look again, whatever the wait) or 'done', with Show the handles
# to show (those hidden for the whole grace period) and Hung the hung windows, which cannot be shown.
# A window hidden once and then visible is left alone, and forgotten: if it is hidden again, its grace
# period starts over. Pure apart from $HiddenSince, so tests/window.tests.ps1 can run it without a
# screen.
function Get-ReiWindowStep($Windows, [hashtable]$HiddenSince, [DateTime]$Now, [int]$GraceMs) {
    $Windows = @($Windows)
    if ($Windows.Count -eq 0) { return [pscustomobject]@{ Status = 'none'; Show = @(); Hung = @() } }
    $show = @()
    $hung = @()
    $grace = $false
    foreach ($w in $Windows) {
        if ($w.Hung) { $HiddenSince.Remove($w.Handle); $hung += $w.Handle; continue }
        if ($w.Visible) { $HiddenSince.Remove($w.Handle); continue }
        if (-not $HiddenSince.ContainsKey($w.Handle)) { $HiddenSince[$w.Handle] = $Now }
        if (($Now - $HiddenSince[$w.Handle]).TotalMilliseconds -ge $GraceMs) { $show += $w.Handle }
        else { $grace = $true }
    }
    if ($grace) { return [pscustomobject]@{ Status = 'grace'; Show = @(); Hung = @() } }
    [pscustomobject]@{ Status = 'done'; Show = $show; Hung = $hung }
}

# What a check found and did, as Restore-HiddenReiWindow returns it and Get-ReiWindowLogLine reads it:
# how many windows had the title (Found), how many it showed and appeared (Shown), how many of those
# ended up in front (InFront), how many were shown but stayed hidden without being hung (NotShown),
# the hung windows (Hung: handles, which cannot be shown) and the message of anything that failed
# (Error, $null if nothing did).
function New-ReiWindowResult([int]$Found = 0, [int]$Shown = 0, [int]$InFront = 0, [int]$NotShown = 0, $Hung = @(), [string]$Message) {
    [pscustomobject]@{ Found = $Found; Shown = $Shown; InFront = $InFront; NotShown = $NotShown; Hung = @($Hung); Error = $(if ($Message) { $Message } else { $null }) }
}

# After Show: waits until the window is on screen ('visible'), Windows calls it hung ('hung'), or
# $script:ReiWindowAppearMs are over ('hidden').
function Wait-ReiWindowShown([IntPtr]$Handle) {
    $deadline = [DateTime]::UtcNow.AddMilliseconds($script:ReiWindowAppearMs)
    while ($true) {
        if ([ReiWindowApi]::IsWindowVisible($Handle)) { return 'visible' }
        if ([ReiWindowApi]::IsHung($Handle)) { return 'hung' }
        if ([DateTime]::UtcNow -ge $deadline) { return 'hidden' }
        Start-Sleep -Milliseconds 250
    }
}

# Waits for a window titled $Title (the tab rei has just focused). Shows (maximised if $Maximized) and
# brings to the front any that stays hidden for the grace period, and notes any that is hung. Returns a
# New-ReiWindowResult; never throws, rei has already launched.
function Restore-HiddenReiWindow([Parameter(Mandatory)][string]$Title, [Parameter(Mandatory)][bool]$Maximized) {
    try {
        Initialize-ReiWindowApi
        $deadline = [DateTime]::UtcNow.AddMilliseconds($script:ReiWindowWaitMs)
        $hiddenSince = @{}
        do {
            $windows = @([ReiWindowApi]::Find($Title, $script:ReiWindowTitlePrefix))
            $step = Get-ReiWindowStep $windows $hiddenSince ([DateTime]::UtcNow) $script:ReiWindowGraceMs
            if ($step.Status -eq 'done') {
                $shown = 0; $inFront = 0; $notShown = 0
                $hung = @($step.Hung)
                foreach ($h in $step.Show) {
                    [ReiWindowApi]::Show($h, $Maximized)
                    $state = Wait-ReiWindowShown $h
                    if ($state -eq 'visible') {
                        $shown++
                        if ([ReiWindowApi]::BringToFront($h)) { $inFront++ }
                    } elseif ($state -eq 'hung') { $hung += $h }
                    else { $notShown++ }
                }
                return New-ReiWindowResult -Found $windows.Count -Shown $shown -InFront $inFront -NotShown $notShown -Hung $hung
            }
            Start-Sleep -Milliseconds 250
        } while ($step.Status -eq 'grace' -or [DateTime]::UtcNow -lt $deadline)   # a hidden window gets its whole grace period
        New-ReiWindowResult
    } catch { New-ReiWindowResult -Message $_.Exception.Message }
}

# What data/window.log says about a check (the result of Restore-HiddenReiWindow), or $null for
# nothing. A visible window, the usual case, is not logged. A window not found is: the check relies on
# Windows Terminal titling a hidden window like a shown one, and if it does not, this is how it shows.
function Get-ReiWindowLogLine($Result, [string]$Title, [DateTime]$Time) {
    $what = $null
    if ($Result.Error) { $what = 'the check failed: ' + $Result.Error }
    elseif (@($Result.Hung).Count -gt 0) {
        $what = 'is not responding: Windows Terminal hung while creating it, so its tabs run but it cannot be shown; the next rei says how to close it'
    } elseif ($Result.Shown -gt 0) {
        # Hidden by the startup bug, or sent to the notification area on purpose (Windows Terminal's
        # minimizeToNotificationArea): Windows does not say which, so the line names both.
        $what = 'was hidden (the startup bug, or sent to the notification area); it is shown again, ' + $(if ($Result.InFront -eq $Result.Shown) { 'in front' } else { 'but Windows kept it behind the active window' })
    } elseif ($Result.NotShown -gt 0) {
        $what = 'was hidden and stayed hidden when shown, though it was not hung'
    } elseif ($Result.Found -eq 0) {
        $what = 'not found within {0} s, so not checked' -f ($script:ReiWindowWaitMs / 1000)
    }
    if (-not $what) { return $null }
    '{0:yyyy-MM-ddTHH:mm:ss} the Rei window ({1}) {2}' -f $Time, $Title, $what
}

# One argument for a Windows command line, quoted so the program gets it back unchanged: backslashes
# count only before a quote, so those, and the ones before the closing quote, are doubled.
function ConvertTo-ReiProcessArg([string]$Value) {
    $q = [regex]::Replace($Value, '(\\*)"', { param($m) $m.Groups[1].Value + $m.Groups[1].Value + '\"' })
    $q = [regex]::Replace($q, '(\\+)$', { param($m) $m.Groups[1].Value + $m.Groups[1].Value })
    '"' + $q + '"'
}

# The background process: this file run with -Title (and -NotMaximized), in a new powershell.exe with
# no console window. With no console, Windows Terminal (when it is the default terminal) has no window
# to open for it. $Script is for tests/window.tests.ps1, which runs a script that echoes what it gets.
# Always Windows PowerShell 5.1, from where every Windows has it: not $PSHOME, which under PowerShell 7
# (rei.ps1 run from pwsh) is pwsh's folder, with no powershell.exe in it.
$script:ReiWindowScript = $PSCommandPath
$script:ReiWindowsPowerShell = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
function New-ReiWindowCheckProcess([string]$Title, [bool]$NotMaximized, [string]$Script = $script:ReiWindowScript) {
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $script:ReiWindowsPowerShell
    $psi.Arguments = '-NoLogo -NoProfile -NonInteractive -ExecutionPolicy Bypass -File {0} -Title {1}{2}' -f
        (ConvertTo-ReiProcessArg $Script), (ConvertTo-ReiProcessArg $Title), $(if ($NotMaximized) { ' -NotMaximized' } else { '' })
    $psi.UseShellExecute = $false
    $psi.CreateNoWindow = $true
    $psi
}

# Adds a line to window.log in $Dir (data/ by default), if there is one. Never throws: nothing can
# be shown if writing the log fails.
$script:ReiWindowLogDir = Join-Path (Split-Path -Parent $PSScriptRoot) 'data'
function Write-ReiWindowLog([string]$Line, [string]$Dir = $script:ReiWindowLogDir) {
    if (-not $Line) { return }
    try {
        if (-not (Test-Path -LiteralPath $Dir)) { New-Item -ItemType Directory -Path $Dir | Out-Null }
        Add-Content -LiteralPath (Join-Path $Dir 'window.log') -Value $Line -Encoding UTF8
    } catch { }
}

# window-hung.txt in $Dir: "<process id> <window handle>" of a hung Rei window, written by the check
# for the next rei to read. Never throws.
function Set-ReiHungWindow([int]$ProcessId, [IntPtr]$Handle, [string]$Dir = $script:ReiWindowLogDir) {
    try {
        if (-not (Test-Path -LiteralPath $Dir)) { New-Item -ItemType Directory -Path $Dir | Out-Null }
        Set-Content -LiteralPath (Join-Path $Dir 'window-hung.txt') -Value ('{0} {1}' -f $ProcessId, $Handle.ToInt64()) -Encoding ASCII
    } catch { }
}

# The id of the Windows Terminal process whose Rei window the check found hung, if that window is still
# hung, else $null. A note that no longer holds (the process closed, or the window recovered) is
# removed. $IsHung and $ProcessOf ask Windows; tests/window.tests.ps1 passes its own.
function Get-ReiHungWindowProcess([string]$Dir = $script:ReiWindowLogDir, [scriptblock]$IsHung, [scriptblock]$ProcessOf) {
    $file = Join-Path $Dir 'window-hung.txt'
    if (-not (Test-Path -LiteralPath $file)) { return $null }
    try {
        if (-not $IsHung -or -not $ProcessOf) {
            Initialize-ReiWindowApi
            if (-not $IsHung) { $IsHung = { param($h) [ReiWindowApi]::IsHung($h) } }
            if (-not $ProcessOf) { $ProcessOf = { param($h) [ReiWindowApi]::ProcessOf($h) } }
        }
        $parts = @((Get-Content -LiteralPath $file -Raw).Trim() -split '\s+')
        $id = 0; $handle = [long]0
        if ($parts.Count -eq 2 -and [int]::TryParse($parts[0], [ref]$id) -and [long]::TryParse($parts[1], [ref]$handle)) {
            $h = [IntPtr]$handle
            if ((& $ProcessOf $h) -eq $id -and (& $IsHung $h)) { return $id }
        }
    } catch { }
    Remove-Item -LiteralPath $file -Force -ErrorAction SilentlyContinue
    $null
}

# Starts the background process ($Process, from New-ReiWindowCheckProcess) and returns at once. If it
# does not start, no check runs, so that is logged like a check that failed: rei prints nothing about
# the check, and the log is the only place it can show.
function Start-ReiWindowCheck([System.Diagnostics.ProcessStartInfo]$Process, [string]$Title, [string]$LogDir = $script:ReiWindowLogDir) {
    try { [void][System.Diagnostics.Process]::Start($Process) }
    catch {
        $result = New-ReiWindowResult -Message ('the background process did not start: ' + $_.Exception.Message)
        Write-ReiWindowLog (Get-ReiWindowLogLine $result $Title (Get-Date)) $LogDir
    }
}

if ($HungProcess) {
    Get-ReiHungWindowProcess
} elseif ($Title -and $Background) {
    Start-ReiWindowCheck (New-ReiWindowCheckProcess $Title $NotMaximized) $Title
} elseif ($Title) {
    $result = Restore-HiddenReiWindow -Title $Title -Maximized (-not $NotMaximized)
    Write-ReiWindowLog (Get-ReiWindowLogLine $result $Title (Get-Date))
    $hung = @($result.Hung)
    if ($hung.Count -gt 0) {
        try { Initialize-ReiWindowApi; Set-ReiHungWindow ([ReiWindowApi]::ProcessOf($hung[0])) $hung[0] } catch { }
    }
}

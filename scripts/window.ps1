# Makes sure the Rei window can be seen. Keep this file ASCII-only.
#
# Sometimes Windows Terminal creates the Rei window hidden: the process and its tabs run, but nothing
# is on screen. Every later `rei` sends its tabs to that hidden window (-w rei), so rei seems to do
# nothing. It happened twice on 2026-12-02 right after running the installer, launched from Alacritty;
# it could not be reproduced on purpose. After launching, rei looks for the Rei window and shows it if
# it is hidden. Windows Terminal cannot be asked which window is named rei, so rei finds it by its
# title: a window's title is its focused tab's, and rei has just focused a tab titled with the kanji
# and the project name. Matching that exact title, not only the kanji, leaves alone other windows
# that happen to have a tab titled with the kanji.
#
# rei.ps1 runs `window.ps1 -Title <tab title> -Background`, which starts this file again in a new
# process with no console and returns at once: the check can take seconds and the C# below takes a
# moment to compile, so `rei` does not wait for it. That process cannot print, so a window it had to
# show, or could not find, is logged to data/window.log. Without -Background the check runs now;
# without -Title the file only defines its functions.
param([string]$Title, [switch]$NotMaximized, [switch]$Background)

function Initialize-ReiWindowApi {
    if ('ReiWindowApi' -as [type]) { return }
    Add-Type -TypeDefinition @'
using System; using System.Collections.Generic; using System.Runtime.InteropServices; using System.Text;
// A Windows Terminal window found by ReiWindowApi.Find.
public class ReiWindow { public IntPtr Handle; public bool Visible; }
public static class ReiWindowApi {
    delegate bool EnumProc(IntPtr h, IntPtr l);
    [DllImport("user32.dll")] static extern bool EnumWindows(EnumProc p, IntPtr l);
    [DllImport("user32.dll")] static extern int GetClassName(IntPtr h, StringBuilder s, int n);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int GetWindowText(IntPtr h, StringBuilder s, int n);
    [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
    [DllImport("user32.dll")] static extern bool ShowWindow(IntPtr h, int cmd);
    [DllImport("user32.dll")] static extern bool IsIconic(IntPtr h);
    // Shows a hidden window: maximised, or else as it was. A window sent to the notification area was
    // minimised before Windows Terminal hid it, and SW_SHOW would leave it minimised (on the taskbar
    // only), so a minimised one is restored; any other is shown as it is, keeping a maximised one so.
    public static void Show(IntPtr h, bool maximized) {
        ShowWindow(h, maximized ? 3 : (IsIconic(h) ? 9 : 5));   // SW_SHOWMAXIMIZED, SW_RESTORE, SW_SHOW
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
    // Windows Terminal windows with exactly this title.
    public static List<ReiWindow> Find(string title) {
        var found = new List<ReiWindow>();
        EnumWindows((h, l) => {
            var c = new StringBuilder(64); GetClassName(h, c, 64);
            if (c.ToString() == "CASCADIA_HOSTING_WINDOW_CLASS") {
                var t = new StringBuilder(256); GetWindowText(h, t, 256);
                if (t.ToString() == title) found.Add(new ReiWindow { Handle = h, Visible = IsWindowVisible(h) });
            }
            return true;
        }, IntPtr.Zero);
        return found;
    }
}
'@
}

# How long rei waits for a Rei window to appear, and how long a window must stay hidden before rei
# shows it: Windows Terminal titles a new window before it first shows it, so a window seen hidden
# once may just be starting.
$script:ReiWindowWaitMs = 4000
$script:ReiWindowGraceMs = 1500

# One look at the windows titled like the Rei window: what to do next. $Windows have Handle and
# Visible (ReiWindowApi.Find); $HiddenSince maps a handle to when it was first seen hidden, and is
# updated. Status is 'none' (no window yet: look again until the wait is over), 'grace' (a hidden
# window not yet hidden for $GraceMs: look again, whatever the wait) or 'done', with Show the handles
# to show: those hidden for the whole grace period. A window hidden once and then visible is left
# alone, and forgotten: if it is hidden again, its grace period starts over. Pure apart from
# $HiddenSince, so tests/window.tests.ps1 can run it without a screen.
function Get-ReiWindowStep($Windows, [hashtable]$HiddenSince, [DateTime]$Now, [int]$GraceMs) {
    $Windows = @($Windows)
    if ($Windows.Count -eq 0) { return [pscustomobject]@{ Status = 'none'; Show = @() } }
    $show = @()
    $grace = $false
    foreach ($w in $Windows) {
        if ($w.Visible) { $HiddenSince.Remove($w.Handle); continue }
        if (-not $HiddenSince.ContainsKey($w.Handle)) { $HiddenSince[$w.Handle] = $Now }
        if (($Now - $HiddenSince[$w.Handle]).TotalMilliseconds -ge $GraceMs) { $show += $w.Handle }
        else { $grace = $true }
    }
    if ($grace) { return [pscustomobject]@{ Status = 'grace'; Show = @() } }
    [pscustomobject]@{ Status = 'done'; Show = $show }
}

# What a check found and did, as Restore-HiddenReiWindow returns it and Get-ReiWindowLogLine reads it:
# how many windows had the title (Found), how many it had to show (Shown), how many of those ended up
# in front (InFront), and the message of anything that failed (Error, $null if nothing did).
function New-ReiWindowResult([int]$Found = 0, [int]$Shown = 0, [int]$InFront = 0, [string]$Message) {
    [pscustomobject]@{ Found = $Found; Shown = $Shown; InFront = $InFront; Error = $(if ($Message) { $Message } else { $null }) }
}

# Waits for a window titled $Title (the tab rei has just focused). Shows (maximised if $Maximized) and
# brings to the front any that stays hidden for the grace period. Returns a New-ReiWindowResult; never
# throws, rei has already launched.
function Restore-HiddenReiWindow([Parameter(Mandatory)][string]$Title, [Parameter(Mandatory)][bool]$Maximized) {
    try {
        Initialize-ReiWindowApi
        $deadline = [DateTime]::UtcNow.AddMilliseconds($script:ReiWindowWaitMs)
        $hiddenSince = @{}
        do {
            $windows = @([ReiWindowApi]::Find($Title))
            $step = Get-ReiWindowStep $windows $hiddenSince ([DateTime]::UtcNow) $script:ReiWindowGraceMs
            if ($step.Status -eq 'done') {
                $inFront = 0
                foreach ($h in $step.Show) {
                    [ReiWindowApi]::Show($h, $Maximized)
                    if ([ReiWindowApi]::BringToFront($h)) { $inFront++ }
                }
                return New-ReiWindowResult -Found $windows.Count -Shown (@($step.Show).Count) -InFront $inFront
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
    elseif ($Result.Shown -gt 0) {
        # Hidden by the startup bug, or sent to the notification area on purpose (Windows Terminal's
        # minimizeToNotificationArea): Windows does not say which, so the line names both.
        $what = 'was hidden (the startup bug, or sent to the notification area); it is shown again, ' + $(if ($Result.InFront -eq $Result.Shown) { 'in front' } else { 'but Windows kept it behind the active window' })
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

if ($Title -and $Background) {
    Start-ReiWindowCheck (New-ReiWindowCheckProcess $Title $NotMaximized) $Title
} elseif ($Title) {
    $result = Restore-HiddenReiWindow -Title $Title -Maximized (-not $NotMaximized)
    Write-ReiWindowLog (Get-ReiWindowLogLine $result $Title (Get-Date))
}

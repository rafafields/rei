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
# rei.ps1 runs `window.ps1 -Project <name> -Background`, which starts this file again in a new
# process with no console and returns at once: the check can take seconds and the C# below takes a
# moment to compile, so `rei` does not wait for it. That process cannot print, so a window it had to
# show is logged to data/window.log. Without -Background the check runs now; without -Project the
# file only defines its functions.
param([string]$Project, [switch]$Restored, [switch]$Background)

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
    [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int cmd);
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

# Waits for a window titled $Title (the tab rei has just focused). Shows (maximised if $Maximized) and
# brings to the front any that stays hidden for the grace period. Returns how many windows it had to
# show (Shown) and how many of those ended up in front (InFront); never throws, rei has already
# launched.
function Restore-HiddenReiWindow([Parameter(Mandatory)][string]$Title, [Parameter(Mandatory)][bool]$Maximized) {
    try {
        Initialize-ReiWindowApi
        $deadline = [DateTime]::UtcNow.AddMilliseconds($script:ReiWindowWaitMs)
        $hiddenSince = @{}   # handle -> first time it was seen hidden
        do {
            $now = [DateTime]::UtcNow
            $windows = [ReiWindowApi]::Find($Title)
            $stillWaiting = $false
            $toShow = @()
            foreach ($w in $windows) {
                if ($w.Visible) { continue }
                if (-not $hiddenSince.ContainsKey($w.Handle)) { $hiddenSince[$w.Handle] = $now }
                if (($now - $hiddenSince[$w.Handle]).TotalMilliseconds -ge $script:ReiWindowGraceMs) { $toShow += $w.Handle }
                else { $stillWaiting = $true }
            }
            if ($windows.Count -gt 0 -and -not $stillWaiting) {
                $inFront = 0
                foreach ($h in $toShow) {
                    [void][ReiWindowApi]::ShowWindow($h, $(if ($Maximized) { 3 } else { 5 }))   # SW_SHOWMAXIMIZED / SW_SHOW
                    if ([ReiWindowApi]::BringToFront($h)) { $inFront++ }
                }
                return [pscustomobject]@{ Shown = $toShow.Count; InFront = $inFront }
            }
            Start-Sleep -Milliseconds 250
        } while ($stillWaiting -or [DateTime]::UtcNow -lt $deadline)   # a hidden window gets its whole grace period
        [pscustomobject]@{ Shown = 0; InFront = 0 }
    } catch { [pscustomobject]@{ Shown = 0; InFront = 0 } }
}

# No console window for the background process: with none, Windows Terminal (when it is the default
# terminal) has no window to open for it.
if ($Project -and $Background) {
    try {
        $psi = New-Object System.Diagnostics.ProcessStartInfo
        $psi.FileName = Join-Path $PSHOME 'powershell.exe'
        $psi.Arguments = '-NoLogo -NoProfile -NonInteractive -ExecutionPolicy Bypass -File "{0}" -Project "{1}"{2}' -f
            (Join-Path $PSScriptRoot 'window.ps1'), ($Project -replace '"', '\"'), $(if ($Restored) { ' -Restored' } else { '' })
        $psi.UseShellExecute = $false
        $psi.CreateNoWindow = $true
        [void][System.Diagnostics.Process]::Start($psi)
    } catch { }
} elseif ($Project) {
    $title = [string][char]0x96F6 + ' ' + $Project
    $result = Restore-HiddenReiWindow -Title $title -Maximized (-not $Restored)
    if ($result.Shown -gt 0) {
        try {
            $dir = Join-Path (Split-Path -Parent $PSScriptRoot) 'data'
            if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir | Out-Null }
            $where = $(if ($result.InFront -eq $result.Shown) { 'in front' } else { 'but Windows kept it behind the active window' })
            $line = '{0:yyyy-MM-ddTHH:mm:ss} the Rei window ({1}) was hidden; it is shown again, {2}' -f (Get-Date), $Project, $where
            Add-Content -LiteralPath (Join-Path $dir 'window.log') -Value $line -Encoding UTF8
        } catch { }
    }
}

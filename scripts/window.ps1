# Makes sure the Rei window can be seen (dot-sourced by rei.ps1). Keep this file ASCII-only.
#
# Sometimes Windows Terminal creates the Rei window hidden: the process and its tabs run, but nothing
# is on screen. Every later `rei` sends its tabs to that hidden window (-w rei), so rei seems to do
# nothing. It happened twice on 2026-12-02 right after running the installer, launched from Alacritty;
# it could not be reproduced on purpose. After launching, rei looks for the Rei window and shows it if
# it is hidden. Windows Terminal cannot be asked which window is named rei, so rei finds it by its
# title: a window's title is its focused tab's, and rei has just focused a tab titled with the kanji
# and the project name. Matching that exact title, not only the kanji, leaves alone other windows
# that happen to have a tab titled with the kanji.

function Initialize-ReiWindowApi {
    if ('ReiWindowApi' -as [type]) { return }
    Add-Type -TypeDefinition @'
using System; using System.Collections.Generic; using System.Runtime.InteropServices; using System.Text;
public static class ReiWindowApi {
    delegate bool EnumProc(IntPtr h, IntPtr l);
    [DllImport("user32.dll")] static extern bool EnumWindows(EnumProc p, IntPtr l);
    [DllImport("user32.dll")] static extern int GetClassName(IntPtr h, StringBuilder s, int n);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int GetWindowText(IntPtr h, StringBuilder s, int n);
    [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
    [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int cmd);
    [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
    // Windows Terminal windows with exactly this title: handle and visibility.
    public static List<KeyValuePair<IntPtr, bool>> Find(string title) {
        var found = new List<KeyValuePair<IntPtr, bool>>();
        EnumWindows((h, l) => {
            var c = new StringBuilder(64); GetClassName(h, c, 64);
            if (c.ToString() == "CASCADIA_HOSTING_WINDOW_CLASS") {
                var t = new StringBuilder(256); GetWindowText(h, t, 256);
                if (t.ToString() == title) found.Add(new KeyValuePair<IntPtr, bool>(h, IsWindowVisible(h)));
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
# brings to the front any that stays hidden for the grace period. Returns the number of windows it had to show; never throws, rei has already
# launched.
function Show-ReiWindow([Parameter(Mandatory)][string]$Title, [Parameter(Mandatory)][bool]$Maximized) {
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
                if ($w.Value) { continue }
                if (-not $hiddenSince.ContainsKey($w.Key)) { $hiddenSince[$w.Key] = $now }
                if (($now - $hiddenSince[$w.Key]).TotalMilliseconds -ge $script:ReiWindowGraceMs) { $toShow += $w.Key }
                else { $stillWaiting = $true }
            }
            if ($windows.Count -gt 0 -and -not $stillWaiting) {
                foreach ($h in $toShow) {
                    [void][ReiWindowApi]::ShowWindow($h, $(if ($Maximized) { 3 } else { 5 }))   # SW_SHOWMAXIMIZED / SW_SHOW
                    [void][ReiWindowApi]::SetForegroundWindow($h)
                }
                return $toShow.Count
            }
            Start-Sleep -Milliseconds 250
        } while ($stillWaiting -or [DateTime]::UtcNow -lt $deadline)   # a hidden window gets its whole grace period
        0
    } catch { 0 }
}

# Makes sure the Rei window can be seen (dot-sourced by rei.ps1). Keep this file ASCII-only.
#
# Sometimes Windows Terminal creates the Rei window hidden: the process and its tabs run, but nothing
# is on screen. Every later `rei` sends its tabs to that hidden window (-w rei), so rei seems to do
# nothing. It happened twice on 2026-12-02 right after running the installer, launched from Alacritty;
# it could not be reproduced on purpose. After launching, rei looks for Rei windows (their title starts
# with the kanji, the tab title rei sets) and shows any that is hidden.

$script:ReiKanji = [string][char]0x96F6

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
    // Windows Terminal windows whose title starts with the prefix: handle and visibility.
    public static List<KeyValuePair<IntPtr, bool>> Find(string prefix) {
        var found = new List<KeyValuePair<IntPtr, bool>>();
        EnumWindows((h, l) => {
            var c = new StringBuilder(64); GetClassName(h, c, 64);
            if (c.ToString() == "CASCADIA_HOSTING_WINDOW_CLASS") {
                var t = new StringBuilder(256); GetWindowText(h, t, 256);
                if (t.ToString().StartsWith(prefix)) found.Add(new KeyValuePair<IntPtr, bool>(h, IsWindowVisible(h)));
            }
            return true;
        }, IntPtr.Zero);
        return found;
    }
}
'@
}

# Waits up to $TimeoutMs for a Rei window. Shows (maximised if $Maximized) and brings to the front any
# that is hidden. Returns the number of windows it had to show; never throws, rei has already launched.
function Show-ReiWindow([bool]$Maximized = $true, [int]$TimeoutMs = 4000) {
    try {
        Initialize-ReiWindowApi
        $shown = 0
        $deadline = [DateTime]::UtcNow.AddMilliseconds($TimeoutMs)
        do {
            $windows = [ReiWindowApi]::Find($script:ReiKanji)
            foreach ($w in $windows) {
                if (-not $w.Value) {
                    [void][ReiWindowApi]::ShowWindow($w.Key, $(if ($Maximized) { 3 } else { 5 }))   # SW_SHOWMAXIMIZED / SW_SHOW
                    [void][ReiWindowApi]::SetForegroundWindow($w.Key)
                    $shown++
                }
            }
            if ($windows.Count -gt 0) { return $shown }
            Start-Sleep -Milliseconds 250
        } while ([DateTime]::UtcNow -lt $deadline)
        $shown
    } catch { 0 }
}

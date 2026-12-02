# Settings that rei passes to Claude Code with `claude --settings <file>` (dot-sourced by rei.ps1).
# Keep this file ASCII-only. They add to your own ~/.claude/settings.json, they don't replace it:
# Claude Code merges hooks from every settings source (checked with Claude Code 2.1.334).

# Events the session collector listens to. PreToolUse is left out on purpose: PostToolUse already
# carries the tool and its duration, and every event costs a PowerShell start (~0.3 s of CPU).
$script:ReiSessionEvents = @('SessionStart', 'UserPromptSubmit', 'PostToolUse', 'PostToolUseFailure', 'Notification',
                             'Stop', 'StopFailure', 'PostCompact', 'SessionEnd')
$script:ReiToolEvents = @('PreToolUse', 'PostToolUse', 'PostToolUseFailure')

# Returns the settings as a hashtable, or $null when there is nothing to pass.
#   "statusLine": false  -> no Rei status line
#   "sessionLog": false  -> no session collector hooks
function New-ReiClaudeSettings($Config, [string]$ScriptsDir) {
    $settings = [ordered]@{}
    $ps = 'powershell -NoProfile -NonInteractive -ExecutionPolicy Bypass -File'
    if (-not ($Config.statusLine -is [bool] -and -not $Config.statusLine)) {
        $status = (Join-Path $ScriptsDir 'statusline.ps1').Replace([string][char]92, '/')
        $settings.statusLine = [ordered]@{ type = 'command'; command = "powershell -NoProfile -ExecutionPolicy Bypass -File $status"; refreshInterval = 120 }
    }
    if (-not ($Config.sessionLog -is [bool] -and -not $Config.sessionLog)) {
        $hook = (Join-Path $ScriptsDir 'session\hook.ps1').Replace([string][char]92, '/')
        $handler = [ordered]@{ type = 'command'; command = "$ps $hook"; async = $true; timeout = 10 }
        $hooks = [ordered]@{}
        foreach ($ev in $script:ReiSessionEvents) {
            $group = [ordered]@{}
            if ($script:ReiToolEvents -contains $ev) { $group.matcher = '*' }
            $group.hooks = @($handler)
            $hooks[$ev] = @($group)
        }
        $settings.hooks = $hooks
    }
    if ($settings.Count -eq 0) { return $null }
    $settings
}

<#
.SYNOPSIS
  Rei session collector: a Claude Code hook that appends one line per event to the session log.

.DESCRIPTION
  Registered by rei.ps1 in config/claude-settings.json, with "async": true, so it never makes
  Claude wait. Reads the hook JSON on stdin and writes data/sessions/<session_id>.jsonl.
  It records when things happen, never what was said: no prompts, no tool inputs or outputs.
  Format and fields: docs/session-log.md. ASCII-only file.
  Test:  '{"session_id":"t1","hook_event_name":"Stop","cwd":"C:/code/rei"}' | powershell -NoProfile -File hook.ps1
#>
$time = [DateTime]::Now.ToString('o')
$ErrorActionPreference = 'SilentlyContinue'
[Console]::InputEncoding = New-Object System.Text.UTF8Encoding($false)

# TrimStart: Windows PowerShell adds a BOM when it pipes text to another process (Claude Code doesn't).
try { $j = [Console]::In.ReadToEnd().TrimStart([char]0xFEFF) | ConvertFrom-Json } catch { exit 0 }
if (-not $j) { exit 0 }
. (Join-Path $PSScriptRoot 'log.ps1')
$sid = [string]$j.session_id
if (-not (Test-ReiSessionId $sid)) { exit 0 }

$rec = [ordered]@{ t = $time; ev = [string]$j.hook_event_name; cwd = [string]$j.cwd }
switch ($rec.ev) {
    'SessionStart' {
        $rec.source = [string]$j.source
        if ($j.model) { $rec.model = $j.model }
    }
    'PostToolUse' { $rec.tool = [string]$j.tool_name; $rec.id = [string]$j.tool_use_id; $rec.ms = $j.duration_ms }
    'PostToolUseFailure' {
        $rec.tool = [string]$j.tool_name; $rec.id = [string]$j.tool_use_id; $rec.ms = $j.duration_ms
        $rec.interrupt = [bool]$j.is_interrupt
    }
    'Notification' { $rec.kind = [string]$j.notification_type }
    'StopFailure' { $rec.error = [string]$j.error }
    'SessionEnd' { $rec.reason = [string]$j.reason }
    # PreToolUse is not registered by default (PostToolUse already has the duration); kept for
    # a "tool running now" view if one is added: tool name, nothing else.
    'PreToolUse' { $rec.tool = [string]$j.tool_name; $rec.id = [string]$j.tool_use_id }
}

$dir = Get-ReiSessionDir
[void](Add-ReiSessionLine $dir $sid ($rec | ConvertTo-Json -Compress -Depth 3))
if ($rec.ev -eq 'SessionStart') { Remove-ReiOldSessions $dir }
exit 0

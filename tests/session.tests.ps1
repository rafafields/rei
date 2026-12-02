# Tests for the session collector (scripts/session/*, statusline logging, claude-settings.ps1). ASCII only.
$ErrorActionPreference = 'Stop'
$scripts = (Resolve-Path (Join-Path $PSScriptRoot '..\scripts')).Path
. (Join-Path $PSScriptRoot 'assert.ps1')
. (Join-Path $scripts 'session\log.ps1')
. (Join-Path $scripts 'claude-settings.ps1')

$dir = Join-Path ([System.IO.Path]::GetTempPath()) "rei-session-test-$PID"
$env:REI_SESSION_DIR = $dir
$hook = Join-Path $scripts 'session\hook.ps1'
$statusline = Join-Path $scripts 'statusline.ps1'

function Send-Event([string]$Json) { $Json | powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File $hook }
function Read-Log([string]$Sid) {
    $path = Join-Path $dir "$Sid.jsonl"
    if (-not (Test-Path -LiteralPath $path)) { return @() }
    @(Get-Content -LiteralPath $path | Where-Object { $_ } | ForEach-Object { $_ | ConvertFrom-Json })
}

try {
    Test 'events are logged with time, type and folder' {
        Send-Event '{"session_id":"s1","hook_event_name":"SessionStart","cwd":"C:/code/demo","source":"startup"}'
        Send-Event '{"session_id":"s1","hook_event_name":"UserPromptSubmit","cwd":"C:/code/demo","prompt":"SECRET PROMPT"}'
        Send-Event '{"session_id":"s1","hook_event_name":"PostToolUse","cwd":"C:/code/demo","tool_name":"Bash","tool_use_id":"tu1","duration_ms":412,"tool_input":{"command":"SECRET INPUT"},"tool_response":"SECRET OUTPUT"}'
        Send-Event '{"session_id":"s1","hook_event_name":"Notification","cwd":"C:/code/demo","notification_type":"permission_prompt","message":"SECRET MESSAGE"}'
        Send-Event '{"session_id":"s1","hook_event_name":"Stop","cwd":"C:/code/demo","last_assistant_message":"SECRET ANSWER"}'
        $log = Read-Log 's1'
        Assert-Equal 5 $log.Count 'five lines'
        Assert-Equal 'SessionStart,UserPromptSubmit,PostToolUse,Notification,Stop' (($log | ForEach-Object { $_.ev }) -join ',') 'event order'
        Assert-Equal 'startup' $log[0].source 'session source'
        Assert-Equal 'Bash' $log[2].tool 'tool name'
        Assert-Equal 412 $log[2].ms 'tool duration'
        Assert-Equal 'permission_prompt' $log[3].kind 'notification type'
        Assert-Equal 'C:/code/demo' $log[4].cwd 'folder on every line'
        $t = [datetime]::MinValue
        Assert-True ([datetime]::TryParse($log[0].t, [ref]$t)) 'time is a date'
    }

    Test 'nothing that was said is stored' {
        $text = Get-Content -LiteralPath (Join-Path $dir 's1.jsonl') -Raw
        Assert-True ($text -notmatch 'SECRET') 'no prompt, tool input, output or message'
    }

    Test 'bad input is ignored without error' {
        'not json' | powershell.exe -NoProfile -ExecutionPolicy Bypass -File $hook
        Assert-Equal 0 $LASTEXITCODE 'exit code 0 on bad JSON'
        Send-Event '{"session_id":"../../evil","hook_event_name":"Stop"}'
        Assert-Equal 0 $LASTEXITCODE 'exit code 0 on a bad session id'
        Assert-True (-not (Test-Path -LiteralPath (Join-Path $dir '..\..\evil.jsonl'))) 'no file outside the log folder'
    }

    Test 'parallel hooks do not lose or mix lines' {
        $jobs = 1..8 | ForEach-Object {
            $evFile = Join-Path $dir "ev$_.json"
            New-Item -ItemType Directory -Force -Path $dir | Out-Null
            [System.IO.File]::WriteAllText($evFile, "{`"session_id`":`"par`",`"hook_event_name`":`"PostToolUse`",`"tool_name`":`"T$_`",`"duration_ms`":$_}")
            Start-Process -FilePath cmd.exe -PassThru -WindowStyle Hidden -ArgumentList "/c powershell.exe -NoProfile -ExecutionPolicy Bypass -File `"$hook`" < `"$evFile`""
        }
        $jobs | ForEach-Object { $_.WaitForExit(30000) | Out-Null }
        $log = Read-Log 'par'
        Assert-Equal 8 $log.Count 'eight lines'
        Assert-Equal 8 @($log | ForEach-Object { $_.tool } | Sort-Object -Unique).Count 'eight different tools'
    }

    Test 'status line logs the context share once per change, only for logged sessions' {
        $sl = '{"session_id":"s1","model":{"display_name":"Opus"},"cwd":"C:/code/demo","context_window":{"used_percentage":12,"context_window_size":200000,"current_usage":{"input_tokens":100,"output_tokens":50,"cache_creation_input_tokens":4000,"cache_read_input_tokens":20000}}}'
        $sl | powershell.exe -NoProfile -ExecutionPolicy Bypass -File $statusline | Out-Null
        $sl | powershell.exe -NoProfile -ExecutionPolicy Bypass -File $statusline | Out-Null
        ($sl -replace '"input_tokens":100', '"input_tokens":900') | powershell.exe -NoProfile -ExecutionPolicy Bypass -File $statusline | Out-Null
        ($sl -replace '"used_percentage":12', '"used_percentage":30' -replace '"input_tokens":100', '"input_tokens":36000') | powershell.exe -NoProfile -ExecutionPolicy Bypass -File $statusline | Out-Null
        $ctx = @(Read-Log 's1' | Where-Object { $_.ev -eq 'Context' })
        Assert-Equal 3 $ctx.Count 'three changes, three lines (same share, more tokens counts as a change)'
        Assert-Equal 24100 $ctx[0].tokens 'tokens = input + cache creation + cache read'
        Assert-Equal 24900 $ctx[1].tokens 'tokens change without a share change'
        Assert-Equal 30 $ctx[2].pct 'latest share'
        Assert-Equal 200000 $ctx[2].size 'window size'
        ($sl -replace '"s1"', '"not-rei"') | powershell.exe -NoProfile -ExecutionPolicy Bypass -File $statusline | Out-Null
        Assert-True (-not (Test-Path -LiteralPath (Join-Path $dir 'not-rei.jsonl'))) 'a session not started by rei gets no log'
    }

    Test 'old logs are removed at session start' {
        $old = Join-Path $dir 'old.jsonl'
        Set-Content -LiteralPath $old -Value '{}'
        (Get-Item -LiteralPath $old).LastWriteTime = (Get-Date).AddDays(-40)
        Send-Event '{"session_id":"s2","hook_event_name":"SessionStart","cwd":"C:/code/demo"}'
        Assert-True (-not (Test-Path -LiteralPath $old)) 'a 40-day-old log is gone'
        Assert-True (Test-Path -LiteralPath (Join-Path $dir 's1.jsonl')) 'recent logs stay'
    }

    Test 'claude settings: status line and async hooks' {
        $s = New-ReiClaudeSettings ('{}' | ConvertFrom-Json) $scripts
        $json = $s | ConvertTo-Json -Depth 8
        $back = $json | ConvertFrom-Json
        Assert-Match 'statusline\.ps1$' $back.statusLine.command 'status line'
        Assert-Equal 9 @($back.hooks.PSObject.Properties).Count 'nine events'
        Assert-True ($null -eq $back.hooks.PreToolUse) 'no PreToolUse'
        $h = @($back.hooks.PostToolUse)[0]
        Assert-Equal '*' $h.matcher 'tool events match every tool'
        Assert-True (@($h.hooks)[0].async -eq $true) 'async'
        Assert-Match 'session/hook\.ps1$' @($h.hooks)[0].command 'collector command'
        Assert-True ($null -eq @($back.hooks.Stop)[0].matcher) 'no matcher on non-tool events'
        Assert-True ($json -match '"hooks":\s*\[') 'hooks of an event are a JSON array, even with one entry'
    }

    Test 'claude settings: both off gives nothing to pass' {
        Assert-Null (New-ReiClaudeSettings ('{ "statusLine": false, "sessionLog": false }' | ConvertFrom-Json) $scripts) 'no settings'
        $only = New-ReiClaudeSettings ('{ "sessionLog": false }' | ConvertFrom-Json) $scripts
        Assert-True (-not $only.Contains('hooks')) 'no hooks with sessionLog false'
    }
} finally {
    Remove-Item -LiteralPath $dir -Recurse -Force -ErrorAction SilentlyContinue
}

Complete-Tests

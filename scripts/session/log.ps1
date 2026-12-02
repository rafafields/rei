# Session log helpers (dot-sourced by hook.ps1 and statusline.ps1). Keep this file ASCII-only.
# One JSONL file per Claude Code session in data/sessions/<session_id>.jsonl. Format: docs/session-log.md.

function Get-ReiSessionDir {
    if ($env:REI_SESSION_DIR) { return $env:REI_SESSION_DIR }
    [System.IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..\..\data\sessions'))
}

function Test-ReiSessionId([string]$Id) { $Id -match '^[A-Za-z0-9_-]{1,100}$' }

# Appends one line. Several hooks can run at once (parallel tool calls): the file is opened for
# writing by one process at a time and the others retry for up to about a second.
function Add-ReiSessionLine([string]$Dir, [string]$SessionId, [string]$Json) {
    if (-not (Test-Path -LiteralPath $Dir)) { New-Item -ItemType Directory -Force -Path $Dir | Out-Null }
    $path = Join-Path $Dir "$SessionId.jsonl"
    $bytes = (New-Object System.Text.UTF8Encoding($false)).GetBytes($Json + "`n")
    for ($i = 0; $i -lt 50; $i++) {
        try {
            $fs = [System.IO.File]::Open($path, [System.IO.FileMode]::Append, [System.IO.FileAccess]::Write, [System.IO.FileShare]::Read)
            try { $fs.Write($bytes, 0, $bytes.Length) } finally { $fs.Dispose() }
            return $true
        } catch [System.IO.IOException] {
            Start-Sleep -Milliseconds (10 + (Get-Random -Maximum 20))
        }
    }
    $false
}

# Deletes logs (and their .ctx files) not written to for $Days days.
function Remove-ReiOldSessions([string]$Dir, [int]$Days = 30) {
    if (-not (Test-Path -LiteralPath $Dir)) { return }
    $limit = (Get-Date).AddDays(-$Days)
    Get-ChildItem -LiteralPath $Dir -File | Where-Object { $_.Extension -in '.jsonl', '.ctx' -and $_.LastWriteTime -lt $limit } |
        Remove-Item -Force -ErrorAction SilentlyContinue
}

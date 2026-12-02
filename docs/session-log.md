# Session log

Every Claude Code session that `rei` starts writes a small log of **when** things happen: when you send a prompt, each tool Claude runs and how long it took, when it stops, when it waits for you, and how full the context window is. The panel can read it (a "session" section is planned) and you can chart it.

It records **when, never what**: no prompts, no answers, no tool inputs or outputs, no notification text.

## Where

`data/sessions/<session_id>.jsonl` in the Rei folder, one file per session, one JSON object per line. `data/` is git-ignored. Logs not written to for 30 days are deleted when a new session starts.

Sessions you start without `rei` are not logged.

## How it works

- `rei` writes `config/claude-settings.json` and starts Claude Code with `--settings` on it. Besides the status line, that file registers `scripts/session/hook.ps1` as an **async** hook for the events below: Claude never waits for it. Your own hooks in `~/.claude/settings.json` keep running; Claude Code adds these to them.
- The status line (`scripts/statusline.ps1`) adds a `Context` line when the share of the context window changes, only for sessions that already have a log.
- Turn it off with `"sessionLog": false` in `config/projects.json`.

Cost: each event starts Windows PowerShell, about 0.3 s of CPU on a mid-range laptop, in the background. `PreToolUse` is not registered for that reason (`PostToolUse` already carries the tool and its duration).

## Lines

Every line has:

| Field | Meaning |
|---|---|
| `t` | Local time with offset (ISO 8601), taken when the hook starts. Async hooks start a fraction of a second after the event (~0.3 s), so use it for minutes and seconds, not milliseconds. |
| `ev` | Event: one of the table below. |
| `cwd` | Claude Code's working folder (hook events only). |

| `ev` | When | Extra fields |
|---|---|---|
| `SessionStart` | Session starts, resumes, is cleared or compacted | `source` (`startup`, `resume`, `clear`, `compact`), `model` when Claude Code sends it |
| `UserPromptSubmit` | You send a prompt | none |
| `PostToolUse` | A tool finished | `tool`, `id` (tool use id), `ms` (duration) |
| `PostToolUseFailure` | A tool failed | `tool`, `id`, `ms`, `interrupt` |
| `Notification` | Claude Code notifies you (waiting for input, asking permission...) | `kind` (`notification_type`) |
| `Stop` | Claude finished its answer | none |
| `StopFailure` | The turn ended in an API error | `error` |
| `PostCompact` | The conversation was compacted | none |
| `SessionEnd` | Session ends | `reason` |
| `Context` | The context window changed (from the status line, after each answer) | `pct` (0 to 100, as Claude Code rounds it), `tokens` (exact tokens in the window: input + cache creation + cache read; null right after `/compact`), `size` (window size in tokens) |

## Reading it

- **Claude working**: from `UserPromptSubmit` to `Stop`.
- **Waiting for you**: from `Stop` (or a `Notification`) to the next `UserPromptSubmit`.
- **Context spent on a stretch**: `tokens` of the last `Context` before it ends minus that of the last one before it starts. Use `tokens`, not `pct`: with a 1M window one point of `pct` is 10,000 tokens.

```powershell
Get-Content data\sessions\<id>.jsonl | ConvertFrom-Json | Format-Table t, ev, tool, ms, pct
```

Lines are only appended, never rewritten. New fields may be added; existing ones keep their meaning (the format is part of the rei-api contract, see [extending.md](extending.md)).

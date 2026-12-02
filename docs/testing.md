# Testing

```powershell
.\scripts\test.ps1
```

Runs every `tests\*.tests.ps1`, each in its own Windows PowerShell process, then the installer's tests (`npm test`, skipped if Node is not installed). It exits with code 1 if anything fails.

The same script runs on GitHub Actions (`.github/workflows/test.yml`) on every push and pull request, on a clean Windows with Windows PowerShell 5.1: no `config/projects.json`, no Windows Terminal, no Claude Code. Tests must pass there too, so they never depend on your machine.

## Writing tests

- PowerShell tests use `tests/assert.ps1`, a few helpers with no dependencies (`Test`, `Assert-Equal`, `Assert-Match`, `Assert-True`, `Assert-Null`, `Complete-Tests`). Windows PowerShell 5.1 only ships Pester 3, so Rei doesn't use Pester.
- One file per area, named `<area>.tests.ps1`. End it with `Complete-Tests`.
- Test the logic, not the screen: build the context a function gets, call it, check what it returns (`layout.tests.ps1` checks the `wt` sub-commands without opening Windows Terminal).
- Anything written to disk goes to a folder under `$env:TEMP`, removed in a `finally`. Use the environment overrides: `REI_CONFIG` for the config file, `REI_SESSION_DIR` for session logs.
- Keep test files ASCII-only, like every other PowerShell file in Rei.

## By hand

Some things only show on a real screen. After changing them, check them yourself:

- `rei <project> -DryRun`, then `rei <project>`: the panes open where they should.
- `scripts\panel.ps1 -Name <project> -TestSection <name>` for each section.
- A real Claude Code session started by `rei`, then `data\sessions\<id>.jsonl` (see [session-log.md](session-log.md)).

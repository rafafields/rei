# Rei: instructions for Claude Code

Rei (零) is a terminal workspace for Windows: Windows Terminal, one tab per project in a single shared window (`-w rei`), with Claude Code on the left, a project panel on the right. Scripts are Windows PowerShell 5.1 (no PowerShell 7 syntax: no `&&`, `??`, ternaries). Only `installer/` is Node.

## Two layers: customise in config/

Rei is a **core** (the repository, replaced by updates) and the user's **layer** in `config/` (git-ignored, never touched by updates). When customising Rei for a user, change only `config/`, through the extension points in `docs/extending.md`. Touch the core only when no extension point can do it; then add the file and the reason to `config/CUSTOMISED.md` and tell the user that file will conflict on updates.

## What the user may ask you to change

| Request | Where |
|---|---|
| Colours / palette | `rei -Customize` (main and secondary colour; it writes the Windows Terminal fragment and `colors` in `config/projects.json`), or `colors` in `config/projects.json` by hand for the panel and status line. Every non-neutral colour is a shade of red unless the user says otherwise. Changing the defaults in `theme/rei.json` and `scripts/common.ps1` is work on Rei itself, not a customisation. |
| What the panel shows | Add or edit a **section** in `config/widgets/` (with the `# rei-api: 1` header) and list it in `panel.sections`. Read `docs/sections.md` first and follow its rules. Never edit `scripts/panel.ps1` or `scripts/sections.ps1` for this. |
| Panes next to Claude Code (lazygit, a monitor...) | `layout.panes` in `config/projects.json` (see `docs/launcher.md`, `docs/catalog.md` and `docs/recipes/`). External programs Rei knows: `catalog/panes.json`. |
| The layout itself (panel below, other arrangements) | `config/layout.ps1` with `# rei-api: 1` and `Get-ReiLayout` (see `docs/extending.md`). Never edit `scripts/layout.ps1` or `scripts/rei.ps1` for this. |
| Status line segments | `scripts/statusline.ps1` (core: no extension point yet; note it in `config/CUSTOMISED.md`). |
| Layout ratio, projects, panel options | `config/projects.json` (see `docs/launcher.md`) |

## Rules

- `config/projects.json` is the user's data and is git-ignored: edit it, never overwrite it or commit it.
- Do not touch Windows Terminal's `settings.json`, the Rei fragment or the PowerShell profile directly. Use `node installer/index.mjs` (it writes the fragment and replaces only the marked profile block).
- A new section is done only when `scripts\panel.ps1 -Name <project> -TestSection <name>` prints OK.
- After changing a script, run `rei <project> -DryRun` to check it still parses and lays out.
- When working on Rei itself, run `scripts\test.ps1` before saying a change is done.
- Update the matching file in `docs/` when behaviour changes.
- When working on Rei itself (not customising it for a user), add a line under `[Unreleased]` in `CHANGELOG.md` for every change a user would notice. Versions, tags and releases follow `docs/releasing.md`; the version number lives only in `package.json`.

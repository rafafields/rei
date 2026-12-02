# Catalog of panes

The column next to Claude Code is a stack of panes (`layout.panes`, see [launcher.md](launcher.md#layout)). By default it holds the Rei panel alone. The catalog lists external programs that work well in that column, for when you prefer an established tool to what the panel shows.

None of them comes with Rei and Rei installs none of them. You choose, you install, you add it to your config.

```powershell
rei -Catalog
```

lists the programs, says which ones you already have and how to install the others. The installer (`rei -Customize`) asks the same question and can install them with `winget` for you.

## What is in it

| Id | Program | For | Install |
|---|---|---|---|
| `lazygit` | [lazygit](https://github.com/jesseduffield/lazygit) | Git in full: stage by line, commit, branches, rebase. | `winget install --id JesseDuffield.lazygit --exact` |
| `gitui` | [gitui](https://github.com/gitui-org/gitui) | Git like lazygit, lighter and faster on big repositories. | `winget install --id StephanDilly.gitui --exact` |
| `btm` | [bottom](https://github.com/ClementTsang/bottom) | Processes, CPU, memory and network, in more detail than the panel. | `winget install --id Clement.bottom --exact` |
| `yazi` | [Yazi](https://github.com/sxyazi/yazi) | File manager with previews. | `winget install --id sxyazi.yazi --exact` |

The catalog is short on purpose: one or two programs for each need, tried in a 1/4 column. The column fits two or three panes before none of them is usable.

## Add one

In `config/projects.json`, top to bottom:

```json
"layout": { "panes": [ "catalog:lazygit", "builtin:panel" ] }
```

`catalog:<id>` brings the program's arguments and a relative height (`size`) that suits it. Your own `size` wins:

```json
"layout": { "panes": [ { "command": "catalog:lazygit", "size": 1 }, "builtin:panel" ] }
```

If the program is not installed, the pane is left out and the rest of the column opens. `rei <project> -DryRun` says which pane it skipped and the `winget` line to install it.

## Programs outside the catalog

Any program on `PATH` works without the catalog: `"lazygit"` or `{ "command": ["btm", "--basic"], "size": 2 }`. The catalog only saves you from looking up the arguments and the install command.

## Adding to the catalog

`catalog/panes.json`, one entry per program: `id` (lowercase, what goes after `catalog:`), `name`, `category`, `description` (one line: what it gives that the panel does not), `command` (an array, the program first), `size`, `winget` (the exact winget id) and `url`. `scripts/test.ps1` checks every entry. Before adding one, open it in a 1/4 column next to Claude Code for a few days.

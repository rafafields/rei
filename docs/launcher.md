# Launcher and layout

`scripts/rei.ps1` is the `rei` command. Every selected project becomes a tab of one shared Windows Terminal window (named `rei`): a second `rei` command adds its projects as tabs to that window instead of opening another. Each tab is titled with the kanji 零 and the project name, and holds two panes in the project's directory: Claude Code on the left and the panel on the right.

## Command line

```
rei [name ...] [-All] [-List] [-DryRun]
rei -Add [-DryRun]
rei -Config | -Customize | -Uninstall | -Version | -Help
```

| Argument | Effect |
|---|---|
| none | Numbered menu. Accepts several numbers, comma-separated. |
| `name ...` | Launch these projects. An unknown name fails and lists the known ones. |
| `-All` | Launch every project in the list. |
| `-List` | Print the list. A `!` marks a directory that does not exist. |
| `-Add` | Add a project to `config/projects.json`. Asks, like the installer, for the project folder (a relative path counts from where you are; empty cancels) and then for the name for the command (Enter takes the folder name in lowercase, with dashes for spaces). A folder that does not exist or is already in the list, and a name already used or with spaces, are explained and asked again. The rest of the file is kept. With `-DryRun` it only says what it would add. |
| `-DryRun` | Print the `wt` command line it would run; launch nothing. |
| `-Config` | Change your current directory to the folder Rei is installed in (the `rei` function in your profile does this; run as a script it prints the path and opens it in Explorer). |
| `-Customize` | Run the installer again (`installer/index.mjs --customize`): projects, colours, font and panel options, with your current values as defaults. Needs Node. |
| `-Uninstall` | Run the uninstaller (`--uninstall`): removes the theme imports and the profile block, keeps the folder and your projects. |
| `-Version` | Print the installed version (read from `package.json`). |
| `-Help` | Print this list of commands. |

A project whose directory does not exist is skipped with a warning. If Windows Terminal (`wt`) or `claude` cannot be found, the command stops with a message.

## Configuration file

Read from `config/projects.json`, or from the path in the `REI_CONFIG` environment variable.

```json
{
  "layout": { "claudeRatio": 0.75, "panes": ["builtin:panel"] },
  "statusLine": true,
  "panel": { "system": true },
  "projects": [
    { "name": "my-project", "path": "C:/code/my-project", "check": "npm test", "dev": true }
  ]
}
```

Everything except `projects` is optional.

| Key | Default | Meaning |
|---|---|---|
| `projects[].name` | required | Name used on the command line. |
| `projects[].path` | required | Working directory for both panes. |
| `projects[].check` | none | Command the panel runs when you press `c`. |
| `projects[].dev` | auto | Force "development project" on or off. Auto-detected from `package.json`, `pyproject.toml`, `go.mod`, `Cargo.toml`, `*.csproj` and similar files. |
| `layout.claudeRatio` | `0.75` | Share of the tab for Claude Code (0.3 to 0.9). The column of panes gets the rest. |
| `layout.panes` | `["builtin:panel"]` | The column next to Claude Code, from top to bottom. Each entry is `"builtin:panel"` (the Rei panel), a program from the [catalog](catalog.md) (`"catalog:lazygit"`), the name of a program on `PATH` (`"lazygit"`), or `{ "command": ["btm", "--basic"], "size": 2 }` with arguments and a relative height. A program that is not installed is left out without an error. `[]` = no column. See [recipes](recipes/README.md). |
| `layout.maximized` | `true` | `false` opens the window at Windows Terminal's default size instead of maximized. |
| `special` | none | Older form, still read when there is no `layout.panes`: an array runs that command instead of the panel, `false` means no column. |
| `statusLine` | `true` | `false` stops `rei` from passing its status line to Claude Code. |
| `sessionLog` | `true` | `false` stops `rei` from registering the session collector hooks. See [session-log.md](session-log.md). |
| `panel.system` | `true` | `false` hides memory and disk in the panel. |
| `bar` | `"block"` | Progress bar style in the panel and the status line: `"block"` (full blocks), `"|"` or `"/"`. |
| `panel.sections` | git, ports, check, system | Which panel sections show and in what order. See [sections.md](sections.md). |
| `colors` | Rei reds | Colours of the panel and status line (`accent`, `bad`, `warn`, `info`, `branch`, `ok`, `barOn`, `barOff`, hex without `#`). Written by the installer from the main and secondary colours you pick; you can edit them by hand. |
| `theme` | none | What the installer chose (`primary`, `secondary`, `font.family`, `font.size`), kept so `rei -Customize` can offer it again. |

## Layout

`rei` builds a single `wt` command line and starts it:

```
wt -w rei --maximized new-tab -p Rei --title "零 <name>" --suppressApplicationTitle -d <dir> claude --settings <file> ; split-pane -V -s 0.25 -p "Rei Panel" ... panel.ps1 -Name <name> ; move-focus left ; ... ; focus-tab -p
```

- `-w rei`: a named window. The first `rei` command creates it; later ones (from any terminal) add tabs to it. Close the window and the next `rei` creates a new one. `--maximized` only applies when the window is created.
- `--title "零 <name>"` with `--suppressApplicationTitle`: the tab label is the kanji and the project name, and neither Claude Code nor the panel renames it.
- `split-pane -V -s 0.25`: the column is a native vertical split with the share left by `layout.claudeRatio`. Each further pane of `layout.panes` is a `split-pane -H` inside it, sized by its `size`. Drag the dividers with the mouse; `Alt+Shift+Arrows` resizes from the keyboard.
- The sub-commands of each tab come from `Get-ReiLayout` in `scripts/layout.ps1`, or from your `config/layout.ps1` if you wrote one ([extending.md](extending.md)).
- `-p Rei`: the profile installed by the installer (colours, font, padding), used only if the fragment exists. The panel pane uses `Rei Panel`, the same profile with text at 85 % of the size (10 pt when the font is 12 pt); run `rei -Customize` once to install it.
- After the tabs are created, the first tab of this command is focused (`focus-tab -p` once per extra tab) and the cursor is in Claude Code in every tab.
- Then `rei` checks that the Rei window can be seen. Windows Terminal has sometimes created it hidden: its tabs run but nothing is on screen, and every later `rei` adds tabs to that invisible window. If so, the window is shown (maximised unless `layout.maximized` is `false`, in front) and a line is added to `data/window.log`, saying whether it ended up in front (Windows may keep a window behind the active one when a background process asks). A Rei window you sent to the notification area (Windows Terminal's `minimizeToNotificationArea`) is hidden too, so `rei` brings it back the same way; the log line names both causes, since Windows does not say which it was. The check runs in a background process with no window (`scripts/window.ps1 -Background`), so `rei` returns at once and prints nothing about it. It looks for the window titled like the tab `rei` has just focused (`零 <name>` of the first project opened), so another Windows Terminal window with a tab titled 零 is left alone, and waits up to 4 seconds for it to appear. A hidden window is also matched by `零 ` alone, since a stuck window keeps the title it was created with. If none appears, that is noted in `data/window.log` too (the check relies on Windows Terminal titling a hidden window like a shown one), and so is a check that failed or a background process that did not start; a window that is visible, the usual case, is not logged. Windows Terminal titles a new window a moment before showing it, so a window counts as hidden only if it is still hidden 1.5 seconds after the check first saw it. A `config/layout.ps1` that gives the first tab another title turns the check off in effect: no window matches and nothing is shown.
- Windows Terminal has also created the Rei window **hung** (not responding) from the start: hidden, and impossible to show. The check notes it in `data/window.log` and in `data/window-hung.txt`, and the next `rei` opens nothing: it says the window is not responding and gives the command to close that Windows Terminal (`Stop-Process -Id <id>`), which also closes the tabs in it, Claude Code sessions included. Once it is closed, `rei` creates a new window. The note is dropped as soon as that process is gone or its window responds again.

`claude` is started from its full path (`Get-Command claude`), so it also works when it is a `.exe` outside the profile's `PATH`.

## Install the command

`scripts/install.ps1` adds a `rei` function to your PowerShell profile between `# >>> rei >>>` and `# <<< rei <<<` markers. Running it again updates the block instead of duplicating it.

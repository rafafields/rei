# Extending Rei

Rei has two layers:

- **The core**: everything in the repository (`scripts/`, `theme/`, `installer/`). Updates replace it.
- **Your layer**: `config/`. Git-ignored, so updates never touch it. Every change you (or Claude Code) make to Rei goes here.

Each place where your layer plugs into the core is an **extension point**. Change Rei through them, never by editing the core: an edited core file is a conflict on every update.

## Extension points

| What | Where | Docs |
|---|---|---|
| Projects, ratio, panel options, colours | `config/projects.json` | [launcher.md](launcher.md) |
| Panes in the column next to Claude Code | `layout.panes` in `config/projects.json` | [launcher.md](launcher.md#layout), [catalog](catalog.md), [recipes](recipes/README.md) |
| The whole layout of a tab | `config/layout.ps1` | below |
| Panel sections | `config/widgets/<name>.ps1` | [sections.md](sections.md) |
| Colours of the panel and status line | `colors` in `config/projects.json` | [launcher.md](launcher.md) |
| Colours and font of Windows Terminal | `rei -Customize` (writes the Rei fragment) | [theme.md](theme.md) |

If what you want has no extension point and you must edit a core file, write down the file and why in `config/CUSTOMISED.md`. Updates will read it to warn you where a conflict is coming.

## rei-api: the contract

The files you write in `config/` (`layout.ps1`, `widgets/*.ps1`) talk to the core through a contract with a number: **rei-api**. This Rei uses **rei-api 1**. Start each of your files with:

```powershell
# rei-api: 1
```

- A file without the header is taken as rei-api 1.
- A file with another number is not loaded: `rei` prints why and uses the default instead (the default layout, or an error line in the panel for a section). Nothing breaks.
- rei-api only goes up when a file written for the previous number would stop working. It is listed under **Breaking** in `CHANGELOG.md` with what to change.

What rei-api 1 promises is below (layout) and in [sections.md](sections.md) (sections): the fields of `$ctx`, the helpers and what you must return. Anything else in the core can change without notice.

## config/layout.ps1

Replaces the default layout of every tab. It must define `Get-ReiLayout`, which gets one `$ctx` per project and returns the Windows Terminal sub-commands for that tab, in order. The first one must come from `New-ReiTab`. `rei` joins them with ` ; ` and starts `wt`.

```powershell
# rei-api: 1
function Get-ReiLayout($Ctx) {
    New-ReiTab $Ctx
    New-ReiStack $Ctx $Ctx.Panes -First H -Share (1 - $Ctx.Ratio) -Then V
    'move-focus up'
}
```

If `Get-ReiLayout` throws or returns something that does not start with `new-tab`, `rei` prints a warning and uses the default layout. Check yours with `rei <project> -DryRun`.

### $ctx (rei-api 1)

| Field | Meaning |
|---|---|
| `Api` | The rei-api number of this Rei. |
| `Name`, `Dir` | Project name and full path of its folder. |
| `Title` | Tab title (the kanji and the project name). |
| `Ratio` | `layout.claudeRatio`: share of the tab for Claude Code (0.3 to 0.9). |
| `Claude` | Command line that starts Claude Code, as an array. |
| `Panes` | The panes of `layout.panes`, already resolved: each one `@{ Name; Command; Size }`. Programs that are not installed are already left out. |
| `ProfileArgs`, `PanelProfileArgs` | `-p` arguments for the Rei profiles (empty if the installer has not run). |

### Helpers (rei-api 1)

| Helper | Returns |
|---|---|
| `New-ReiTab $Ctx` | The `new-tab` sub-command running Claude Code in the project folder. |
| `New-ReiSplit $Ctx $Pane V\|H $Size` | One `split-pane` of the focused pane: `V` to the right, `H` below; `$Size` is the share the new pane takes (0 to 1). Focus moves to it. |
| `New-ReiStack $Ctx $Panes -First V\|H -Share x -Then H\|V` | A stack of panes: the first splits off `-First` taking `-Share` of the tab, the rest split `-Then` inside it by their relative `Size`. Focus ends on the last one. |
| `ConvertTo-ReiWtArg $s` | One argument quoted and escaped for the `wt` command line. |
| `Format-ReiSize $x` | A size written with a dot, whatever the locale. |

Other sub-commands (`move-focus left`, `focus-pane -t 0`...) are plain strings: see the [Windows Terminal command line docs](https://learn.microsoft.com/windows/terminal/command-line-arguments).

## Recipes

Tested examples in [recipes/](recipes/README.md): three panes in the column, and the column below Claude Code instead of to its right.

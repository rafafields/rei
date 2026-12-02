# Recipes

Small, tested changes to Rei that live in your `config/` folder, so updates never overwrite them. Each one is checked by `scripts/test.ps1`.

| Recipe | What it does | How |
|---|---|---|
| [three-panes.json](three-panes.json) | Three panes in the right-hand column: lazygit (twice as tall), the Rei panel and a system monitor (`btm`). | Merge the `layout` key into `config/projects.json`. |
| [panel-below.ps1](panel-below.ps1) | The column goes below Claude Code instead of to its right. | Copy it to `config/layout.ps1`. |

## Three panes in the column

`layout.panes` lists the panes from top to bottom. `size` is relative: with sizes 2, 1 and 1, lazygit gets half of the column. Both programs come from the [catalog](../catalog.md): `catalog:lazygit` brings its default size (2), and `btm` sets its own. A program that is not installed is left out without an error, so the same config works on a machine that lacks it. `rei <project> -DryRun` says which panes it skipped and how to install them; `rei -Catalog` lists them all.

## Panel below

`config/layout.ps1` replaces the default layout. It must start with `# rei-api: 1` and define `Get-ReiLayout`, which returns the Windows Terminal sub-commands for one tab, starting with `New-ReiTab`. With the recipe, `layout.claudeRatio` is the share of the height for Claude Code. Delete `config/layout.ps1` to go back to the default.

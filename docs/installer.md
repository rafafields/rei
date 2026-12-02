# Installer

An interactive assistant built with [@clack/prompts](https://github.com/bombshell-dev/clack). Needs Node 18 or later.

```powershell
npx github:rafafields/rei            # clones the repo, installs its dependencies, and installs
node installer/index.mjs             # from an existing checkout
node installer/index.mjs --dry-run   # show what it would do, change nothing
node installer/index.mjs --uninstall # remove the Rei fragment and the profile block
node installer/index.mjs --customize # the whole process again, with every customisation question (this is `rei -Customize`)
node installer/index.mjs --claude    # only open Claude Code to customise the panel again
```

## What it does

**Going back:** press `Esc` in any step to return to the previous one; your answers are kept as the defaults. At the first step, `Esc` (or Ctrl+C) leaves the installer without changing anything.

1. Checks Windows, Windows Terminal, PowerShell 5.1, Claude Code and git, and says how to install what is missing.
2. Asks where to install (or uses the checkout it runs from) and clones the repo if needed.
3. Asks for your projects (folder is validated, optional check command) and writes `config/projects.json`.
4. Asks for the **main colour** (a list or any hex code) and, if you want, **secondary colours**. Every non-neutral colour of the theme is rotated to your hue (the neon green of diffs stays) and text colours keep a 4.5:1 contrast. A too-dark colour is lifted and the installer tells you.
5. Asks for the **font** (and size). **JetBrains Mono Nerd Font is Rei's font**: it comes first and is selected unless you already chose another one. If it is not installed, the installer offers to install it with `winget` (`DEVCOM.JetBrainsMonoNerdFont`). You can also keep Windows Terminal's default, pick Cascadia Code or Consolas (they ship with Windows), or type any other name.
6. Optionally asks for the layout ratio, memory and disk in the panel and the status line.
7. Asks which programs from the [catalog](catalog.md) go in the column next to Claude Code (lazygit, bottom...). None is selected by default: the column is the Rei panel alone. The ones you pick go on top of the panel; if one is not installed, it offers to install it with `winget`, and never installs anything without asking. Programs you added to `layout.panes` by hand, and the sizes you set, are kept.
8. Shows a summary and asks for confirmation before touching anything.
9. Writes the Windows Terminal fragment (profile and colour scheme "Rei", with your colours and font) to `%LOCALAPPDATA%\Microsoft\Windows Terminal\Fragments\rei\rei.json`. Your `settings.json` is not touched. Restart Windows Terminal afterwards.
10. Runs `scripts/install.ps1` to add the `rei` function to your PowerShell profile (it also handles `rei -Config`).
11. Asks whether to open Claude Code in the repo (on by default), with one instruction: follow [customise-with-claude.md](customise-with-claude.md). Claude asks what you want to see in the panel, says what each section will read before writing it, creates it in `config/widgets/`, validates it with `-TestSection` and lists what it changed and how to undo it. See [sections.md](sections.md) for the rules it follows.

Running it again changes options without duplicating anything: the fragment is overwritten and the profile block is replaced between its markers.

## Uninstall

`rei -Uninstall` (or `--uninstall`) asks for confirmation, then removes the fragment and the profile block. It keeps the repo folder and `config/projects.json`; delete the folder yourself if you want it gone.

## Tests

`npm test` runs the pure parts (colour maths, config merge, fragment building, catalog choice).

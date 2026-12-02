# Changelog

All notable changes to Rei are listed here. The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/) and versions follow [Semantic Versioning](https://semver.org/) while in 0.x: a minor version for new features or a change of the `rei-api` contract, a patch version for fixes.

Changes that break files in your `config/` folder go under **Breaking**, with what to do about them.

## [Unreleased]

### Added

- `rei -Add`: adds a project from the terminal. Asks, like the installer, for the folder and then the name for the command (the folder name by default); a folder already in the list or a name already used is asked again. Keeps the rest of `config/projects.json`.
- `layout.panes`: the column next to Claude Code is a stack of panes, from top to bottom: the Rei panel (`builtin:panel`), any program on `PATH` (lazygit, a system monitor...) and relative heights with `size`. A program that is not installed is left out without an error; `-DryRun` says which and why.
- Catalog of panes (`catalog/panes.json`): external programs that work in the column (lazygit, gitui, bottom, Yazi), with their arguments, size and winget id. Add one with `"catalog:<id>"` in `layout.panes`; none is installed by Rei. `rei -Catalog` lists them and says which you have. A missing one is skipped with the `winget` line to install it. The installer asks which ones to put in the column (none by default) and offers to install them with `winget`. See `docs/catalog.md`.
- `config/layout.ps1`: replace the whole layout of a tab with your own `Get-ReiLayout`, built from the helpers in `scripts/layout.ps1`. If it fails, `rei` warns and uses the default layout.
- rei-api 1: the contract between Rei and your files in `config/`, declared with a `# rei-api: 1` header. Files for another rei-api are not loaded, with a message. Files without the header count as rei-api 1, so existing widgets keep working.
- `docs/extending.md` (extension points and the rei-api 1 contract) and `docs/recipes/` (three panes in the column; the column below Claude Code).
- `scripts/test.ps1`: runs the PowerShell tests in `tests/` (no dependencies) and the installer's tests. It also runs on GitHub Actions on a clean Windows with Windows PowerShell 5.1, on every push and pull request. See `docs/testing.md`.
- Session log: sessions started by `rei` write `data/sessions/<session_id>.jsonl` with when each prompt, tool (and its duration), stop and notification happened, and the context window share and exact tokens after each answer (from the status line). Never prompts, answers or tool contents. Async hooks, so Claude never waits; your own hooks keep running. Logs older than 30 days are deleted. Off with `"sessionLog": false`. See `docs/session-log.md`.
- README: how to paste a screenshot into Claude Code (`Win+Shift+S`, then `Alt+V`), and why `Ctrl+V` only pastes text.

### Changed

- Installer: JetBrains Mono Nerd Font is Rei's default font. It comes first in the font question and is selected unless you already chose another one (before, "Keep the Windows Terminal default" was).
- The layout moved from `scripts/rei.ps1` to `scripts/layout.ps1`. The default layout gives the same `wt` command line as before.
- `special` is now the older form of `layout.panes`; it still works when `layout.panes` is not set.
- `.gitignore` covers `config/layout.ps1` and `config/CUSTOMISED.md`.

### Fixed

- `rei` did nothing when Windows Terminal had created the Rei window hidden: every later `rei` sent its tabs to that invisible window. It happened right after running the installer and could not be reproduced on purpose. Now, after launching, a background process (so `rei` does not wait) shows the Rei window if it is hidden and notes it in `data/window.log` (`scripts/window.ps1`). This also brings back a Rei window you sent to the notification area (Windows Terminal's `minimizeToNotificationArea`). `data/window.log` also notes when no Rei window was found to check, and when the check failed or its background process did not start. A Rei window that Windows Terminal created hung (not responding, so it can never be shown) is noted too, and the next `rei` opens nothing and says how to close it instead of sending its tabs there.
- Installer: `npx github:rafafields/rei` installed Rei into npx's cache (the package has `scripts/rei.ps1`, so it passed for a checkout). The profile then pointed at a temporary folder, apart from any clone you already had. Now only a folder that git manages counts as a checkout; under npx the installer asks where to install (default `C:/code/rei`) and uses the clone there if there is one. It also installs the installer's dependencies in that clone: without them `rei -Customize` and `rei -Uninstall` failed with "Cannot find package '@clack/prompts'". A clone missing them gets them the next time you run either.

## [0.1.0] - 2026-12-01

First tagged version: the state of Rei as used day to day since 2026-11-26.

### Added

- `rei` command: opens each project as a tab of one shared Windows Terminal window (`-w rei`), titled with 零 and the project name. Claude Code on the left (3/4), the panel on the right (1/4), with a draggable divider.
- Project selection: numbered menu, names, `-All`, `-List` and `-DryRun`.
- Management commands: `-Config`, `-Customize`, `-Uninstall`, `-Help` and `-Version`.
- Panel made of sections: built-in `git`, `ports`, `check` and `system`; your own in `config/widgets/`, chosen and ordered with `panel.sections`; `-TestSection` to validate one. Block progress bars, kanji header and keys (`c` runs the project check, `q` or `Esc` quits).
- Claude Code status line (`scripts/statusline.ps1`).
- Theme: Windows Terminal colour scheme where every non-neutral colour is a shade of red, installed as a fragment without touching your `settings.json`.
- Interactive installer (`npx github:rafafields/rei`, built on clack): projects, colours, font (detects JetBrains Mono Nerd Font v3), panel options, the `rei` function in your PowerShell profile and uninstall. It can hand the panel setup to Claude Code.
- `CHANGELOG.md` and the release process in `docs/releasing.md`.

### Changed

- Moved from Alacritty to Windows Terminal (2026-11-26). The Shift+Enter, Ctrl+Backspace and Ctrl+Delete bindings of the Alacritty setup are not carried over.

[Unreleased]: https://github.com/rafafields/rei/compare/v0.1.0...HEAD
[0.1.0]: https://github.com/rafafields/rei/releases/tag/v0.1.0

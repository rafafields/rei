# Releasing

How a version of Rei is made. Rei is used every day from `main`, so a version is a state of `main` that has been used for a few days and has passed the checklist below.

## Versions

- Tags are annotated and named `vX.Y.Z`.
- Semantic Versioning while in 0.x: a **minor** version (`0.2.0`) for new features or a change of the `rei-api` contract; a **patch** version (`0.1.1`) for fixes.
- `package.json` is the single source of the version number. `rei -Version` reads it; don't write the number anywhere else.
- `rei-api` (the contract between Rei and the files in `config/`) has its own number and only goes up when a user file stops working. That change goes under **Breaking** in the changelog, with what to do about it.

## Branches

- One branch per task, merged into `main`.
- `main` must always work: it is what the author uses every day.
- Every change that a user would notice adds a line under `[Unreleased]` in `CHANGELOG.md`, in the same commit.

## Checklist

1. Tests pass: `scripts\test.ps1` locally, and the `test` workflow is green on GitHub Actions for the commit being released ([testing.md](testing.md)).
2. `rei <project> -DryRun` and `scripts\panel.ps1 -Name <project> -TestSection <name>` for every built-in section print no errors.
3. Reinstall on your machine: `rei -Uninstall`, then install again from a fresh clone of the commit being released, and open a project. It checks the installer, the profile block and the Windows Terminal fragment, not missing dependencies (your machine already has them). When someone else installs Rei, also do a clean install in Windows Sandbox (see below).
4. Upgrade from the previous version: check out the previous tag, open Rei, check out the new one and check that Rei still opens with the same `config/`. (`rei -Update` will do this once it exists.)
5. `CHANGELOG.md`: move `[Unreleased]` to the new version with today's date, and update the links at the bottom.
6. `package.json`: set `version`. Check `rei -Version`.
7. Commit (`Release vX.Y.Z`), merge into `main`, then tag and push:
   ```powershell
   git tag -a vX.Y.Z -m "Rei vX.Y.Z"
   git push origin main vX.Y.Z
   ```
8. GitHub Release from the tag, with the changelog section as notes:
   ```powershell
   gh release create vX.Y.Z --title "Rei vX.Y.Z" --notes-file <notes.md>
   ```

## Windows Sandbox (optional)

Windows Sandbox is a clean, throwaway Windows (Windows 10/11 Pro or Enterprise; enable it as administrator with `Enable-WindowsOptionalFeature -Online -FeatureName Containers-DisposableClientVM -All` and restart). `git clone C:\rei-src` only copies committed work: commit to the branch first. Claude Code needs a login inside the sandbox every time; to check only the layout, a `claude.cmd` that just opens `cmd` is enough, since `rei` only checks that `claude` exists. It has no fonts, no PowerShell profile, no Node, no Git and no Claude Code, which is the point: it shows what a new user meets.

`tools/sandbox/rei.wsb` opens a sandbox with this repository mapped read-only at `C:\rei-src`. Edit the `HostFolder` path if your clone is not in `C:\code\rei`, then double-click the file. Inside:

1. Install what Rei needs (winget is not always available in the sandbox; use the installers from the vendors' sites): Git, Node 18+, Claude Code. Windows Terminal is part of Windows 11.
2. `git clone C:\rei-src C:\code\rei` (or the GitHub URL, to test what users get), check out the tag being released and run the installer.
3. Open a project with `rei` and check the panel and the status line.
4. Note anything that fails or needs a step the docs don't mention.

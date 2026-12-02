<#
.SYNOPSIS
  Rei launcher: opens Claude Code and the project panel in Windows Terminal, one tab per project.

.DESCRIPTION
  Reads the project list from config/projects.json (override with $env:REI_CONFIG).
  With no arguments it shows a numbered menu. If the config defines "special", a second
  pane (the data panel) is opened next to Claude in each project tab.

.EXAMPLE
  rei                 # menu
  rei my-project other-project   # one or several projects by name
  rei -All            # every project in the list
  rei -List           # show the list and exit
  rei -Add            # add a project: asks for its folder and the name for the command
  rei -Catalog        # programs you can add to the column next to Claude Code
  rei rei -DryRun     # print what would run, launch nothing
  rei -Config         # go to the folder Rei is installed in
  rei -Customize      # run the installer again to change colours, font, projects...
  rei -Uninstall      # remove Rei from Windows Terminal and from your PowerShell profile
  rei -Help           # list the commands
  rei -Version        # print the installed version
#>
[CmdletBinding()]
param(
    [Parameter(Position = 0, ValueFromRemainingArguments = $true)]
    [string[]]$Name,
    [switch]$All,
    [switch]$List,
    [switch]$Add,
    [switch]$Catalog,
    [switch]$DryRun,
    [switch]$Config,
    [Alias('Customise')][switch]$Customize,
    [switch]$Uninstall,
    [switch]$Help,
    [switch]$Version
)

$ErrorActionPreference = 'Stop'

function Fail([string]$Message) {
    Write-Host "rei: $Message" -ForegroundColor Red
    exit 1
}

# --- management commands (they work even before there is a project list) ---------------------
$root = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path

if ($Version) {
    # package.json is the single source of the version (see docs/releasing.md).
    $package = Get-Content -LiteralPath (Join-Path $root 'package.json') -Raw -Encoding UTF8 | ConvertFrom-Json
    Write-Output "rei $($package.version)"
    return
}

if ($Help) {
    Write-Host ''
    Write-Host 'rei - Windows Terminal + Claude Code workspace' -ForegroundColor Red
    Write-Host ''
    Write-Host 'Open projects'
    Write-Host '  rei                      menu of your projects'
    Write-Host '  rei <name> [<name>...]   open one or several projects by name'
    Write-Host '  rei -All                 open every project'
    Write-Host '  rei -List                list the projects and exit'
    Write-Host '  rei -Add                 add a project: asks for its folder and the name'
    Write-Host '                           for the command'
    Write-Host '  rei <name> -DryRun       print what would run, open nothing'
    Write-Host '  rei -Catalog             programs you can add to the column (lazygit, bottom...)'
    Write-Host ''
    Write-Host 'Manage Rei'
    Write-Host '  rei -Config              go to the folder where Rei is installed'
    Write-Host '                           (config/projects.json, theme/, scripts/)'
    Write-Host '  rei -Customize           run the installer again: projects, colours, font,'
    Write-Host '                           panel options (your current values are the defaults)'
    Write-Host '  rei -Uninstall           remove Rei from Windows Terminal and your PowerShell profile'
    Write-Host '                           (keeps the folder and your projects)'
    Write-Host '  rei -Version             print the installed version'
    Write-Host '  rei -Help                show this help'
    Write-Host ''
    return
}

if ($Config) {
    # The profile function changes directory for you; this is the fallback when the script runs directly.
    Write-Host $root
    Invoke-Item -LiteralPath $root
    return
}

if ($Catalog) {
    # External programs for the column. None comes with Rei: the user picks and installs them.
    . (Join-Path $PSScriptRoot 'layout.ps1')
    $items = @(Get-ReiCatalog $PSScriptRoot)
    if ($items.Count -eq 0) { Fail 'catalog/panes.json is missing or broken.' }
    Write-Host ''
    Write-Host 'Programs for the column next to Claude Code (none comes with Rei)' -ForegroundColor Red
    Write-Host ''
    foreach ($it in $items) {
        $exe = [string]@($it.command)[0]
        $installed = [bool](Get-Command $exe -CommandType Application, ExternalScript -ErrorAction SilentlyContinue)
        $mark = if ($installed) { 'installed' } else { '' }
        Write-Host ('  {0,-10} {1,-8} {2}' -f $it.id, $it.category, $mark)
        Write-Host "             $($it.description)" -ForegroundColor DarkGray
        if (-not $installed -and $it.winget) { Write-Host "             winget install --id $($it.winget) --exact" -ForegroundColor DarkGray }
    }
    Write-Host ''
    Write-Host 'Add one to the column in config/projects.json, top to bottom:'
    Write-Host '  "layout": { "panes": [ "catalog:lazygit", "builtin:panel" ] }'
    Write-Host 'More in docs/catalog.md.'
    Write-Host ''
    return
}

if ($Customize -or $Uninstall) {
    if (-not (Get-Command node -ErrorAction SilentlyContinue)) { Fail 'Node.js is required for the installer (https://nodejs.org).' }
    # A checkout made by `npx github:rafafields/rei` before the installer installed them has no
    # node_modules: install the installer's dependencies first, once.
    if (-not (Test-Path -LiteralPath (Join-Path $root 'node_modules\@clack\prompts'))) {
        Write-Host "rei: installing the installer's dependencies (npm ci)..."
        Push-Location -LiteralPath $root
        try { & npm.cmd ci --omit=dev --no-audit --no-fund } finally { Pop-Location }   # npm.cmd: npm.ps1 may be blocked by the execution policy
        if ($LASTEXITCODE -ne 0) { Fail "npm ci failed in $root; run it there and try again." }
    }
    $flag = if ($Uninstall) { '--uninstall' } else { '--customize' }
    $extra = if ($DryRun) { @('--dry-run') } else { @() }
    & node (Join-Path $root 'installer\index.mjs') $flag @extra
    exit $LASTEXITCODE
}

if ($Add) {
    # Asks like the installer: the project folder, then the name for the command. A wrong answer
    # asks again; an empty folder cancels without changing anything.
    . (Join-Path $PSScriptRoot 'common.ps1')
    . (Join-Path $PSScriptRoot 'projects.ps1')
    $cfgPath = Get-ReiConfigPath
    $cfg = if (Test-Path -LiteralPath $cfgPath) {
        try { Get-Content -LiteralPath $cfgPath -Raw -Encoding UTF8 | ConvertFrom-Json } catch { Fail "config is not valid JSON ($cfgPath): $($_.Exception.Message)" }
    } else { [pscustomobject]@{ projects = @() } }
    while ($true) {
        $answer = Read-Host 'Project folder (empty to cancel)'
        if ($null -eq $answer -or -not $answer.Trim()) { Write-Host 'rei: cancelled, nothing was changed.'; return }
        # Quotes from a pasted path go; a relative path counts from where you are.
        $full = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($answer.Trim().Trim('"'))
        if (-not (Test-Path -LiteralPath $full -PathType Container)) { Write-Host "  That folder does not exist: $full" -ForegroundColor Red; continue }
        $problem = Get-ReiFolderProblem $cfg $full
        if ($problem) { Write-Host "  $problem" -ForegroundColor Red; continue }
        break
    }
    $suggested = Get-ReiDefaultProjectName $full
    while ($true) {
        $answer = Read-Host "Name for the command [$suggested]"
        if ($null -eq $answer) { Write-Host 'rei: cancelled, nothing was changed.'; return }
        $projectName = if ($answer.Trim()) { $answer.Trim() } else { $suggested }
        $problem = Get-ReiNameProblem $cfg $projectName
        if ($problem) { Write-Host "  $problem" -ForegroundColor Red; continue }
        break
    }
    $r = Add-ReiProject $cfg $full $projectName
    if ($r.Problem) { Fail $r.Problem }
    if ($DryRun) { Write-Host "[dry-run] would add '$($r.Entry.name)' ($($r.Entry.path)) to $cfgPath"; return }
    $dir = Split-Path -Parent $cfgPath
    if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir | Out-Null }
    Write-ReiConfig $r.Config $cfgPath
    Write-Host "rei: added '$($r.Entry.name)' ($($r.Entry.path)). Open it with: rei $($r.Entry.name)"
    return
}

# --- config -----------------------------------------------------------------
. (Join-Path $PSScriptRoot 'common.ps1')
try { $reiConfig = Read-ReiConfig } catch { Fail $_.Exception.Message }
$projects = @($reiConfig.projects)

if ($List) {
    $projects | ForEach-Object {
        $mark = if (Test-Path -LiteralPath $_.path -PathType Container) { ' ' } else { '!' }
        '{0} {1,-16} {2}' -f $mark, $_.name, $_.path
    }
    return
}

# --- select -----------------------------------------------------------------
if ($All) {
    $selected = $projects
} elseif ($Name -and $Name.Count -gt 0) {
    $selected = foreach ($n in $Name) {
        $hit = $projects | Where-Object { $_.name -eq $n }
        if (-not $hit) { Fail "unknown project '$n'. Known: $(($projects.name) -join ', ')" }
        $hit
    }
} else {
    for ($i = 0; $i -lt $projects.Count; $i++) { '{0,2}) {1}  {2}' -f ($i + 1), $projects[$i].name, $projects[$i].path }
    $answer = Read-Host 'Project number(s), comma-separated (empty to cancel)'
    if ([string]::IsNullOrWhiteSpace($answer)) { return }
    $selected = foreach ($token in ($answer -split '[,\s]+' | Where-Object { $_ })) {
        $idx = 0
        if (-not [int]::TryParse($token, [ref]$idx) -or $idx -lt 1 -or $idx -gt $projects.Count) { Fail "invalid choice '$token'" }
        $projects[$idx - 1]
    }
}

# --- tools ------------------------------------------------------------------
$wt = (Get-Command wt.exe -ErrorAction SilentlyContinue).Source
if (-not $wt) { Fail 'Windows Terminal not found. Install it: winget install Microsoft.WindowsTerminal' }
$claudeExe = (Get-Command claude -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1).Source
if (-not $claudeExe) { Fail 'claude not found in PATH.' }

# --- layout: the core one, replaced by config/layout.ps1 if you wrote one --------------------------
. (Join-Path $PSScriptRoot 'layout.ps1')
$coreLayout = ${function:Get-ReiLayout}
$userLayout = Join-Path $root 'config\layout.ps1'
$userLayoutLoaded = $false
if (Test-Path -LiteralPath $userLayout -PathType Leaf) {
    $apiProblem = Test-ReiApiCompatible $userLayout
    if ($apiProblem) {
        Write-Host "rei: ignoring config\layout.ps1: $apiProblem (see docs\extending.md)" -ForegroundColor Yellow
    } else {
        try { . $userLayout; $userLayoutLoaded = $true }
        catch { Write-Host "rei: ignoring config\layout.ps1: $($_.Exception.Message)" -ForegroundColor Yellow }
    }
}

$ratio = if ($reiConfig.layout -and $reiConfig.layout.claudeRatio) { [double]$reiConfig.layout.claudeRatio } else { 0.75 }
if ($ratio -lt 0.3 -or $ratio -gt 0.9) { Fail "layout.claudeRatio must be between 0.3 and 0.9 (got $ratio)" }
$maximized = -not ($reiConfig.layout -and $reiConfig.layout.maximized -is [bool] -and -not $reiConfig.layout.maximized)

# The installer writes a Windows Terminal fragment with the "Rei" profile (colours, font, padding).
$fragment = Join-Path $env:LOCALAPPDATA 'Microsoft\Windows Terminal\Fragments\rei\rei.json'
$profileArgs = if (Test-Path -LiteralPath $fragment) { @('-p', 'Rei') } else { @() }
# The panel pane uses "Rei Panel": same look, smaller text. Only if the installed fragment has it.
$panelProfileArgs = if ((Test-Path -LiteralPath $fragment) -and ((Get-Content -LiteralPath $fragment -Raw) -match 'Rei Panel')) { @('-p', '"Rei Panel"') } else { $profileArgs }

# --- Claude settings: Rei status line and session collector, only for sessions started by rei ------
# Passed with `claude --settings <file>`, so your own ~/.claude/settings.json is left untouched (its
# hooks still run; Claude Code adds these to them). Turn them off with "statusLine": false and
# "sessionLog": false in the config. Contents: scripts/claude-settings.ps1.
. (Join-Path $PSScriptRoot 'claude-settings.ps1')
$claudeCommand = @($claudeExe)
$settings = New-ReiClaudeSettings $reiConfig $PSScriptRoot
if ($settings) {
    $settingsFile = [System.IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..\config\claude-settings.json'))
    if (-not $DryRun) {
        New-Item -ItemType Directory -Force -Path (Split-Path $settingsFile) | Out-Null
        [System.IO.File]::WriteAllText($settingsFile, ($settings | ConvertTo-Json -Depth 8), (New-Object System.Text.UTF8Encoding($false)))
    }
    $claudeCommand = @($claudeExe, '--settings', $settingsFile)
}

# --- launch -----------------------------------------------------------------
# One shared Windows Terminal window named "rei": every `rei` command adds its projects as tabs to it
# (a new window is created only if none is open). Each tab is titled with the kanji and the project
# name, with Claude on the left and the panel on the right (a native split: drag the divider).
$kanji = [string][char]0x96F6
$commands = New-Object System.Collections.Generic.List[string]
$opened = New-Object System.Collections.Generic.List[string]
foreach ($p in $selected) {
    if (-not (Test-Path -LiteralPath $p.path -PathType Container)) {
        Write-Host "rei: skipping '$($p.name)': directory does not exist: $($p.path)" -ForegroundColor Yellow
        continue
    }
    $dir = (Resolve-Path -LiteralPath $p.path).Path
    $paneList = Get-ReiPaneList $reiConfig $PSScriptRoot $p.name
    foreach ($msg in $paneList.Skipped) {
        if ($DryRun) { Write-Host "[dry-run] $($p.name): pane skipped: $msg" -ForegroundColor Yellow }
    }
    # Everything a layout may read (rei-api 1). See docs/extending.md before changing it.
    $ctx = @{
        Api              = $script:ReiApi
        Name             = $p.name
        Dir              = $dir
        Title            = "$kanji $($p.name)"
        Ratio            = $ratio
        Claude           = $claudeCommand
        Panes            = $paneList.Panes
        ProfileArgs      = $profileArgs
        PanelProfileArgs = $panelProfileArgs
    }
    $tabCommands = $null
    if ($userLayoutLoaded) {
        try { $tabCommands = @(Get-ReiLayout $ctx | Where-Object { $_ }) }
        catch { Write-Host "rei: config\layout.ps1 failed ($($_.Exception.Message)); using the default layout" -ForegroundColor Yellow }
        if ($tabCommands -and $tabCommands[0] -notmatch '^new-tab\b') {
            Write-Host "rei: config\layout.ps1 must start with New-ReiTab; using the default layout" -ForegroundColor Yellow
            $tabCommands = $null
        }
    }
    if (-not $tabCommands) { $tabCommands = @(& $coreLayout $ctx) }
    foreach ($c in $tabCommands) { $commands.Add([string]$c) }
    if ($opened.Count -eq 0) { $focusedTitle = $ctx.Title }   # the tab focused at the end
    $opened.Add($p.name)
}
if ($commands.Count -eq 0) { Fail 'nothing to open.' }
# Focus the first tab opened by this command (the window may already hold other tabs): the last one
# is focused after creating them, so step back once per extra tab.
for ($i = 1; $i -lt $opened.Count; $i++) { $commands.Add('focus-tab -p') }
$wtArgs = @('-w', 'rei') + $(if ($maximized) { @('--maximized') } else { @() })
$line = ($wtArgs -join ' ') + ' ' + ($commands -join ' ; ')

# A Rei window that hung while Windows Terminal created it (noted by an earlier check, see
# scripts/window.ps1) can never be shown, and -w rei would send these tabs to it too: say so instead.
$hungProcess = & (Join-Path $PSScriptRoot 'window.ps1') -HungProcess
if ($hungProcess) {
    Write-Host "rei: the Rei window is not responding: Windows Terminal hung while creating it, so its tabs run but it cannot be shown, and new tabs would go to it too." -ForegroundColor Red
    Write-Host "     Close that Windows Terminal (every tab in it, including any open Claude Code session) and run rei again:" -ForegroundColor Red
    Write-Host "     Stop-Process -Id $hungProcess"
    if (-not $DryRun) { exit 1 }
}

if ($DryRun) {
    Write-Host "[dry-run] wt $line"
    Write-Host ("[dry-run] tabs: {0}" -f ($opened -join ', '))
    return
}
Start-Process -FilePath $wt -ArgumentList $line

# Windows Terminal sometimes creates the Rei window hidden, and every later rei would send its tabs
# there. A background process shows it if so (scripts/window.ps1): it is found by the title of the
# tab focused above, and rei does not wait for it.
& (Join-Path $PSScriptRoot 'window.ps1') -Title $focusedTitle -NotMaximized:(-not $maximized) -Background

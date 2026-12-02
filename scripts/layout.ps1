# Layout of a Rei tab (dot-sourced by rei.ps1). Keep this file ASCII-only.
#
# rei.ps1 builds one context per project and calls Get-ReiLayout, which returns the Windows Terminal
# sub-commands for that tab (new-tab, split-pane, move-focus...). rei.ps1 joins them with ' ; '.
#
# To change the layout, don't edit this file: write config/layout.ps1 with "# rei-api: 1" at the top
# and your own Get-ReiLayout. It can use every helper below. See docs/extending.md.

# One argument for the wt command line: quoted when needed, ';' escaped (wt uses it to chain commands).
function ConvertTo-ReiWtArg([string]$s) {
    $s = $s -replace ';', '\;'
    if ($s -match '[\s"]') { '"' + (($s -replace '"', '\"') -replace '(\\+)$', '$1$1') + '"' } else { $s }
}

# A pane size for -s, always with a dot (a Spanish or German locale would write 0,25 and break wt).
function Format-ReiSize([double]$Size) {
    [string]::Format([cultureinfo]::InvariantCulture, '{0:0.###}', $Size)
}

# --- panes ------------------------------------------------------------------------------------
# "layout.panes" in the config: the column next to Claude Code, from top to bottom. Each entry is
#   "builtin:panel"                                  the Rei panel
#   "lazygit"                                        any program on PATH
#   { "command": ["btm", "--basic"], "size": 2 }     a program with arguments and a relative size
#   "catalog:lazygit"                                a program from catalog/panes.json, with its
#                                                    arguments and size (docs/catalog.md)
# Without "layout.panes" the column is the panel alone. The legacy "special" key still works:
# false = no column, an array = that command instead of the panel.
$script:ReiBuiltinPanes = @('panel')

function Resolve-ReiPaneCommand([string[]]$Command, [string]$ScriptsDir, [string]$ProjectName) {
    $first = $Command[0]
    if ($first -like 'builtin:*') {
        $name = $first.Substring(8)
        if ($name -eq 'panel') {
            return @{ Command = @('powershell.exe', '-NoLogo', '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', (Join-Path $ScriptsDir 'panel.ps1'), '-Name', $ProjectName); Problem = $null }
        }
        return @{ Command = $null; Problem = "unknown built-in pane '$name' (built-ins: $($script:ReiBuiltinPanes -join ', '))" }
    }
    # wt starts the program itself, so it must be an executable, not a PowerShell function or alias.
    if (-not (Get-Command $first -CommandType Application, ExternalScript -ErrorAction SilentlyContinue)) {
        return @{ Command = $null; Problem = "'$first' is not installed or not on PATH" }
    }
    @{ Command = $Command; Problem = $null }
}

# catalog/panes.json: the external programs Rei knows (none of them comes with Rei). Returns the
# entries, or an empty array when the file is missing or broken: the catalog is never required.
function Get-ReiCatalog([string]$ScriptsDir) {
    $file = Join-Path $ScriptsDir '..\catalog\panes.json'
    if (-not (Test-Path -LiteralPath $file)) { return @() }
    try { @((Get-Content -LiteralPath $file -Raw -Encoding UTF8 | ConvertFrom-Json).panes) } catch { @() }
}

# Returns @{ Panes = list of @{ Name; Command; Size }; Skipped = list of messages }.
# A pane whose program is missing is skipped, never an error: the rest of the column still opens.
function Get-ReiPaneList($Config, [string]$ScriptsDir, [string]$ProjectName) {
    $panes = New-Object System.Collections.Generic.List[object]
    $skipped = New-Object System.Collections.Generic.List[string]
    $raw = New-Object System.Collections.Generic.List[object]
    if ($Config.special -is [bool] -and -not $Config.special) {
        # no column
    } elseif ($Config.layout -and $null -ne $Config.layout.panes) {
        foreach ($e in @($Config.layout.panes)) { $raw.Add($e) }
    } elseif ($Config.special) {
        $raw.Add(@{ command = @($Config.special) })
    } else {
        $raw.Add('builtin:panel')
    }
    $catalog = $null
    foreach ($entry in $raw) {
        if ($entry -is [string]) { $cmd = @($entry); $size = $null }
        else {
            $cmd = @($entry.command | ForEach-Object { [string]$_ })
            $size = if ($null -ne $entry.size) { [double]$entry.size } else { $null }
        }
        if ($cmd.Count -eq 0 -or -not $cmd[0]) { $skipped.Add('a pane without "command"'); continue }
        $name = $cmd[0]
        $install = $null
        if ($name -like 'catalog:*') {
            # "catalog:<id>": the command and default size come from the catalog; a size in the
            # config still wins.
            $id = $name.Substring(8)
            if ($null -eq $catalog) { $catalog = @(Get-ReiCatalog $ScriptsDir) }
            $item = $catalog | Where-Object { $_.id -eq $id } | Select-Object -First 1
            if (-not $item) { $skipped.Add("'$id' is not in the catalog (catalog: $(@($catalog | ForEach-Object { $_.id }) -join ', '))"); continue }
            $cmd = @($item.command | ForEach-Object { [string]$_ })
            if ($null -eq $size -and $item.size) { $size = [double]$item.size }
            $name = $id
            if ($item.winget) { $install = "winget install --id $($item.winget) --exact" }
        }
        if ($null -eq $size) { $size = 1.0 }
        if ($size -le 0) { $skipped.Add("'$name': size must be greater than 0"); continue }
        $r = Resolve-ReiPaneCommand $cmd $ScriptsDir $ProjectName
        if ($r.Problem) {
            $msg = if ($install) { "$($r.Problem); install it with: $install" } else { $r.Problem }
            $skipped.Add($msg); continue
        }
        $panes.Add(@{ Name = $name; Command = $r.Command; Size = $size })
    }
    # Plain arrays: Windows PowerShell 5.1 throws "argument types do not match" on @() of a List[object].
    @{ Panes = $panes.ToArray(); Skipped = $skipped.ToArray() }
}

# --- building blocks for a layout ---------------------------------------------------------------

# The tab itself, running Claude Code.
function New-ReiTab($Ctx) {
    $parts = @('new-tab') + $Ctx.ProfileArgs + @('--title', (ConvertTo-ReiWtArg $Ctx.Title), '--suppressApplicationTitle', '-d', (ConvertTo-ReiWtArg $Ctx.Dir)) +
             @($Ctx.Claude | ForEach-Object { ConvertTo-ReiWtArg $_ })
    $parts -join ' '
}

# One split of the focused pane. -Split V puts the new pane to the right, H below. -Size is the share
# of the focused pane that the new pane takes (0 to 1). Focus moves to the new pane.
function New-ReiSplit($Ctx, $Pane, [ValidateSet('V', 'H')][string]$Split, [double]$Size) {
    $parts = @('split-pane', "-$Split", '-s', (Format-ReiSize $Size)) + $Ctx.PanelProfileArgs +
             @('--title', (ConvertTo-ReiWtArg $Ctx.Title), '--suppressApplicationTitle', '-d', (ConvertTo-ReiWtArg $Ctx.Dir)) +
             @($Pane.Command | ForEach-Object { ConvertTo-ReiWtArg $_ })
    $parts -join ' '
}

# A stack of panes next to the focused pane. The first one splits off -First (V: a column to the right,
# H: a row below) taking -Share of the tab; the rest split -Then inside it, by their relative sizes.
# Returns the sub-commands; focus ends on the last pane of the stack.
function New-ReiStack($Ctx, $Panes, [ValidateSet('V', 'H')][string]$First = 'V', [double]$Share = 0.25, [ValidateSet('V', 'H')][string]$Then = 'H') {
    $out = New-Object System.Collections.Generic.List[string]
    $list = @($Panes)
    if ($list.Count -eq 0) { return $out }
    $out.Add((New-ReiSplit $Ctx $list[0] $First $Share))
    for ($i = 1; $i -lt $list.Count; $i++) {
        # The focused pane holds panes i-1..n-1; the new one takes the share of panes i..n-1.
        $rest = 0.0; for ($j = $i; $j -lt $list.Count; $j++) { $rest += $list[$j].Size }
        $held = $rest + $list[$i - 1].Size
        $out.Add((New-ReiSplit $Ctx $list[$i] $Then ($rest / $held)))
    }
    $out
}

# --- the default layout: Claude Code on the left, the column of panes on the right -------------------
function Get-ReiLayout($Ctx) {
    $out = New-Object System.Collections.Generic.List[string]
    $out.Add((New-ReiTab $Ctx))
    if (@($Ctx.Panes).Count -gt 0) {
        foreach ($c in (New-ReiStack $Ctx $Ctx.Panes -First V -Share (1 - $Ctx.Ratio) -Then H)) { $out.Add($c) }
        $out.Add('move-focus left')
    }
    $out
}

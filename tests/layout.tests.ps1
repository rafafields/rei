# Tests for scripts/layout.ps1 and the rei-api header. Run with scripts\test.ps1. ASCII only.
$ErrorActionPreference = 'Stop'
$scripts = (Resolve-Path (Join-Path $PSScriptRoot '..\scripts')).Path
$recipes = (Resolve-Path (Join-Path $PSScriptRoot '..\docs\recipes')).Path
. (Join-Path $PSScriptRoot 'assert.ps1')
. (Join-Path $scripts 'common.ps1')
. (Join-Path $scripts 'layout.ps1')
$coreLayout = ${function:Get-ReiLayout}

function New-TestConfig([string]$Json) { $Json | ConvertFrom-Json }
function New-TestCtx($Config, [string]$Dir = 'C:\code\demo', [double]$Ratio = 0.75) {
    $list = Get-ReiPaneList $Config $scripts 'demo'
    @{
        Api = 1; Name = 'demo'; Dir = $Dir; Title = "$([char]0x96F6) demo"; Ratio = $Ratio
        Claude = @('C:\bin\claude.exe', '--settings', 'C:\code\rei\config\claude-settings.json')
        Panes = $list.Panes; Skipped = $list.Skipped
        ProfileArgs = @('-p', 'Rei'); PanelProfileArgs = @('-p', '"Rei Panel"')
    }
}
# A wt line is valid for Rei if every sub-command starts with a known verb, quotes are balanced and
# every -s size is a number between 0 and 1 written with a dot.
function Assert-ValidWt([string[]]$Commands, [string]$Name) {
    $verbs = '^(new-tab|split-pane|move-focus|focus-tab|focus-pane)\b'
    foreach ($c in $Commands) {
        Assert-True ($c -match $verbs) "$Name - known verb: $c"
        $quotes = ([regex]::Matches(($c -replace '\\"', ''), '"')).Count
        Assert-True ($quotes % 2 -eq 0) "$Name - balanced quotes: $c"
        foreach ($m in [regex]::Matches($c, '-s (\S+)')) {
            $v = 0.0
            $ok = [double]::TryParse($m.Groups[1].Value, [System.Globalization.NumberStyles]::Float, [cultureinfo]::InvariantCulture, [ref]$v)
            Assert-True ($ok -and $v -gt 0 -and $v -lt 1) "$Name - size between 0 and 1: $($m.Groups[1].Value)"
        }
    }
    Assert-True ($Commands[0] -match '^new-tab\b') "$Name - starts with new-tab"
}

Test 'default: Claude and the panel at 1/4' {
    $ctx = New-TestCtx (New-TestConfig '{ "projects": [] }')
    $cmds = @(& $coreLayout $ctx)
    Assert-Equal 3 $cmds.Count 'three sub-commands'
    Assert-Match '^new-tab -p Rei --title "\S+ demo" --suppressApplicationTitle -d C:\\code\\demo C:\\bin\\claude.exe --settings ' $cmds[0] 'tab runs claude'
    Assert-Match '^split-pane -V -s 0\.25 -p "Rei Panel" .*panel\.ps1 -Name demo$' $cmds[1] 'panel split'
    Assert-Equal 'move-focus left' $cmds[2] 'focus back on claude'
    Assert-ValidWt $cmds 'default'
}

Test 'special false: no column' {
    $ctx = New-TestCtx (New-TestConfig '{ "special": false }')
    $cmds = @(& $coreLayout $ctx)
    Assert-Equal 1 $cmds.Count 'only the tab'
}

Test 'legacy special array: that command instead of the panel' {
    $ctx = New-TestCtx (New-TestConfig '{ "special": ["powershell.exe", "-NoLogo"] }')
    $cmds = @(& $coreLayout $ctx)
    Assert-Match 'powershell\.exe -NoLogo$' $cmds[1] 'custom command'
}

Test 'stack of three panes with relative sizes' {
    $cfg = New-TestConfig '{ "layout": { "panes": [ { "command": "powershell.exe", "size": 2 }, "builtin:panel", { "command": ["cmd.exe", "/k"], "size": 1 } ] } }'
    $ctx = New-TestCtx $cfg -Ratio 0.7
    $cmds = @(& $coreLayout $ctx)
    Assert-Equal 5 $cmds.Count 'tab, three splits, focus'
    Assert-Match '^split-pane -V -s 0\.3 ' $cmds[1] 'column takes 30 %'
    Assert-Match '^split-pane -H -s 0\.5 ' $cmds[2] 'second split: panes 2 and 3 (2 of 4) out of 1..3 (4 of 4)'
    Assert-Match '^split-pane -H -s 0\.5 .*cmd\.exe /k$' $cmds[3] 'third split: pane 3 (1) out of 2..3 (2)'
    Assert-ValidWt $cmds 'three panes'
}

Test 'sizes 1, 1, 1 give equal thirds' {
    $cfg = New-TestConfig '{ "layout": { "panes": [ "powershell.exe", "builtin:panel", "cmd.exe" ] } }'
    $cmds = @(& $coreLayout (New-TestCtx $cfg))
    Assert-Match '^split-pane -H -s 0\.667 ' $cmds[2] 'second split 2/3'
    Assert-Match '^split-pane -H -s 0\.5 ' $cmds[3] 'third split 1/2'
}

Test 'a missing program is skipped without error' {
    $cfg = New-TestConfig '{ "layout": { "panes": [ "rei-no-such-program-xyz", "builtin:panel", "builtin:nope" ] } }'
    $ctx = New-TestCtx $cfg
    Assert-Equal 1 @($ctx.Panes).Count 'only the panel is left'
    Assert-Equal 2 @($ctx.Skipped).Count 'two skipped'
    Assert-Match 'not installed' $ctx.Skipped[0] 'reason for the missing program'
    Assert-Match 'unknown built-in' $ctx.Skipped[1] 'reason for the unknown built-in'
    Assert-ValidWt @(& $coreLayout $ctx) 'missing program'
}

Test 'empty panes list: no column' {
    $cmds = @(& $coreLayout (New-TestCtx (New-TestConfig '{ "layout": { "panes": [] } }')))
    Assert-Equal 1 $cmds.Count 'only the tab'
}

Test 'sizes use a dot in any locale' {
    $saved = [System.Threading.Thread]::CurrentThread.CurrentCulture
    try {
        [System.Threading.Thread]::CurrentThread.CurrentCulture = [cultureinfo]'es-ES'
        $cmds = @(& $coreLayout (New-TestCtx (New-TestConfig '{}') -Ratio 0.7))
        Assert-Match '-s 0\.3 ' $cmds[1] 'dot, not comma'
    } finally { [System.Threading.Thread]::CurrentThread.CurrentCulture = $saved }
}

Test 'quoting: spaces, semicolons and a trailing backslash' {
    Assert-Equal '"C:\my code\x"' (ConvertTo-ReiWtArg 'C:\my code\x') 'spaces are quoted'
    Assert-Equal 'a\;b' (ConvertTo-ReiWtArg 'a;b') 'semicolon escaped'
    Assert-Equal '"C:\my dir\\"' (ConvertTo-ReiWtArg 'C:\my dir\') 'trailing backslash doubled inside quotes'
    $cmds = @(& $coreLayout (New-TestCtx (New-TestConfig '{}') -Dir 'C:\my code;x'))
    Assert-Match '-d "C:\\my code\\;x"' $cmds[0] 'tab directory'
    Assert-ValidWt $cmds 'quoting'
}

Test 'recipe: panel below' {
    . (Join-Path $recipes 'panel-below.ps1')
    try {
        Assert-Null (Test-ReiApiCompatible (Join-Path $recipes 'panel-below.ps1')) 'recipe header is compatible'
        $cmds = @(Get-ReiLayout (New-TestCtx (New-TestConfig '{ "layout": { "panes": [ "builtin:panel", "cmd.exe" ] } }')))
        Assert-Match '^split-pane -H -s 0\.25 ' $cmds[1] 'row below with 1/4 of the height'
        Assert-Match '^split-pane -V -s 0\.5 ' $cmds[2] 'second pane beside the first'
        Assert-Equal 'move-focus up' $cmds[-1] 'focus back on claude'
        Assert-ValidWt $cmds 'panel below'
    } finally { ${function:Get-ReiLayout} = $coreLayout }
}

Test 'recipe: three panes' {
    $cfg = Get-Content -LiteralPath (Join-Path $recipes 'three-panes.json') -Raw | ConvertFrom-Json
    $ctx = New-TestCtx $cfg -Ratio $cfg.layout.claudeRatio
    $cmds = @(& $coreLayout $ctx)
    Assert-True (@($ctx.Panes).Count -ge 1) 'at least the panel opens'
    Assert-Equal (3 - @($ctx.Skipped).Count) @($ctx.Panes).Count 'missing programs are only skipped'
    Assert-ValidWt $cmds 'three panes recipe'
}

Test 'rei-api header' {
    $dir = Join-Path ([System.IO.Path]::GetTempPath()) "rei-test-$PID"
    New-Item -ItemType Directory -Force -Path $dir | Out-Null
    try {
        Set-Content -LiteralPath "$dir\none.ps1" -Value 'param($ctx)'
        Set-Content -LiteralPath "$dir\one.ps1" -Value "# rei-api: 1`nparam(`$ctx)"
        Set-Content -LiteralPath "$dir\two.ps1" -Value "# rei-api: 2`nparam(`$ctx)"
        Assert-Null (Get-ReiApiVersion "$dir\none.ps1") 'no header'
        Assert-Equal 1 (Get-ReiApiVersion "$dir\one.ps1") 'header 1'
        Assert-Null (Test-ReiApiCompatible "$dir\none.ps1") 'no header counts as 1'
        Assert-Null (Test-ReiApiCompatible "$dir\one.ps1") 'header 1 is compatible'
        Assert-Match 'rei-api 2' (Test-ReiApiCompatible "$dir\two.ps1") 'header 2 is rejected with a reason'
    } finally { Remove-Item -LiteralPath $dir -Recurse -Force }
}

Test 'catalog: the shipped catalog is valid' {
    $items = @(Get-ReiCatalog $scripts)
    Assert-True ($items.Count -gt 0) 'catalog has entries'
    $ids = @{}
    foreach ($it in $items) {
        Assert-Match '^[a-z0-9-]+$' $it.id "id is a plain name: $($it.id)"
        Assert-True (-not $ids.ContainsKey($it.id)) "id is unique: $($it.id)"; $ids[$it.id] = $true
        Assert-True (@($it.command).Count -gt 0) "$($it.id) has a command"
        Assert-True ([double]$it.size -gt 0) "$($it.id) has a size"
        Assert-True ([bool]$it.winget) "$($it.id) has a winget id"
        Assert-True ([bool]$it.description) "$($it.id) has a description"
    }
}

# From here on a fixture catalog, so the tests don't depend on what is installed (CI has none of
# the real programs): powershell.exe exists everywhere, the other one nowhere.
$realCatalog = ${function:Get-ReiCatalog}
function Get-ReiCatalog([string]$ScriptsDir) {
    @(
        ([pscustomobject]@{ id = 'shell'; command = @('powershell.exe', '-NoLogo'); size = 3; winget = 'Microsoft.PowerShell' }),
        ([pscustomobject]@{ id = 'ghost'; command = @('rei-not-a-real-program'); size = 2; winget = 'Nobody.Ghost' })
    )
}

Test 'catalog: an entry brings its command and size' {
    $list = Get-ReiPaneList (New-TestConfig '{ "layout": { "panes": [ "catalog:shell", "builtin:panel" ] } }') $scripts 'demo'
    Assert-Equal 2 @($list.Panes).Count 'two panes'
    Assert-Equal 'shell' $list.Panes[0].Name 'named after the catalog id'
    Assert-Equal 'powershell.exe -NoLogo' ($list.Panes[0].Command -join ' ') 'command from the catalog'
    Assert-Equal 3 $list.Panes[0].Size 'size from the catalog'
}

Test 'catalog: a size in the config wins over the catalog' {
    $list = Get-ReiPaneList (New-TestConfig '{ "layout": { "panes": [ { "command": "catalog:shell", "size": 1 } ] } }') $scripts 'demo'
    Assert-Equal 1 $list.Panes[0].Size 'size from the config'
}

Test 'catalog: a missing program is skipped with how to install it' {
    $list = Get-ReiPaneList (New-TestConfig '{ "layout": { "panes": [ "catalog:ghost", "builtin:panel" ] } }') $scripts 'demo'
    Assert-Equal 1 @($list.Panes).Count 'only the panel'
    Assert-Match 'winget install --id Nobody\.Ghost --exact' $list.Skipped[0] 'says how to install it'
}

Test 'catalog: an unknown id is skipped and the catalog listed' {
    $list = Get-ReiPaneList (New-TestConfig '{ "layout": { "panes": [ "catalog:nope", "builtin:panel" ] } }') $scripts 'demo'
    Assert-Equal 1 @($list.Panes).Count 'only the panel'
    Assert-Match "'nope' is not in the catalog \(catalog: shell, ghost\)" $list.Skipped[0] 'lists the catalog'
}

Test 'catalog: the layout of a catalog pane is a valid wt line' {
    $ctx = New-TestCtx (New-TestConfig '{ "layout": { "panes": [ "catalog:shell", "builtin:panel" ] } }')
    $cmds = @(& $coreLayout $ctx)
    Assert-ValidWt $cmds 'catalog layout'
    Assert-Match 'split-pane -V -s 0\.25 .* powershell\.exe -NoLogo$' $cmds[1] 'catalog pane on top of the column'
}
${function:Get-ReiCatalog} = $realCatalog

Complete-Tests

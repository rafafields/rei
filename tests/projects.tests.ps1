# Tests for scripts/projects.ps1 (rei -Add). Run with scripts\test.ps1. ASCII only.
$ErrorActionPreference = 'Stop'
$scripts = (Resolve-Path (Join-Path $PSScriptRoot '..\scripts')).Path
. (Join-Path $PSScriptRoot 'assert.ps1')
. (Join-Path $scripts 'common.ps1')
. (Join-Path $scripts 'projects.ps1')

function New-TestConfig { '{ "bar": "/", "projects": [ { "name": "rei", "path": "C:/code/rei" } ] }' | ConvertFrom-Json }

Test 'add: named after the folder, lowercase, forward slashes' {
    $r = Add-ReiProject (New-TestConfig) 'C:\code\My App\' $null
    Assert-Null $r.Problem 'no problem'
    Assert-Equal 'my-app' $r.Entry.name 'name from the folder'
    Assert-Equal 'C:/code/My App' $r.Entry.path 'path as the config writes it'
    Assert-Equal 2 @($r.Config.projects).Count 'two projects'
    Assert-Equal 'my-app' @($r.Config.projects)[1].name 'added at the end'
}

Test 'add: a name given wins' {
    $r = Add-ReiProject (New-TestConfig) 'C:\code\web' 'site'
    Assert-Equal 'site' $r.Entry.name 'the given name'
}

Test 'add: the same folder twice is refused, whatever the slashes or case' {
    $r = Add-ReiProject (New-TestConfig) 'c:\code\REI\' 'other'
    Assert-Null $r.Config 'not added'
    Assert-Match "already in the list as 'rei'" $r.Problem 'says under which name'
}

Test 'add: a name already used is refused' {
    $r = Add-ReiProject (New-TestConfig) 'C:\work\rei' $null
    Assert-Null $r.Config 'not added'
    Assert-Match "already a project called 'rei'" $r.Problem 'says so'
}

Test 'add: names with spaces or a leading dash are refused' {
    Assert-Match 'spaces' (Add-ReiProject (New-TestConfig) 'C:\x' 'two words').Problem 'spaces'
    Assert-Match "start with '-'" (Add-ReiProject (New-TestConfig) 'C:\x' '-All').Problem 'dash'
}

Test 'add: a config without projects gets its first one' {
    $r = Add-ReiProject ('{ "bar": "/" }' | ConvertFrom-Json) 'C:\code\first' $null
    Assert-Equal 1 @($r.Config.projects).Count 'one project'
}

Test 'questions: folder and name checks, so rei -Add can ask again' {
    $cfg = New-TestConfig
    Assert-Match "already in the list as 'rei'" (Get-ReiFolderProblem $cfg 'C:/code/rei/') 'folder in the list'
    Assert-Null (Get-ReiFolderProblem $cfg 'C:\code\new') 'new folder is fine'
    Assert-Match 'needed' (Get-ReiNameProblem $cfg '') 'empty name'
    Assert-Match 'already a project' (Get-ReiNameProblem $cfg 'rei') 'name used'
    Assert-Null (Get-ReiNameProblem $cfg 'web') 'new name is fine'
}

Test 'write: two-space JSON that reads back the same, one-element arrays included' {
    $json = '{ "layout": { "panes": [ "builtin:panel" ], "claudeRatio": 0.7 }, "panel": { "sections": [] }, ' +
            '"projects": [ { "name": "a", "path": "C:/x y/a", "check": "npm test -- --grep \"a: b\"", "note": "it''s <ok> & fine" } ] }'
    $cfg = $json | ConvertFrom-Json
    $file = Join-Path $env:TEMP "rei-projects-test-$PID.json"
    try {
        Write-ReiConfig $cfg $file
        $text = [System.IO.File]::ReadAllText($file)
        Assert-Match '^\{\n  "layout": \{\n    "panes": \[\n      "builtin:panel"\n    \],' $text 'two-space indentation, "key": value'
        Assert-Match '"sections": \[\]' $text 'empty array on one line'
        Assert-True ($text.EndsWith("}`n")) 'ends with a newline'
        Assert-True ([System.IO.File]::ReadAllBytes($file)[0] -ne 0xEF) 'no BOM'
        $back = $text | ConvertFrom-Json
        Assert-Equal 1 @($back.layout.panes).Count 'one-element array stays an array'
        Assert-True ($back.layout.panes -is [array]) 'still an array'
        Assert-Equal 'npm test -- --grep "a: b"' $back.projects[0].check 'quotes and colons inside strings kept'
        Assert-Equal 'C:/x y/a' $back.projects[0].path 'spaces inside strings kept'
        Assert-Equal 0.7 $back.layout.claudeRatio 'numbers kept'
        Assert-True ($text.Contains("it's <ok> & fine")) 'apostrophes, < > and & written as they are'
    } finally { Remove-Item -LiteralPath $file -ErrorAction SilentlyContinue }
}

Complete-Tests

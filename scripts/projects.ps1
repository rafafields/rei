# Changes to the project list from the command line (dot-sourced by rei.ps1). Keep this file ASCII-only.
# The pure part (New-ReiProjectEntry, Add-ReiProject) is tested in tests\projects.tests.ps1.

# ConvertTo-Json in Windows PowerShell 5.1 indents by column and writes "key":  value. This rewrites
# its output with two spaces and "key": value, like the installer and the hand-written examples.
# Whitespace inside strings is kept; only whitespace between tokens is rewritten.
function Format-ReiJson([string]$Json) {
    $sb = New-Object System.Text.StringBuilder
    $indent = 0; $inString = $false; $escaped = $false
    $nl = { param($n) [void]$sb.Append("`n"); [void]$sb.Append('  ' * $n) }
    for ($i = 0; $i -lt $Json.Length; $i++) {
        $c = $Json[$i]
        if ($inString) {
            [void]$sb.Append($c)
            if ($escaped) { $escaped = $false } elseif ($c -eq '\') { $escaped = $true } elseif ($c -eq '"') { $inString = $false }
            continue
        }
        switch -CaseSensitive ($c) {
            '"' { $inString = $true; [void]$sb.Append($c) }
            { $_ -eq '{' -or $_ -eq '[' } {
                # Empty object or array: keep it on one line.
                $j = $i + 1; while ($j -lt $Json.Length -and [char]::IsWhiteSpace($Json[$j])) { $j++ }
                $close = if ($c -eq '{') { '}' } else { ']' }
                if ($j -lt $Json.Length -and $Json[$j] -eq $close) { [void]$sb.Append("$c$close"); $i = $j }
                else { [void]$sb.Append($c); $indent++; & $nl $indent }
            }
            { $_ -eq '}' -or $_ -eq ']' } { $indent--; & $nl $indent; [void]$sb.Append($c) }
            ',' { [void]$sb.Append(','); & $nl $indent }
            ':' { [void]$sb.Append(': ') }
            default { if (-not [char]::IsWhiteSpace($c)) { [void]$sb.Append($c) } }
        }
    }
    $sb.ToString()
}

# Writes the config as UTF-8 without BOM, two-space JSON, ending in a newline.
function Write-ReiConfig($Config, [string]$Path) {
    $json = Format-ReiJson ($Config | ConvertTo-Json -Depth 20)
    # 5.1 escapes these for HTML; plain characters read better and are the same JSON.
    # Built from parts so no tool or editor turns the escape into the character.
    foreach ($pair in @(@('0027', "'"), @('003c', '<'), @('003e', '>'), @('0026', '&'))) {
        $json = $json.Replace(('\' + 'u' + $pair[0]), $pair[1])
    }
    [System.IO.File]::WriteAllText($Path, $json + "`n", (New-Object System.Text.UTF8Encoding($false)))
}

# A folder as the config writes it: absolute, forward slashes, no trailing slash.
function ConvertTo-ReiProjectPath([string]$Dir) {
    ($Dir -replace '\\', '/').TrimEnd('/')
}

# The default name for a folder: its last part, lowercase, spaces as dashes ("My App" -> my-app).
function Get-ReiDefaultProjectName([string]$Dir) {
    ((Split-Path -Leaf (ConvertTo-ReiProjectPath $Dir)).ToLowerInvariant() -replace '\s+', '-')
}

# Pure checks, one per question of rei -Add, so it can ask again. $null when the answer is fine.
function Get-ReiFolderProblem($Config, [string]$Dir) {
    $path = ConvertTo-ReiProjectPath $Dir
    $same = @($Config.projects | Where-Object { $_ -and (ConvertTo-ReiProjectPath $_.path) -eq $path }) | Select-Object -First 1
    if ($same) { return "$path is already in the list as '$($same.name)'" }
    $null
}
function Get-ReiNameProblem($Config, [string]$Name) {
    if (-not $Name) { return 'a name is needed' }
    if ($Name -match '\s') { return "the name can't have spaces: '$Name'" }
    if ($Name.StartsWith('-')) { return "the name can't start with '-': '$Name'" }
    if (@($Config.projects | Where-Object { $_ -and $_.name -eq $Name }).Count) { return "there is already a project called '$Name'" }
    $null
}

# Pure: adds a project to a parsed config. $Dir must be absolute and exist (rei.ps1 checks it).
# Returns @{ Config; Entry; Problem }: Problem is a message and Config is $null when it can't be added.
function Add-ReiProject($Config, [string]$Dir, [string]$Name) {
    $path = ConvertTo-ReiProjectPath $Dir
    if (-not $Name) { $Name = Get-ReiDefaultProjectName $path }
    $problem = Get-ReiFolderProblem $Config $path
    if (-not $problem) { $problem = Get-ReiNameProblem $Config $Name }
    if ($problem) { return @{ Config = $null; Entry = $null; Problem = $problem } }
    $projects = @($Config.projects | Where-Object { $_ })
    $entry = [pscustomobject]@{ name = $Name; path = $path }
    if ($null -eq $Config.projects) { $Config | Add-Member -NotePropertyName projects -NotePropertyValue @() }
    $Config.projects = @($projects) + $entry
    @{ Config = $Config; Entry = $entry; Problem = $null }
}

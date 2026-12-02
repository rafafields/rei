# rei-api: 1
# Recipe: the column of panes goes below Claude Code instead of to its right.
# Copy this file to config\layout.ps1. layout.claudeRatio is then the share of the height for Claude.
# The panes in layout.panes (or the panel alone) sit side by side in the bottom row.

function Get-ReiLayout($Ctx) {
    New-ReiTab $Ctx
    if (@($Ctx.Panes).Count -gt 0) {
        New-ReiStack $Ctx $Ctx.Panes -First H -Share (1 - $Ctx.Ratio) -Then V
        'move-focus up'
    }
}

# Compiles StashCheck's redscript alone against a scratch copy of the vanilla
# script bundle, so syntax and type errors show up without launching the game.
#
# Usage:  powershell -NoProfile -File tools\check-reds.ps1
#
# Why not compile the whole r6\scripts folder? RED4ext plugins (Codeware,
# mod_settings, ...) inject their scripts only at game launch, so a standalone
# compile of every installed mod floods the log with unrelated errors.

$ErrorActionPreference = 'Stop'

$game    = 'E:\SteamLibrary\steamapps\common\Cyberpunk 2077'
$repo    = Split-Path -Parent $PSScriptRoot
$scc     = Join-Path $game 'engine\tools\scc.exe'
$bundle  = Join-Path $game 'r6\cache\final.redscripts'
$scratch = Join-Path $env:TEMP 'StashCheck-reds-check'

if (-not (Test-Path $scc))    { throw "redscript compiler not found: $scc" }
if (-not (Test-Path $bundle)) { throw "vanilla script bundle not found: $bundle" }

if (Test-Path $scratch) { Remove-Item -Recurse -Force $scratch }
New-Item -ItemType Directory -Force (Join-Path $scratch 'r6\scripts\StashCheck') | Out-Null
New-Item -ItemType Directory -Force (Join-Path $scratch 'r6\cache')  | Out-Null
New-Item -ItemType Directory -Force (Join-Path $scratch 'r6\logs')   | Out-Null

Copy-Item $bundle (Join-Path $scratch 'r6\cache\final.redscripts')
Copy-Item (Join-Path $repo 'r6\scripts\StashCheck\*.reds') (Join-Path $scratch 'r6\scripts\StashCheck\')

& $scc -compile (Join-Path $scratch 'r6\scripts') (Join-Path $scratch 'r6\cache\final.redscripts.modded')
$code = $LASTEXITCODE

Write-Host ''
Get-ChildItem (Join-Path $scratch 'r6\logs') -Filter *.log | ForEach-Object {
    Get-Content $_.FullName | Where-Object { $_ -match 'ERROR|WARN|Compilation complete' }
}

if ($code -ne 0) { Write-Host "redscript compile FAILED (exit $code)" -ForegroundColor Red }
else             { Write-Host 'redscript compile OK' -ForegroundColor Green }
exit $code

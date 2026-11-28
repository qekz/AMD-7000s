# Prepares everything ahead of a run, with the switches scripts\play-tuned.ps1 plays with (they
# change what the shaders translate to, so the prepared ones fit the game):
#   1. every shader in the game folder translated into the shader cache (a few minutes),
#   2. every pipeline the game has ever made built into the driver's cache (`victory warm`; up to
#      an hour the first time, seconds afterwards; Ctrl+C stops it and the next call goes on).
# Run it after the first build, after each new build and after a new graphics driver.
#   scripts\prepare.ps1                 both steps
#   scripts\prepare.ps1 -Jobs 6         fewer processes at once (the PC stays more usable)
#   scripts\prepare.ps1 -NoPatches      for scripts\play-tuned.ps1 -NoPatches
param([int]$Jobs = 0, [switch]$NoPatches, [switch]$NoBigHeap, [switch]$ShadersOnly)
$ErrorActionPreference = 'Stop'
$root = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$victory = Join-Path $root 'target\release\victory.exe'
if (-not (Test-Path $victory)) { Write-Host "No $victory. Build it first: cargo build --locked --release -p victory"; return }
if (Get-CimInstance Win32_Process -Filter "Name='victory.exe'" | Where-Object { $_.CommandLine -match ' run ' }) {
    Write-Host 'The game is still running: end it first.'; return
}
Push-Location $root
try { $config = & $victory config | ForEach-Object { "$_" } } finally { Pop-Location }
$gameDir = ($config | Where-Object { $_ -match '^game_dir\s*:' } | Select-Object -First 1) -replace '^game_dir\s*:\s*', ''
if (-not $gameDir -or -not (Test-Path $gameDir)) { Write-Host 'No game folder in victory.toml (game_dir).'; return }

# Only the switches that change the translation or the pipelines, as play-tuned.ps1 sets them.
$paths = 'VICTORY_CONFIG', 'VICTORY_GAME_DIR', 'VICTORY_CACHE_DIR', 'VICTORY_DATA_DIR'
Get-ChildItem Env:VICTORY_* | Where-Object { $_.Name -notin $paths } | ForEach-Object { Remove-Item "Env:$($_.Name)" }
if (-not $NoPatches) {
    $env:VICTORY_PORT_CONSTANTS = '1'; $env:VICTORY_PORT_DESCRIPTORS = '1'; $env:VICTORY_PORT_CBV = '1'
    $env:VICTORY_PORT_GUARD = '1'; $env:VICTORY_PORT_JOURNAL = '1'
}
if (-not $NoBigHeap) { $env:VICTORY_BIG_HEAP = '1' }
$env:VICTORY_LOG = 'warn'

Push-Location $root
try {
    $started = Get-Date
    Write-Host "Translating every shader in $gameDir ..."
    & $victory shaders $gameDir
    Write-Host ("Shaders done after {0:hh\:mm\:ss}." -f ((Get-Date) - $started))
    if (-not $ShadersOnly) {
        $started = Get-Date
        Write-Host 'Building every pipeline the game has made (Ctrl+C stops it; the next call goes on) ...'
        $warm = @('warm') + $(if ($Jobs -gt 0) { @('--jobs', "$Jobs") } else { @() })
        & $victory @warm
        Write-Host ("Pipelines done after {0:hh\:mm\:ss}." -f ((Get-Date) - $started))
    }
} finally { Pop-Location }

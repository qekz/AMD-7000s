# Macht ALLE Pipelines, die das Spiel je angelegt hat (rund 84.000), einmal vorab fertig, so
# dass beim Erkunden keine mehr mitten im Spiel erstellt werden muss (das sind die harten
# Ruckler). Einmal pro neuem Build oder Grafiktreiber; dauert etwa eine Stunde, kann jederzeit
# mit Strg+C abgebrochen werden und macht beim naechsten Aufruf dort weiter.
# Setzt dieselben Schalter wie scripts\play-tuned.ps1, die die Uebersetzung beeinflussen
# (sonst passen die fertigen Pipelines nicht zum Spiel).
#   scripts\warm-all.ps1                 alle
#   scripts\warm-all.ps1 -Jobs 6         weniger Prozesse gleichzeitig (der PC bleibt nutzbarer)
param([int]$Jobs = 0, [switch]$NoBigHeap, [switch]$NoPatches)
$root = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$victory = Join-Path $root 'target\release\victory.exe'
if (-not (Test-Path $victory)) { Write-Host "Kein $victory. Erst bauen: cargo build --locked --release -p victory"; return }
if (Get-CimInstance Win32_Process -Filter "Name='victory.exe'" | Where-Object { $_.CommandLine -match ' run ' }) {
    Write-Host 'Das Spiel laeuft noch: erst beenden.'; return
}
$paths = 'VICTORY_CONFIG', 'VICTORY_GAME_DIR', 'VICTORY_CACHE_DIR', 'VICTORY_DATA_DIR'
Get-ChildItem Env:VICTORY_* | Where-Object { $_.Name -notin $paths } | ForEach-Object { Remove-Item "Env:$($_.Name)" }
if (-not $NoPatches) {
    $env:VICTORY_PORT_CONSTANTS = '1'; $env:VICTORY_PORT_DESCRIPTORS = '1'; $env:VICTORY_PORT_CBV = '1'; $env:VICTORY_PORT_GUARD = '1'
}
if (-not $NoBigHeap) { $env:VICTORY_BIG_HEAP = '1' }
$env:VICTORY_LOG = 'warn'
$args2 = @('warm') + $(if ($Jobs -gt 0) { @('--jobs', "$Jobs") } else { @() })
$started = Get-Date
Push-Location $root
try { & $victory @args2 } finally { Pop-Location }
Write-Host ("Fertig nach {0:hh\:mm\:ss}." -f ((Get-Date) - $started))

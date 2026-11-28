# Misst Einstellungen nacheinander: startet das Spiel je Einstellung fuer -Seconds Sekunden
# (es laedt von selbst in die Welt; nichts anfassen), dann frame-stats.ps1 ueber jedes Log.
#   scripts\bench.ps1 -Configs @{ basis = @{}; split = @{ VICTORY_SUBMIT_SPLIT = '1' } }
param(
    [Parameter(Mandatory)][hashtable]$Configs,
    [int]$Seconds = 180,
    [ValidateSet('release', 'diag')][string]$Build = 'release',
    [switch]$RayTracing,
    [ValidateSet('series-x', 'series-s')][string]$Console = 'series-x'
)
. (Join-Path $PSScriptRoot 'logdir.ps1')
$dir = Join-Path (Get-VictoryLogDir) ("bench-{0:yyyy-MM-dd_HH-mm}" -f (Get-Date))
New-Item -ItemType Directory -Force $dir | Out-Null
foreach ($name in ($Configs.Keys | Sort-Object)) {
    $log = Join-Path $dir "$name.log"
    Write-Host "=== $name" ($Configs[$name].GetEnumerator() | ForEach-Object { "$($_.Key)=$($_.Value)" })
    & (Join-Path $PSScriptRoot 'play-tuned.ps1') -Build $Build -RayTracing:$RayTracing -Console $Console -NoWarm `
        -Seconds $Seconds -Log $log -More $Configs[$name] | Out-Null
    Start-Sleep -Seconds 5   # das Spiel ganz beenden lassen
}
Get-ChildItem $dir -Filter '*.log' | ForEach-Object { & (Join-Path $PSScriptRoot 'frame-stats.ps1') $_.FullName } |
    Format-Table -AutoSize

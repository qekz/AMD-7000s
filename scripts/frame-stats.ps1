# Wertet ein Log von play-tuned.ps1 aus: Bildzeiten in der Welt (Menues und Ladebildschirme,
# in denen fast nichts vorbereitet wird, zaehlen nicht), Median und schlechteste 10 %.
#   scripts\frame-stats.ps1 <log folder>\run-....log
#   scripts\frame-stats.ps1                      (das neueste Log / the newest log)
param([string]$Path = '', [int]$SkipWorld = 4)
if (-not $Path) {
    . (Join-Path $PSScriptRoot 'logdir.ps1')
    $Path = (Get-ChildItem (Get-VictoryLogDir) -Filter '*.log' | Sort-Object LastWriteTime | Select-Object -Last 1).FullName
}
$rows = foreach ($line in [System.IO.File]::ReadLines($Path)) {
    if ($line -match '([\d.]+) fps, ([\d.]+) ms/frame \(([\d.]+) preparing: copies ([\d.]+) ms ([\d.]+) MB, textures ([\d.]+) ms ([\d.]+) MB; ([\d.]+) on the GPU; ([\d.]+) copying back') {
        $inv = [Globalization.CultureInfo]::InvariantCulture
        [pscustomobject]@{
            Ms = [double]::Parse($matches[2], $inv); Prep = [double]::Parse($matches[3], $inv)
            Copies = [double]::Parse($matches[4], $inv); Gpu = [double]::Parse($matches[8], $inv)
            Back = [double]::Parse($matches[9], $inv)
        }
    }
}
$world = @($rows | Where-Object { $_.Prep -gt 5 } | Select-Object -Skip $SkipWorld)
if ($world.Count -lt 3) { Write-Host "$Path : zu wenige Messpunkte in der Welt ($($world.Count))"; return }
function Median($v) { $s = @($v | Sort-Object); if ($s.Count % 2) { $s[[int][math]::Floor($s.Count / 2)] } else { ($s[$s.Count / 2 - 1] + $s[$s.Count / 2]) / 2 } }
$ms = @($world.Ms | Sort-Object)
$p90 = $ms[[int][math]::Floor(($ms.Count - 1) * 0.9)]
$med = Median $world.Ms
[pscustomobject]@{
    Log        = Split-Path $Path -Leaf
    Punkte     = $world.Count
    'ms Median' = [math]::Round($med, 1)
    'fps Median' = [math]::Round(1000 / $med, 1)
    'ms 90 %'  = [math]::Round($p90, 1)
    'Haenger (>100 ms)' = @($world | Where-Object Ms -gt 100).Count
    Vorbereiten = [math]::Round((Median $world.Prep), 1)
    Kopien     = [math]::Round((Median $world.Copies), 1)
    GPU        = [math]::Round((Median $world.Gpu), 1)
    Zurueck    = [math]::Round((Median $world.Back), 1)
}

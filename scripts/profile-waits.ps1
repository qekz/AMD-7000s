# Wo die Threads mit dem Namen -Threads warten: fuer jede Stichprobe, deren oberster Rahmen in
# Windows liegt (ntdll, KERNELBASE, ...), die ersten eigenen Funktionen darunter (bis -Depth),
# zusammengezaehlt. Die Datei ist die von VICTORY_PROFILE.
#   scripts\profile-waits.ps1 <log folder>\run-....log.profile.txt -Threads victory-submit
param(
    [Parameter(Mandatory)][string]$Path,
    [string]$Threads = 'victory-submit',
    [ValidateSet('release', 'diag')][string]$Build = 'release',
    [int]$Depth = 3,
    [int]$Top = 25
)
$src = Get-Content (Join-Path $PSScriptRoot 'profile-report.ps1') -Raw
$def = [regex]::Match($src, "(?s)-MemberDefinition @'\r?\n(.*?)\r?\n'@").Groups[1].Value
Add-Type -Namespace VictoryWaits -Name Sym -MemberDefinition $def
$exe = (Resolve-Path (Join-Path $PSScriptRoot "..\target\$Build\victory.exe")).Path
if (-not [VictoryWaits.Sym]::Open($exe)) { Write-Host "Symbole von $exe nicht geladen."; return }
$names = @{}
function Get-Name([string]$f) {
    if ($names.ContainsKey($f)) { return $names[$f] }
    $n = $f
    if ($f -match '^victory\.exe\+0x([0-9a-f]+)$') {
        $s = [VictoryWaits.Sym]::Name([Convert]::ToUInt64($matches[1], 16))
        if ($s) { $n = $s; while ($n -match '<[^<>]*>') { $n = $n -replace '<[^<>]*>', '' }; $n = $n -replace '::h[0-9a-f]{16}$', '' }
    } elseif ($f -match '^([^+]+)\+') { $n = $matches[1] }
    $names[$f] = $n
    $n
}
$skip = '^(ntdll|KERNELBASE|kernel32|KERNEL32|win32u)\.(dll|DLL)$|^std::|^core::|^alloc::|parking_lot|^windows'
$tn = @{}; $by = @{}; $total = 0; $all = 0
foreach ($line in [System.IO.File]::ReadLines($Path)) {
    if ($line -match '^thread (\d+) \S* \d+ \d+ ?(.*)$') { $tn[$matches[1]] = $matches[2]; continue }
    if ($line -notmatch '^stack (\d+) \d+ (\d+) (.*)$') { continue }
    $name = "$($tn[$matches[1]])"
    if (-not $name.StartsWith($Threads)) { continue }
    $n = [int64]$matches[2]; $frames = $matches[3].TrimEnd(';').Split(';')
    $all += $n
    if ((Get-Name $frames[0]) -notmatch '^(ntdll|KERNELBASE|kernel32|KERNEL32|win32u)\.(dll|DLL)$') { continue }
    $total += $n
    $ours = @($frames | ForEach-Object { Get-Name $_ } | Where-Object { $_ -notmatch $skip } | Select-Object -First $Depth)
    $key = if ($ours) { $ours -join '  <-  ' } else { '(nur System)' }
    $by[$key] = $by[$key] + $n
}
Write-Host ("Wartend: {0} von {1} Stichproben ({2:N1} %), Threads '{3}'" -f $total, $all, (100.0 * $total / [math]::Max(1, $all)), $Threads)
$by.GetEnumerator() | Sort-Object Value -Descending | Select-Object -First $Top |
    ForEach-Object { '{0,5:N1} %  {1}' -f ($_.Value * 100.0 / [math]::Max(1, $all)), $_.Key }

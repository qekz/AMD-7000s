# The folder scripts\play-tuned.ps1 writes its logs to: <cache_dir>\..\logs from victory.toml
# (through `victory config`), else %LOCALAPPDATA%\victory\logs. Dot-source it: . .\logdir.ps1
function Get-VictoryLogDir {
    $root = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
    $victory = @('release', 'diag') | ForEach-Object { Join-Path $root "target\$_\victory.exe" } | Where-Object { Test-Path $_ } | Select-Object -First 1
    $cacheDir = ''
    if ($victory) {
        Push-Location $root
        try { $config = & $victory config | ForEach-Object { "$_" } } finally { Pop-Location }
        $cacheDir = ($config | Where-Object { $_ -match '^cache_dir\s*:' } | Select-Object -First 1) -replace '^cache_dir\s*:\s*', ''
    }
    if ($cacheDir) { Join-Path (Split-Path $cacheDir -Parent) 'logs' } else { Join-Path $env:LOCALAPPDATA 'victory\logs' }
}

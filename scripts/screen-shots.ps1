# Bildschirmfotos des ganzen Hauptbildschirms waehrend eines Laufs: wartet auf victory.exe,
# dann nach jeder Zeit in -At (Sekunden ab Start) ein PNG in -Folder.
#   scripts\screen-shots.ps1 -Folder D:\victory-data\shots\a -At 120,170
param([Parameter(Mandatory)][string]$Folder, [int[]]$At = @(120, 170))
Add-Type -AssemblyName System.Drawing, System.Windows.Forms
New-Item -ItemType Directory -Force $Folder | Out-Null
$p = $null
while (-not $p) { $p = Get-Process victory -ErrorAction SilentlyContinue | Sort-Object StartTime | Select-Object -Last 1; if (-not $p) { Start-Sleep 1 } }
foreach ($s in ($At | Sort-Object)) {
    $wait = $s - ((Get-Date) - $p.StartTime).TotalSeconds
    if ($wait -gt 0) { Start-Sleep -Milliseconds ([int]($wait * 1000)) }
    if ($p.HasExited) { break }
    $b = [System.Windows.Forms.Screen]::PrimaryScreen.Bounds
    $bmp = New-Object System.Drawing.Bitmap $b.Width, $b.Height
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $g.CopyFromScreen($b.Location, [System.Drawing.Point]::Empty, $b.Size)
    $file = Join-Path $Folder ("shot-{0:000}s.png" -f $s)
    $bmp.Save($file, [System.Drawing.Imaging.ImageFormat]::Png)
    $g.Dispose(); $bmp.Dispose()
    $file
}

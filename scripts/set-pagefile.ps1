# Legt die Auslagerungsdatei fest auf D: (48 GB) und laesst auf C: nur eine kleine (2-4 GB).
# Warum: Das Spiel sichert sich 35-46 GB Speicher zu, von dem ein Teil (Speicher der
# Grafikkarte) nie ins RAM geht, aber trotzdem zaehlt. Mit 32 GB RAM und der von Windows
# verwalteten Datei auf C: waechst diese waehrend des Spiels und C: steht auf 100 %.
# Eine feste, grosse Datei auf D: kostet kein RAM, waechst nicht und haelt C: frei.
#
#   scripts\set-pagefile.ps1            (als Administrator) setzen; danach neu starten
#   scripts\set-pagefile.ps1 -Revert    zurueck zu "von Windows verwaltet"
param(
    [string]$Drive = 'D',
    [int]$SizeMB = 49152,
    [switch]$Revert
)
$ErrorActionPreference = 'Stop'
$admin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole(
    [Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $admin) { Write-Host 'Bitte in einer PowerShell als Administrator ausfuehren.'; return }

$cs = Get-CimInstance Win32_ComputerSystem
if ($Revert) {
    Get-CimInstance Win32_PageFileSetting | Remove-CimInstance
    Set-CimInstance -InputObject $cs -Property @{ AutomaticManagedPagefile = $true }
    Write-Host 'Auslagerungsdatei wieder von Windows verwaltet. Neu starten, damit es gilt.'
    return
}

$free = [math]::Floor((Get-PSDrive $Drive).Free / 1MB)
if ($free -lt $SizeMB + 20480) { Write-Host "Auf ${Drive}: sind nur $free MB frei; zu wenig fuer $SizeMB MB."; return }

Set-CimInstance -InputObject $cs -Property @{ AutomaticManagedPagefile = $false }
Get-CimInstance Win32_PageFileSetting | Remove-CimInstance
New-CimInstance -ClassName Win32_PageFileSetting -Property @{ Name = 'C:\pagefile.sys' } | Out-Null
Get-CimInstance Win32_PageFileSetting | Where-Object Name -eq 'C:\pagefile.sys' |
    Set-CimInstance -Property @{ InitialSize = [uint32]2048; MaximumSize = [uint32]4096 }
$name = "${Drive}:\pagefile.sys"
New-CimInstance -ClassName Win32_PageFileSetting -Property @{ Name = $name } | Out-Null
Get-CimInstance Win32_PageFileSetting | Where-Object Name -eq $name |
    Set-CimInstance -Property @{ InitialSize = [uint32]$SizeMB; MaximumSize = [uint32]$SizeMB }

Get-CimInstance Win32_PageFileSetting | Format-Table Name, InitialSize, MaximumSize
Write-Host 'Gesetzt. Neu starten, damit es gilt. Rueckgaengig: scripts\set-pagefile.ps1 -Revert'

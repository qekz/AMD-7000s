# AMD-7000s's launcher (English summary; the notes below are in German, messages follow the
# system language):
#   scripts\play-tuned.ps1                       play (release build), drawn at 1080p, 1440p output
#   scripts\play-tuned.ps1 -Resolution 1440      drawn and output at 2560x1440 (also: 4k)
#   scripts\play-tuned.ps1 -RayTracing           the title's ray-traced light (much slower)
#   scripts\play-tuned.ps1 -Safe / -NoPatches    leave out the newest ways / the renderer patches
#   scripts\play-tuned.ps1 -More @{VICTORY_PANEL='1'}   any other switch
# Settings follow the PC: full textures from 20 GB of VRAM, in-place memory by the RAM size,
# one list translator per logical processor. Before the first start: scripts\prepare.ps1.
#
# Startet das Spiel mit den Einstellungen von scripts\play.ps1 (VIctory-7900XTX) und den
# Renderer-Patches 1, 2, 5, 6 und 7 (README "Renderer patches"), im Series-X-Profil (volle
# Aufloesung), abgestimmt auf diesen PC (Ryzen 7 9800X3D, Radeon RX 7900 XTX, 32 GB RAM).
# scripts\play.ps1 bleibt unveraendert und ist der Rueckweg, wenn hier etwas nicht laeuft.
#
#   scripts\play-tuned.ps1 -NoPatches          ohne die Renderer-Patches (wenn etwas falsch aussieht)
#   scripts\play-tuned.ps1 -Console series-s   kleinere Aufloesung (1080p), etwas schneller
#
#   scripts\play-tuned.ps1                 normaler Start (Release-Build)
#   scripts\play-tuned.ps1 -RayTracing     mit Schatten von Sonne/Lampen und Licht in Raeumen (langsamer)
#   scripts\play-tuned.ps1 -Safe           ohne die neueren, schnelleren Wege (wenn etwas falsch aussieht)
#   scripts\play-tuned.ps1 -Build diag     Diagnose-Build (mehr Zahlen im Log, langsamer)
#   scripts\play-tuned.ps1 -NoWarm         nach dem Spiel keine Pipelines vorbereiten
#   scripts\play-tuned.ps1 -More @{VICTORY_PANEL='1'}   weitere Schalter
#   scripts\play-tuned.ps1 -Gemessen       der gemessene Stand vom 26.11. (target\release\victory-gemessen.exe)
#                                          ohne die Aenderungen vom 27.11. (unten)
#
# Neu am 27.11. (RAM und Rueckkopien; aus LibsMQG/hle-d3d12-7900xtx, dort gemessen):
# - VICTORY_POOL_DISCARD: Seiten des Streaming-Speichers, die das Spiel zurueckgegeben hat, gibt
#   Windows frei statt sie auszulagern (nur wenn weniger als 4 GB RAM frei sind).
# - VICTORY_PRELUDE_POOL: Vorlauf-Befehlslisten aus einem gemeinsamen Vorrat statt ~1.000 eigener
#   (dort 1,5 GB weniger Grafikspeicher im RAM).
# - VICTORY_SKIP_WC_BACK: was Shader in Speicher schreiben, den die CPU des Spiels nur beschreibt,
#   wird ab 1 MiB nicht zurueckkopiert (dort 17 ms pro Frame weniger).
# Dazu (27.11. nachmittags) die 25 neuen Commits von avatarmanz/VIctory-7900XTX (origin/main, 014d52d):
# - Renderer-Patch 7, VICTORY_PORT_JOURNAL=1 (hier an): der Abgleich der Deskriptor-Tabellen beim
#   Absenden des Spiels statt am Ende der Vorbereitung (beim Autor 1-3 ms pro Frame weniger).
# - VICTORY_PORT_CONSTANTS_ORDER: Baeume/Palmen, die kurz verschwinden, und Licht, das in Raeumen
#   mit Lampen zwischen zu dunkel und zu hell springt, behoben (beim Autor 2-5 ms). Hier AUS (=0),
#   nur mit -Flackerfix an: im Lauf vom 27.11. 15:12 klemmte er 4.335 indirekte Draws pro Frame
#   einzeln, die Karte lief zu 98 statt 72 % und das Spiel mit 14 statt 24 fps.
# - Pop-in-Fix fuer indirekte Draws, RX-9070-XT-Fixes und HUD (Belobug), FSR 4.1.2 auf 4K (-Fsr4K,
#   braucht amd_fidelityfx_upscaler_dx12.dll vom AMD FidelityFX SDK neben victory.exe).
# Stuerzt ein Start damit ab (crashes.log nennt den Prozess), nehmen die naechsten Starts von
# selbst den gemessenen Stand, bis target\release\neu-abgestuerzt.txt geloescht ist.
#
# Was anders ist als bei play.ps1:
# - Das Log geht in eine Datei unter <cache_dir>\..\logs statt in die Konsole: tausende
#   Zeilen pro Sekunde in der Konsole bremsen das Spiel. Die letzten 10 Logs bleiben.
# - Vor dem Start wird geprueft, ob genug Speicher zugesichert werden kann; Programme,
#   die viel Speicher belegen, werden genannt (nicht beendet).
# - Waehrend des Spiels zeigt die Konsole alle 10 s den Speicherstand.
# - Die Pipelines, die das Spiel anlegt, werden aufgeschrieben (VICTORY_PIPELINE_BOOK=1),
#   und nach dem Spiel macht `victory warm --used` die benutzten fertig, damit beim
#   naechsten Start weniger fehlt und weniger ruckelt. Abbrechen mit Strg+C ist harmlos.
param(
    [string]$Exe = '',
    [switch]$Safe,
    [switch]$RayTracing,
    [ValidateSet('release', 'diag')][string]$Build = 'release',
    [switch]$NoWarm,
    [hashtable]$More = @{},
    [int]$Seconds = 0,      # > 0: das Spiel nach so vielen Sekunden beenden (Messlaeufe, scripts\bench.ps1)
    [string]$Log = '',      # Pfad der Log-Datei (sonst run-<Zeit>.log)
    [ValidateSet('series-x', 'series-s')][string]$Console = 'series-x',
    [switch]$NoPatches,
    [switch]$NoBigHeap,     # die kleinere Deskriptor-Tabelle wie bisher (VICTORY_BIG_HEAP aus)
    [switch]$Windowed,      # im Fenster mit Rahmen statt randlosem Vollbild (VICTORY_BORDERLESS aus)
    [switch]$Conservative,  # ohne LATE_WAIT_LISTS=1024, FILL_TITLE und zwei Frames Vorlauf (falls Bildfehler/Haenger)
    [Alias('Measured')][switch]$Gemessen,      # der gemessene Stand vom 26.11., ohne die Aenderungen vom 27.11.
    [ValidateSet('quality', 'balanced', 'performance')][string]$Fsr4K = '',  # FSR 4.1.2 auf 3840x2160 (Series X)
    [Alias('FlickerFix')][switch]$Flackerfix,    # VICTORY_PORT_CONSTANTS_ORDER an: kein Baum-/Lichtflackern, aber viel langsamer
    [int]$ListThreads = 0,  # Threads, die die Befehlslisten uebersetzen (0: so viele wie logische Prozessoren)
    # Aufloesung: '1080-1440' rendert intern 1920x1080 und gibt 2560x1440 aus (Standard);
    # '1440' rendert und gibt 2560x1440 aus; '4k' wie die Series X: 4K-Ausgabe, intern 2560x1440.
    [Alias('Resolution')][ValidateSet('1080-1440', '1440', '4k')][string]$Aufloesung = '1080-1440',
    # Bildrate: 30 wie die Konsole; 20 haelt jedes Bild bei 50 ms (27.11. abends: im Intro hakte damit
    # der Ton, deshalb nicht mehr Standard).
    [ValidateSet(20, 30)][int]$Fps = 30
)
$ErrorActionPreference = 'Stop'
# Messages in German on a German Windows, in English elsewhere.
$deutsch = (Get-UICulture).TwoLetterISOLanguageName -eq 'de'
function Msg([string]$de, [string]$en) { if ($deutsch) { $de } else { $en } }
$root = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
# Einmal mit dem Diagnose-Build: liegt target\release\diag-naechster-start.txt da, nimmt dieser
# Start target\diag\victory.exe (schreibt alle 5 s, wofuer der Arbeitsspeicher draufgeht; etwas
# langsamer). Die Datei geht erst, wenn der Lauf mehr als 5 Minuten dauerte.
$diagMarker = Join-Path $root 'target\release\diag-naechster-start.txt'
$diagOnce = $Build -eq 'release' -and (Test-Path $diagMarker) -and (Test-Path (Join-Path $root 'target\diag\victory.exe'))
if ($diagOnce) {
    $Build = 'diag'
    Write-Host (Msg 'Dieser Start nimmt einmal den Diagnose-Build (Speicher-Aufschluesselung im Log, etwas langsamer).' 'This start uses the diagnostics build once (a memory breakdown in the log, a little slower).') -ForegroundColor Cyan
}
$victory = Join-Path $root "target\$Build\victory.exe"
if (-not (Test-Path $victory)) {
    $flags = if ($Build -eq 'diag') { '--profile diag -p victory --features diagnostics' } else { '--release -p victory' }
    Write-Host (Msg "Kein $victory. Erst bauen: cargo build --locked $flags" "No $victory. Build it first: cargo build --locked $flags")
    return
}
# Die Aenderungen vom 27.11. (Kopf der Datei), ausser mit -Gemessen oder nach einem Absturz damit.
$crashMarker = Join-Path $root 'target\release\neu-abgestuerzt.txt'
$measured = Join-Path $root 'target\release\victory-gemessen.exe'
$neu = $true
if ($Build -eq 'release' -and ($Gemessen -or (Test-Path $crashMarker)) -and (Test-Path $measured)) {
    $neu = $false
    $victory = $measured
    if (-not $Gemessen) {
        Write-Host ''
        Write-Host (Msg 'Der letzte Start mit den Aenderungen vom 27.11. ist abgestuerzt: dieser Start nimmt den gemessenen Stand.' 'The last start with the new changes crashed: this start takes the measured build.') -ForegroundColor Yellow
        Write-Host (Msg "  (Wieder mit den Aenderungen: $crashMarker loeschen.)" "  (Delete $crashMarker to go back to the new changes.)") -ForegroundColor Yellow
        Write-Host ''
    }
}

# Pfade aus victory.toml (ueber `victory config`, das auch die Umgebungsvariablen beachtet).
Push-Location $root
try { $config = & $victory config | ForEach-Object { "$_" } } finally { Pop-Location }
$value = { param($name) ($config | Where-Object { $_ -match "^$name\s*:" } | Select-Object -First 1) -replace "^$name\s*:\s*", '' }
$gameDir = & $value 'game_dir'
$cacheDir = & $value 'cache_dir'
if (-not $Exe) {
    if (-not $gameDir -or -not (Test-Path $gameDir)) { Write-Host (Msg 'Kein Spielordner in victory.toml (game_dir). Mit -Exe angeben.' 'No game folder in victory.toml (game_dir). Pass -Exe.'); return }
    $found = Get-ChildItem $gameDir -Filter '*.exe' -File | Sort-Object Length -Descending | Select-Object -First 1
    if (-not $found) { Write-Host (Msg "Keine .exe in $gameDir. Mit -Exe angeben." "No .exe in $gameDir. Pass -Exe."); return }
    $Exe = $found.FullName
}
if (-not (Test-Path $Exe)) { Write-Host (Msg "Kein $Exe." "No $Exe."); return }
$Exe = (Resolve-Path $Exe).Path

# Der PC: RAM und Grafikspeicher (der groesste Wert der Grafikkarten in der Registry; Win32_VideoController
# kennt nur bis 4 GB).
$ramGB = [math]::Round((Get-CimInstance Win32_ComputerSystem).TotalPhysicalMemory / 1GB)
$vramGB = 0
try {
    $vramGB = [math]::Round(((Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\Class\{4d36e968-e325-11ce-bfc1-08002be10318}\0*' -Name 'HardwareInformation.qwMemorySize' -ErrorAction SilentlyContinue |
        ForEach-Object { [uint64]$_.'HardwareInformation.qwMemorySize' } | Measure-Object -Maximum).Maximum) / 1GB)
} catch {}

# Die Einstellungen von scripts\play.ps1 ...
$settings = @{
    VICTORY_TEXTURE_NO_WAIT = '1'; VICTORY_RELAY = '2'; VICTORY_WIDE_BACK = '1'; VICTORY_CARD_REHASH_RUNS = '1'
    VICTORY_JOIN_COPIES = '1'; VICTORY_INDIRECT_WINDOW = '1'; VICTORY_RELAY_COPY = '1'; VICTORY_CARD_STEPS = '2'
    VICTORY_INDIRECT_BATCH = '2'; VICTORY_MAP_THREADS = '1'; VICTORY_CARD_AWAKE = '1'
    # (play.ps1 setzt VICTORY_TITLE_PRIORITIES=0: dann laeuft der Streaming-Pager des Spiels mit
    # Prioritaet "Leerlauf" und kommt bei voller CPU nur alle paar Sekunden dran; laut Autor
    # Ladevorgaenge im Mittel 1,1 s, schlimmstenfalls 4,8 s zu spaet. Hier nicht gesetzt: die
    # Uebersetzungsschicht hebt "Leerlauf" auf "unter normal" an.)
    VICTORY_SHOW_AFTER = '1'; VICTORY_AMBIENT = '0.8'; VICTORY_D3D12_DRED = 'light'
}
if ($Safe) {
    $settings.VICTORY_UNDER_WIDE = '0'; $settings.VICTORY_LAND_ECHO = '0'
} else {
    $settings.VICTORY_THIN = '1'; $settings.VICTORY_JOIN_PARTS = '8'; $settings.VICTORY_UPLOAD_AHEAD = '1'
}
if ($RayTracing) { $settings.VICTORY_BVH_BUILDER = '1' }
# ... und die Renderer-Patches (README: zusammen 53-57 -> 45 ms a frame beim Autor).
# PORT_CBV aendert die Uebersetzung: der Shader-Cache haelt beide Fassungen.
if (-not $NoPatches) {
    $settings.VICTORY_PORT_CONSTANTS = '1'; $settings.VICTORY_PORT_DESCRIPTORS = '1'
    $settings.VICTORY_PORT_CBV = '1'; $settings.VICTORY_PORT_GUARD = '1'
    $settings.VICTORY_PORT_JOURNAL = '1'   # Patch 7 (der gemessene Stand vom 26.11. kennt ihn nicht)
}
if ($Fsr4K) { $settings.VICTORY_FSR_4K = $Fsr4K }
# Ausgabe passend zum Monitor (2560x1440) statt 4K: das Spiel skaliert sonst auf 4K hoch und
# rechnet seine Effekte in 4K, die dann wieder heruntergerechnet werden (27.11. abends: die
# Karte brauchte in schweren Szenen 33-41 ms pro Bild). Mit -Fsr4K bleibt es bei 4K.
# 20 fps (27.11. abends gewuenscht: lieber 20 gleichmaessig als 30 mit Einbruechen): das Spiel
# bekommt 50 ms je Bild, sein eigener Begrenzer und seine Simulation folgen (victory_loader::frame_rate).
if ($Fps -eq 20) { $settings.VICTORY_FRAME_INTERVAL_MS = '50' }
if (-not $Fsr4K -and $Aufloesung -ne '4k') {
    $settings.VICTORY_OUTPUT = '2560x1440'
    $settings.VICTORY_RENDER_SCALE = $(if ($Aufloesung -eq '1440') { '1.0' } else { '0.75' })   # 0.75: 1920x1080
}
$settings.VICTORY_PORT_CONSTANTS_ORDER = $(if ($Flackerfix) { '1' } else { '0' })
# Abgestimmt auf diesen PC:
# Doppelt so grosse Deskriptor-Tabelle (~3,1 statt ~1 Mio. Plaetze fuer Tabellen): mit der
# kleinen liefen dichte Szenen voll, Befehle fielen weg, die Tiefenschaerfe/Bewegungsunschaerfe
# des Spiels verschmierte das Bild und die Suche nach Platz hielt das Spiel an.
if (-not $NoBigHeap) { $settings.VICTORY_BIG_HEAP = '1' }
# Randloses Vollbild: AMD Fluid Motion Frames (Treiber) wirkt nur auf Vollbild-Fenster.
if (-not $Windowed) { $settings.VICTORY_BORDERLESS = '1' }
# Gemessen auf diesem PC (2026-11-26, beim Spielen, Median / langsamste 10 %):
#   vorher 44,8 / 49,5 ms; mit den drei Einstellungen unten 36,4 / 42,3 ms.
# Kleine Puffer (ab 64 KiB) im Grafikspeicher behalten: der Vorbereitungs-Thread kopiert
# weniger (33 -> 27 ms pro Frame).
$settings.VICTORY_CARD_BUFFERS_MIN_KB = '64'
# Die Helfer des Vorbereitungs-Threads warten 100 us wach, statt zu schlafen.
$settings.VICTORY_WIDE_SPIN = '100'
# Patch 2: die Nachkontrolle jeden Frame und bis zu 128 Seiten statt alle 8 Frames 16
# Seiten. Sie fand ~1.100 vom Patch uebersehene Verweise pro Frame statt ~200; die
# anderen blieben Frames lang alt: Objekte tauchten auf und verschwanden.
$settings.VICTORY_PORT_DESCRIPTORS_EVERY = '1'
$settings.VICTORY_PORT_DESCRIPTORS_CHECK = '128'
# Nachladen (DirectStorage): das Spiel fordert 32 MB Zwischenspeicher an; mit 16 Lade-Threads
# und Bloecken von mehreren MB passten nur wenige Anfragen gleichzeitig hinein, die anderen
# warteten. Entfernte Objekte kamen zu spaet und tauchten erst aus der Naehe auf.
# 256 MB wie codec-d/cool_fox 641835a4.
$settings.VICTORY_DSTORAGE_STAGING_MB = '256'
# Texturen, deren Speicher noch fehlte, wurden mit wachsendem Abstand neu geprueft: 1, 2, 4 ...
# bis 256 Frames, bei 25-30 fps also erst nach 8-10 s (Log: im Mittel 12,5 s, 9 von 10 unter
# 32 s vom Schreiben bis zur Anzeige). Der Speicher war laut Autor meist laengst da; Objekte
# blieben so lange unsichtbar oder ohne Textur, bis man nah dran war. Hoechstens 250 ms
# zwischen zwei Pruefungen (die Pruefung hat ein festes Zeitbudget pro Frame).
$settings.VICTORY_TEXTURE_LOOK_MS = '250'
# Hilfs-Threads auf dem kritischen Pfad eines Frames (Abgleich, Zurueckschreiben, Kopier-
# Helfer, Deskriptor-Pools) laufen "ueber normal" wie der Vorbereitungs-Thread. Zeitleiste:
# 2,8-5,2 ms pro Frame waren sie aufgeweckt, kamen aber nicht dran.
$settings.VICTORY_HELPER_PRIORITY = '1'
# Das Zurueckschreiben dessen, was Shader berechnet haben ("a landing's job"), stand in jeder
# Zeitleiste mit 2,3-2,8 ms pro Frame auf dem kritischen Pfad; die Formel deckelt bei 4 Threads
# (fuer CPUs ohne SMT gedacht). Mit 16 logischen Kernen: 6.
$settings.VICTORY_LAND_THREADS = '6'
# Mehr fps (vom Scarlett-Fork auf einem 9800X3D gemessen; -Conservative schaltet beides ab):
if (-not $Conservative) {
    # Mehr Befehlslisten im Flug, bevor der Vorbereitungs-Thread auf die Grafikkarte wartet
    # (256 -> 1024). Die Grenze schuetzte knappe Tabellenplaetze; mit VICTORY_BIG_HEAP reichen sie.
    $settings.VICTORY_LATE_WAIT_LISTS = '1024'
    # Kleine Konstanten-Schreibvorgaenge des Spiels warten nicht mehr auf jede laufende
    # Rueckkopie der Grafikkarte (Scarlett: 15-24 ms Warten pro Frame weniger).
    $settings.VICTORY_FILL_TITLE = '1'
    # (VICTORY_SUBMIT_FRAMES=2, zwei Frames Vorlauf: gemessen schlechter, 46,9 statt 36-39 ms.)
}
if ($neu) {
    # Gesehen (26./27.11., beim Spielen): 1-2 GB RAM frei, 16-24 GB Arbeitssatz des Spiels,
    # 10-11 GB Grafikspeicher im RAM, Windows las bis zu 90.000 Seiten pro Sekunde von der Platte;
    # 11-15 ms pro Frame Rueckkopien von der Karte.
    $settings.VICTORY_POOL_DISCARD = '1'
    $settings.VICTORY_PRELUDE_POOL = '1'
    $settings.VICTORY_SKIP_WC_BACK = '1'
    # Uebersetzen der Befehlslisten auf allen logischen Prozessoren statt auf 8 (27.11. abends:
    # schwere Szenen, ueber 10.000 Draws, brauchen 400-550 ms CPU pro Frame nur dafuer).
    $settings.VICTORY_THIN_THREADS = $(if ($ListThreads -gt 0) { "$ListThreads" } else { "$([Environment]::ProcessorCount)" })
    # Volle Texturaufloesung: die Uebernahme vom 27.11. (Belobugs RX-9070-XT-Commit fuer 16-GB-Karten)
    # begrenzt Texturen sonst auf 1024 Pixel. Die 7900 XTX hat 24 GB, der Stand vor der Uebernahme
    # kannte keine Grenze. Nur ab 20 GB Grafikspeicher: kleinere Karten behalten die Grenze
    # (sie fuellt sonst den Grafikspeicher; full textures from 20 GB of VRAM only).
    if ($vramGB -ge 20) { $settings.VICTORY_TEXTURE_MAX = '0' }
    # Bei knappem RAM (unter 4 GB frei) nur 1,5 GB Kopien von Spielspeicher-Fenstern behalten.
    # 27.11. abends: Spiel + VIctory brauchen 40-44 GB bei 32 GB RAM; in 5-s-Abschnitten mit
    # Bildern ueber 100 ms las Windows 12.000 Seiten/s von der Platte, ohne solche Bilder 3.700.
    $settings.VICTORY_WINDOW_BUDGET_MB = '1536'
}
# Neue Puffer nicht auf den Grafikspeicher warten lassen (aus eikkapine/victory-amd): im Lauf vom
# 27.11. 14:16 wartete das Spiel 154.000-mal, 102 s in 20 min, einmal 0,5 s am Stueck.
# Stuerzt ein Start damit ab, lassen die naechsten Starts nur diesen Schalter weg
# (target\release\ohne-pufferwarten.txt), erst ein weiterer Absturz nimmt den gemessenen Stand.
$bufferMarker = Join-Path (Split-Path $crashMarker -Parent) 'ohne-pufferwarten.txt'
$bufferNoWait = $neu -and -not (Test-Path $bufferMarker)
if ($bufferNoWait) { $settings.VICTORY_BUFFER_NO_WAIT = '1' }
# Fenster von Spielspeicher ausserhalb von Puffern direkt lesen statt kopieren (VICTORY_INPLACE=1,
# Stufe 1; dieselbe Technik wie Renderer-Port 1). 27.11. abends: 5,2 GB solcher Kopien bei 32 GB RAM.
# Stuerzt ein Start damit ab, lassen die naechsten nur diesen Schalter weg (ohne-inplace.txt).
$inplaceMarker = Join-Path (Split-Path $crashMarker -Parent) 'ohne-inplace.txt'
$inplace = $neu -and -not (Test-Path $inplaceMarker)
if ($inplace) {
    $settings.VICTORY_INPLACE = '1'
    # Hoechstens so viel Spielspeicher direkt (das Oeffnen haelt die Seiten im RAM): 3072 MB bei
    # 32 GB RAM, wie in LibsMQG/hle-d3d12-amd gemessen; 1536 bei 16-31 GB, 768 darunter, 4096 ab
    # 64 GB (in-place memory sized by the RAM).
    $settings.VICTORY_INPLACE_MB = $(if ($ramGB -ge 60) { '4096' } elseif ($ramGB -ge 30) { '3072' } elseif ($ramGB -ge 15) { '1536' } else { '768' })
}
# Aus LibsMQG/hle-d3d12-amd (28.11. uebernommen, dort gemessen auf 7900 XTX, 32 GB RAM):
# - SOFT_VIEWS=copies: die Ansichten der Seiten, die das Spiel fuer die Grafikkarte umlegt
#   (CopyPageMappings, Textur-Streaming), nur in den Buechern statt je ein MapViewOfFile3 und
#   UnmapViewOfFile2 unter der Adressraum-Sperre; erst bei Beruehrung echt. Fahren: Umlegen
#   316 -> 118 ms/s, Bilder p99 457 -> 271 ms. Hier: 11 % eines Spiel-Threads in diesen Aufrufen.
# - PORT_BUFFERS=1: Spielpuffer ueber 4 GiB, die in einem Stueck eines Abschnitts liegen, direkt
#   statt kopiert (Schnappschuesse 4,5 -> 2,6 ms pro Bild).
# - SYNC_IN_PLACE=1: die Deskriptor-Eintraege des Spiels vor Ort mit AVX2 verglichen statt erst
#   kopiert (4,6 -> 3,3 ms pro Bild).
# Stuerzt ein Start ab, lassen die naechsten den ersten noch aktiven dieser Schalter weg
# (ohne-softviews.txt, dann ohne-portbuffers.txt; SYNC_IN_PLACE bleibt, es aendert nur das Lesen).
$softMarker = Join-Path (Split-Path $crashMarker -Parent) 'ohne-softviews.txt'
$portBuffersMarker = Join-Path (Split-Path $crashMarker -Parent) 'ohne-portbuffers.txt'
$softViews = $neu -and -not (Test-Path $softMarker)
$portBuffers = $neu -and -not (Test-Path $portBuffersMarker)
if ($softViews) { $settings.VICTORY_SOFT_VIEWS = 'copies' }
if ($portBuffers) { $settings.VICTORY_PORT_BUFFERS = '1' }
if ($neu) {
    $settings.VICTORY_SYNC_IN_PLACE = '1'
    # Aus Op-lite (28.11.): hoechstens eine Million Tabelleneintraege fuer Deskriptoren ohne Ressource,
    # die aeltesten gehen (Sicherheitsnetz, falls die Tabelle wie am 27.11. wieder waechst: 9,9 Mio.,
    # 5,3 GB). BATCH_KEEP (Arbeitslisten des Sende-Threads wiederverwendet) ist im Code an.
    $settings.VICTORY_OWNERLESS_VIEWS = '1048576'
}
$settings.VICTORY_PIPELINE_BOOK = '1'                     # benutzte Pipelines aufschreiben (fuer warm)
$settings.VICTORY_MEMORY_MAP = '0'                        # Diagnose-Build: kein Gang durch den Adressraum
$settings.VICTORY_LOG = 'info,victory_gpu::texture=warn'  # die Textur-Meldungen sind die meisten Zeilen
foreach ($k in $More.Keys) { $settings[$k] = $More[$k] }

# Speicher vor dem Start.
function Get-MemoryState {
    $os = Get-CimInstance Win32_OperatingSystem
    [pscustomobject]@{
        FreeRamGB    = [math]::Round($os.FreePhysicalMemory / 1MB, 1)
        FreeCommitGB = [math]::Round($os.FreeVirtualMemory / 1MB, 1)
        CommitGB     = [math]::Round($os.TotalVirtualMemorySize / 1MB, 1)
    }
}
$mem = Get-MemoryState
Write-Host ((Msg "Speicher: {0} GB RAM frei, {1} von {2} GB zusicherbar frei" "Memory: {0} GB RAM free, {1} of {2} GB commit free") -f $mem.FreeRamGB, $mem.FreeCommitGB, $mem.CommitGB)
$heavy = 'Discord', 'Riot Client', 'RiotClientServices', 'EpicGamesLauncher', 'EpicWebHelper', 'steamwebhelper',
    'firefox', 'chrome', 'msedge', 'Spotify', 'Teams', 'ms-teams', 'OneDrive'
$running = Get-Process -ErrorAction SilentlyContinue | Where-Object { $heavy -contains $_.Name } |
    Group-Object Name | ForEach-Object {
        [pscustomobject]@{ Name = $_.Name; GB = [math]::Round(($_.Group | Measure-Object PrivateMemorySize64 -Sum).Sum / 1GB, 1) }
    } | Sort-Object GB -Descending
if ($mem.FreeCommitGB -lt 45) {
    Write-Host ''
    Write-Host (Msg 'WARNUNG: Das Spiel braucht 35-46 GB zugesicherten Speicher.' 'WARNING: the game commits 35-46 GB of memory.') -ForegroundColor Yellow
    Write-Host (Msg '  Sonst vergroessert Windows die Auslagerungsdatei auf C: und lagert aus (SSD 100 %, wenige fps).' '  Otherwise Windows grows the page file and pages (disk at 100 %, few fps).') -ForegroundColor Yellow
    if ($running) {
        Write-Host (Msg '  Vorher schliessen spart:' '  Closing these first saves:') -ForegroundColor Yellow
        $running | ForEach-Object { Write-Host ("    {0,-20} {1} GB" -f $_.Name, $_.GB) -ForegroundColor Yellow }
    }
    Write-Host (Msg '  Dauerhaft: scripts\set-pagefile.ps1 (Auslagerungsdatei fest auf D:, einmal als Administrator).' '  For good: scripts\set-pagefile.ps1 (a fixed page file on a second drive, once as administrator).') -ForegroundColor Yellow
    Write-Host ''
}

# Log-Datei, die letzten 10 bleiben.
$logDir = if ($cacheDir) { Join-Path (Split-Path $cacheDir -Parent) 'logs' } else { Join-Path $env:LOCALAPPDATA 'victory\logs' }
New-Item -ItemType Directory -Force $logDir | Out-Null
Get-ChildItem $logDir -Filter 'run-*.log' | Sort-Object LastWriteTime -Descending | Select-Object -Skip 9 | Remove-Item -Force
$log = if ($Log) { $Log } else { Join-Path $logDir ("run-{0:yyyy-MM-dd_HH-mm-ss}.log" -f (Get-Date)) }

# Einmalige Messung, wohin die CPU-Zeit geht: liegt target\release\profil-naechster-start.txt da,
# zeichnet dieser Start von 2:30 bis 5:30 min alle 4 ms die Stacks aller Threads auf, auch
# die des Spiels (kostet etwas Leistung). Die Datei geht erst, wenn das Profil geschrieben ist
# (27.11. abends: ein Start, der nach Sekunden beendet wurde, hatte sie schon verbraucht).
# Auswerten: scripts\profile-report.ps1 <log>.profile.txt -Threads victory-list
$profileMarker = Join-Path (Split-Path $crashMarker -Parent) 'profil-naechster-start.txt'
$profiling = $Build -eq 'release' -and $neu -and (Test-Path $profileMarker)
if ($profiling) {
    $settings.VICTORY_PROFILE = "150,330,4,$log.profile.txt"
    Write-Host (Msg 'Dieser Start misst einmal, wohin die CPU-Zeit geht (2:30 bis 5:30 min, etwas langsamer).' 'This start records once where the CPU time goes (2:30 to 5:30 min, a little slower).')
}

# Andere VICTORY_-Einstellungen in diesem Fenster gehen, die Pfade bleiben.
$paths = 'VICTORY_CONFIG', 'VICTORY_GAME_DIR', 'VICTORY_CACHE_DIR', 'VICTORY_DATA_DIR'
Get-ChildItem Env:VICTORY_* | Where-Object { $_.Name -notin $paths } | ForEach-Object { Remove-Item "Env:$($_.Name)" }
foreach ($k in $settings.Keys) { Set-Item "Env:$k" $settings[$k] }
$env:NO_COLOR = '1'   # keine Farbcodes in der Log-Datei

$mode = @($Build, $Console, "$Fps fps",$(if ($settings.VICTORY_OUTPUT) { (Msg "Ausgabe" "output") + " $($settings.VICTORY_OUTPUT), " + (Msg "Renderskala" "render scale") + " $($settings.VICTORY_RENDER_SCALE)" } else { (Msg 'Ausgabe 4K' '4K output') }),$(if ($NoPatches) { (Msg 'ohne Patches' 'no patches') } else { 'Patches' }), $(if ($NoBigHeap) { (Msg 'kleine Tabelle' 'small heap') } else { (Msg 'grosse Tabelle' 'big heap') }), $(if ($Windowed) { (Msg 'Fenster' 'windowed') } else { (Msg 'randloses Vollbild' 'borderless') }), $(if ($RayTracing) { 'RayTracing' }), $(if ($Safe) { 'Safe' }), $(if ($neu) { $((Msg 'neu: RAM-Freigabe, Vorlauf-Vorrat, weniger Rueckkopien, Patch 7, ' 'new: RAM release, prelude pool, fewer copy-backs, patch 7, ') + $settings.VICTORY_THIN_THREADS + (Msg ' Listen-Threads' ' list threads') + $(if ($settings.VICTORY_TEXTURE_MAX -eq '0') { (Msg ', volle Texturen' ', full textures') } else { '' }) + $(if ($bufferNoWait) { (Msg ', Puffer ohne Warten' ', buffers not waited for') } else { '' })) } else { (Msg 'gemessener Stand 26.11.' 'measured build') })) | Where-Object { $_ }
Write-Host ((Msg "Starte {0} ({1})" "Starting {0} ({1})") -f (Split-Path $Exe -Leaf), ($mode -join ', '))
Write-Host "Log: $log"
Write-Host (Msg '(Live mitlesen in einem zweiten Fenster: Get-Content -Wait -Tail 20 <Log>)' '(Follow it live in a second window: Get-Content -Wait -Tail 20 <log>)')
$started = Get-Date
$p = Start-Process -FilePath $victory -ArgumentList @('run', "`"$Exe`"", '--console', $Console, '--execute') -WorkingDirectory $root `
    -NoNewWindow -PassThru -RedirectStandardError $log
$null = $p.Handle   # sonst kennt Windows PowerShell 5.1 den Exit-Code spaeter nicht
$memLog = "$log.mem.txt"   # Speicherstand alle 10 s, zum Abgleich mit den Bildzeiten im Log
Set-Content -Path $memLog -Value 'uhrzeit_utc privat_gb arbeitssatz_gb ram_frei_gb zusicherbar_frei_gb seiten_von_platte_pro_s grafik_im_ram_gb grafik_karte_gb' -Encoding ascii
while (-not $p.WaitForExit(10000)) {
    $p.Refresh()
    $m = Get-MemoryState
    # Seiten, die von der Platte gelesen werden mussten (ausgelagert): hoch heisst, das Spiel wartet auf die SSD.
    $faults = try { [int](Get-CimInstance Win32_PerfFormattedData_PerfOS_Memory -ErrorAction Stop).PagesInputPersec } catch { -1 }
    # Grafikspeicher des Spiels: im RAM (mit der Karte geteilt) und auf der Karte.
    $gpu = @(Get-CimInstance Win32_PerfFormattedData_GPUPerformanceCounters_GPUProcessMemory -ErrorAction SilentlyContinue |
        Where-Object { $_.Name -like "pid_$($p.Id)_*" })
    $shared = ($gpu | Measure-Object SharedUsage -Sum).Sum / 1GB; $dedicated = ($gpu | Measure-Object DedicatedUsage -Sum).Sum / 1GB
    Write-Host ((Msg "{0:mm\:ss}  Spiel {1,5:N1} GB privat, {2,5:N1} GB im RAM, Grafik {6,4:N1} GB im RAM + {7,4:N1} GB Karte | RAM frei {3,5:N1} GB | zusicherbar frei {4,5:N1} GB | ausgelagert gelesen {5}/s" "{0:mm\:ss}  game {1,5:N1} GB private, {2,5:N1} GB in RAM, graphics {6,4:N1} GB in RAM + {7,4:N1} GB card | RAM free {3,5:N1} GB | commit free {4,5:N1} GB | paged in {5}/s") -f `
        ((Get-Date) - $started), ($p.PrivateMemorySize64 / 1GB), ($p.WorkingSet64 / 1GB), $m.FreeRamGB, $m.FreeCommitGB, $faults, $shared, $dedicated)
    Add-Content -Path $memLog -Encoding ascii -Value ("{0:HH:mm:ss} {1:N2} {2:N2} {3} {4} {5} {6:N2} {7:N2}" -f (Get-Date).ToUniversalTime(),
        ($p.PrivateMemorySize64 / 1GB), ($p.WorkingSet64 / 1GB), $m.FreeRamGB, $m.FreeCommitGB, $faults, $shared, $dedicated).Replace(',', '.')
    if ($Seconds -gt 0 -and ((Get-Date) - $started).TotalSeconds -ge $Seconds) {
        Write-Host (Msg "Messzeit von $Seconds s um: beende das Spiel." "$Seconds s are up: ending the game.")
        Stop-Process -Id $p.Id -Force -ErrorAction SilentlyContinue
    }
}
$p.WaitForExit()
$code = $p.ExitCode
if ($profiling -and (Test-Path "$log.profile.txt") -and (Get-Item "$log.profile.txt").Length -gt 0) {
    Remove-Item $profileMarker -Force -ErrorAction SilentlyContinue
}
if ($diagOnce -and ((Get-Date) - $started).TotalMinutes -gt 5) {
    Remove-Item $diagMarker -Force -ErrorAction SilentlyContinue
}

Write-Host ''
Write-Host ((Msg "Beendet nach {0:hh\:mm\:ss}, Exit-Code {1}" "Ended after {0:hh\:mm\:ss}, exit code {1}") -f ((Get-Date) - $started), $code)
# Abgestuerzt? VIctory schreibt jeden Absturz mit der Prozessnummer in <data_dir>\<Titel>\crashes.log.
$dataDir = & $value 'data_dir'
$crash = if ($dataDir -and (Test-Path $dataDir)) {
    Get-ChildItem $dataDir -Directory | ForEach-Object { Join-Path $_.FullName 'crashes.log' } | Where-Object { Test-Path $_ } |
        ForEach-Object { Select-String -Path $_ -Pattern "^unix time \d+, process $($p.Id)$" -Context 0, 1 } | Select-Object -Last 1
}
if ($crash) {
    $why = ($crash.Context.PostContext | Select-Object -First 1)
    Write-Host ''
    Write-Host ((Msg 'Abgestuerzt: ' 'Crashed: ') + $why) -ForegroundColor Yellow
    # Der seltene Absturz im Code des Spiels selbst (27.11. 12:34 ohne alle neuen Schalter, 20:53
    # und 21:34 mit ihnen): kein Schalter ist schuld, keiner wird weggelassen.
    $known = $why -match 'victory-image-[0-9a-f]+\.dll\+0x4e9b54a'
    $note = {
        param($marker, $switch)
        Set-Content -Path $marker -Encoding utf8 -Value @(
            "Abgestuerzt am $(Get-Date -Format 'dd.MM.yyyy HH:mm') nach $([int]((Get-Date) - $started).TotalMinutes) min, mit $switch.",
            "Log: $log",
            "Grund: $why",
            "Solange diese Datei da ist, laesst play-tuned.ps1 $switch weg (alles andere bleibt)."
        )
        Write-Host (Msg "  Die naechsten Starts lassen $switch weg (bis $(Split-Path $marker -Leaf) geloescht ist)." "  The next starts leave $switch out (until $(Split-Path $marker -Leaf) is deleted).") -ForegroundColor Yellow
    }
    if ($known) {
        Write-Host (Msg '  Bekannter seltener Absturz im Spiel selbst (title+0x4e9b54a): nichts wird abgeschaltet.' '  The known rare crash in the game itself (title+0x4e9b54a): nothing is turned off.') -ForegroundColor Yellow
    } elseif ($softViews -and $Build -eq 'release') {
        & $note $softMarker 'VICTORY_SOFT_VIEWS'
    } elseif ($portBuffers -and $Build -eq 'release') {
        & $note $portBuffersMarker 'VICTORY_PORT_BUFFERS'
    } elseif ($inplace -and $Build -eq 'release') {
        Set-Content -Path $inplaceMarker -Encoding utf8 -Value @(
            "Abgestuerzt am $(Get-Date -Format 'dd.MM.yyyy HH:mm') nach $([int]((Get-Date) - $started).TotalMinutes) min, mit VICTORY_INPLACE=1.",
            "Log: $log",
            "Grund: $why",
            'Solange diese Datei da ist, laesst play-tuned.ps1 VICTORY_INPLACE weg (alles andere bleibt).'
        )
        Write-Host (Msg '  Die naechsten Starts lassen nur VICTORY_INPLACE weg (bis ohne-inplace.txt geloescht ist).' '  The next starts leave VICTORY_INPLACE out (until ohne-inplace.txt is deleted).') -ForegroundColor Yellow
    } elseif ($bufferNoWait -and $Build -eq 'release') {
        Set-Content -Path $bufferMarker -Encoding utf8 -Value @(
            "Abgestuerzt am $(Get-Date -Format 'dd.MM.yyyy HH:mm') nach $([int]((Get-Date) - $started).TotalMinutes) min, mit VICTORY_BUFFER_NO_WAIT=1.",
            "Log: $log",
            "Grund: $why",
            'Solange diese Datei da ist, laesst play-tuned.ps1 VICTORY_BUFFER_NO_WAIT weg (alles andere bleibt).'
        )
        Write-Host (Msg '  Die naechsten Starts lassen nur VICTORY_BUFFER_NO_WAIT weg (bis ohne-pufferwarten.txt geloescht ist).' '  The next starts leave VICTORY_BUFFER_NO_WAIT out (until ohne-pufferwarten.txt is deleted).') -ForegroundColor Yellow
    } elseif ($neu -and $Build -eq 'release' -and (Test-Path $measured)) {
        Set-Content -Path $crashMarker -Encoding utf8 -Value @(
            "Abgestuerzt am $(Get-Date -Format 'dd.MM.yyyy HH:mm') nach $([int]((Get-Date) - $started).TotalMinutes) min, mit den Aenderungen vom 27.11.",
            "Log: $log",
            "Grund: $why",
            'Solange diese Datei da ist, nimmt play-tuned.ps1 den gemessenen Stand (victory-gemessen.exe).'
        )
        Write-Host (Msg '  Die naechsten Starts nehmen den gemessenen Stand vom 26.11. (bis neu-abgestuerzt.txt geloescht ist).' '  The next starts take the measured build (until neu-abgestuerzt.txt is deleted).') -ForegroundColor Yellow
    }
}
if (Test-Path $log) {
    $errors = Select-String -Path $log -Pattern ' ERROR ' -SimpleMatch | Select-Object -Last 5
    if ($errors) { Write-Host (Msg 'Letzte Fehler im Log:' 'Last errors in the log:'); $errors | ForEach-Object { Write-Host ('  ' + $_.Line.Substring(0, [math]::Min(300, $_.Line.Length))) } }
    if ($code -ne 0) { Write-Host (Msg 'Ende des Logs:' 'End of the log:'); Get-Content $log -Tail 15 | ForEach-Object { Write-Host ('  ' + $_) } }
}

if (-not $NoWarm) {
    Write-Host ''
    Write-Host (Msg 'Bereite die benutzten Pipelines fuer den naechsten Start vor (victory warm --used, Strg+C bricht ab) ...' 'Making the pipelines used for the next start (victory warm --used, Ctrl+C stops it) ...')
    Push-Location $root
    try { & $victory warm --used } finally { Pop-Location }
}

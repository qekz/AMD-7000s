# Wertet eine Datei von VICTORY_PROFILE=<von>,<bis>,<ms>,<datei> aus: welche Funktionen die
# Threads mit dem Namen -Threads (Anfang des Namens; leer: alle) belegen, selbst (oberster
# Rahmen) und mit allem, was sie aufrufen. Die Namen kommen aus target\<Build>\victory.pdb.
#   scripts\profile-report.ps1 <log folder>\run-....log.profile.txt -Threads victory-list
param(
    [Parameter(Mandatory)][string]$Path,
    [string]$Threads = '',
    [ValidateSet('release', 'diag')][string]$Build = 'release',
    [int]$Top = 30,
    [switch]$Waits,      # auch Stichproben zaehlen, in denen der Thread wartet (oberster Rahmen in ntdll)
    [string]$Focus = '', # Name (Anfang) einer Funktion: zusaetzlich, was sie direkt aufruft und wer sie aufruft
    [string]$ExePath = ""  # die victory.exe, die das Profil aufgezeichnet hat (sonst target<Build>ictory.exe)
)
$exe = (Resolve-Path (Join-Path $PSScriptRoot "..\target\$Build\victory.exe")).Path
Add-Type -Namespace Victory -Name Sym -MemberDefinition @'
[DllImport("dbghelp.dll", CharSet = CharSet.Unicode, SetLastError = true)]
public static extern bool SymInitializeW(IntPtr h, string path, bool invade);
[DllImport("dbghelp.dll")]
public static extern uint SymSetOptions(uint o);
[DllImport("dbghelp.dll", CharSet = CharSet.Unicode, SetLastError = true)]
public static extern ulong SymLoadModuleExW(IntPtr h, IntPtr file, string image, string module, ulong baseOf, uint size, IntPtr data, uint flags);
[DllImport("dbghelp.dll", CharSet = CharSet.Unicode, SetLastError = true)]
public static extern bool SymFromAddrW(IntPtr h, ulong address, out ulong displacement, IntPtr symbol);
static IntPtr H = new IntPtr(0x5f5f);
static ulong Base = 0x140000000;
public static bool Open(string exe) {
    SymSetOptions(0x2); // SYMOPT_UNDNAME (deferred loads found no names here)
    if (!SymInitializeW(H, System.IO.Path.GetDirectoryName(exe), false)) return false;
    return SymLoadModuleExW(H, IntPtr.Zero, exe, null, Base, 0, IntPtr.Zero, 0) != 0;
}
public static string Name(ulong rva) {
    // Rust's generic names run to thousands of characters: room for 16,000.
    IntPtr buf = System.Runtime.InteropServices.Marshal.AllocHGlobal(88 + 16000 * 2);
    try {
        for (int i = 0; i < 88; i++) System.Runtime.InteropServices.Marshal.WriteByte(buf, i, 0);
        System.Runtime.InteropServices.Marshal.WriteInt32(buf, 0, 88);
        System.Runtime.InteropServices.Marshal.WriteInt32(buf, 80, 16000);
        ulong d;
        if (!SymFromAddrW(H, Base + rva, out d, buf)) return null;
        int len = System.Runtime.InteropServices.Marshal.ReadInt32(buf, 76);
        return System.Runtime.InteropServices.Marshal.PtrToStringUni(new IntPtr(buf.ToInt64() + 84), len);
    } finally { System.Runtime.InteropServices.Marshal.FreeHGlobal(buf); }
}
'@
if (-not [Victory.Sym]::Open($exe)) { Write-Host "Symbole von $exe nicht geladen."; return }

$names = @{}
function Resolve-Frame([string]$f) {
    if ($names.ContainsKey($f)) { return $names[$f] }
    $n = $f
    if ($f -match '^victory\.exe\+0x([0-9a-f]+)$') {
        $s = [Victory.Sym]::Name([Convert]::ToUInt64($matches[1], 16))
        if ($s) {
            $n = $s
            while ($n -match '<[^<>]*>') { $n = $n -replace '<[^<>]*>', '' }
            $n = $n -replace '::h[0-9a-f]{16}$', ''
        }
    } elseif ($f -match '^([^+]+)\+') { $n = $matches[1] }
    $names[$f] = $n
    $n
}

$threadNames = @{}
$self = @{}; $incl = @{}; $total = 0; $waiting = 0; $callees = @{}; $callers = @{}
foreach ($line in [System.IO.File]::ReadLines($Path)) {
    if ($line -match '^thread (\d+) \S* (\d+) (\d+) ?(.*)$') { $threadNames[$matches[1]] = $matches[4]; continue }
    if ($line -notmatch '^stack (\d+) (\d+) (\d+) (.*)$') { continue }
    $id = $matches[1]; $n = [int64]$matches[3]; $frames = $matches[4].TrimEnd(';').Split(';')
    $tn = $threadNames[$id]
    if ($Threads -and -not ($tn -and $tn.StartsWith($Threads))) { continue }
    $leaf = Resolve-Frame $frames[0]
    if (-not $Waits -and $leaf -match '^(ntdll|KERNELBASE|kernel32|win32u)\.dll$') { $waiting += $n; continue }
    $total += $n
    $self[$leaf] = $self[$leaf] + $n
    $seen = @{}
    $resolved = @($frames | ForEach-Object { Resolve-Frame $_ })
    foreach ($fn in $resolved) {
        if (-not $seen.ContainsKey($fn)) { $seen[$fn] = 1; $incl[$fn] = $incl[$fn] + $n }
    }
    if ($Focus) {
        # Innerste Stelle der Funktion im Stapel.
        for ($k = 0; $k -lt $resolved.Count; $k++) {
            if ($resolved[$k].StartsWith($Focus)) {
                $callee = if ($k -gt 0) { $resolved[$k - 1] } else { '(selbst)' }
                $callees[$callee] = $callees[$callee] + $n
                $caller = if ($k + 1 -lt $resolved.Count) { $resolved[$k + 1] } else { '(oben)' }
                $callers[$caller] = $callers[$caller] + $n
                break
            }
        }
    }
}
if ($total -eq 0) { Write-Output "Keine Stichproben fuer '$Threads' in $Path."; return }
$wait = if ($Waits) { '' } else { " (ohne $waiting wartende)" }
Write-Output "Stichproben: $total$wait, Threads: '$Threads'"
Write-Output ''
Write-Output 'Selbst (oberster Rahmen):'
$self.GetEnumerator() | Sort-Object Value -Descending | Select-Object -First $Top |
    ForEach-Object { '{0,5:N1} %  {1}' -f ($_.Value * 100.0 / $total), $_.Key }
Write-Output ''
Write-Output 'Mit allem Aufgerufenen:'
$incl.GetEnumerator() | Sort-Object Value -Descending | Select-Object -First $Top |
    ForEach-Object { '{0,5:N1} %  {1}' -f ($_.Value * 100.0 / $total), $_.Key }
if ($Focus) {
    Write-Output ''
    Write-Output "Was '$Focus' direkt aufruft (Anteil an allen Stichproben):"
    $callees.GetEnumerator() | Sort-Object Value -Descending | Select-Object -First $Top |
        ForEach-Object { '{0,5:N1} %  {1}' -f ($_.Value * 100.0 / $total), $_.Key }
    Write-Output ''
    Write-Output "Wer '$Focus' aufruft:"
    $callers.GetEnumerator() | Sort-Object Value -Descending | Select-Object -First $Top |
        ForEach-Object { '{0,5:N1} %  {1}' -f ($_.Value * 100.0 / $total), $_.Key }
}

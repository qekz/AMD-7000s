# Misst, wie die CPU-Zeit des laufenden Spiels auf seine Threads verteilt ist:
# wartet auf victory.exe, dann -Delay s, und zaehlt -Window s lang die CPU-Zeit
# jedes Threads (mit seinem Namen, wo er einen hat) und die Auslastung jedes
# logischen Prozessors.
#   scripts\cpu-sample.ps1 [-Delay 120] [-Window 20] [-Out datei.txt]
param([int]$Delay = 120, [int]$Window = 20, [string]$Out = '')
Add-Type -Namespace Victory -Name Native -MemberDefinition @'
[DllImport("kernel32.dll", SetLastError = true)]
public static extern IntPtr OpenThread(uint access, bool inherit, uint id);
[DllImport("kernel32.dll")]
public static extern bool CloseHandle(IntPtr h);
[DllImport("kernel32.dll")]
public static extern int GetThreadDescription(IntPtr h, out IntPtr desc);
[DllImport("kernel32.dll")]
public static extern IntPtr LocalFree(IntPtr p);
[DllImport("ntdll.dll")]
public static extern int NtQueryInformationThread(IntPtr h, int cls, out IntPtr info, int len, IntPtr ret);
public static long Start(uint id) {
    IntPtr h = OpenThread(0x0040, false, id); // THREAD_QUERY_INFORMATION
    if (h == IntPtr.Zero) return 0;
    try {
        IntPtr a;
        // 9: ThreadQuerySetWin32StartAddress
        return NtQueryInformationThread(h, 9, out a, IntPtr.Size, IntPtr.Zero) == 0 ? a.ToInt64() : 0;
    } finally { CloseHandle(h); }
}
public static string Name(uint id) {
    IntPtr h = OpenThread(0x0800, false, id); // THREAD_QUERY_LIMITED_INFORMATION
    if (h == IntPtr.Zero) return "";
    try {
        IntPtr p;
        if (GetThreadDescription(h, out p) < 0 || p == IntPtr.Zero) return "";
        string s = System.Runtime.InteropServices.Marshal.PtrToStringUni(p);
        LocalFree(p);
        return s;
    } finally { CloseHandle(h); }
}
'@
$p = $null
while (-not $p) { $p = Get-Process victory -ErrorAction SilentlyContinue | Sort-Object StartTime | Select-Object -Last 1; if (-not $p) { Start-Sleep 2 } }
Start-Sleep $Delay
$p.Refresh()
$before = @{}; foreach ($t in $p.Threads) { try { $before[$t.Id] = $t.TotalProcessorTime.TotalMilliseconds } catch {} }
$cpu0 = Get-CimInstance Win32_PerfRawData_PerfOS_Processor
$t0 = Get-Date
Start-Sleep $Window
$p.Refresh()
$cpu1 = Get-CimInstance Win32_PerfRawData_PerfOS_Processor
$secs = ((Get-Date) - $t0).TotalMilliseconds
# Wo ein Thread beginnt: in welchem Modul (victory.exe, ntdll, der Treiber ...) oder sonst im Spiel.
$modules = @($p.Modules | ForEach-Object { [pscustomobject]@{ Name = $_.ModuleName; Lo = $_.BaseAddress.ToInt64(); Hi = $_.BaseAddress.ToInt64() + $_.ModuleMemorySize } })
function Where-Starts([long]$at) {
    if ($at -eq 0) { return '?' }
    $m = $modules | Where-Object { $at -ge $_.Lo -and $at -lt $_.Hi } | Select-Object -First 1
    if ($m) { $m.Name } else { 'Spiel' }
}
$rows = foreach ($t in $p.Threads) {
    try { $ms = $t.TotalProcessorTime.TotalMilliseconds } catch { continue }
    $was = if ($before.ContainsKey($t.Id)) { $before[$t.Id] } else { 0 }
    $share = ($ms - $was) / $secs * 100
    if ($share -ge 1) {
        $name = [Victory.Native]::Name([uint32]$t.Id)
        $from = Where-Starts ([Victory.Native]::Start([uint32]$t.Id))
        [pscustomobject]@{ Name = $(if ($name) { $name } else { "($from) $($t.Id)" }); Kern = [math]::Round($share, 1) }
    }
}
$groups = $rows | ForEach-Object {
    $_ | Add-Member -PassThru NoteProperty Gruppe ($_.Name -replace '[-_ ]?\d+$', '')
} | Group-Object Gruppe | ForEach-Object {
    [pscustomobject]@{ Gruppe = $_.Name; Threads = $_.Count; 'Kerne zusammen' = [math]::Round((($_.Group | Measure-Object Kern -Sum).Sum) / 100, 2) }
} | Sort-Object 'Kerne zusammen' -Descending
$total = [math]::Round((($rows | Measure-Object Kern -Sum).Sum) / 100, 2)
$per = foreach ($c1 in ($cpu1 | Where-Object Name -ne '_Total')) {
    $c0 = $cpu0 | Where-Object Name -eq $c1.Name
    $idle = ($c1.PercentIdleTime - $c0.PercentIdleTime) / ($c1.Timestamp_Sys100NS - $c0.Timestamp_Sys100NS)
    [pscustomobject]@{ CPU = $c1.Name; Belegt = [math]::Round((1 - $idle) * 100) }
}
$text = @(
    "victory.exe: $total Kerne belegt im Mittel ueber $Window s (von $($per.Count) logischen Prozessoren); Gruppe '(Spiel)': Threads des Spiels selbst"
    ''
    ($per | Format-Table -AutoSize | Out-String).Trim()
    ''
    ($groups | Format-Table -AutoSize | Out-String).Trim()
    ''
    'Einzelne Threads ueber 5 %:'
    ($rows | Where-Object Kern -ge 5 | Sort-Object Kern -Descending | Format-Table -AutoSize | Out-String).Trim()
) -join "`n"
if ($Out) { $text | Set-Content -Encoding utf8 $Out }
$text

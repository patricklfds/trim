# `trim` v4.0 Research Report: Storage Longevity, SSD Endurance & Long-Term OS Hygiene

**Date:** 2026-12-15  
**Scope:** NVMe/SSD endurance, write-amplification factor (WAF) reduction, SMART health telemetry, TRIM/ReTrim & component-store maintenance, VSS/System Restore hygiene, and zero-risk long-term cleanup for Windows 10/11 (including 24H2/25H2).  
**Hard Safety Invariants:** Never delete user files, `Downloads`, Recycle Bin, browser profiles/passwords, or active DirectX/NVIDIA/AMD shader caches. Never disable Pagefile or Windows Search (`WSearch`). Every configuration tweak must be 100% reversible, idempotent, and strictly positive value.

---

## 1. Audit of Current `trim` v3.1.0 Storage Longevity & Hygiene Coverage

Before proposing v4.0 additions, we audited `src/04-Tweaks-Tier1.ps1`, `src/05-Tweaks-Tier2.ps1`, and `src/06-HealthAndAdvisory.ps1` to avoid duplicating existing functionality.

### 1.1 Already Implemented in v3.1.0 (Do Not Duplicate)

| ID | Tier | What It Already Does | Longevity / Hygiene Impact |
| :--- | :--- | :--- | :--- |
| `STB-01` | Tier 1 | Disables Fast Startup (`HiberbootEnabled=0`), keeps Hibernate intact | Eliminates multi-GB kernel-session writes to `hiberfil.sys` on every shutdown |
| `MEM-01` | Tier 1 | Repairs disabled Pagefile (`AutomaticManagedPagefile=$true`) | Protects commit limit & crash-dump stability |
| `MEM-02` | Tier 1 | Repairs `ClearPageFileAtShutdown=0` (non-MDM) | Eliminates multi-GB zero-fill pagefile writes on every shutdown |
| `MEM-04` | Tier 1 | Repairs `MMAgent PageCombining` off (`>=16 GB` bare-metal) | Prevents CPU/memory thrashing |
| `STR-01` | Tier 1 | Ensures NTFS & ReFS TRIM enabled (`DisableDeleteNotify=0`) | Mandatory for SSD garbage collection & low WAF |
| `STR-02` | Tier 1 | Disables NTFS Last-Access Timestamp writes (`disablelastaccess=1`) | Eliminates constant NTFS metadata writes on file reads |
| `STR-03` | Tier 1 | Disables 8.3 short names on non-system volumes (`disable8dot3=3`) | Reduces MFT/directory metadata write overhead |
| `STR-04` | Tier 1 | Disables Delivery Optimization P2P uploads (`DODownloadMode=0`) | Prevents background SSD read/write churn serving WU chunks to LAN/WAN peers |
| `STR-05` | Tier 1 | Repairs disabled disk write caching (`UserWriteCacheSetting=1`) | Preserves write coalescing & lowers random-write WAF (keeps buffer flush intact) |
| `STR-06` | Tier 1 | Excludes discovered game libraries from Windows Search (`WSearch`) | Prevents Search Indexer from churning hundreds of GB of game assets |
| `STR-07` | Tier 1 | Repairs disabled `ScheduledDefrag` task & `defragsvc` (`Manual`) on SSDs | Ensures periodic ReTrim remains active so SSDs do not degrade over months |
| `MNT-01` | Tier 1 | Cleans `>24h` files in `%TEMP%` & `%SystemRoot%\Temp` + `>24h` WER queues | Reclaims basic temporary files and crash-report upload queues |
| `MNT-02` | Tier 1 | Disables Automatic Maintenance sleep wakeups (`WakeUp=0`) | Prevents unsolicited midnight wakeups |
| `EDG-01` / `EDG-02` | Tier 1 | Disables Edge Startup Boost, Background Mode, & Local GenAI model downloads | Prevents Edge from writing multi-GB local AI weights & background cache churn |
| `HW-08` / `HW-08B` | Tier 2A | Primary & Secondary NVMe Idle Timeout = 5000 ms (AC, Desktop non-S0ix) | Eliminates NVMe APST micro-stutter without disabling power states |
| `HW-10` | Tier 2A | Disables mechanical HDD spin-down on AC (Desktop non-S0ix with HDD) | Reduces HDD load/unload cycle wear |
| `HW-15` | Tier 2A | Removes Explorer startup serialization delay on SSD system drives | Improves SSD boot responsiveness |
| `HW-16` | Tier 2A | Disables `SysMain` on HDD system drives only (kept ON for SSD/NVMe) | Protects HDDs from 100% disk thrashing while keeping SSD prefetch intact |
| `OPT-06` | Tier 2B | Disables Memory Compression (`>=32 GB` Desktop) | Opt-in latency trade-off |
| `OPT-07` | Tier 2B | Disables Hibernation (`powercfg /h off`, Desktop non-S0ix) | Reclaims 6–25+ GB `hiberfil.sys` & removes all hibernation writes |
| `OPT-12` | Tier 2B | Sets Small Crash Dump (256 KB, `CrashDumpEnabled=3`) | Prevents multi-GB `MEMORY.DMP` writes on BSOD |
| `OPT-16` | Tier 2B | Chrome & Brave `BackgroundModeEnabled=0` + `MetricsReportingEnabled=0` | Stops background browser cache/telemetry writes after close |
| `OPT-30` | Tier 2B | Temp-Only Storage Sense (`01=1`, `04=1`, `2048=7`; never touches `08`/`32`) | Weekly automated temp-file cleanup without touching Recycle Bin/Downloads |
| `ADV-08` | Advisory | Checks `C:` free space `<15%` only | Partial: misses secondary SSDs and has **no** SMART/wear/temp/error checks |
| `ADV-17` | Advisory | Warns if write-cache buffer flushing is disabled (`CacheIsPowerProtected=1`) | Prevents silent NTFS corruption on power loss |
| `ADV-21` | Advisory | Checks `C:` volume dirty bit (`Win32_Volume.DirtyBitSet`) | Catches pending `chkdsk` corruption |

### 1.2 Concrete Gaps for `trim` v4.0

1. **Zero NVMe/SSD SMART & Endurance Monitoring:** `ADV-08` only checks `C:` free space. It does not inspect `Get-StorageReliabilityCounter` (`Wear`, `Temperature`, `ReadErrorsUncorrected`, `WriteErrorsUncorrected`, `PowerOnHours`), `HealthStatus`, or `<15%` free space on secondary SSD/NVMe game drives.
2. **Incomplete Safe Bloat Cleanup (`MNT-01`):** Does not reclaim Delivery Optimization cache (`Delete-DeliveryOptimizationCache -Force`), stale crash dumps (`>30 days` in `%LocalAppData%\CrashDumps`, `%SystemRoot%\Minidump`, `%SystemRoot%\MEMORY.DMP`), or orphaned `>24h` subdirectories inside `%TEMP%`.
3. **No Component-Store (`WinSxS`) Maintenance Repair:** Just as `STR-07` repairs `ScheduledDefrag` for SSD TRIM, `trim` does not verify/repair `\Microsoft\Windows\Servicing\StartComponentCleanup` if disabled by third-party "debloaters"—a primary cause of 20–40 GB `WinSxS` bloat over 12–24 months.
4. **No System Restore / VSS Shadow Storage Hygiene:** If `VSS`/`swprv` is disabled or `Win32_ShadowStorage` on `C:` is misconfigured (`0%` or `<1 GB` while System Protection is active), `Checkpoint-Computer` silently fails—including `trim`'s own Pre-Flight Restore Point.
5. **ReadyBoot ETW AutoLogger Churn on SSDs:** On NVMe/SATA SSD boot drives, `ReadyBoot` (`C:\Windows\Prefetch\ReadyBoot\ReadyBoot.etl`) provides zero boot speedup (it was designed for HDD head-seek optimization) while performing continuous small-block 4 KB circular writes every boot (high WAF) and logging Event ID 3 warnings.
6. **No NVMe DirectStorage / BypassIO Blocker Advisory:** On Windows 11 NVMe systems, legacy minifilter drivers (antivirus, backup agents, Sysmon) frequently veto BypassIO (`Status 506`), silently crippling DirectStorage I/O efficiency.
7. **Desktop `hiberfil.sys` Waste Visibility:** Since `STB-01` disables Fast Startup (`HiberbootEnabled=0`), desktops with Hibernate still enabled hold a 6–25+ GB `hiberfil.sys` file that many users never intentionally use. (Note: `powercfg /h /type reduced` is **harmful/useless** here—see Section 6.)

---

## 2. Recommended Tier 1 (Universal Auto-Apply) Tweaks

All Tier 1 tweaks below are universal, strictly positive value, safe on laptops and desktops, and follow `trim`'s `Detect / Apply / Verify / Revert` contract.

### 2.1 `STR-08` — Repair Disabled WinSxS Automatic Cleanup Task (`StartComponentCleanup`)
* **Why:** Third-party "debloaters" frequently disable `\Microsoft\Windows\Servicing\StartComponentCleanup`, causing `C:\Windows\WinSxS` to grow unbounded by 10–30+ GB over months of Patch Tuesday updates. Repair-only: touches nothing if already enabled. Never runs `/ResetBase` (preserves update rollback).
* **Category:** `Memory & Storage` | **Criticality:** `StorageCritical` | **Reversible:** Yes (100%)
* **Predicate:** `$null` (Universal)
* **Detect:**
  ```powershell
  $task = if ($Env.PSObject.Properties['Cache'] -and $Env.Cache) {
      $Env.Cache.Tasks['\Microsoft\Windows\Servicing\StartComponentCleanup']
  } else {
      Get-ScheduledTask -TaskPath '\Microsoft\Windows\Servicing\' -TaskName 'StartComponentCleanup' -ErrorAction SilentlyContinue
  }
  $bad = ($null -ne $task -and $task.State -eq 'Disabled')
  return @{ AlreadyOptimal = (-not $bad); Before = @{ WasDisabled = $bad }; Reason = if ($bad) { 'Re-enable StartComponentCleanup task to prevent WinSxS bloat' } else { 'StartComponentCleanup already enabled' } }
  ```
* **Apply:**
  ```powershell
  if ($Before.WasDisabled) {
      Enable-ScheduledTask -TaskPath '\Microsoft\Windows\Servicing\' -TaskName 'StartComponentCleanup' -ErrorAction Stop | Out-Null
  }
  ```
* **Verify:**
  ```powershell
  $task = Get-ScheduledTask -TaskPath '\Microsoft\Windows\Servicing\' -TaskName 'StartComponentCleanup' -ErrorAction SilentlyContinue
  return (-not $task -or $task.State -ne 'Disabled')
  ```
* **Revert:**
  ```powershell
  if ($Before -and $Before.WasDisabled) {
      Disable-ScheduledTask -TaskPath '\Microsoft\Windows\Servicing\' -TaskName 'StartComponentCleanup' -ErrorAction SilentlyContinue | Out-Null
  }
  ```

### 2.2 `STR-09` — Repair Disabled VSS / Software Shadow Copy Services (Restores `Checkpoint-Computer`)
* **Why:** If `VSS` (Volume Shadow Copy) or `swprv` (Microsoft Software Shadow Copy Provider) has been set to `Disabled`, `Checkpoint-Computer` and Windows System Restore silently fail (breaking rollback safety). Both services are `Manual` (demand-start, zero idle RAM/CPU/disk overhead) by Windows default. Repair-only: only changes `Disabled -> Manual`.
* **Category:** `Memory & Storage` | **Criticality:** `StorageCritical` | **Reversible:** Yes (100%)
* **Predicate:** `$null` (Universal)
* **Detect:**
  ```powershell
  $toFix = @()
  foreach ($sn in @('VSS','swprv')) {
      $svc = if ($Env.PSObject.Properties['Cache'] -and $Env.Cache) { $Env.Cache.Services[$sn] } else { Get-Service -Name $sn -ErrorAction SilentlyContinue }
      if ($svc -and $svc.StartType -eq 'Disabled') { $toFix += $sn }
  }
  return @{ AlreadyOptimal = ($toFix.Count -eq 0); Before = $toFix; Reason = if ($toFix.Count -gt 0) { "Repair Disabled VSS service(s) to Manual: $($toFix -join ', ')" } else { 'VSS services healthy' } }
  ```
* **Apply:**
  ```powershell
  foreach ($sn in $Before) { Set-Service -Name $sn -StartupType Manual -ErrorAction Stop }
  ```
* **Verify:**
  ```powershell
  foreach ($sn in @('VSS','swprv')) {
      $svc = Get-Service -Name $sn -ErrorAction SilentlyContinue
      if ($svc -and $svc.StartType -eq 'Disabled') { return $false }
  }
  return $true
  ```
* **Revert:**
  ```powershell
  foreach ($sn in $Before) { Set-Service -Name $sn -StartupType Disabled -ErrorAction SilentlyContinue }
  ```

### 2.3 `MNT-03` — Safe Delivery Optimization Cache & Stale Crash Dump (>30d) Cleanup
* **Why:** Extends `MNT-01` without touching any user data, Recycle Bin, Downloads, browser profiles, or DirectX/GPU shader caches:
  1. **Delivery Optimization Cache:** Uses Microsoft's native `Delete-DeliveryOptimizationCache -Force` (explicitly omits `-IncludePinnedFiles` so active/pinned Store or WU assets stay intact). Reclaims 0.5–10+ GB of stale update/Store chunks safely.
  2. **Stale Crash Dumps (>30 days old):** Removes `*.dmp` older than 30 days in `%LocalAppData%\CrashDumps`, `%SystemRoot%\Minidump`, and `%SystemRoot%\MEMORY.DMP` (only if `LastWriteTime -lt (Get-Date).AddDays(-30)`). Preserves recent dumps for active BSOD/crash debugging while reclaiming multi-GB forgotten `MEMORY.DMP` files.
* **Category:** `Maintenance` | **Criticality:** `Standard` | **Reversible:** N/A (`Revert = $null`, ephemeral cache/expired dumps only—same pattern as `MNT-01`)
* **Predicate:** `$null` (Universal; requires Admin for DO cache & `%SystemRoot%` dumps)
* **Detect:**
  ```powershell
  $cutoff = (Get-Date).AddDays(-30)
  $doBytes = 0L
  $doCmd = Get-Command 'Get-DeliveryOptimizationStatus' -ErrorAction SilentlyContinue
  $doCacheDir = "$env:SystemRoot\ServiceProfiles\NetworkService\AppData\Local\Microsoft\Windows\DeliveryOptimization\Cache"
  if (Test-Path $doCacheDir) {
      $doBytes = [long]((Get-ChildItem -Path $doCacheDir -Recurse -File -ErrorAction SilentlyContinue | Measure-Object -Property Length -Sum).Sum)
  }
  $staleDumps = @()
  $userCrash = if ($env:LOCALAPPDATA) { Join-Path $env:LOCALAPPDATA 'CrashDumps' } else { $null }
  foreach ($dir in @($userCrash, "$env:SystemRoot\Minidump")) {
      if ($dir -and (Test-Path $dir)) {
          $staleDumps += @(Get-ChildItem -Path $dir -Filter '*.dmp' -File -ErrorAction SilentlyContinue | Where-Object { $_.LastWriteTime -lt $cutoff } | Select-Object -ExpandProperty FullName)
      }
  }
  $memDmp = "$env:SystemRoot\MEMORY.DMP"
  if (Test-Path $memDmp) {
      $fi = Get-Item -Path $memDmp -ErrorAction SilentlyContinue
      if ($fi -and $fi.LastWriteTime -lt $cutoff) { $staleDumps += $fi.FullName }
  }
  $hasDo = ($doBytes -ge 50MB -and (Get-Command 'Delete-DeliveryOptimizationCache' -ErrorAction SilentlyContinue))
  $need = ($hasDo -or $staleDumps.Count -gt 0)
  $doMb = [math]::Round($doBytes / 1MB, 0)
  return @{
      AlreadyOptimal = (-not $need)
      Before         = @{ CleanDo = $hasDo; StaleDumps = $staleDumps }
      Reason         = if ($need) { "Clean DO cache (${doMb} MB) and $($staleDumps.Count) crash dump(s) >30d" } else { 'DO cache & crash dumps clean' }
  }
  ```
* **Apply:**
  ```powershell
  if ($Before.CleanDo) {
      Delete-DeliveryOptimizationCache -Force -ErrorAction SilentlyContinue | Out-Null
  }
  foreach ($f in $Before.StaleDumps) {
      Remove-Item -LiteralPath $f -Force -ErrorAction SilentlyContinue
  }
  ```
* **Verify:** `return $true` (matches `MNT-01` non-blocking cleanup semantics; locked files skipped safely).
* **Revert:** `$null` (ephemeral cache / expired crash dumps).

---

## 3. Recommended Tier 2A (Hardware-Gated Auto-Apply) Tweaks

### 3.1 `HW-18` — Disable ReadyBoot ETW AutoLogger on SSD/NVMe System Drives
* **Why:** Windows `ReadyBoot` (`C:\Windows\Prefetch\ReadyBoot\ReadyBoot.etl`) is an HDD-era boot-trace prefetcher that streams small, scattered 4 KB ETW blocks into a 20 MB circular file on every boot. On NVMe/SATA SSDs it provides **zero** measurable boot-time benefit while increasing SSD write amplification (small random overwrites) and generating recurring Event ID 3 (`Session "ReadyBoot" stopped due to maximum file size`) noise. Gated strictly to `$Env.SysDiskIsSsd` (untouched on HDD boot drives where ReadyBoot still helps).
* **Category:** `Hardware Auto` | **Criticality:** `Standard` | **Reversible:** Yes (100%)
* **Predicate:**
  ```powershell
  param($Env)
  if ($Env.SysDiskIsSsd) { @{ Eligible = $true; Reason = 'OK' } }
  else { @{ Eligible = $false; Reason = 'SSD/NVMe system drive only (preserved on HDD)' } }
  ```
* **Registry Spec (`New-WinOptRegTweak`):**
  * **Path:** `HKLM:\SYSTEM\CurrentControlSet\Control\WMI\Autologger\ReadyBoot`
  * **Name:** `Start` | **Type:** `DWord` | **Value:** `0`
* **Verify:** `Test-WinOptRegEqual` confirms `Start -eq 0`.
* **Revert:** `Restore-WinOptRegSnapshot` restores prior `Start` value (`1`).

---

## 4. Recommended Tier 2B (Opt-In) Tweaks

### 4.1 `OPT-32` — Safe Windows Update Download Cache Cleanup (Idle-Guarded)
* **Why:** `C:\Windows\SoftwareDistribution\Download` accumulates gigabytes of superseded update payloads over time. However, wiping it while `wuauserv` is actively downloading/staging an update or when a reboot is pending forces Windows Update to re-download gigabytes (increasing SSD writes!). Making this an **idle-guarded Tier 2B opt-in** protects active updates while giving users a clean one-flag reclamation option.
* **Safety Guards (Detect):**
  1. `wuauserv` service must be `Stopped` (not actively downloading/installing).
  2. No pending reboot (`HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootPending` and `WindowsUpdate\Auto Update\RebootRequired` must NOT exist).
  3. Only cleans items older than 7 days inside `C:\Windows\SoftwareDistribution\Download` (never deletes the parent `SoftwareDistribution` folder or `DataStore` history database).
* **Category:** `Opt-In` | **Criticality:** `StorageCritical` | **Reversible:** N/A (`Revert = $null`, ephemeral WU download cache)
* **Detect:**
  ```powershell
  $wu = Get-Service -Name 'wuauserv' -ErrorAction SilentlyContinue
  if ($wu -and $wu.Status -eq 'Running') {
      return @{ AlreadyOptimal = $false; SkipStatus = 'SKIPPED_GUARD'; SkipReason = 'Windows Update service (wuauserv) is currently active'; Before = $null }
  }
  $pendingReboot = (Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootPending') -or
                   (Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired')
  if ($pendingReboot) {
      return @{ AlreadyOptimal = $false; SkipStatus = 'SKIPPED_GUARD'; SkipReason = 'Pending Windows Update reboot detected (preserved staged payload)'; Before = $null }
  }
  $dlPath = "$env:SystemRoot\SoftwareDistribution\Download"
  if (-not (Test-Path $dlPath)) { return @{ AlreadyOptimal = $true; Before = @(); Reason = 'Folder absent' } }
  $cutoff = (Get-Date).AddDays(-7)
  $items = @(Get-ChildItem -Path $dlPath -ErrorAction SilentlyContinue | Where-Object { $_.LastWriteTime -lt $cutoff } | Select-Object -ExpandProperty FullName)
  return @{ AlreadyOptimal = ($items.Count -eq 0); Before = $items; Reason = if ($items.Count -gt 0) { "Clean $($items.Count) stale (>7d) WU download item(s)" } else { 'WU Download cache clean' } }
  ```
* **Apply:**
  ```powershell
  $bits = Get-Service -Name 'BITS' -ErrorAction SilentlyContinue
  $bitsWasRunning = ($bits -and $bits.Status -eq 'Running')
  if ($bitsWasRunning) { Stop-Service -Name 'BITS' -Force -ErrorAction SilentlyContinue }
  foreach ($p in $Before) { Remove-Item -LiteralPath $p -Recurse -Force -ErrorAction SilentlyContinue }
  if ($bitsWasRunning) { Start-Service -Name 'BITS' -ErrorAction SilentlyContinue }
  ```
* **Verify:** `return $true`

### 4.2 Refinement to Existing `OPT-30` (Temp-Only Storage Sense)
* **Evaluation:** `trim` v3.1.0 already ships `OPT-30` in Tier 2B (`01=1`, `04=1`, `2048=7`). We evaluated promoting `OPT-30` to Tier 1, and **recommend keeping it in Tier 2B** (with an optional MDM/policy guard: skip if `HKLM:\SOFTWARE\Policies\Microsoft\Windows\StorageSense\AllowStorageSenseGlobal` is `0`).
* **Reasoning:** Even though `01=1, 04=1, 2048=7` never touches Recycle Bin (`08`) or Downloads (`32`), some users intentionally keep Storage Sense disabled in Settings. Keeping it opt-in respects user agency while offering 1-click automated long-term temp hygiene.

### 4.3 Refinement to Existing `OPT-07` (Hibernation on Desktops)
* **Evaluation:** Keep `OPT-07` (`powercfg /h off`, gated to `$desktopNonS0ix`) in **Tier 2B**—do **not** auto-apply in Tier 2A (desktop users on UPS units or multi-window workflows may deliberately use Hibernate), and **do not** use `powercfg /h /type reduced` (see Section 6). Instead, pair `OPT-07` with read-only Advisory `ADV-25` so desktop users see exactly how many GB `hiberfil.sys` is consuming.

---

## 5. New Zero-Write Storage Health & SSD Endurance Advisories

All advisories below belong in `src/06-HealthAndAdvisory.ps1` (`Get-WinOptAdvisories`), perform **zero disk or registry writes**, execute in `<250 ms`, and fail gracefully on VMs, RAID/VMD controllers, or non-admin dry runs.

### 5.1 `ADV-22` — NVMe/SSD SMART Wear, Thermal & Media Error Monitor + Multi-Drive Free Space
* **Admin / AMSI / Environment Verification:**
  * `Get-PhysicalDisk | Get-StorageReliabilityCounter` uses native Microsoft Storage Management CIM classes (`MSFT_PhysicalDisk` / `MSFT_StorageReliabilityCounter`)—zero third-party binaries, zero P/Invoke, zero AMSI friction.
  * **Requires Administrator privileges** (non-elevated sessions receive Access Denied / empty objects), so gate with `if (Test-WinOptIsAdmin)`.
  * **Property accuracy:** `MSFT_StorageReliabilityCounter` exposes `Wear` (`UInt8`, 0–100+%), `Temperature` (`UInt8`, °C), `TemperatureMax` (`UInt8`), `ReadErrorsUncorrected` (`UInt64`), `WriteErrorsUncorrected` (`UInt64`), and `PowerOnHours` (`UInt16`/`UInt32`). *(Note: there is **no** property named `MediaErrors` on `MSFT_StorageReliabilityCounter`; use `ReadErrorsUncorrected` and `WriteErrorsUncorrected`.)*
  * **RAID / Intel VMD / VM safety:** Hardware RAID, Intel VMD, and Hyper-V/VMware VHDX disks may return `$null` or throw on `Get-StorageReliabilityCounter`. Wrap per-disk queries in `try/catch` and treat `$null` counters silently (never emit false alarms).
* **Checks & Thresholds:**
  1. `HealthStatus -ne 'Healthy'` (and `HealthStatus -ne 'Unknown'`) → `WARN`: Immediate backup advised.
  2. `ReadErrorsUncorrected -gt 0 -or WriteErrorsUncorrected -gt 0` → `WARN`: Uncorrected media errors detected—back up immediately.
  3. `Wear -ge 90` → `WARN` (approaching/exceeded rated TBW); `Wear -ge 80` → `INFO` (high SSD wear).
  4. `Temperature -ge 70` → `WARN`: NVMe/SSD running hot (`>=70°C`, thermal throttling & accelerated NAND retention loss).
  5. **All Fixed SSD/NVMe Volumes `<15%` Free Space** (extends `ADV-08` beyond `C:`): Iterates all fixed NTFS/ReFS volumes backed by SSDs (`MediaType -eq 'SSD'`) and flags any drive with `<15%` free space (prevents SLC cache collapse & high WAF on secondary game SSDs).
* **Implementation Pattern:**
  ```powershell
  if (Test-WinOptIsAdmin) {
      try {
          $disks = @(Get-PhysicalDisk -ErrorAction Stop | Where-Object { $_.BusType -notin @('File Backed Virtual','Spaces') })
          foreach ($d in $disks) {
              if ($d.HealthStatus -and $d.HealthStatus -notin @('Healthy','Unknown')) {
                  $adv.Add([PSCustomObject]@{ Id = 'ADV-22'; Severity = 'WARN'; Message = "Disk '$($d.FriendlyName)' reports HealthStatus=$($d.HealthStatus). Back up data immediately." })
              }
              try {
                  $c = $d | Get-StorageReliabilityCounter -ErrorAction Stop
                  if ($null -eq $c) { continue }
                  $uncorr = ([uint64]$c.ReadErrorsUncorrected) + ([uint64]$c.WriteErrorsUncorrected)
                  if ($uncorr -gt 0) {
                      $adv.Add([PSCustomObject]@{ Id = 'ADV-22'; Severity = 'WARN'; Message = "Disk '$($d.FriendlyName)' has $uncorr uncorrected read/write media error(s). Back up and plan replacement." })
                  }
                  if ($null -ne $c.Wear -and [int]$c.Wear -ge 80) {
                      $sev = if ([int]$c.Wear -ge 90) { 'WARN' } else { 'INFO' }
                      $adv.Add([PSCustomObject]@{ Id = 'ADV-22'; Severity = $sev; Message = "SSD '$($d.FriendlyName)' wear level is $($c.Wear)% of rated endurance ($($c.PowerOnHours) power-on hrs)." })
                  }
                  if ($null -ne $c.Temperature -and [int]$c.Temperature -ge 70) {
                      $adv.Add([PSCustomObject]@{ Id = 'ADV-22'; Severity = 'WARN'; Message = "Disk '$($d.FriendlyName)' temperature is $($c.Temperature) C (>=70 C risks NVMe thermal throttling & NAND wear). Check heatsink/airflow." })
                  }
              } catch {}
          }
      } catch {}
  }
  ```

### 5.2 `ADV-23` — Windows 11 NVMe DirectStorage / BypassIO Blocker Audit
* **Why:** On Windows 11 with NVMe drives, `fsutil bypassio state C:` runs in `<50 ms` and reveals if a legacy file-system minifilter (`Status 506`, e.g., third-party AV, Sysmon, Acronis) or outdated NVMe/RAID driver is blocking BypassIO / DirectStorage.
* **Gate:** `$Env.IsWin11 -and $Env.NvmeCount -ge 1 -and (Test-WinOptIsAdmin)`
* **Logic:** Parses `fsutil.exe bypassio state $env:SystemDrive`. If output reports `not currently supported` AND a `Driver:` line (excluding `fvevol.sys` BitLocker, which is an intentional user security choice, or flagging it distinctly as `INFO`), emits `ADV-23` naming the exact blocking driver.

### 5.3 `ADV-24` — System Restore VSS Shadow Storage Cap Audit
* **Why:** If System Restore is configured with a `0%` / tiny shadow-storage cap (`MaxSpace < 2 GB`) on `C:`, `Checkpoint-Computer` silently fails or immediately purges restore points.
* **Logic:** Queries `Get-CimInstance Win32_ShadowStorage -ErrorAction SilentlyContinue` (zero-write, `<50 ms`) and checks `MaxSpace` for the `C:` volume GUID. If a shadow storage association exists on `C:` with `MaxSpace -gt 0 -and MaxSpace -lt 2GB`, emits `ADV-24` (`INFO`) advising `vssadmin resize shadowstorage /for=C: /on=C: /maxsize=5%` (or adjusting System Protection slider to 5–10%).

### 5.4 `ADV-25` — Fast WinSxS / `Windows.old` & Desktop `hiberfil.sys` Bloat Heuristic (Zero-DISM)
* **Why:** Running `DISM /Online /Cleanup-Image /AnalyzeComponentStore` takes 15–60+ seconds and is too slow for `trim`'s advisory pass. Instead, use instant (`<20 ms`) filesystem & task heuristics:
  1. **`C:\Windows.old` present:** If `Test-Path "$env:SystemDrive\Windows.old"` is true and its creation time is `>10 days` old, emit `INFO` noting 15–30 GB can be safely reclaimed via Settings → Storage → Cleanup Recommendations (Previous Windows installations).
  2. **Stale `StartComponentCleanup`:** Query `Get-ScheduledTaskInfo -TaskPath '\Microsoft\Windows\Servicing\' -TaskName 'StartComponentCleanup'`. If `LastRunTime` is older than 60 days (and valid year `>2000`), emit `INFO` suggesting `DISM /Online /Cleanup-Image /StartComponentCleanup`.
  3. **Desktop `hiberfil.sys` footprint:** If `$Env.IsDesktopNonS0ix` and `HiberbootEnabled -eq 0` and `C:\hiberfil.sys` exists with size `>= 4 GB`, emit `INFO` reporting exact GB consumed and recommending `-OptIn OPT-07` if the user never uses Hibernate.

---

## 6. Rejected Storage Tweaks (Myths or Harmful to SSDs / Games)

| Rejected Tweak | Why It Is Rejected in `trim` v4.0 |
| :--- | :--- |
| **`powercfg /h /type reduced`** | **Counterproductive with `STB-01`.** Microsoft's `/type reduced` *disables* full Hibernation while retaining a 20–40% RAM `hiberfil.sys` solely for Fast Startup. Because `trim` Tier 1 (`STB-01`) disables Fast Startup (`HiberbootEnabled=0`), `/type reduced` removes Hibernate capability while *still* wasting 3–12+ GB of SSD space. Use `OPT-07` (`powercfg /h off`) instead if Hibernate is not needed. |
| **Wiping DirectX / NVIDIA / AMD Shader Caches** (`DXCache`, `GLCache`, `D3DSCache`) | **Directly harms games & SSDs.** Causes severe shader-compilation stutter on next game launch and immediately forces gigabytes of redundant re-writes back to the SSD. |
| **Wiping Thumbnail (`thumbcache_*.db`) & Font Caches** | **Net increase in SSD writes.** Reclaims only ~50–200 MB temporarily, then immediately forces Explorer to re-decode and re-write every thumbnail and font glyph back to flash storage. |
| **`NtfsMemoryUsage = 2`** | **Obsolete XP/Server-era myth.** Modern Windows 11 NTFS manages kernel paged-pool metadata caching dynamically; forcing `2` can cause paged-pool exhaustion on heavy workloads with zero measurable SSD write reduction. |
| **Micro-capping Windows Event Logs (e.g., 1–4 MB)** | **Increases SSD Write Amplification (WAF).** Tightly capped logs cycle constantly under driver/app error bursts, causing continuous NTFS journal & small-block overwrite churn. Default 20–32 MB+ caps are healthier. |
| **Disabling Pagefile** | **Stability hazard.** Breaks commit-limit accounting, causes OOM crashes even with 32–64 GB RAM, and prevents BSOD crash dumps. Explicitly repaired by `MEM-01`. |
| **Disabling Windows Search (`WSearch`) completely** | **Breaks OS UX.** Breaks Start Menu search, Settings search, and Outlook/Explorer search. Targeted exclusions (`STR-06`) eliminate game-asset churn safely. |
| **Disabling `SysMain` on SSD/NVMe** | **Unnecessary & harmful to app launch speed.** Modern Windows 11 `SysMain` adapts to SSDs and coordinates memory compression/prefetching cleanly (`HW-16` rightly limits disabling `SysMain` to HDD boot drives). |
| **Auto-running `DISM /StartComponentCleanup /ResetBase`** | **Irreversible & slow.** Permanently removes the ability to uninstall recent Windows cumulative updates (catastrophic if a Patch Tuesday update regresses) and takes several minutes. |
| **Auto-cleaning Recycle Bin, `Downloads`, or Browser Profiles** | **Violates core data-safety rules.** Destroys user files, saved credentials, and extensions. |
| **Unconditionally wiping `SoftwareDistribution\Download`** | **Risks update corruption & extra SSD writes.** Deleting staged payloads while `wuauserv` is active or awaiting reboot forces multi-GB re-downloads. Only safe with the idle/pending-reboot guards in `OPT-32`. |

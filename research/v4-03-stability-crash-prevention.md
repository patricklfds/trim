# `trim` v4.0 Research Report: System Stability, Crash Prevention & Self-Healing (Windows 10/11 22H2, 24H2, 25H2)

> **Scope:** State-of-the-art Windows 10/11 (22H2, 24H2 Build 26100, 25H2 Build 26200+) stability engineering, crash prevention, broken-tweaker self-healing, and read-only health advisories for `trim` v4.0.
> **Hard Safety Invariants:** Never disables Windows Update, Microsoft Defender, VBS/HVCI, Microsoft Store, BitLocker, or Anti-Cheat. Every mutating tweak is 100% reversible, strictly positive value, idempotent, and backed by concrete Windows internals.

---

## 1. Audit of Current `trim` v3.1.0 Stability Coverage & Gaps

A full audit of `src/04-Tweaks-Tier1.ps1`, `src/05-Tweaks-Tier2.ps1`, and `src/06-HealthAndAdvisory.ps1` shows that `trim` v3.1.0 already has a strong stability foundation. **Do not duplicate the following existing tweaks:**

### Already Implemented in v3.1.0
| Layer | Existing IDs | What Is Already Covered |
| :--- | :--- | :--- |
| **Tier 1 (Universal)** | `STB-01`..`STB-05` | Fast Startup disabled (`HiberbootEnabled=0`, keeps Hibernate intact), WPBT blocked (`DisableWpbtExecution=1`), Fault Tolerant Heap disabled (`FTH\Enabled=0`), Solicited Remote Assistance disabled (`fAllowToGetHelp=0`), ARSO disabled (`DisableAutomaticRestartSignOn=1`). |
| **Tier 1 (Repairs)** | `MEM-01`, `MEM-02`, `MEM-04`, `STR-01`, `STR-05`, `STR-07`, `NET-01`, `NET-07`, `MNT-01`, `MNT-02` | Repairs disabled Pagefile (`AutomaticManagedPagefile=true`), repairs `ClearPageFileAtShutdown=1`, repairs forced `PageCombining`, enforces NTFS/ReFS TRIM, repairs disabled disk write caching (preserving buffer flush), repairs disabled SSD `ScheduledDefrag`, repairs broken TCP (`bbr2`, `ScalingHeuristics`, `NonSackRttResiliency`), repairs broken PMTUD, cleans >24h Temp & WER queues, disables Automatic Maintenance sleep wakeups. |
| **Tier 2A (HW-Gated)** | `HW-01`..`HW-07`, `V2-CPU-05`, `GPU-10` | Desktop non-S0ix PCIe ASPM (AC), USB Selective Suspend, USB3 LPM, USB Root/Motherboard Hub power-off, USB HID/Audio 2.0 WDF power-saving, PortCls audio idle timers, Bluetooth radio power-off; repairs disabled CPU idle states (`IDLEDISABLE=0`); repairs disabled AMD UMD shader cache. |
| **Tier 2B (Opt-In)** | `OPT-10`, `OPT-12`, `OPT-22`, `OPT-28`, `OPT-29`, `OPT-DC` | `ExcludeWUDriversInQualityUpdate=1` (Pro/Enterprise Desktop only), Small Crash Dump 256 KB (`CrashDumpEnabled=3`), 25H2-aware MPO disable (`DisableOverlays=1` on >=26200 / `OverlayTestMode=5` on <=26100), 24H2 standalone MPO freeze fix (`OverlayMinFPS=0`), legacy global FSO repair, Laptop Dual AC/DC + S0ix DC Disconnected Standby. |
| **Advisories** | `ADV-12`, `ADV-17`..`ADV-21` | Duplicate GameInput Service, write-cache buffer flush disabled hazard (`CacheIsPowerProtected=1`), Hybrid/X3D misconfiguration, 14-day System Event Log triage (WHEA 17/18/19, `nvlddmkm` 153, `Display` 4101, `Kernel-Power` 41, NIC Event 27), laptop battery wear, legacy FSO & `C:` dirty bit. |

### Engineering Audit of Key v3.1.0 Decisions
1. **Fast Startup (`STB-01`, `HiberbootEnabled=0`) — Desktop vs. Laptop Evaluation:**
   - **Verdict: Keep as Universal Tier 1 (No change needed).**
   - On modern NVMe/SSD systems (both desktops and laptops), cold boot is 6–10 seconds. Fast Startup hibernates the kernel session (`ntoskrnl.exe` + loaded drivers) into `hiberfil.sys` on Shutdown, which is a leading cause of stale NIC/audio/USB driver states, broken Windows Update pending-reboot completion, S0ix Modern Standby wake bugs, and NTFS volume corruption on dual-boot machines. Because `STB-01` preserves full Hibernate (`powercfg /h` untouched), laptops keep full battery-critical hibernation while gaining a clean kernel boot on every shutdown.
2. **Driver Exclusion (`OPT-10`, `ExcludeWUDriversInQualityUpdate=1`) — Home/Pro & Laptop Evaluation:**
   - **Verdict: Keep in Tier 2B, Pro/Enterprise Desktop-only (No change needed).**
   - Microsoft officially supports `ExcludeWUDriversInQualityUpdate` only on Pro, Enterprise, and Education SKUs (WUfB); on Home it is unsupported and inconsistent across feature updates. Furthermore, it is a global all-or-nothing block — enabling it automatically on OEM laptops blocks critical OEM-published chipset, touchpad, audio, and UEFI firmware capsule updates delivered via Windows Update. Keeping it opt-in and gated to `-not $Env.IsHome -and -not $Env.IsLaptop` is optimal.

### Identified Stability Gaps for `trim` v4.0
1. **Broken Third-Party Optimizer Self-Healing:** `trim` v3.1.0 repairs pagefiles, `bbr2`, `IDLEDISABLE`, and `ScheduledDefrag`, but does **not** yet detect and repair harmful kernel/memory/boot/GPU-TDR/shell tweaks left behind by aggressive "FPS booster" scripts (`DisablePagingExecutive=1`, `LargeSystemCache=1`, `IoPageLockLimit`, `AlwaysUnloadDll=1`, `TdrLevel=0`, `AutoRestartShell=0`, `CrashDumpEnabled=0`, and legacy `bcdedit` clock overrides).
2. **NTFS Online Self-Healing Verification:** `trim` checks the `C:` dirty bit (`ADV-21`), but does not repair disabled NTFS online self-healing (`fsutil repair set C: 1`).
3. **Windows Update Forced Reboot Prevention:** No mechanism currently prevents Windows Update from force-rebooting a logged-on workstation mid-session (`NoAutoRebootWithLoggedOnUsers=1`), nor offers Pro/Edu opt-in stability deferral (`DeferQualityUpdatesPeriodInDays=7`) or extended Active Hours.
4. **File Explorer Process Isolation:** On Windows 11 24H2/25H2 (overhauled XAML/WinUI File Explorer), a hanging shell extension or network share can still crash the shared `explorer.exe` process and kill the taskbar/desktop on >=16 GB systems.
5. **System Restore / VSS Silent Failure Protection:** `trim` relies on System Restore points for rollback (`Check 6`), yet Windows 11 24H2/25H2 frequently starves VSS shadow storage caps (<3 GB), causing restore points to silently fail or vanish.
6. **Zero-Write Integrity & Hardware Failure Advisories:** Missing read-only detection for **Pending Reboot / Stalled CBS (`WinSxS\pending.xml`)**, **VSS/System Restore errors**, **14-day BSOD BugChecks & stale multi-GB `MEMORY.DMP`**, **NVMe/Disk SMART predictive failures & NTFS/storage bus resets**, **S0ix wake instability**, and **Non-Paged Pool kernel memory leaks**.

---

## 2. Recommended Tier 1 (Universal Auto-Apply) Stability Tweaks

All 6 Tier 1 additions follow a strict **Self-Healing / Repair-Only** design: on a healthy stock Windows 10/11 system, `Detect` returns `AlreadyOptimal = $true` (zero writes). They only mutate the system when a known instability hazard or broken third-party optimizer artifact is present.

---

### `STB-06`: Repair Harmful Kernel Memory & Shell Tweaks (Repair-Only)
- **Category:** Stability | **Tier:** Tier1 | **Criticality:** Standard
- **Failure Mode Prevented:** Third-party "RAM optimizers" set `DisablePagingExecutive=1` (locks kernel/drivers in RAM, causing OOM crashes under heavy load on 8–16 GB systems), `LargeSystemCache=1` (server file-cache mode that starves foreground apps and causes phantom RAM exhaustion/crashes on desktop Windows), `IoPageLockLimit` (obsolete NT manual override causing I/O allocation faults), or `AlwaysUnloadDll=1` (causes Explorer shell instability and stutter).
- **Predicate:** `$null` (Universal)
- **Registry Targets:**
  - `HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Memory Management` -> `DisablePagingExecutive` (repair `!= 0` -> `0`)
  - `HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Memory Management` -> `LargeSystemCache` (repair `!= 0` -> `0`)
  - `HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Memory Management` -> `IoPageLockLimit` (repair if exists & `!= 0` -> remove value)
  - `HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer` -> `AlwaysUnloadDll` (repair if exists & `!= 0` -> `0`)
- **Detect Logic:** Snapshot all 4 values using `Get-WinOptRegSnapshot`. Collect only those that exist and have non-zero values. If none found, `AlreadyOptimal = $true`.
- **Apply Logic:** Set `DisablePagingExecutive=0`, `LargeSystemCache=0`, `AlwaysUnloadDll=0` (`DWord`); `Remove-ItemProperty` on `IoPageLockLimit` if present.
- **Verify Logic:** Confirm `DisablePagingExecutive`, `LargeSystemCache`, `AlwaysUnloadDll` are absent or `0`, and `IoPageLockLimit` is absent or `0`.
- **Revert Logic:** Call `Restore-WinOptRegSnapshot -Snap $s` for each captured snapshot in `$Before`.

---

### `STB-07`: Repair Disabled Shell Crash Auto-Recovery (`AutoRestartShell`)
- **Category:** Stability | **Tier:** Tier1 | **Criticality:** Standard
- **Failure Mode Prevented:** If `AutoRestartShell` is set to `0` by a script or broken kiosk/tweaker profile, any `explorer.exe` crash leaves the user stranded on a black screen with no taskbar or desktop until manually restarted via Task Manager.
- **Predicate:** `-not $Env.IsEnterpriseManaged` (avoids overriding enterprise kiosk configs)
- **Registry Target:** `HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Winlogon` -> `AutoRestartShell` (`DWord`, repair `0` -> `1`)
- **Detect Logic:**
  ```powershell
  $s = Get-WinOptRegSnapshot -Path 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Winlogon' -Name 'AutoRestartShell'
  $bad = ($s.Existed -and [int]$s.Value -eq 0)
  return @{ AlreadyOptimal = (-not $bad); Before = $s; Reason = if ($bad) { 'Repair AutoRestartShell=1' } else { 'AutoRestartShell healthy' } }
  ```
- **Apply Logic:** `Set-WinOptRegValue -Path $Before.Path -Name 'AutoRestartShell' -Type 'DWord' -Value 1`
- **Verify Logic:** `(Get-WinOptRegSnapshot -Path 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Winlogon' -Name 'AutoRestartShell').Value -eq 1`
- **Revert Logic:** `Restore-WinOptRegSnapshot -Snap $Before`

---

### `STB-08`: Repair Disabled GPU TDR Recovery Safety Net (`TdrLevel = 0`)
- **Category:** Stability | **Tier:** Tier1 | **Criticality:** DisplayCritical
- **Failure Mode Prevented:** Setting `TdrLevel=0` disables Windows Timeout Detection and Recovery (TDR). When a GPU shader/driver hangs, Windows can no longer reset the display driver and instead permanently freezes the entire machine, forcing a hard power-button shutdown and risking filesystem corruption. *(Note: Never touches `TdrDelay`; only repairs `TdrLevel=0`.)*
- **Predicate:** `$null` (Universal)
- **Registry Target:** `HKLM:\SYSTEM\CurrentControlSet\Control\GraphicsDrivers` -> `TdrLevel` (`DWord`, repair `0` -> `3` [TdrLevelRecover])
- **Detect Logic:**
  ```powershell
  $s = Get-WinOptRegSnapshot -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\GraphicsDrivers' -Name 'TdrLevel'
  $bad = ($s.Existed -and [int]$s.Value -eq 0)
  return @{ AlreadyOptimal = (-not $bad); Before = $s; Reason = if ($bad) { 'Repair TdrLevel 0 -> 3 (restore GPU hang recovery)' } else { 'GPU TDR recovery intact' } }
  ```
- **Apply Logic:** `Set-WinOptRegValue -Path $Before.Path -Name 'TdrLevel' -Type 'DWord' -Value 3`
- **Verify Logic:** `Test-WinOptRegEqual -Snap (Get-WinOptRegSnapshot -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\GraphicsDrivers' -Name 'TdrLevel') -Type 'DWord' -Expected 3`
- **Revert Logic:** `Restore-WinOptRegSnapshot -Snap $Before`

---

### `STB-09`: Repair Disabled BSOD Crash Dumps & Ensure Dump Overwrite
- **Category:** Stability | **Tier:** Tier1 | **Criticality:** Standard
- **Failure Mode Prevented:** Third-party debloaters frequently set `CrashDumpEnabled=0`, leaving users completely blind when BSODs occur (zero minidumps/WinDbg data). Conversely, `Overwrite=0` prevents new crash dumps from replacing stale multi-GB `MEMORY.DMP` files. Repairing `0 -> 7` (Automatic Memory Dump) and `Overwrite 0 -> 1` preserves crash diagnostics without conflicting with `OPT-12` (`CrashDumpEnabled=3`).
- **Predicate:** `$null` (Universal)
- **Registry Targets:** `HKLM:\SYSTEM\CurrentControlSet\Control\CrashControl`
  - `CrashDumpEnabled` (`DWord`, repair ONLY if `0` -> `7`)
  - `Overwrite` (`DWord`, repair ONLY if `0` -> `1`)
- **Detect Logic:** Snapshot `CrashDumpEnabled` and `Overwrite`. Flag `cdBad = ($cd.Existed -and [int]$cd.Value -eq 0)` and `ovBad = ($ov.Existed -and [int]$ov.Value -eq 0)`. `AlreadyOptimal = (-not ($cdBad -or $ovBad))`.
- **Apply Logic:** If `cdBad`, set `CrashDumpEnabled = 7`; if `ovBad`, set `Overwrite = 1`.
- **Verify Logic:** Confirm `CrashDumpEnabled != 0` and `Overwrite != 0`.
- **Revert Logic:** `Restore-WinOptRegSnapshot` for both captured snapshots.

---

### `STB-10`: Repair Broken BCD Legacy Timer Overrides (Repair-Only)
- **Category:** Stability | **Tier:** Tier1 | **Criticality:** Standard
- **Failure Mode Prevented:** Gaming "tweak packs" inject `bcdedit /set useplatformclock true`, `disabledynamictick yes`, `useplatformtick yes`, or `tscsyncpolicy enhanced`. On Windows 10/11 (22H2–25H2), forcing HPET or disabling dynamic ticks degrades TSC timer resolution, causes severe DPC latency spikes, USB audio crackling, and sleep/wake instability.
- **Predicate:** `$Env.IsBareMetalX64` (never mutate VM/paravirtualized hypervisor BCD flags)
- **Detect Logic:**
  ```powershell
  $out = (& bcdedit.exe /enum '{current}' 2>$null) -join "`n"
  $keys = @('useplatformclock','disabledynamictick','useplatformtick','tscsyncpolicy')
  $found = @()
  foreach ($k in $keys) {
      if ($out -match "(?im)^\s*$k\s+(\S+)") {
          $found += @{ Name = $k; Value = $Matches[1] }
      }
  }
  return @{ AlreadyOptimal = ($found.Count -eq 0); Before = $found; Reason = if ($found.Count -gt 0) { "Delete $($found.Count) legacy BCD timer override(s)" } else { 'BCD timers clean (native TSC)' } }
  ```
- **Apply Logic:** `foreach ($item in $Before) { & bcdedit.exe /deletevalue '{current}' $item.Name | Out-Null }`
- **Verify Logic:** Re-run `bcdedit /enum '{current}'` and confirm none of the 4 keys appear.
- **Revert Logic:** `foreach ($item in $Before) { & bcdedit.exe /set '{current}' $item.Name $item.Value | Out-Null }`

---

### `STB-11`: Repair Disabled NTFS Online Self-Healing (`fsutil repair`)
- **Category:** Stability | **Tier:** Tier1 | **Criticality:** StorageCritical
- **Failure Mode Prevented:** If NTFS online self-healing is disabled (`0x00`) on the system volume, minor B-tree/index metadata corruption cannot be repaired inline by `ntfs.sys`, escalating into dirty-volume flags, offline `chkdsk` boot loops, or unreadable files.
- **Predicate:** `$null` (Universal; `Detect` verifies NTFS filesystem)
- **Detect Logic:**
  ```powershell
  $drv = $env:SystemDrive # e.g. 'C:'
  $out = (& fsutil.exe repair query $drv 2>$null) -join ' '
  if ($out -notmatch '0x([0-9a-fA-F]+)') { return @{ AlreadyOptimal = $true; Before = $null; Reason = 'fsutil repair query unavailable' } }
  $flags = [Convert]::ToInt32($Matches[1], 16)
  $disabled = (($flags -band 1) -eq 0)
  return @{ AlreadyOptimal = (-not $disabled); Before = @{ Drive = $drv; Flags = $flags }; Reason = if ($disabled) { "Enable NTFS self-healing on $drv (was 0x$($flags.ToString('x')))" } else { 'NTFS self-healing already enabled' } }
  ```
- **Apply Logic:** `& fsutil.exe repair set $Before.Drive 1 | Out-Null`
- **Verify Logic:** Re-query `fsutil repair query $drv` and verify `($flags -band 1) -eq 1`.
- **Revert Logic:** `& fsutil.exe repair set $Before.Drive $Before.Flags | Out-Null`

---

## 3. Recommended Tier 2A (Hardware/OS-Gated Auto-Apply) Stability Tweaks

### `STB-2A-01`: Prevent Forced Windows Update Reboots With Logged-On Users
- **Category:** Stability | **Tier:** Tier2A | **Criticality:** Standard
- **Failure Mode Prevented:** Prevents Windows Update from forcibly restarting an active workstation overnight or during long renders/builds/gaming sessions and destroying unsaved work, **without** disabling Windows Update, Defender updates, or security patching.
- **Predicate:** `-not $Env.IsEnterpriseManaged` (never override corporate Intune/GPO restart compliance policies)
- **Registry Targets:** `HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate\AU`
  - `NoAutoRebootWithLoggedOnUsers` (`DWord` = `1`)
  - `AlwaysAutoRebootAtScheduledTime` (`DWord` = `0`)
- **Notes on Home vs. Pro (24H2/25H2):** Unlike WUfB deferral policies, `NoAutoRebootWithLoggedOnUsers=1` under `WindowsUpdate\AU` is honored by the AU client on both Home and Pro SKUs. Pairing it with `AlwaysAutoRebootAtScheduledTime=0` prevents scheduled-time overrides on 24H2/25H2 without forcing `AUOptions=4` (which alters update download/install UX).
- **Detect / Apply / Verify / Revert:** Standard `New-WinOptRegTweak` wrapper with full snapshot/restore.

---

### `STB-2A-02`: Isolate File Explorer Windows in Separate Process (>=16 GB RAM)
- **Category:** Stability | **Tier:** Tier2A | **Criticality:** Standard
- **Failure Mode Prevented:** Windows 11 24H2/25H2 File Explorer relies heavily on WinUI/XAML and third-party shell extensions. When all folders share one `explorer.exe` instance, a hanging SMB share, corrupt video thumbnail, or buggy context-menu extension crashes the entire taskbar and desktop. Running folder windows in a separate process sandboxes folder hangs.
- **Predicate:** `$Env.RamGb -ge 15` (avoids the ~20–30 MB per-window RAM overhead on 8 GB systems)
- **Registry Target:** `HKCU*\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced` -> `LaunchFolderWindowsInSeparateProcess` (`DWord` = `1`)
- **Detect / Apply / Verify / Revert:** Standard `New-WinOptRegTweak` wrapper using `HKCU*` interactive user hive resolution.

---

### `STB-2A-03`: Repair Starved System Restore VSS Shadow Storage Cap
- **Category:** Stability | **Tier:** Tier2A | **Criticality:** StorageCritical
- **Failure Mode Prevented:** On Windows 11 24H2/25H2, System Restore frequently fails silently or immediately purges restore points (including `trim`'s own pre-flight restore point!) when `Win32_ShadowStorage` `MaxSpace` is starved below ~3 GB. Resizing a starved cap (only when System Protection is already enabled and the drive has >=40 GB free) guarantees reliable rollback without wasting disk space.
- **Predicate:** `$Env.IsBareMetalX64` and `C:` free space >= 40 GB
- **Detect Logic:**
  ```powershell
  $vol = Get-CimInstance Win32_Volume -Filter "DriveLetter='C:'" -ErrorAction SilentlyContinue
  if (-not $vol -or ($vol.FreeSpace / 1GB) -lt 40) { return @{ AlreadyOptimal = $true; Before = $null; Reason = 'Insufficient free space (<40 GB)' } }
  $ss = Get-CimInstance Win32_ShadowStorage -ErrorAction SilentlyContinue | Where-Object { $_.Volume.DeviceID -eq $vol.DeviceID } | Select-Object -First 1
  if (-not $ss) { return @{ AlreadyOptimal = $true; Before = $null; Reason = 'No VSS shadowstorage association on C: (System Protection off)' } }
  $minTarget = [int64](10GB) # 10 GB floor, or 5% of volume if smaller than 200 GB
  if (($vol.Capacity * 0.05) -lt $minTarget) { $minTarget = [int64]($vol.Capacity * 0.05) }
  $starved = ($ss.MaxSpace -gt 0 -and $ss.MaxSpace -lt 3GB)
  return @{
      AlreadyOptimal = (-not $starved)
      Before         = @{ MaxSpace = [int64]$ss.MaxSpace; TargetBytes = $minTarget }
      Reason         = if ($starved) { "Resize starved C: VSS MaxSpace ($([math]::Round($ss.MaxSpace/1GB,2)) GB -> $([math]::Round($minTarget/1GB,1)) GB)" } else { 'VSS shadowstorage cap healthy' }
  }
  ```
- **Apply Logic:** `& vssadmin.exe resize shadowstorage /For=C: /On=C: /MaxSize=$($Before.TargetBytes)B | Out-Null` *(uses explicit byte/GB size to bypass the Win11 24H2 percentage-parser quirk)*.
- **Verify Logic:** Re-query `Win32_ShadowStorage` for `C:` and verify `MaxSpace -ge 3GB`.
- **Revert Logic:** `& vssadmin.exe resize shadowstorage /For=C: /On=C: /MaxSize=$($Before.MaxSpace)B | Out-Null`

---

## 4. Recommended Tier 2B (Opt-In) Stability Tweaks

### `OPT-32`: Windows Update 7-Day Quality Update Stability Deferral (Pro/Edu, Non-MDM)
- **Category:** Opt-In | **Tier:** Tier2B | **Criticality:** Standard
- **Failure Mode Prevented:** Shields production/gaming workstations from Day-0 Patch Tuesday regressions (BSODs, audio/network/SSD bugs that Microsoft pulls within 3–5 days) while keeping Windows Update, Defender definitions, and monthly security patching 100% active.
- **Predicate:** `-not $Env.IsHome -and -not $Env.IsEnterpriseManaged` (WUfB deferral policies are only officially supported on Pro/Enterprise/Education SKUs)
- **Registry Targets:** `HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate`
  - `DeferQualityUpdates` (`DWord` = `1`)
  - `DeferQualityUpdatesPeriodInDays` (`DWord` = `7`)
- **Detect / Apply / Verify / Revert:** Standard `New-WinOptRegTweak`.

---

### `OPT-33`: Extended Windows Update Active Hours (08:00–02:00, 18-Hour Max)
- **Category:** Opt-In | **Tier:** Tier2B | **Criticality:** Standard
- **Failure Mode Prevented:** Prevents unexpected evening/late-night automatic update restarts by configuring the maximum 18-hour Active Hours window (08:00 AM to 02:00 AM), working seamlessly on both Home and Pro.
- **Predicate:** `-not $Env.IsEnterpriseManaged`
- **Registry Targets:** `HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate`
  - `SetActiveHours` (`DWord` = `1`)
  - `ActiveHoursStart` (`DWord` = `8`)
  - `ActiveHoursEnd` (`DWord` = `2`)
- **Detect / Apply / Verify / Revert:** Standard `New-WinOptRegTweak`.

---

### `OPT-34`: Enable Bounded Local User-Mode Crash Minidumps (Developer/Triage Opt-In)
- **Category:** Opt-In | **Tier:** Tier2B | **Criticality:** Standard
- **Failure Mode Prevented:** Because `PRV-07` disables WER cloud uploads, users troubleshooting recurring game/app crashes have no local dump files. Enabling bounded local minidumps (`DumpType=1`, `DumpCount=5`) captures actionable crash stacks in `%LOCALAPPDATA%\CrashDumps` without risking disk bloat.
- **Predicate:** `$null`
- **Registry Targets:** `HKLM:\SOFTWARE\Microsoft\Windows\Windows Error Reporting\LocalDumps`
  - `DumpFolder` (`ExpandString` = `%LOCALAPPDATA%\CrashDumps`)
  - `DumpCount` (`DWord` = `5`)
  - `DumpType` (`DWord` = `1` [Custom/Mini dump])
- **Detect / Apply / Verify / Revert:** Standard `New-WinOptRegTweak`.

---

## 5. New Zero-Write Stability & Health Advisories (`06-HealthAndAdvisory.ps1`)

All 6 new advisories are strictly **read-only**, fast (<300 ms each), and surface actionable diagnostics without mutating system state:

| ID | Advisory Name | Detection Mechanism (Zero-Write) | Trigger & Actionable Guidance |
| :--- | :--- | :--- | :--- |
| **`ADV-22`** | **Pending Reboot & Stalled CBS / WinSxS Servicing** | Check `Test-Path` on `HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootPending`, `CBS\PackagesPending`, `WindowsUpdate\Auto Update\RebootRequired`, `C:\Windows\WinSxS\pending.xml`, and non-empty `PendingFileRenameOperations`. | `WARN` if CBS/WU reboot pending or `pending.xml` present. Advises rebooting before installing drivers/updates, or running `DISM /Online /Cleanup-Image /RestoreHealth` + `sfc /scannow` if stuck across reboots. |
| **`ADV-23`** | **System Restore & VSS Shadow Storage Health** | Check `Win32_ShadowStorage` on `C:` (absent or `MaxSpace < 3 GB`) and single-pass XPath 14-day Application/System Event Log for `VSS` Event IDs `8193`, `12289`, `12293` or `volsnap` Event ID `36`. | `WARN` if VSS cap is starved or VSS/volsnap errors occurred in the last 14 days (explains why System Restore points may silently fail; suggests checking `fltmc` for rogue backup/AV minifilters). |
| **`ADV-24`** | **14-Day BSOD BugCheck & Stale `MEMORY.DMP` Audit** | Single-pass XPath on System log for `Microsoft-Windows-WER-SystemErrorReporting` Event ID `1001` (BugCheck) and `EventLog` Event ID `6008`; check `%SystemRoot%\Minidump` file count (last 14d) and `%SystemRoot%\MEMORY.DMP` size > 2 GB & age > 30 days. | `WARN` on any recent BugCheck (prints count + latest stop code summary); `INFO` if a stale multi-GB `MEMORY.DMP` (>30 days old) is wasting SSD space. |
| **`ADV-25`** | **Disk SMART / NVMe Health & Storage Bus Reset Audit** | `Get-PhysicalDisk` (`HealthStatus -ne 'Healthy'`), `Get-StorageReliabilityCounter` (`Wear -ge 90`, `ReadErrorsUncorrected -gt 0`, `WriteErrorsUncorrected -gt 0`, `Temperature -gt 70`), plus 14-day System Event Log XPath for `disk`/`stornvme`/`ntfs` Event IDs `51`, `55` (NTFS corruption), `129` (bus reset), `153` (I/O retry). | `WARN` on predictive failure, >90% SSD wear, uncorrected errors, >70°C NVMe temps, or NTFS Event 55 / storage bus resets. Advises immediate backup and `chkdsk /scan`. |
| **`ADV-26`** | **S0ix Modern Standby Wake Instability Audit** | Gated to `$Env.IsS0ix`. Checks 14-day System Event Log for repeated `Display` 4101 / `nvlddmkm` 153 / `amdwddmg` resets occurring within 60s of `Kernel-Power` Event ID `507` (Modern Standby exit). | `INFO`/`WARN` advising UEFI/BIOS + chipset + clean DDU GPU driver update, or `-OptIn OPT-DC` (Disconnected Standby) if wake/sleep bugs persist. |
| **`ADV-27`** | **Kernel Non-Paged Pool Memory Leak Indicator** | Query `Win32_PerfFormattedData_PerfOS_Memory.PoolNonpagedBytes`. | `WARN` if Non-Paged Pool > `1.5 GB` (or > 10% of physical RAM on >=16 GB systems), pointing user to a leaking kernel driver (NIC, audio, or security filter driver). |

---

## 6. Popular Stability Tweaks EXPLICITLY REJECTED

| Popular Tweak | Why It Is Explicitly Rejected for `trim` v4.0 |
| :--- | :--- |
| **Increasing `TdrDelay` (8–60s) or `TdrDdiDelay`** | Microsoft explicitly warns end users not to modify TDR keys. Raising `TdrDelay` masks genuine GPU/overclock/driver instability, turns clean driver recoveries into `VIDEO_TDR_FAILURE` (`0x116`) BSODs or `DXGI_ERROR_DEVICE_REMOVED` crashes, and delays recovery during real hangs. (`STB-08` instead *repairs* `TdrLevel=0`.) |
| **Disabling Windows Update Services / Breaking `UpdateOrchestrator` ACLs** | Violates hard safety rules. Breaks security patches, Defender signature/engine updates, Microsoft Store/AppX dependencies, and causes WinSxS servicing stack corruption. |
| **Setting `DisablePagingExecutive = 1` or `LargeSystemCache = 1`** | Legacy NT/XP myths. Modern Windows keeps the kernel resident unless under extreme pressure; forcing these locks physical RAM, starves apps, triggers OOM crashes, and causes phantom RAM leaks. (`STB-06` actively *repairs* them back to `0`.) |
| **Disabling Pagefile (0 MB)** | Breaks kernel/minidump crash logging (`CrashControl` requires pagefile on boot volume) and causes OOM crashes in games/apps with large virtual commit footprints. (`MEM-01` already repairs this.) |
| **Disabling S0ix via `PlatformAoAcOverride = 0`** | Modern 2023–2026 laptops and S0ix motherboards omit ACPI S3 sleep tables in UEFI firmware. Forcing `PlatformAoAcOverride=0` causes permanent black-screen-on-wake, broken sleep, or BSODs. |
| **Setting `WerSvc` to `Disabled`** | Prevents local crash dump creation and breaks application hang recovery. `trim` v3.1.0 (`SVC-02` + `PRV-07`) correctly sets `WerSvc` to `Manual` and disables cloud telemetry via policy. |
| **Auto-Running `DISM /RestoreHealth` & `sfc /scannow`** | Takes 5–20 minutes, requires online WU payload access if corruption exists, and mutates the component store. Belongs in read-only advisory guidance (`ADV-22`), never inside a fast one-click optimizer run. |
| **Enabling `ExcludeWUDriversInQualityUpdate = 1` Globally / on Laptops** | All-or-nothing driver block that is unsupported on Windows Home and prevents OEM laptops from receiving critical touchpad, audio, chipset, and UEFI firmware updates. Remains properly gated in `OPT-10` (Tier 2B, Pro/Enterprise Desktop only). |
| **Forcing `bcdedit /set useplatformclock true` / `disabledynamictick yes`** | Degrades native CPU TSC timer accuracy, increases DPC latency, and causes USB audio crackling and sleep/wake regressions on Windows 11. (`STB-10` actively *repairs* these.) |
| **Setting `AutoRestartShell = 0`** | Disables Winlogon's shell crash recovery failsafe, leaving users on a blank screen if `explorer.exe` crashes. (`STB-07` actively *repairs* this.) |

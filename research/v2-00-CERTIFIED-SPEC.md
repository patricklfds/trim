# trim v2.0 Certified Production Specification (Post-Safety-Audit)

Goal: Upgrade `trim` from v1.0 to v2.0 with genuine first-principles Windows systems optimizations and adaptive capabilities while guaranteeing **0% AMSI/Defender false-positive risk**, **100% zero-breakage safety**, and **100% deterministic reversibility**.

Audited by four adversarial safety agents:
- [v2-audit-01-kernel-power-gpu-redteam.md](v2-audit-01-kernel-power-gpu-redteam.md)
- [v2-audit-02-storage-network-com-redteam.md](v2-audit-02-storage-network-com-redteam.md)
- [v2-audit-03-debloat-tasks-services-redteam.md](v2-audit-03-debloat-tasks-services-redteam.md)
- [v2-audit-04-adaptive-amsi-architecture-redteam.md](v2-audit-04-adaptive-amsi-architecture-redteam.md)

---

## 1. AMSI / Defender Safety Cut (Zero Heuristic Risk)

- **Kept (AMSI-benign):** Existing `powrprof.dll` + `PowerWriteACValueIndex`/`PowerWriteDCValueIndex`, `user32.dll::QueryDisplayConfig`, `ISearchCrawlScopeManager` `[ComImport]` (same-thread STA/MTA safe + `FinalReleaseComObject`), and `nvidia-smi.exe --format=csv,noheader` (0 P/Invoke).
- **Permanently cut from single-file v2.0:** `CreateFile` + `DeviceIoControl` (BYOVD heuristic), `nvapi_QueryInterface` + `Marshal.GetDelegateForFunctionPointer` (DInvoke/API-hashing loader heuristic), `ntdll::NtQueryTimerResolution`, `D3DKMTQueryAdapterInfo`, `advapi32::OpenTrace`/`ProcessTrace` + `wpr.exe` (`--diagnose-dpc`), `wlanapi.dll` (`--wifi-session`), and unsolicited external HTTP calls (`--net-bench`).
- **Hard Privacy Rule:** Default 1-click run NEVER makes external internet downloads; `--bench` pings local default gateway only (with 2-timeout offline abort).

---

## 2. Certified v2.0 Tier 1 Automatic Additions (100% Safe Default)

1. **`STR-06` Zero-Config Game-Library Windows Search Exclusions:** Auto-discovers Steam (`libraryfolders.vdf`), Epic (`LauncherInstalled.dat`, no common-parent climb), Riot (`RiotClientInstalls.json`), Xbox (`.GamingRoot`), GOG, and Battle.net (hardened against `Program Files (x86)`), rejecting any ancestor of protected roots (`C:\`, `Program Files*`, `Users`, `Start Menu`). Excludes via `[ComImport]` `ISearchCrawlScopeManager::AddUserScopeRule(..., fInclude=0, fOverrideChildren=0)` ONLY when `WSearch` is `Running`, with exact `RemoveScopeRule` revert.
2. **`STR-05` Disk Write-Cache Repair:** Repairs `Device Parameters\Disk\UserWriteCacheSetting = 1` on internal fixed non-RAID, non-removable (`CM_DEVCAP_REMOVABLE`) NVMe/SATA disks ONLY if currently `== 0`; strictly preserves buffer flushing (`CacheIsPowerProtected = 0`).
3. **`MEM-02` Fast Shutdown Pagefile Repair:** Repairs `ClearPageFileAtShutdown = 0` ONLY if `== 1` (skip Domain/MDM).
4. **`MEM-04` Page Combining Repair:** Repairs `Disable-MMAgent -PageCombining` if forced `True` on `>=16 GB` bare-metal RAM (skip VMs, catch Error 1058).
5. **`NET-07` Path MTU Discovery Repair:** Repairs `Tcpip\Parameters\EnablePMTUDiscovery = 1` ONLY if previously broken to `0`.
6. **`TSK-02` 19 Newly Audited Win11 24H2/25H2 Telemetry/Diagnostic Tasks:** `MareBackup` (+Domain/MDM guard), `Device Information\Device` & `Device User` (+Insiders guard), `DiskFootprint\Diagnostics`, `Diagnosis\Scheduled` & `RecommendedTroubleshootingScanner`, `SustainabilityTelemetry`, `PerformanceTrace\ShowFeedbackToast` & `WhesvcToast`, `Flighting\FeatureConfig\UsageDataFlushing`/`UsageDataReporting` (Insiders-guarded; preserves `SafeguardsReconciliation`), `WinSAT`, `Work Folders\*` (Domain/MDM + configured guard), `RetailDemo\*`, `Feedback\Siuf\*`, `NetTrace\GatherNetworkInfo`, `PI\Sqm-Tasks`. *(Excludes `Microsoft Compatibility Appraiser Exp` and `Location\Notifications`.)*
7. **`RAM-01` / `RAM-04` Surgical Idle RAM Elimination:** Per-package `BackgroundAccessApplications` blocks (`Disabled = 1`, `DisabledByUser = 1`) strictly on `MicrosoftWindows.Client.WebExperience_cw5n1h2txyewy` and `Microsoft.Edge.GameAssist_*` (**NEVER** `BingSearch` or `Photos`!), plus `TaskbarDa = 0` and `IsMSACloudSearchEnabled = 0` (skip `IsAADCloudSearchEnabled` on Domain/MDM/Entra).
8. **`SVC-03` Safe 24H2/25H2 Service Demotions (`Auto -> Manual` ONLY):** `InventorySvc` (skip Insiders/Domain/MDM), `whesvc`, and `WSAIFabricSvc` (skip Copilot+ NPU, never abruptly stop active sessions). *(All 6 already-Disabled `SVC-04` services cut.)*
9. **`MNT-02` Automatic Maintenance Sleep Wakeups Off:** Local `HKLM\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Schedule\Maintenance\WakeUp = 0` only (never the Group Policy key that locks Control Panel; keeps TRIM/Defender/NGEN intact).

---

## 3. Certified v2.0 Tier 2A Hardware-Gated Automatic Additions (AC Only — NEVER Mutates DC)

1. **`V2-CPU-01` AC Energy Performance Preference (`PERFEPP = 0`):** Non-S0ix Desktop AC only (never laptops, where `0` causes idle fan surging).
2. **`V2-CPU-02` / `V2-CPU-03` Win11 Overlay Ramp Gap Closure:** AC-only `PERFBOOSTPOL = 100` and `PERFCHECK = 15` on `Balanced` plan (bare-metal x64).
3. **`V2-CPU-04` Latency-Hint Unpark/Perf:** AC-only bare-metal x64; on Intel Hybrid (`EfficiencyClass > 1`), set ONLY Class 1 (`LATENCYHINTPERF1 = 99`, `LATENCYHINTUNPARK1 = 100`) — NEVER Class 0 E-cores; skip `LATENCYHINTUNPARK` entirely on AMD Dual-CCD X3D.
4. **`V2-CPU-05` Broken Tweaker Repair:** Repairs corrupted `INTSTEERMODE = 5/6` or `IDLEDISABLE = 1` on the 4 inbox Microsoft power schemes only (skip VMs/ARM64 and custom DAW schemes).
5. **`GPU-10` AMD UMD ShaderCache Repair:** Resolves exact active AMD discrete GPU `00XX` class key via PnP `Driver` property; repairs `REG_BINARY` `30 00` -> `31 00` ONLY when `>=20 GB` free.
6. **`TSK-03` & `SVC-05` (`WwanSvc`):** Desktop non-laptop + non-MDM + zero WWAN/MBIM PnP devices only.

---

## 4. Certified v2.0 Adaptive CLI Modes & Tier 2B Explicit Opt-In

- **`--check` / `--repair` (Windows Update Drift Detector):** Compares live state against `manifest.json` (`OSBuildAtApply` + `AppliedTweaks` + `IgnoredTweaks`), re-trims only drifted IDs through WAL + auto-rollback, and clears `manifest.json` cleanly on `--revert`.
- **`--bench` (Before/After Local Telemetry Delta, ~1.5s):** Processes/threads/handles/committed RAM, Cold/Fast-tagged Event ID 100 BootTime, and local gateway RTT/p95/jitter (with 2-timeout offline abort).
- **`--laptop-dc` (Dual AC/DC Laptop Profile):** Opt-in AC `PERFEPP = 10` + DC battery tuning (`PERFEPP = 70`, `PERFBOOSTMODE = 4`, Wi-Fi PM `2`, S0ix ASPM `1` AC / `2` DC, USB Suspend intact).
- **Opt-In Tweaks (`--opt-in` / `--gui`):** `NET-05` (Win11 24H2+ `Disable-NetAdapterUro`, skip RDP/VPN), `NET-06` (`*ReceiveBuffers >= 1024/2048` clamped, skip RDP/VPN), `NET-08` (Intel Wi-Fi traffic-gated scan off without `ScanDisableOnLowTraffic`, reboot-required), `NET-09` (Topology-aware `Set-NetAdapterRss` off Core 0, `ClosestStatic`, dynamic L3 X3D detection), `V2-IRQ-01` (GPU & mouse xHCI `DevicePolicy = 4`, multi-vector MSI-X guard), `V2-QOS-01` (per-process EcoQoS exemption for OBS/VoiceMeeter/RTSS/DAWs), `OPT-26` (AMD ShaderCache `32 00`), `OPT-27` (Optimus game dGPU routing without Discord/steamwebhelper iGPU pinning), `OPT-28` (Win11 24H2+ standalone `OverlayMinFPS = 0`), `MEM-03` (Pagefile HDD->NVMe relocation, create new first + preserve 400 MB `C:` minidump).

---

## 5. New Read-Only Advisories (Zero Writes, Zero AMSI Risk)

- **`ADV-14` Monitor Plugged Into Motherboard iGPU:** `user32.dll::QueryDisplayConfig` check when discrete GPU is present.
- **`ADV-15` NVIDIA Thermal / Power Throttling:** `nvidia-smi.exe --format=csv,noheader` (0 P/Invoke).
- **`ADV-16` Per-Core DPC Latency Triage:** Language-neutral `Win32_PerfFormattedData_Counters_ProcessorInformation` (never localized `Get-Counter`).
- **`ADV-17` Write-Cache Data-Loss Warning:** Flags `CacheIsPowerProtected = 1` on consumer drives.
- **`ADV-18` Hybrid / X3D Misconfiguration Audit:** Flags broken `amd3dvcacheSvc`, High Performance on X3D, or `PowerThrottlingOff = 1` on Hybrid.

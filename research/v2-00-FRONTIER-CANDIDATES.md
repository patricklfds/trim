# trim v2.0 Frontier Candidate Specification (Pre-Safety-Audit)

Goal: Push `trim` beyond every existing state-of-the-art Windows 10 and 11 optimizer through first-principles systems engineering discoveries across kernel power/scheduling, GPU driver internals, storage/memory I/O, UDP/Wi-Fi jitter, deep background silence, and adaptive runtime capabilities.

**Status:** Candidate specification ready for the dedicated **v2.0 Adversarial Safety, Reliability & Bug Audit Swarm** before any Phase 2 v2.0 code is written.

Source reports:
- [v2-01-kernel-scheduler-interrupts.md](v2-01-kernel-scheduler-interrupts.md)
- [v2-02-directx-dwm-gpu-driver-frontier.md](v2-02-directx-dwm-gpu-driver-frontier.md)
- [v2-03-memory-io-filesystem-frontier.md](v2-03-memory-io-filesystem-frontier.md)
- [v2-04-network-stack-latency-jitter-frontier.md](v2-04-network-stack-latency-jitter-frontier.md)
- [v2-05-deep-debloat-background-silence.md](v2-05-deep-debloat-background-silence.md)
- [v2-06-intelligent-adaptive-architecture.md](v2-06-intelligent-adaptive-architecture.md)

---

## 1. Frontier Kernel, Scheduler & Power Discoveries

- **`V2-CPU-01..04` (Tier 2A Auto — AC Only): Win11 Power Mode Overlay Gap Closure.**
  - Live-verified: Windows 11 Best Performance Overlay (`ded574b5-...`) still leaves `PERFEPP`/`PERFEPP1 = 25`, `PERFBOOSTPOL = 60%`, `PERFCHECK = 30 ms`, and `LATENCYHINTUNPARK = 50%`.
  - Tuning these raw `SUB_PROCESSOR` GUIDs on AC delivers High-Performance ramp and unpark latency while staying on `Balanced`, safely unlocking Intel Hybrid and AMD Dual-CCD X3D CPUs (skip `LATENCYHINTUNPARK`/`1` on Dual-CCD X3D).
  - *Audit item to resolve:* `v2-01` suggests `PERFEPP = 10` on AC laptops without touching DC, whereas `v2-06` proposes a Dual AC/DC laptop profile (`PERFEPP = 0` AC / `70` DC, `PERFBOOSTMODE = 2` AC / `4` DC, Wi-Fi PM `0` AC / `2` DC, S0ix ASPM `1` AC / `2` DC). The safety audit must decide whether DC battery-life tuning is safe to automate or opt-in.
- **`V2-CPU-05` (Tier 1 Repair-Only):** Repair corrupted `INTSTEERMODE = 5/6` or `IDLEDISABLE = 1` left behind by third-party tweakers.
- **`V2-IRQ-01` (Tier 2B Opt-In — `>=8` Physical Cores Desktop):** Topology-aware GPU & xHCI Interrupt Affinity using WDK `DevicePolicy = 4` (`IrqPolicySpecifiedProcessors`, fixing the widespread `3` bug) + `AssignmentSetOverride` computed via `GetLogicalProcessorInformationEx` (physical non-Core-0 P-cores on Intel Hybrid; non-Core-0 CCD0 physical cores on Dual-CCD X3D; never single-core pin multi-queue MSI-X NIC/NVMe).
- **`V2-QOS-01` (Tier 2B Opt-In):** Surgical per-process EcoQoS exemption (`powercfg /powerthrottling disable /path <exe>`) for installed real-time companion apps (OBS, VoiceMeeter, RTSS, DAWs) hit by Win11 24H2/25H2 background throttling.

---

## 2. Frontier GPU, DirectX & Driver Internals

- **Pure PowerShell 5.1 NVIDIA DRS P/Invoke (`nvapi64.dll` via `nvapi_QueryInterface`, zero external binaries):** Verified 10 interface IDs + 12,320-byte `NVDRS_SETTING_V1` + `RestoreProfileDefaultSetting` revert.
- **`GPU-08` (Tier 2A Auto):** NVIDIA DRS Preferred Refresh Rate = Highest Available (`0x0064B541 = 1`) on `>=100 Hz` displays.
- **`GPU-09` (Tier 2A Repair) & `OPT-24` (Tier 2B):** NVIDIA Shader Cache Size (`0x00AC8497`). Critical discovery: R560+ drivers raised Driver Default from 4 GB to **16 GB (`0x4000`)**. Auto-repair ONLY if `<10 GB` or legacy `<560` branch; offer Unlimited (`0xFFFFFFFF`) / 100 GB as opt-in (`>=100 GB` free).
- **`GPU-10` (Tier 2A Repair) & `OPT-26` (Tier 2B):** AMD UMD `ShaderCache` (`REG_BINARY` `30 00` -> `31 00` repair; `32 00` Always On opt-in).
- **`OPT-25` (Tier 2B):** NVIDIA DRS Low Latency Mode = On (`0x007BA09E = 1`, `0x0005F543 = 0`).
- **`OPT-27` (Tier 2B):** Dual-sided Optimus/Hybrid-GPU `UserGpuPreferences` routing — assigns discovered Steam/Epic/Riot/Xbox games to dGPU (`GpuPreference=2;`) AND pins Electron launchers (`steamwebhelper`, Discord, Epic, Spotify) to iGPU (`GpuPreference=1;`) to eliminate 10–20W dGPU wake drain.
- **`OPT-28` (Tier 2B):** Win11 24H2/25H2 standalone `OverlayMinFPS = 0` (fixes Chromium/Discord freezes while keeping MPO and DirectFlip intact).

---

## 3. Frontier Memory, Storage & Search Indexing

- **`STR-06` (Tier 1 Auto for Games / Tier 2B for Dev):** Zero-config Game-Library Auto-Discovery (Steam `libraryfolders.vdf`, Epic `LauncherInstalled.dat`, Riot `RiotClientInstalls.json`, Xbox `.GamingRoot` binary, GOG, Battle.net) paired with surgical Windows Search exclusions via inline C# `[ComImport]` against `CLSID_CSearchManager` -> `ISearchCrawlScopeManager::AddUserScopeRule(..., fInclude=0)` + `SaveAll()`. Eliminates `SearchIndexer` disk/CPU spikes during installs, patches, and gameplay while keeping Start Menu search instant.
- **`STR-05` (Tier 1 Repair-Only):** Repair `UserWriteCacheSetting = 1` on internal fixed NVMe/SATA disks ONLY if disabled (`0`), strictly preserving buffer flushing (`CacheIsPowerProtected = 0`).
- **`MEM-02` & `MEM-04` (Tier 1 Repair-Only):** Repair `ClearPageFileAtShutdown = 0` (skip Domain/MDM) and `Disable-MMAgent -PageCombining` if forced `True` on `>=16 GB` RAM.
- **`MEM-03` (Tier 2B Opt-In):** Relocate `pagefile.sys` off a mechanical HDD onto the fastest NVMe/SSD (`>=32 GB` & `>=20%` free) as System-Managed (`0,0`).

---

## 4. Frontier Network, UDP & Wi-Fi Jitter

- **`NET-05` (Tier 2A Wi-Fi / Tier 2B Global+Ethernet):** Disable Win11 24H2+ UDP Receive Segment Coalescing Offload (`URO`) via `Disable-NetAdapterUro` + `netsh int udp set global uro=disabled`.
- **`NET-06` (Tier 2A Auto):** Safe NIC RX ring floor (`*ReceiveBuffers >= 1024` on 1GbE / `2048` on `>=2.5GbE`, clamped to driver bounds) to stop burst RX discards (never max `*TransmitBuffers`).
- **`NET-07` (Tier 1 Repair-Only):** Repair `EnablePMTUDiscovery = 1` if previously broken to `0`.
- **`NET-08` (Tier 2A Desktop Intel Wi-Fi / Tier 2B Laptop):** Intel-only traffic-gated Wi-Fi scan suppression (`ScanDisableOnLowTraffic`, `MediumTraffic`, `HighOrMulticast`, `LowLatencyOrQos = 1`) to stop 50–300 ms lag spikes while keeping idle roaming intact.
- **`FEAT-01` (`--wifi-session` Live Mode):** Handle-scoped `wlanapi.dll::WlanSetInterface` (`background_scan_enabled = FALSE` + `media_streaming_mode = TRUE`) across all Wi-Fi vendors; kernel atomically reverts on exit or crash.
- **`NET-09` (Tier 2B Opt-In):** Topology-aware `Set-NetAdapterRss` off Core 0 (`>=8` physical cores: P-cores only on Intel Hybrid; Frequency CCD1 on AMD Dual-CCD X3D).

---

## 5. Frontier Deep Background Silence

- **`TSK-02` (Tier 1, 21 newly audited Win11 24H2/25H2 tasks) & `TSK-03` (Tier 2A, 3 WWAN tasks):** `Microsoft Compatibility Appraiser Exp`, `MareBackup`, `Device Information\Device*`, `DiskFootprint\Diagnostics`, `Diagnosis\*`, `SustainabilityTelemetry`, `PerformanceTrace\ShowFeedbackToast`/`WhesvcToast`, `Flighting\FeatureConfig\UsageData*` (Insiders-guarded; preserves `SafeguardsReconciliation`), `WinSAT`, `Work Folders\*` (Domain/MDM-guarded).
- **`RAM-01..RAM-05` (Tier 1):** Surgical per-package `BackgroundAccessApplications` blocks (`Disabled = 1`, `DisabledByUser = 1`) on `MicrosoftWindows.Client.WebExperience`, `Microsoft.Windows.Photos`, `Microsoft.BingSearch` (keeps package installed), and `Microsoft.Edge.GameAssist` + `TaskbarDa = 0` + `IsMSACloudSearchEnabled`/`IsAADCloudSearchEnabled = 0` + `WSAIFabricSvc` (`Auto -> Manual`). Reclaims ~250–650 MB (up to 1.5–2.5 GB on 24H2/25H2 AI hosts) without `GlobalUserDisabled = 1`.
- **`SVC-03/04/05`:** `InventorySvc`, `whesvc`, `WSAIFabricSvc` (`Auto -> Manual`); 8 zero-dependent enterprise/kiosk services (`AssignedAccessManagerSvc`, `DialogBlockingService`, `NetTcpPortSharing`, `RemoteAccess`, `shpamsvc`, `UevAgentService`, `AJRouter`, `AppVClient`); 3 hardware-gated (`tzautoupdate` desktop-only, `SEMgrSvc` no-NFC, `WwanSvc` no-cellular).
- **`MNT-02` (Tier 1):** Disable Automatic Maintenance sleep wakeups (`WakeUp = 0`) without setting `MaintenanceDisabled = 1`.

---

## 6. Next-Gen Adaptive Capabilities (No Static Optimizer Has These)

1. **Built-in Before/After Telemetry & Micro-Bench (`--bench` & Receipt Delta, 1.0–1.6s):** Procs/threads/handles/committed RAM, Event ID 100 BootTime, `NtQueryTimerResolution`, `.NET Ping` RTT/p95/RFC-3550 jitter, locale-independent `FSCTL_MANAGE_BYPASS_IO (0x00090448)` (7 ms), plus optional `--net-bench` (Cloudflare Waveform A+–F bufferbloat grade + Path MTU probe) and `--diagnose-dpc` (stock `wpr.exe` + inline `OpenTrace`/`ProcessTrace` exact `.sys` DPC/ISR attribution).
2. **Windows Update Drift Detector & Self-Healing (`--check` / `--repair`, 0.4–1.1s):** Compares live state against `manifest.json` (`OSBuildAtApply` + `AppliedTweaks`) and re-trims only what Windows Update reset.
3. **Expanded Read-Only Hardware & System Diagnostics:** Monitor plugged into motherboard iGPU (`QueryDisplayConfig`), `nvml.dll` thermal/power-limit throttling, broken MPO, Shader Cache `>=85%` cap, BypassIO minifilter veto driver (`fltmc`), NVMe PCIe link width & stale `HmbAllocationPolicy = 0`, ReFS Dev Drive status, X3D/Hybrid misconfiguration audit, and 3rd-party background bloat (`steamwebhelper`, Discord, Adobe, OEM suites).

---

## 7. New Frontier Myths / Hazards Rejected (Added to Tier 3)

- `HETEROPOLICY`, `SCHEDPOLICY = 1`, `SHORTSCHEDPOLICY = 1`, `PERFINCTHRESHOLD`/`PERFDECTHRESHOLD`, `ALLOWTHROTTLING = 0`, global `SUB_INTSTEER`, `PERFAUTONOMOUS = 0`, `CoalescingTimerInterval = 0`.
- Blindly setting NVIDIA Shader Cache to 10 GB on R560+ drivers (downgrades 16 GB default), global NVIDIA Prefer Max Performance, global NVIDIA ReBAR force, AMD DXNAVI `D3DVendorName` hack, AMD `FlipQueueSize`.
- Undocumented `stornvme.sys` registry hacks, `fsutil usn deletejournal`, `NtfsDisableCompression = 1`, disabling `MMAgent` `ApplicationLaunchPrefetching`/`OperationAPI`, granting `SeLockMemoryPrivilege` / Large Pages.
- Disabling USO, `AFD` legacy NT4 thresholds, `TcpTimedWaitDelay`/`MaxUserPort`, `Dnscache` `MaxNegativeCacheTtl = 0`, persistent `netsh wlan set autoconfig enabled=no`.
- `SharedAccess` (breaks WSL2/Sandbox), `SCardSvr`/`ScDeviceEnum`/`SCPolicySvc` (breaks YubiKey/WebAuthn), `InstallService\ScanForUpdates*` (breaks Store updates), `GameBarPresenceWriter` ACL hijack.

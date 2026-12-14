# WinOptimize Master Research Specification (v3 — Final & Frozen for Phase 2)

Goal: Build a single-file Windows 10 and 11 optimizer that applies every proven, safe performance, gaming latency, stability, peripheral, and debloat tweak in one run while guaranteeing 100% safety (zero software, hardware, OS, or anti-cheat breakage), 100% reversibility, and complete visibility into hardware/BIOS bottlenecks.

This frozen v3 specification synthesizes all 18 research and audit reports across three swarm rounds:
- Round 1 (Core Domains): [01-cpu-scheduler-power.md](01-cpu-scheduler-power.md) | [02-gpu-display-directx.md](02-gpu-display-directx.md) | [03-memory-storage-network.md](03-memory-storage-network.md) | [04-debloat-telemetry-services.md](04-debloat-telemetry-services.md) | [05-safety-reversibility-boundary.md](05-safety-reversibility-boundary.md) | [06-single-file-delivery-architecture.md](06-single-file-delivery-architecture.md)
- Round 2 (Audit & Gap Hunts): [07-audit-safety-redteam.md](07-audit-safety-redteam.md) | [08-audit-completeness-kernel-hardware.md](08-audit-completeness-kernel-hardware.md) | [09-audit-completeness-ui-shell-bloat.md](09-audit-completeness-ui-shell-bloat.md) | [10-audit-completeness-stability-network.md](10-audit-completeness-stability-network.md) | [11-audit-prior-art-benchmark.md](11-audit-prior-art-benchmark.md) | [12-audit-verification-and-trust.md](12-audit-verification-and-trust.md)
- Round 3 (SOTA, Neglected Subsystems & Final Safety Task Force): [13-sota-consensus-2025-2026.md](13-sota-consensus-2025-2026.md) | [14-neglected-usb-audio-peripherals.md](14-neglected-usb-audio-peripherals.md) | [15-neglected-network-ping-apps-bios.md](15-neglected-network-ping-apps-bios.md) | [16-neglected-shell-ux-storage-power.md](16-neglected-shell-ux-storage-power.md) | [17-safety-taskforce-v2-redteam.md](17-safety-taskforce-v2-redteam.md) | [18-safety-taskforce-edge-cases-rollback.md](18-safety-taskforce-edge-cases-rollback.md)

---

## 1. Delivery format and runtime invariants

- **Primary release artifact:** Single-file `.cmd` Batch and PowerShell polyglot (`dist/WinOptimize.cmd`) + companion `dist/WinOptimize.ps1` (`irm <url> | iex` for Win11 24H2/25H2 Smart App Control MotW bypass), both built from modular `src/` via `build.ps1`.
- **Mandatory runtime safety invariants (`INV-01`–`INV-20` from [18-safety-taskforce-edge-cases-rollback.md](18-safety-taskforce-edge-cases-rollback.md)):**
  1. **64-bit native routing:** `.cmd` shim routes through `%SystemRoot%\Sysnative` when `PROCESSOR_ARCHITEW6432` is set (prevents WOW64 registry/fsutil/AppX breakage).
  2. **Single-instance Mutex & S-Mode / Server / Corporate abort:** Acquire global named mutex; abort cleanly on Windows Server, Windows S Mode, or Domain/Entra/Intune MDM-managed PCs (unless explicitly overridden).
  3. **Over-the-Shoulder (OTS) UAC `HKCU` protection:** Detect interactive console user SID via same-session `explorer.exe` `GetOwnerSid` (fallback `Win32_ComputerSystem.UserName`). When `InteractiveSID != CurrentSID`, redirect all per-user registry writes to `Registry::HKEY_USERS\<InteractiveSID>` and AppX queries to `Get-AppxPackage -User <InteractiveSID>`.
  4. **Zero localized stdout parsing (100% non-English OS safe):** Never parse English text from `powercfg /a`, `powercfg /q`, `netsh`, `fsutil`, or NIC `DisplayValue`. Use `CallNtPowerInformation(AoAc)` for S0ix, `PowerGetActiveScheme` + `PowerReadACValueIndex`/`PowerReadDCValueIndex` from `powrprof.dll` for power values (live-verified: `Win32_PowerSettingDataIndex` fails when non-elevated or under Terminal Services), `Get-NetTCPSetting` for TCP, `Control\FileSystem` DWORDs (`NtfsDisableDeleteNotify`/`ReFsDisableDeleteNotify` unset=`0`; `NtfsDisableLastAccessUpdate -band 0x3` in `1,2` = already disabled; `NtfsDisable8dot3NameCreation`) for NTFS, `-RegistryKeyword`/`-RegistryValue` for NICs, and well-known SIDs (`S-1-5-32-544`, `S-1-5-18`) for ACL checks.
  5. **Accurate VM & ARM64 guards:** Detect VMs via SMBIOS/ComputerSystem/BaseBoard hypervisor strings (never `HypervisorPresent`, which false-positives on bare-metal VBS/HVCI/WSL2). Skip PCIe, GPU MSI, ULPS, NVMe, NIC hardware, and S3 power tweaks in VMs and on ARM64 (Snapdragon X).
  6. **Crash-safe persistence:** First-touch append-only `baseline-initial.json` (so Run 2 `--opt-in` adds new keys without overwriting Run 1 originals), `ConvertTo-Json -Depth 10` + atomic `.tmp` replace, `pending-sr-throttle.json` sentinel to restore `SystemRestorePointCreationFrequency` after hard power cuts, `AutoFlush` WAL (`journal.jsonl`) with truncated-tail tolerance, and resilient per-tweak `--revert`.
  7. **AMSI hygiene:** Plain-text unminified PowerShell, UTF-8 without BOM + CRLF, no `-EncodedCommand`, no temp-file drops, self-exec via `$env:WINOPT_SELF` and `& ([scriptblock]::Create(...)) @args`. Never mutate `TrustedInstaller` ACLs.

---

## 2. Hard safety boundary (never crossed automatically)

The default one-click run never touches or weakens:
1. **Security stack:** Windows Defender, Tamper Protection, `ScanAvgCPULoadFactor`, AMSI, SmartScreen, Firewall, UAC (`EnableLUA`), Vulnerable Driver Blocklist.
2. **Windows Update & servicing:** `wuauserv`, `UsoSvc`, `BITS`, `WaaSMedicSvc`, `DoSvc`, `MaintenanceDisabled`, `MicrosoftEdgeUpdateTaskMachine*`, `NoAutoRebootWithLoggedOnUsers` (demoted to opt-in so WU never shows "Managed by your organization").
3. **Anti-cheat & firmware integrity:** Secure Boot, TPM 2.0, VBS/HVCI, IOMMU, `bcdedit` writes (Riot Vanguard, FACEIT AC, EAC, BattlEye, Ricochet, EA Javelin, BitLocker/Home Device Encryption).
4. **Core OS, Store, Media & Gaming:** Microsoft Store, `winget`, WebView2, `SecHealthUI`, `Microsoft.BingSearch` (24H2 Start Search), `Microsoft.ZuneMusic` (Win11 Media Player), `Microsoft.StartExperiencesApp`, `WindowsBackup`, native media codecs, Xbox Gaming Services, `XblGameSaveTask`, Xbox Game Bar (`Microsoft.XboxGamingOverlay`), `GlobalUserDisabled = 1`.
5. **Hardware & storage integrity:** Pagefile (never disabled), `fsutil memoryusage 2` (Win11 BSODs), `NtfsDisableEncryption = 1` (breaks Store/Xbox), write-cache buffer flushing, `WaitToKillServiceTimeout < 5000` (breaks WSL2/Docker/DBs), `bbr2` (breaks Win11 24H2/25H2 `127.0.0.1` loopback), `nvmedisk.sys` hack, legacy iGPU/virtual GPU MSI mode, S0ix laptop power overrides, Intel Hybrid / AMD Dual-CCD X3D parking overrides.

---

## 3. Tier 1: Certified-safe one-click tweaks (default profile)

### CPU, scheduler, stability, and power
- `AutoGameModeEnabled = 1` (Windows Game Mode ON).
- Win11 AC Power Mode overlay = Best Performance (`ded574b5-...` via `PowerSetActiveOverlayScheme`) **only when active plan is `Balanced` AND AC is online**.
- Repair AC `PERFBOOSTMODE = 2` **only if currently `0` (Disabled)** (preserves laptop `Efficient Aggressive = 4`).
- MMCSS `SystemResponsiveness = 10` (lowest non-clamped value).
- Disable Fast Startup (`HiberbootEnabled = 0`) — clean kernel/driver cold boot while keeping laptop Hibernation intact.
- Disable WPBT (`DisableWpbtExecution = 1`) — blocks OEM firmware bloat injection.
- Disable Fault Tolerant Heap (`HKLM\SOFTWARE\Microsoft\FTH\Enabled = 0`).

### GPU, display, audio, and input
- **Game DVR capture guard:** On AMD Dual-CCD X3D (`7900X3D`/`7950X3D`/`9900X3D`/`9950X3D`/`7945HX3D`/`9955HX3D` or `amd3dvcacheSvc`), set ONLY `HistoricalCaptureEnabled = 0`. On all other CPUs, set `GameDVR_Enabled = 0`, `AppCaptureEnabled = 0`, `HistoricalCaptureEnabled = 0`. Keep Xbox Game Bar installed.
- Disable Xbox controller Guide button popup (`UseNexusForGameBarEnabled = 0`).
- DirectX `DirectXUserGlobalSettings` (`REG_SZ` token-preserving parser): append `VRROptimizeEnable=1;` (`Build >= 18362`) and `SwapEffectUpgradeEnable=1;` (`Build >= 22000`).
- GPU MSI Mode (`MSISupported = 1`) strictly on verified modern discrete NVIDIA/AMD/Intel Arc PCIe GPUs (exclude legacy Intel iGPUs, Ryzen 7000/9000 iGPUs, virtual GPUs; leave `DevicePriority` untouched).
- Disable NVIDIA telemetry tasks (`NvTmRep*`, `NvTmMon*`) and legacy `NvTelemetryContainer` if present.
- Disable Communications Audio Ducking (`UserDuckingPreference = 3`).
- Suppress Accessibility shortcut popups (`StickyKeys`, `Keyboard Response`, `ToggleKeys`, `MouseKeys`) by bitwise-clearing `*_HOTKEYACTIVE` (`0x4`) on `REG_SZ` `Flags` (using `[int]::TryParse`, skipping if `($flags -band 1) -ne 0` or `($flags -band 4) -eq 0`).
- Disable Wallpaper JPEG re-compression (`JPEGImportQuality = 100`, `REG_DWORD`).

### Memory, storage, maintenance, and network
- Repair Pagefile (`AutomaticManagedPagefile = $true`) **only if Pagefile is disabled**.
- Verify TRIM enabled (`DisableDeleteNotify = 0` for NTFS/ReFS).
- Disable NTFS last-access writes (`disablelastaccess = 1`) and 8.3 short names on **non-system volumes only** (`disable8dot3 = 3`).
- Disable Delivery Optimization P2P (`DODownloadMode = 0`).
- Disable Solicited Remote Assistance (`fAllowToGetHelp = 0`) and ARSO (`DisableAutomaticRestartSignOn = 1`).
- Safe Temp (`>24h` old, skip locked) and WER `ReportQueue`/`ReportArchive` cleanup.
- Enforce healthy TCP baseline (`AutoTuningLevelLocal = Normal`, `ReceiveSideScaling = Enabled`, `EcnCapability = Disabled`, `Timestamps = Disabled`, `CongestionProvider = CUBIC` — also repairs broken `bbr2`).
- Disable Wi-Fi RSC (`Disable-NetAdapterRsc -IPv4 -IPv6`) strictly on active physical **Wi-Fi** adapters (skip if RDP active, snapshot IPv4/IPv6 separately, catch System Error 50 cleanly as `SKIPPED_HARDWARE_UNSUPPORTED`).
- Wi-Fi Power Saving Mode = Maximum Performance on **AC only** (`powercfg` `19cbb8fa...` / `12bbebe6...` = `0`).
- Ethernet power-saving INF properties (`*EEE`, `EEE`, `AdvancedEEE`, `GreenEthernet`, `PowerSavingMode`, `ULPMode`, `GigabitLite` = `0`) via `-RegistryKeyword`, verifying `ValidRegistryValues` contains `'0'`, skipping if RDP active, preserving `EnablePME`, and calling `Restart-NetAdapter` **only when at least one keyword changed**.

### Shell responsiveness, debloat, 24H2/25H2 AI policies, Edge, and services
- **Shell responsiveness:** Explorer `FolderType = "NotSpecified"`, `MenuShowDelay = "100"`, safe shutdown bounds (`WaitToKillAppTimeout = "5000"`, `HungAppTimeout = "3000"`, `REG_SZ`; keep `WaitToKillServiceTimeout = "5000"`), Win11 Taskbar End Task (`TaskbarEndTask = 1`, `Build >= 22621`), Explorer Home cloud cards off (`Explorer\ShowRecommendations = 0`).
- **Debloat AppX (allowlist-guarded, pure Microsoft bloat stubs only):** `BingNews`, `BingWeather`, `BingFinance`, `BingSports`, `GetHelp`, `Getstarted`, `WindowsFeedbackHub`, `SolitaireCollection`, `PowerAutomateDesktop`, `MicrosoftOfficeHub`, `Cortana`.
- **Official Privacy, Ads, Notifications & 24H2/25H2 AI Policies:**
  - Telemetry: `AllowTelemetry = 1` (Home/Pro) / `0` (Enterprise), **skipped on Windows Insiders**.
  - Consumer/Start/Search/Ads/CDM: `DisableWindowsConsumerFeatures = 1`, `DisableSoftLanding = 1`, `DisableConsumerAccountStateContent = 1`, `DisableSearchBoxSuggestions = 1`, `DisableWebSearch = 1`, `EnableDynamicContentInWSB = 0`, `IsDynamicSearchBoxEnabled = 0`, `AllowCloudSearch = 0`, `AllowSearchToUseLocation = 0`, `AllowNewsAndInterests = 0`, `EnableFeeds = 0`, `Start_IrisRecommendations = 0`, `Start_AccountNotifications = 0`, `Start_TrackProgs = 0`, `ShowSyncProviderNotifications = 0`, `ChatIcon = 3`, `TaskbarMn = 0`, `HideSCAMeetNow = 1`, `SystemPaneSuggestionsEnabled = 0`, `Windows.SystemToast.Suggested\Enabled = 0`, `ScoobeSystemSettingEnabled = 0`, `RotatingLockScreenOverlayEnabled = 0`, `SubscribedContent-310093/338387/338388/338389/338393/353694/353696Enabled = 0`, `OemPreInstalledAppsEnabled/PreInstalledAppsEnabled/PreInstalledAppsEverEnabled/SoftLandingEnabled/SilentInstalledAppsEnabled = 0`, `NumberOfSIUFInPeriod = 0`, `DoNotShowFeedbackNotifications = 1`, `Windows Error Reporting\Disabled = 1`.
  - Win11 24H2/25H2 AI ADMX policies: Recall (`DisableAIDataAnalysis = 1`, `AllowRecallEnablement = 0`), Click to Do (`DisableClickToDo = 1`, `Build >= 26100`), Settings AI Agent (`DisableSettingsAgent = 1`, `Build >= 26100`), Windows Copilot (`TurnOffWindowsCopilot = 1`), Notepad AI (`HKLM\SOFTWARE\Policies\WindowsNotepad\DisableAIFeatures = 1`), Paint GenAI (`DisableCocreator`, `DisableGenerativeFill`, `DisableImageCreator` = `1`; keep `DisableRemoveBackground`).
  - Activity History, Advertising ID, Tailored Experiences, Ink & Typing personalization off.
- **Edge ADMX Policies (Edge & WebView2 intact):**
  - `Edge\Recommended`: `StartupBoostEnabled = 0`, `BackgroundModeEnabled = 0`, `HubsSidebarEnabled = 0`, `EdgeShoppingAssistantEnabled = 0`, `EdgeCopilotEnabled = 0`.
  - `Edge` (Mandatory-only policies; benign org badge noted in receipt): `AllowPrelaunch = 0`, `AllowTabPreloading = 0`, `GenAILocalFoundationalModelSettings = 1` (stops multi-GB local model downloads), `HideFirstRunExperience = 1`, `AutoImportAtFirstRun = 4`, `PersonalizationReportingEnabled = 0`, `DiagnosticData = 1`, `ShowRecommendationsEnabled = 0`, `SpotlightExperiencesAndRecommendationsEnabled = 0`, `NewTabPageContentEnabled = 0`, `DefaultBrowserSettingEnabled = 0`, `UserFeedbackAllowed = 0`.
- **Telemetry Scheduled Tasks & WMI AutoLoggers:** Disable `Microsoft Compatibility Appraiser`, `ProgramDataUpdater`, `StartupAppTask`, CEIP `Consolidator`/`UsbCeip`, `DmClient`, `DiskDiagnosticDataCollector`, `QueueReporting`, `BthSQM`, `MapsToastTask`, `MapsUpdateTask`, `AnalyzeSystem`, `CreateObjectTask`. Set `Start = 0` on telemetry-only AutoLoggers (`AutoLogger-Diagtrack-Listener`, `DiagLog`, `SQMLogger`, `CloudExperienceHostOobe`, `Telemetry`), catching `UnauthorizedAccessException` as `SKIPPED_PROTECTED_BY_OS` (never touch TrustedInstaller ACLs; skip Diagtrack/DiagLog on Insiders).
- **Verified Safe Services:** Disabled (`DiagTrack` [skip Insiders], `dmwappushservice` [skip MDM/Work], `RetailDemo`, `MapsBroker`, `Fax`, `RemoteRegistry`, `WalletService`); Manual (`WMPNetworkSvc`, `TrkWks`, `WerSvc`, `lfsvc`, `wisvc`).

---

## 4. Tier 2: Hardware-gated automatic & explicit opt-in tweaks

### Automatic when strict hardware predicate matches (bare-metal x64 only)
- **Desktop non-S0ix only:**
  - PCIe ASPM Off (`powercfg` `SUB_PCIEXPRESS ee12f906-... = 0` on AC).
  - USB Selective Suspend Off (`AC` + `DC`), USB 3 Link Power Management Off (`2a737441-... d4e98f31-... = 0` on AC), USB Root Hub `MSPower_DeviceEnable = $false` (excluding USB4/Thunderbolt routers).
  - USB HID Mouse/Keyboard, USB Audio 2.0 (`usbaudio`/`usbaudio2`), and USB Game Controller / Xbox Wireless Adapter `EnhancedPowerManagementEnabled = 0` / `SelectiveSuspendEnabled = 0`.
  - PortCls Physical Audio Idle Timers off (`PerformanceIdleTime` & `ConservationIdleTime` = `00 00 00 00` `REG_BINARY`; leave `IdlePowerState` intact).
  - Bluetooth Radio `MSPower_DeviceEnable = $false`.
  - Primary NVMe (`d639518a-...`) and Secondary NVMe (`d3d55efd-...`, if `>=2` NVMe) Idle Timeout = `5000 ms` on AC.
  - Wake Timers Off (`RTCWAKE` `bd3b718a-... = 0` on AC) and Hard Disk Idle Spin-Down Off (`DISKIDLE` `6738e2c4-... = 0` on AC).
  - NIC `AllowComputerToTurnOffDevice = $false`; Desktop Wi-Fi (`MIMOPowerSaveMode` via `-RegistryValue`, `uAPSDSupport = 0`, `RoamAggressiveness = 1`).
  - AMD discrete GPU only (exclude Ryzen 7000/9000 iGPU): `EnableUlps = 0`.
- **Desktop single-CCD non-hybrid CPUs only** (`EfficiencyClass` + `PhysicalCores <= 8` + excluding all X3D dual-CCD & hybrid APUs): High/Ultimate Performance plan and `CPMINCORES = 100`.
- **SSD/NVMe system drive:** `Explorer\Serialize\StartupDelayInMSec = 0` and `WaitForIdleState = 0`.
- **HDD system drive only:** Disable `SysMain`.
- **RTX 40/50 GPUs:** Repair HAGS (`HwSchMode = 2`) only if unset/default.

### Explicit user opt-in only (`--opt-in` / `--gui`)
- `NetworkThrottlingIndex = 0xFFFFFFFF` (warn DAW/USB audio); `MouseSpeed = 0` (pointer accel); `KeyboardDelay = "0"` (skip if FilterKeys active).
- `GlobalTimerResolutionRequests = 1` (Win11 23H2/24H2 desktop) and `Win32PrioritySeparation = 0x2A`.
- Disable Memory Compression (`>=32 GB` RAM desktop); Desktop-only `powercfg /h off` & `HYBRIDSLEEP = 0` (UPS warning).
- `NoAutoRebootWithLoggedOnUsers = 1` (Pro/Enterprise), `ExcludeWUDriversInQualityUpdate = 1` (Pro/Desktop), Active Hours 18h window, Small Crash Dump (`CrashDumpEnabled = 3`), `--cleanup` (`SoftwareDistribution\Download` + `DISM /StartComponentCleanup`).
- Safe Custom VisualFX preset (`VisualFXSetting = 3`, animations/Aero Peek/transparency off keeping ClearType + thumbnails), Classic Win10 context menu, `HideFileExt = 0`, `LaunchTo = 1`, `SettingsPageVisibility = "hide:home"`, Lock-screen toasts off, subjective taskbar prefs (`ShowCopilotButton`, `TaskbarAl`, `ShowTaskViewButton`).
- Chrome/Brave `Recommended` `BackgroundModeEnabled = 0` & `MetricsReportingEnabled = 0`.
- Optional removals/services: `Clipchamp`, `QuickAssist`, `Todos`, `ZuneVideo`, `MSTeams`, `Microsoft.OutlookForWindows`, `MicrosoftWindows.CrossDevice`, OneDrive (KFM-guarded), `WSAIFabricSvc`, Print `Spooler`, Bluetooth `bthserv`, Duplicate `GameInput Service` uninstall (30s `msiexec` timeout).
- Network opt-in: Ethernet `*FlowControl = 0`, `*InterruptModeration = 0` / Intel `ITR = 0` (`>=6` cores), `*PacketCoalescing = 0`, `EnablePME = 0`, LLMNR/NetBIOS off (NAS/printer warning), Cloudflare/Quad9 DoH DNS (Win11 + IPv6 + non-VPN/domain guard).
- Win11 24H2 MPO pair (`OverlayMinFPS = 0` + `OverlayTestMode = 5`); Legacy `bcdedit` timer override cleanup (only when detected AND BitLocker/Device Encryption inactive).

---

## 5. Pre-flight read-only advisories & post-flight verification receipt

Every run prints an 80-column Coverage & Safety Receipt and saves `%ProgramData%\WinOptimize\reports\latest.txt`:
1. **Per-Tweak WAL Verification & Auto-Rollback:** `PENDING -> COMMITTED -> VERIFIED`; any exception, verify mismatch, or immediate `NetworkCritical` regression auto-reverts that tweak (`FAILED_AUTO_ROLLED_BACK`).
2. **6-Point Post-Flight Health Check:** Baseline-vs-post-flight delta on (1) Network/DNS, (2) Defender/UAC, (3) Windows Update services, (4) GPU & Audio PnP error codes, (5) Store/Winget/Xbox/WebView2, (6) Snapshot JSON + Restore Point.
3. **Read-Only BIOS, Hardware, Network & App Advisories (zero writes, "nothing left on the table"):**
   - RAM XMP/EXPO/DOCP stock JEDEC alert (`ConfiguredClockSpeed`, **Desktop non-laptop only** so DDR5-4800 laptops are never falsely flagged) & Single-Channel DIMM slot alert.
   - Resizable BAR disabled alert (`Win32_DeviceMemoryAddress <= 256 MB`).
   - Monitor stuck at `<=60 Hz` on high-refresh display (`EnumDisplaySettings`).
   - Desktop GPU PCIe link width degradation (`DEVPKEY_PciDevice_CurrentLinkWidth < MaxLinkWidth`).
   - DirectStorage `fsutil bypassio` veto check, GPU driver age (`>180` days), Disk SMART/Wear/Temp + `<15%` SSD free space alert.
   - Network: 2.4 GHz Wi-Fi / `<65%` signal, `<=100 Mbps` Ethernet link, NIC receive discards.
   - Apps & Startup: `>=3` active game overlay injectors conflict warning, enabled Startup Apps audit (`Run`/`StartupApproved`/`StartupTask`), duplicate legacy `GameInput Service` detection, legacy `bcdedit` timer override detection.

---

## 6. Tier 3: Rejected myths and dangerous tweaks (never included)

- `fsutil memoryusage 2`, `NtfsDisableEncryption = 1`, `NtfsMftZoneReservation`, disabling Pagefile, `LargeSystemCache = 1`, `DisablePagingExecutive = 1`, `SvcHostSplitThresholdInKB`, disabling write-cache flushing, `nvmedisk.sys` hack, auto-wiping Shader/Thumbnail caches, `WaitToKillServiceTimeout < 5000`.
- `bbr2` on Win11 24H2/25H2 (loopback stall), disabling TCP Auto-Tuning/RSS/LSO/checksum offloads, lowering `ReceiveBuffers`/`TransmitBuffers`, disabling `*PMARPOffload`/`*PMNSOffload`, QoS `NonBestEffortLimit = 0`, Policy QoS DSCP, blanket Nagle, fake `UDPNoDelay`, DNS `MaxCacheTtl`, disabling Teredo/IPv6.
- Forcing HPET/`bcdedit` timer hacks, disabling C-states (`IDLEDISABLE = 1`), `PowerThrottlingOff = 1`, disabling Spectre/Meltdown, `SystemResponsiveness = 0`, `Win32PrioritySeparation = 0x26`, MMCSS `Tasks\Games` subkeys.
- Forced xHCI MSI mode, `hidusbf` overclocking, lowering `MouseDataQueueSize`/`KeyboardDataQueueSize`, disabling FSO globally, NVIDIA P0 force, `RMHdcpKeyglobZero = 1`, `dwm.exe` priority, `TdrDelay`, global Audio Enhancements/AGC/Exclusive Mode off, `audiodg.exe` pinning, ACM `MonitorDataStore` deletion.
- `GlobalUserDisabled = 1`, `AutoEndTasks = 1`, `MenuShowDelay = "0"`, `QuietHours\Enabled = 1`, Lid/Display/Sleep overrides, `MaintenanceDisabled = 1`, Defender `ScanAvgCPULoadFactor`, CBS AI file deletion, `XblGameSaveTask`, `PcaPatchDbTask`, `Microsoft.BingSearch`, `Microsoft.ZuneMusic`, `Microsoft.StartExperiencesApp`, `EnableAutoTray = 0`.

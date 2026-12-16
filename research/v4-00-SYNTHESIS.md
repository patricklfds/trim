# trim v4.0 — Privacy, Stability & Neglected-Areas Research Synthesis

Synthesized from 6 parallel research reports (`v4-01` through `v4-06`), audited against `trim` v3.1.0 (107 tweaks, 21 advisories) with cross-agent overlaps deduplicated.

## Source Reports
1. [v4-01-privacy-telemetry.md](v4-01-privacy-telemetry.md) — Deep Privacy & Telemetry (Win11 24H2/25H2 AI, CIS L1, Vendor/App Telemetry)
2. [v4-02-network-privacy-hardening.md](v4-02-network-privacy-hardening.md) — Network Privacy, DNS-over-HTTPS & Protocol Hardening
3. [v4-03-stability-crash-prevention.md](v4-03-stability-crash-prevention.md) — System Stability, Crash Prevention & Self-Healing
4. [v4-04-efficiency-thermals-battery.md](v4-04-efficiency-thermals-battery.md) — Laptop Battery Longevity, Thermals, Acoustics & Power Efficiency
5. [v4-05-security-hygiene-surface.md](v4-05-security-hygiene-surface.md) — Safe Security Hygiene & Attack-Surface Reduction
6. [v4-06-storage-longevity-hygiene.md](v4-06-storage-longevity-hygiene.md) — Storage Longevity, SSD Endurance & Long-Term OS Hygiene

---

## Deduplicated Candidate Counts

| Tier | Privacy & Network | Stability & Self-Healing | Efficiency & Battery | Security Hygiene | Storage Longevity | **Deduplicated Total** |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: |
| **Tier 1 (Universal Auto-Apply)** | 17 | 6 | 3 | 8 (incl. `HideFileExt` promotion) | 3 | **37** |
| **Tier 2A (Hardware/Context-Gated Auto)** | 6 | 3 | 9 | 3 | 1 | **22** |
| **Tier 2B (Opt-In Only)** | 11 | 3 | 5 | 4 | 1 | **24** |
| **Zero-Write Advisories** | 10 | 4 | 3 | 7 | 4 | **28** |
| **Explicitly Rejected (Documented)** | 26 | 10 | 8 | 11 | 11 | **66** |

*(Cross-agent overlaps removed: LLMNR merged into `NET-PRV-01`, Cross-Device Clipboard merged into `OPT-PRV-01`, Spotlight Lock Screen merged into `OPT-PRV-02`, NVMe SMART advisory unified, S0ix wake-storm advisory unified, VSS shadow-storage advisory unified.)*

---

## 1. Highest-Impact New Tier 1 Tweaks (Universal, Zero-Breakage, 100% Reversible)

### Privacy & Telemetry (11 tweaks)
- **CIS L1 Policy Closure (`PRV-14`..`PRV-21`):** `AdvertisingInfo\DisabledByGroupPolicy=1`, `CloudContent\DisableTailoredExperiencesWithDiagnosticData=1`, `DataCollection` log/dump/device-name caps + `MaxTelemetryAllowed`, `AppCompat` (`AITEnable=0`, `DisableInventory=1` while preserving PCA), `SQMClient\CEIPEnable=0`, Handwriting error/sharing policies, WER `DontSendAdditionalData`/`LoggingDisabled`, Spotlight ads in Settings/Action Center/Welcome (preserving Lock Screen wallpapers), `HttpAcceptLanguageOptOut=1`, `AllowExperimentation=0`.
- **Edge 138+ AI & Privacy (`EDG-03`):** `EdgeHistoryAISearchEnabled=0`, `BuiltInAIAPIsEnabled=0`, `AlternateErrorPagesEnabled=0`, `PaymentMethodQueryEnabled=0`.
- **Win11 24H2/25H2 AI HKCU Mirroring (`AI-08`):** Mirrors `DisableClickToDo` and `DisableAIDataAnalysis` in HKCU policy path.
- **Remaining Safe Telemetry Tasks (`TSK-03`):** 5 CEIP/AppCompat/SQM tasks (`ProgramDataUpdater`, `AitAgent`, `KernelCeipTask`, `Autochk\Proxy`, `Bluetooth\BthSQM`).

### Network Privacy & Protocol Hardening (6 tweaks)
- **`NET-PRV-01`:** Disable LLMNR (`DNSClient\EnableMulticast=0`). Deprecated by Microsoft; leaves mDNS, AirPrint, Chromecast, Steam LAN, and printers intact.
- **`NET-PRV-02`:** Disable Wi-Fi Sense / auto-connect to suggested open hotspots (`AutoConnectAllowedOEM=0`).
- **`NET-PRV-03`:** Close Win11 24H2/25H2 Home Edition Delivery Optimization gap (`CurrentVersion\DeliveryOptimization\Config\DODownloadMode=0` + `DOAllowVPNPeerCaching=0`; avoids broken Mode `100`).
- **`NET-PRV-04`:** Repair disabled IPv6 Privacy Extensions (`UseTemporaryAddresses=Enabled`, `RandomizeIdentifiers=Enabled`, non-Enterprise).
- **`NET-PRV-05`:** Disable obsolete `6to4` and `ISATAP` IPv6 tunnels while **preserving Teredo** (required by Xbox Live/Forza/Sea of Thieves).
- **`NET-PRV-06`:** CIS L1 TCP/IP anti-spoofing (`DisableIPSourceRouting=2` on IPv4/IPv6 + `EnableICMPRedirect=0`, non-Enterprise; verified safe with WireGuard/Tailscale/OpenVPN).

### System Stability & Self-Healing (6 repair-only tweaks)
- **`STB-06`:** Repair harmful third-party kernel memory/shell tweaks (`DisablePagingExecutive`, `LargeSystemCache`, `IoPageLockLimit`, `AlwaysUnloadDll`).
- **`STB-07`:** Repair disabled Winlogon shell crash recovery (`AutoRestartShell` `0 -> 1`).
- **`STB-08`:** Repair disabled GPU TDR crash recovery (`TdrLevel` `0 -> 3`; never mutates `TdrDelay`).
- **`STB-09`:** Repair disabled BSOD dumps (`CrashDumpEnabled` `0 -> 7` + `Overwrite=1`).
- **`STB-10`:** Repair harmful legacy `bcdedit` timer overrides (`useplatformclock`, `disabledynamictick`, `useplatformtick`, `tscsyncpolicy`) on bare-metal x64.
- **`STB-11`:** Repair disabled NTFS online self-healing (`fsutil repair set C: 1`).

### Safe Security Hygiene (8 tweaks)
- **`SEC-01`:** Enable Microsoft Defender PUA Protection (`Set-MpPreference -PUAProtection Enabled`, gated on active Defender + non-MDM; blocks crapware/adware installers with zero FPS cost).
- **`SEC-02`:** Full CIS L1 AutoRun/AutoPlay hardening (`NoDriveTypeAutoRun=0xFF`, `NoAutorun=1`, `NoAutoplayfornonVolume=1`; normal USB/MTP Explorer access unchanged).
- **`SEC-04`:** Enforce WDigest cleartext credential block (`UseLogonCredential=0`).
- **`SEC-05`:** Disable inbound SMBv1 Server (`Set-SmbServerConfiguration -EnableSMB1Protocol $false`).
- **`SEC-06`:** Repair disabled Mark-of-the-Web (`SaveZoneInformation=1`).
- **`SEC-07`:** Disable Lock Screen Camera (`NoLockScreenCamera=1`).
- **`SEC-08`:** Non-locking `HKCU` `ConsentStore\userDataTasks=Deny` (avoids UI-locking `AppPrivacy` Force Deny).
- **`SEC-09` (Promotion):** Split `HideFileExt=0` out of Tier 2B `OPT-15` into Tier 1 to block `.pdf.exe` social engineering.

### Efficiency & Storage Longevity (6 tweaks)
- **`EFF-01`:** Edge Recommended (`SleepingTabsEnabled=1`, `SleepingTabsTimeout=900`, `BatterySaverModeAvailability=1` [Edge v160+ replacement for `EfficiencyModeEnabled`]).
- **`EFF-02`:** Chrome & Brave Recommended (`HighEfficiencyModeEnabled=1`, `BatterySaverModeAvailability=1`, gated to installed browsers).
- **`EFF-03`:** Repair-only OneDrive `DisablePauseOnBatterySaver` (`1 -> 0` on non-MDM laptops).
- **`STR-08`:** Repair disabled `\Microsoft\Windows\Servicing\StartComponentCleanup` task (prevents 10–30+ GB `WinSxS` bloat without `/ResetBase`).
- **`STR-09`:** Repair disabled `VSS` / `swprv` services to `Manual` (restores System Restore reliability).
- **`MNT-03`:** Safe Delivery Optimization cache (`Delete-DeliveryOptimizationCache -Force`) + stale crash dumps (`>30d`).

---

## 2. Highest-Impact New Tier 2A Tweaks (Hardware / Context-Gated Auto-Apply)

- **Laptop DC-Battery Auto-Suite (`EFF-DC-01`..`09`, 0% AC impact):**
  - `EFF-DC-01`: S0ix Disconnected Standby on DC (`f15576e8-...` = `0`, fixes "backpack oven" battery drain).
  - `EFF-DC-02..08`: DC-only `PERFBOOSTMODE=4` (Efficient Aggressive), topology-aware DC `PERFEPP`/`PERFEPP1`/`PERFEPP2=70`, DC PCIe ASPM=2, DC Wi-Fi Power Saving=2, DC NVMe APST=100ms, DC Energy Saver Threshold=30%, DC Slideshow paused.
  - `EFF-DC-09`: Win11 DC Power Mode Overlay = Best Power Efficiency via `PowerSetActiveOverlayScheme` when running on DC.
- **Gated Vendor/App Privacy (`PRV-2A-01`..`05`):** AMD AUEP (preserving `AMDExternalEventsUtility`), Intel CIP/SURQC, NVIDIA Control Panel `OptInOrOutPreference=0`, Office 365 telemetry keys (preserving cloud connected experiences), and Developer CLI telemetry env vars (`DOTNET_CLI_TELEMETRY_OPTOUT`, `POWERSHELL_TELEMETRY_OPTOUT`, `DO_NOT_TRACK`).
- **Auto DNS-over-HTTPS (`NET-DOH-01`):** `EnableAutoDoh=2` + `DoHPolicy=2` (Optional/Allow with plaintext fallback), strictly gated to Win11 + non-Enterprise + active NIC already using a DoH-capable DNS IP in `Get-DnsClientDohServerAddress`.
- **Stability & Security Gated (`STB-2A-01`..`03`, `SEC-2A-01`..`03`, `HW-18`):**
  - `STB-2A-01`: Prevent forced WU reboots while logged on (`NoAutoRebootWithLoggedOnUsers=1`, Home & Pro, non-MDM).
  - `STB-2A-02`: Separate File Explorer folder process (`LaunchFolderWindowsInSeparateProcess=1`, gated to `>= 16 GB RAM`).
  - `STB-2A-03`: Repair starved System Restore VSS shadow storage (`< 3 GB -> 10 GB`, bare-metal `>= 40 GB` free).
  - `SEC-2A-01`: Remove legacy PowerShell 2.0 strictly on `BuildNumber -lt 26100`.
  - `SEC-2A-02`: Restrict anonymous SAM/share enumeration on non-domain PCs.
  - `SEC-2A-03`: Hide Lock Screen toast notifications on portable laptops.
  - `HW-18`: Disable `ReadyBoot` ETW AutoLogger (`Autologger\ReadyBoot\Start=0`) strictly on SSD system drives (cuts 4 KB circular boot-trace WAF).

---

## 3. High-Value New Zero-Write Advisories (Read-Only Diagnostics)

- **Privacy & Network:** Plaintext/unencrypted ISP DNS detected, Legacy SMBv1 or `AllowInsecureGuestAuth=1`, Laptop Wi-Fi MAC randomization OFF, Broken NCSI Active Probing (`EnableActiveProbing=0`), Optional Telemetry / Recall / Standalone Copilot / aggressive hosts-file blocks detected.
- **Stability & Storage:** NVMe/SSD SMART monitor (`Get-StorageReliabilityCounter`: Wear `>=80%`, Temp `>=70°C`, Uncorrected Read/Write errors, `<15%` free on any SSD), Win11 DirectStorage/BypassIO blocking minifilters (`fsutil bypassio state`), Pending Reboot / Stalled `WinSxS\pending.xml`, 14-day BSOD BugChecks + stale `MEMORY.DMP`, VSS Shadow Storage `<2 GB`, Fast bloat heuristic (`Windows.old >10d`, stale `StartComponentCleanup`, Desktop `hiberfil.sys >=4 GB` with Fast Startup off), Kernel Non-Paged Pool leak indicator.
- **Thermals & Battery:** Vendor-agnostic CPU thermal throttling (`Kernel-Processor-Power` Event 37, 14-day), Battery cycle count + OEM 80% charge-cap guidance (Lenovo, ASUS/G-Helper, Dell, HP, Acer, Avell/Clevo, MSI, Framework), S0ix wake-storm (`Kernel-Power` 506/507) + `wake_armed` audit, Laptop Dynamic Refresh Rate (DRR) for `>=120 Hz` panels.
- **Security Posture:** Defender Tamper Protection, SmartScreen, BitLocker/Device Encryption recovery key safety (`Win32_EncryptableVolume`, Home & Pro), weakened UAC, Secure Boot + TPM 2.0 readiness (Vanguard/Javelin/Ricochet), LSA Protection (`RunAsPPL`), and HVCI/VBS awareness.

---

## 4. Notable Popular Tweaks Explicitly Rejected (66 Documented Across Reports)
- **Privacy/Network:** Hosts/firewall blocking Microsoft domains, disabling `mDNS` (`EnableMDNS=0`), disabling NCSI Active Probing, disabling Teredo (breaks Xbox Live/Forza), disabling `WinHttpAutoProxySvc` (breaks Tailscale/`WcmSvc`), `WpadOverride=1` myth, forcing `DoHPolicy=3`, disabling IPv6, `DisablePCA`/`PcaSvc`, `CDPSvc`, `GlobalUserDisabled=1`, Delivery Optimization Mode `100`.
- **Stability/Storage/Efficiency:** Raising `TdrDelay`, `PlatformAoAcOverride=0`, `CsEnabled=0`, `powercfg /h /type reduced` (counterproductive with Fast Startup off), wiping Shader/Thumbnail/Font caches, `DISM /ResetBase`, `NtfsMemoryUsage=2`, auto-mutating HVCI/UAC/BitLocker, disabling WSH or PowerShell CLM (breaks dev/modding), Defender ASR Block rules.

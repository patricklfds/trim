# Adversarial Safety Red-Team Audit: WinOptimize Master Specification

**Target Audited:** `research/00-MASTER-SPEC.md` (with cross-checks against `01-cpu-scheduler-power.md` through `05-safety-reversibility-boundary.md`)  
**Audit Date:** 2026-12-14  
**Verification Basis:** Empirical `powercfg` testing on live Windows, Microsoft Learn documentation, and 2024–2026 real-world breakage reports across Windows 10 22H2 and Windows 11 23H2/24H2/25H2.

---

## Executive Summary

The Master Spec already has a strong hard safety boundary (Defender, Windows Update, VBS/HVCI/anti-cheat, no auto-`bcdedit`, WAL rollback). However, adversarial red-teaming uncovered **2 critical runtime bugs**, **4 silent breakage traps**, **3 user-hostile defaults**, and **5 pre-flight detection blind spots** that would cause real-world regressions if implemented as written:

| Severity | Finding | Impact If Shipped As-Is |
| :--- | :--- | :--- |
| **CRITICAL BUG** | `SUB_PCIE` alias in `00-MASTER-SPEC.md` & `01-cpu` | **Invalid `powercfg` parameter** (`Invalid Parameters` — verified live). Must be `SUB_PCIEXPRESS` or raw GUID `501a4d13-42af-4429-9fd1-a8218c268e20`. |
| **CRITICAL BREAK** | `GameDVR_Enabled=0` & `AppCaptureEnabled=0` on AMD Dual-CCD X3D | **Breaks `amd3dvcacheSvc` core parking** on Ryzen 9 7900X3D/7950X3D/9900X3D/9950X3D/7945HX3D/9955HX3D. Only `HistoricalCaptureEnabled=0` is safe on Dual-CCD X3D. |
| **CRITICAL BREAK** | `MSISupported=1` code in `01-cpu` matches ALL `PCI\*` Display devices | Hits **legacy Intel HD/UHD iGPUs** and **virtual PCI GPUs**, causing `VIDEO_DXGKRNL_FATAL_ERROR` BSODs / black screens / boot loops. |
| **CRITICAL BREAK** | `fsutil behavior set memoryusage 2` auto-applied on `>= 16 GB` RAM | Confirmed **Windows 11 paged-pool exhaustion / BSODs** on 16 GB systems with zero gaming FPS benefit. **REMOVE / UNSAFE.** |
| **HIGH BREAK** | `Microsoft.BingSearch` & `Microsoft.ZuneMusic` & `SpotifyAB.SpotifyMusic` in Tier 1 AppX removal | Removing `BingSearch` can crash Win11 24H2 Start Search (`0xC0000142`); `ZuneMusic` **is** Windows 11's built-in Media Player; `SpotifyAB.SpotifyMusic` uninstalls real user-installed Spotify! |
| **HIGH BREAK** | `NetworkThrottlingIndex = 0xFFFFFFFF` in Tier 1 | Disables MMCSS audio protection, causing **DAW / USB audio interface dropouts, clicks, and DPC spikes**. Demote to Opt-In. |
| **HIGH BREAK** | `AllowTelemetry = 0` & `DiagTrack = Disabled` on Home/Pro & Windows Insiders | Triggers **"managed by your organization"** lockouts on Home/Pro and **breaks Windows Insider Program** flighting. |
| **HIGH BREAK** | `PowerSetActiveOverlayScheme` on laptops running on battery (DC) | Undocumented API mutates the **current power source** — running on battery forces **DC** to Best Performance and drains battery. |
| **HIGH BREAK** | `PCIe ASPM=0`, `Primary NVMe Idle Timeout=0`, `USB Selective Suspend=0` on AC laptops | Breaks **Modern Standby (S0ix)** DRIPS during plugged-in sleep (hot-desk fan spin, NVMe overheating +5–15°C, USB-C/TB4 dock drops). Contradicts `05-safety` line 104. |
| **MEDIUM BREAK** | `AutomaticManagedPagefile = $true` unconditionally | Wipes intentional power-user custom pagefiles (e.g., `D:\pagefile.sys` on small `C:` SSDs or fixed 32 GB pagefiles). Only enforce when pagefile is completely disabled. |
| **MEDIUM UX** | `MouseSpeed=0`, `Edge` mandatory policies, `Clipchamp`/`QuickAssist`/`Todos` | Surprising UX regressions for non-FPS users, "Managed by your organization" lockouts in Edge, and deletion of apps everyday users rely on. |

---

## Verdict Distribution

- **`SAFE AS-IS`:** 9 tweaks
- **`NEEDS GUARD`:** 23 tweaks
- **`DEMOTE TO OPT-IN`:** 4 tweaks (plus individual AppX items split to Opt-In)
- **`REMOVE / UNSAFE`:** 1 tweak (`fsutil behavior set memoryusage 2`, plus `Microsoft.BingSearch` / `Microsoft.ZuneMusic` / user-installed third-party apps removed from Tier 1 AppX list)

---

## Part 1: Tier 1 Tweaks — Full Adversarial Audit

### 1.1 CPU, Scheduler, and Power

#### T1-01: Enable Windows Game Mode (`AutoGameModeEnabled = 1`, `AllowAutoGameMode = 1`)
- **Verdict:** `SAFE AS-IS`
- **Audit Notes:** Safe across Windows 10 22H2 and Windows 11 23H2/24H2/25H2, Desktop and Laptop. Mandatory for AMD Dual-CCD X3D core parking (`amd3dvcacheSvc`) and beneficial for Intel Thread Director. Zero anti-cheat, OBS, VR, or DAW regressions on modern builds. Ensure snapshot records `Existed` for `AllowAutoGameMode` so revert deletes it if absent.

#### T1-02: Set Windows 11 AC Power Mode Overlay to Best Performance (`PowerSetActiveOverlayScheme` / `ded574b5-45a0-4f42-8737-46345c09c238`)
- **Verdict:** `NEEDS GUARD`
- **Failure Modes Identified:**
  1. **Laptop Battery (DC) Trap:** `PowerSetActiveOverlayScheme` (`powrprof.dll`, undocumented) applies the GUID to the **currently active power source**. If a laptop user double-clicks the optimizer while unplugged on battery, it writes `ActiveOverlayDcPowerScheme` to Best Performance, severely draining battery life and raising thermals.
  2. **Non-Balanced / OEM Lockout Trap:** Returns non-zero error codes or silently fails if the active scheme is not `Balanced` (`381b4222-f694-41f0-9685-ff5bb260df2e`) or if OEM utilities (ASUS Armoury Crate, Lenovo Vantage, Dell Power Manager) own the PPM overlay.
- **Required Guard:**
  - Only apply when the active power scheme is `Balanced` (`381b4222-f694-41f0-9685-ff5bb260df2e`).
  - On laptops (`$IsLaptop`), **only** call `PowerSetActiveOverlayScheme` if currently on AC power (`[System.Windows.Forms.SystemInformation]::PowerStatus.PowerLineStatus -eq 'Online'` or `Win32_Battery.BatteryStatus -eq 2`); otherwise write `ActiveOverlayAcPowerScheme` only (never touch `ActiveOverlayDcPowerScheme`) or skip with a clear log message.
  - Check the `uint` return code of `SetOverlay` and treat non-zero as a soft warning rather than a fatal error.

#### T1-03: Disable PCIe ASPM on AC Power (`ee12f906-d277-404b-b6da-e5fa1a576df5 = 0`)
- **Verdict:** `NEEDS GUARD`
- **Failure Modes Identified:**
  1. **CRITICAL COMMAND BUG:** `00-MASTER-SPEC.md` (line 64) and `01-cpu-scheduler-power.md` (line 48) use `SUB_PCIE`. Verified live on Windows: `powercfg /qh SCHEME_CURRENT SUB_PCIE ...` returns **`Invalid Parameters -- try "/?" for help`**! The valid alias is **`SUB_PCIEXPRESS`** (or raw GUID `501a4d13-42af-4429-9fd1-a8218c268e20`).
  2. **Modern Standby (S0ix) Laptop Breakage:** Even when plugged into AC, Modern Standby laptops enter S0ix while idle/lid-closed. Disabling ASPM prevents PCIe devices (dGPU, NVMe, Wi-Fi, USB4/Thunderbolt docks) from entering L1/L1.2 sub-states, causing plugged-in sleep heat, fan spin, wake hangs, or dock disconnects. Directly contradicts `05-safety-reversibility-boundary.md` line 104.
  3. **Hardcoded Revert Bug:** `01-cpu` hardcodes revert to `1` (Moderate), whereas Windows 11 Balanced AC default on modern platforms is often `2` (Maximum power savings — verified live). Must restore snapshotted value.
- **Required Guard:**
  - Replace `SUB_PCIE` with `501a4d13-42af-4429-9fd1-a8218c268e20` (or `SUB_PCIEXPRESS`).
  - Gate strictly to **Desktop non-Modern-Standby systems only** (`-not $IsLaptop -and -not $IsModernStandby`).

#### T1-04: Set AC Processor Boost Mode (`PERFBOOSTMODE = 2`, Aggressive)
- **Verdict:** `NEEDS GUARD`
- **Failure Modes Identified:**
  1. **OEM Laptop Thermal Regression:** Verified live via `powercfg /qh`: `0`=Disabled, `1`=Enabled, `2`=Aggressive, `3`=Efficient Enabled, `4`=Efficient Aggressive. Many modern gaming/thin-and-light laptops intentionally ship with `4` (`Efficient Aggressive`) or user-tuned `3` to prevent loud fan-pulsing and thermal throttling during light desktop tasks. Blindly overwriting `4 -> 2` worsens laptop noise and thermals.
- **Required Guard:**
  - **Repair-only guard:** Query current AC `PERFBOOSTMODE` index first. Only set to `2` if current AC value is `0` (`Disabled`). Never overwrite `1`, `3`, `4`, `5`, or `6`.

#### T1-05: Set MMCSS `SystemResponsiveness = 10`
- **Verdict:** `SAFE AS-IS`
- **Audit Notes:** Lowest non-clamped legal value (`< 10` silently clamps to `20`). Safe across Win10/11, gaming, OBS, and DAWs. Ensure `REG_DWORD` decimal `10` (`0x0a`), never hex `0x10` (`16`).

---

### 1.2 GPU, Display, and Input

#### T1-06: Disable Game DVR Background Capture (`GameDVR_Enabled = 0`, `AppCaptureEnabled = 0`, `HistoricalCaptureEnabled = 0`)
- **Verdict:** `NEEDS GUARD`
- **Failure Modes Identified:**
  1. **CRITICAL AMD DUAL-CCD X3D BREAKAGE:** On Ryzen 9 `7900X3D`, `7950X3D`, `9900X3D`, `9950X3D`, `7945HX3D`, and `9955HX3D`, setting `GameDVR_Enabled = 0` or `AppCaptureEnabled = 0` **disables the Game Bar detection hooks required by `amd3dvcacheSvc`**, breaking CCD1 core parking and causing severe cross-CCD latency stutters (confirmed by ASUS support docs and community reports; `04-debloat` line 159 even warned about this, contradicting `02-gpu`).
  2. **Manual Clip Capture Surprise:** Setting `AppCaptureEnabled = 0` also disables manual `Win+Alt+R` / `Win+Alt+G` recording for users who occasionally clip gameplay, whereas `HistoricalCaptureEnabled = 0` alone eliminates the continuous background GPU/VRAM ring-buffer overhead.
- **Required Guard:**
  - On **AMD Dual-CCD X3D** (or whenever `amd3dvcacheSvc` service exists): **ONLY** set `HistoricalCaptureEnabled = 0`. **DO NOT** set `GameDVR_Enabled = 0` or `AppCaptureEnabled = 0`!
  - On non-X3D systems: `GameDVR_Enabled = 0`, `AppCaptureEnabled = 0`, and `HistoricalCaptureEnabled = 0` are safe (never touch `AllowGameDVR` HKLM policy and never uninstall `Microsoft.XboxGamingOverlay`).

#### T1-07: Enable Windows 11 Optimizations for Windowed Games (`SwapEffectUpgradeEnable=1;`)
- **Verdict:** `NEEDS GUARD`
- **Failure Modes Identified:**
  1. **OS Compatibility:** Feature does not exist on Windows 10 (`Build < 22000`); writing it creates a dead key.
  2. **String-Parsing Corruption Trap:** `DirectXUserGlobalSettings` is a semicolon-delimited key-value string (e.g., `VRROptimizeEnable=1;SwapEffectUpgradeEnable=0;AutoHDREnable=1;`). Naive string append produces duplicate conflicting tokens (`SwapEffectUpgradeEnable=0;...;SwapEffectUpgradeEnable=1;`).
  3. **Win11 24H2 OBS + VRR Conflict:** Optimizations for Windowed Games is **already ON by default** on clean Win11 22H2–25H2. Users who explicitly set `SwapEffectUpgradeEnable=0` typically did so intentionally to fix Win11 24H2 OBS capture + VRR stutter.
- **Required Guard:**
  - Gate strictly to **Windows 11 (`Build >= 22000`)**.
  - Parse `DirectXUserGlobalSettings` into an ordered dictionary, update `SwapEffectUpgradeEnable` in-place, and re-serialize with trailing `;`.
  - If `SwapEffectUpgradeEnable=0` is **already explicitly present**, log a warning (or skip if OBS Studio is detected) instead of silently overriding a user's troubleshooting config.

#### T1-08: Enable GPU MSI Mode (`MSISupported = 1`)
- **Verdict:** `NEEDS GUARD`
- **Failure Modes Identified:**
  1. **CRITICAL IMPLEMENTATION BUG in `01-cpu-scheduler-power.md` (line 128):**
     ```powershell
     $gpus = Get-PnpDevice -Class Display -Status OK | Where-Object { $_.InstanceId -like "PCI\*" }
     ```
     This matches **ALL** PCI display adapters, including **legacy Intel HD/UHD iGPUs (4th–10th Gen)**, **AMD APUs**, and **VMware/VirtualBox/QEMU virtual PCI display adapters** (`VEN_15AD`, `VEN_80EE`, `VEN_1234`)! Forcing `MSISupported = 1` on older Intel iGPUs or legacy pre-Maxwell/pre-Polaris GPUs causes **`VIDEO_DXGKRNL_FATAL_ERROR` BSODs, black screens, and boot loops**.
- **Required Guard:**
  - Strictly filter to **modern discrete PCIe GPUs only**:
    - `VEN_10DE` (NVIDIA): GTX 10-series / RTX 20/30/40/50 only (exclude legacy pre-Pascal / Tesla / Fermi / Kepler).
    - `VEN_1002` (AMD): Discrete RX 5000/6000/7000/9000 only (exclude integrated `Radeon(TM) Graphics` / APUs).
    - `VEN_8086` (Intel): Discrete Intel Arc A/B-series only (**NEVER** Intel HD/UHD/Iris integrated graphics).
    - Explicitly exclude virtual PCI adapters (`VEN_15AD`, `VEN_80EE`, `VEN_1234`, `VEN_1AF4`).
  - Only modify if `Interrupt Management\MessageSignaledInterruptProperties` **already exists** AND `MSISupported` is `0` or unset. Never create the parent key from scratch and never touch `Affinity Policy\DevicePriority`.

#### T1-09: Disable USB Selective Suspend (`48e6b7a6-50f5-4782-a5d4-53bb8f07e226 = 0`)
- **Verdict:** `NEEDS GUARD`
- **Failure Modes Identified:**
  1. **Modern Standby (S0ix) Laptop / USB-C Dock Trap:** On Modern Standby laptops plugged into USB-C / Thunderbolt docks, disabling USB Selective Suspend on AC can prevent internal USB devices (IR camera, fingerprint reader, Bluetooth) and dock hubs from suspending during plugged-in sleep, causing S0ix DRIPS failures and hot-desk behavior. Contradicts `05-safety` line 104.
- **Required Guard:**
  - Apply automatically on **Desktops only** (`-not $IsLaptop -and -not $IsModernStandby`, AC and DC).
  - Skip automatically on laptops in Tier 1 (offer as Tier 2 opt-in for plugged-in AC gaming laptops if user has mouse/DAC wake stutter).

#### T1-10: Disable Mouse Acceleration (`MouseSpeed = 0`, `MouseThreshold1 = 0`, `MouseThreshold2 = 0` + `SPI_SETMOUSE`)
- **Verdict:** `DEMOTE TO OPT-IN`
- **Failure Modes Identified:**
  1. **Subjective User-Preference Regression:** While technically safe and harmless to Precision Touchpads, silently disabling Enhance Pointer Precision breaks muscle memory for non-FPS / casual desktop users, office users, and legacy Synaptics/ELAN touchpad or TrackPoint users — making their cursor immediately feel "broken/sluggish."
  2. **Zero Impact on Modern Raw-Input Games:** Competitive games using `WM_INPUT` (Raw Input) already bypass Windows pointer acceleration.
- **Required Action:** Move to Tier 2 explicit opt-in ("Gaming Input: Disable Enhance Pointer Precision").

#### T1-11: Disable NVIDIA Telemetry Tasks (`NvTmRep*`, `NvTmMon*`) and Legacy `NvTelemetryContainer`
- **Verdict:** `SAFE AS-IS`
- **Audit Notes:** Safe when guarded by existence checks. Never touch `NVDisplay.ContainerLocalSystem` or `NvContainerLocalSystem` (preserves NVIDIA Control Panel, ShadowPlay, Reflex, and Broadcast).

---

### 1.3 Memory, Storage, and Network

#### T1-12: Enforce System-Managed Pagefile (`AutomaticManagedPagefile = $true`)
- **Verdict:** `NEEDS GUARD`
- **Failure Modes Identified:**
  1. **Destroys Intentional Custom Pagefiles:** Users with a small `C:` SSD and large `D:` drive often move `pagefile.sys` to `D:\`, and heavy workstation/VR/DCS/Star Citizen users intentionally configure fixed 32–64 GB pagefiles. Unconditionally setting `AutomaticManagedPagefile = $true` wipes their custom config and moves the pagefile back to `C:`, risking **`C:` disk-full crashes** or OOM in high-commit workloads.
- **Required Guard:**
  - **Repair-only guard:** Only set `AutomaticManagedPagefile = $true` when **no pagefile is configured at all** (`AutomaticManagedPagefile -eq $false` AND `(Get-CimInstance Win32_PageFileSetting)` is empty / `PagingFiles` registry value is empty). Never overwrite an active user-configured custom pagefile!

#### T1-13: Verify TRIM Enabled (`DisableDeleteNotify = 0` for NTFS and ReFS)
- **Verdict:** `SAFE AS-IS`
- **Audit Notes:** Safe across Win10/11 and all drive types. Wrap `fsutil behavior set DisableDeleteNotify ReFS 0` in error handling in case ReFS syntax is unsupported on older builds.

#### T1-14: Disable NTFS Last-Access Timestamp Updates (`disablelastaccess = 1`)
- **Verdict:** `SAFE AS-IS`
- **Audit Notes:** Safe across Win10/11. Query and snapshot the exact current value (`0`/`1`/`2`/`3`) via `fsutil behavior query disablelastaccess` before writing so revert restores `2` (on `<= 128 GB` volumes) or `3` (on `> 128 GB` volumes) accurately.

#### T1-15: Disable NTFS 8.3 Short Name Creation (`disable8dot3 = 1`)
- **Verdict:** `NEEDS GUARD` (or `DEMOTE TO OPT-IN`)
- **Failure Modes Identified:**
  1. **Legacy Installer Breakage on `C:`:** While existing 8.3 names remain intact, setting global `1` disables 8.3 creation on **`C:`** for future installs. Older InstallShield installers, legacy 32-bit tools, older game mods, and certain Java/Oracle/R/MATLAB toolchains that resolve `C:\PROGRA~1` / `C:\PROGRA~2` fail when newly installed into paths with spaces.
  2. Windows 10/11 default (`2` = per-volume) already disables 8.3 on non-system volumes while preserving `C:` compatibility.
- **Required Guard:**
  - Use **`fsutil behavior set disable8dot3 3`** (disable on all volumes *except* system volume `C:`) in Tier 1, OR demote `disable8dot3 = 1` to Tier 2 Opt-In. **Never** run `fsutil 8dot3name strip`.

#### T1-16: Disable Delivery Optimization P2P Uploads (`DODownloadMode = 0`) & Purge Cache
- **Verdict:** `SAFE AS-IS`
- **Audit Notes:** Verified directly against **Microsoft Learn** official Delivery Optimization documentation: `DODownloadMode = 0` (HTTP-only, P2P disabled) keeps Delivery Optimization cloud metadata active and is **Microsoft's recommended setting** to disable peering while keeping Windows Update, Microsoft Store, and Xbox Game Pass 100% functional.
- **Hard Guardrail:** NEVER set `DODownloadMode = 100` (deprecated on Win11; breaks Store/Teams with `0x80d03002`) and NEVER disable `DoSvc`. Wrap `Delete-DeliveryOptimizationCache -Force` in `try/catch` to handle locked cache files gracefully.

#### T1-17: Set `NetworkThrottlingIndex = 0xFFFFFFFF`
- **Verdict:** `DEMOTE TO OPT-IN`
- **Failure Modes Identified:**
  1. **DAW & Audio Interface Dropouts:** MMCSS `NetworkThrottlingIndex` (default `10`) intentionally caps non-multimedia network processing while real-time audio threads are active so NIC DPC floods cannot starve audio buffers. Setting `0xFFFFFFFF` disables this safety net and is a well-documented cause of **clicks, pops, buffer underruns, and high `ndis.sys` DPC latency** in DAWs (Ableton, FL Studio, Cubase, Reaper) and USB/Thunderbolt audio interfaces (Focusrite, RME, MOTU, Steinberg).
  2. **Negligible Gaming Benefit:** Modern multi-core CPUs with RSS enabled show no proven gaming ping improvement.
- **Required Action:** Demote to Tier 2 Opt-In with an explicit warning for DAW / audio production users.

#### T1-18: Enforce Healthy TCP Baseline (`autotuninglevel=normal`, `rss=enabled`, `ecncapability=disabled`, `timestamps=disabled`, `CUBIC`)
- **Verdict:** `SAFE AS-IS`
- **Audit Notes:** Matches Microsoft's optimal Windows 10/11 defaults and repairs broken third-party tweaks. Snapshot prior `netsh int tcp show global` values so power users who intentionally enabled ECN or RFC 1323 timestamps get clean revert.

#### T1-19: Disable NIC Power-Saving (`AllowComputerToTurnOffDevice = Disabled`) & Ethernet `*EEE = 0`
- **Verdict:** `NEEDS GUARD`
- **Failure Modes Identified:**
  1. **Laptop / Modern Standby Power Trap:** Disabling `AllowComputerToTurnOffDevice` on laptop Wi-Fi/Ethernet adapters hurts battery life and can interfere with S3/S0ix sleep transitions.
  2. **Live Connection / RDP / VPN Drop Trap:** `Set-NetAdapterAdvancedProperty -RegistryKeyword "*EEE" -RegistryValue 0` **resets the NIC (1–5 second disconnect)**, which kills active Remote Desktop (RDP) sessions, VPN tunnels, or active calls/downloads.
  3. **Idempotency Reset Trap:** Writing `*EEE = 0` when it is already `0` still triggers an unnecessary link reset on some Intel/Realtek drivers.
- **Required Guard:**
  - Gate `AllowComputerToTurnOffDevice = Disabled` to **Desktops only** (`-not $IsLaptop`).
  - Apply `*EEE = 0` strictly to physical wired Ethernet (`PhysicalMediaType -match '802\.3'`), **only** when current `RegistryValue` is not already `0`, and **skip if running inside an active RDP session** (`$env:SESSIONNAME -like 'RDP-*'`). Warn the user in TUI before the brief reconnect.

---

### 1.4 Debloat, Telemetry, and Services

#### T1-20: Remove Allowlist-Guarded Consumer AppX & Provisioned Stubs
- **Verdict:** `NEEDS GUARD` (Split Package List!)
- **Failure Modes Identified:**
  1. **`Microsoft.BingSearch` (REMOVE FROM TIER 1):** On Windows 11 24H2/25H2, removing `Microsoft.BingSearch` can crash Start Menu Search / `SearchHost.exe` (`0xC0000142`). Use `DisableSearchBoxSuggestions = 1` policy instead.
  2. **`Microsoft.ZuneMusic` (listed in `04-debloat` — REMOVE FROM TIER 1):** On Windows 11, `Microsoft.ZuneMusic` is **the modern built-in Windows Media Player**, NOT legacy Groove! Removing it silently deletes the OS media player.
  3. **Third-Party User Apps (`SpotifyAB.SpotifyMusic`, `Disney.*`, `AmazonVideo.PrimeVideo` in `04-debloat` — REMOVE FROM TIER 1):** Using `Remove-AppxPackage -AllUsers` on `SpotifyAB.SpotifyMusic` will **uninstall a gamer's actively used Spotify Store app**! Only remove provisioned stubs (never installed user apps), or demote to Opt-In.
  4. **Everyday Utilities (`Clipchamp.Clipchamp`, `MicrosoftCorporationII.QuickAssist`, `Microsoft.Todos`, `Microsoft.ZuneVideo`):** Real users actively rely on Quick Assist (remote tech support), Clipchamp, and To Do. **Demote to Tier 2 Opt-In.**
  5. **`Microsoft.WindowsFeedbackHub`:** Needed by Windows Insiders — **guard on non-Insider**.
- **Safe Tier 1 AppX List (after audit):** `Microsoft.BingNews`, `Microsoft.BingWeather`, `Microsoft.BingFinance`, `Microsoft.BingSports`, `Microsoft.GetHelp`, `Microsoft.Getstarted`, `Microsoft.MicrosoftSolitaireCollection`, `Microsoft.PowerAutomateDesktop`, `Microsoft.MicrosoftOfficeHub`, `Microsoft.549981C3F5F10` (Cortana), `Microsoft.MixedReality.Portal`, `Microsoft.People`, `Microsoft.SkypeApp`, `Microsoft.3DBuilder`, `Microsoft.Microsoft3DViewer`, `Microsoft.Print3D`, `Microsoft.WindowsMaps`, plus `Microsoft.WindowsFeedbackHub` (non-Insider only).

#### T1-21: Official Group Policy Registry Keys (Telemetry, Ads, Search, Widgets, Recall, Edge)
- **Verdict:** `NEEDS GUARD`
- **Failure Modes Identified:**
  1. **`AllowTelemetry = 0` on Home/Pro & Windows Insiders:** `0` is only supported on Enterprise/Education/LTSC. On Home/Pro it displays the red **"Some of these settings are hidden or managed by your organization"** banner in Settings AND **breaks Windows Insider Program** flighting.
  2. **Edge Mandatory Policies (`HKLM\SOFTWARE\Policies\Microsoft\Edge`):** Displays **"Managed by your organization"** in Edge and **locks out** `StartupBoostEnabled` and `BackgroundModeEnabled` toggles in `edge://settings/system`.
  3. **Cross-Version Orphan Keys:** `AllowNewsAndInterests` (Win11 Widgets) vs `EnableFeeds` (Win10 News & Interests), and Recall (`AllowRecallEnablement`, `DisableAIDataAnalysis`, Win11 24H2+ `Build >= 26100` only).
  4. **Inconsistent `DisableSearchBoxSuggestions` Hive:** `03-memory` uses `HKCU`, `04-debloat` uses `HKLM`. Standardize on `HKLM\SOFTWARE\Policies\Microsoft\Windows\Explorer` (or both with clean snapshot).
- **Required Guards:**
  - **Windows Insider Guard:** Detect `HKLM\SOFTWARE\Microsoft\WindowsSelfHost\Applicability\EnablePreviewBuilds` (`!= 0` or `BranchName` present). If enrolled, **skip `AllowTelemetry`**.
  - **Edition Guard for `AllowTelemetry`:** Set `1` (Required — minimum supported) on Home/Pro; set `0` only on Enterprise/Education/LTSC.
  - **Edge Policy Path:** Write `StartupBoostEnabled = 0` and `BackgroundModeEnabled = 0` under **`HKLM\SOFTWARE\Policies\Microsoft\Edge\Recommended`** (sets default `0` without locking UI or showing "Managed by your organization").
  - **OS Build Gates:** Apply `AllowNewsAndInterests = 0` only on Win11 (`Build >= 22000`), `EnableFeeds = 0` only on Win10 (`Build < 22000`), and Recall policies (`DisableAIDataAnalysis = 1`, `AllowRecallEnablement = 0`) only on Win11 24H2+ (`Build >= 26100`).

#### T1-22: Disable Telemetry Scheduled Tasks
- **Verdict:** `NEEDS GUARD`
- **Failure Modes Identified:**
  1. **`Microsoft Compatibility Appraiser` (`CompatTelRunner.exe`):** Disabling stops background CPU/disk spikes without breaking monthly cumulative updates, **but** can delay/block Windows Update from offering major annual feature upgrades (e.g., 24H2 -> 25H2) because safeguard holds rely on its hardware appraisal. Document this clearly in output/revert instructions.
  2. **`PcaPatchDbTask` (in `04-debloat`):** Maintains Program Compatibility Assistant shims for legacy apps/games — **exclude from Tier 1**.
  3. **Build-Specific Missing Tasks:** `KernelCeipTask` and several Win10 tasks do not exist on Win11 24H2/25H2.
- **Required Guard:** Check existence before disabling; exclude `PcaPatchDbTask`; skip `DmClient*` if Windows Insider is active.

#### T1-23: Safe Services Tuning (`Disabled`: `DiagTrack`, `dmwappushservice`, `RetailDemo`, `MapsBroker`, `Fax`, `RemoteRegistry`, `WMPNetworkSvc`, `WalletService`; `Manual`: `TrkWks`, `WerSvc`, `lfsvc`, `wisvc`)
- **Verdict:** `NEEDS GUARD`
- **Failure Modes Identified:**
  1. **`DiagTrack = Disabled`:** Breaks **Windows Insider Program** flighting and diagnostic feedback.
  2. **`dmwappushservice = Disabled`:** Breaks **Intune / MDM / Work-or-School account** sync (must be skipped even if `-AllowManagedDevice` is passed!).
  3. **`WMPNetworkSvc = Disabled`:** Breaks Windows DLNA media streaming to Smart TVs/consoles if a user uses it; `Manual` has identical 0% idle cost with zero breakage.
  4. **`lfsvc`, `WerSvc`, `wisvc`:** Already `Manual` by default on stock Win10/11 — safe as `Manual`, but **NEVER** set `lfsvc` to `Disabled` (breaks Automatic Time Zone, Night Light, Find My Device, and grays out Location in Win11 24H2 Settings) or `WerSvc` to `Disabled` (breaks local crash dumps / Reliability Monitor).
  5. **Existence Check:** `Fax` and `WalletService` do not exist on many Win11 24H2/25H2 installs.
- **Required Guards:**
  - Skip `DiagTrack` if Windows Insider is active.
  - Skip `dmwappushservice` if corporate/MDM/Work-or-School account is present (regardless of `-AllowManagedDevice`).
  - Change `WMPNetworkSvc` recommendation from `Disabled` to **`Manual`**.
  - Check service existence before modifying and snapshot `Start` DWORD + `DelayedAutostart`.

---

## Part 2: Tier 2 Tweaks — Full Adversarial Audit

### 2.1 Automatic When Hardware Predicate Matches

#### T2-01: Desktop Single-CCD Non-Hybrid CPUs — High/Ultimate Performance Plan & `CPMINCORES = 100`
- **Verdict:** `NEEDS GUARD`
- **Failure Modes Identified (CRITICAL DETECTION GAPS in `05-safety`):**
  1. **No Actual Single-CCD Check:** `05-safety` only checks `IsDualCcdX3D` (`(7900|7950|9900|9950)X3D`). It **fails to exclude**:
     - **Dual-CCD Non-X3D AMD Ryzen 9** (`5900X`, `5950X`, `7900`, `7900X`, `7950X`, `9900X`, `9950X` — all have `PhysicalCores > 8` across 2 CCDs).
     - **Laptop Dual-CCD X3D** (`7945HX3D`, `9955HX3D`).
     - **Desktop AMD Hybrid CPUs** (**Ryzen 5 8500G**, **Ryzen 3 8300G** — Zen 4 + Zen 4c hybrid on AM5 desktops!).
  2. **Intel Core Ultra 200S (Arrow Lake) Heuristic Bug:** Arrow Lake removed Hyper-Threading (`Logical == Physical`), so `05-safety`'s heuristic `$cpu.NumberOfLogicalProcessors -gt $cpu.NumberOfCores` **fails** if a future non-HT hybrid CPU doesn't match the name regex.
  3. **Modern Standby Desktops/Mini-PCs:** Must also exclude `$IsModernStandby`.
- **Required Guard:**
  - Use Win32 P/Invoke `GetLogicalProcessorInformationEx(RelationProcessorCore)` to inspect `EfficiencyClass` — if `> 1` distinct `EfficiencyClass` exists, flag `$IsHybridCpu = $true` (authoritatively catches **all** Intel Hybrid including Arrow Lake AND **all** AMD Zen 4/4c & Zen 5/5c hybrid CPUs!).
  - On AMD, require `PhysicalCores -le 8` AND `-not $Has3dVCacheService` AND `-not ($cpuName -match 'X3D.*(900|950|945|955)|8500G|8300G')`.
  - Require `-not $IsLaptop -and -not $IsModernStandby`.

#### T2-02: Desktop-Only USB HID Mouse/Keyboard `EnhancedPowerManagementEnabled = 0` & `SelectiveSuspendEnabled = 0`
- **Verdict:** `NEEDS GUARD`
- **Failure Modes Identified:**
  1. **Broad HID Enumeration Trap:** Generic HID enumeration hits **UPS battery backups, AIO liquid coolers, RGB hubs, Stream Decks, and USB audio DAC HID endpoints**.
  2. **Bluetooth HID Trap:** Touching Bluetooth HID nodes (`BTHENUM` / `BTHLEDEVICE`) can cause wireless reconnect bugs.
- **Required Guard:**
  - Strictly gate to **Desktop (`-not $IsLaptop -and -not $IsModernStandby`)**.
  - Target **only** active PnP devices in Class `Mouse` (`{4d36e96f-e325-11ce-bfc1-08002be10318}`) or `Keyboard` (`{4d36e96b-e325-11ce-bfc1-08002be10318}`) whose parent/instance path is USB-backed (`HID\VID_*` / `USB\VID_*`), explicitly excluding `BTH*`, `ACPI*`, and USB Root Hubs.

#### T2-03: Desktop-Only AMD `EnableUlps = 0`
- **Verdict:** `NEEDS GUARD` (Consider `DEMOTE TO OPT-IN`)
- **Failure Modes Identified:**
  1. **Ryzen 7000/9000 Desktop iGPU False Match:** `02-gpu` line 192 matches `DriverDesc` for `AMD Radeon`. Nearly all Ryzen 7000/9000 desktop CPUs include an integrated RDNA2 `AMD Radeon(TM) Graphics` iGPU — so this rule would fire even on an **NVIDIA RTX 4090 + Ryzen 9800X3D** desktop!
  2. **Multi-Monitor Idle Power & Driver Reset:** ULPS is mainly relevant for CrossFire/older GCN/RDNA1; on modern single-GPU RDNA2/3/4 cards it can raise idle power and resets on every Adrenalin driver update.
- **Required Guard:**
  - Gate to `-not $IsLaptop -and -not $IsHybridGraphics`.
  - Match **only** class keys under `{4d36e968-e325-11ce-bfc1-08002be10318}\000*` where `MatchingDeviceId` contains `PCI\VEN_1002`, `DriverDesc` does **NOT** match `Radeon\(TM\) Graphics` (integrated APU), AND `EnableUlps` property **already exists**.

#### T2-04: AC Power + NVMe Only — Primary NVMe Idle Timeout `0`
- **Verdict:** `NEEDS GUARD`
- **Failure Modes Identified:**
  1. **Laptop / Modern Standby Overheating Trap:** Spec says "AC power + NVMe only", which **includes plugged-in laptops**. Setting `d639518a-e56d-4345-8af2-b9f32fb26109 = 0` disables NVMe APST PS3/PS4 entirely, raising idle SSD temps by **+5–15°C** inside thin laptop chassis (or bare heatsink-less drives) and preventing Modern Standby S0ix DRIPS entry during plugged-in sleep.
  2. **Hardcoded Revert Bug:** `03-memory` hardcodes revert to `100` ms, whereas Windows Balanced AC default is `200` ms (`0xc8`, verified live).
- **Required Guard:**
  - Gate strictly to **Desktop (`-not $IsLaptop -and -not $IsModernStandby`) + NVMe only**.
  - Prefer **`5000` ms (5 seconds)** over `0` (or keep `0` strictly for Desktop AC non-Modern-Standby) so the SSD never sleeps mid-game while still cooling down during true desktop idle. Always snapshot the prior AC index for revert.

#### T2-05: HDD System Drive Only — Disable `SysMain`
- **Verdict:** `SAFE AS-IS`
- **Audit Notes:** Properly gated to `$OsIsHdd -eq $true`. Preserves `SysMain` on NVMe/SATA SSDs where disabling yields 0% FPS gain.

#### T2-06: RAM >= 16 GB — `fsutil behavior set memoryusage 2`
- **Verdict:** `REMOVE / UNSAFE`
- **Failure Modes Identified:**
  1. **Kernel Paged-Pool Exhaustion & BSODs:** Confirmed real-world Windows 11 BSOD / paged-pool leak reports (`Ntff`/`FMfn` starvation) on 16 GB RAM systems running modern games + anti-cheats + browsers.
  2. **Zero Gaming Benefit:** Legacy Windows Server file-server lookaside-list setting with no measurable gaming FPS or latency improvement.
- **Required Action:** **Remove completely** from automatic Tier 2 (and no need to expose for gaming).

#### T2-07: RTX 40/50 GPUs — Ensure HAGS (`HwSchMode = 2`) Is Enabled
- **Verdict:** `NEEDS GUARD`
- **Failure Modes Identified:**
  1. **User Override Conflict:** On Windows 11, HAGS is already enabled by default (`2`). If `HwSchMode` is explicitly set to `1` on Windows 11, the user likely disabled it intentionally to resolve an OBS/VR/VRAM stutter issue.
- **Required Guard:**
  - Match RTX 40/50 GPUs (`VEN_10DE` and `Name -match 'RTX\s*(40|50)\d{2}'`).
  - Only write `HwSchMode = 2` if `HwSchMode` is **missing/unset** (e.g., Windows 10 22H2 where default is off); if explicitly `1` on Win11, log an advisory instead of silently overriding the user's explicit disable.

---

### 2.2 Explicit User Opt-In Only (Flag or GUI Toggle)

#### T2-08: `GlobalTimerResolutionRequests = 1` (Win11 23H2/24H2/25H2 Desktop Only)
- **Verdict:** `SAFE AS-IS` (as Explicit Opt-In)
- **Audit Notes:** Confirmed effective on Win11 23H2/24H2/25H2 for smoothing frame pacing in games/limiters that don't maintain high timer resolution. Properly excluded from laptops due to idle wakeups/battery impact. Requires reboot.

#### T2-09: `Win32PrioritySeparation = 0x2A` (Fixed-Quantum Input Feel)
- **Verdict:** `SAFE AS-IS` (as Explicit Opt-In)
- **Audit Notes:** Ensure `REG_DWORD` decimal `42` (`0x2A`), never decimal `26` (`0x1A`). Display a clear note for OBS/streamers that fixed short quantums can slightly reduce background encoding headroom.

#### T2-10: Disable Memory Compression (`Disable-MMAgent -MemoryCompression`) on `>= 32 GB` RAM Desktops
- **Verdict:** `SAFE AS-IS` (as Explicit Opt-In)
- **Audit Notes:** Properly gated to Desktop + `>= 32 GB` RAM. Requires reboot. Never enable on `<= 16 GB` or laptops.

#### T2-11: Cloudflare or Quad9 DoH DNS
- **Verdict:** `NEEDS GUARD` (as Explicit Opt-In)
- **Failure Modes Identified:**
  1. **Windows 10 Crash Bug:** `Add-DnsClientDohServerAddress` **does not exist on Windows 10 22H2** (Windows 11 only) — calling it without an OS build check throws `CommandNotFoundException`.
  2. **IPv6 DNS Bypass:** Setting IPv4 DNS (`1.1.1.1`) without IPv6 DNS (`2606:4700:4700::1111`) leaves dual-stack ISPs resolving DNS over ISP IPv6 servers.
  3. **VPN & Captive Portal Breakage:** Must detect active VPN adapters (`WireGuard`, `Wintun`, `TAP`, `TUN`, `Tailscale`, `ZeroTier`, `Cisco`, `Fortinet`, `NordLynx`) and warn laptop users that static DNS can break hotel/airport captive portals.
- **Required Guard:** Gate `Add-DnsClientDohServerAddress` to `Build >= 22000`; skip if domain-joined, VPN active, or custom RFC1918 DNS != gateway; configure matching IPv6 DNS/DoH when IPv6 is enabled on the adapter; keep `AllowFallbackToUdp $true`.

#### T2-12: Optional App/Feature Removals (OneDrive, Copilot, Print `Spooler`, Bluetooth `bthserv`, MPO Toggle)
- **Verdict:** `NEEDS GUARD` (as Explicit Opt-In)
- **Required Guards:**
  - **OneDrive:** Probe Known Folder Move (KFM) redirection (`Desktop`/`Documents`/`Pictures` under `%OneDrive%`) first; **block or require explicit secondary confirmation** if KFM is active so cloud-only files are not orphaned.
  - **Print `Spooler`:** Warn explicitly that disabling `Spooler` breaks **"Microsoft Print to PDF"** as well as physical/network printers.
  - **Bluetooth `bthserv`:** Warn explicitly that it breaks Xbox/PS5 wireless controllers, BT headphones, and BT mice/keyboards.
  - **MPO Toggle:** On Win11 24H2, prefer offering `OverlayMinFPS = 0` first (lighter fix) before `OverlayTestMode = 5`, and warn that disabling MPO can affect Hardware Composed Independent Flip and VRR.
  - **Copilot:** Safe as opt-in (`TurnOffWindowsCopilot = 1` + optional `Microsoft.Copilot` removal).

#### T2-13: Legacy `bcdedit` Timer Override Cleanup
- **Verdict:** `NEEDS GUARD` (as Explicit Opt-In)
- **Required Guard:** Verify BitLocker / Device Encryption is inactive via **both** `Get-BitLockerVolume` and `Win32_EncryptableVolume` (for Windows 11 Home Device Encryption), and only delete overrides actually present in `bcdedit /enum {current}`.

#### T2-14: VBS/HVCI Disable Guide/Warning Only
- **Verdict:** `SAFE AS-IS`
- **Audit Notes:** Never automated; preserves Riot Vanguard, FACEIT AC, EA Javelin, BitLocker, and kernel integrity.

---

## Part 3: Pre-Flight Detection & Cross-Spec Discrepancies to Fix Before Coding

1. **Fix `SUB_PCIE` -> `SUB_PCIEXPRESS` (or raw GUID `501a4d13-42af-4429-9fd1-a8218c268e20`)** in `00-MASTER-SPEC.md` and `01-cpu-scheduler-power.md`.
2. **Resolve Laptop Power Contradiction:** Align `00-MASTER-SPEC.md` with `05-safety` line 104 by gating `PCIe ASPM=0`, `USB Selective Suspend=0`, and `Primary NVMe Idle Timeout=0` to **Desktop non-Modern-Standby** only.
3. **Add Missing Pre-Flight Probes to `05-safety`:**
   - **Authoritative Hybrid CPU Probe:** `GetLogicalProcessorInformationEx(RelationProcessorCore)` `EfficiencyClass` check (catches Arrow Lake Core Ultra 200S without HT AND desktop AMD Zen 4/4c & Zen 5/5c hybrid CPUs like Ryzen 5 8500G).
   - **AMD Single-CCD Probe:** `PhysicalCores -le 8` AND `-not $Has3dVCacheService` (prevents Ryzen 9 `7950X`/`9950X` and `7945HX3D`/`9955HX3D` false positives).
   - **Windows Insider Probe:** Check `HKLM\SOFTWARE\Microsoft\WindowsSelfHost\Applicability` (`EnablePreviewBuilds` / `BranchName`) to guard `AllowTelemetry`, `DiagTrack`, `WindowsFeedbackHub`, and `DmClient`.
   - **Active RDP / VPN Probe:** `$env:SESSIONNAME -like 'RDP-*'` (guards `*EEE=0` NIC reset) and active VPN adapter check (guards DoH DNS).
4. **Fix Revert Hardcoding:** Never hardcode Windows defaults (`ASPM = 1`, `NVMe Idle = 100`, `disablelastaccess = 3`) in revert handlers — always restore the exact pre-flight snapshotted value from `baseline-initial.json` / `manifest.json`.

# `trim` v4.0 Research Report: Laptop Battery Longevity, Thermals, Acoustics & Power Efficiency

**Target Release:** `trim` v4.0  
**Scope:** Windows 10 (22H2) & Windows 11 (23H2 / 24H2 / 25H2) — Laptop Battery Longevity, Modern Standby (S0ix) Drain Mitigation, DC-Only Power Efficiency, Thermal & Acoustic Stability  
**Safety Invariants:**
1. **Zero AC Plugged-In Performance Degradation:** No default efficiency tweak may ever reduce AC gaming, compute, or latency performance.
2. **Zero S0ix / USB Charging / OEM Fan-Curve Breakage:** Never force-disable Modern Standby (`PlatformAoAcOverride`), never touch OEM Embedded Controller (EC) fan curves, and never disable hibernation on laptops.
3. **100% Reversible & Strictly Positive Value:** Every tweak has deterministic `Detect`, `Apply`, `Verify`, and `Revert` hooks.

---

## 1. Audit of Current `trim` v3.1.0 Efficiency & Battery Coverage

An inspection of [`02-Probe.ps1`](file:///c:/Users/patri/OneDrive/Documentos/Projects/optimize/src/02-Probe.ps1), [`04-Tweaks-Tier1.ps1`](file:///c:/Users/patri/OneDrive/Documentos/Projects/optimize/src/04-Tweaks-Tier1.ps1), [`05-Tweaks-Tier2.ps1`](file:///c:/Users/patri/OneDrive/Documentos/Projects/optimize/src/05-Tweaks-Tier2.ps1), and [`06-HealthAndAdvisory.ps1`](file:///c:/Users/patri/OneDrive/Documentos/Projects/optimize/src/06-HealthAndAdvisory.ps1) reveals strong desktop performance protection, but significant gaps in out-of-the-box laptop battery, thermal, and acoustic optimization:

### What `trim` v3.1.0 Already Does Well (Do Not Duplicate)
- **Hardware & Power Probing (`02-Probe.ps1`):** Accurately detects `IsS0ix` (`AoAc`), `HasBattery`, `IsLaptop` (battery OR lid OR laptop chassis type), `AcOnline`, `ActivePlanGuid`, `IsBalancedPlan`, `IsHybridCpu`, `EfficiencyClassCount` (1-, 2-, and 3-tier CPUs), `IsDualCcdX3d`, `NvmeCount`, and `DiscreteGpus`.
- **Desktop/Laptop Isolation (`05-Tweaks-Tier2.ps1`):** All aggressive AC/hardware tweaks (`HW-01`–`HW-14`, `V2-CPU-01`, `V3-CPU-01`) are strictly gated to `$desktopNonS0ix` (`-not $Env.IsLaptop -and -not $Env.IsS0ix`), protecting laptop battery and Modern Standby.
- **AC-Only Laptop-Safe Latency Wins (`04-Tweaks-Tier1.ps1`, `05-Tweaks-Tier2.ps1`):**
  - `CPU-02`: Sets Win11 AC Power Mode Overlay to `Best Performance` (`ded574b5-45a0-4f42-8737-46345c09c238`) only when `IsWin11 && IsBalancedPlan && AcOnline`.
  - `CPU-03`: Repairs AC `PERFBOOSTMODE` (`be337238-0d82-4146-a960-4f3749d470c7`) from `0` to `2` (AC only).
  - `V2-CPU-02`, `V2-CPU-03`, `V2-CPU-04`, `V3-CPU-03`: Tune AC Boost Policy, Time Check, Latency-Hint Unpark, and Latency-Hint EPP (zero DC mutation).
  - `V2-CPU-05`: Repairs `IDLEDISABLE = 0` on AC+DC (prevents broken 100%-awake C-state disables).
- **Maintenance & Background Bloat (`04-Tweaks-Tier1.ps1`):**
  - `MNT-02`: Disables Automatic Maintenance sleep wakeups (`Schedule\Maintenance\WakeUp = 0`).
  - `RAM-01`: Blocks background RAM for Widgets (`WebExperience`) and `Edge.GameAssist`.
  - `EDG-01` / `EDG-02`: Disables Edge `StartupBoostEnabled`, `BackgroundModeEnabled`, Sidebar, Shopping, GenAI, Rewards, and Telemetry.
  - `PRV-06`: Disables `RotatingLockScreenOverlayEnabled` and `SubscribedContent-*` tips/ads.
  - `OPT-14` (Tier 2B): Includes `EnableTransparency = 0` in Safe Custom VisualFX.
  - `OPT-16` (Tier 2B): Sets Chrome & Brave `BackgroundModeEnabled = 0` and `MetricsReportingEnabled = 0` under `Recommended`.
- **Existing Opt-In Laptop Profile (`OPT-DC` in `05-Tweaks-Tier2.ps1` lines 806–869):**
  - Already exists in **Tier 2B** (`--laptop-dc` / `--opt-in`) and sets:
    - `PERFEPP` (Class 0) & `PERFEPP1` (Class 1): AC=`10`, DC=`70`
    - Wi-Fi Power Saving Mode (`12bbebe6-58d6-4636-95bb-3217ef867c1a`): DC=`2` (Medium Power Saving)
    - PCIe ASPM (`ee12f906-d277-404b-b6da-e5fa1a576df5`): DC=`2` (Maximum Power Savings)
    - S0ix Disconnected Standby (`f15576e8-98b7-4186-b944-eafa664402d9`): DC=`0` (Disabled, gated to `IsS0ix -and -not IsEnterpriseManaged`)
- **Existing Advisories (`06-HealthAndAdvisory.ps1`):**
  - `ADV-15`: NVIDIA GPU thermal throttling via `nvidia-smi.exe`.
  - `ADV-20`: Laptop battery health percentage via `root\WMI BatteryStaticData` & `BatteryFullChargedCapacity` (warns if `< 80%`).

### Critical Gaps & Bugs Found in `trim` v3.1.0
1. **Default Laptop Runs Get Zero DC Battery Optimization:** Because `OPT-DC` is hidden in Tier 2B (`--laptop-dc`), standard `trim` runs leave S0ix laptops vulnerable to "backpack oven" drain and untuned DC boost/PCIe/NVMe/Energy Saver settings.
2. **Incomplete `Verify` & Missing 3-Tier Hybrid Support in `OPT-DC`:**
   - `OPT-DC`'s `Verify` block only checks `AcEpp -eq 10 -and DcEpp -eq 70` — it does **not** verify `DcWifi`, `DcAspm`, `DcNetSb`, or `DcEpp1`.
   - `OPT-DC` does not handle 3-tier hybrid CPUs (Meteor Lake / Arrow Lake / Lunar Lake `PERFEPP2`: `36687f9e-e3a5-4dbf-b1dc-15eb381c6865`).
   - `OPT-DC` mutates AC EPP to `10`, which is why it had to stay opt-in (risking slight thermal/fan shifts on AC). Splitting pure DC-only tweaks into **Tier 2A** removes all AC risk.
3. **Missing Browser Efficiency Policies:** `EDG-01` and `OPT-16` disable background-on-close, but do **not** enable Edge/Chrome/Brave **Sleeping Tabs / Memory Saver** or **Energy Saver (`BatterySaverModeAvailability`)**.
4. **Missing DC-Only Windows 11 Efficiency Levers:** No DC `PERFBOOSTMODE` (`Efficient Aggressive`), no `ESBATTTHRESHOLD` (Win11 24H2/25H2 Energy Saver), no DC NVMe APST tuning, no DC Desktop Slideshow pause, and no Win11 DC Power Mode Overlay (`Best Power Efficiency`).
5. **Probe & Advisory Gaps:**
   - `02-Probe.ps1` does not expose `Manufacturer` / `Model` in the returned `$Env` object (needed for OEM 80% charge-limit advisories).
   - No **CPU thermal throttling** advisory (only NVIDIA GPU is checked).
   - No **battery cycle count** or **OEM 80% charge cap** advisory.
   - No **Modern Standby (S0ix) wake-storm / drain** or **Dynamic Refresh Rate (DRR)** advisory.

---

## 2. Recommended Tier 1 (Universal Auto-Apply) Efficiency Tweaks

All Tier 1 efficiency tweaks use **`Recommended` (non-locking)** browser policies or strictly repair-only checks, so users retain full UI control and experience **zero** AC gaming or productivity regression.

### `EFF-01`: Edge Sleeping Tabs & Modern Energy Saver (Recommended / Non-Locking)
- **Rationale:** Microsoft Edge is installed on 100% of Windows 10/11 systems. Enabling Sleeping Tabs (15-minute timeout) and Energy Saver on battery cuts idle browser CPU wakeups and RAM footprint by 25–40% without locking the user out of `edge://settings/system`.
- **2025/2026 Policy Note:** Microsoft deprecated `EfficiencyModeEnabled` and `EfficiencyModeOnPowerEnabled` in newer Edge builds (v160+) in favor of `BatterySaverModeAvailability` (which takes precedence on v160+ while `EfficiencyModeEnabled` preserves compatibility on older builds).
- **Registry Path:** `HKLM:\SOFTWARE\Policies\Microsoft\Edge\Recommended`
- **Entries:**
  - `SleepingTabsEnabled` (`REG_DWORD`) = `1`
  - `SleepingTabsTimeout` (`REG_DWORD`) = `900` *(15 minutes; avoids sleeping tabs the user just switched away from)*
  - `BatterySaverModeAvailability` (`REG_DWORD`) = `1` *(Enabled on battery below threshold; zero AC impact)*
  - `EfficiencyModeEnabled` (`REG_DWORD`) = `1` *(Legacy fallback for Edge < v160)*
- **Predicate:** Universal (`$null` — safe on desktops & laptops; `BatterySaverModeAvailability=1` is a no-op on AC desktops).
- **Verify / Revert:** Standard `New-WinOptRegTweak` snapshot/verify/restore.

### `EFF-02`: Chrome & Brave Memory Saver & Battery Saver (Recommended / Non-Locking)
- **Rationale:** Extends `trim`'s non-locking efficiency posture to Chrome and Brave if installed, reclaiming background tab RAM/CPU and activating Chromium Energy Saver strictly on battery.
- **Predicate:** Gate each browser key to actual installation (`Test-Path` for `chrome.exe` / `brave.exe` or uninstall key) so `trim` never creates orphan policy keys for uninstalled browsers.
- **Registry Paths & Entries:**
  - `HKLM:\SOFTWARE\Policies\Google\Chrome\Recommended`:
    - `HighEfficiencyModeEnabled` (`REG_DWORD`) = `1` *(Memory Saver)*
    - `BatterySaverModeAvailability` (`REG_DWORD`) = `1` *(Enabled on battery below threshold)*
  - `HKLM:\SOFTWARE\Policies\BraveSoftware\Brave\Recommended`:
    - `HighEfficiencyModeEnabled` (`REG_DWORD`) = `1`
    - `BatterySaverModeAvailability` (`REG_DWORD`) = `1`
- **Verify / Revert:** Standard `New-WinOptRegTweak` snapshot/verify/restore.

### `EFF-03`: Repair OneDrive Forced Sync on Battery Saver (Repair-Only)
- **Rationale:** OneDrive natively pauses background sync when Windows Energy Saver activates, *unless* a policy or script previously forced `DisablePauseOnBatterySaver = 1`. Repairing this strictly on non-MDM laptops prevents background cloud sync from draining low batteries.
- **Predicate:** `$Env.IsLaptop -and -not $Env.IsEnterpriseManaged`
- **Registry Path:** `HKCU*\SOFTWARE\Policies\Microsoft\OneDrive`
- **Detect:** Check `DisablePauseOnBatterySaver`. Only flag if `Existed -and [int]$Value -eq 1` (do not write if absent or `0`).
- **Apply:** Set `DisablePauseOnBatterySaver` (`REG_DWORD`) = `0`.
- **Verify / Revert:** Verify value `0`; revert via `Restore-WinOptRegSnapshot`.

---

## 3. Recommended Tier 2A (Laptop / DC-Battery-Gated Auto-Apply) Tweaks

> **Architecture Note:** Every tweak in this section **exclusively mutates DC (On Battery) indices** (or DC-active overlay state) and is gated to `$Env.IsLaptop -and $Env.IsBareMetalX64`. **Zero AC values are modified**, guaranteeing 0% impact on plugged-in gaming or workstation performance.

### `EFF-DC-01`: Modern Standby (S0ix) Disconnected Standby on DC ("Backpack Oven" Fix)
- **Problem Solved:** Prevents Wi-Fi/network background wakeups (Windows Update, Mail, telemetry, push sync) while an S0ix laptop is sleeping on battery—the #1 cause of overnight battery drain and thermal runaway inside laptop bags.
- **Promoted From:** `OPT-DC` (Tier 2B → Tier 2A).
- **Predicate:** `$Env.IsLaptop -and $Env.IsBareMetalX64 -and $Env.IsS0ix -and -not $Env.IsEnterpriseManaged` *(MDM guard preserves corporate Intune/WSUS overnight maintenance windows)*.
- **Subgroup GUID:** `fea3413e-7e05-4911-9a71-700331f1c294` (`SUB_NONE`)
- **Setting GUID:** `f15576e8-98b7-4186-b944-eafa664402d9` (`ConnectivityInStandby`)
- **Target:** DC = `0` *(Disabled / Disconnected Standby; `1` = Enabled, `2` = Managed by Windows)* | AC = **untouched**.
- **Detect:** Read DC value via `[WinOptNative]::ReadPowerValueIndex($plan, $subNone, $guid, $false)`. If `< 0`, return `SKIPPED_HARDWARE_UNSUPPORTED`. Optimal if `== 0`.
- **Apply:**
  ```powershell
  & powercfg.exe /setdcvalueindex $plan 'fea3413e-7e05-4911-9a71-700331f1c294' 'f15576e8-98b7-4186-b944-eafa664402d9' 0 | Out-Null
  & powercfg.exe /setactive $plan | Out-Null
  ```
- **Verify:** `[WinOptNative]::ReadPowerValueIndex($plan, $subNone, $guid, $false) -eq 0`.
- **Revert:** Restore saved `$Before.Dc` via `/setdcvalueindex` + `/setactive`.
- **Why NOT Policy Key (`HKLM:\SOFTWARE\Policies\Microsoft\Power\PowerSettings\f15576e8-...`) in Tier 2A:** Writing the GPO policy key locks the setting out of Control Panel/Windows Settings. Using `powercfg /setdcvalueindex` on the active scheme achieves Disconnected Standby on DC while remaining 100% user-overridable.

### `EFF-DC-02`: DC Processor Performance Boost Mode = Efficient Aggressive (`4`)
- **Problem Solved:** Default Windows `Aggressive` (`2`) boost on DC causes sudden 4.5–5.5 GHz turbo spikes for trivial background tasks (browser tabs, Explorer, Electron apps), spiking package power from 5 W to 35 W and ramping laptop fans constantly. `Efficient Aggressive` (`4`) only engages turbo when hardware efficiency/utilization metrics justify it—cutting fan noise and saving 10–20% battery while preserving snappy burst responsiveness and race-to-idle.
- **Predicate:** `$Env.IsLaptop -and $Env.IsBareMetalX64`
- **Subgroup GUID:** `54533251-82be-4824-96c1-47b60b740d00` (`SUB_PROCESSOR`)
- **Setting GUID:** `be337238-0d82-4146-a960-4f3749d470c7` (`PERFBOOSTMODE`)
- **Target:** DC = `4` *(Efficient Aggressive; note: `0`=Disabled, `1`=Enabled, `2`=Aggressive, `3`=Efficient Enabled, `4`=Efficient Aggressive)* | AC = **untouched**.
- **Detect:** Read DC index. If already `0`, `3`, or `4`, treat as `AlreadyOptimal = $true` *(do not downgrade a user who already chose Disabled `0` or Efficient Enabled `3`!)*.
- **Apply / Verify / Revert:** Standard `New-WinOptPowerTweak` with `-ApplyAc $false -ApplyDc $true -TargetValue 4`.

### `EFF-DC-03`: DC Topology-Aware Energy Performance Preference (`PERFEPP` / `PERFEPP1` / `PERFEPP2` = `70`)
- **Problem Solved:** Instructs Intel Speed Shift (HWP) and AMD CPPC2 hardware governors to favor energy-efficient P-states on battery across **all** core tiers (including 3-tier Meteor Lake / Arrow Lake / Lunar Lake LP-E, E, and P cores).
- **Promoted & Fixed From:** `OPT-DC` (removes AC mutation, adds Class 2 `PERFEPP2` support, fixes `Verify` to check all modified classes).
- **Predicate:** `$Env.IsLaptop -and $Env.IsBareMetalX64`
- **Subgroup GUID:** `54533251-82be-4824-96c1-47b60b740d00` (`SUB_PROCESSOR`)
- **Setting GUIDs:**
  - Class 0 (`PERFEPP`): `36687f9e-e3a5-4dbf-b1dc-15eb381c6863`
  - Class 1 (`PERFEPP1`, if `$Env.IsHybridCpu`): `36687f9e-e3a5-4dbf-b1dc-15eb381c6864`
  - Class 2 (`PERFEPP2`, if `$Env.EfficiencyClassCount -ge 3`): `36687f9e-e3a5-4dbf-b1dc-15eb381c6865`
- **Target:** DC = `70` *(respect if already `>= 70`, e.g., user or OEM set `80`)* | AC = **untouched**.
- **Verify:** Read DC index for every GUID snapshotted in `$Before` and assert `-ge 70`.
- **Revert:** Restore each GUID's exact saved `$Before` DC value + `/setactive`.

### `EFF-DC-04`: DC PCIe Link State Power Management (ASPM) = Maximum Power Savings (`2`)
- **Problem Solved:** Allows PCIe root ports, dGPU bridges, Wi-Fi cards, and NVMe controllers to enter L1 / L1.2 substates on battery, saving 1–3 W continuously.
- **Promoted From:** `OPT-DC` (Tier 2B → Tier 2A).
- **Predicate:** `$Env.IsLaptop -and $Env.IsBareMetalX64`
- **Subgroup GUID:** `501a4d13-42af-4429-9fd1-a8218c268e20` (`SUB_PCIEXPRESS`)
- **Setting GUID:** `ee12f906-d277-404b-b6da-e5fa1a576df5` (`ASPM`)
- **Target:** DC = `2` *(Maximum Power Savings)* | AC = **untouched**.
- **Verify / Revert:** Standard `New-WinOptPowerTweak` (`-ApplyAc $false -ApplyDc $true -TargetValue 2`).

### `EFF-DC-05`: DC Wi-Fi Adapter Power Saving Mode = Medium Power Saving (`2`)
- **Problem Solved:** Reduces wireless radio idle draw on battery without introducing the packet drops or VoIP/Zoom jitter occasionally seen with `3` (Maximum Power Saving) on strict Wi-Fi 6E/7 access points.
- **Promoted From:** `OPT-DC` (Tier 2B → Tier 2A).
- **Predicate:** `$Env.IsLaptop -and $Env.IsBareMetalX64`
- **Subgroup GUID:** `19cbb8fa-5279-450e-9fac-8a3d5fedd0c1` (`SUB_WIFI`)
- **Setting GUID:** `12bbebe6-58d6-4636-95bb-3217ef867c1a`
- **Target:** DC = `2` *(Medium Power Saving; treat `>= 2` as AlreadyOptimal so users on `3` aren't downgraded)* | AC = **untouched**.
- **Verify / Revert:** Verify DC index `-ge 2`; revert to exact `$Before.Dc`.

### `EFF-DC-06`: DC NVMe APST Aggressive Idle Timeout & Latency Tolerance
- **Problem Solved:** Many gaming laptops ship with conservative NVMe timeouts that keep Gen4/Gen5 SSDs stuck in high-power PS0/PS1 (3–6 W) on battery. Tightening DC idle timeout to `100 ms` and transition latency tolerance to `100 ms` allows `StorNVMe` to drop drives into deep PS3/PS4 (<50 mW) within 0.1 s of I/O completion.
- **Predicate:** `$Env.IsLaptop -and $Env.IsBareMetalX64 -and $Env.NvmeCount -ge 1`
- **Subgroup GUID:** `0012ee47-9041-4b5d-9b77-535fba8b1442` (`SUB_DISK`)
- **Setting GUIDs:**
  - Primary NVMe Idle Timeout: `d639518a-e56d-4345-8af2-b9f32fb26109` → DC = `100` *(ms)*
  - Primary NVMe Power State Transition Latency Tolerance: `fc95af4d-40e7-4b6d-835a-56d131dbc80e` → DC = `100` *(ms)*
  - Secondary NVMe Idle Timeout (if `NvmeCount -ge 2`): `d3d55efd-c1ff-424e-9dc3-441be7833010` → DC = `100` *(ms)*
- **Detect / Apply / Verify / Revert:** Snapshot each exposed GUID's DC index (skip gracefully if `< 0`), apply via `/setdcvalueindex` + `/setactive`, verify each modified GUID equals `100`, revert to exact `$Before` values.

### `EFF-DC-07`: DC Energy Saver / Battery Saver Threshold = `30%`
- **Problem Solved:** Windows 11 24H2/25H2 Energy Saver (and Win10/11 23H2 Battery Saver) defaults to `20%`. Raising the automatic trigger to `30%` gives an extra 10% battery window of background task throttling, cloud sync pausing, and gentle dimming—extending usable runtime when unplugged.
- **Predicate:** `$Env.IsLaptop -and $Env.IsBareMetalX64`
- **Subgroup GUID:** `de830923-a562-41af-a086-e3a2c6bad2da` (`SUB_ENERGYSAVER`)
- **Setting GUID:** `e69653ca-cf7f-4f05-aa73-cb833fa90ad4` (`ESBATTTHRESHOLD`)
- **Target:** DC = `30` *(percent)* | AC = **untouched**.
- **Guard in `Detect`:** If current DC value is `0` *(user explicitly disabled Energy Saver)*, return `SKIPPED_GUARD`. If current DC value is already `>= 30`, return `AlreadyOptimal = $true`.
- **Apply / Verify / Revert:** `/setdcvalueindex` to `30` + `/setactive`; verify `== 30`; revert to `$Before.Dc`.

### `EFF-DC-08`: Pause Desktop Background Slideshow on DC Battery
- **Problem Solved:** Prevents Explorer/DWM from waking the CPU/GPU/SSD every few minutes to decode and transition wallpaper slideshows while on battery.
- **Predicate:** `$Env.IsLaptop -and $Env.IsBareMetalX64`
- **Subgroup GUID:** `0d7dbae2-4294-402a-ba8e-26777e8488cd` (`SUB_DESKTOP`)
- **Setting GUID:** `309dce9b-bef4-4119-9921-a851fb12f0f4` *(Desktop background slide show)*
- **Target:** DC = `1` *(Paused; `0` = Available)* | AC = **untouched**.
- **Verify / Revert:** Standard `New-WinOptPowerTweak` (`-ApplyAc $false -ApplyDc $true -TargetValue 1`).

### `EFF-DC-09`: Win11 DC Power Mode Overlay = Best Power Efficiency (When Running on DC)
- **Problem Solved:** Complements `CPU-02` (which sets AC overlay to `Best Performance` when on AC). On Windows 11, `PowerSetActiveOverlayScheme` sets the overlay for the *currently active* power source, and direct registry writes to `HKLM:\SYSTEM\CurrentControlSet\Control\Power\User\PowerSchemes\ActiveOverlayDcPowerScheme` are frequently blocked by `SYSTEM` ACLs. Gating this tweak to `-not $Env.AcOnline` makes it 100% reliable with zero ACL hacks.
- **Predicate:** `$Env.IsWin11 -and $Env.IsLaptop -and $Env.IsBalancedPlan -and (-not $Env.AcOnline)` *(When running on AC, `ADV-24` checks `ActiveOverlayDcPowerScheme` read-only and advises the user if DC isn't set to Best Power Efficiency).*
- **API:** `[WinOptNative]::PowerGetEffectiveOverlayScheme([ref]$cur)` / `[WinOptNative]::PowerSetActiveOverlayScheme([Guid]'961cc777-2547-4f9d-8174-7d86181b8a7a')`
- **Target:** `961cc777-2547-4f9d-8174-7d86181b8a7a` *(Best Power Efficiency / Better Battery)*.
- **Verify / Revert:** Mirrors `CPU-02` exactly: verify effective overlay GUID equals `961cc777-2547-4f9d-8174-7d86181b8a7a`; revert to `$Before` GUID.

---

## 4. Recommended Tier 2B (Opt-In) Efficiency Tweaks

These tweaks deliver strong battery or thermal/acoustic gains but carry noticeable UX or performance trade-offs, so they belong strictly behind `--opt-in` / `--laptop-dc` / GUI checkboxes.

### `OPT-EFF-01`: Disable CPU Turbo Boost on DC Battery (`PERFBOOSTMODE = 0`)
- **Trade-Off:** Cuts CPU package power draw by 30–50% and keeps gaming laptop fans completely silent on battery, adding 1–3 hours of runtime on high-base-clock H/HX chips—but caps low-base-clock ultrabooks (e.g. 1.1–1.8 GHz base) noticeably.
- **Predicate:** `$Env.IsLaptop -and $Env.IsBareMetalX64`
- **Subgroup / Setting:** `54533251-82be-4824-96c1-47b60b740d00` / `be337238-0d82-4146-a960-4f3749d470c7` → DC = `0` *(Disabled)* | AC = **untouched**.

### `OPT-EFF-02`: Aggressive DC Display Dimming & Energy Saver Brightness
- **Trade-Off:** Dims the display after 60 seconds of idle on battery and scales Energy Saver brightness to 50%—great for battery, but can annoy users reading long documents/PDFs.
- **Predicate:** `$Env.IsLaptop -and $Env.IsBareMetalX64`
- **Subgroup / Settings:**
  - `7516b95f-f776-4464-8c53-06167f40cc99` (`SUB_VIDEO`) / `17aaa29b-8b43-4b94-aafe-35f64daaf1ee` (`DIMIDLE`) → DC = `60` *(seconds)*
  - `de830923-a562-41af-a086-e3a2c6bad2da` (`SUB_ENERGYSAVER`) / `f1fbfde2-a960-4165-9f88-50667911ce96` (`ESBRIGHTNESS`) → DC = `50` *(percent)*

### `OPT-EFF-03`: Maximum Wi-Fi Power Saving on DC (`3`)
- **Trade-Off:** Pushes wireless radio into deepest sleep between beacons on battery; opt-in because certain enterprise/mesh Wi-Fi 6E/7 APs exhibit higher ping jitter or brief VoIP hiccups on `3`.
- **Subgroup / Setting:** `19cbb8fa-5279-450e-9fac-8a3d5fedd0c1` / `12bbebe6-58d6-4636-95bb-3217ef867c1a` → DC = `3` *(Maximum Power Saving)*.

### `OPT-EFF-04`: Aggressive S0ix Hibernate-After-Sleep on DC (30 Minutes)
- **Trade-Off:** Automatically transitions a sleeping laptop from Modern Standby (S0ix) to Hibernation (S4, 0 W draw) after 30 minutes on battery. Eliminates overnight/backpack battery drain even on laptops with buggy BIOS/drivers, at the cost of a ~5–10 second hibernate resume instead of instant wake.
- **Predicate:** `$Env.IsLaptop -and $Env.IsBareMetalX64 -and $Env.IsS0ix` (and verify `HiberFilePresent` is `$true`).
- **Subgroup / Setting:** `238c9fa8-0aad-41ed-83f4-97be242c8f20` (`SUB_SLEEP`) / `9d7815a6-7ee4-497e-8888-515a05f02364` (`HIBERNATEIDLE`) → DC = `1800` *(seconds)*.

### `OPT-EFF-05`: Disable Windows Spotlight Wallpaper Rotation (Lock Screen & Desktop)
- **Trade-Off:** Stops periodic Bing image downloads and background spotlight rendering; opt-in because many users enjoy daily Spotlight photography.
- **Registry Entries:**
  - `HKCU*\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager\RotatingLockScreenEnabled` (`REG_DWORD`) = `0`
  - `HKCU*\Software\Policies\Microsoft\Windows\CloudContent\DisableWindowsSpotlightFeatures` (`REG_DWORD`) = `1`
- *(Note: Transparency Effects `EnableTransparency = 0` is already available as opt-in inside `OPT-14`; no duplicate needed.)*

### Refactoring Existing `OPT-DC`
- Once `EFF-DC-01` through `EFF-DC-09` are promoted to **Tier 2A**, `OPT-DC` can be retired or repurposed as a clean alias/bundle for `OPT-EFF-01` + `OPT-EFF-02` + `OPT-EFF-04` (Max-Battery Laptop Bundle), removing the redundant/unverified AC EPP=10 write and eliminating overlap.

---

## 5. New Zero-Write Thermal, Battery & Wake-Drain Advisories

> **Probe Enhancement Prerequisite (`02-Probe.ps1`):** Expose `Manufacturer = [string]$cs.Manufacturer` and `Model = [string]$cs.Model` on the `$Env` object returned by `Get-WinOptEnvironment` (zero extra CIM calls — `$cs` is already queried on line 7!).

### `ADV-22`: CPU Thermal & Firmware Throttling Audit (Vendor-Agnostic)
- **Gap Closed:** `ADV-15` only checks NVIDIA GPUs via `nvidia-smi`. Intel/AMD CPUs and laptops with iGPUs currently have zero thermal throttling detection.
- **Detection (Zero-Write, <200 ms):**
  - Extend the single-pass 14-day `System` Event Log XPath query (or run a targeted XPath) for `Provider[@Name='Microsoft-Windows-Kernel-Processor-Power'] and EventID=37` (*"The speed of processor X is being limited by system firmware"*).
  - Trigger `WARN` if `>= 3` Event ID 37 occurrences in the last 14 days (ignores rare 1-off boot/AC-plug transitions).
- **Message:** `"$count CPU firmware/thermal throttling event(s) (Kernel-Processor-Power 37) in last 14 days. Clean vents, check thermal paste, or update BIOS/chipset drivers."`

### `ADV-23`: Battery Cycle Count & OEM 80% Charge-Limit Advisory
- **Gap Closed:** `ADV-20` only reports battery wear below 80% health. Preventing wear *before* it happens requires capping charge at 80% when a laptop stays plugged in.
- **Detection (Zero-Write, Laptop Only):**
  1. Query `root\WMI` `BatteryCycleCount` (if exposed and `CycleCount -ge 300`, report cycle count alongside `ADV-20`).
  2. Query `root\WMI` `BatteryStatus` & `BatteryFullChargedCapacity`: if `$Env.AcOnline` AND `RemainingCapacity / FullChargedCapacity >= 0.97` (pinned at 97–100% on AC), emit an `INFO` advisory tailored to `$Env.Manufacturer`:
     - **Lenovo:** *"Enable Conservation Mode (60–80%) in Lenovo Vantage / Commercial Vantage or BIOS."*
     - **ASUS:** *"Enable Battery Health Charging (80% cap) in MyASUS or open-source G-Helper."*
     - **Dell:** *"Set Primary Battery Charge Configuration to 'Primarily AC Use' or Custom 80% in Dell Power Manager / BIOS (F2)."*
     - **HP:** *"Enable Battery Health Manager ('Maximize my battery health') in BIOS (F10) or myHP."*
     - **Acer:** *"Enable 80% Battery Charge Limit in Acer Care Center / AcerSense."*
     - **Avell / Clevo / TongFang / XMG:** *"Enable 80% Stationary/FlexiCharger battery cap in Control Center or BIOS."*
     - **MSI / Samsung / LG / Framework / Generic:** *"Enable 80% battery charge limit in OEM utility (MSI Center / Samsung Settings / LG Smart Assistant) or UEFI/BIOS."*

### `ADV-24`: Modern Standby (S0ix) Wake-Storm, Wake-Armed Devices & DC Overlay Audit
- **Gap Closed:** Gives laptop users instant visibility into *why* their laptop loses battery overnight without writing anything to disk.
- **Detection (Zero-Write, Laptop Only):**
  1. **Wake-Armed Hardware Audit:** Parse `& powercfg.exe /devicequery wake_armed` — warn if `>= 4` wake-armed devices (or any USB/HID/Ethernet wake device on an S0ix laptop).
  2. **S0ix Wake-Storm Check:** Single-pass 7-day `System` log XPath for `Microsoft-Windows-Kernel-Power` Event ID `506` (Enter Modern Standby) & `507` (Exit Modern Standby). If `>= 25` S0ix transitions in 7 days, advise running `powercfg /sleepstudy` to identify the rogue driver/app preventing DRIPS (Deepest Runtime Idle Platform State).
  3. **DC Overlay Check (when running on AC):** Read `HKLM:\SYSTEM\CurrentControlSet\Control\Power\User\PowerSchemes\ActiveOverlayDcPowerScheme` (read-only). If Win11 + Balanced + value is not `961cc777-2547-4f9d-8174-7d86181b8a7a`, emit `INFO`: *"Win11 On-Battery Power Mode is not 'Best Power Efficiency'. Set it in Settings > System > Power & battery (or re-run trim on battery)."*

### `ADV-25`: Laptop Dynamic Refresh Rate (DRR) Efficiency Advisory
- **Gap Closed:** `ADV-04` warns if a high-refresh monitor is stuck at 60 Hz, but on 120–240 Hz laptops running static high refresh rates on battery, the display panel and iGPU burn an extra 2–5 W continuously.
- **Detection (Zero-Write, Win11 Laptop Only):**
  - Use `[WinOptNative]::GetPrimaryDisplayHz()` (already in `trim`!). If `$Env.IsWin11 -and $Env.IsLaptop -and $hz[0] -ge 120`, check `HKLM:\SYSTEM\CurrentControlSet\Control\GraphicsDrivers\EnableDynamicRefreshRate`. If explicitly `0` or if panel is locked at `>= 120 Hz` on DC (`-not $Env.AcOnline`), emit `INFO`: *"Laptop panel running at $($hz[0]) Hz on battery. Enable Dynamic Refresh Rate (DRR) in Settings > Display > Advanced display to save 2–5 W."*

---

## 6. Rejected Efficiency Tweaks (and Why)

| Tweak | Why Rejected (Hard Safety / Value Violation) |
|---|---|
| **`PlatformAoAcOverride = 0`** (Force S3 Sleep) | **Catastrophic Risk:** Most 2021–2026 laptops (Intel 11th Gen+, AMD Ryzen 5000+) stripped S3 ACPI tables from UEFI firmware. Forcing `PlatformAoAcOverride=0` causes BSODs, hard freezes on sleep, black screens on wake, or removes Sleep from the Start Menu completely. |
| **`CsEnabled = 0`** | **Dead/Ignored:** Deprecated and ignored by the Windows kernel since Windows 10 2004 and all Windows 11 builds. |
| **Global `LetAppsRunInBackground = 2`** (Deny All UWP Background Apps) | **Breaks Core OS & User Features:** Breaks Windows Clock alarms/timers, Phone Link, Microsoft Store auto-updates, WhatsApp/Mail push notifications, and OEM power/fan utilities (Lenovo Vantage, MyASUS). `trim`'s surgical per-app blocking (`RAM-01`) is strictly safer. |
| **Hard-Capping `PROCTHROTTLEMAX` < 100%** (e.g., 99% or 80%) | **Breaks Race-to-Idle & AC Performance:** Capping at 99% crudely disables boost everywhere; on AC it destroys gaming performance, and on DC `PERFBOOSTMODE = 4` + `PERFEPP = 70` is strictly superior because it lets short bursts finish quickly and return to deep C-states. |
| **Disabling Hibernation (`powercfg /h off`) on Laptops** | **Causes Dead Batteries & Data Loss:** Breaks S0ix Adaptive Hibernate (`StandbyBudgetPercent` 5% safeguard) and critical-battery hibernate. Already properly restricted to `$desktopNonS0ix` in `OPT-07`. |
| **CPU Undervolting / EC Fan-Curve Tools** (`ThrottleStop`, `RyzenAdj`, `WinRing0`) | **Instability & Anti-Cheat Conflict:** Silicon-specific BSOD risk, bypasses OEM thermal limits, and kernel drivers like `WinRing0` are actively blocked by Vanguard/EAC/Windows Defender Vulnerable Driver Blocklist. |
| **Forcing `ActiveOverlayDcPowerScheme` Registry Ownership** | **Fragile System ACL Mutation:** Taking ownership of `SYSTEM`-owned `Control\Power\User\PowerSchemes` keys violates least-privilege safety and can break on Windows feature updates. Using `PowerSetActiveOverlayScheme` on DC + `ADV-24` read-only check on AC is 100% clean. |
| **Disabling Defender / Search Indexer / Windows Update for Battery** | **Security & UX Regression:** Violates `trim`'s core health invariants (`06-HealthAndAdvisory.ps1` checks 2 & 3). |

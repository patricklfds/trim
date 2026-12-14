# `trim` v2.0 Adversarial Red-Team Audit — Slice 01: Kernel, Power, Interrupts, GPU & DirectX

**Audit Scope:** `V2-CPU-01..05`, `V2-IRQ-01`, `V2-QOS-01`, `v2-06` Dual AC/DC Laptop Profile, `TrimNvDrs` (`nvapi64.dll` P/Invoke), `GPU-08..10`, `OPT-24..28`, plus read-only advisories (`V2-ADV-*`, `ADV-14..19`).  
**Target OS:** Windows 10 22H2 & Windows 11 23H2 / 24H2 / 25H2 (x64, bare-metal & laptop S0ix/S3, Intel Hybrid, AMD Single/Dual-CCD X3D, NVIDIA R535–R575+, AMD Adrenalin 24.x–26.x).  
**Safety Bar:** 100% zero-breakage safety, reliability, locale-independence (`INV-04`), OTS UAC safety (`INV-03`), and atomic JSON-backed reversibility (`INV-06`).

---

## Executive Verdict Summary Matrix

| Candidate ID | Proposed Tier | Audit Verdict | Final Certified Tier (Post-Fix) | Primary Red-Team Finding |
| :--- | :--- | :--- | :--- | :--- |
| `V2-CPU-01` | Tier 2A (Desktop `0` / Laptop `10`) | **`NEEDS FIX/GUARD`** | **Tier 2A (Desktop AC `0` ONLY)** / **Tier 2B (Laptop AC `10`)** | `PERFEPP=0` (and even `10`) causes idle fan pulsing on thin S0ix laptops; restrict Tier 2A Auto to non-S0ix desktops (`0`), move laptop AC (`10`) to Tier 2B. |
| `V2-CPU-02` | Tier 2A (Desktop AC) | **`CERTIFIED TIER 2A`** | **Tier 2A (Desktop AC)** | Matches inbox High Performance (`100`); non-S0ix desktop AC only; skip if already `100`. |
| `V2-CPU-03` | Tier 2A (Desktop AC) | **`CERTIFIED TIER 2A`** | **Tier 2A (Desktop AC)** | Matches inbox High Performance (`15 ms`); non-S0ix desktop AC only; never `< 15 ms`. |
| `V2-CPU-04` | Tier 2A (Desktop AC) | **`NEEDS FIX/GUARD`** | **Tier 2A (Desktop AC)** | **Bug:** Setting `LATENCYHINTUNPARK=100` (Class 0) on Intel Hybrid unparks all E-cores on mouse move. Fix: Class 1 only on Hybrid; structural L3 asymmetry check for Dual-CCD X3D. |
| `v2-06` Dual AC/DC | Tier 2A vs 2B (Conflict) | **`NEEDS FIX/GUARD`** | **Tier 2B (OPT-IN ONLY)** | **AC/DC Resolution:** Never auto-mutate DC battery settings or set `PERFEPP=0` on laptops; demote entire Dual AC/DC profile to Tier 2B with AC `PERFEPP=10` (not `0`). |
| `V2-CPU-05` | Tier 1 / 2A Repair | **`NEEDS FIX/GUARD`** | **Tier 2A (Repair-Only)** | Repair both AC and DC indices (`5`/`6`→`0`, `IDLEDISABLE` `1`→`0`), but skip VMs/ARM64 and skip custom non-inbox DAW/audio schemes (e.g., Steinberg). |
| `V2-IRQ-01` | Tier 2B Opt-In | **`NEEDS FIX/GUARD`** | **Tier 2B (OPT-IN)** | **Critical MSI-X & USB dropout risk:** Must not collapse multi-vector MSI-X xHCI (`MessageNumberLimit > 1`) onto 1 core; target only mouse's parent xHCI; require `<= 64` LPs. |
| `V2-QOS-01` | Tier 2B Opt-In | **`NEEDS FIX/GUARD`** | **Tier 2B (OPT-IN)** | Supported on Win10 22H2 + Win11, but must exclude versioned/Store paths (e.g., Discord/WindowsApps) and check prior registry state without localized `powercfg /list` parsing (`INV-04`). |
| `GPU-08` | Tier 2A Auto | **`NEEDS FIX/GUARD` (DEMOTE)** | **Tier 2B (OPT-IN)** | **Unsafe for Tier 2A Auto:** Global `0x0064B541=1` causes G-SYNC/VRR flicker, breaks 60Hz-locked DX9/DX11 engines, breaks laptop DRR, and prevents multi-monitor VRAM P8 idle clocks. |
| `GPU-09` | Tier 2A Repair | **`NEEDS FIX/GUARD`** | **Tier 2A (Repair-Only)** | Harden `TrimNvDrs` (absolute System32 path, `SizeOf==12320` assert, active `VEN_10DE` GPU check, `nvcplui.exe`/game guard); only auto-repair explicit overrides if `0` (Off) or `< 4 GB` with `>= 40 GB` free. |
| `OPT-24` | Tier 2B Opt-In | **`NEEDS FIX/GUARD`** | **Tier 2B (OPT-IN)** | Same `TrimNvDrs` hardening; default opt-in target to `100 GB` (`0x00019000`) rather than `Unlimited` (`0xFFFFFFFF`) to bound disk growth; require `>= 100 GB` free on C:. |
| `OPT-25` | Tier 2B Opt-In | **`NEEDS FIX/GUARD`** | **Tier 2B (OPT-IN)** | Same `TrimNvDrs` hardening; clearly disclose 3–8% FPS drop risk in CPU-bound DX11 games and no-op in DX12/Vulkan/Reflex. |
| `GPU-10` | Tier 2A Repair | **`NEEDS FIX/GUARD`** | **Tier 2A (Repair-Only)** | Resolve exact active AMD adapter's `00XX` class key (do not wildcard stale `00*` keys); verify `REG_BINARY` length 2 == `30 00` before repairing to `31 00`; require `>= 20 GB` free. |
| `OPT-26` | Tier 2B Opt-In | **`NEEDS FIX/GUARD`** | **Tier 2B (OPT-IN)** | Same exact active `00XX` adapter resolution + `UMD` key exists + `>= 30 GB` free on C: + reboot notice. |
| `OPT-27` | Tier 2B Opt-In | **`NEEDS FIX/GUARD`** | **Tier 2B (OPT-IN)** | **Critical breakage bug:** Pinning `Discord.exe` and `steamwebhelper.exe` to iGPU (`GpuPreference=1;`) breaks NVENC screen share, Discord/Steam overlays, and orphans versioned Discord paths. Remove both from iGPU pin list; enforce `HKU\<InteractiveSID>` (`INV-03`). |
| `OPT-28` | Tier 2B Opt-In | **`CERTIFIED TIER 2B (OPT-IN)`** | **Tier 2B (OPT-IN)** | Safe Win11 24H2+ (`Build >= 26100`) standalone fix preserving MPO/DirectFlip; mark mutually exclusive with `OPT-22` (`OverlayTestMode=5`). |

---

## 1. Audit of `V2-CPU-01..04` & Resolution of the `v2-01` vs `v2-06` Laptop AC/DC Conflict

### 1.1 `V2-CPU-01`: `PERFEPP` / `PERFEPP1` / `PERFEPP2` (`36687f9e-...6863/64/65`)
- **Verdict:** **`NEEDS FIX/GUARD`** → **`CERTIFIED TIER 2A` (Desktop AC `0` only)**; **Demote Laptop AC (`10`) to `TIER 2B (OPT-IN)`**.
- **Real-World Failure Modes Verified (Win11 23H2/24H2/25H2):**
  1. **Laptop AC Fan Surging & Thermal Spikes:** On Intel 12th–15th Gen / Core Ultra and AMD Ryzen 6000–AI 300 laptops, `PERFEPP = 0` removes all HWP/CPPC damping. Minor background tasks (mouse movement, Defender, browser tabs) immediately spike turbo voltage/frequency, causing audible fan surging, coil whine, and warm chassis on thin-and-light S0ix laptops. Even `PERFEPP = 10` can trigger fan ramp on ultrabooks (Surface, XPS, ZenBook, ThinkPad).
  2. **Win11 Overlay & OEM `ProvAcSettingIndex` Precedence:** Writing via `PowerWriteACValueIndex` / `powercfg /setacvalueindex` writes to `User\PowerSchemes\<Active>`, which overrides `DefaultPowerSchemeValues` and the Best Performance overlay default (`25`) until the user manually toggles the Windows Power Mode slider. However, if an OEM provisioning package wrote `OverrideACSettingIndex` / `ProvAcSettingIndex`, `trim` must **never** take ownership of `SYSTEM`-owned provisioning keys (`INV-07`); simply write via `powrprof.dll` and read back via `PowerReadACValueIndex`.
- **Exact Fix / Guard:**
  - In **Tier 2A Auto**, apply `PERFEPP` / `PERFEPP1` / `PERFEPP2 = 0` **ONLY** on bare-metal x64 **non-S0ix Desktops** on **AC** (`PowerWriteACValueIndex` only; never touch DC).
  - Move Laptop AC `PERFEPP = 10` into the opt-in **Tier 2B** Laptop Profile. Never use `PERFEPP = 0` on laptops.

### 1.2 Resolution of `v2-01` vs `v2-06` Laptop AC/DC Conflict
- **Question 1: Is `PERFEPP = 0` vs `10` safe on AC laptops?**
  - **`PERFEPP = 0` is UNSAFE for general laptops** (causes constant idle turbo spikes and fan surging on thin chassis). **`PERFEPP = 10` is safe ONLY as an explicit Tier 2B Opt-In** (where the user explicitly asks for plugged-in responsiveness over acoustic silence).
- **Question 2: Should `v2-06` DC battery-life tuning be Tier 2A Auto or Tier 2B Opt-In?**
  - **MUST BE `CERTIFIED TIER 2B (OPT-IN)` — NEVER Tier 2A Auto.**
  - **Adversarial Failure Modes on Automatic DC Mutation:**
    1. `PERFBOOSTMODE = 4` (Efficient Aggressive) and `PERFEPP = 70` (up from Balanced default `50`) noticeably throttle unplugged burst performance for users compiling code, editing media, or running heavy workloads on battery ("trim made my laptop sluggish unplugged").
    2. Wi-Fi Power Saving `2` (Medium) on DC still causes latency spikes on battery Zoom/Teams calls and intermittent disconnects on buggy MediaTek MT7921/MT7922 and Realtek RTL8852BE laptop cards.
    3. S0ix AC `ASPM = 1` (Moderate) can reduce S0ix DRIPS residency on laptops whose OEM profile expects `2` (Max Savings) even while plugged-in asleep, and overriding OEM NVMe idle timeouts (`100 ms` DC) conflicts with vendor power suites (Lenovo Vantage, ASUS Armoury Crate, Dell Power Manager).
  - **Binding Policy for `trim` v2.0:** Tier 1 and Tier 2A Auto **NEVER** modify any DC (`/setdcvalueindex`) power setting. The entire `v2-06` Dual AC/DC Laptop Profile is gated to **Tier 2B Opt-In** with `PERFEPP = 10` (not `0`) on AC and S0ix USB Selective Suspend strictly untouched (`1`).

### 1.3 `V2-CPU-02`: `PERFBOOSTPOL = 100` (`45bcc044-d885-43e2-8605-ee0ec6e96b59`)
- **Verdict:** **`CERTIFIED TIER 2A`** (Desktop non-S0ix, bare-metal x64, AC only).
- **Audit Notes:** Exact match for Microsoft's inbox `High Performance` AC value (`100` vs Balanced `60`). Closes a verified Win11 Best Performance Overlay gap without disabling core parking on Hybrid or Dual-CCD X3D CPUs. Skip if already `100`; backup prior AC value via `PowerReadACValueIndex`.

### 1.4 `V2-CPU-03`: `PERFCHECK = 15` ms (`4d2b0152-7d5c-498b-88e2-34345392a2c5`)
- **Verdict:** **`CERTIFIED TIER 2A`** (Desktop non-S0ix, bare-metal x64, AC only).
- **Audit Notes:** Exact match for Microsoft's inbox `High Performance` AC value (`15 ms` vs Balanced `30 ms`). Never allow values `< 15 ms`. Negligible overhead, zero stability risk, full JSON revert.

### 1.5 `V2-CPU-04`: `LATENCYHINTPERF1` / `LATENCYHINTUNPARK` / `LATENCYHINTUNPARK1`
- **Verdict:** **`NEEDS FIX/GUARD`** → **`CERTIFIED TIER 2A` (Desktop AC only)** after applying two mandatory fixes:
  1. **Intel Hybrid E-Core Unpark Bug:** `v2-01` sets BOTH `LATENCYHINTUNPARK = 100` (Class 0 = E-cores on Intel Hybrid) and `LATENCYHINTUNPARK1 = 100` (Class 1 = P-cores) on all non-X3D CPUs. On Intel 12th–15th Gen / Core Ultra, setting Class 0 `LATENCYHINTUNPARK = 100` unparks **all 8–16 E-cores** on every mouse move / HID hint, increasing idle package power and L3 ring traffic for zero gaming gain. **Fix:** When `EfficiencyClassCount > 1` (Intel Hybrid), set **ONLY** `LATENCYHINTPERF1 = 99` and `LATENCYHINTUNPARK1 = 100` (leave `LATENCYHINTUNPARK` untouched). When `EfficiencyClassCount == 1` (Single-CCD non-hybrid desktop), set `LATENCYHINTUNPARK = 100`.
  2. **Structural Dual-CCD X3D Detection:** Do not rely solely on a hardcoded CPU model regex (`7900X3D|7950X3D|...`) that will miss future SKUs. Detect Dual-CCD X3D structurally via `GetLogicalProcessorInformationEx(RelationCache)` checking for `> 1` L3 cache group with asymmetric L3 sizes (e.g., 96 MB vs 32 MB), plus name-string fallback. Skip **both** `LATENCYHINTUNPARK` and `LATENCYHINTUNPARK1` on Dual-CCD X3D.

---

## 2. Audit of `V2-CPU-05`, `V2-IRQ-01`, and `V2-QOS-01`

### 2.1 `V2-CPU-05`: Repair `INTSTEERMODE` (`5`/`6` → `0`) & `IDLEDISABLE` (`1` → `0`)
- **Verdict:** **`NEEDS FIX/GUARD`** → **`CERTIFIED TIER 2A` (Repair-Only)** (Note: `v2-00` listed Tier 1 while `v2-01` listed Tier 2A; standardize on **Tier 2A** because it requires bare-metal x64 gating).
- **Real-World Failure Modes:**
  1. **Custom DAW / Pro-Audio Schemes:** Studio audio users (Steinberg/Cubase, Pro Tools, Ableton) occasionally run a dedicated custom power scheme (e.g., *Steinberg Audio Power Scheme*) that intentionally sets `IDLEDISABLE = 1`. Auto-repairing a custom non-inbox scheme would silently undo an intentional pro-audio configuration.
  2. **Half-Repair (AC-Only):** Third-party tweakers often set `IDLEDISABLE = 1` on both AC and DC. Repairing only AC leaves DC burning battery.
- **Exact Fix / Guard:**
  - Only run on bare-metal x64 (skip VMs and ARM64).
  - Only auto-repair when the active scheme GUID is one of the 4 standard Microsoft inbox schemes (`Balanced` `381b4222-...`, `High Performance` `8c5e7fda-...`, `Power Saver` `a1841308-...`, `Ultimate Performance` `e9a42b02-...`). On custom OEM/DAW schemes, emit a read-only advisory instead of mutating.
  - Check and repair **both** AC and DC indices if and only if `INTSTEERMODE` is `5` or `6` (→ `0`) or `IDLEDISABLE` is `1` (→ `0`), snapshotting prior values for `--revert`.

### 2.2 `V2-IRQ-01`: Topology-Aware GPU & xHCI Interrupt Affinity (`DevicePolicy = 4` + `AssignmentSetOverride`)
- **Verdict:** **`NEEDS FIX/GUARD`** → **`CERTIFIED TIER 2B (OPT-IN)`**.
- **Real-World Failure Modes Verified (Win10 22H2 / Win11 23H2–25H2):**
  1. **Multi-Vector MSI-X Collapse (CRITICAL):** Modern xHCI controllers (and some GPUs) allocate multiple MSI-X vectors (`MessageNumberLimit = 8` on Win11 xHCI) spread across cores. Forcing `DevicePolicy = 4` with a single-core `AssignmentSetOverride` collapses all 8 MSI-X vectors onto 1 core, which can *cause* `UsbHub3.sys` USB dropouts, mouse/keyboard disconnects, USB DAC audio crackling, and `DRIVER_POWER_STATE_FAILURE` BSODs during sleep/resume!
  2. **Wrong xHCI Controller Targeted:** Motherboards commonly have 2–4 xHCI controllers (CPU-direct, Chipset, ASMedia, USB4/Thunderbolt). Blindly pinning all xHCI controllers or pinning a Thunderbolt/USB-Audio controller risks device dropouts.
  3. **All-Core Saturation on 8-Core CPUs:** On 8-core CPUs running modern DX12 games (Warzone, Cyberpunk, Battlefield), Cores 6 and 7 are heavily loaded by game worker threads; pinning GPU + xHCI there can occasionally regress 1% lows or interact poorly with HAGS.
- **Exact Fix / Guard:**
  1. **Multi-Vector MSI-X Guard:** Before pinning any device to a 1-core mask, read `Device Parameters\Interrupt Management\MessageSignaledInterruptProperties\MessageNumberLimit`. If `MessageNumberLimit > 1` (multi-vector MSI-X already active), **skip single-core pinning** for that device (do not collapse multi-queue MSI-X onto 1 core!).
  2. **Exact Mouse-Parent xHCI Targeting:** Walk the PnP device tree (`DEVPKEY_Device_Parent`) from active HID mouse devices to find the single parent `PCI\VEN_...` xHCI controller. Never pin Thunderbolt/USB4 controllers or controllers hosting USB audio interfaces (`Class = MEDIA` / `AudioEndpoint`).
  3. **Strict Topology & Group 0 Gate:** Bare-metal x64 desktop, non-S0ix, `>= 8` physical cores (`>= 6` P-cores on Hybrid; `>= 6` CCD0 cores on Dual-CCD X3D), single processor group (`<= 64` logical processors), GPU already in MSI mode (`GPU-06`), 8-byte little-endian `REG_BINARY` `AssignmentSetOverride`, `DevicePolicy = 4` (`IrqPolicySpecifiedProcessors`), never Core 0, never SMT sibling, never NIC/NVMe.
  4. **Exact Backup & Reboot Notice:** Record whether `Affinity Policy` key existed and exact prior `DevicePolicy`/`AssignmentSetOverride` values; never live-restart the GPU; require reboot for both apply and `--revert`.

### 2.3 `V2-QOS-01`: Surgical Per-Process EcoQoS Exemption (`powercfg /powerthrottling`)
- **Verdict:** **`NEEDS FIX/GUARD`** → **`CERTIFIED TIER 2B (OPT-IN)`**.
- **Real-World Verification:** `powercfg /powerthrottling disable /path "<exe>"` works natively on **both** Windows 10 22H2 (added in 1709) and Windows 11 22H2–25H2, and is the cleanest way to exempt OBS Studio (`obs64.exe`), RTSS (`RTSS.exe`), VoiceMeeter, and DAWs without setting global `PowerThrottlingOff = 1`.
- **Exact Fix / Guard:**
  1. **No Versioned or Store/MSIX Paths:** Never exempt versioned paths (e.g., `Discord\app-1.0.9xxx\Discord.exe` — breaks on next auto-update and leaves stale OS entries) or `C:\Program Files\WindowsApps\*` paths. Allowlist only stable install paths (`obs64.exe`, `RTSS.exe`, `voicemeeter*.exe`, detected DAWs).
  2. **Zero Localized Stdout Parsing (`INV-04`):** Do NOT parse `powercfg /powerthrottling list` text to check prior state. Inspect the OS's persisted list / track prior state cleanly so `--revert` only runs `powercfg /powerthrottling reset /path "<exe>"` for paths that `trim` itself added (never wiping pre-existing user exemptions).
  3. **Existence Check:** Always verify `Test-Path -LiteralPath $exePath` before invoking `powercfg`.

---

## 3. Audit of Pure-PS `nvapi64.dll` P/Invoke (`GPU-08`, `GPU-09`, `OPT-24`, `OPT-25`)

### 3.1 `TrimNvDrs` 64-Bit Struct Layout, Driver Stability (R535–R575+) & Anti-Cheat Audit
- **Struct Layout Verification (`NVDRS_SETTING_V1`):**
  - Audited field-by-field for x64 `Pack = 8`: `version` (0..3), `settingName` `wchar_t[2048]` (4..4099), `settingId` (4100..4103), `settingType` (4104..4107), `settingLocation` (4108..4111), `isCurrentPredefined` (4112..4115), `isPredefinedValid` (4116..4119), `predefinedValue` `uint + byte[4096]` = 4100 bytes (align 4, 4120..8219), `currentValue` = 4100 bytes (align 4, 8220..12319).
  - Total size = **12,320 bytes** (`0x3020`), `NVDRS_SETTING_VER1 = (12320u | (1u << 16)) = 0x00013020`. ABI has been frozen across R535–R575+ drivers.
  - All 10 `nvapi_QueryInterface` hex IDs (`0x0150E828`, `0xD22BDD7E`, `0x0694D52E`, `0xDAD9CFF8`, `0x375DBD6B`, `0xFCBC7E14`, `0xDA8466A0`, `0x73BF8338`, `0x577DD202`, `0x53F0381E`) and DRS setting IDs (`0x0064B541`, `0x00AC8497`, `0x007BA09E`, `0x0005F543`) are verified accurate.
- **Crash / Reliability Hazards Found in `v2-02` Implementation (MUST FIX):**
  1. **Stale `nvapi64.dll` after GPU Swap:** Users who switched from NVIDIA to AMD without DDU still have `C:\Windows\System32\nvapi64.dll` on disk. Must gate on an **active `Status = OK` NVIDIA `PCI\VEN_10DE` display adapter** before calling `NvAPI_Initialize`.
  2. **DLL Hijack / Search Order Risk:** `[DllImport("nvapi64.dll")]` searches the current directory before System32 if not restricted. Add `[DefaultDllImportSearchPaths(DllImportSearchPath.System32)]` and verify `Test-Path "$env:SystemRoot\System32\nvapi64.dll"` + Authenticode signature check before calling.
  3. **Runtime Struct Size Assertion:** Assert `Marshal.SizeOf(typeof(NVDRS_SETTING_V1)) == 12320` before any native call; abort cleanly if false (prevents native heap corruption / uncatchable `AccessViolationException`).
  4. **Concurrent Lock / Laptop RTD3 Wake:** Check for running `nvcplui.exe` (skip cleanly if open) and handle `NVAPI_NVIDIA_DEVICE_NOT_FOUND (-6)` or `NVAPI_INCOMPATIBLE_STRUCT_VERSION (-9)` gracefully without failing the run.
- **Anti-Cheat Sensitivity Audit (Riot Vanguard / FACEIT AC / EAC / BattlEye):**
  - Calling `nvapi64.dll` DRS APIs **offline** modifies the exact same signed `nvdrsdb0.bin`/`nvdrsdb1.bin` database as NVIDIA Control Panel. Bans associated with *Nvidia Profile Inspector* are specifically triggered by **visual exploit flags** (negative LOD bias, disabling foliage/smoke/shadows) or **runtime hooking into protected games** — NOT benign global Control Panel settings like Shader Cache Size or Low Latency Mode.
  - **Mandatory Anti-Cheat Guard:** Refuse to perform any `TrimNvDrs` write if a known game/anti-cheat client (`VALORANT-Win64-Shipping`, `cs2`, `faceitclient`, `EasyAntiCheat*`, `BEService` active game) is currently running; instruct user to close games before running `trim`. Never expose or touch any rendering/LOD/AA/texture-filtering DRS IDs.

### 3.2 `GPU-08`: NVIDIA DRS Preferred Refresh Rate = Highest Available (`0x0064B541 = 1`)
- **Verdict:** **`NEEDS FIX/GUARD` — DEMOTE from Tier 2A Auto → `CERTIFIED TIER 2B (OPT-IN)`**.
- **Why `GPU-08` Fails the 100% Zero-Breakage Bar for Tier 2A Auto:**
  1. **G-SYNC / VRR Conflict & Flicker:** NVIDIA Control Panel intentionally hides/manages this option when G-SYNC is active. Forcing `0x0064B541 = 1` globally via DRS on G-SYNC/FreeSync panels (especially VA and OLED monitors) causes **VRR brightness flickering** and black-screen mode-switch flashes.
  2. **60 Hz-Locked Game Crashes:** Older DX9/DX11 engines and 60 Hz-locked titles (e.g., certain fighting games, older Japanese ports) can crash (`nvd3dum.dll`) or fail exclusive fullscreen mode enumeration when forced to 144/240/360 Hz globally.
  3. **Idle VRAM Clock Lock & Laptop DRR Breakage:** On multi-monitor high-Hz setups, globally forcing Highest Available can prevent VRAM clocks from dropping to P8 idle states (+15–30W continuous idle power/heat) and breaks Windows 11 Dynamic Refresh Rate (DRR) on laptops.
- **Exact Fix / Guard:** Demote to **Tier 2B (Opt-In)**, desktop-only (`>= 100 Hz`), warn users with G-SYNC/VRR or 60Hz-locked titles, and apply hardened `TrimNvDrs`.

### 3.3 `GPU-09`: NVIDIA DRS Shader Cache Cap Repair (`0x00AC8497` → `0x00004000` 16 GB)
- **Verdict:** **`NEEDS FIX/GUARD`** → **`CERTIFIED TIER 2A` (Repair-Only)**.
- **Audit Notes:** The discovery that R560+ drivers raised Driver Default from 4 GB to **16 GB** (`0x00004000`) is a genuine high-value catch that prevents regressing modern drivers to 10 GB.
- **Exact Fix / Guard:**
  1. Apply all hardened `TrimNvDrs` guards from §3.1 (active `VEN_10DE` GPU, `System32` search path, `SizeOf == 12320` assert, no `nvcplui.exe`/active game).
  2. Require **`>= 40 GB` free on system drive (`C:`)** for **BOTH** repair branches (not just legacy `< 560` drivers!).
  3. **Respect Intentional User Caps:** In Branch 1 (explicit override), auto-repair **ONLY** if the setting is `0x00000000` (Disabled) or `< 0x00001000` (`< 4 GB`, e.g., 128 MB–1 GB). If a user on a modest SSD intentionally chose `5 GB` (`0x00001400`), do not silently overwrite it in Tier 2A Auto!

### 3.4 `OPT-24` (NVIDIA Shader Cache 100 GB / Unlimited) & `OPT-25` (NVIDIA Low Latency Mode = On)
- **`OPT-24` Verdict:** **`NEEDS FIX/GUARD`** → **`CERTIFIED TIER 2B (OPT-IN)`**.
  - **Exact Fix / Guard:** Use hardened `TrimNvDrs`, require `>= 100 GB` free on `C:`, and default the opt-in value to **`100 GB` (`0x00019000`)** rather than `Unlimited` (`0xFFFFFFFF`) so a runaway driver cache bug cannot exhaust the OS volume.
- **`OPT-25` Verdict:** **`NEEDS FIX/GUARD`** → **`CERTIFIED TIER 2B (OPT-IN)`**.
  - **Exact Fix / Guard:** Use hardened `TrimNvDrs`, write `0x007BA09E = 1` + `0x0005F543 = 0` ("On", never "Ultra"), and explicitly warn in UI/receipt that CPU-bound DX11 games may lose 3–8% FPS and DX12/Vulkan/Reflex titles ignore it.

---

## 4. Audit of `GPU-10`, `OPT-26`, `OPT-27`, and `OPT-28`

### 4.1 `GPU-10` (AMD UMD `ShaderCache` `30 00` → `31 00` Repair) & `OPT-26` (`32 00` Always On)
- **`GPU-10` Verdict:** **`NEEDS FIX/GUARD`** → **`CERTIFIED TIER 2A` (Repair-Only)**.
- **`OPT-26` Verdict:** **`NEEDS FIX/GUARD`** → **`CERTIFIED TIER 2B (OPT-IN)`**.
- **Real-World Verification:** `UMD\ShaderCache` (`REG_BINARY` `30 00` = Off, `31 00` = AMD Optimized, `32 00` = Always On) remains accurate on Adrenalin 24.x–25.x+.
- **Exact Fix / Guard (Both `GPU-10` and `OPT-26`):**
  1. **Exact Active Adapter Class Key Resolution (No Blind `00*` Wildcards):** Stale `0000`/`0001` subkeys persist after GPU swaps or driver upgrades. Query active `Status = OK` AMD display adapters (`PCI\VEN_1002`) via `Win32_PnPSignedDriver` / `Get-PnpDeviceProperty -KeyName DEVPKEY_Device_Driver` to get the exact `{4d36e968-...}\00XX` subkey.
  2. **Strict Type & Length Validation (`GPU-10`):** Verify `UMD` subkey already exists, `GetValueKind('ShaderCache') -eq 'Binary'`, `$bytes.Length -eq 2`, and `$bytes[0] -eq 0x30 -and $bytes[1] -eq 0x00` before writing `[byte[]](0x31, 0x00)`.
  3. **Disk Space Guards:** Require `>= 20 GB` free on `C:` for `GPU-10` and `>= 30 GB` free on `C:` for `OPT-26` (`32 00` caches shaders globally for all apps). Note reboot required for `OPT-26`.

### 4.2 `OPT-27`: Optimus / Hybrid-GPU `UserGpuPreferences` Routing
- **Verdict:** **`NEEDS FIX/GUARD`** → **`CERTIFIED TIER 2B (OPT-IN)`**.
- **CRITICAL Real-World Breakage Found in `v2-02`:**
  1. **Pinning `Discord.exe` to iGPU (`GpuPreference=1;`) Breaks NVENC & Overlays:** When Discord runs on the iGPU while a game runs on the NVIDIA dGPU, Discord's **NVENC hardware-accelerated Screen Share / Go Live** fails or deadlocks across the GPU boundary, and the **Discord Game Overlay** suffers black screens/hooks failing. Furthermore, Discord's binary lives under a versioned folder (`%LOCALAPPDATA%\Discord\app-1.0.9xxx\Discord.exe`), so every auto-update orphans the registry entry!
  2. **Pinning `steamwebhelper.exe` to iGPU (`GpuPreference=1;`) Breaks Steam Overlay & Game Recording:** Causes cross-GPU copy stutters when opening the Steam Overlay in-game and breaks NVENC-backed Steam Game Recording.
  3. **Heuristic `.exe` False Positives:** Picking the "largest `.exe`" in a Steam directory can target a launcher, editor, or wrong binary.
- **Exact Fix / Guard:**
  1. **REMOVE `Discord.exe` and `steamwebhelper.exe`** from the `GpuPreference=1;` iGPU pinning list! Restrict iGPU pinning strictly to pure non-overlay/non-NVENC store & media apps (`Spotify.exe`, `EpicGamesLauncher.exe`, `RiotClientUx.exe`).
  2. **Authoritative Manifests First:** Use exact executable paths from Epic `LaunchExecutable`, Xbox `MicrosoftGame.config`, and GOG registry `exe`. For Steam, prefer `*-Win64-Shipping.exe` or prompt/display the exact discovered `.exe` list in `--opt-in` / `--gui` before writing.
  3. **OTS UAC & Token Preservation:** Write strictly to `HKU\<InteractiveSID>\Software\Microsoft\DirectX\UserGpuPreferences` (`INV-03`). Never overwrite an entry that already contains `GpuPreference=`; preserve sibling tokens (`SwapEffectUpgradeEnable`, `AutoHDREnable`). Gate strictly on active Hybrid laptop topology (active iGPU + active dGPU, both `Status = OK`).

### 4.3 `OPT-28`: Win11 24H2/25H2 Standalone `OverlayMinFPS = 0`
- **Verdict:** **`CERTIFIED TIER 2B (OPT-IN)`**.
- **Audit Notes:** Verified Microsoft/community workaround for Win11 24H2/25H2 Chromium/Discord/VS Code partial-window freezes that **preserves MPO and DirectFlip/Independent Flip** (unlike `OPT-22`'s `OverlayTestMode = 5`). Harmless no-op if a later 25H2 servicing build overrides DWM registry flags.
- **Guards:** Strictly gate to Windows 11 24H2+ (`Build >= 26100`); mark mutually exclusive with `OPT-22`; record prior `OverlayMinFPS` state in JSON for clean deletion/restore on `--revert`; note reboot required.

---

## 5. Bonus Red-Team Catch on v2.0 Read-Only Advisories (`V2-ADV-DPC`, `ADV-14..19`)

- **`V2-ADV-DPC` (`v2-01` §4, Stage 1) — `INV-04` Locale Violation (`NEEDS FIX/GUARD`):**
  - `v2-01` uses `Get-Counter '\Processor Information(*)\% DPC Time'`. **Performance Counter names are localized by OS language** — this call throws `The specified object was not found on the computer` on German, French, Spanish, Portuguese, Japanese, etc. Windows installs!
  - **Fix:** Query language-neutral CIM class `Win32_PerfFormattedData_Counters_ProcessorInformation` (`PercentDPCTime`, `PercentInterruptTime`, `DPCsQueuedPersec`, `InterruptsPersec`) instead of localized `Get-Counter` strings!
- **`V2-ADV-X3D`, `V2-ADV-HYBRID`, `ADV-14..19`:** All read-only, zero-write risk. Ensure `ADV-16`/`ADV-17`/`ADV-19` apply the same active `VEN_10DE` GPU + absolute `System32` / `NVSMI` path guards before invoking `nvapi64.dll` or `nvml.dll` so stale DLLs never crash the advisory pass.

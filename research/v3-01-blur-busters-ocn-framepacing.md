# trim v3.0 Research Audit 01: Blur Busters, Overclock.net, Special K & 2025–2026 DirectX/WDDM Frame-Pacing

**Target Baseline:** `trim` v2.0 ([TWEAK-CATALOG.md](TWEAK-CATALOG.md), [v2-00-CERTIFIED-SPEC.md](v2-00-CERTIFIED-SPEC.md))  
**Sources Audited:** Blur Busters Forums, Overclock.net, r/OptimizedGaming, Special K Wiki (Kaldaien), Microsoft DirectX Developer Blog & WDDM 3.2 / Win11 24H2–25H2 CCD/DisplayConfig documentation (2025–2026).

---

## Executive Summary

`trim` v2.0's display and GPU pipeline baseline is already remarkably complete and disciplined:
- **Zero genuinely missing `TIER 1 (100% SAFE AUTO)` or `TIER 2A (HW-GATED AUTO)` tweaks** were found. All proven-safe `DirectXUserGlobalSettings` tokens (`VRROptimizeEnable=1`, `SwapEffectUpgradeEnable=1`), Game Mode, Game DVR, discrete GPU MSI mode, AMD ULPS, AMD ShaderCache repair, and RTX 40/50 HAGS repair are already covered.
- **2 actionable `TIER 2B (OPT-IN)` upgrades** were discovered, including a **critical Windows 11 25H2+ compatibility fix** for `OPT-22` (`OverlayTestMode = 5` is ignored by DWM on 25H2+; `dxgkrnl.sys` requires `DisableOverlays = 1`, and `OPT-22` should no longer pair `OverlayMinFPS = 0` with MPO disablement).
- **5 high-value `NEW READ-ONLY ADVISORIES`** were identified that catch real, silent frame-pacing and latency bugs using `trim` v2.0's already-certified AMSI-benign `user32.dll::QueryDisplayConfig` / `DisplayConfigGetDeviceInfo` and registry reads (Dynamic Refresh Rate stutter, uncalibrated HDR / unexpected 24H2+ ACM clamp, legacy global FSO disablement, mixed-Hz multi-monitor VRR/DWM hazards, and explicitly disabled VRR/Flip/HAGS states).
- **10 popular `CONFIRMED MYTH / UNSAFE (TIER 3)` tweaks** circulating on forums and GitHub optimizer packs (`EnablePreemption=0`, `EnableMidGfxPreemption=0`, `MaxQueuedFrames`, `RmGpsPsEnablePerCpuCoreDpc`, `DisableWriteCombining=1`, etc.) were audited and confirmed unsafe or placebo on WDDM 3.2+.

---

## 1. `DirectXUserGlobalSettings`, DXGI Flip Model, VRR, MPO, FSO & WDDM 3.2+ (Win11 24H2/25H2/26H1)

### Baseline Audit (`HKCU*\Software\Microsoft\DirectX\UserGpuPreferences\DirectXUserGlobalSettings`)
- **`VRROptimizeEnable=1;`** — Already covered by `GPU-04` (Tier 1). Enables DXGI swap-chain VRR optimization for windowed/borderless games.
- **`SwapEffectUpgradeEnable=1;`** — Already covered by `GPU-05` (Tier 1). Enables Win11 "Optimizations for windowed games," upgrading legacy DX10/DX11 BitBlt swap chains to modern `DXGI_SWAP_EFFECT_FLIP_DISCARD` / Independent Flip (validated by Microsoft DirectX docs and Special K Wiki).
- **`AutoHDREnable=0|1;`** — Subjective visual preference; must **NOT** be auto-modified.
- **`HighPerfAdapter=VEN&DEV&SUBSYS...;`** — Hardware-specific; already safely scoped per-app in `OPT-27` (Optimus dGPU routing).
- **No new hidden 24H2/25H2/26H1 `DirectXUserGlobalSettings` performance tokens exist** that are safe for automatic global injection. WDDM 3.2's major frame-pacing improvements (GPU Native Fence Synchronization, Work Graphs, AV1 encode, DirectStorage 1.4) are kernel/driver/API-level and active automatically without registry toggles.

### Finding 1.1 — Update `OPT-22`: Win11 25H2+ MPO Disablement (`DisableOverlays = 1`) & Remove Contradictory `OverlayMinFPS = 0`
- **Classification:** `MISSING TIER 2B (OPT-IN)` *(Upgrade to existing `OPT-22`)*
- **Technical Evidence:**
  1. In `trim` v1.0/v2.0, `OPT-22` writes *both* `OverlayMinFPS = 0` and `OverlayTestMode = 5`. These two keys have **opposite intents**: `OverlayMinFPS = 0` keeps MPO enabled while removing DWM's minimum framerate threshold for hardware overlay plane promotion (keeping games in *Hardware Composed: Independent Flip*), whereas `OverlayTestMode = 5` disables MPO altogether.
  2. Across Windows 11 **25H2+** (and late 24H2/WDDM 3.2+ builds), community testing (Blur Busters, r/OptimizedGaming, GitHub MPO trackers, Special K discussions) confirmed that DWM frequently ignores `HKLM\SOFTWARE\Microsoft\Windows\Dwm\OverlayTestMode = 5` (`dxdiag` continues reporting MPO planes active). On 25H2+, `dxgkrnl.sys` honors `DisableOverlays = 1` under `GraphicsDrivers`.
  3. **Important Caveat:** Disabling MPO globally forces DWM fallback composition, degrading borderless-windowed latency and breaking Independent Flip. Therefore, **`OPT-28` (standalone `OverlayMinFPS = 0`) remains the recommended first-line opt-in**, and `OPT-22` must remain a strictly opt-in troubleshooting fallback for severe multi-monitor/VRR flicker or Chromium corruption.
- **Exact Target / Command:**
  - **Win10 / Win11 <=24H2 (`Build < 26200`):**
    - `HKLM\SOFTWARE\Microsoft\Windows\Dwm\OverlayTestMode` (`REG_DWORD = 5`)
  - **Win11 25H2+ (`Build >= 26200`):**
    - `HKLM\SYSTEM\CurrentControlSet\Control\GraphicsDrivers\DisableOverlays` (`REG_DWORD = 1`)
  - Remove `OverlayMinFPS = 0` from `OPT-22` (leave `OverlayMinFPS = 0` exclusively in `OPT-28`). Reboot required.
- **Revert Path:** Delete `DisableOverlays` and/or `OverlayTestMode` (or restore prior DWORD value) and reboot.
- **Citations:** Blur Busters Forums (2024–2026 MPO / `OverlayMinFPS` threads); r/OptimizedGaming 24H2/25H2 frame-pacing threads; Special K Wiki (MPO & Independent Flip Sankey diagnostics).

### Finding 1.2 — `OPT-29`: Repair Legacy Global Fullscreen Optimizations (FSO) Disablement
- **Classification:** `MISSING TIER 2B (OPT-IN)` *(Offered only when broken legacy keys are detected; paired with `ADV-21`)*
- **Technical Evidence:** Legacy Windows 10 optimizer scripts routinely set `GameDVR_FSEBehaviorMode = 2` and `GameDVR_DXGIHonorFSEWindowsCompatible = 1` to globally kill Fullscreen Optimizations. On Windows 11 24H2/25H2, globally disabling FSO breaks DXGI Flip Model upgrades, Independent Flip, MPO hardware composition, Windowed VRR, and AutoHDR. Per-game FSO toggles belong in `.exe` Compatibility properties, never globally.
- **Exact Target / Command:**
  - `HKCU*\System\GameConfigStore\GameDVR_FSEBehaviorMode` -> restore to `0` (only if currently `== 2`)
  - `HKCU*\System\GameConfigStore\GameDVR_DXGIHonorFSEWindowsCompatible` -> restore to `0` (only if currently `== 1`)
  - `HKCU*\System\GameConfigStore\GameDVR_HonorUserFSEBehaviorMode` -> restore to `0` (only if currently `== 1`)
- **Revert Path:** Restore prior DWORD values captured in WAL/manifest.
- **Citations:** Microsoft DirectX / FSO documentation; Special K Wiki (Flip Model & VRR requirements); Windows 11 24H2 presentation regression reports.

---

## 2. `Dwm` / `GraphicsDrivers` / `DXGKrnl` Audit (Proven vs. Myths/BSODs)

Every frequently cited `Dwm`, `GraphicsDrivers`, and `DXGKrnl` tweak from Blur Busters, Overclock.net, and GitHub optimization packs was audited against WDDM 3.2+ architecture:

| Setting / Registry Path | Classification | Verdict & Technical Rationale |
| :--- | :--- | :--- |
| `HKLM\SOFTWARE\Microsoft\Windows\Dwm\OverlayMinFPS = 0` | **Already in v2.0 (`OPT-28`, Tier 2B)** | **Proven Safe Opt-In.** Disables DWM's minimum FPS threshold for assigning swap chains to hardware MPO planes, preventing low-FPS demotion out of *Hardware Composed: Independent Flip* and eliminating 24H2/25H2 micro-stutters without disabling MPO. Revert: delete value + reboot/restart DWM. |
| `HKLM\SYSTEM\CurrentControlSet\Control\GraphicsDrivers\DisableOverlays = 1` | **`MISSING TIER 2B (OPT-IN)`** *(Update `OPT-22`)* | **Proven Troubleshooting Fallback (Win11 25H2+).** Actually disables MPO in `dxgkrnl.sys` where legacy `OverlayTestMode = 5` is ignored. Must **never** be Tier 1 default because disabling MPO hurts borderless-windowed latency and can cause DX12 side effects. Revert: delete value + reboot. |
| `HKLM\SYSTEM\CurrentControlSet\Control\GraphicsDrivers\Scheduler\EnablePreemption = 0` | **`CONFIRMED MYTH / UNSAFE (TIER 3)`** | **Harmful / BSOD Risk.** Disabling WDDM GPU preemption prevents the scheduler from interrupting background/compute/DWM work for urgent 3D frames, causing **worse** micro-stutters, mouse jitter, desktop starvation, and `VIDEO_TDR_FAILURE` BSODs on WDDM 3.x + HAGS. |
| `EnableMidGfxPreemption = 0`, `EnableMidBufferPreemption = 0`, `EnableSCGMidBufferPreemption = 0` (`GraphicsDrivers` / `nvlddmkm`) | **`CONFIRMED MYTH / UNSAFE (TIER 3)`** | **Harmful / BSOD Risk.** Breaks cooperative GPU multitasking on Win11; causes severe desktop lag, input freezes, and TDR crashes escalating to BSODs. |
| `MaxQueuedFrames` (global registry injection under `Dwm` / `GraphicsDrivers` / `Direct3D`) | **`CONFIRMED MYTH / UNSAFE (TIER 3)`** | **Placebo / Myth.** `MaxQueuedFrames` is an engine-level parameter (e.g., Unity `QualitySettings.maxQueuedFrames`) or legacy pre-WDDM concept. WDDM 3.x, DX12, and Vulkan ignore global registry injections of this key; real render-queue control comes from NVIDIA Reflex, AMD Anti-Lag 2, or in-game/RTSS frame caps. |
| `RmGpsPsEnablePerCpuCoreDpc` (`nvlddmkm` / `GraphicsDrivers`) | **`CONFIRMED MYTH / UNSAFE (TIER 3)`** | **High BSOD Risk.** Undocumented NVIDIA Resource Manager DPC key; known catalyst for `VIDEO_TDR_FAILURE` and `DPC_WATCHDOG_VIOLATION` BSODs on Intel Hybrid and AMD multi-CCD Ryzen systems. |
| `DisableWriteCombining = 1` (`GraphicsDrivers` / `nvlddmkm`) | **`CONFIRMED MYTH / UNSAFE (TIER 3)`** | **Actively Degrades FPS & Stability.** Disables CPU write-combining to PCIe/VRAM, choking CPU-to-GPU bandwidth and triggering kernel memory-access instability. |
| `TdrDelay` / `TdrLevel = 0` (`GraphicsDrivers`) | **`CONFIRMED MYTH / UNSAFE (TIER 3)`** *(Already Tier 3)* | **Unsafe / Not a Performance Tweak.** `TdrLevel = 0` turns recoverable GPU hangs into hard system lockups; raising `TdrDelay` only masks driver/OC instability and adds zero frame-pacing benefit. |
| Blanket MPO Disablement (`OverlayTestMode = 5` / `DisableOverlays = 1`) as Default | **`CONFIRMED MYTH / UNSAFE (TIER 3)`** *(as Default)* | **Regresses Borderless Latency.** Forces DWM fallback composition; only valid as explicit opt-in troubleshooting (`OPT-22`). |
| Auto-Wiping GPU Shader Caches (`DXCache`, `NV_Cache`, `AMD DxCache`) | **`CONFIRMED MYTH / UNSAFE (TIER 3)`** *(Already Tier 3)* | **Causes Severe Stutter.** Forces full shader recompilation in DX12/UE5 titles, collapsing 1% and 0.1% lows. |

---

## 3. Multi-Monitor Mixed-Hz, VRR, HDR, ACM, Reflex & 2025–2026 NVIDIA/AMD Findings

1. **Blur Busters VRR "Holy Trinity" Still Rules (2025–2026 Consensus):**
   - **NVIDIA:** NVCP G-Sync (`Fullscreen + Windowed`) + NVCP V-Sync `On` + **NVIDIA Reflex (`On` / `On + Boost`)** (which automatically caps ~3–5 FPS below max Hz when paired with V-Sync) or manual in-game/RTSS cap 3–5 FPS below max Hz. Keep NVCP Shader Cache enabled (10 GB / Unlimited).
   - **NVIDIA Smooth Motion (2025–2026 NVIDIA App driver-level FG):** Requires clean presentation hooks; conflicting external overlays/limiters (RTSS hooks) can induce micro-stutter (already partially mitigated by `ADV-10` conflicting overlay check).
   - **AMD (RDNA 3 / RDNA 4):** **Anti-Lag 2** (in-game SDK pacing CPU work right before input sampling) + FreeSync + frame cap 3–4 FPS below max Hz. On Win11 24H2/25H2, RDNA 4 + high-Hz OLED / multi-monitor setups are particularly sensitive to outdated AMD chipset drivers (keep `>= 6.08+` for 24H2 core-parking fixes) and DWM/MPO topology handshakes (`OPT-28` `OverlayMinFPS=0` or clean DDU).
2. **Dynamic Refresh Rate (DRR) vs. Gaming & VRR (`DISPLAYCONFIG_PATH_BOOST_REFRESH_RATE`):**
   - Win11 DRR downclocks displays to 60 Hz during perceived idle states (including controller gaming or stationary mouse), fighting GPU-level G-Sync/FreeSync and causing abrupt refresh-rate bouncing and judder. **Best handled as a zero-write advisory (`ADV-19`)** rather than mutating display topology via `SetDisplayConfig` (which causes screen blackouts and can reset multi-monitor layouts).
3. **Auto Color Management (ACM) & HDR on Win11 24H2/25H2:**
   - Windows 11 24H2 decoupled HDR and WCG/ACM states and added `DISPLAYCONFIG_DEVICE_INFO_GET_ADVANCED_COLOR_INFO_2` (enum value `15`), `SET_HDR_STATE` (`16`), and `SET_WCG_STATE` (`17`).
   - 24H2/25H2 updates occasionally enable ACM by default on wide-gamut displays (clamping AdobeRGB/DCI-P3 to sRGB or conflicting with `novideo_srgb`). Meanwhile, running HDR without a Windows HDR Calibration `.icc` profile causes highlight clipping in games querying display luminance metadata. Both are cleanly detectable read-only (`ADV-20`).
4. **Multi-Monitor Mixed-Hz on 24H2/25H2:**
   - Mixed-Hz topologies (e.g., 240 Hz primary + 60 Hz secondary) remain a primary trigger for windowed VRR desync and DWM/Chromium stutter when MPO or Independent Flip breaks. Best flagged read-only (`ADV-22`) with actionable guidance (`OPT-28`, `Win+P` single-display mode for competitive play, or matching integer-divisible refresh rates).

---

## 4. `NEW READ-ONLY ADVISORIES` (Zero Writes, 100% AMSI-Safe)

All five advisories use `trim` v2.0's already-certified AMSI-benign `user32.dll::QueryDisplayConfig` / `DisplayConfigGetDeviceInfo` P/Invoke or pure read-only registry/filesystem checks (zero `DeviceIoControl`, zero `nvapi`, zero `D3DKMT`).

| ID | Classification | Advisory Check | Exact Detection Mechanism (Zero Writes) | Actionable User Guidance |
| :--- | :--- | :--- | :--- | :--- |
| `ADV-19` | `NEW READ-ONLY ADVISORY` | **Dynamic Refresh Rate (DRR) Active** | `user32.dll::QueryDisplayConfig` -> inspect `DISPLAYCONFIG_PATH_INFO.flags` for `DISPLAYCONFIG_PATH_BOOST_REFRESH_RATE` (`0x10000000`) on active paths. | Switch from *Dynamic* to a fixed maximum refresh rate in `Settings > System > Display > Advanced display` to prevent mid-game 60 Hz downclocking and VRR stutter. |
| `ADV-20` | `NEW READ-ONLY ADVISORY` | **Uncalibrated HDR or Active Win11 24H2+ Auto Color Management (ACM)** | `user32.dll::DisplayConfigGetDeviceInfo` with `DISPLAYCONFIG_DEVICE_INFO_GET_ADVANCED_COLOR_INFO_2` (Type `15` on `Build >= 26100`; fallback Type `9`). If HDR active, verify existence of calibrated `.icc` in `%SystemRoot%\System32\spool\drivers\color\` or `%LOCALAPPDATA%\Packages\MicrosoftCorporationII.WindowsHDRCalibration_*\LocalState\`. If WCG/ACM active in SDR, note ACM status. | Run the Microsoft Store *Windows HDR Calibration* app if HDR is uncalibrated; if wide-gamut colors appear washed out or `novideo_srgb` conflicts, disable *Automatically manage color for apps* in Display Settings. |
| `ADV-21` | `NEW READ-ONLY ADVISORY` | **Legacy Global FSO Disablement Detected** | Read `HKCU*\System\GameConfigStore\GameDVR_FSEBehaviorMode` (`== 2`) or `GameDVR_DXGIHonorFSEWindowsCompatible` (`== 1`). | Warn that legacy global FSO disablement breaks DXGI Flip Model, MPO Independent Flip, Windowed VRR, and AutoHDR on Win11 24H2/25H2; offer `OPT-29` repair. |
| `ADV-22` | `NEW READ-ONLY ADVISORY` | **Multi-Monitor Mixed-Refresh-Rate Topology** | `QueryDisplayConfig` / `EnumDisplaySettings` across all active displays -> flag if `>= 2` active monitors have mismatched refresh rates (e.g., `>= 120 Hz` primary + `<= 75 Hz` secondary). | Note mixed-Hz DWM/VRR frame-pacing hazard; recommend keeping MPO + Independent Flip healthy (`OPT-28`), disabling hardware acceleration on secondary-monitor Chromium/Discord if hitching occurs, or using `Win+P` -> *PC screen only* for competitive sessions. |
| `ADV-23` | `NEW READ-ONLY ADVISORY` | **Display Pipeline Feature Mismatch (VRR / Windowed Optimizations / HAGS)** | On `>= 120 Hz` displays, flag if `DirectXUserGlobalSettings` explicitly has `VRROptimizeEnable=0` or `SwapEffectUpgradeEnable=0`, OR if an RTX 40/50 GPU has `HwSchMode=1` (explicitly disabled, blocking DLSS Frame Gen / Reflex 2). | Report the exact disabled pipeline toggle and remind VRR users of the Blur Busters frame-pacing baseline (G-Sync/FreeSync + driver V-Sync On + Reflex / Anti-Lag 2 or 3–5 FPS cap below max Hz). |

---

## 5. Implementation Priority for `trim` v3.0

1. **Must-Fix (`OPT-22`):** Decouple `OverlayMinFPS = 0` from `OPT-22` and add `Build >= 26200` branching to write `HKLM\SYSTEM\CurrentControlSet\Control\GraphicsDrivers\DisableOverlays = 1` on Win11 25H2+.
2. **High-Value Zero-Risk Additions (`ADV-19` through `ADV-23`):** Extend the existing `user32.dll::QueryDisplayConfig` helper (already used by `ADV-14`) to emit all 5 display-pipeline advisories with zero new AMSI surface.
3. **Optional Repair (`OPT-29`):** Add opt-in FSO global-disable repair triggered only when `ADV-21` fires.
4. **Tier 3 Hardening:** Explicitly add `EnablePreemption`, `EnableMidGfxPreemption`, `MaxQueuedFrames`, `RmGpsPsEnablePerCpuCoreDpc`, and `DisableWriteCombining` to the Tier 3 permanent-exclusion list in `TWEAK-CATALOG.md`.

# Research Report: GPU, Display, DirectX, DWM, and Input Latency (Windows 10/11 — 2024–2026)

> **Scope:** Single-file Windows 10/11 (22H2 / 23H2 / 24H2+) one-click optimizer.
> **Design Principle:** Maximize proven latency, frame-pacing, and stability gains with zero regressions to DRM, VRR, Frame Generation, dual-CCD X3D core parking, Modern Standby, or high-polling-rate input devices.

---

## Quick Decision Matrix for the One-Click Optimizer

| Category | Apply Automatically in One-Click? | Condition / Guard |
|---|---|---|
| **1. PROVEN SAFE** | **Yes** | Apply with OS/chassis checks noted below; every tweak has an exact revert path. |
| **2. CONDITIONAL / VENDOR-SPECIFIC** | **Only if guard matches** (or expose as opt-in toggle) | Requires GPU vendor, chassis (Desktop vs Laptop), or user-workflow detection. |
| **3. MYTH / PLACEBO / DANGEROUS** | **Never** | Explicitly blocked from one-click execution; document why if users request it. |

---

## 1. PROVEN SAFE Tweaks (Include in One-Click Optimizer)

### 1.1 Disable Game DVR Background Recording (Without Breaking Xbox Game Bar)
* **Why it works:** Disables the continuous GPU/CPU video ring-buffer ("Record what happened" / background capture) that consumes VRAM bandwidth, NVENC/AMF encoder cycles, and adds frame-time variance, **while preserving the Xbox Game Bar UWP package and Game Mode hooks** required by AMD's 3D V-Cache Performance Optimizer on dual-CCD X3D CPUs (Ryzen 9 7950X3D, 7900X3D, 9950X3D, 9900X3D).
* **OS / Vendor Conditions:** Windows 10 & Windows 11 (all builds, all GPU/CPU vendors).
* **Exact Registry Paths & Values:**
  ```reg
  [HKEY_CURRENT_USER\System\GameConfigStore]
  "GameDVR_Enabled"=dword:00000000

  [HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\GameDVR]
  "AppCaptureEnabled"=dword:00000000
  "HistoricalCaptureEnabled"=dword:00000000
  ```
* **Critical Guardrail:** **Do NOT** uninstall `Microsoft.XboxGamingOverlay` (`Remove-AppxPackage`) and **do NOT** set `HKLM\SOFTWARE\Policies\Microsoft\Windows\GameDVR\AllowGameDVR=0` if an AMD dual-CCD X3D CPU is detected (or in general, since disabling background capture in HKCU already eliminates the recording overhead without breaking Game Bar's game-detection service or Win+G overlays).
* **Revert Path:**
  ```reg
  [HKEY_CURRENT_USER\System\GameConfigStore]
  "GameDVR_Enabled"=dword:00000001

  [HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\GameDVR]
  "AppCaptureEnabled"=dword:00000001
  "HistoricalCaptureEnabled"=dword:00000000
  ```

---

### 1.2 Ensure Windows Game Mode Is Enabled
* **Why it works:** On Windows 10 (1903+) and Windows 11 (23H2/24H2), Game Mode suppresses Windows Update driver restarts/notifications during gameplay, stabilizes background thread scheduling, and is **mandatory** alongside Game Bar for AMD dual-CCD X3D core parking.
* **OS / Vendor Conditions:** Windows 10 & Windows 11 (all vendors).
* **Exact Registry Path & Value:**
  ```reg
  [HKEY_CURRENT_USER\Software\Microsoft\GameBar]
  "AutoGameModeEnabled"=dword:00000001
  ```
* **Revert Path:** Set `"AutoGameModeEnabled"=dword:00000000` (or restore backed-up value).

---

### 1.3 Enable "Optimizations for Windowed Games" (DXGI Flip-Model Upgrade)
* **Why it works:** Upgrades legacy DirectX 10 and DirectX 11 games running in Windowed or Borderless Windowed mode from the legacy **bitblt (blt-model)** presentation path to modern **DXGI flip-model (`DXGI_SWAP_EFFECT_FLIP_DISCARD`)**. Per Microsoft DirectX documentation, this enables **Independent Flip** (bypassing DWM composition overhead), reduces frame presentation latency by ~1+ frame, and unlocks Auto HDR and VRR (G-Sync / FreeSync) in windowed mode.
* **OS / Vendor Conditions:** **Windows 11 22H2 / 23H2 / 24H2+ only** (feature does not exist on Windows 10). Safe across NVIDIA, AMD, and Intel GPUs.
* **Exact Registry Path & Value:**
  ```reg
  [HKEY_CURRENT_USER\Software\Microsoft\DirectX\UserGpuPreferences]
  "DirectXUserGlobalSettings"="SwapEffectUpgradeEnable=1;"
  ```
* **Implementation Guardrail (Token Preservation):** `DirectXUserGlobalSettings` is a **semicolon-delimited key=value string** that may already contain other flags such as `VRROptimizeEnable=1;` or `AutoHDREnable=1;`. The optimizer **must parse and update/append** `SwapEffectUpgradeEnable=1;` rather than blindly overwriting the entire string!
* **Revert Path:** Replace `SwapEffectUpgradeEnable=1;` with `SwapEffectUpgradeEnable=0;` (or restore original string value).

---

### 1.4 Verify / Enable Message Signaled Interrupts (MSI Mode) on GPU
* **Why it works:** Switches PCIe GPU interrupts from legacy line-based shared IRQs to memory-mapped Message Signaled Interrupts, eliminating IRQ sharing contention and reducing DPC/ISR latency spikes.
* **OS / Vendor Conditions:** Windows 10 & Windows 11. **Note:** Modern NVIDIA (RTX 20/30/40/50), AMD (RX 5000/6000/7000/9000), and Intel Arc drivers enable MSI mode by default on modern builds, but older drivers, clean OS upgrades, or certain PCIe configurations can still leave `MSISupported` unset or `0`.
* **Exact Registry Path & Detection:**
  1. Enumerate display adapters via `HKLM\SYSTEM\CurrentControlSet\Enum\PCI\<VEN_DEV_SUBSYS>\<Instance>\Device Parameters\Interrupt Management\MessageSignaledInterruptProperties` (matched via WMI `Win32_VideoController.PNPDeviceID` starting with `PCI\`).
  2. Only modify if the `MessageSignaledInterruptProperties` key already exists (confirming hardware/driver MSI capability) and `MSISupported` is `0` or missing.
  3. Set:
     ```reg
     "MSISupported"=dword:00000001
     ```
* **Guardrail:** **Do NOT** blindly force `Affinity Policy\DevicePriority` to `High (3)`—changing interrupt priority on GPUs can starve audio/USB/network ISRs and cause audio crackling or mouse hitching. Only enable `MSISupported=1`. Requires reboot.
* **Revert Path:** Restore original `MSISupported` value (or delete if it did not exist) and reboot.

---

### 1.5 Disable USB Selective Suspend (AC Power — Desktops & Plugged-In Laptops)
* **Why it works:** Prevents Windows from placing idle USB hubs and ports into low-power suspend states, eliminating "cold-start" wake latency, micro-stutters, and erratic polling-rate drops on gaming mice (especially 1000Hz–8000Hz mice), keyboards, and USB audio DACs.
* **OS / Vendor Conditions:** Windows 10 & Windows 11.
  * **Desktops:** Apply to both AC and DC (desktop has no battery).
  * **Laptops:** Apply to **AC (plugged-in) only**; leave **DC (battery)** at `1` (Enabled) to preserve battery life and Modern Standby (S0ix) power budgets.
* **Exact Commands:**
  ```powershell
  # Disable USB Selective Suspend on AC (Plugged In)
  powercfg /SETACVALUEINDEX SCHEME_CURRENT 2a737441-1930-4402-8d77-b2bebba308a3 48e6b7a6-50f5-4782-a5d4-53bb8f07e226 0

  # Desktop only: also disable on DC
  # powercfg /SETDCVALUEINDEX SCHEME_CURRENT 2a737441-1930-4402-8d77-b2bebba308a3 48e6b7a6-50f5-4782-a5d4-53bb8f07e226 0

  # Apply active scheme
  powercfg /SetActive SCHEME_CURRENT
  ```
* **Revert Path:**
  ```powershell
  powercfg /SETACVALUEINDEX SCHEME_CURRENT 2a737441-1930-4402-8d77-b2bebba308a3 48e6b7a6-50f5-4782-a5d4-53bb8f07e226 1
  powercfg /SETDCVALUEINDEX SCHEME_CURRENT 2a737441-1930-4402-8d77-b2bebba308a3 48e6b7a6-50f5-4782-a5d4-53bb8f07e226 1
  powercfg /SetActive SCHEME_CURRENT
  ```

---

### 1.6 Disable Mouse Acceleration ("Enhance Pointer Precision")
* **Why it works:** Disables Windows' non-linear velocity-based cursor acceleration curve, ensuring a 1:1 linear mapping between physical mouse counts and cursor movement for desktop use and games that do not use Raw Input (`WM_INPUT`).
* **OS / Vendor Conditions:** Windows 10 & Windows 11. Safe on desktops and laptops (Windows Precision Touchpads maintain their own separate acceleration/gesture stack and are unaffected by legacy `Control Panel\Mouse` keys).
* **Exact Registry Paths & Immediate Apply:**
  ```reg
  [HKEY_CURRENT_USER\Control Panel\Mouse]
  "MouseSpeed"="0"
  "MouseThreshold1"="0"
  "MouseThreshold2"="0"
  ```
  Apply immediately without logoff via Win32 API `SystemParametersInfoW(SPI_SETMOUSE = 0x0004, 0, int[]{0, 0, 0}, SPIF_UPDATEINIFILE | SPIF_SENDCHANGE)`.
* **Guardrail:** **Do NOT** modify `MouseSensitivity` (Windows default `"10"` = 6/11 notch = 1:1 pixel scaling) unless the user explicitly asks, so custom desktop sensitivity is preserved.
* **Revert Path:** Restore backed-up values (Windows default: `MouseSpeed="1"`, `MouseThreshold1="6"`, `MouseThreshold2="10"`) and invoke `SPI_SETMOUSE`.

---

### 1.7 Disable NVIDIA Telemetry Tasks (If Present — Without Touching Core Driver Containers)
* **Why it works:** Removes periodic background crash/usage reporting overhead from legacy GeForce Experience / NVIDIA App telemetry tasks without impacting the display driver, NVIDIA Control Panel, ShadowPlay/Overlay, or Reflex.
* **OS / Vendor Conditions:** NVIDIA GPUs only. Note: Modern standalone NVIDIA Game Ready drivers (550+/560+/570+) no longer install the legacy `NvTelemetryContainer` service by default; telemetry now mostly lives in scheduled tasks (`\NvTmRep_*`, `\NvTmMon_*`) if GeForce Experience / NVIDIA App is installed.
* **Exact Commands (Safe Existence Check):**
  ```powershell
  # Disable legacy telemetry service only if it exists
  if (Get-Service -Name "NvTelemetryContainer" -ErrorAction SilentlyContinue) {
      Stop-Service -Name "NvTelemetryContainer" -Force -ErrorAction SilentlyContinue
      Set-Service -Name "NvTelemetryContainer" -StartupType Disabled
  }
  # Disable NVIDIA telemetry scheduled tasks only if present
  Get-ScheduledTask -TaskName "NvTmRep*","NvTmMon*" -ErrorAction SilentlyContinue | Disable-ScheduledTask
  ```
* **Critical Guardrail:** **NEVER** disable `NVDisplay.ContainerLocalSystem` (breaks NVIDIA Control Panel and display topology events) or `NvContainerLocalSystem` if the user uses NVIDIA App / ShadowPlay / Broadcast.
* **Revert Path:** `Set-Service NvTelemetryContainer -StartupType Automatic` (if existed) and `Enable-ScheduledTask` on the saved task names.

---

## 2. CONDITIONAL / VENDOR-SPECIFIC Tweaks (Apply Only When Guard Matches or As Opt-In)

### 2.1 Hardware-Accelerated GPU Scheduling (HAGS / `HwSchMode`)
* **Registry Path:** `HKEY_LOCAL_MACHINE\SYSTEM\CurrentControlSet\Control\GraphicsDrivers` -> `HwSchMode` (DWORD: `2` = Enabled, `1` = Disabled). Requires reboot.
* **Why it is Conditional (2024–2026 Reality):**
  * **NVIDIA RTX 40-Series (Ada) & RTX 50-Series (Blackwell): MUST BE ENABLED (`2`).** HAGS is a **hard requirement** for DLSS 3/4 Frame Generation and Multi-Frame Generation; disabling HAGS grays out Frame Generation in games.
  * **NVIDIA RTX 30-Series & Older:** Enabled (`2`) is Windows 11 default and generally fine, though users running **OBS Studio** or **PCVR** on VRAM-limited cards (8GB) occasionally see encoder/VR frame-pacing stutters that resolve when HAGS is off (`1`).
  * **AMD Radeon (RX 6000 / 7000 / 9000 Series):** Windows 11 enables HAGS by default on supported drivers, and it helps DX12/async workloads, **but** AMD + HAGS has well-documented conflicts with **OBS Studio AMF recording** (frame duplication/preview stutter), **PCVR**, and hardware-accelerated browser video playback alongside games. **Do not force-change on AMD** in one-click mode; keep OS default or offer an opt-in toggle for OBS/VR troubleshooting.
  * **Intel Arc (A-Series / B-Series):** Keep **Enabled (`2`)** by default; pairs with Intel Deep Link / QuickSync, provided OBS is run as Administrator and games are FPS-capped below monitor refresh.
  * **Laptops (Optimus / MSHybrid):** Keep OS default (`2` on Win11). Only toggle to `1` if diagnosing hybrid iGPU+dGPU stutter.
* **Optimizer Rule:** Detect GPU via WMI (`Win32_VideoController`). On **NVIDIA RTX 40/50**, ensure `HwSchMode=2`. On **NVIDIA RTX 20/30, AMD, and Intel**, leave OS default untouched in one-click mode (log current state and provide an opt-in toggle).
* **Revert Path:** Restore backed-up `HwSchMode` value and reboot.

---

### 2.2 Multi-Plane Overlay (MPO) — Leave Enabled by Default; Opt-In Troubleshooting Only
* **Current 2024–2026 Windows 11 (23H2/24H2) Status:**
  * MPO allows the display controller to hardware-composite games, video, and overlays (Discord, volume HUD, Game Bar) on separate hardware planes. **DirectX Flip Model + MPO** is what enables **Hardware Composed: Independent Flip** for borderless windowed games, matching exclusive fullscreen latency while keeping instant Alt-Tab and VRR working smoothly.
  * **Do NOT blindly disable MPO in a one-click optimizer.** Disabling MPO forces borderless games and overlays back into heavier DWM software composition, increasing input latency when overlays appear, raising power consumption, and occasionally breaking VRR handshakes in DX12 titles.
  * **When Opt-In Disable Is Justified:** Windows 11 24H2 (WDDM 3.2) still exhibits MPO plane-switching bugs on certain multi-monitor / VRR setups—specifically **Chromium/Electron app partial freezes** (Chrome, Discord, VS Code, Steam) after Alt-Tabbing out of games, random black flashes, or VRR micro-stutters.
* **Opt-In Troubleshooting Registry Path (Win11 24H2-compatible):**
  ```reg
  [HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\Windows\Dwm]
  "OverlayTestMode"=dword:00000005
  "OverlayMinFPS"=dword:00000000
  ```
  *(Note: On Win11 24H2, `OverlayTestMode=5` alone is sometimes partially bypassed; pairing it with `OverlayMinFPS=0` or testing `OverlayMinFPS=0` alone first—which keeps low-FPS apps in hardware overlay planes without disabling MPO entirely—is the cleanest troubleshooting progression. Requires reboot.)*
* **Revert Path:** Delete both `OverlayTestMode` and `OverlayMinFPS` values under `HKLM\SOFTWARE\Microsoft\Windows\Dwm` and reboot.

---

### 2.3 HID / USB Device Power Management (`EnhancedPowerManagementEnabled` & `SelectiveSuspendEnabled`)
* **Registry Path:** `HKLM\SYSTEM\CurrentControlSet\Enum\USB\<VID_PID>\<Instance>\Device Parameters` (and matching `HID` USB-backed mouse/keyboard nodes).
* **Values:**
  ```reg
  "EnhancedPowerManagementEnabled"=dword:00000000
  "SelectiveSuspendEnabled"=dword:00000000
  ```
* **Why it is Conditional (Desktop vs Laptop):**
  * **Desktops (Safe to apply to USB HID input devices):** Prevents Windows from putting gaming mouse/keyboard receivers into D2/D3 sleep, eliminating wake-up stutter and 4kHz/8kHz polling drops.
  * **Laptops (Modern Standby / S0ix Risk):** Blanket-disabling `EnhancedPowerManagementEnabled` across all USB/HID devices (including internal webcams, fingerprint readers, touchscreens, and Bluetooth radios) can **prevent the CPU from entering deep S0ix sleep states**, causing severe overnight battery drain and hot-bag syndrome.
* **Optimizer Rule:** On **Desktops**, disable `EnhancedPowerManagementEnabled` and `SelectiveSuspendEnabled` strictly on active USB HID mouse/keyboard/controller devices (never blindly on all USB devices). On **Laptops**, skip in one-click mode (rely on AC-only USB Selective Suspend in Section 1.5).
* **Revert Path:** Restore backed-up DWORD values (`1`) for each modified device instance and replug/reboot.

---

### 2.4 AMD-Specific Tweaks (ULPS, Shader Cache, Crash Defender, External Events)
* **AMD ULPS (`EnableUlps=0`) — Desktop-Only Conditional:**
  * **Path:** `HKLM\SYSTEM\CurrentControlSet\Control\Class\{4d36e968-e325-11ce-bfc1-08002be10318}\000X` (where `DriverDesc` matches AMD Radeon).
  * **Why Conditional:** Disabling ULPS (`EnableUlps=0`) fixes black screens, sleep-wake lockups, and idle clock-ramp stutters on **desktop** AMD GPUs. **Never disable ULPS on AMD laptops (PowerXpress / SmartShift)**, where ULPS is required to power down the dGPU on battery. Note: AMD driver updates reset this key to `1`.
  * **Revert:** Set `EnableUlps=dword:00000001` and reboot.
* **AMD Shader Cache (`ShaderCache` under `...\000X\UMD`) — Opt-In Only:**
  * Setting `ShaderCache` from `"AMD Optimized"` (`31 00`) to `"Always On"` (`32 00`) can smooth DX11 shader compilation stutters in specific titles, but is not universally needed on modern Adrenalin drivers and resets on driver updates. Prefer advising users to use Adrenalin's Reset Shader Cache if stutters occur after driver updates.
* **AMD Crash Defender Service & `AMD External Events Utility`:**
  * **Do NOT disable `AMD External Events Utility`** in a one-click optimizer—it handles FreeSync/VRR, hotkeys, and display-mode events in Adrenalin.
  * **AMD Crash Defender Service (`AMD Crash Defender Service`)** is strictly an opt-in troubleshooting toggle if a user hits false-positive TDR/crash loops; disabling it removes TDR safe-recovery protection.

---

### 2.5 NVIDIA-Specific Tweaks (Shader Cache, Power Management, G-Sync/VRR, Laptop Optimus/MUX)
* **Shader Cache Size:** NVIDIA raised default driver cache limits (10GB–16GB in recent driver branches) and manages cache size via **NVAPI / DRS profiles** (`nvdrsdb0.bin`/`nvdrsdb1.bin`), not a standard documented registry key. Do **not** inject undocumented registry keys for NVIDIA shader cache; recommend setting `10 GB` or `Unlimited` via NVIDIA Control Panel / NVIDIA App if the user plays many Unreal Engine / DX12 titles.
* **Power Management Mode:** Keep global setting at **Normal** (allows idle downclocking to P8, saving 20–50W and heat); set **Prefer Maximum Performance** per-game only for competitive titles with low GPU utilization.
* **G-Sync / FreeSync / VRR + Latency Best Practice (Blur Busters Verified):**
  * For lowest tear-free latency: **G-Sync/VRR ON + V-Sync ON in GPU Control Panel (OFF in-game) + In-Game FPS Cap 3–5% below max refresh rate (or NVIDIA Reflex ON, which auto-caps below refresh)**.
  * Never force-disable VRR or V-Sync globally via script, as it breaks VRR frame pacing.
* **Laptop Optimus / MUX Switch / Advanced Optimus:**
  * Traditional Optimus routes dGPU frames through the iGPU (`dGPU -> iGPU -> DWM -> Display`), adding 1+ frame of latency and 5–15% FPS loss.
  * This is controlled by hardware **MUX Switch** or **Advanced Optimus** (via BIOS, OEM tool, or NVIDIA Control Panel *Manage Display Mode*), not a generic Windows registry key. The optimizer should **detect hybrid graphics** (both Intel/AMD iGPU + NVIDIA/AMD dGPU present) and **avoid** desktop-only power/ULPS/P0 tweaks while surfacing a one-line advisory to enable MUX/dGPU-only mode for competitive gaming.

---

### 2.6 Intel Arc / Intel iGPU Specifics
* **Resizable BAR (ReBAR) Detection (Advisory Check):** Intel Arc (Alchemist A-Series / Battlemage B-Series) is **architecturally dependent on Resizable BAR**—without it, Arc loses 20–40% performance with severe frame-time spikes. ReBAR is a UEFI/BIOS setting (`Above 4G Decoding` + `Resizable BAR` + GPT/UEFI without CSM) and cannot be enabled via Windows registry. The optimizer should detect Intel Arc GPUs and warn the user if ReBAR is not active.
* **Services / Overlays:** Do not disable core Intel Graphics Software / Arc Control services; advise disabling stacked overlays (Arc + Discord + Steam + Game Bar simultaneously).

---

## 3. MYTH / PLACEBO / DANGEROUS Tweaks (Explicitly REJECTED)

| Tweak / Registry Key | Classification | Why It Is Rejected |
|---|---|---|
| **`MouseDataQueueSize` / `KeyboardDataQueueSize` lowered (e.g., 16, 20, 30)** (`HKLM\...\Services\mouclass\Parameters`) | **MYTH & DANGEROUS** | Does **not** reduce input latency—the buffer is drained as fast as the OS reads packets. Lowering it below Windows defaults causes **buffer overflows, dropped mouse inputs, missed clicks, and cursor stuttering**, especially on 1000Hz–8000Hz gaming mice during CPU spikes. Leave unset (Windows default). |
| **Globally disabling Fullscreen Optimizations (FSO)** (`GameDVR_FSEBehaviorMode=2`, `GameDVR_DXGIHonorFSEWindowsCompatible=1`, `GameDVR_HonorUserFSEBehaviorMode=1`) | **MYTH / OBSOLETE** | Per Microsoft's *"Demystifying Fullscreen Optimizations"* and Blur Busters testing, FSO + DXGI Flip Model (Independent Flip) matches Exclusive Fullscreen latency on Windows 10/11 while preserving instant Alt-Tab, VRR, Auto HDR, and overlays. Global registry overrides are partially ignored on modern Win11 builds and break DX12/flip-model behavior. Only disable FSO per-`.exe` (`Compatibility -> Disable fullscreen optimizations`) for specific broken legacy DX9/DX11 games. |
| **Blindly disabling MPO globally** (`OverlayTestMode=5` / `DisableMultiplaneOverlay=1`) | **DANGEROUS / REGRESSION** | Breaks Hardware Composed Independent Flip for borderless games and overlays, increasing latency and power draw. Only use as an opt-in troubleshooting fix for active Win11 24H2 Chromium/VRR bugs. |
| **Forcing NVIDIA P0 Power State globally** (`DisableDynamicPstate=1` / NVIDIA Profile Inspector P0 force) | **DANGEROUS / HARMFUL** | Locks GPU core and VRAM to max 3D clocks 24/7 even on the desktop, wasting 30–80W+ at idle, raising temps/fan noise/wear, and destroying laptop battery life. Modern RTX GPUs boost from P8 to P0 in microseconds under load. |
| **Disabling HDCP (`RMHdcpKeyglobZero=1`)** | **DANGEROUS (Breaks DRM)** | Breaks hardware DRM handshakes, causing **Netflix, Amazon Prime Video, Disney+, Apple TV+, and Blu-ray playback to fail** (black screens / Error D7361 / downgraded SD resolution) with zero measurable gaming FPS gain. |
| **Changing `dwm.exe` process priority (High / Low / Realtime) or killing `dwm.exe`** | **MYTH & UNSTABLE** | `dwm.exe` relies on MMCSS and WDDM GPU synchronization. Altering its priority causes alt-tab hangs, black screens, or severe frame-pacing stutter; killing it crashes the desktop session on Windows 10/11. |
| **DWM `MaxQueuedFrames` / `ThreadPriority` registry hacks** | **MYTH / OBSOLETE** | Ignored by modern DX12/Vulkan/Flip-Model pipelines or actively breaks frame pacing and tools like Lossless Scaling. Use **NVIDIA Reflex** or **AMD Anti-Lag** instead. |
| **Uninstalling Xbox Game Bar (`Remove-AppxPackage Microsoft.XboxGamingOverlay`)** | **DANGEROUS (X3D Regression)** | Breaks AMD 3D V-Cache core parking on dual-CCD Ryzen 9 X3D CPUs (7950X3D/9950X3D), causing games to schedule onto the non-V-Cache CCD and tanking FPS. Disable background recording (`AppCaptureEnabled=0`, `GameDVR_Enabled=0`) instead. |
| **MarkC Mouse Acceleration Fix on Windows 10/11** | **PLACEBO / OBSOLETE** | Unnecessary when `MouseSpeed=0` (Enhance Pointer Precision off) and modern games use Raw Input (`WM_INPUT`). |
| **Disabling `AMD External Events Utility` or `NVDisplay.ContainerLocalSystem`** | **DANGEROUS** | Breaks FreeSync/VRR, display hotkeys, NVIDIA Control Panel, and display-mode switching. |

---

## 4. Implementation Guardrails for the Single-File Optimizer

Before applying any tweak from this slice, the optimizer should run these lightweight detection checks:
1. **OS Build Check:** `[Environment]::OSVersion.Version.Build` — apply `SwapEffectUpgradeEnable=1;` **only** on Windows 11 (`Build >= 22000`).
2. **Chassis Check (Desktop vs Laptop):** Check `Win32_Battery` / `Win32_SystemEnclosure.ChassisTypes` — on laptops, restrict USB Selective Suspend disable to **AC only** and skip HID `EnhancedPowerManagementEnabled=0` and AMD `EnableUlps=0`.
3. **GPU Vendor & Hybrid Check:** Query `Win32_VideoController` (`PNPDeviceID` `VEN_10DE` = NVIDIA, `VEN_1002` = AMD, `VEN_8086` = Intel).
   * If NVIDIA RTX 40/50 detected -> ensure `HwSchMode=2` (for DLSS Frame Generation).
   * If both iGPU + dGPU detected -> flag as Hybrid/Optimus; skip ULPS/desktop-only GPU power tweaks.
   * If Intel Arc detected -> run advisory check for Resizable BAR.
4. **CPU Dual-CCD X3D Guard:** Never uninstall Xbox Game Bar or set `AllowGameDVR=0` policy; only disable background capture (`GameDVR_Enabled=0`, `AppCaptureEnabled=0`).
5. **Backup-First Revertability:** Snapshot every modified registry value, powercfg AC/DC index, and service start type to a timestamped JSON/reg backup before writing changes so one-click revert is 100% deterministic.

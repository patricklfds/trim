# Completeness Gap Audit: Kernel, CPU, GPU, Storage, Audio, and Input

**Audit target:** `research/00-MASTER-SPEC.md`  
**Scope:** Identify every proven, safe Windows 10/11 (including 24H2/25H2) hardware, kernel, GPU, storage, audio, and input tweak missing from `00-MASTER-SPEC.md`, classify each into **Tier 1 (Safe Default)**, **Tier 2 (Hardware-Gated Auto or Explicit Opt-In)**, or **Tier 3 (Myth / Placebo / Unsafe)**, and specify exact commands/registry paths, predicates, revert actions, and 2024–2026 evidence.

---

## Executive Summary of Gaps Found

| Category | New Tier 1 (Default Safe) | New Tier 2 (Auto-Gated / Opt-In) | Already Covered in `00-MASTER-SPEC.md` | Rejected as Tier 3 (Myth / Unsafe) |
| :--- | :--- | :--- | :--- | :--- |
| **MMCSS / Kernel** | None | None | `SystemResponsiveness=10`, `NetworkThrottlingIndex=0xFFFFFFFF` | MMCSS `Games` subkeys (`GPU Priority`, `SFIO Priority`, `Clock Rate`, `Priority`, `Scheduling Category`, `Background Only`, `Latency Sensitive`), `PowerThrottlingOff=1`, `nvmedisk.sys` FeatureManagement hack |
| **Audio** | Disable audio ducking (`UserDuckingPreference=3`) | None | — | Global `Disable_SysFx` / disable audio enhancements, disabling WASAPI Exclusive Mode, `audiodg.exe` priority/affinity pinning |
| **Input & Gaming QoL** | Bitwise-clear `*_HOTKEYACTIVE` (`0x4`) on Sticky/Filter/Toggle/Mouse Keys; Disable Game Bar controller Nexus popup (`UseNexusForGameBarEnabled=0`) | **Auto-Gated:** Duplicate `GameInput Service` legacy redistributable cleanup | Mouse acceleration off, USB Selective Suspend off, Game DVR off | `GameDVR_DXGIHonorFSEWindowsCompatible` / `GameDVR_HonorUserFSEBehaviorMode`, Pointer Shadow (`SPI_SETCURSORSHADOW`) as gaming tweak, global High DPI scaling override |
| **GPU & Display** | Enable VRR optimization (`VRROptimizeEnable=1;` in `DirectXUserGlobalSettings`); Pre-flight Display Refresh Rate check (read-only) | **Opt-In:** `AutoHDREnable`, `EnableTransparency=0` (or iGPU-gated), 24H2 MPO pair (`OverlayMinFPS=0` + `OverlayTestMode=5`), manual shader cache reset | `SwapEffectUpgradeEnable=1;`, GPU MSI mode, HAGS (RTX 40/50), AMD `EnableUlps=0` | Global NVIDIA "Prefer Maximum Performance", raw registry NVIDIA Shader Cache Size edits, automatic shader cache deletion |
| **Storage & Power** | Disable Fast Startup (`HiberbootEnabled=0`); Pre-flight `BypassIO` DirectStorage check (read-only) | **Auto-Gated:** Secondary NVMe Idle Timeout (`0` on AC when >1 NVMe); **Opt-In:** `powercfg /h off` (desktop only), Storage Sense temp-only policy, safe temp/WU cache purge | Primary NVMe Idle Timeout `0`, `DisableDeleteNotify=0`, `fsutil behavior set memoryusage 2` (`NtfsMemoryUsage=2`) | Auto-disabling hibernation on laptops, Storage Sense auto-deleting Downloads/Recycle Bin |

---

## 1. New Tier 1 Additions (Proven-Safe Default Profile)

### 1.1 Disable Windows Audio Communications Ducking
- **Gap:** Missing from `00-MASTER-SPEC.md`. Windows defaults to reducing all other system/game audio by 50% (`2`) whenever a VoIP app (Discord, Teams, Zoom, in-game voice) opens a communications stream.
- **Registry Path:** `HKCU\Software\Microsoft\Multimedia\Audio`
- **Value:** `UserDuckingPreference` (`REG_DWORD`) = `3` (`Do nothing`)
- **OS / Hardware Predicate:** All Windows 10 and Windows 11 machines.
- **Revert Action:** Restore snapshot value (Windows default is `2` = reduce volume by 50%; delete value if it did not exist prior).
- **Evidence:** Official Windows Multimedia Audio setting exposed in `mmsys.cpl` -> Communications tab. Eliminates sudden 50–80% game audio drops during voice chat with zero audio stack or APO side effects.

### 1.2 Disable Accessibility Keyboard Shortcut Popups (Bitwise `*_HOTKEYACTIVE` Clear)
- **Gap:** Missing from `00-MASTER-SPEC.md`. Pressing Shift 5× (Sticky Keys), holding Right Shift 8s (Filter Keys), holding Num Lock 5s (Toggle Keys), or Left Alt+Left Shift+NumLock (Mouse Keys) interrupts fullscreen games with modal popups or alt-tab focus loss.
- **Registry Paths & Values (`REG_SZ` decimal bitmasks):**
  - `HKCU\Control Panel\Accessibility\StickyKeys` -> `Flags`
  - `HKCU\Control Panel\Accessibility\Keyboard Response` -> `Flags`
  - `HKCU\Control Panel\Accessibility\ToggleKeys` -> `Flags`
  - `HKCU\Control Panel\Accessibility\MouseKeys` -> `Flags`
- **Safe Bitwise Apply Logic:**
  - In `winuser.h`, bit `0x00000001` (`*_ON`) indicates the feature is actively enabled by the user, and bit `0x00000004` (`*_HOTKEYACTIVE`) enables the keyboard shortcut popup.
  - **Safety Guard:** For each subkey, parse `[int]$flags`. If `($flags -band 1) -ne 0` (the user actively uses that accessibility feature), **skip that subkey**. Otherwise compute `$newFlags = [string]($flags -band (-bnot 4))` (e.g., default `"510"` -> `"506"`, `"126"` -> `"122"`, `"62"` -> `"58"`).
- **OS / Hardware Predicate:** All Windows 10 and Windows 11 machines (per-subkey guard skips active accessibility users).
- **Revert Action:** Restore exact prior `REG_SZ` string from `manifest.json` snapshot.
- **Evidence:** Microsoft Win32 `STICKYKEYS`/`FILTERKEYS`/`TOGGLEKEYS`/`MOUSEKEYS` documentation. Bitwise clearing `0x4` preserves all user indicator/audio feedback bits and avoids hardcoding `"0"`, which could break accessibility preferences.

### 1.3 Disable Xbox Game Bar Controller Nexus/Guide Button Popup
- **Gap:** `00-MASTER-SPEC.md` disables Game DVR recording (`GameDVR_Enabled = 0`, `AppCaptureEnabled = 0`, `HistoricalCaptureEnabled = 0`) while keeping Xbox Game Bar installed (required for AMD X3D Game Mode), but omits disabling the controller Guide/Nexus button hijacking.
- **Registry Path:** `HKCU\Software\Microsoft\GameBar`
- **Value:** `UseNexusForGameBarEnabled` (`REG_DWORD`) = `0`
- **OS / Hardware Predicate:** All Windows 10 and Windows 11 machines.
- **Revert Action:** Restore prior value (default `1` or delete if absent).
- **Evidence:** Official Windows Game Bar setting (*Settings -> Gaming -> Game Bar -> "Allow your controller to open Game Bar"*). Prevents controller Guide button presses from popping Game Bar over Steam Big Picture or games without removing Game Bar or breaking AMD 3D V-Cache core parking.

### 1.4 Enable Variable Refresh Rate (VRR) Optimization in `DirectXUserGlobalSettings`
- **Gap:** `00-MASTER-SPEC.md` already updates `DirectXUserGlobalSettings` with `SwapEffectUpgradeEnable=1;` using a token-preserving parser, but omits `VRROptimizeEnable=1;`.
- **Registry Path:** `HKCU\Software\Microsoft\DirectX\UserGpuPreferences`
- **Value:** `DirectXUserGlobalSettings` (`REG_SZ`) — append or update token `VRROptimizeEnable=1;` while preserving all existing semicolon-delimited tokens (e.g., `SwapEffectUpgradeEnable=1;AutoHDREnable=...;`). Never create a standalone `VRROptimizeEnable` DWORD.
- **OS / Hardware Predicate:** Windows 10 1903+ and all Windows 11 builds.
- **Revert Action:** Restore exact prior `DirectXUserGlobalSettings` string from snapshot.
- **Evidence:** Official Windows *Display -> Graphics -> Advanced graphics -> Variable refresh rate* setting. Enables OS-managed G-Sync/FreeSync support for windowed/borderless DX11/DX12 games; acts as a harmless no-op on fixed-refresh displays.

### 1.5 Disable Fast Startup (`HiberbootEnabled = 0`)
- **Gap:** Missing from `00-MASTER-SPEC.md`. Fast Startup saves a kernel/driver hibernation snapshot on shutdown instead of performing a cold boot.
- **Registry Path:** `HKLM\SYSTEM\CurrentControlSet\Control\Session Manager\Power`
- **Value:** `HiberbootEnabled` (`REG_DWORD`) = `0`
- **OS / Hardware Predicate:** All Windows 10 and Windows 11 machines (both desktop and laptop). **Important:** Setting `HiberbootEnabled = 0` does *not* disable Hibernation (`hiberfil.sys`), so laptop critical-battery hibernate and Modern Standby Adaptive Hibernation remain 100% functional.
- **Revert Action:** Restore prior `HiberbootEnabled` value (default `1`).
- **Evidence:** Widely documented 2024–2026 Windows 11 stability win. Eliminates stale kernel/driver states across shutdowns (GPU, Wi-Fi, Bluetooth wake bugs, accumulating kernel uptime) and prevents NTFS dirty-volume corruption in dual-boot setups, at the cost of ~1–2 seconds on modern SSDs.

### 1.6 Pre-Flight Read-Only Hardware Diagnostics (Zero Writes)
Add two high-value read-only checks to the `00-MASTER-SPEC.md` pre-flight report:
1. **DirectStorage / BypassIO Readiness:** Run `fsutil bypassio state <SystemDrive>:\` (and any secondary NVMe NTFS volumes). Report `Supported` vs. any vetoing minifilter driver (e.g., BitLocker or legacy filter drivers) so gamers know if DirectStorage I/O is degraded.
2. **Display Refresh Rate Misconfiguration Check:** Query active display mode vs. max supported refresh rate via `EnumDisplaySettings` (Win32 P/Invoke). Flag if a >=120 Hz monitor is currently running at 60 Hz.

---

## 2. New Tier 2 Additions (Hardware-Gated Auto & Explicit Opt-In)

### 2.1 [Auto-Gated] Secondary NVMe Idle Timeout = `0` on AC Power
- **Gap:** `00-MASTER-SPEC.md` sets **Primary** NVMe Idle Timeout (`d639518a-e56d-4345-8af2-b9f32fb26109`) to `0` on AC power, but omits **Secondary** NVMe Idle Timeout. Many gaming PCs install games on a secondary NVMe drive.
- **Command:**
  ```cmd
  powercfg /setacvalueindex SCHEME_CURRENT SUB_DISK d3d55efd-c1ff-424e-9dc3-441be7833010 0
  powercfg /setactive SCHEME_CURRENT
  ```
- **OS / Hardware Predicate:** `AC power` setting only (`setacvalueindex`, never `setdcvalueindex` on laptops) AND `>= 2` physical NVMe disks detected (`Get-PhysicalDisk | Where-Object BusType -eq 'NVMe'`).
- **Revert Action:** Restore prior AC index captured via `powercfg /query SCHEME_CURRENT SUB_DISK d3d55efd-c1ff-424e-9dc3-441be7833010` (default `100` ms or `200` ms depending on scheme) and run `powercfg /setactive SCHEME_CURRENT`.
- **Evidence:** Prevents secondary NVMe drives (especially DRAM-less / aggressive APST PS4 controllers) from sleeping between asset loads, eliminating texture-streaming micro-stutters, `StorNVMe` timeout errors, and secondary drive disappearances on Windows 11 24H2/25H2.

### 2.2 [Auto-Gated] Windows 11 Duplicate `GameInput Service` Crash Fix
- **Gap:** Missing from `00-MASTER-SPEC.md`. A widespread 2024–2025 Windows 11 bug occurs when an older standalone `Microsoft GameInput` redistributable (`C:\Program Files (x86)\Microsoft GameInput\`) coexists with the native OS service (`C:\Windows\System32\GameInputSvc.exe`), triggering Event ID 7023 / error `-2147286779`, game crashes, stutters, and BSODs.
- **OS / Hardware Predicate:** Windows 11 AND **both** `C:\Windows\System32\GameInputSvc.exe` exists AND (`C:\Program Files (x86)\Microsoft GameInput` exists OR a legacy `Microsoft GameInput` MSI uninstall entry exists in `HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*`).
- **Apply Action:**
  1. Uninstall only the legacy `Microsoft GameInput` MSI package (`msiexec /x <ProductCode> /qn /norestart`) if present.
  2. Remove leftover `C:\Program Files (x86)\Microsoft GameInput` directory if unlocked.
  3. Verify `GameInputSvc` `ImagePath` points to `%SystemRoot%\System32\GameInputSvc.exe` and leave the native service intact (do **not** delete or disable the native `GameInputSvc`, as Xbox/MS Store titles need it).
- **Revert Action:** Log-only remediation (Windows Update / Xbox Gaming Services automatically reinstalls the current redistributable if ever needed; never removes the native OS component).
- **Evidence:** Documented across Microsoft Community and Windows 11 23H2/24H2/25H2 crash reports. Strictly gated on duplicate detection so clean systems are untouched.

### 2.3 [Explicit Opt-In] Disable Hibernation (`powercfg /h off`) — Desktop Only
- **Gap:** Missing from `00-MASTER-SPEC.md`.
- **Command:** `powercfg /h off`
- **OS / Hardware Predicate:** Explicit opt-in flag/toggle AND **Desktop chassis with no battery** (`Win32_Battery` absent). **Hard-blocked on laptops**, where hibernation is required for critical-battery shutdown protection and Modern Standby Adaptive Hibernation ("hot backpack" mitigation).
- **Revert Action:** `powercfg /h on`
- **Evidence:** Reclaims `hiberfil.sys` (typically 40–75% of RAM capacity, e.g., 12–24 GB on 32 GB desktops) and removes hibernation disk writes.

### 2.4 [Explicit Opt-In] Windows 11 24H2/25H2 MPO Mitigation Refinement
- **Update to `00-MASTER-SPEC.md`:** `00-MASTER-SPEC.md` already lists MPO troubleshooting as Tier 2 Opt-In (`OverlayTestMode = 5` / `OverlayMinFPS = 0`).
- **24H2/25H2 Exact Behavior:** On Windows 11 24H2+, `OverlayTestMode = 5` alone is frequently ignored by DWM. The opt-in toggle should apply **both** under `HKLM\SOFTWARE\Microsoft\Windows\Dwm`:
  - `OverlayTestMode` (`REG_DWORD`) = `5`
  - `OverlayMinFPS` (`REG_DWORD`) = `0`
  - *(Document `HKLM\SYSTEM\CurrentControlSet\Control\GraphicsDrivers\DisableOverlays = 1` only as a manual fallback if DWM keys do not resolve Chromium/Discord alt-tab black screens.)*
- **Revert Action:** Delete both values (or restore prior values) and reboot.
- **Evidence:** MPO lowers borderless-windowed latency when functioning properly, so it must remain Tier 2 Opt-In for users experiencing 24H2/25H2 Chromium/Discord flickering or alt-tab freezes.

### 2.5 [Explicit Opt-In / iGPU-Gated] Disable Desktop Transparency Effects
- **Gap:** Missing from `00-MASTER-SPEC.md`.
- **Registry Path:** `HKCU\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize`
- **Value:** `EnableTransparency` (`REG_DWORD`) = `0`
- **OS / Hardware Predicate:** Explicit opt-in (recommended on iGPU-only laptops/handhelds; zero measurable gaming benefit on discrete GPUs in Fullscreen/Independent Flip).
- **Revert Action:** Restore prior value (default `1`).
- **Evidence:** Removes Acrylic/Mica blur shader passes in `dwm.exe`. Measurably reduces desktop `dwm.exe` GPU spikes and idle power on iGPUs/handhelds, but alters OS visual aesthetics and yields ~0% FPS gain on discrete GPUs.

### 2.6 [Explicit Opt-In] Auto HDR Control (`AutoHDREnable`)
- **Gap:** Missing from `00-MASTER-SPEC.md`.
- **Registry Path:** `HKCU\Software\Microsoft\DirectX\UserGpuPreferences`
- **Value:** `DirectXUserGlobalSettings` (`REG_SZ`) — token `AutoHDREnable=0;` (or `1;`) via token-preserving parser.
- **OS / Hardware Predicate:** Windows 11 + Explicit opt-in only (visual preference).
- **Revert Action:** Restore prior `DirectXUserGlobalSettings` string.

### 2.7 [Explicit Opt-In] Storage Sense Temp-Only Policy & Safe Cache Cleanup (`--cleanup`)
- **Gap:** Missing from `00-MASTER-SPEC.md`.
- **Option A — Storage Sense (Temp Files Only, Reversible):**
  - Path: `HKCU\Software\Microsoft\Windows\CurrentVersion\StorageSense\Parameters\StoragePolicy`
  - Values (`REG_DWORD`): `01 = 1` (enable Storage Sense), `04 = 1` (clean unused app temp files), `2048 = 30` (monthly cadence).
  - **Hard Guard:** Never enable `32` (Downloads folder auto-delete) or `08` (Recycle Bin auto-delete) to guarantee zero user data loss.
  - **Revert Action:** Restore prior values from snapshot.
- **Option B — One-Shot Safe Cache Cleanup (`--cleanup`, Explicit Opt-In):**
  - Clean `%TEMP%` and `C:\Windows\Temp` (skip locked files).
  - Clean `C:\Windows\SoftwareDistribution\Download` **only** if `TrustedInstaller` is not running (stop `wuauserv` and `bits`, purge contents, restart both services).
  - **Hard Guard:** Never delete NVIDIA/AMD/DirectX shader caches in the default or `--cleanup` path (causes severe shader-compilation stutter on next game launch; expose shader cache reset only as a separate troubleshooting action).

---

## 3. Already Covered in `00-MASTER-SPEC.md` (Verified Complete)

- **TRIM (`DisableDeleteNotify = 0`):** Already Tier 1 for both NTFS and ReFS.
- **NTFS `NtfsMemoryUsage`:** Already Tier 2 Auto (`fsutil behavior set memoryusage 2` on `RAM >= 16 GB`, which sets `HKLM\SYSTEM\CurrentControlSet\Control\FileSystem\NtfsMemoryUsage = 2`).
- **MMCSS `SystemResponsiveness = 10` & `NetworkThrottlingIndex = 0xFFFFFFFF`:** Already Tier 1.

---

## 4. Tier 3: Rejected Myths, Placebos, and Unsafe Tweaks (Never Include)

| Tweak / Key | Classification | Why Rejected (2024–2026 Evidence) |
| :--- | :--- | :--- |
| **MMCSS `Games` subkeys** (`GPU Priority`, `SFIO Priority`, `Clock Rate`, `Priority`, `Scheduling Category`, `Background Only`, `Latency Sensitive`) under `...\SystemProfile\Tasks\Games` | **Myth / Placebo** | Microsoft docs mark `Clock Rate` (deprecated since Win7), `GPU Priority` ("not yet used"), and `SFIO Priority` ("not used") as ignored. Standard DirectX/Vulkan games do not register with `AvSetMmThreadCharacteristics("Games", ...)`. Benchmarks show 0% FPS / 1%-low difference. |
| **Global Audio Enhancements Disable (`Disable_SysFx` / `MMDevices\...\FxProperties`)** | **Unsafe** | Strips the Windows APO pipeline globally, breaking Equalizer APO, Dolby Atmos for Headphones, DTS Sound Unbound, Windows Sonic, and OEM laptop speaker DSP tuning. |
| **Disabling Audio Exclusive Mode (`{b3f8fa53-0004-438e-9003-51a46e139bfc},3 = 0`)** | **Unsafe** | Breaks WASAPI Exclusive mode required by DAWs, Hi-Fi players, and low-latency audio tools. |
| **`audiodg.exe` Priority / CPU Affinity Pinning** | **Myth / Unsafe** | Resets on restart, protected process restrictions on Win11, and hard-pinning affinity to one core can degrade Intel Hybrid (P/E) or AMD dual-CCD X3D scheduling. Troubleshooting-only for specific Voicemeeter crackling. |
| **`GameDVR_DXGIHonorFSEWindowsCompatible` & `GameDVR_HonorUserFSEBehaviorMode`** | **Unsafe** | Breaks ICC color profiles, Auto HDR, and overlays on Win11 24H2/25H2; conflicts with `00-MASTER-SPEC.md` keeping Fullscreen Optimizations intact. |
| **Pointer Shadow (`SPI_SETCURSORSHADOW = 0`) as gaming tweak** | **Myth** | Modern games use Raw Input and hide the Windows cursor; zero in-game latency or FPS impact. Cosmetic desktop preference only. |
| **Global High DPI Scaling Override** | **Unsafe** | Per-`.exe` override helps legacy non-DPI-aware games, but forcing it globally breaks HiDPI rendering in desktop apps. |
| **Global NVIDIA "Prefer Maximum Performance"** | **Unsafe / Wasteful** | Locks GPU to high idle clocks (+20–50W idle draw, heat, fan noise; kills laptop battery). Should be per-game only. |
| **NVIDIA Shader Cache Size via raw registry** | **Fragile** | NVIDIA DRS profiles live in binary `nvdrsdb0.bin`/`nvdrsdb1.bin` managed via NVAPI, not stable documented registry keys. |
| **Automatic DirectX / GPU Shader Cache Deletion** | **Counterproductive** | Forces every game to recompile shaders from scratch, causing severe frame-time stutters. Manual troubleshooting only. |
| **Global `PowerThrottlingOff = 1`** | **Redundant / Laptop-Killer** | Redundant on AC with Power Mode = Best Performance (already Tier 1); disables EcoQoS on battery, waking Intel P-cores and cutting laptop battery life by 5–15% for 0% foreground gaming gain. |
| **Windows 11 25H2 `nvmedisk.sys` `FeatureManagement\Overrides` Hack** | **Unsafe** | Unofficial Server 2025 native NVMe stack override risks storage driver BSODs/instability on consumer Windows 11 and has been restricted by Microsoft. |
| **Global Background Apps Disable (`GlobalUserDisabled = 1`)** | **Tier 3 for Default** | Breaks background sync/notifications for UWP/Store apps (Phone Link, Calendar, Mail, Xbox). Only safe as explicit user choice, never default. |

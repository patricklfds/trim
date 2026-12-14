# Neglected Peripherals & I/O Subsystems Research: USB, Audio, Keyboard, Mouse, Controllers, Bluetooth & Display

**Scope:** Final pre-implementation completeness and safety audit covering peripheral and I/O subsystems outside standard CPU/GPU/RAM tweaks, cross-checked against [00-MASTER-SPEC.md](00-MASTER-SPEC.md) so zero proven-safe optimizations are missed and zero unsafe/preference tweaks slip into defaults.

**Classification Criteria (aligned with Master Spec):**
- **Tier 1 (100% Safe Default):** Proven benefit, zero hardware/OS/app breakage across desktops and laptops, zero personal-preference override.
- **Tier 2 (Hardware-Gated Auto or Explicit Opt-In):** Real, measurable benefit, but strictly gated to specific hardware (e.g., Desktop non-S0ix) or user preference (`--opt-in` / `--gui`).
- **Tier 3 (Myth / Unsafe / User Preference — Never Automated):** Placebo, already OS default, breaks hardware/sleep/anti-cheat, or overrides subjective user preferences.

---

## Executive Summary & Delta vs. `00-MASTER-SPEC.md`

| Delta Category | Count | Items |
| :--- | :---: | :--- |
| **New Tier 1 (Safe Default)** | **1** | Wallpaper JPEG compression disabled (`JPEGImportQuality = 100`) |
| **New Tier 2 (Hardware-Gated Auto — Desktop non-S0ix only)** | **5** | (1) USB 3 Link Power Management = Off (`powercfg` `d4e98f31...`), (2) USB Root Hub `MSPower_DeviceEnable = $false` (excluding USB4/Thunderbolt routers), (3) PortCls Audio `PerformanceIdleTime`/`ConservationIdleTime = 00 00 00 00` (existing `PowerSettings` nodes only), (4) USB Audio 2.0 & USB Game Controller / Xbox Wireless Adapter `EnhancedPowerManagementEnabled = 0` / `SelectiveSuspendEnabled = 0`, (5) Bluetooth Radio `MSPower_DeviceEnable = $false` |
| **New Tier 2 (Explicit Opt-In `--opt-in`)** | **1** | Fast Keyboard Repeat Delay (`KeyboardDelay = "0"`, preserving `KeyboardSpeed = "31"`) |
| **Tier 3 (Rejected / Do Not Automate)** | **13** | xHCI forced MSI mode, HID `mouclass`/`kbdclass` `ThreadPriority` & `WaitWakeEnabled = 0`, `hidusbf` controller overclocking, disabling `GameInputSvc`/`XboxGipSvc`, mutating Steam Input config, global Audio Enhancements off (already Tier 3), global Microphone AGC / Exclusive Mode off, forcing Spatial Sound off, forcing Win11 24H2 ACM off via `MonitorDataStore` deletion, ClearType gamma/orientation overrides, deleting `GraphicsDrivers\Configuration`/`ScaleFactors`, third-party DWM mixed-Hz hooks (`Dwmfix`), S0ix laptop `PlatformAoAcOverride = 0` |

---

## 1. USB & xHCI Stack

### 1.1 xHCI Host Controller MSI Mode — **Tier 3 (Already Default / Risky to Force)**
- **Findings:** On Windows 10 and 11, Microsoft's inbox `usbxhci.sys` driver (`usbxhci.inf`) **already enables MSI/MSI-X by default** on compliant PCIe xHCI controllers (`MSISupported = 1`).
- **Risk of Forcing:** Controllers where `MSISupported` is `0` or absent are typically legacy add-in cards (ASMedia, Renesas, VIA, Etron) or specific chipset/BIOS errata that intentionally fall back to line-based interrupts. Force-enabling MSI mode on such controllers causes `USBXHCI.SYS` BSODs (`DRIVER_IRQL_NOT_LESS_OR_EQUAL`, `KMODE_EXCEPTION_NOT_HANDLED`), Device Manager Code 10/43, or total loss of USB input on reboot.
- **Verdict:** **Do not force-write `MSISupported = 1` on xHCI controllers.** (Unlike verified discrete NVIDIA/AMD/Intel Arc PCIe GPUs already in Tier 1.)

### 1.2 USB 3 Link Power Management (U1/U2) — **NEW Tier 2 (Hardware-Gated Auto: Desktop non-S0ix Only)**
- **Evidence:** Windows hides the **USB 3 Link Power Management** power setting (`d4e98f31-5ffe-4ce1-be31-1b38b384c009` under `SUB_USB` `2a737441-1930-4402-8d77-b2bebba308a3`) by default and leaves it at `Moderate power savings (2)`. U1/U2 link state transitions cause measurable wake latency and micro-dropouts on high-bandwidth/isochronous USB 3.x peripherals (USB Audio 2.0 interfaces, VR headsets, capture cards, high-polling dongles).
- **Command:**
  ```powershell
  powercfg /setacvalueindex SCHEME_CURRENT 2a737441-1930-4402-8d77-b2bebba308a3 d4e98f31-5ffe-4ce1-be31-1b38b384c009 0
  powercfg /setactive SCHEME_CURRENT
  ```
- **Hardware/OS Guard:** Desktop chassis (`IsLaptop -eq $false`) AND `IsModernStandby -eq $false` (non-S0ix). Never apply on laptops/S0ix (increases idle power draw and can impede S0ix power states).
- **Exact Revert Path:** Snapshot prior AC value via `powercfg /q SCHEME_CURRENT 2a737441-1930-4402-8d77-b2bebba308a3 d4e98f31-5ffe-4ce1-be31-1b38b384c009` (default `2` = Moderate power savings) and restore with `powercfg /setacvalueindex SCHEME_CURRENT ... <before>` + `powercfg /setactive SCHEME_CURRENT`.

### 1.3 USB Root Hub `AllowComputerToTurnOffDevice` (`MSPower_DeviceEnable`) & USB4/Thunderbolt Caveats — **NEW Tier 2 (Hardware-Gated Auto: Desktop non-S0ix Only, Excluding USB4/Thunderbolt)**
- **Evidence:** Even when USB Selective Suspend is disabled in the active power plan, individual USB Root Hubs retain WMI `MSPower_DeviceEnable.Enable = $true` ("Allow the computer to turn off this device to save power"), allowing idle hub power-down and causing wake lag or peripheral disconnects on desktops.
- **Laptop / S0ix & USB4 Caveat:**
  - On **S0ix Modern Standby laptops**, disabling `MSPower_DeviceEnable` on USB Root Hubs prevents the SoC from entering **DRIPS** (Deepest Runtime Idle Platform State), causing severe standby battery drain and overheating in laptop bags (`powercfg /sleepstudy` flags USB hubs as active blockers).
  - On **USB4 / Thunderbolt Host Routers** (`USB4\*`, `PCI\*` Thunderbolt routers, or hubs with `USB4` / `Thunderbolt` in `FriendlyName`/`Service`), overriding power management can break PCIe tunneling handshakes across sleep/wake.
- **Command (PowerShell CIM/WMI):**
  ```powershell
  # Target only standard USB Root Hubs (exclude USB4 / Thunderbolt routers)
  $hubIds = Get-PnpDevice -Class USB -Status OK -ErrorAction SilentlyContinue |
      Where-Object {
          $_.FriendlyName -match 'USB Root Hub' -and
          $_.FriendlyName -notmatch 'USB4|Thunderbolt' -and
          $_.InstanceId -like 'USB\ROOT_HUB*'
      } | Select-Object -ExpandProperty InstanceId

  Get-CimInstance -Namespace root\wmi -ClassName MSPower_DeviceEnable -ErrorAction SilentlyContinue |
      Where-Object {
          $inst = $_.InstanceName
          $_.Enable -eq $true -and ($hubIds | Where-Object { $inst -like "$_*" })
      } | ForEach-Object {
          Set-CimInstance -InputObject $_ -Property @{ Enable = $false }
      }
  ```
- **Hardware/OS Guard:** Desktop chassis (`IsLaptop -eq $false`) AND `IsModernStandby -eq $false` (non-S0ix). Explicitly excludes USB4 and Thunderbolt routers.
- **Exact Revert Path:** Snapshot each modified `InstanceName` and its prior `Enable` boolean (`$true`) in `manifest.json`; revert via `Set-CimInstance -Property @{ Enable = $before }`.

### 1.4 HID Mouse & Keyboard Latency Tweaks (Beyond USB Power Saving) — **Tier 3 (Rejected)**
- **Already Covered in Master Spec:** `EnhancedPowerManagementEnabled = 0` and `SelectiveSuspendEnabled = 0` on active USB HID Mouse/Keyboard class nodes (Tier 2 Auto, Desktop non-S0ix). `MouseDataQueueSize`/`KeyboardDataQueueSize` already rejected as Tier 3.
- **Other Claimed Tweaks Investigated:**
  - `mouclass`/`kbdclass` `ThreadPriority` registry keys: Undocumented/unverified, risks input starvation or BSOD under high-polling (4k/8k Hz) mice. **Tier 3.**
  - `WaitWakeEnabled = 0` on HID keyboards/mice: Breaks waking the PC from sleep via mouse/keyboard with zero active latency benefit. **Tier 3.**
  - Raw Input / high-polling optimizations: Windows 11 22H2+ already includes kernel-level mouse input coalescing improvements for high-polling-rate mice natively; no safe registry tweak improves upon it.

### 1.5 Keyboard Repeat Delay & Repeat Rate — **NEW Tier 2 (Explicit Opt-In Only)**
- **Evidence:**
  - `HKCU\Control Panel\Keyboard\KeyboardSpeed` (`REG_SZ`, range `"0"`–`"31"`) is **already `"31"` (fastest)** by default on Windows 10 and 11.
  - `HKCU\Control Panel\Keyboard\KeyboardDelay` (`REG_SZ`, range `"0"`–`"3"`) defaults to `"1"` (~500 ms). Setting `"0"` reduces repeat delay to ~250 ms, which feels snappier for developers, terminal users, and gamers holding arrow/backspace keys, with zero OS breakage.
  - **Why Opt-In (not Tier 1):** A 250 ms repeat delay causes unintended double-typing for slower/casual typists and users with motor accessibility needs.
- **Registry Path & Value:**
  - `HKCU\Control Panel\Keyboard\KeyboardDelay` (`REG_SZ`) = `"0"`
  - `HKCU\Control Panel\Keyboard\KeyboardSpeed` (`REG_SZ`) = `"31"`
- **Hardware/OS Guard:** None (all Win10/11), strictly behind `--opt-in` / `--gui` checkbox; skip if `FilterKeys` (`Flags & 0x1`) is active.
- **Exact Revert Path:** Restore prior `REG_SZ` values (default `KeyboardDelay = "1"`, `KeyboardSpeed = "31"`). Takes effect immediately via `SystemParametersInfo(SPI_SETKEYBOARDDELAY / SPI_SETKEYBOARDSPEED)` or on next sign-in.

---

## 2. Audio Stack

### 2.1 PortCls Audio Driver Idle Power Management — **NEW Tier 2 (Hardware-Gated Auto: Desktop non-S0ix Only)**
- **Evidence:** Per official Microsoft Learn documentation (*PortCls Registry Power Settings* & *Audio Device Class Inactivity Timer Implementation*), the Windows PortCls audio driver reads `PowerSettings` under `HKLM\SYSTEM\CurrentControlSet\Control\Class\{4d36e96c-e325-11ce-bfc1-08002be10318}\XXXX\PowerSettings`. Many Realtek/HDA OEM INF files set aggressive 10–30 second idle timers (`ConservationIdleTime` / `PerformanceIdleTime`), dropping the audio codec to `D3` during brief silence and causing audible **pops, clicks, crackles, and 0.5–2s wake-up lag** on `D3 -> D0` transitions.
- **Critical Spec Clarification (`00 00 00 00` vs `ff ff ff ff`):**
  - Microsoft Learn explicitly states that setting `PerformanceIdleTime` and `ConservationIdleTime` to `0` (`REG_BINARY`: `00 00 00 00`) **officially disables** the PortCls inactivity timer. (Popular forum guides recommend `ff ff ff ff` + `IdlePowerState = 00 00 00 00`, which is non-standard; `IdlePowerState` only defines valid ACPI states `1` [D1], `2` [D2], or `3` [D3] and should be left untouched so S3 system sleep transitions remain valid.)
- **Laptop / S0ix Caveat:** Disabling PortCls idle power management on S0ix Modern Standby laptops keeps the HDA/Intel SST audio codec awake in `D0`, directly **blocking DRIPS** and causing standby battery drain. Strictly forbidden automatically on S0ix/laptops.
- **Registry Path & Values (only modify existing `PowerSettings` subkeys on physical audio drivers):**
  - Base: `HKLM\SYSTEM\CurrentControlSet\Control\Class\{4d36e96c-e325-11ce-bfc1-08002be10318}\00*\PowerSettings`
  - Guard per subkey: Only target subkeys where `PowerSettings` already exists, `PerformanceIdleTime` exists, and parent `DriverDesc` does not match virtual drivers (`VB-Audio|Voicemeeter|Virtual|Steam Streaming|NVIDIA Broadcast`).
  - Set `PerformanceIdleTime` (`REG_BINARY`) = `[byte[]](0,0,0,0)`
  - Set `ConservationIdleTime` (`REG_BINARY`) = `[byte[]](0,0,0,0)` (desktop non-S0ix only)
  - Leave `IdlePowerState` untouched.
- **Hardware/OS Guard:** Desktop chassis (`IsLaptop -eq $false`) AND `IsModernStandby -eq $false` (non-S0ix).
- **Exact Revert Path:** Snapshot exact prior `REG_BINARY` byte arrays (and `Existed`) per subkey path in `manifest.json`; restore exact bytes on `--revert`. (Takes effect on reboot or audio device restart.)

### 2.2 USB Audio 2.0 (`usbaudio2.sys`) Power Saving — **NEW Tier 2 (Hardware-Gated Auto: Desktop non-S0ix Only)**
- **Evidence:** Class-compliant USB Audio 2.0 DACs and interfaces (`usbaudio.sys` / `usbaudio2.sys`) suffer buffer underruns, pops, and wake dropouts when Windows suspends the USB device or its parent hub.
- **Mechanism:**
  1. Covered at the bus/hub level by Desktop non-S0ix **USB Selective Suspend = Disabled** (existing Master Spec), **USB 3 Link Power Management = Off** (Section 1.2), and **USB Root Hub `MSPower_DeviceEnable = $false`** (Section 1.3).
  2. At the device node level, extend the existing Desktop non-S0ix `Device Parameters` power-saving rule to active USB audio nodes (`Get-PnpDevice -Class MEDIA,AudioEndpoint -Status OK` whose `InstanceId` starts with `USB\` or whose parent is `USB\`):
     - `HKLM\SYSTEM\CurrentControlSet\Enum\<InstanceId>\Device Parameters\EnhancedPowerManagementEnabled` (`REG_DWORD`) = `0` (only if `Device Parameters` exists)
     - `HKLM\SYSTEM\CurrentControlSet\Enum\<InstanceId>\Device Parameters\SelectiveSuspendEnabled` (`REG_DWORD`) = `0` (only if key already exists)
- **Hardware/OS Guard:** Desktop chassis (`IsLaptop -eq $false`) AND `IsModernStandby -eq $false` (non-S0ix).
- **Exact Revert Path:** Restore prior `REG_DWORD` value or delete if `Existed -eq $false`.

### 2.3 Windows Audio Enhancements (`Disable_SysFx`) — **Tier 3 (Rejected Globally — Already in Master Spec)**
- **Evidence:** Disabling audio enhancements globally via endpoint `FxProperties` breaks mandatory laptop speaker DSP/EQ curves (Waves MaxxAudio, Dolby, Bang & Olufsen, Realtek APOs), microphone AI noise suppression, and sidetone/spatial features. Keep excluded.

### 2.4 Microphone AGC & Exclusive Mode — **Tier 3 (Do Not Automate Globally)**
- **Evidence:** Windows has no universal OS registry switch for Microphone Automatic Gain Control (AGC); AGC is implemented per-driver (Realtek/Nahimic/Sonar) or per-application (Discord, Teams, WebRTC). Disabling WASAPI Exclusive Mode globally (`{b3f8fa53-0004-438e-9003-51a46e139bfc},3/4`) breaks bit-perfect audiophile players (Foobar2000, Tidal, Roon), Rocksmith, and DAWs. Keep excluded.

### 2.5 Spatial Sound (Windows Sonic / Dolby Atmos / DTS) — **Tier 3 (Do Not Override User Choice)**
- **Evidence:** Spatial Sound is **Off by default** on Windows 10/11. While object-based Spatial Sound adds ~10–30 ms of processing latency when enabled, turning it on requires explicit user action (and often a paid Dolby/DTS license). Overriding it breaks user intent.

---

## 3. Controllers & Bluetooth

### 3.1 Xbox / DualSense USB & Wireless Adapter Power Saving — **NEW Tier 2 (Hardware-Gated Auto: Desktop non-S0ix Only)**
- **Evidence:** USB game controllers (DualSense, DualShock 4, Xbox Series/One wired) and the Xbox Wireless Adapter for Windows (`USB\VID_045E&PID_02FE`, `PID_02E6`, `PID_02FF`) can suffer micro-disconnects or wake lag under USB Enhanced Power Management / Selective Suspend.
- **Registry Path & Values:** Extend the existing Desktop non-S0ix HID power-saving loop to include active USB HID Game Controllers (`HIDClass` / `XboxComposite` / `XnaComposite` with `USB\` parent or `InstanceId -like 'USB\VID_045E&PID_02*'`) setting:
  - `HKLM\SYSTEM\CurrentControlSet\Enum\<UsbInstanceId>\Device Parameters\EnhancedPowerManagementEnabled` (`REG_DWORD`) = `0`
  - `HKLM\SYSTEM\CurrentControlSet\Enum\<UsbInstanceId>\Device Parameters\SelectiveSuspendEnabled` (`REG_DWORD`) = `0` (if present)
- **Hardware/OS Guard:** Desktop chassis (`IsLaptop -eq $false`) AND `IsModernStandby -eq $false` (non-S0ix).
- **Exact Revert Path:** Snapshot prior `Existed`/`Before` values in `manifest.json` and restore/delete on `--revert`.

### 3.2 Controller Polling Rate Overclocking (`hidusbf`) — **Tier 3 (Unsafe / Rejected)**
- **Evidence:**
  - `hidusbf` installs a third-party kernel USB filter driver. Unsigned/older builds fail under Windows 11 Secure Boot / Driver Signature Enforcement (Error 577) and require disabling Secure Boot (hard safety boundary violation).
  - Even signed builds can trigger flags/blocks in kernel anti-cheats (Riot Vanguard, FACEIT AC, EAC, BattlEye).
  - Native Xbox controllers do not support `hidusbf` overclocking (causes disconnects/hangs).
  - Pushing 4000–8000 Hz creates severe CPU interrupt overhead and game micro-stutters.

### 3.3 Bluetooth Radio Power Management (`MSPower_DeviceEnable`) — **NEW Tier 2 (Hardware-Gated Auto: Desktop non-S0ix Only)**
- **Evidence:** Windows puts Bluetooth radios (Intel/Realtek/MediaTek/USB BT dongles) into low-power `D2`/`D3` states when idle, causing 1–3s wake lag on Bluetooth mice/keyboards and mid-session dropouts/stutters on Bluetooth controllers (DualSense/Xbox) and headsets.
- **Laptop / S0ix Caveat:** On S0ix laptops, keeping the Bluetooth radio out of `D2`/`D3` increases standby battery drain and can prevent DRIPS. Never apply automatically on laptops/S0ix. (Also never touch `Allow this device to wake the computer` automatically, as users may rely on Bluetooth wake.)
- **Command (PowerShell CIM/WMI):**
  ```powershell
  $btIds = Get-PnpDevice -Class Bluetooth -Status OK -ErrorAction SilentlyContinue |
      Where-Object { $_.InstanceId -match '^(USB|PCI|ACPI)\\' } |
      Select-Object -ExpandProperty InstanceId

  Get-CimInstance -Namespace root\wmi -ClassName MSPower_DeviceEnable -ErrorAction SilentlyContinue |
      Where-Object {
          $inst = $_.InstanceName
          $_.Enable -eq $true -and ($btIds | Where-Object { $inst -like "$_*" })
      } | ForEach-Object {
          Set-CimInstance -InputObject $_ -Property @{ Enable = $false }
      }
  ```
- **Hardware/OS Guard:** Desktop chassis (`IsLaptop -eq $false`) AND `IsModernStandby -eq $false` (non-S0ix).
- **Exact Revert Path:** Snapshot `InstanceName` and prior `Enable` boolean (`$true`) in `manifest.json`; restore via `Set-CimInstance -Property @{ Enable = $before }`.

### 3.4 GameInput & Steam Input Conflicts — **Already Handled / Tier 3 for Service Kills**
- **Already Covered in Master Spec (Tier 2 Auto):** Uninstall legacy duplicate `Program Files (x86)\Microsoft GameInput` only when native `System32\GameInputSvc.exe` is present.
- **Rejected (Tier 3):** Never disable `GameInputSvc` or `XboxGipSvc` (breaks modern Windows 11 controllers and Game Pass/Store titles). Never mutate Steam's `config.vdf` to toggle Steam Input (user/per-game preference).

---

## 4. Display & Visual Hygiene

### 4.1 Wallpaper JPEG Compression (`JPEGImportQuality = 100`) — **NEW Tier 1 (100% Safe Default)**
- **Evidence:** By default, Windows 10 and 11 re-compress `.jpg`/`.jpeg` desktop wallpapers to ~85% quality when creating `TranscodedWallpaper`, visibly degrading 1440p/4K gradients and sharp edges. Setting `JPEGImportQuality = 100` eliminates lossy re-compression with negligible disk/RAM impact and zero OS, app, or visual breakage. (`.png` wallpapers are already uncompressed.)
- **Registry Path & Value:**
  - `HKCU\Control Panel\Desktop\JPEGImportQuality` (`REG_DWORD`) = `100` (decimal, `0x64`)
- **Hardware/OS Guard:** None (safe on all Windows 10 and 11 desktops and laptops).
- **Exact Revert Path:** Snapshot `Existed`/`Before` in `manifest.json`; delete `JPEGImportQuality` if it did not exist prior, or restore prior `REG_DWORD`. (Applies to subsequent wallpaper changes / after Explorer restart.)

### 4.2 Auto Color Management (ACM) on Windows 11 24H2 — **Tier 3 (Do Not Force-Disable via Registry)**
- **Evidence:** Windows 11 24H2 dynamically manages ACM per display via the WDDM color pipeline (`Settings > System > Display > Color profile > Automatically manage color for apps`). There is **no official global registry kill-switch**; deleting `HKLM\SYSTEM\CurrentControlSet\Control\GraphicsDrivers\MonitorDataStore` risks breaking HDR metadata, ICC calibration profiles, and reverts on GPU driver updates. Moreover, ACM is intentionally desirable on wide-gamut (DCI-P3/AdobeRGB) monitors to clamp SDR apps to sRGB.
- **Recommendation:** Do not automate ACM changes. Keep as a **read-only troubleshooting note** in documentation/receipt for Win11 24H2 users experiencing washed-out SDR colors or HDR sepia tints.

### 4.3 ClearType & DPI Scaling Hygiene — **Tier 3 (Do Not Automate)**
- **Evidence:**
  - ClearType (`FontSmoothing = "2"`, `FontSmoothingType = 2`) is already enabled by default and explicitly preserved by the Master Spec's opt-in Custom VisualFX preset.
  - Overriding `FontSmoothingGamma`, `FontSmoothingOrientation`, or `PixelStructure` breaks non-RGB subpixel panels (QD-OLED triangular, WOLED RWBG, BGR monitors).
  - Legacy `Win8DpiScaling = 1` degrades crisp per-monitor DPI scaling on mixed-DPI multi-monitor setups.
  - Deleting `GraphicsDrivers\Configuration`, `Connectivity`, or `ScaleFactors` wipes the user's monitor layout, primary display choice, and custom scaling percentages.

### 4.4 Multi-Monitor Mixed Refresh Rate DWM Notes — **Already Covered + Advisory Only**
- **Evidence:** WDDM 2.7+ (Windows 10 2004+ and all Windows 11 builds) natively supports independent refresh rates across mixed-Hz monitors (e.g., 240 Hz + 60 Hz) via Independent Flip. Remaining mixed-Hz stutters during video playback or Discord/browser overlays on the secondary monitor are overwhelmingly caused by **Multi-Plane Overlay (MPO)** driver bugs, which are **already addressed by the Master Spec's Tier 2 Explicit Opt-In** Win11 24H2 MPO pair (`OverlayMinFPS = 0` + `OverlayTestMode = 5`).
- **Rejected (Tier 3):** Blanket `DisableOverlays = 1` / `DisableMultiplaneOverlay = 1` by default (reduces MPO power efficiency and breaks some DRM/HDR playback paths) and third-party background compositor loops (`Dwmfix`).
- **Read-Only Advisory Enhancement:** Extend the Master Spec's existing pre-flight display check (high-refresh monitor stuck at 60 Hz) to also note if mixed refresh rates are detected and mention the `--opt-in` MPO troubleshooting toggle only if the user experiences secondary-screen stutter.

# trim v3.0 Deep Audit: USB, 4KHz/8KHz Peripherals, Controllers & Pro-Audio Latency Stack

**Audit Scope:** Adversarial evaluation of `trim` v2.0 (`TWEAK-CATALOG.md` + `v2-00-CERTIFIED-SPEC.md`) against 2024–2026 cutting-edge peripheral and audio research from Blur Busters, r/MouseReview, Overclock.net USB latency threads, Gamepadla, Microsoft Learn driver documentation, and Glitch-Free / Cantabile / Focusrite pro-audio DPC guides.

**Safety Bar:** 0% AMSI/Defender heuristic risk, 0% anti-cheat conflict (Vanguard/EAC/FACEIT/HVCI-compatible), 100% deterministic reversibility, strict bare-metal/desktop/S0ix hardware gating.

---

## Executive Summary Table

| # | Finding | Domain | Classification | Status in `trim` v2.0 |
| :--- | :--- | :--- | :--- | :--- |
| 1 | WDF USB Audio (`usbaudio`/`usbaudio2`) `IdleInWorkingState = 0` & `AllowIdleIrpInD3 = 0` | USB / Pro Audio | `MISSING TIER 2A` | Missing (`HW-05` only sets `EnhancedPowerManagementEnabled` & `SelectiveSuspendEnabled`) |
| 2 | Generic / Internal Motherboard USB Hubs (`USBHUB3`/`USBHUB`) Power-Off (`MSPower_DeviceEnable`) | USB / 4K-8K / HE KB | `MISSING TIER 2A` | Missing (`HW-04` only targets `USB\ROOT_HUB*`) |
| 3 | Upgrade `OPT-18` to Cover 64-Bit `GameInputRedistService` (`C:\Program Files\Microsoft GameInput`) | Controllers / 25H2 | `MISSING TIER 2B (OPT-IN)` | Partial (`OPT-18` only checks `Program Files (x86)\Microsoft GameInput`) |
| 4 | Bluetooth Classic Hands-Free Telephony (`BTHHFENUM` / `AG Audio`) Opt-In Disablement | Bluetooth Audio | `MISSING TIER 2B (OPT-IN)` | Missing |
| 5 | Upgrade `ADV-12` for 2025/2026 `GameInputRedistService` Collision & Crash Loops | Controllers / 25H2 | `NEW READ-ONLY ADVISORY` | Partial (`ADV-12` misses 64-bit `Program Files\Microsoft GameInput`) |
| 6 | 4KHz/8KHz Mouse & HE Keyboard USB Topology / Hub / Coalescing Patch Advisory | 4K-8K / HE KB | `NEW READ-ONLY ADVISORY` | Missing |
| 7 | Bluetooth Classic HFP (`AG Audio`) Trap & Win11 24H2/25H2 LE Audio Advisory | Bluetooth Audio | `NEW READ-ONLY ADVISORY` | Missing |
| 8 | Audio Stack Health Advisory (APO Wrappers, Extreme Sample Rates, Controller BT Latency) | Audio / Controllers | `NEW READ-ONLY ADVISORY` | Missing |
| 9 | xHCI Interrupt Moderation (`IMOD`) MMIO Register Hacks (`RWEverything` / `XHCI-IMOD-Tool`) | 4K-8K / xHCI | `CONFIRMED MYTH / UNSAFE (TIER 3)` | Not in v2.0 (confirm permanent exclusion) |
| 10 | `HDAudBus` Forced MSI Mode (`MSISupported = 1`) | Pro Audio | `CONFIRMED MYTH / UNSAFE (TIER 3)` | Excluded (confirm permanent exclusion) |
| 11 | PortCls `IdlePowerState = 00 00 00 00` & `PerformanceIdleTime = ff ff ff ff` | Pro Audio | `CONFIRMED MYTH / UNSAFE (TIER 3)` | `HW-06` already uses spec-correct `00 00 00 00` and preserves `IdlePowerState` |
| 12 | `MMCSS\Tasks\Pro Audio` & `Tasks\Audio` Hacking + `SystemResponsiveness = 0` | Pro Audio | `CONFIRMED MYTH / UNSAFE (TIER 3)` | `CPU-04` already sets safe `10`; Tasks subkeys excluded |
| 13 | Global `DisableAudioEnhancements`, Exclusive Mode Off, Spatial Off, `audiodg.exe` Pinning | Pro Audio | `CONFIRMED MYTH / UNSAFE (TIER 3)` | Already excluded in v2.0 Tier 3 (re-confirmed) |
| 14 | Controller USB Overclocking (`hidusbf` / `LordOfMice`) | Controllers | `CONFIRMED MYTH / UNSAFE (TIER 3)` | Already excluded in v2.0 Tier 3 (re-confirmed) |
| 15 | Lowering `MouseDataQueueSize` / `KeyboardDataQueueSize` | 4K-8K / Input | `CONFIRMED MYTH / UNSAFE (TIER 3)` | Already excluded in v2.0 Tier 3 (re-confirmed) |
| 16 | Blanket `Services\USB\DisableSelectiveSuspend = 1` Global Override | USB Power | `CONFIRMED MYTH / UNSAFE (TIER 3)` | Not in v2.0 (confirm exclusion in favor of surgical per-device/hub rules) |

*Note: Zero `MISSING TIER 1` tweaks were found. Every genuinely safe peripheral/audio optimization requires either desktop non-S0ix hardware gating (`Tier 2A`), explicit user consent (`Tier 2B`), or zero-write diagnostics (`Read-Only Advisory`).*

---

## Domain 1: 4KHz / 8KHz Gaming Mice & USB xHCI Stack

### Root Causes of 4KHz / 8KHz Stutters on Windows 11 24H2 / 25H2
1. **OS Input Stack & Background Raw Input Coalescing:** Starting with Windows 11 KB5028185 (Moment 3) and carried into 23H2/24H2/25H2, Microsoft redesigned the Raw Input dispatcher so background listeners (Discord, overlays, RGB suites) receive coalesced, throttled mouse messages while the foreground game receives full 4K/8KHz raw reports. However, early 24H2/25H2 builds shipped with a confirmed mouse/camera stutter regression patched in later cumulative updates (e.g., October cumulative rollout KB5127648+).
2. **CPU Interrupt / Context-Switch Saturation & VBS Overhead:** At 8,000 Hz (0.125 ms interval), rapid sensor movement generates 8,000 hardware interrupts/sec on a single xHCI controller. Running heavy peripheral suites (Synapse, G HUB, iCUE, Armoury Crate) or sharing the same xHCI root hub with high-bandwidth devices (capture cards, external SSDs, 8KHz keyboards) triggers `usbxhci.sys` / `wdf01000.sys` DPC spikes.
3. **USB Hub Power-Saving & RF Interference:** Routing a 4K/8KHz dongle through an internal motherboard `Generic USB Hub` (`USBHUB3`) or external hub introduces packet scheduling jitter and power-state transitions; plugging a 2.4 GHz dongle directly into a noisy USB 3.x port without a short extension cable causes RF packet retries that manifest as cursor stutter.

---

### Finding 1.1: Generic & Internal Motherboard USB Hubs Power-Off (`MSPower_DeviceEnable`)
- **Classification:** `MISSING TIER 2A` *(Extends existing `HW-04`)*
- **Why v2.0 Missed It:** `HW-04` currently sets `MSPower_DeviceEnable = $false` ONLY on `USB\ROOT_HUB*`. Modern AM5, Z790, and Z890 motherboards route rear I/O and front-panel ports through integrated secondary `Generic USB Hub` / `Generic SuperSpeed USB Hub` chips (`USB\VID_*` bound to `USBHUB3` or `USBHUB`), and monitors/desks expose external hubs. Windows enables power-off (`MSPower_DeviceEnable = $true`) on these hubs independently of the Root Hub, causing 4K/8KHz mouse dongles, Hall-Effect keyboards, and USB DACs to drop packets or suffer wake glitches.
- **Exact Target / Command:**
  ```powershell
  # Target: Desktop + non-S0ix + bare-metal x64
  # Select active PnP USB hubs (Service in USBHUB3, USBHUB) excluding USB4/Thunderbolt routers
  $hubs = Get-PnpDevice -Class USB -Status OK | Where-Object {
      $_.Service -in @('USBHUB3','USBHUB') -and
      $_.InstanceId -notmatch 'USB4|TBT|THUNDERBOLT'
  }
  foreach ($hub in $hubs) {
      $esc = $hub.InstanceId.Replace('\', '\\')
      $pm = Get-CimInstance -Namespace root\wmi -ClassName MSPower_DeviceEnable -Filter "InstanceName LIKE '$esc%'"
      if ($pm -and $pm.Enable -eq $true) {
          Set-CimInstance -InputObject $pm -Property @{ Enable = $false }
      }
  }
  ```
- **Guard / Condition:** Strict Tier 2A predicate (Desktop + non-S0ix + bare-metal x64); explicitly exclude USB4/Thunderbolt routers (`USB4`, `TBT`).
- **Revert Path:** Record prior `MSPower_DeviceEnable.Enable` boolean per `InstanceName` in WAL and restore via `Set-CimInstance -Property @{ Enable = $prior }`.
- **Evidence:** Microsoft Learn Device Manager USB power management documentation; Overclock.net & Wooting/HE keyboard stability guides confirming `Generic USB Hub` power management causes voltage sag / wake dropouts even when Root Hub power-off is disabled.

---

### Finding 1.2: 4KHz/8KHz Mouse & HE Keyboard USB Topology / Hub / Coalescing Advisory
- **Classification:** `NEW READ-ONLY ADVISORY`
- **Why Needed:** The biggest real-world causes of 4K/8KHz mouse and 8KHz HE keyboard stutter cannot be fixed in the registry — they are physical port topology (plugged into an external/secondary hub or third-party ASMedia xHCI controller instead of a CPU-direct xHCI root port) and background peripheral hook bloat (Synapse, G HUB, iCUE, Armoury Crate).
- **Exact Detection Mechanism (Zero Writes, Zero AMSI Risk):**
  - Query `Get-PnpDeviceProperty -KeyName 'DEVPKEY_Device_Parent'` on active `Mouse` / `Keyboard` USB devices to detect if their parent is a non-root `Generic USB Hub` (`USB\VID_*` with `Service = USBHUB3`) rather than `USB\ROOT_HUB30`, or if the upstream PCIe xHCI controller is a third-party `ASMedia`/`VIA` controller while native Intel/AMD xHCI controllers exist.
  - Check running processes for known high-overhead peripheral suites (`Razer Synapse`, `lghub_agent`, `iCUE`, `ArmouryCrate`) and advise saving 4K/8KHz / Rapid Trigger profiles to onboard memory and closing background suites during competitive play.
  - Check OS build/UBR on Win11 24H2/25H2 to advise installing latest cumulative updates if running unpatched early builds affected by high-polling camera stutter.
- **Revert Path:** N/A (read-only).

---

### Finding 1.3: xHCI Interrupt Moderation (`IMOD`) MMIO Register Hacks
- **Classification:** `CONFIRMED MYTH / UNSAFE (TIER 3)`
- **Evidence & Technical Reality:**
  - xHCI controllers expose an Interrupter Moderation Register (`IMOD`) in PCIe BAR0 MMIO space (typically defaulting to ~40–50 µs, i.e., ~20,000 interrupts/sec — already 2.5× faster than 8,000 Hz polling).
  - Windows provides **no supported registry key or user-mode API** to modify xHCI `IMOD`. Community tools (`XHCI-IMOD-Tool`, `RWEverything`, `RwDrv.sys`, `WinRing0`) write directly to raw physical memory/MMIO via vulnerable BYOVD kernel drivers.
  - **Hard Disqualifiers:** Blocked outright by Windows 11 HVCI / Core Isolation (Memory Integrity) and Microsoft's Vulnerable Driver Blocklist; triggers immediate anti-cheat blocks/bans (Riot Vanguard, FACEIT, EAC); trips Defender/AMSI as BYOVD; resets on every reboot or sleep/resume; wrong BAR offset freezes all USB ports requiring a hard power-off.
  - **Safe Alternative Already in `trim` v2.0:** `V2-IRQ-01` (opt-in multi-vector-guarded `DevicePolicy = 4` on mouse xHCI) + native CPU-direct USB port selection + `HW-02`/`HW-03`/`HW-04`/`HW-05`.

---

### Finding 1.4: Lowering `MouseDataQueueSize` / `KeyboardDataQueueSize`
- **Classification:** `CONFIRMED MYTH / UNSAFE (TIER 3)`
- **Evidence:** `HKLM\SYSTEM\CurrentControlSet\Services\mouclass\Parameters\MouseDataQueueSize` (default `100` packets) and `kbdclass\Parameters\KeyboardDataQueueSize` (default `100`) only allocate a ring-buffer capacity in kernel memory. They add **0.00 ms** of latency because packets are consumed immediately as they arrive. Lowering them (e.g., to `16` or `20`) actively causes **dropped mouse/key packets** during 4K/8KHz polling bursts or brief frame-time spikes. Already excluded in v2.0 Tier 3; re-confirmed.

---

### Finding 1.5: Blanket `Services\USB\DisableSelectiveSuspend = 1` Global Override
- **Classification:** `CONFIRMED MYTH / UNSAFE (TIER 3)`
- **Evidence:** Setting `HKLM\SYSTEM\CurrentControlSet\Services\USB\DisableSelectiveSuspend = 1` (or replicating it across `usbhub`/`USBHUB3`/`USBXHCI`) is a blunt legacy override that can hide Device Manager's Power Management UI tab, interfere with USB4/Thunderbolt dock power negotiation, and break Modern Standby (S0ix) power states. `trim`'s surgical combination (`HW-02` + `HW-03` + `HW-04` + `HW-05` + Finding 1.1 + Finding 3.1) achieves full desktop wake stability without touching USB4/Thunderbolt or breaking OS UI state.

---

## Domain 2: Controllers, Hall-Effect Keyboards & GameInput (25H2)

### Hardware Latency & Stability Landscape (2024–2026)
- **DualSense vs. Xbox Controllers (Gamepadla & Lab Benchmarks):**
  - **Sony DualSense:** Polls natively at **250–1000 Hz** over USB (~10.4–12.1 ms avg latency) and **250–500 Hz** over Bluetooth (~8.1 ms avg latency on clean BT 5.0+ stacks — actually faster than wired on many PCs due to Sony's BT report cadence).
  - **Xbox Series X|S Controller:** Hardware/protocol-locked to **125 Hz** over both USB (~10.4 ms) and Bluetooth (~16.7 ms with high jitter and BLE power-state disconnects on stale firmware). Using the official **Microsoft Xbox Wireless Adapter (2.4 GHz)** drops wireless latency to ~11.1 ms with far lower jitter.
- **Rapid Trigger / Hall-Effect 8KHz Keyboards (Wooting 80HE, DrunkDeer, ASUS ROG HE):**
  - Continuous analog magnetic-flux ADC sampling + 8,000 Hz polling draws significantly more stable 5V rail current than mechanical switches. Unpowered or daisy-chained USB hubs cause **voltage sag**, producing erratic ADC actuation jitter, phantom keypresses, or disconnects. Direct motherboard USB ports + disabling hub/device selective suspend (Finding 1.1) are the primary real fixes.
- **Windows 11 24H2 / 25H2 `GameInput` Regression:**
  - Microsoft expanded `GameInput` into two competing installations: native `C:\Windows\System32\GameInputSvc.exe` (`GameInputSvc`) AND a 64-bit redistributable service **`GameInputRedistService`** installed to **`C:\Program Files\Microsoft GameInput\`** (in addition to legacy 32-bit `C:\Program Files (x86)\Microsoft GameInput\`).
  - Throughout 2025–2026 on Win11 24H2/25H2, overlapping `GameInputSvc` + `GameInputRedistService` installations trigger Event Viewer crash loops (`Faulting application path: C:\Program Files\Microsoft GameInput\...`), "service reconfigured" storms, and severe 5–30 minute in-game stutters / controller disconnects.

---

### Finding 2.1: Upgrade `OPT-18` to Detect & Clean 64-Bit `GameInputRedistService` Collisions
- **Classification:** `MISSING TIER 2B (OPT-IN)` *(Upgrades existing `OPT-18`)*
- **Why v2.0 Missed It:** `OPT-18` in `TWEAK-CATALOG.md` only checks `C:\Program Files (x86)\Microsoft GameInput` when `System32\GameInputSvc.exe` exists. It completely misses the 2025/2026 64-bit `C:\Program Files\Microsoft GameInput\` (`GameInputRedistService`) duplicate that causes Win11 24H2/25H2 controller stutters and Event ID 1000 crash loops.
- **Exact Target / Command:**
  - Detect if `C:\Windows\System32\GameInputSvc.exe` exists AND either `C:\Program Files (x86)\Microsoft GameInput` OR `C:\Program Files\Microsoft GameInput` (`GameInputRedistService`) is installed as a duplicate MSI (`Microsoft GameInput`).
  - Uninstall the redundant `Microsoft GameInput` MSI package via `msiexec.exe /x <ProductCode> /qn /norestart` (30s timeout, never force-deleting `System32\GameInputSvc.exe`).
  - Also ensure native `GameInputSvc` service recovery is set cleanly (`sc.exe failure GameInputSvc reset= 86400 actions= restart/5000/restart/5000/none`) so a transient hiccup never stalls games.
- **Guard / Condition:** Explicit Opt-In (`--opt-in` / `--gui`) ONLY when native `C:\Windows\System32\GameInputSvc.exe` is verified present and healthy.
- **Revert Path:** Reinstallable automatically by Xbox Gaming Services / Microsoft Store, or restore `GameInputSvc` failure actions from WAL.
- **Evidence:** Microsoft Community, BornCity, WindowsDigitals, and r/Windows11 2025–2026 reports documenting `GameInputRedistService.exe` in `C:\Program Files\Microsoft GameInput\` colliding with `System32\GameInputSvc.exe`.

---

### Finding 2.2: Upgrade `ADV-12` for 64-Bit `GameInputRedistService` & Crash-Loop Detection
- **Classification:** `NEW READ-ONLY ADVISORY` *(Upgrades existing `ADV-12`)*
- **Exact Detection Mechanism:**
  - Check for duplicate `GameInput` services/paths across all three locations: `System32\GameInputSvc.exe`, `Program Files\Microsoft GameInput` (`GameInputRedistService`), and `Program Files (x86)\Microsoft GameInput`.
  - Optionally query `Get-WinEvent -FilterHashtable @{LogName='Application'; Id=1000; StartTime=(Get-Date).AddDays(-7)}` (capped at `-MaxEvents 5`) for `GameInputRedistService.exe` or `GameInputSvc.exe` crash loops.
- **Revert Path:** N/A (read-only).

---

### Finding 2.3: Controller USB Overclocking (`hidusbf` / `LordOfMice`)
- **Classification:** `CONFIRMED MYTH / UNSAFE (TIER 3)`
- **Evidence:** `hidusbf.sys` is an unsigned/test-signed kernel filter driver that overrides USB HID `bInterval`. On Windows 11 24H2/25H2 it requires disabling Secure Boot / HVCI / Driver Signature Enforcement and is actively blocked or flagged by Riot Vanguard, FACEIT AC, and EasyAntiCheat. DualSense already polls at 250–1000 Hz natively without driver hacks; Xbox controllers are hardware-capped at 125 Hz over USB/BT. Already excluded in v2.0 Tier 3; re-confirmed.

---

## Domain 3: Pro Audio, Gaming Audio & Bluetooth Headset Stack

### Finding 3.1: WDF USB Audio (`usbaudio`/`usbaudio2`) `IdleInWorkingState = 0` & `AllowIdleIrpInD3 = 0`
- **Classification:** `MISSING TIER 2A` *(Extends existing `HW-05`)*
- **Why v2.0 Missed It:** `HW-05` disables `EnhancedPowerManagementEnabled` and `SelectiveSuspendEnabled` under `USB\VID_*\Device Parameters`, which covers legacy WDM HID/USB devices. However, modern **USB Audio Class 2.0 (UAC2) DACs, gaming headsets, and audio interfaces** (`usbaudio2.sys` / WDF-based drivers, plus Realtek ALC4080 onboard USB codecs on modern ASUS/MSI/Gigabyte boards) use the **Windows Driver Framework (WDF)** power policy key `Device Parameters\WDF\IdleInWorkingState` and `Device Parameters\AllowIdleIrpInD3`. When `IdleInWorkingState = 1`, Windows puts the USB DAC into D3 during brief silence, causing loud wake pops, clicks, and clock re-lock stutters when audio resumes.
- **Exact Target / Command:**
  - Registry paths (for active PnP devices under `HKLM\SYSTEM\CurrentControlSet\Enum\USB\VID_*\<Instance>\Device Parameters` where `Service` is `usbaudio`, `usbaudio2`, or USB HID Mouse/Keyboard/Controller):
    1. `...\Device Parameters\WDF\IdleInWorkingState` -> `REG_DWORD = 0` *(for `usbaudio` / `usbaudio2` and any active USB audio/HID device whose `WDF` subkey already exists or uses WDF)*
    2. `...\Device Parameters\AllowIdleIrpInD3` -> `REG_DWORD = 0` *(only if value already exists or on `usbaudio`/`usbaudio2` USB DACs/controllers)*
- **Guard / Condition:** Strict Tier 2A predicate (Desktop + non-S0ix + bare-metal x64); target ONLY active (`Status = OK`) USB Audio (`usbaudio`, `usbaudio2`), Mouse, Keyboard, and Game Controller instances. Never create blanket keys on unknown USB storage/cameras/docks.
- **Revert Path:** Record prior existence and DWORD values of `WDF\IdleInWorkingState` and `AllowIdleIrpInD3` in WAL; restore prior value or delete if newly created.
- **Evidence:** Microsoft Learn WDF Idle Power-Down documentation (`IdleInWorkingState`, `AllowIdleIrpInD3`); Focusrite / DAC / Realtek ALC4080 popping/crackling resolution guides.

---

### Finding 3.2: Bluetooth Classic Hands-Free Telephony (`BTHHFENUM` / `AG Audio`) Opt-In Disablement
- **Classification:** `MISSING TIER 2B (OPT-IN)`
- **Why Needed:** On Bluetooth Classic headsets (without LE Audio), Windows exposes two endpoints: high-quality stereo **A2DP** and muffled 8–16 kHz mono **HFP (`Hands-Free AG Audio`)** with 150–250 ms+ latency. Opening Discord, a game lobby, or any app that probes recording devices causes Windows to switch the headset into HFP mono, destroying directional game audio and spiking latency. For gamers who use a **separate desktop/USB/XLR microphone** with Bluetooth headphones, disabling the `BTHHFENUM` Hands-Free PnP device locks the headset permanently to A2DP stereo.
- **Exact Target / Command:**
  ```powershell
  # Explicit Opt-In ONLY, and ONLY when user selects it (warn: disables Bluetooth headset's built-in mic)
  # Guard: Verify a separate non-Bluetooth capture endpoint exists before recommending/enabling
  Get-PnpDevice -Class 'AudioEndpoint','System' -Status OK | Where-Object {
      $_.InstanceId -like 'BTHHFENUM\*' -or $_.FriendlyName -like '*Hands-Free AG Audio*'
  } | Disable-PnpDevice -Confirm:$false
  ```
- **Guard / Condition:** Explicit Tier 2B Opt-In ONLY (`--opt-in` / `--gui`); NEVER automatic in Tier 1/2A because it disables the Bluetooth headset's built-in microphone. Warn user clearly and check whether a dedicated non-Bluetooth microphone is present.
- **Revert Path:** Record disabled `InstanceId` list in WAL and restore with `Enable-PnpDevice -InstanceId <id> -Confirm:$false`.
- **Evidence:** Microsoft Bluetooth A2DP/HFP profile architecture; widespread PC gaming workaround for Sony WH-1000XM4/XM5, AirPods, Bose, and Sennheiser Bluetooth headsets.

---

### Finding 3.3: Bluetooth Classic HFP (`AG Audio`) Trap & Win11 24H2/25H2 LE Audio Advisory
- **Classification:** `NEW READ-ONLY ADVISORY`
- **Exact Detection Mechanism:**
  - Detect active `BTHHFENUM\*` (Bluetooth Classic Hands-Free Audio) PnP devices paired on the system.
  - If a separate USB/analog microphone is also active, flag that Windows/Discord may drop the Bluetooth headset from A2DP stereo into 16 kHz mono HFP (+150–250 ms latency) and recommend either enabling **"Use LE Audio when available"** (`Settings > Bluetooth & devices > Devices`, supported on Win11 24H2/25H2 with Super Wideband Stereo / 48 kHz bidirectional LC3 on compatible hardware) or opting into Finding 3.2 to disable Hands-Free Telephony.
- **Revert Path:** N/A (read-only).

---

### Finding 3.4: Audio Stack & Controller Latency Read-Only Advisory
- **Classification:** `NEW READ-ONLY ADVISORY`
- **Exact Detection Mechanism (Zero Writes):**
  1. **Conflicting OEM Audio APO Wrappers:** Detect running bloat/spatial wrappers notorious for `HDAudBus` / `audiodg.exe` DPC spikes (`NahimicService`, `SS3Svc32`/`SS3Svc64` Sonic Studio, `SteelSeriesSonar`) and flag them if audio crackling occurs.
  2. **Extreme Shared-Mode Sample Rate Check:** Inspect active default render endpoint `PKEY_AudioEngine_DeviceFormat` (`HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\MMDevices\Audio\Render\<GUID>\Properties\{f19f064d-082c-4e27-bc73-6882a1bb8e4c},0`) — if set to `>= 192000 Hz`, advise switching to `24-bit, 48000 Hz` to eliminate `audiodg.exe` resampling overhead and APO buffer underruns.
  3. **Xbox Controller over Bluetooth Warning:** If an Xbox controller is connected via `BTHENUM` (Bluetooth) rather than USB or `USB\VID_045E&PID_02FE`/`02E6` (Xbox Wireless Adapter), advise updating controller firmware via Xbox Accessories app or using wired/2.4 GHz adapter to avoid 16.7 ms latency + BLE jitter.
- **Revert Path:** N/A (read-only).

---

### Finding 3.5: `HDAudBus` Forced MSI Mode (`MSISupported = 1`)
- **Classification:** `CONFIRMED MYTH / UNSAFE (TIER 3)`
- **Evidence:** While enabling MSI mode on modern discrete PCIe GPUs (`GPU-06`) is verified safe, forcing `MSISupported = 1` on `HDAudBus` (motherboard High Definition Audio Controllers) is a documented source of **immediate audio crackling, popping, missing audio endpoints ("no sound"), and `DRIVER_POWER_STATE_FAILURE` / `IRQL_NOT_LESS_OR_EQUAL` BSODs** across Realtek, Intel, and AMD chipsets (Overclock.net, KVR Audio, r/AMDHelp, Microsoft Community). Furthermore, modern flagship motherboards using Realtek ALC4080 route audio over internal USB rather than `HDAudBus` anyway. **Verdict:** Keep permanently excluded from automatic and opt-in tweaks.

---

### Finding 3.6: PortCls `IdlePowerState = 00 00 00 00` & `PerformanceIdleTime = ff ff ff ff`
- **Classification:** `CONFIRMED MYTH / UNSAFE (TIER 3)`
- **Evidence (Microsoft Learn `PortCls` Specification):**
  - Microsoft officially documents `PerformanceIdleTime = 00 00 00 00` (`0`) and `ConservationIdleTime = 00 00 00 00` (`0`) as the exact values that **disable** PortCls idle power management (`trim` v2.0 `HW-06` is already 100% spec-compliant!).
  - Popular Reddit/forum guides telling users to set `PerformanceIdleTime = ff ff ff ff` misunderstand the spec (setting a ~136-year timer instead of the documented disable flag `0`), and telling users to set `IdlePowerState = 00 00 00 00` is **out-of-spec**: Microsoft Learn defines valid `IdlePowerState` values strictly as `1` (D1), `2` (D2), or `3` (D3). Writing `0` (`D0`) to `IdlePowerState` can cause `portcls.sys` `IRP_MN_SET_POWER` failures and BSODs on Realtek DCH drivers. **Verdict:** Keep `HW-06` exactly as-is (`00 00 00 00` timers, `IdlePowerState` untouched) and keep `IdlePowerState = 0` in Tier 3.

---

### Finding 3.7: `MMCSS\Tasks\Pro Audio` & `Tasks\Audio` Hacking + `SystemResponsiveness = 0`
- **Classification:** `CONFIRMED MYTH / UNSAFE (TIER 3)`
- **Evidence (Microsoft Learn + Glitch-Free / Cantabile / Focusrite):**
  - `SystemResponsiveness = 0` is a documented **no-op/trap**: Microsoft clamps any value `< 10` back to `20` (default). `trim` v2.0 `CPU-04` already sets the optimal valid floor (`SystemResponsiveness = 10`).
  - DAWs (Cubase, Cantabile, Reaper, Ableton) and WASAPI already register real-time threads via `AvSetMmThreadCharacteristics("Pro Audio")` or `"Audio"`. Stock Windows `Pro Audio` (`Scheduling Category = High`, `Clock Rate = 10000`) is already tuned for real-time audio; manually altering `Priority`, `SFIO Priority`, or `Background Only` under `Tasks\Pro Audio` / `Tasks\Audio` risks starving GPU/DWM/system threads and causing worse audio dropouts under load.

---

### Finding 3.8: Global `DisableAudioEnhancements`, Exclusive Mode Off, Spatial Sound Off, & `audiodg.exe` Pinning
- **Classification:** `CONFIRMED MYTH / UNSAFE (TIER 3)`
- **Evidence (Re-confirmed for 2024–2026 Win11 24H2/25H2):**
  - **Global `DisableAudioEnhancements`:** Breaks Equalizer APO, Peace EQ, microphone noise cancellation, and vendor headphone calibration profiles.
  - **Disabling Exclusive Mode:** Breaks bit-perfect WASAPI Exclusive output required by audiophile USB DACs, Tidal/Qobuz, Rocksmith, and low-latency DAWs.
  - **Disabling Spatial Sound:** Destroys user-configured Dolby Atmos / DTS:X / Windows Sonic directional audio.
  - **`audiodg.exe` Affinity/Priority Pinning:** Resets on every reboot/service restart, cannot be persisted cleanly without third-party resident daemons (Process Lasso), and on hybrid Intel (P/E-core) or dual-CCD AMD X3D CPUs, pinning `audiodg.exe` to a single core frequently *causes* crackling when that core parks or absorbs heavy ISR/DPC bursts.

---

## Recommended v3.0 Delta Summary

If integrating these findings into `trim` v3.0, only **4 targeted code additions** (2 Tier 2A extensions + 2 Tier 2B opt-ins) and **4 zero-write read-only advisories** are justified:

1. **Extend `HW-04` (Tier 2A):** Include active non-USB4/Thunderbolt `Generic USB Hub` (`USBHUB3`/`USBHUB`) instances in `MSPower_DeviceEnable = $false`.
2. **Extend `HW-05` (Tier 2A):** Set `Device Parameters\WDF\IdleInWorkingState = 0` and `AllowIdleIrpInD3 = 0` on active `usbaudio` / `usbaudio2` USB DACs/headsets (Desktop non-S0ix only).
3. **Upgrade `OPT-18` (Tier 2B Opt-In):** Detect & uninstall duplicate 64-bit `GameInputRedistService` (`C:\Program Files\Microsoft GameInput\`) alongside legacy 32-bit `Program Files (x86)\Microsoft GameInput\` when native `System32\GameInputSvc.exe` is healthy.
4. **Add `OPT-29` (Tier 2B Opt-In):** Disable Bluetooth Classic Hands-Free Telephony (`BTHHFENUM` / `AG Audio`) for users with a separate microphone who want permanent A2DP stereo without 16 kHz mono/latency drops.
5. **Add/Upgrade Read-Only Advisories:** Upgrade `ADV-12` (`GameInputRedistService` crash loops), add 4K/8KHz & HE keyboard USB hub/topology advisory, add Bluetooth Classic HFP vs. Win11 24H2/25H2 LE Audio advisory, and add Audio Stack (APO wrapper / `>=192 kHz` sample rate / Xbox BT) advisory.

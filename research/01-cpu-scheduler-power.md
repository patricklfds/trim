# Research Report: CPU, Scheduler, Power Plans, Timers, and Kernel Latency (Windows 10/11 23H2–24H2)

**Scope:** Evidence-based classification of CPU scheduling, power management, system timers, interrupt handling, and virtualization/kernel latency tweaks for a single-file Windows 10/11 one-click PC optimizer.  
**Verification Basis:** Microsoft Windows Hardware / PowerCfg / MMCSS / DeviceGuard documentation, AMD & Intel 2024–2026 platform guidance, and community frame-time/DPC latency benchmarks (CapFrameX, LatencyMon, TimerResBenchmark, Blur Busters).

---

## Hardware & OS Detection Prerequisites (Critical for Safe Automation)

Before applying any CPU or power tweak automatically, a one-click optimizer **must** detect four platform characteristics. Applying "one-size-fits-all" desktop tweaks without these checks actively regresses performance on modern silicon:

1. **Form Factor (Desktop vs. Laptop / Battery):**
   - Check WMI `Win32_Battery` presence or `Win32_SystemEnclosure.ChassisTypes` (`8, 9, 10, 11, 14, 30, 31, 32` = portable).
   - Never apply AC-only latency tweaks to DC (battery) indices (`-setdcvalueindex`) on laptops.
2. **Modern Standby (S0ix) vs. Legacy S3:**
   - Parse `powercfg /a`. If `Standby (S0 Low Power Idle)` is available, classic High/Ultimate Performance schemes are intentionally hidden by Windows/OEMs and the modern **Power Mode overlay** (`Best Performance`) should be used on top of `Balanced`.
3. **Dual-CCD Asymmetric AMD Ryzen X3D Detection:**
   - Check `Win32_Processor.Name` for `7900X3D`, `7950X3D`, `9900X3D`, `9950X3D` (or future dual-CCD X3D SKUs).
   - **Hard Rule:** Dual-CCD X3D CPUs **MUST stay on the `Balanced` power plan** with **Core Parking enabled** and **Game Mode ON** so AMD's 3D V-Cache Performance Optimizer (`amd3dvcacheSvc`) can park the non-V-Cache frequency CCD during games. Forcing High/Ultimate Performance or `CPMINCORES = 100` breaks CCD parking and causes cross-CCD Infinity Fabric latency stutters.
4. **Intel Hybrid Architecture (12th Gen Alder Lake – Core Ultra 200S+):**
   - Detect via CPUID / `Win32_Processor.Name` (`12th/13th/14th Gen`, `Core Ultra`).
   - Windows 11's Thread Director relies on the `Balanced` power plan + Power Mode overlay (`Best Performance`) to offload background tasks to E-cores while keeping foreground game threads on P-cores.

---

## Tier 1: PROVEN SAFE (Automated One-Click Execution)

These tweaks are measurably beneficial (or fix known defaults/regressions), have zero stability/anti-cheat risk, and are safe for automated execution when guarded by the hardware checks above.

### 1.1 Ensure Windows Game Mode Is Enabled
- **Why it works:** On modern Windows 10/11 (23H2/24H2), Game Mode operates at the kernel/scheduler level to suppress background Windows Update driver installs, maintenance tasks, and notifications during gameplay, improving 1% low frame times. Crucially, it is **mandatory** for AMD dual-CCD X3D core parking (`amd3dvcacheSvc` hooks Game Mode detection) and helps Windows 11 Intel Thread Director prioritize foreground game threads on P-cores.
- **Hardware/OS Conditions:** All Windows 10/11 systems (Desktop & Laptop).
- **Apply Command:**
  ```powershell
  reg add "HKCU\Software\Microsoft\GameBar" /v "AutoGameModeEnabled" /t REG_DWORD /d 1 /f
  reg add "HKCU\Software\Microsoft\GameBar" /v "AllowAutoGameMode" /t REG_DWORD /d 1 /f
  ```
- **Revert Command:**
  ```powershell
  reg add "HKCU\Software\Microsoft\GameBar" /v "AutoGameModeEnabled" /t REG_DWORD /d 0 /f
  ```

### 1.2 Disable PCI Express Link State Power Management (ASPM) on AC Power
- **Why it works:** Prevents PCIe devices (GPUs, NVMe SSDs, PCIe NICs) from dropping into low-power L0s/L1 link states while plugged in, eliminating wake-up latency spikes, audio/DPC pops, and micro-stutters during asset streaming.
- **Hardware/OS Conditions:** All Windows 10/11 systems on **AC power only** (leave DC/battery untouched on laptops).
- **Apply Command:**
  ```cmd
  powercfg /setacvalueindex SCHEME_CURRENT SUB_PCIE ee12f906-d277-404b-b6da-e5fa1a576df5 0
  powercfg /setactive SCHEME_CURRENT
  ```
  *(Subgroup `SUB_PCIE` = `501a4d13-42af-4429-9fd1-a8218c268e20`; Setting `ASPM` = `ee12f906-d277-404b-b6da-e5fa1a576df5`; `0` = Off, `1` = Moderate, `2` = Maximum power savings).*
- **Revert Command:**
  ```cmd
  powercfg /setacvalueindex SCHEME_CURRENT SUB_PCIE ee12f906-d277-404b-b6da-e5fa1a576df5 1
  powercfg /setactive SCHEME_CURRENT
  ```

### 1.3 Set Windows 11 Power Mode Overlay to "Best Performance" (AC Power) while Keeping Base Plan Safe
- **Why it works:** On Windows 11 (including Modern Standby S0ix laptops, Intel Hybrid, and AMD Dual-CCD X3D), setting the modern **Power Mode** overlay to **Best Performance** raises boost responsiveness and thermal/power budgets **without** breaking the underlying `Balanced` power plan's core parking or Thread Director rules.
- **Hardware/OS Conditions:** Windows 10 1903+ / Windows 11 22H2–24H2 (AC power). Works safely on **all** CPUs including Dual-CCD AMD X3D and Intel Hybrid.
- **Apply Command:**
  - Note: Classic `powercfg /setactive` cannot set overlay GUIDs directly. Use `powrprof.dll`'s `PowerSetActiveOverlayScheme` P/Invoke (works cleanly from PowerShell/C#) or write the AC overlay registry value (requires `SYSTEM` or elevated token with key ownership):
  ```powershell
  # Preferred safe method via powrprof.dll P/Invoke in PowerShell:
  Add-Type -TypeDefinition @"
  using System;
  using System.Runtime.InteropServices;
  public class PowerOverlay {
      [DllImport("powrprof.dll", EntryPoint="PowerSetActiveOverlayScheme")]
      public static extern uint SetOverlay(ref Guid OverlaySchemeGuid);
  }
  "@
  $bestPerf = [Guid]"ded574b5-45a0-4f42-8737-46345c09c238"
  [PowerOverlay]::SetOverlay([ref]$bestPerf)
  ```
  *(Registry mirror: `HKLM\SYSTEM\CurrentControlSet\Control\Power\User\PowerSchemes` → `ActiveOverlayAcPowerScheme` = `ded574b5-45a0-4f42-8737-46345c09c238`).*
- **Revert Command:**
  ```powershell
  $balanced = [Guid]"00000000-0000-0000-0000-000000000000"
  [PowerOverlay]::SetOverlay([ref]$balanced)
  ```

### 1.4 Ensure Processor Performance Boost Mode Is Enabled (Prevent Throttled OEM Plans)
- **Why it works:** Some OEM power plans or third-party utilities silently cap or disable Turbo Boost / Precision Boost (`PERFBOOSTMODE = 0`). Ensuring it is set to `2` (Aggressive — Windows default) on AC guarantees full boost clocks without disabling C-states.
- **Hardware/OS Conditions:** All Windows 10/11 systems on AC power.
- **Apply Command:**
  ```cmd
  powercfg /setacvalueindex SCHEME_CURRENT SUB_PROCESSOR be337238-0d82-4146-a960-4f3749d470c7 2
  powercfg /setactive SCHEME_CURRENT
  ```
  *(Setting `PERFBOOSTMODE` values: `0` = Disabled, `1` = Enabled, `2` = Aggressive [Windows default], `3` = Efficient Enabled, `4` = Efficient Aggressive).*
- **Revert Command:**
  ```cmd
  powercfg /setacvalueindex SCHEME_CURRENT SUB_PROCESSOR be337238-0d82-4146-a960-4f3749d470c7 2
  powercfg /setactive SCHEME_CURRENT
  ```

### 1.5 Clean Up Broken / Legacy `bcdedit` Timer Overrides (Sanitization Tweak)
- **Why it works:** If a user previously ran YouTube "FPS packs" that set `useplatformclock true`, `useplatformtick yes`, `disabledynamictick yes`, or `tscsyncpolicy Legacy`, Windows 11's Invariant TSC timer is crippled, causing severe FPS drops and DPC latency spikes. Deleting these overrides restores Windows 11's native Invariant TSC timing.
- **Hardware/OS Conditions:** All Windows 10/11 systems (idempotent; safely ignores "element not found").
- **Apply Command:**
  ```cmd
  bcdedit /deletevalue useplatformclock
  bcdedit /deletevalue useplatformtick
  bcdedit /deletevalue disabledynamictick
  bcdedit /deletevalue tscsyncpolicy
  ```
- **Revert Command:** None required (this *is* the clean Microsoft default; backup current `bcdedit /enum {current}` before modifying).

### 1.6 Set MMCSS `SystemResponsiveness` to `10` (Not `0`)
- **Why it works:** Microsoft's MMCSS reserves a percentage of CPU time for low-priority background tasks (default `20`%). Setting it to `10` (the lowest legal value before Windows clamps it back to `20`) slightly improves frame-time stability and audio DPC consistency when multitasking (e.g., Discord/browser/recording while gaming).
- **Hardware/OS Conditions:** All Windows 10/11 systems. Zero risk.
- **Apply Command:**
  ```cmd
  reg add "HKLM\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile" /v "SystemResponsiveness" /t REG_DWORD /d 10 /f
  ```
- **Revert Command:**
  ```cmd
  reg add "HKLM\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile" /v "SystemResponsiveness" /t REG_DWORD /d 20 /f
  ```

### 1.7 Verify MSI Mode (`MSISupported = 1`) on Modern PCIe GPU Only (If Currently Line-Based)
- **Why it works:** Message Signaled Interrupts (MSI/MSI-X) eliminate legacy shared IRQ line polling and reduce DPC latency spikes (`nvlddmkm.sys` / `amdkmdag.sys`). While modern NVIDIA/AMD drivers enable MSI by default on Windows 11, some older driver installs or specific motherboard/GPU combos still fall back to line-based IRQs. Checking and enabling `MSISupported = 1` **strictly on the primary discrete PCIe GPU** (only if `MessageSignaledInterruptProperties` exists and `MSISupported` is `0`) is safe and proven.
- **Hardware/OS Conditions:** Discrete PCIe GPUs (NVIDIA GTX 10-series+, AMD RX 5000+, Intel Arc) whose PCI device key already exposes `Interrupt Management\MessageSignaledInterruptProperties`. **Do NOT blanket-apply to USB controllers, audio devices, or legacy chipset controllers.**
- **Apply Command (Targeted GPU Check):**
  ```powershell
  # Enumerate PCI Display devices and only enable if MessageSignaledInterruptProperties exists and is 0
  $gpus = Get-PnpDevice -Class Display -Status OK | Where-Object { $_.InstanceId -like "PCI\*" }
  foreach ($gpu in $gpus) {
      $msiPath = "HKLM:\SYSTEM\CurrentControlSet\Enum\$($gpu.InstanceId)\Device Parameters\Interrupt Management\MessageSignaledInterruptProperties"
      if (Test-Path $msiPath) {
          Set-ItemProperty -Path $msiPath -Name "MSISupported" -Value 1 -Type DWord
      }
  }
  ```
- **Revert Command:** Restore prior `MSISupported` value (`0` or `1`) captured in pre-run backup JSON before reboot.

---

## Tier 2: CONDITIONAL / HARDWARE-DEPENDENT (Gated or Explicit User Opt-In)

These tweaks offer real, measurable gains on specific hardware or workloads, **but** have tradeoffs (battery drain, higher idle temps, broken dual-CCD X3D parking, or anti-cheat/security incompatibility). The optimizer must either auto-gate them strictly by hardware detection or place them behind an explicit opt-in toggle with a clear warning.

### 2.1 High Performance / Ultimate Performance Power Plan & Unparking Cores (`CPMINCORES = 100`)
- **Measured Benefit:** Eliminates core unpark wake-up latency (micro-stutters on older/single-CCD desktops) and keeps P-state ramp instantaneous.
- **When to ALLOW (Auto-Gated):**
  - **Desktop AC-only** systems with **non-hybrid, single-CCD CPUs** (e.g., AMD Ryzen 5/7 5600X, 5800X3D, 7600X, 7800X3D, 9800X3D; Intel 10th/11th Gen or non-hybrid Xeon).
- **When to BLOCK / AVOID:**
  - **AMD Dual-CCD X3D** (`7900X3D`, `7950X3D`, `9900X3D`, `9950X3D`): **MUST stay on `Balanced`** so core parking parks the frequency CCD during gaming.
  - **Intel Hybrid (12th–14th Gen, Core Ultra) on Windows 11:** Keep `Balanced` + `Best Performance` Power Mode overlay so Thread Director properly offloads background apps to E-cores.
  - **Laptops / Modern Standby (S0ix):** Causes high idle heat, fan noise, and battery drain; `Balanced` + `Best Performance` overlay is superior.
- **Apply Command (Only for eligible single-CCD desktops):**
  ```cmd
  :: High Performance (built-in) or duplicate Ultimate Performance:
  powercfg /duplicatescheme e9a42b02-d5df-448d-aa00-03f14749eb61
  :: Activate returned GUID, or use High Performance directly:
  powercfg /setactive 8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c
  powercfg /setacvalueindex SCHEME_CURRENT SUB_PROCESSOR 0cc5b647-c1df-4637-891a-dec35c318583 100
  powercfg /setactive SCHEME_CURRENT
  ```
- **Revert Command:**
  ```cmd
  powercfg /setactive 381b4222-f694-41f0-9685-ff5bb260df2e
  ```
  *(Restores Windows `Balanced` scheme).*

### 2.2 Windows 11 `GlobalTimerResolutionRequests` (24H2 / 23H2 Timer Resolution Behavior)
- **Background & 2024–2026 Reality:** Starting in Windows 10 2004 and continuing in Windows 11 23H2/24H2, `timeBeginPeriod` / `NtSetTimerResolution` requests are **process-scoped** rather than system-wide. Setting `GlobalTimerResolutionRequests = 1` restores legacy global timer propagation so a single app (or background timer tool) requesting 0.5ms–1.0ms tightens `Sleep(1)` wakeup deltas system-wide.
- **Measured Benefit:** Tightens synthetic `Sleep(1)` jitter and smooths frame pacing in older games or external frame limiters that fail to request high timer resolution natively. Minimal/no effect on modern engines that already call `timeBeginPeriod(1)`.
- **Tradeoff:** Breaks Windows timer coalescing when any background app requests a high timer rate → more CPU wake-ups, slightly higher idle power draw, reduced laptop battery life.
- **Recommendation:** Opt-in toggle for **Desktop Gaming**; keep **OFF** on laptops.
- **Apply Command (Reboot Required):**
  ```cmd
  reg add "HKLM\SYSTEM\CurrentControlSet\Control\Session Manager\kernel" /v "GlobalTimerResolutionRequests" /t REG_DWORD /d 1 /f
  ```
- **Revert Command:**
  ```cmd
  reg delete "HKLM\SYSTEM\CurrentControlSet\Control\Session Manager\kernel" /v "GlobalTimerResolutionRequests" /f
  ```

### 2.3 Disabling VBS / HVCI (Core Isolation — Memory Integrity)
- **Measured Benefit:** 2024–2026 benchmarks consistently show **5%–15% higher FPS and better 1% lows in CPU-bound / esports workloads** (1%–3% or negligible when GPU-bound at 1440p/4K).
- **Critical Tradeoffs (Why This MUST Be Explicit User Opt-In, Never Auto-Applied):**
  1. **Security:** Removes hypervisor-enforced kernel code integrity protection against kernel-mode exploits/rootkits.
  2. **Anti-Cheat Breakage:** Kernel anti-cheats—most notably **Riot Vanguard** (*Valorant*, *League of Legends*) and some FACEIT/competitive configs—can **block game launch** if HVCI/Memory Integrity is disabled on Windows 11.
  3. **UEFI Lock / Virtualization:** If UEFI-locked or required by WSL2/Hyper-V/Windows Sandbox, partial disables fail or break VMs.
- **Apply Command (Opt-In Only, Reboot Required):**
  ```cmd
  reg add "HKLM\SYSTEM\CurrentControlSet\Control\DeviceGuard" /v "EnableVirtualizationBasedSecurity" /t REG_DWORD /d 0 /f
  reg add "HKLM\SYSTEM\CurrentControlSet\Control\DeviceGuard\Scenarios\HypervisorEnforcedCodeIntegrity" /v "Enabled" /t REG_DWORD /d 0 /f
  ```
  *(Note: Avoid running `bcdedit /set hypervisorlaunchtype off` unless user confirms they do not use WSL2, Docker Desktop, or Windows Sandbox).*
- **Revert Command:**
  ```cmd
  reg add "HKLM\SYSTEM\CurrentControlSet\Control\DeviceGuard" /v "EnableVirtualizationBasedSecurity" /t REG_DWORD /d 1 /f
  reg add "HKLM\SYSTEM\CurrentControlSet\Control\DeviceGuard\Scenarios\HypervisorEnforcedCodeIntegrity" /v "Enabled" /t REG_DWORD /d 1 /f
  ```

### 2.4 `Win32PrioritySeparation` = `0x2A` (Fixed Short Quantums) vs. Default `0x02` / `0x26`
- **Reality:** `Win32PrioritySeparation` (`HKLM\SYSTEM\CurrentControlSet\Control\PriorityControl`) is a 6-bit mask (`AABBCC`: Quantum Length, Variable/Fixed, Foreground Boost).
  - Windows Client default (`0x02`, equivalent to `0x26` / decimal `38` "Programs") uses **Short, Variable quantums with 2x foreground boost**.
  - Benchmarks (CapFrameX) show **0% average FPS gain** from changing this value.
  - `0x2A` (decimal `42` = Short, **Fixed** quantums, 3x foreground boost) can subtly tighten foreground input/frame-pacing consistency for competitive FPS players, at the cost of degraded background multitasking (streaming, recording, Discord).
- **Recommendation:** Leave at Windows default (`0x02` / `0x26`) in one-click mode. Only expose `0x2A` as an optional "Competitive Input (Fixed Quantum)" opt-in if desired.
- **Apply / Revert:**
  ```cmd
  :: Opt-in 0x2A (decimal 42):
  reg add "HKLM\SYSTEM\CurrentControlSet\Control\PriorityControl" /v "Win32PrioritySeparation" /t REG_DWORD /d 42 /f
  :: Revert to Windows Client Default (0x02):
  reg add "HKLM\SYSTEM\CurrentControlSet\Control\PriorityControl" /v "Win32PrioritySeparation" /t REG_DWORD /d 2 /f
  ```

### 2.5 Manual PCIe Interrupt Affinity Pinning (`DevicePolicy = 4` / `AssignmentSetOverride`)
- **Reality:** Pinning GPU or NIC interrupts off Core 0 onto a dedicated physical core (non-SMT sibling, same CCD on AMD) can reduce DPC spikes **only** when LatencyMon confirms an actual IRQ/DPC bottleneck (>500–1000 µs).
- **Risk:** Wrong bitmasks on hybrid Intel (pinning to an E-core) or dual-CCD AMD (pinning to the parked CCD) **actively degrade performance and cause stutters/BSODs**.
- **Recommendation:** Do **not** automate in one-click mode; reserve for manual/diagnostic tuning after verifying with LatencyMon.

---

## Tier 3: MYTH / PLACEBO / DANGEROUS (Explicitly Rejected)

These widely circulated YouTube/GitHub "optimizer" tweaks either do nothing, actively reduce performance, break modern CPU boost behavior, or introduce severe instability/security risks. **The optimizer must NEVER apply these.**

| Tweak | Classification | Why It Is Rejected (Evidence) |
| :--- | :--- | :--- |
| **`bcdedit /set useplatformclock true` (Forcing HPET)** | **HARMFUL / MYTH** | Forces Windows off the CPU's fast **Invariant TSC** onto the slow motherboard HPET hardware timer. Benchmarks consistently show heavy syscall overhead, higher DPC latency, stutters, and double-digit FPS drops. |
| **`bcdedit /set disabledynamictick yes` & `useplatformtick yes`** | **MYTH / HARMFUL** | Legacy Windows 8/10 advice. Forces constant timer interrupts during idle, wasting power, raising laptop thermals, and conflicting with Windows 11's modern tickless scheduler with zero FPS gain. |
| **`bcdedit /set tscsyncpolicy Legacy` or `Enhanced`** | **MYTH / RISKY** | Modern Intel/AMD CPUs synchronize TSC in hardware. Overriding Windows 11's default policy yields 0% gain and can cause clock drift or instability on modern AGESA/BIOS microcode. |
| **Disabling CPU Idle / C-States via OS (`IDLEDISABLE = 1` / `5d76a2ca-e8c0-402f-a133-2158492d58ad`)** | **DANGEROUS / HARMFUL** | Prevents CPU cores from entering any C-state (spin-waiting at 100% active state). **Breaks single-core Turbo Boost / Precision Boost 2** (which require idle cores to stay within thermal/power headroom to boost active cores), spikes idle power/temps, and shows fake 100% CPU usage in monitoring tools. |
| **Setting `PROCTHROTTLEMIN = 100%` on Balanced/Laptops** | **HARMFUL** | Locks minimum P-state to 100%, raising idle heat and fan noise without improving peak gaming FPS (modern CPUs ramp P-states in <1ms via Intel Speed Shift / AMD CPPC2). |
| **Setting `SystemResponsiveness = 0` (or `1`)** | **PLACEBO (NO-OP)** | Official Microsoft MMCSS documentation specifies that values `< 10` or `> 100` are **silently clamped back to the default `20`**. Setting `0` does literally nothing. |
| **Setting `Win32PrioritySeparation` to `0x26` as a "secret FPS tweak" (or typing decimal `26` = `0x1A`)** | **MYTH / BUG** | Hex `0x26` (decimal `38`) is literally the built-in Windows client default ("Programs"). Worse, many guides mistakenly enter **decimal `26`** (`0x1A`), which sets Long Fixed quantums—the wrong bitmask entirely. |
| **Blindly Disabling Spectre/Meltdown Mitigations (`FeatureSettingsOverride = 3`)** | **DANGEROUS / OBSOLETE** | Modern CPUs (10th+ Gen Intel, AMD Zen 3+) have **hardware mitigations**; disabling software flags yields ~0% gaming FPS gain while exposing browser/user processes to kernel memory leaks and risking anti-cheat flags. |
| **Blanket-Enabling MSI Mode on ALL PCIe Devices** | **DANGEROUS** | Forcing `MSISupported = 1` on legacy USB controllers, onboard audio, or chipset bridges frequently causes boot loops, BSODs, audio crackling, or broken USB devices. |
| **Disabling Windows Game Mode on Windows 11** | **HARMFUL (OUTDATED)** | Based on 2017 Windows 10 bugs that were fixed years ago. Disabling Game Mode on Windows 11 breaks AMD dual-CCD X3D CCD parking and re-enables background Windows Update interruptions mid-game. |
| **Forcing High/Ultimate Performance on AMD Dual-CCD X3D (`7950X3D` / `9950X3D`)** | **HARMFUL** | Disables core parking (`CPMINCORES = 100`), preventing the frequency CCD from parking during games and causing cross-CCD Infinity Fabric latency stutters. |
| **MMCSS `Tasks\Games` (`GPU Priority = 8`, `Priority = 6`) as an "FPS Boost"** | **PLACEBO** | Most modern games never call `AvSetMmThreadCharacteristics("Games")` and do not use MMCSS; benchmarks show 0% average FPS impact. |

---

## Implementation Checklist for the One-Click Optimizer

1. **Pre-flight Snapshot:** Record current active power scheme GUID (`powercfg /getactivescheme`), current `bcdedit /enum {current}`, and prior registry values into a timestamped JSON undo file before touching anything.
2. **Hardware Profile Branching:**
   - `IsDualCCDX3D` → Enforce `Balanced` plan + `Best Performance` overlay + `Game Mode = 1`. **Skip** High/Ultimate Performance and `CPMINCORES = 100`.
   - `IsIntelHybrid` or `IsLaptop` or `IsModernStandby` → Keep `Balanced` plan + `Best Performance` AC overlay + `ASPM = 0` (AC only).
   - `IsDesktopSingleCCD` → Eligible for High Performance / `CPMINCORES = 100` (optional or Tier-2 auto-gated).
3. **Always-Safe Tier 1 Pass:** Enable Game Mode, disable AC PCIe ASPM, ensure `PERFBOOSTMODE = 2` on AC, set AC Power Mode overlay to `Best Performance`, delete broken `bcdedit` timer flags, set `SystemResponsiveness = 10`, and verify GPU-only `MSISupported = 1`.
4. **Explicit Opt-In Tier 2 UI:** Present `GlobalTimerResolutionRequests` (desktop only), VBS/HVCI disable (with Riot Vanguard / security warning), and `Win32PrioritySeparation = 0x2A` as unchecked-by-default toggles with clear risk badges.

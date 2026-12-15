# trim v3.0 Deep Kernel, Scheduler, Power & DPC/ISR Latency Audit
## Overclock.net, Calypto, Melody, Windows Internals & 2025–2026 Hardware (Arrow Lake / Zen 5 X3D / Win11 25H2–26H1)

**Baseline Audited:**
- [TWEAK-CATALOG.md](TWEAK-CATALOG.md)
- [v2-00-CERTIFIED-SPEC.md](v2-00-CERTIFIED-SPEC.md)

**Classification Key:**
- `MISSING TIER 1` — 100% safe, universal, reversible automatic tweak missing from v2.0.
- `MISSING TIER 2A` — Hardware-gated automatic tweak (strict predicate, AC-only, reversible) missing from v2.0.
- `MISSING TIER 2B (OPT-IN)` — Valid enthusiast/troubleshooting tweak with tradeoffs; explicit `--opt-in` / `--gui` only.
- `NEW READ-ONLY ADVISORY` — Zero-write diagnostic check for the Coverage & Safety Receipt.
- `CONFIRMED MYTH / UNSAFE (TIER 3)` — Placebo, no-op on Win11, or actively harmful to boost ceilings, hybrid scheduling, X3D parking, or stability.

---

## Executive Summary

`trim` v2.0's kernel, power, and scheduler baseline is already remarkably tight — it correctly excludes almost the entire body of Overclock.net / Calypto / Melody kernel myths (`IDLEDISABLE=1`, `bcdedit` timer overrides, `PowerThrottlingOff=1`, `SystemResponsiveness=0`, `MMCSS\Tasks\Games`, `INTSTEERMODE=5/6`).

However, auditing v2.0 against **2025–2026 hardware topology** (Intel Core Ultra 200S/H Arrow Lake, AMD Ryzen 9 9950X3D/9900X3D), **Windows 11's actual `SUB_PROCESSOR` Efficiency Class 1/2 GUID schema**, and **Windows 11 25H2/26H1** uncovered **zero missing Tier 1 tweaks**, **3 genuine missing Tier 2A fixes**, **1 minor Tier 2B refinement**, **3 high-value new Read-Only Advisories**, and **14 confirmed Tier 3 myths/hazards** to document permanently.

| Category | Count | Highlights |
| :--- | :---: | :--- |
| `MISSING TIER 1` | **0** | v2.0's universal Tier 1 kernel/power/MMCSS baseline is complete. |
| `MISSING TIER 2A` | **3** | `PERFEPP1` (P-core EPP on Intel 2-tier Hybrid desktops incl. Arrow Lake-S); 3-tier Hybrid `Class N-1` targeting for `V2-CPU-04` (Arrow Lake-H/Meteor/Lunar Lake); `LATENCYHINTEPP` (Class 0/1/2) on AC. |
| `MISSING TIER 2B (OPT-IN)` | **1** | `OPT-04` build-guard update for Win11 25H2 (`26200`) + optional `0x28` (Short Fixed, No Foreground Boost) selector under existing `OPT-05`. |
| `NEW READ-ONLY ADVISORY` | **3** | AMD Zen 5 Dual-CCD X3D `AmdAppCompatSvc` check; Intel Arrow Lake PPM Provisioning / IPF-DTT / pre-`0x114` microcode check; Win11 `26H1` (Build `28000` Bromine) platform branch awareness. |
| `CONFIRMED MYTH / UNSAFE (TIER 3)` | **14** | `IDLEDEMOTE`/`IDLEPROMOTE`, `CPINCREASETIME`/`CPDECREASETIME`/`CPDISTRIB`, `PERFAUTONOMOUSWINDOW`, `HETEROPOLICY`/`SCHEDPOLICY`/`SHORTSCHEDPOLICY`, `INTSTEERMODE=3`/`INTSTEERTIME`/`INTSTEERLOAD`, `NoLazyMode`/`LazyModeTimeout`, `csrss.exe` IFEO priority, `DistributeTimers`, `SerializeTimerExpiration`, `ThreadDpcEnable=0`, `DpcWatchdogProfileOffset`, `CoalescingTimerInterval=0`. |

---

## Section 1: Intel Arrow Lake (Core Ultra 200S/H) & AMD Zen 5 X3D (9800X3D / 9900X3D / 9950X3D)

### 1.1 `MISSING TIER 2A` — `V3-CPU-01`: Efficiency Class 1 P-Core EPP (`PERFEPP1 = 0`) on Intel Hybrid Desktops (Incl. Arrow Lake-S)
- **Root Cause Gap in v2.0:** `V2-CPU-01` sets `PERFEPP = 0` (`36687f9e-e3a5-4dbf-b1dc-15eb381c6863`) on non-S0ix desktops. On Intel Hybrid desktops (Alder Lake 12th Gen, Raptor Lake 13th/14th Gen, and **Arrow Lake Core Ultra 200S**), Windows assigns E-cores to **Efficiency Class 0** and P-cores (Lion Cove / Golden Cove / Raptor Cove) to **Efficiency Class 1**. Setting only `...6863` tunes the E-cores while leaving P-cores on their default `PERFEPP1`! On Arrow Lake-S in particular, delayed P-core frequency ramp under `Balanced` was one of the primary documented causes of gaming 1% low regressions.
- **Exact Target / Command (AC Only):**
  - Subgroup: `SUB_PROCESSOR` (`54533251-82be-4824-96c1-47b60b740d00`)
  - Setting GUID (Class 1): `36687f9e-e3a5-4dbf-b1dc-15eb381c6864` (`PERFEPP1` — *Processor energy performance preference policy for Processor Power Efficiency Class 1*)
  - Setting GUID (Class 2, if 3-tier non-S0ix desktop ever exists): `36687f9e-e3a5-4dbf-b1dc-15eb381c6865` (`PERFEPP2`)
  - Command: `powercfg /setacvalueindex SCHEME_CURRENT 54533251-82be-4824-96c1-47b60b740d00 36687f9e-e3a5-4dbf-b1dc-15eb381c6864 0`
- **Strict Hardware Predicate:** Bare-metal x64 + Desktop (non-laptop, non-S0ix) + Hybrid CPU (`EfficiencyClass` distinct count `>= 2`) + AC online. (Also extend `--laptop-dc` opt-in AC `PERFEPP = 10` to target the top Efficiency Class `Class N-1` so Arrow Lake-H / Meteor Lake P-cores receive `10` on AC rather than LP-E cores.)
- **Revert Path:** Restore prior AC `DWORD` index for `36687f9e-e3a5-4dbf-b1dc-15eb381c6864` (and `...6865` if touched) via `PowerWriteACValueIndex` + `PowerSetActiveScheme`.
- **Evidence:** Direct Windows 11 `powercfg /qh SCHEME_CURRENT SUB_PROCESSOR` schema verification; Intel/PCWorld/TechPowerUp Arrow Lake-S Windows 11 24H2/25H2 PPM ramp testing.

### 1.2 `MISSING TIER 2A` — `V3-CPU-02`: 3-Tier Hybrid Topology Fix for `V2-CPU-04` (Arrow Lake-H / Meteor Lake / Lunar Lake)
- **Root Cause Gap in v2.0:** `V2-CPU-04` checks `EfficiencyClass > 1` and hardcodes Class 1 (`LATENCYHINTPERF1` `619b7505-003b-4e82-b7a6-4dd29c300972 = 99`, `LATENCYHINTUNPARK1` `616cdaa5-695e-4545-97ad-97dc2d1bdd89 = 100`). On 3-tier hybrid mobile CPUs (**Core Ultra 200H Arrow Lake-H**, Core Ultra 100H Meteor Lake, Lunar Lake), Windows enumerates **3 Efficiency Classes**:
  - Class 0 = LP-E cores (SoC tile)
  - Class 1 = E-cores (Compute tile)
  - Class 2 = P-cores (Compute tile)
  Hardcoding Class 1 targets the **E-cores** instead of the **P-cores**!
- **Exact Target / Command (AC Only):**
  - Dynamically query distinct `EfficiencyClass` count (`N`).
  - Target `Class (N - 1)`:
    - If `N == 1` (Non-hybrid, non-Dual-CCD-X3D): `619b7505-003b-4e82-b7a6-4dd29c300971 = 99` + `616cdaa5-695e-4545-97ad-97dc2d1bdd88 = 100`
    - If `N == 2` (2-tier Hybrid, e.g., Arrow Lake-S, 12th–14th Gen): `619b7505-003b-4e82-b7a6-4dd29c300972 = 99` + `616cdaa5-695e-4545-97ad-97dc2d1bdd89 = 100`
    - If `N >= 3` (3-tier Hybrid, e.g., Arrow Lake-H, Meteor Lake, Lunar Lake): `619b7505-003b-4e82-b7a6-4dd29c300973 = 99` (Class 2 P-cores; note Windows defines `LATENCYHINTUNPARK` for Class 0/1 only, so skip unpark override on Class 1 E-cores).
- **Strict Hardware Predicate:** Bare-metal x64, AC only; continue skipping `LATENCYHINTUNPARK*` on AMD Dual-CCD X3D.
- **Revert Path:** Restore prior AC `DWORD` index for the modified GUID(s).
- **Evidence:** Direct Windows 11 `SUB_PROCESSOR` GUID enumeration (`619b7505-...0971` / `0972` / `0973`).

### 1.3 `MISSING TIER 2A` — `V3-CPU-03`: Latency-Sensitivity Hint EPP (`LATENCYHINTEPP = 0`) on AC
- **Mechanism:** Windows 11 exposes a dedicated `SUB_PROCESSOR` setting — **Latency sensitivity hint processor energy performance preference** — that fires *only* when a thread/driver signals a latency-sensitivity hint (DWM, audio, game input/render threads), dropping hardware EPP to `0` instantaneously without raising idle clocks or idle power when no latency-sensitive work is active.
- **Exact Target / Command (AC Only):**
  - Class 0 (non-hybrid): `4b70f900-cdd9-4e66-aa26-ae8417f98173 = 0`
  - Class 1 (2-tier hybrid P-cores): `4b70f900-cdd9-4e66-aa26-ae8417f98174 = 0`
  - Class 2 (3-tier hybrid P-cores): `4b70f900-cdd9-4e66-aa26-ae8417f98175 = 0`
- **Strict Hardware Predicate:** Bare-metal x64, AC only; target top Efficiency Class `Class (N - 1)` (safe even on Dual-CCD AMD X3D because it does NOT unpark cores — it only drops EPP on already-active cores during latency-hint bursts).
- **Revert Path:** Restore prior AC `DWORD` index for the touched GUID.
- **Evidence:** Direct Windows 11 `SUB_PROCESSOR` schema (`4b70f900-cdd9-4e66-aa26-ae8417f98173/174/175`).

### 1.4 Verification of `CPU-02` (Best Performance Overlay) on AMD Dual-CCD X3D (`9950X3D` / `9900X3D` / `7950X3D`)
- **Audit Question:** Does `trim` v2.0 `CPU-02` (`PowerSetActiveOverlayScheme(ded574b5-45a0-4f42-8737-46345c09c238)` — Win11 Power Mode = *Best Performance* on the `Balanced` plan) break AMD Dual-CCD X3D core parking?
- **Verdict:** **SAFE — KEEP AS-IS.** Switching the underlying Control Panel **Power Plan** to *High Performance* or *Ultimate Performance* breaks X3D core parking (which v2.0 already blocks via `HW-14` and flags via `ADV-18`). In contrast, keeping the underlying plan on **Balanced** while setting the Win11 **Power Mode overlay** to *Best Performance* preserves `amd3dvcacheSvc` / `AmdAppCompatSvc` CCD1 core parking while improving boost responsiveness.

### 1.5 `NEW READ-ONLY ADVISORY` — `ADV-19`: AMD Zen 5 Dual-CCD X3D `AmdAppCompatSvc` Health Check
- **Gap in v2.0:** `ADV-18` checks `amd3dvcacheSvc`, but AMD's 2025 Chipset Driver (`7.01.08.129+`) for **Ryzen 9 9950X3D / 9900X3D / 9955HX3D** added a second mandatory service: **`AmdAppCompatSvc`** (*AMD Application Compatibility Database Service*), which maintains per-game CCD0 V-Cache routing profiles alongside Game Bar.
- **Detection Mechanism (Zero Writes):** On Dual-CCD Zen 5 X3D (`9900X3D` / `9950X3D` / `9955HX3D`), check `Get-Service AmdAppCompatSvc` exists and is not `Disabled`; if missing or `Disabled`, warn user to install/reinstall AMD Chipset Driver `>= 7.01.08.129` and verify BIOS `CPPC Dynamic Preferred Cores = Driver`.
- **Revert Path:** N/A (read-only).

### 1.6 `NEW READ-ONLY ADVISORY` — `ADV-20`: Intel Arrow Lake (`Core Ultra 200S/H`) PPM Provisioning, IPF/DTT & Microcode Health Check
- **Gap in v2.0:** Arrow Lake-S/H gaming performance on Win11 24H2/25H2 depends heavily on:
  1. **Intel PPM Provisioning Package Driver** (PnP device `Intel(R) PPM Provisioning File Driver` having `ConfigManagerErrorCode == 0`, not a yellow bang).
  2. **Intel Innovation Platform Framework (IPF) / Dynamic Tuning Technology (DTT)** (`Intel(R) Innovation Platform Framework` `>= 2.2.10203.4`) for Intel Application Optimization (APO).
  3. **Post-launch BIOS/Microcode (`>= 0x114`)** (available read-only from `HKLM\HARDWARE\DESCRIPTION\System\CentralProcessor\0\Update Revision` REG_BINARY — no P/Invoke, zero AMSI risk).
- **Detection Mechanism (Zero Writes):** When CPU name matches `Core(TM) Ultra [579] 2\d\d` (Arrow Lake 200S/H), check PnP status of `PPM Provisioning` and `Innovation Platform Framework` via `Win32_PnPEntity`, and read `Update Revision` from registry. Warn if PPM/IPF has a PnP error or is missing, or if microcode is `< 0x114` on Arrow Lake-S.
- **Revert Path:** N/A (read-only).

---

## Section 2: Hidden `SUB_PROCESSOR` & `SUB_INTSTEER` Powercfg GUIDs Audit

Every hidden GUID commonly pushed in Overclock.net / Calypto / Melody power plans was audited against Windows 11 24H2/25H2 kernel behavior and modern silicon boost mechanics:

| Alias | Exact GUID | Classification | Technical Verdict & Evidence |
| :--- | :--- | :--- | :--- |
| `IDLEDEMOTE` | `4b92d758-5a24-4851-a470-815d78aee119` | `CONFIRMED MYTH / UNSAFE (TIER 3)` | Raising to `100` (paired with `IDLEPROMOTE = 100`) effectively disables C-states (identical to `IDLEDISABLE = 1`), destroying Intel Turbo Boost Max 3.0 and AMD PB2 single-core thermal/power headroom. Under active game load, active cores do not enter deep C-states anyway; mild tweaks are placebo. |
| `IDLEPROMOTE` | `7b224883-b3cc-4d79-819f-8374152cbe7c` | `CONFIRMED MYTH / UNSAFE (TIER 3)` | Same as `IDLEDEMOTE`: blocking deep C-states on idle cores hurts peak boost clocks on active game cores and increases idle wattage/temps. |
| `CPINCREASETIME` | `2ddd5a84-5a71-437e-912a-db0b8c788732` | `CONFIRMED MYTH / UNSAFE (TIER 3)` | Already `1` (minimum check interval) on inbox plans; no-op when `HW-14` sets `CPMINCORES = 100`, and interfering with it on Dual-CCD X3D risks breaking `amd3dvcacheSvc` CCD1 parking. |
| `CPDECREASETIME` | `dfd10d17-d5eb-45dd-877a-9a34ddd15c82` | `CONFIRMED MYTH / UNSAFE (TIER 3)` | No-op when `HW-14` unparks single-CCD desktops; on Dual-CCD X3D, delaying core parking slows CCD1 parking after game launch; on laptops, hurts battery/thermals with zero measured 1% low gain. |
| `CPDISTRIB` | `4bdaf4e9-d103-46d7-a5f0-6280121616ef` | `CONFIRMED MYTH / UNSAFE (TIER 3)` | No-op on unparked desktops; on Hybrid/X3D, altering parking utility distribution fights Thread Director / `amd3dvcacheSvc` without reproducible 1% low gains. |
| `PERFAUTONOMOUSWINDOW` | `cfeda3d0-7697-4566-a922-a9086cd49dfa` | `CONFIRMED MYTH / UNSAFE (TIER 3)` | Default is already `0` (hardware-autonomous HWP/CPPC v2 control). Setting `0` is a no-op; forcing a manual nonzero microsecond window overrides Intel/AMD silicon's sub-ms telemetry loop and can cause clock oscillation. |
| `HETEROPOLICY` | `7f2f5cfa-f10c-4823-b5e1-e93ae85f46b5` | `CONFIRMED MYTH / UNSAFE (TIER 3)` | Overriding Win11's Thread Director / HFI-driven policy breaks Intel's hardware workload classification (especially on Arrow Lake where Skymont E-cores have high IPC and absorb background load cleanly). |
| `SCHEDPOLICY` | `93b8b6dc-0698-4d1c-9ee4-0644e900c85d` | `CONFIRMED MYTH / UNSAFE (TIER 3)` | Default `5` (Automatic) lets Thread Director route heavy threads to P-cores and background threads to E-cores. Forcing `1`/`2` (Performant only/Prefer performant) crowds background tasks onto P-cores, causing contention on 6–8 P-core chips. |
| `SHORTSCHEDPOLICY` | `bae08b81-2d5e-4688-ad6a-13243356654b` | `CONFIRMED MYTH / UNSAFE (TIER 3)` | Forcing short bursty background threads onto P-cores increases P-core L1/L2 cache thrashing and context-switch jitter during gaming. |
| `INTSTEERMODE` | `2bfc24f9-5ea2-4801-8213-3dbae01aa39d` | `CONFIRMED MYTH / UNSAFE (TIER 3)` *(Repair `5/6 -> 0` already in `V2-CPU-05`)* | Setting `3` (Any unparked processor) is a no-op on unparked CPUs and degrades topology-aware routing on Hybrid/X3D compared to `0` (Default). Keeping `V2-CPU-05` repair-only (`5/6 -> 0`) is exact. |
| `INTSTEERTIME` / `INTSTEERLOAD` | `d6ba4903-386f-4c2c-8adb-5c21b3328d25` / `73cde64d-d720-4bb2-a860-c755afe77ef2` | `CONFIRMED MYTH / UNSAFE (TIER 3)` | Only govern core-unpark triggers for interrupt steering; zero measurable DPC/ISR or 1% low improvement on Win11 24H2/25H2. |

---

## Section 3: Deep OCN / Calypto Kernel Registry Keys Audit

| Key / Target | Exact Registry Path | Classification | Technical Verdict & Evidence |
| :--- | :--- | :--- | :--- |
| `Win32PrioritySeparation` (`0x2A` / `0x28` vs `0x26`) | `HKLM\SYSTEM\CurrentControlSet\Control\PriorityControl\Win32PrioritySeparation` | `MISSING TIER 2B (OPT-IN)` *(Optional `0x28` variant of existing `OPT-05`)* | `0x26` is already Win11's default ("Programs") and remains Tier 3. `0x2A` (Short Fixed, High Foreground Boost) is already `OPT-05`. OCN/Blur Busters 24H2/25H2 tests show no universal winner across architectures, though `0x28` (Short Fixed, **No** Foreground Boost) is preferred by some competitive/audio users to avoid foreground starvation of input/audio threads. Expose `0x28` only as an optional sub-choice inside `OPT-05` (never Tier 1/2A). Revert: restore prior `REG_DWORD` (default `0x02`/`0x26`). |
| `MMCSS` `NoLazyMode` & `LazyModeTimeout` | `HKLM\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile\{NoLazyMode, LazyModeTimeout}` | `CONFIRMED MYTH / UNSAFE (TIER 3)` | Both strings exist in `mmcss.sys`, but OCN / `djdallmann` empirical testing confirms disabling MMCSS lazy mode only increases background scheduler polling overhead with zero measurable FPS, 1% low, or input latency improvement. |
| `csrss.exe` High Priority | `HKLM\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Image File Execution Options\csrss.exe\PerfOptions\CpuPriorityClass` | `CONFIRMED MYTH / UNSAFE (TIER 3)` | `csrss.exe` is a Protected Process Light (PPL) critical OS subsystem whose Raw Input Thread (RIT) already runs at elevated real-time priority (`13`–`15`). Raising its base priority class risks starving game/audio threads and causing DWM/input instability. |
| `DistributeTimers` | `HKLM\SYSTEM\CurrentControlSet\Control\Session Manager\kernel\DistributeTimers` | `CONFIRMED MYTH / UNSAFE (TIER 3)` | Modern Win11 already distributes timers topology-aware; forcing `= 1` on Hybrid or Dual-CCD X3D scatters timer expirations across E-cores or the secondary CCD, increasing cross-tile/cross-CCD wake latency. |
| `SerializeTimerExpiration` | `HKLM\SYSTEM\CurrentControlSet\Control\Session Manager\kernel\SerializeTimerExpiration` | `CONFIRMED MYTH / UNSAFE (TIER 3)` | Undocumented server-oriented kernel flag; zero verified desktop latency benefit on Win11 24H2/25H2. |
| `ThreadDpcEnable = 0` | `HKLM\SYSTEM\CurrentControlSet\Control\Session Manager\kernel\ThreadDpcEnable` | `CONFIRMED MYTH / UNSAFE (TIER 3)` | Disables threaded DPCs, forcing all DPCs to execute at `DISPATCH_LEVEL` where they preempt every normal thread (including game render & real-time audio threads). Actively worsens audio dropouts and stutter under heavy GPU/NIC drivers. |
| `DpcWatchdogProfileOffset` | `HKLM\SYSTEM\CurrentControlSet\Control\Session Manager\kernel\DpcWatchdogProfileOffset` | `CONFIRMED MYTH / UNSAFE (TIER 3)` | Pure diagnostic threshold for BugCheck `0x133` (`DPC_WATCHDOG_VIOLATION`). Zero performance effect; blindly altering it removes a kernel hang safety net. |
| `CoalescingTimerInterval = 0` | `HKLM\SYSTEM\CurrentControlSet\Control\Power\CoalescingTimerInterval` | `CONFIRMED MYTH / UNSAFE (TIER 3)` | Active DirectX games and MMCSS already bypass power-saving timer coalescing; placebo on desktops and S0ix battery-drain / sleep-wake hazard on laptops. |

---

## Section 4: Windows 11 25H2 (Build 26200) & 26H1 (Build 28000 "Bromine") Regressions & Compatibility

### 4.1 `MISSING TIER 2B (OPT-IN)` — Extend `OPT-04` (`GlobalTimerResolutionRequests = 1`) Guard to Win11 25H2 (`26200`)
- **Finding:** Windows 11 **25H2 (Build 26200)** is an enablement package on the same **Germanium** kernel as 24H2 (`26100`). Per-process timer resolution scoping (`NtSetTimerResolution` / `timeBeginPeriod` isolation) remains active in 25H2, so `HKLM\SYSTEM\CurrentControlSet\Control\Session Manager\kernel\GlobalTimerResolutionRequests = 1` continues to function identically.
- **Action:** Update `OPT-04` guard/docs from `Win11 23H2/24H2` to `Win11 22H2–25H2 (Build 22621..26299)` desktop opt-in. Revert: restore prior `REG_DWORD` / delete value.

### 4.2 `NEW READ-ONLY ADVISORY` — `ADV-21`: Windows 11 26H1 (`Build >= 28000`, Bromine) Platform Branch Guard & Xbox FSE Note
- **Finding:** Windows 11 **26H1 (Build 28000, codename Bromine)** is a separate OEM/SoC-gated kernel branch (primarily targeting next-gen ARM64 silicon like Snapdragon X2, not a general x64 upgrade — mainstream x64 stays on 25H2/26H2 Germanium). Enthusiasts cross-installing Build 28000 on x64 run a divergent HAL/scheduler.
- **Detection Mechanism (Zero Writes):** If `OSBuild >= 28000`, emit a Receipt notice (`ADV-21`) noting the Bromine platform branch and automatically gating experimental kernel opt-ins (`OPT-04`, `OPT-05`) unless explicitly confirmed.
- **Xbox Full Screen Experience (FSE) Note:** Windows 11 25H2/26H1 Insider/handheld builds introduced native Xbox FSE (deferring Explorer shell to free ~2 GB RAM). No registry hack should be added to `trim` — Microsoft exposes this natively in Settings on supported builds, and forcing it via hidden feature flags breaks desktop workflows.

### 4.3 No New Unhandled 25H2 Kernel DPC Regressions Requiring Automatic Registry Overrides
- **Audit Finding:** Reported 25H2 DPC/ISR spikes in 2025–2026 (`dxgkrnl.sys`, `ndis.sys`, `nvlddmkm.sys`, `wdf01000.sys`, Intel RST storage controllers) trace to GPU/NIC/storage drivers and power-saving states — all already addressed by `trim` v2.0 (`GPU-06`, `NET-01`–`04`, `HW-01`–`12`, `ADV-07`, `ADV-16`) without needing unsafe `bcdedit` or `Session Manager\kernel` hacks.

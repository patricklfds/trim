# trim v2.0 Adversarial Red-Team Audit — Adaptive Architecture, AMSI/Defender Risk & Runtime Reliability

**Audit Slice:** `v2-audit-04` (Adaptive Architecture, P/Invoke/COM Surface, AMSI/Defender Heuristics, Runtime Failure Modes, Scope Discipline)  
**Target Specs Audited:**
- `research/v2-00-FRONTIER-CANDIDATES.md`
- `research/v2-06-intelligent-adaptive-architecture.md`
- Baseline Reference: `src/01-Native.ps1` (v1.x `WinOptNative`, `dist/trim.cmd` = **175,285 bytes / 171 KiB**)

**Verdict:** **`ISSUES` — DO NOT SHIP AS PROPOSED.**  
The v2.0 candidate spec introduces **four high-risk P/Invoke surfaces** (`DeviceIoControl`, `nvapi_QueryInterface` + `Marshal.GetDelegateForFunctionPointer`, `advapi32::OpenTrace`/`ProcessTrace`, and `ntdll::NtQueryTimerResolution`) and proposes consolidating them into a single always-compiled `[TrimNative]` `Add-Type` block. Under 2024–2026 Windows Defender / AMSI ML heuristics, this single architectural decision converts an AMSI-spotless v1 tool into a **high-probability `Trojan:PowerShell/*` / `Trojan:MSIL/*` false-positive magnet**, while also introducing concrete runtime bugs in `--bench`, `--check`/`--repair`, `--net-bench`, and `--diagnose-dpc`.

---

## 1. AMSI / Windows Defender Heuristic False-Positive Audit (2024–2026)

### 1.1 Baseline Comparison: Why v1.x Is AMSI-Spotless
Inspecting `src/01-Native.ps1` shows v1's `WinOptNative` (`Add-Type`) uses **only** benign, high-level Win32 APIs:
- `powrprof.dll`: `CallNtPowerInformation`, `PowerGetActiveScheme`, `PowerReadAC/DCValueIndex`, `PowerGetEffectiveOverlayScheme`, `PowerSetActiveOverlayScheme`
- `kernel32.dll`: `LocalFree`, `GetSystemPowerStatus`, `GetLogicalProcessorInformationEx`, `GetStdHandle`, `GetConsoleMode`, `SetConsoleMode`
- `user32.dll`: `EnumDisplaySettings`, `SystemParametersInfo`

There is **zero** `ntdll.dll`, **zero** `DeviceIoControl`/`CreateFile`, **zero** `Marshal.GetDelegateForFunctionPointer`, **zero** ETW/callback marshaling, and **zero** raw-struct kernel thunks.

### 1.2 Why Consolidating Everything into `[TrimNative]` Is an AMSI Anti-Pattern
`v2-06` Section 0 proposes merging all new P/Invoke and COM calls into one `[TrimNative]` `Add-Type` block to save ~220 ms of `csc.exe` compile time. **This is a critical security-engineering mistake for a single-file `.cmd` polyglot:**
1. **Static File Scan (`MpEngine`):** Because `trim.cmd` is an uncompiled plaintext polyglot on disk, Defender statically scans the entire file before PowerShell launches. High-risk P/Invoke clusters in plaintext trigger static `Trojan:PowerShell/*` signatures even if the code path is lazy-loaded.
2. **AMSI Content & AST Scan (`AmsiScanBuffer`):** PowerShell passes the entire `Add-Type` C# source string to AMSI. Concentrating `ntdll.dll` + `DeviceIoControl` + `GetDelegateForFunctionPointer` + `OpenTrace` into one buffer multiplies Defender's heuristic/ML feature score.
3. **Temp Assembly Scan (`csc.exe`):** `Add-Type` compiles C# to `%TEMP%\<random>.dll`, which Defender's real-time minifilter (`WdFilter`) scans as an unsigned `.NET` assembly containing raw native imports.

### 1.3 Per-API Risk Matrix (Every Proposed v2.0 P/Invoke / COM / Binary Call)

| Proposed API / Interface | DLL / Binary | AMSI / Defender Risk (2024–2026) | Malware Heuristic Overlap & Technical Rationale | Audit Disposition |
| :--- | :--- | :--- | :--- | :--- |
| `PowerWriteACValueIndex`, `PowerWriteDCValueIndex`, `PowerSetActiveScheme` | `powrprof.dll` | **BENIGN (Low)** | Direct extension of existing v1 `powrprof.dll` imports. Zero offensive overlap. | **KEEP** in `WinOptNative` |
| `QueryDisplayConfig`, `GetDisplayConfigBufferSizes` | `user32.dll` | **BENIGN (Low)** | Standard display topology API; pairs cleanly with existing `user32.dll::EnumDisplaySettings`. | **KEEP** in `WinOptNative` |
| `ISearchManager`, `ISearchCatalogManager`, `ISearchCrawlScopeManager` | COM (`CLSID_CSearchManager`) | **BENIGN (Low)** | Pure `[ComImport]` `IUnknown` interfaces; zero raw memory or kernel IOCTL overlap. *(Note: must fix `SetExtensionClusion` typo and release COM objects via `Marshal.FinalReleaseComObject` to avoid RPC handle leaks or AV crashes.)* | **KEEP** (verify vtable slots on Win10 + Win11 24H2/25H2) |
| `WlanOpenHandle`, `WlanEnumInterfaces`, `WlanSetInterface`, `WlanCloseHandle` | `wlanapi.dll` | **LOW–MODERATE** | `WlanSetInterface` itself is benign. However, `wlanapi.dll` P/Invoke in PowerShell overlaps with Wi-Fi credential dumpers (`WlanGetProfile`), making it an unnecessary static feature if `--wifi-session` is rarely used. | **ISOLATE or DEFER (v2.1)** — never put in always-loaded `WinOptNative` |
| `nvmlInit_v2`, `nvmlDeviceGetCurrentClocksThrottleReasons`, etc. | `nvml.dll` | **LOW–MODERATE** | Standard C exports (no `GetDelegateForFunctionPointer`), **but** `nvml.dll` path varies across driver installs (`System32` vs `Program Files\NVIDIA Corporation\NVSMI\`). Meanwhile, `nvidia-smi.exe --query-gpu=... --format=csv,noheader` is already installed on every NVIDIA PC, is 100% locale-independent, and adds **0 bytes of P/Invoke**. | **REPLACE** with `nvidia-smi.exe` CSV |
| `D3DKMTQueryAdapterInfo` | `gdi32.dll` | **MODERATE** | Undocumented/semi-documented WDDM kernel thunk. Struct layouts shift across WDDM 2.7 / 3.0 / 3.2 (24H2/25H2), risking access violations that crash `powershell.exe` and trigger WER/EDR anomaly alerts. | **CUT** from v2.0 |
| `NtQueryTimerResolution` | `ntdll.dll` | **MODERATE (High Multiplier)** | Read-only and harmless in isolation, **but** `[DllImport("ntdll.dll")]` inside an inline PowerShell `Add-Type` block is a high-weight feature in Defender ML models (overwhelmingly associated with `EtwEventWrite` patching, AMSI unhooking, and direct syscalls). Terrible risk/reward for one cosmetic receipt line. | **CUT** from v2.0 Core |
| `CreateFile` + `DeviceIoControl` (`FSCTL_MANAGE_BYPASS_IO`) | `kernel32.dll` | **HIGH** | Textbook **BYOVD (Bring Your Own Vulnerable Driver)** and raw-volume manipulation signature in Defender/MDE/CrowdStrike (2024–2026). Opening `C:\Windows\System32\ntoskrnl.exe` with `GENERIC_READ` + `FILE_FLAG_NO_BUFFERING` + `DeviceIoControl` from `powershell.exe` is an active behavioral EDR red flag. | **CUT** from v2.0 |
| `nvapi_QueryInterface` + `Marshal.GetDelegateForFunctionPointer` | `nvapi64.dll` | **HIGH** | `Add-Type` + `DllImport` + 10x `Marshal.GetDelegateForFunctionPointer` + `Marshal.AllocHGlobal` + hex function-ID table (`0x0150E828`, `0x0064B541`, etc.) directly mirrors **DInvoke / API-hashing shellcode loaders**. Even if clean on day 1, any Defender cloud ML update can suddenly flag `trim.cmd` as `Trojan:PowerShell/Agent*` or `Trojan:MSIL/DInvoke`. Also carries a 12,320-byte `NVDRS_SETTING_V1` ABI fragility risk. | **CUT / DEFER** from `trim.cmd` (optional signed standalone helper in v2.1 if ever needed) |
| `OpenTrace` / `ProcessTrace` / `CloseTrace` + `wpr.exe` | `advapi32.dll` + `wpr.exe` | **HIGH** | Inline C# marshaling unmanaged native callback delegates (`PEVENT_RECORD_CALLBACK`) + raw pointer arithmetic (`Marshal.ReadInt64`) + spawning `wpr.exe` (monitored ETW LOLBin) is both a major Defender/EDR heuristic trigger and a 350+ LOC maintenance hazard. | **CUT** from `trim.cmd` |

---

## 2. Runtime Reliability & Failure-Mode Audit

### 2.1 `--bench` (1.5s Budget) — 5 Concrete Failure Modes Found
1. **Spec-vs-Code Bug on Offline / Blocked ICMP (6.4s–12.8s Stall):**
   - Table 1.3 claims *"abort target after 2 consecutive timeouts!"*, **but `Measure-TrimPingStats` (`v2-06` L160–175) does NOT implement it.** It runs 8 sequential `Ping.Send($Target, 400)` calls per target (`8 × 400 ms × 2 = 6.4 s` per phase, or **12.8 s** across Pre + Post!).
   - **Fix:** Check `[System.Net.NetworkInformation.NetworkInterface]::GetIsNetworkAvailable()` first; implement a strict `consecutiveTimeouts -ge 2` break; use `SendPingAsync` + `Task.WhenAll` if pinging 2 targets; and **never ping `1.1.1.1` during default 1-click run** (local gateway only; `1.1.1.1` only in explicit `--bench` unless `--offline`).
2. **False "Slower Boot" Regression from Fast Startup vs Cold Boot (`Event ID 100`):**
   - `Get-TrimBootHistory` (`v2-06` L95–124) reads `BootTime` without checking `IsFastBoot` in the Event 100 XML. When `trim` disables Fast Startup (`HiberbootEnabled = 0`), a pre-trim Fast Startup resume (~8s) compared against a post-trim cold boot (~16s) displays a **fake "+8s slower boot" regression** in the user's receipt!
   - Furthermore, on Enterprise/LTSC/hardened systems, `Microsoft-Windows-Diagnostics-Performance/Operational` may be disabled, cleared, or return `UnauthorizedAccessException` when `--bench` or `--dry-run` is run non-elevated.
   - **Fix:** Parse `IsFastBoot` from Event 100 XML, tag each sample `(Fast)` vs `(Cold)`, never compute a delta across mismatched boot types, and catch `UnauthorizedAccessException` -> `Available = $false; Reason = 'RequiresAdmin'`.
3. **Non-Elevated `CreateFile` Failure & `ntoskrnl.exe` Access Hazard:**
   - Opening raw volume `\\.\C:` non-elevated in `--dry-run` / `--bench` fails immediately with `ERROR_ACCESS_DENIED (5)`.
   - Opening `C:\Windows\System32\ntoskrnl.exe` with `GENERIC_READ (0x80000000)` + `FILE_FLAG_NO_BUFFERING` + `DeviceIoControl` can fail under strict AV/EDR minifilters and triggers behavioral alerts. Cutting `DeviceIoControl` eliminates this entire failure class.
4. **`Win32_PnPSignedDriver` Latency Trap:**
   - `v2-06` L259 claims `MSFT_PhysicalDisk` + `Win32_PnPSignedDriver` takes `~35 ms`. In reality, `Win32_PnPSignedDriver` enumerates every PnP device on the system and routinely takes **800 ms – 3,000 ms** on desktop PCs, blowing the entire 1.5s budget alone.
   - **Fix:** Use `MSFT_PhysicalDisk` (`BusType -eq 17`) + direct registry read of `HKLM:\SYSTEM\CurrentControlSet\Services\stornvme` / `nvme` (takes `<20 ms`).
5. **Pre+Post Overhead & PPL Exception Churn:**
   - Running `Invoke-TrimBench` twice (`Pre` + `Post`) adds `2.5–4.0 s` to every 1-click run, and throwing 20–40 `Win32Exception`s on Protected Process Light (PPL) processes inside `foreach ($p in GetProcesses())` burns 200–500 ms in PowerShell 5.1.
   - **Fix:** Use `Get-CimInstance Win32_PerfRawData_PerfOS_System` / `Win32_OperatingSystem` or `.NET` `Process` with `HandleCount` only (avoiding `p.Threads.Count` on System/Idle/PPL PIDs `0, 4`), keeping auto-receipt telemetry `<600 ms`.

### 2.2 `--check` / `--repair` — 4 Drift False-Positive & State Bugs Found
1. **Overwriting User-Intentional Reverts (No Build-Delta Distinction):**
   - If a user manually re-enables Widgets (`TaskbarDa = 1`) or Photos background access after running `trim`, `--check` flags it as `DRIFT_DETECTED` and `--repair` silently clobbers their choice.
   - **Fix:**
     - Separate **OS-Update Drift** (`CurrentBuild -ne OSBuildAtApply`) from **Same-Build Drift** (`CurrentBuild -eq OSBuildAtApply`, explicitly labeled *"OS build unchanged — may be a manual user or OEM change"*).
     - Add `IgnoredTweaks: []` to `manifest.json` + `--ignore <Id>` flag so users can permanently silence intentional overrides.
     - Support `--repair --only <Id>` and `--repair --exclude <Id>`.
2. **Missing `--revert` Cleanup of `manifest.json`:**
   - `v2-06` never updates or removes `manifest.json` when `--revert` runs. Running `--check` after a clean `--revert` will falsely report 100% drift!
   - **Fix:** `--revert` MUST delete `manifest.json` (or mark `"State": "Reverted"` so `--check` reports `NO_ACTIVE_TRIM`).
3. **Type-Coercion & Deprecated-Key Infinite Drift Bug (`v2-06` L357):**
   - `if ("$actual" -ne "$($s.Expected)")` breaks on `REG_BINARY` (`byte[]` vs JSON array), `QWORD`, and deprecated keys: if Windows Update removes an obsolete feature/key, `$actual` is `$null` -> `"$actual" -ne "0"` -> `--repair` loops forever recreating a dead key.
   - **Fix:** Store `ValueType` (`DWord`, `String`, `Binary`) and compare typed values; if a policy/feature parent key was removed by an OS build jump, classify as `OS_SCHEMA_CHANGED` rather than `DRIFT_DETECTED`.
4. **Cross-User OTS UAC SID Mismatch:**
   - `v2-06` correctly checks whether `HKU\<m.InteractiveSID>` is loaded, but if a different interactive admin runs `--check`, it should warn `DIFFERENT_USER_SID` rather than silently skipping `HKCU*` checks.

### 2.3 `--net-bench` — Privacy, Consent & Reliability Violations
1. **Strict Privacy & Consent Rule (Non-Negotiable):**
   - **Default 1-click `trim.cmd` MUST NEVER make unsolicited external HTTP downloads or third-party internet probes.**
   - Even ICMP to `1.1.1.1` should be excluded from the default 1-click run (ping local gateway only; `1.1.1.1` only under explicit `--bench` unless `--offline`).
   - Any Cloudflare Waveform bufferbloat test MUST be **strictly behind explicit `--net-bench`** with an upfront consent prompt warning of ~10–25 MB data transfer (critical for metered/hotspot/Starlink users).
2. **External Endpoint Fragility:**
   - `speed.cloudflare.com/__down` / `__up` is an undocumented third-party endpoint subject to rate-limiting, Cloudflare Bot Management / Turnstile 403s, corporate TLS inspection failures, and PowerShell 5.1's legacy default TLS 1.0 (`ServicePointManager.SecurityProtocol` must be forced to TLS 1.2). High support burden for zero optimization value.

### 2.4 `--diagnose-dpc` — Operational Hazards & Complexity Bloat
1. **ETW / WPR Session Collisions (`0xc5583001`):**
   - Default `wpr -start` collides with any active `WprApp` session (Feedback Hub, Game Bar, VS Profiler, crashed prior run) with `0xc5583001` (`E_WPRC_RUNTIME_STATE_PROFILES_RUNNING`). Even with `-instancename TrimDpcDiag`, Windows 10/11 kernel logger limits cause collisions whenever LatencyMon, Process Monitor, or Xperf is active.
2. **`Ctrl+C` Hang & Orphaned `.etl` Disk Bloat (100 MB – 1.5 GB):**
   - `advapi32.dll::ProcessTrace` is a blocking unmanaged C call. Pressing `Ctrl+C` in PowerShell 5.1 **cannot interrupt a blocking P/Invoke call** until `CloseTrace` is called from another thread. Users who hit `Ctrl+C` or close the console window leave a live kernel ETW session burning CPU/RAM in the background and a 100 MB–1.5 GB `.etl` file orphaned in `%TEMP%` (and PowerShell `finally` blocks do NOT execute on console close or unmanaged hang).
3. **Code Bloat:**
   - Correct `.wprp` generation + `OpenTrace`/`ProcessTrace` + classic kernel `ImageLoad`/`DPC`/`ISR` timestamp pairing across 64-bit pointer widths adds **350–450 LOC (~20–25 KB)** of fragile unsafe C# to `trim.cmd`.

### 2.5 Laptop Dual AC/DC Conflict Resolution (`v2-01` vs `v2-06`)
- `v2-01` tunes AC-only (`PERFEPP = 10`, DC untouched); `v2-06` tunes **both** AC (`PERFEPP = 0`) and DC (`PERFEPP = 70`, `PERFBOOSTMODE = 4`, `ASPM = 2`, `Wi-Fi PM = 2`) automatically.
- **Audit Resolution:** Automatically mutating DC battery settings on laptops risks fighting OEM-calibrated battery profiles (Surface, ThinkPad, ROG, XPS) and introducing UI sluggishness on low-TDP ultrabooks.
  - **Core Default (Auto on Laptops):** Tune **AC only** (`PERFEPP = 10` or `0`, `PERFBOOSTMODE = 2`, Wi-Fi PM `0`, NVMe idle `5000 ms`) while **strictly enforcing S0ix Modern Standby guards** (`ASPM = 1` on S0ix AC, `USB Selective Suspend` untouched = `1`, never force High Performance plan). Leave DC untouched by default.
  - **Opt-In Flag (`--laptop-dc`):** Apply `v2-06`'s DC battery-life profile (`PERFEPP = 70`, `PERFBOOSTMODE = 4`, `ASPM = 2`, `Wi-Fi PM = 2`) only when the user explicitly opts in.

---

## 3. Recommended v2.0 Scope & Simplicity Cut (Target: ~200 KB, AMSI-Spotless)

Current v1 `dist/trim.cmd` is **175 KB**. Keeping v2.0 lean (~200–215 KB) and 100% AMSI-clean requires cutting all high-risk P/Invoke surfaces while keeping every high-value, zero-risk systems discovery.

| Bucket | Exact Capabilities Included | New P/Invoke / COM Surface | Est. Size Delta |
| :--- | :--- | :--- | :--- |
| **v2.0 Core (Default 1-Click Run)** | • Win11 Power Mode Overlay gap closure (`V2-CPU-01..04`, AC-only; S0ix `ASPM=1` guard on laptops)<br>• Repair-only fixes (`V2-CPU-05`, `GPU-10`, `STR-05`, `MEM-02/04`, `NET-07`)<br>• Game-library auto-discovery + Windows Search exclusions (`STR-06`)<br>• Safe NIC/UDP/Wi-Fi (`NET-05` Wi-Fi, `NET-06`, `NET-08` desktop Intel)<br>• Deep background silence (`TSK-02/03`, `RAM-01..05`, `SVC-03/04/05`, `MNT-02`)<br>• Lightweight Before/After receipt delta (Procs/RAM, Event 100 with Cold/Fast tag, **local gateway-only** RTT/jitter, tasks, AppX)<br>• Read-only diagnostics: iGPU monitor plug-in (`QueryDisplayConfig`), NVIDIA throttle via `nvidia-smi.exe` CSV, Shader Cache folder size check, NVMe `BusType=17`, X3D/Hybrid audit, 3rd-party bloat audit | • `powrprof.dll` (+3 exports: `PowerWriteAC/DCValueIndex`, `PowerSetActiveScheme`)<br>• `user32.dll` (+2 exports: `QueryDisplayConfig`, `GetDisplayConfigBufferSizes`)<br>• `ISearchCrawlScopeManager` (`[ComImport]`)<br>**ZERO `ntdll`, ZERO `DeviceIoControl`, ZERO `GetDelegateForFunctionPointer`** | **+22 to +28 KB**<br>(Total `trim.cmd`: **~200 KB**) |
| **v2.0 Explicit CLI Flags (Opt-In Only)** | • `--check` & `--repair` (with OS-build correlation, `IgnoredTweaks`, `--revert` manifest cleanup, typed comparison)<br>• `--bench` (standalone read-only telemetry + baseline diff + optional `1.1.1.1` ping with 2-timeout fast-abort & `--offline` flag)<br>• `--laptop-dc` (DC battery-life profile)<br>• `--game-gpu` (`OPT-27` Optimus dual-sided `UserGpuPreferences` routing)<br>• `--irq-affinity` (`V2-IRQ-01`, uses existing v1 `GetLogicalProcessorInformationEx`)<br>• `--ecoqos-exempt` (`V2-QOS-01`, stock `powercfg /powerthrottling`)<br>• `--rss-tune` (`NET-09`, stock `Set-NetAdapterRss`)<br>• `--pagefile-ssd` (`MEM-03`), `--overlay-fix` (`OPT-28`), `--amd-cache` (`OPT-26`) | **ZERO new P/Invoke** (100% pure PowerShell, Registry, CIM, stock Windows CLIs, or existing v1 `WinOptNative`) | **+10 to +14 KB**<br>(Total `trim.cmd`: **~212 KB**) |
| **CUT / Deferred to v2.1+ (Do NOT Ship in `trim.cmd` v2.0)** | • **`--diagnose-dpc`** (`wpr.exe` + inline `OpenTrace`/`ProcessTrace`) — High AMSI/EDR risk, `0xc5583001` conflicts, `Ctrl+C` hang / 1 GB orphaned `.etl`, 350+ LOC bloat. Replace with 1-line LatencyMon/WPA advisory.<br>• **Inline `nvapi64.dll::nvapi_QueryInterface` DRS** (`GPU-08`, `GPU-09`, `OPT-25`) — High Defender ML risk (`GetDelegateForFunctionPointer` + hex ID table + 12 KB struct ABI). Keep read-only `DXCache` size advisory; revisit only as an optional signed companion `.exe` in v2.1.<br>• **`DeviceIoControl` (`FSCTL_MANAGE_BYPASS_IO`)**, **`ntdll::NtQueryTimerResolution`**, **`D3DKMTQueryAdapterInfo`** — Eliminates BYOVD (`DeviceIoControl`) and evasion (`ntdll`) heuristics completely.<br>• **`--net-bench`** (Cloudflare HTTP bufferbloat) — Undocumented external endpoint fragility, TLS/proxy/bot-gate failures, metered data risk.<br>• **`--wifi-session`** (`wlanapi.dll::WlanSetInterface`) — Defer to v2.1 (or isolate in a separate lazy-loaded module only after AMSI/Defender testing). | **Eliminates 100% of Moderate/High AMSI risk** | **Saves ~45–60 KB** & keeps Defender detection rate at **0%** |

---

## 4. Mandatory Pre-Implementation Gates for Phase 2
Before merging any v2.0 code:
1. **AMSI / Defender Smoke Test:** Run `MpCmdRun.exe -Scan -ScanType 3 -File dist\trim.cmd` AND execute `trim.cmd --dry-run`, `trim.cmd --bench`, and `trim.cmd --check` under active Windows Defender with Cloud-Delivered Protection enabled — verify **zero** AMSI blocks and **zero** Event ID `1116`/`1117` Defender alerts.
2. **Offline & Non-Elevated Matrix:** Test `--bench` and `--dry-run` with network adapter disabled AND as a non-elevated user — verify wall time `<1.5 s` and zero unhandled exceptions.
3. **Drift & Revert Round-Trip:** Verify `apply -> --check (CLEAN) -> --revert -> --check (NO_ACTIVE_TRIM)` and `apply -> manual user edit -> --check (flags Same-Build warning) -> --ignore <Id> -> --check (CLEAN)`.
4. **COM Vtable & Cleanup Verification:** Test `ISearchCrawlScopeManager` on both Windows 10 (22H2) and Windows 11 (24H2/25H2) with `WSearch` running and stopped, confirming zero access violations and clean `FinalReleaseComObject`.

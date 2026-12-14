# `trim` v2.0 Adversarial Red-Team Safety Audit — Storage, Memory, Search COM & Network/UDP/Wi-Fi

**Audit Scope:** `STR-06`, `STR-05`, `MEM-02`, `MEM-04`, `MEM-03`, `NET-05`, `NET-06`, `NET-07`, `NET-08`, `FEAT-01`, `NET-09` (plus advisory cross-checks from [v2-00-FRONTIER-CANDIDATES.md](file:///c:/Users/patri/OneDrive/Documentos/Projects/optimize/research/v2-00-FRONTIER-CANDIDATES.md), [v2-03-memory-io-filesystem-frontier.md](file:///c:/Users/patri/OneDrive/Documentos/Projects/optimize/research/v2-03-memory-io-filesystem-frontier.md), and [v2-04-network-stack-latency-jitter-frontier.md](file:///c:/Users/patri/OneDrive/Documentos/Projects/optimize/research/v2-04-network-stack-latency-jitter-frontier.md)).  
**Target Matrix:** Windows 10 22H2 (Build 19045) & Windows 11 23H2 / 24H2 / 25H2 / 26H2 (Builds 22631–26300+), PowerShell 5.1, English & localized SKUs, bare-metal & VM, Desktop & Laptop, RDP/VPN sessions.  
**Standard:** 100% zero-breakage safety, reliability, and lossless reversibility.

---

## Executive Verdict Summary

| Candidate ID | Proposed Tier | Audit Verdict | Post-Fix Target Tier | Critical Findings / Demotions |
| :--- | :--- | :--- | :--- | :--- |
| **`STR-06`** | Tier 1 (Games) / Tier 2B (Dev) | **`NEEDS FIX/GUARD`** | Tier 1 (Games) / Tier 2B (Dev) | 6 critical traps: Battle.net `DefaultInstallPath` defaults to `C:\Program Files (x86)` (catastrophic exclusion!), Epic "common parent" climb, `.GamingRoot` malformed path, `fOverrideChildren=1` non-lossless revert, `WSearch` COM auto-start/disabled crash, STA/MTA cross-thread marshaling & `%20` URL encoding trap. |
| **`STR-05`** | Tier 1 Repair-Only | **`NEEDS FIX/GUARD`** | Tier 1 Repair-Only | `HKLM\...\Enum` is SYSTEM-only while `Device Parameters` grants Admin FullControl (live-verified), but `Disk` subkey is absent on healthy disks; must drop `RAID` bus, guard against USB4/Thunderbolt/eSATA removable NVMe/SATA, catch `UnauthorizedAccessException`, and flag `RebootRequired`. |
| **`MEM-02`** | Tier 1 Repair-Only | **`CERTIFIED TIER 1`** | Tier 1 Repair-Only | Zero-breakage default restoration (`ClearPageFileAtShutdown = 0`); keep Domain/MDM skip guard and flag `RebootRequired`. |
| **`MEM-04`** | Tier 1 Repair-Only | **`NEEDS FIX/GUARD`** | Tier 1 Repair-Only | `Get-MMAgent`/`Disable-MMAgent` throws CIM `NotSupported` / Error 1058 in VMs, LTSC, or when `SysMain` is disabled; add bare-metal + cmdlet + `try/catch` guards and `RebootRequired`. |
| **`MEM-03`** | Tier 2B Opt-In | **`NEEDS FIX/GUARD`** | Tier 2B Opt-In | Non-atomic `Remove-CimInstance` BEFORE `New-CimInstance` risks leaving **zero pagefile** on error; removing `C:\pagefile.sys` breaks BSOD crash dumps when `C:` is HDD; must create target first, verify BitLocker-unlocked NTFS fixed drive, and handle `C:` crash-dump requirement. |
| **`NET-05`** | Tier 2A (Wi-Fi) / Tier 2B (Global+Eth) | **`NEEDS FIX/GUARD`** | **Demote ALL to Tier 2B (Opt-In)** | Absent on Win10 22H2 / early Win11; `netsh int udp show global` breaks on localized non-English Windows; Win11 24H2 Error 50 on unsupported NICs; NDIS OID blip drops active RDP/VPN sessions. Demote Wi-Fi from Tier 2A to Tier 2B. |
| **`NET-06`** | Tier 2A Auto | **`NEEDS FIX/GUARD`** | **Demote to Tier 2B (Opt-In)** | Guaranteed 1–5s NIC link flap drops RDP/VPN/calls (unacceptable in unattended Tier 2A); PowerShell `RegistryValue` array-comparison bug; must clamp to `ValidRegistryValues` or `[Min,Max,Step]`, never touch `*TransmitBuffers`. |
| **`NET-07`** | Tier 1 Repair-Only | **`CERTIFIED TIER 1`** | Tier 1 Repair-Only | Safe repair-only (`EnablePMTUDiscovery = 1` ONLY when existing value == `0`); never touch `EnablePMTUBHDetect`; flag `RebootRequired`. |
| **`NET-08`** | Tier 2A (Desktop) / Tier 2B (Laptop) | **`NEEDS FIX/GUARD`** | **Demote ALL to Tier 2B (Opt-In)** | Undocumented Intel keys; `ScanDisableOnLowTraffic = 1` breaks mesh Wi-Fi/band-steering roaming even on desktops under idle keepalives; requires NIC restart/reboot; must match by `NetCfgInstanceId` + `VEN_8086`. |
| **`FEAT-01`** | Opt-In Live Mode | **`NEEDS FIX/GUARD`** | Opt-In Live Mode (`--wifi-session`) | **Win11 24H2+ Showstopper:** `wlanapi.dll` returns `ERROR_ACCESS_DENIED` (5) even when elevated if Location Services / Desktop App Location is off (which `trim` v1 `SVC-02` / privacy tweaks disable!). Must detect & explain cleanly without silently enabling Location; handle per-opcode Error 50. |
| **`NET-09`** | Tier 2B Opt-In | **`NEEDS FIX/GUARD`** | Tier 2B Opt-In | `-Profile NUMAStatic` quirks on single-NUMA consumer AMD X3D (use `ClosestStatic` when `NumaNodeCount == 1`); hardcoded `16..31` CCD1 assumption breaks when V-Cache CCD enumeration flips (detect by 96 MB vs 32 MB L3 size); guard `>64` LP processor groups, `NumberOfReceiveQueues` caps, and RDP/VPN link flaps. |

> **Spec Hygiene Catch (ID Collision):** Both `v2-03` and `v2-04` define `ADV-14` and `ADV-15` for completely different diagnostics. Renumber `v2-04`'s advisories to **`ADV-18`** (Live Path MTU Probe) and **`ADV-19`** (Bufferbloat Benchmark `--net-bench`).

---

## 1. Search COM & Game-Library Auto-Discovery Audit

### `STR-06` — `[ComImport]` `ISearchCrawlScopeManager` + Game-Library Auto-Discovery
- **Verdict:** **`NEEDS FIX/GUARD`** *(Post-fix: Tier 1 Auto for Games / Tier 2B Opt-In for Dev)*

#### Real-World Failure Modes Identified
1. **`WSearch` Stopped/Disabled COM Activation Trap (Live-Verified):**
   - Live inspection of `HKLM\SOFTWARE\Classes\CLSID\{7D096C5F-AC08-4F1F-BEB7-5C22C517CE39}` confirms `CSearchManager` has **no `InprocServer32`** — it is an out-of-process DCOM LocalServer (`AppID {9E175B9C-F52A-11D8-B9A5-505054503030}`, hosted by `SearchIndexer.exe`).
   - If `WSearch` is `Stopped` (Manual), calling `CoCreateInstance` **force-starts `SearchIndexer.exe`** against the user's configuration. If `WSearch` is `Disabled`, it throws `COMException` `0x80070422` (`ERROR_SERVICE_DISABLED`) or `0x80080005` (`CO_E_SERVER_EXEC_FAILURE`). If `SearchIndexer.exe` is mid-shutdown, `GetCatalog("SystemIndex")` throws `0x800706BA` (`RPC_S_SERVER_UNAVAILABLE`) or blocks.
2. **PowerShell 5.1 STA/MTA Apartment Threading Trap:**
   - PowerShell 5.1 console defaults to `STA` (live-verified), whereas background runspaces, `Start-Job`, `Task.Run`, and `powershell -MTA` run in `MTA`. Instantiating `CSearchManager` on one apartment (e.g., WPF GUI STA thread) and calling it from a worker thread throws `RPC_E_WRONG_THREAD (0x8001010E)` / `InvalidCastException`.
3. **Vtable Misalignment Process Crash:**
   - Inline C# `[ComImport]` with `[InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]` dispatches strictly by vtable slot index. Omitting a single preceding method from `SearchAPI.h` causes an uncatchable `AccessViolationException` that crashes PowerShell.
4. **URL Encoding, Spaces, Unicode & Lossless Revert Traps:**
   - `ISearchCrawlScopeManager` requires **fully URL-decoded** paths (`file:///C:\My Games\Steam\steamapps\common\`). Passing `System.Uri.AbsoluteUri` (`%20`-encoded) causes `E_INVALIDARG` or silent rule mismatch.
   - `RemoveScopeRule(pszRule)` requires an **exact character-for-character match** (including trailing `\` and slash orientation) plus `SaveAll()`.
   - Passing `fOverrideChildren = 1` (`TRUE`) **permanently deletes** any pre-existing user child rules under that path, breaking lossless revert.
5. **Catastrophic Root / `Program Files` Exclusion Bugs in Auto-Discovery:**
   - **Battle.net:** `%APPDATA%\Battle.net\Battle.net.config` `Client.Install.DefaultInstallPath` **defaults to `C:\Program Files (x86)`**! Excluding it directly excludes every 32-bit application on the PC from Windows Search.
   - **Epic Games:** `v2-03` suggests computing a *"common parent"* across `InstallLocation` entries. If games exist in `C:\Games\A` and `C:\Users\User\B`, the common parent climbs to **`C:\`**!
   - **Xbox `.GamingRoot`:** If the binary file (`RGBX` + 4-byte uint32 + UTF-16LE relative path) is corrupted, empty, or contains `.` / `..` / `\`, `<Drive>:\<GamingRootFolder>\` resolves to **`C:\`**!
   - **Missing Protected Roots:** `v2-03`'s denylist omitted `C:\Program Files`, `C:\Program Files (x86)`, `AppData`, and `OneDrive`.

#### Exact Required Fixes & Guards
1. **Service Pre-Gate:** Before any COM call, verify `(Get-Service -Name WSearch -ErrorAction SilentlyContinue).Status -eq 'Running'`. If not `Running`, return `SKIPPED_SERVICE_NOT_RUNNING` without instantiating COM.
2. **Same-Thread COM Lifecycle:** Instantiate `CSearchManager`, execute all calls, and release every COM reference (`ISearchCrawlScopeManager`, `ISearchCatalogManager`, `ISearchManager`) via `[Runtime.InteropServices.Marshal]::ReleaseComObject()` inside a `finally` block on the **exact same thread**. Never cache COM proxies across runspaces/threads.
3. **Complete SDK Vtable + Read-Only Smoke Test:** Copy the complete `SearchAPI.h` vtable slots verbatim for `ISearchManager`, `ISearchCatalogManager`, and `ISearchCrawlScopeManager`. Before writing any rule, run a read-only probe `IncludedInCrawlScope("file:///C:\\Windows\\")` to prove vtable dispatch works on the host OS.
4. **URL Formatting & Lossless Revert:**
   - Construct URLs as `"file:///" + $canonicalPath.TrimEnd('\') + '\'` (NEVER use `[Uri]` percent-encoding).
   - Reject any non-wildcard game path containing `*` or `?`.
   - Call `AddUserScopeRule($url, 0, 0, 0)` (**`fOverrideChildren = 0`**) so existing user child rules are preserved.
   - Store the exact `$url` string in `trim`'s JSON backup manifest; on `--revert`, call `RemoveScopeRule($url)` + `SaveAll()`.
5. **Discovery Parser Hardening:**
   - **Battle.net:** NEVER exclude `DefaultInstallPath` directly; enumerate per-game `InstallLocation` values from `HKLM\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*` where `Publisher -like '*Blizzard*'`.
   - **Epic Games:** Exclude ONLY individual validated `InstallLocation` leaf directories; NEVER compute a common parent.
   - **Xbox `.GamingRoot`:** Validate byte length `>= 10`, ASCII magic `"RGBX"`, trim NULs, reject empty / `.` / `..` / `:` / leading `\`.
6. **Mathematical Protected-Root Invariant (Mandatory Final Gate):**
   - Canonicalize via `[IO.Path]::GetFullPath($candidate)` and resolve reparse points/symlinks.
   - Verify `Test-Path -LiteralPath $canonical -PathType Container`.
   - Reject if `[IO.Path]::GetPathRoot($canonical) -eq $canonical` (any drive root `C:\`, `D:\`, etc.).
   - Build `$protectedRoots` = `@($env:SystemRoot, $env:ProgramFiles, ${env:ProgramFiles(x86)}, $env:ProgramData, $env:USERPROFILE, "$env:SystemDrive\Users", $env:OneDrive, "$env:ProgramData\Microsoft\Windows\Start Menu", "$env:APPDATA\Microsoft\Windows\Start Menu")` (filtered non-empty, normalized with trailing `\`).
   - **Reject `$candidate` if ANY `$root` in `$protectedRoots` starts with `$candidate` (`$root.StartsWith($candidate, [StringComparison]::OrdinalIgnoreCase)`) OR equals `$candidate`!** This mathematically guarantees no malformed config can ever exclude `C:\`, `Program Files`, `Program Files (x86)`, `Users`, `%USERPROFILE%`, or Start Menu.

---

## 2. Storage & Memory Candidates Audit

### `STR-05` — Repair Disk Write Caching (`UserWriteCacheSetting = 1`)
- **Verdict:** **`NEEDS FIX/GUARD`** *(Post-fix: Tier 1 Repair-Only)*

#### Real-World Failure Modes Identified
1. **PnP Registry ACLs & Absent Subkey (Live-Verified on Win11):**
   - `HKLM\SYSTEM\CurrentControlSet\Enum\<PnPId>` is owned by `SYSTEM` (Administrators have Read-only). Live ACL inspection confirms `...\Device Parameters` grants `BUILTIN\Administrators` `FullControl`, **but `...\Device Parameters\Disk` does not exist on default healthy disks** until toggled in Device Manager. On some hardened/OEM/Storage Spaces/virtual disk stacks, `Device Parameters\Disk` can still throw `UnauthorizedAccessException`.
2. **Removable NVMe/SATA Enclosures (Data-Loss Hazard):**
   - USB4 / Thunderbolt NVMe enclosures and hot-plug eSATA bays frequently report `BusType = 'NVMe'` or `'SATA'`. Enabling write caching on a hot-pluggable drive risks NTFS corruption on unplug.
3. **Hardware RAID Conflict:**
   - `v2-03` includes `'RAID'` in the bus allowlist. Hardware RAID controllers manage write-back caching and BBU policies at the controller firmware level; overriding `UserWriteCacheSetting` on a RAID logical volume is unnecessary and can conflict with vendor management tools.
4. **No Immediate Live Effect:**
   - Modifying `UserWriteCacheSetting` in the registry requires a reboot (or disk re-enumeration) to take effect.

#### Exact Required Fixes & Guards
1. Restrict bus allowlist to `@('NVMe', 'SATA', 'SAS')` (remove `'RAID'`).
2. Exclude any removable/hot-plug device by checking `Get-PnpDeviceProperty -InstanceId $pnpId -KeyName 'DEVPKEY_Device_Capabilities'` (`($caps -band 0x04) -eq 0`, i.e., `CM_DEVCAP_REMOVABLE` is unset) AND `DEVPKEY_Device_RemovalPolicy` equals `1` (`ExpectNoRemoval`).
3. Strictly repair-only: operate ONLY when `...\Device Parameters\Disk` exists AND `UserWriteCacheSetting` exists AND equals `0`. Never create the key or take ownership of `Enum`.
4. Wrap registry writes in `try/catch [UnauthorizedAccessException]` -> `SKIPPED_ACCESS_DENIED`.
5. Never write `CacheIsPowerProtected`; mark `RebootRequired = $true` in receipt.

---

### `MEM-02` — Repair `ClearPageFileAtShutdown = 0`
- **Verdict:** **`CERTIFIED TIER 1`**

#### Audit Findings
- `HKLM\SYSTEM\CurrentControlSet\Control\Session Manager\Memory Management\ClearPageFileAtShutdown` (`REG_DWORD`) defaults to `0` across all Windows 10/11 editions.
- Strictly repair-only (apply ONLY when existing value == `1`), skipped on Domain/MDM-managed machines (`(Get-CimInstance Win32_ComputerSystem).PartOfDomain` or active MDM enrollment under `HKLM\SOFTWARE\Microsoft\Enrollments\*` with `ProviderID`).
- Zero breakage risk, exact 1-value revert, `RebootRequired = $true`.

---

### `MEM-04` — Repair `MMAgent` `PageCombining = False`
- **Verdict:** **`NEEDS FIX/GUARD`** *(Post-fix: Tier 1 Repair-Only)*

#### Real-World Failure Modes Identified
1. **VM / LTSC / Disabled `SysMain` CIM Failures:**
   - `Get-MMAgent` / `Disable-MMAgent` can throw `CimException` (`NotSupported` or `Error 1058: The service cannot be started`) inside Hyper-V/VMware/VirtualBox guests, stripped LTSC builds, or systems where `SysMain` is `Disabled`.
2. **Reboot Requirement:**
   - `Disable-MMAgent -PageCombining` / `Enable-MMAgent -PageCombining` takes effect on next reboot.

#### Exact Required Fixes & Guards
1. Gate on bare-metal (skip in VMs) + `TotalPhysicalMemory >= 16 GB` + `Get-Command Get-MMAgent, Disable-MMAgent -ErrorAction SilentlyContinue`.
2. Wrap both query and apply in `try/catch`, mapping CIM/1058/`NotSupported` errors to `SKIPPED_UNSUPPORTED`.
3. Apply strictly as repair-only when `(Get-MMAgent).PageCombining -eq $true`; flag `RebootRequired = $true`.

---

### `MEM-03` — Relocate Pagefile off HDD onto NVMe/SSD
- **Verdict:** **`NEEDS FIX/GUARD`** *(Post-fix: Tier 2B Opt-In)*

#### Real-World Failure Modes Identified
1. **Non-Atomic Removal Leaves System With ZERO Pagefile:**
   - `v2-03`'s script runs `Get-CimInstance Win32_PageFileSetting | Remove-CimInstance` **before** `New-CimInstance`. If `New-CimInstance` fails (e.g., `0x80041001` Generic Failure, BitLocker-locked data volume, or invalid path), the PC is left with **no pagefile at all**, causing OOM crashes on next boot.
2. **BSOD Crash Dump Breakage on HDD Boot Drive:**
   - Windows requires a pagefile on the OS boot volume (`%SystemRoot%`, typically `C:`) to capture kernel/minidump crash dumps. If `C:` is an HDD and `D:` is an NVMe, completely deleting `C:\pagefile.sys` disables crash dumps.
3. **`AutomaticManagedPagefile` State Ordering:**
   - When `AutomaticManagedPagefile = $true`, `Win32_PageFileSetting` returns `$null`. You must set `AutomaticManagedPagefile = $false` before enumerating or creating `Win32_PageFileSetting` instances.

#### Exact Required Fixes & Guards
1. **Prefer Windows-Native Path First:** If `C:` is already an NVMe/SSD with `>= 32 GB` AND `>= 20%` free space (and the user/OEM had manually moved `pagefile.sys` to a secondary HDD), simply set `Win32_ComputerSystem.AutomaticManagedPagefile = $true` and return.
2. **Atomic Create-Before-Delete (When Targeting Non-`C:` NVMe):**
   - Validate target volume is `NTFS`, `DriveType = Fixed`, `OperationalStatus = Online`, BitLocker `LockStatus -ne 'Locked'` (if `Get-BitLockerVolume` exists), and `>= 32 GB` & `>= 20%` free space.
   - Set `AutomaticManagedPagefile = $false`, then **`New-CimInstance` / `Set-CimInstance` on `${Target}:\pagefile.sys` (`InitialSize = 0, MaximumSize = 0`) FIRST**, verify it succeeded via `Get-CimInstance Win32_PageFileSetting`, and **ONLY THEN** remove the old HDD `Win32_PageFileSetting` instance. If creation fails, immediately roll back `AutomaticManagedPagefile` to its prior boolean.
3. **Crash-Dump Guard:** If `C:` itself is an HDD and `D:` is NVMe, retain a small `400 MB` minidump pagefile on `C:` (or explicitly warn the user in the opt-in prompt that kernel crash dumps require a `C:` pagefile).
4. Flag `RebootRequired = $true`.

---

## 3. Network, UDP, NIC & Wi-Fi Candidates Audit

### `NET-05` — Disable Win11 24H2+ UDP Receive Segment Coalescing (`URO`)
- **Verdict:** **`NEEDS FIX/GUARD`** *(Demote **ALL** of `NET-05` — both Wi-Fi and Ethernet — to **Tier 2B Opt-In**)*

#### Real-World Failure Modes Identified
1. **Win10 22H2 & Win11 22H2/23H2 Absence:**
   - `Disable-NetAdapterUro` does not exist on Windows 10 22H2, and `netsh int udp set global uro=disabled` fails with *"The following command was not found"* / invalid parameter.
2. **Non-English Windows Localization Bug in `netsh int udp show global`:**
   - `v2-04` parses `netsh int udp show global` for the English string `"Receive Offload State : enabled"`. On German, Spanish, French, Portuguese, Japanese, or Chinese Windows, `netsh` output is localized — breaking both detection and backup/revert snapshots.
3. **Win11 24H2 Error 50 (`The request is not supported`) & Active Session Drops:**
   - Many NIC drivers on 24H2/25H2 do not implement URO OIDs and throw CIM Error 50. On drivers that *do* support URO, `Disable-NetAdapterUro` triggers a brief NDIS miniport reset that **drops active RDP, SSH, and VPN tunnels**.
4. **Tier Demotion Justification:**
   - Unlike TCP RSC (`NET-02`), URO is a new NDIS 6.89 feature with rapidly changing 24H2/25H2 driver behavior and link-blip risk. Auto-applying it in Tier 2A on Wi-Fi risks unexpected disconnects during unattended runs.

#### Exact Required Fixes & Guards
1. **Demote ALL of `NET-05` to Tier 2B (Opt-In).**
2. Strictly gate on `Build >= 26100` AND `Get-Command Get-NetAdapterUro, Disable-NetAdapterUro -ErrorAction SilentlyContinue`.
3. **Eliminate Localized `netsh` Parsing:** Use locale-independent `Get-NetAdapterUro -Name $nic` (checking `.Enabled -eq $true` and `.IPv4OperationalState -or .IPv6OperationalState`) for adapter-level URO. For global URO, never grep English `netsh` output; only invoke `netsh int udp set global uro=disabled` (revert: `uro=default`) on explicit Tier 2B opt-in and verify `$LASTEXITCODE -eq 0`.
4. **Session Protection:** Skip if `$env:SESSIONNAME -like 'RDP-*'` OR an active VPN tunnel adapter is up (`WireGuard|Wintun|TAP-|AnyConnect|GlobalProtect|Fortinet|Tailscale|ZeroTier|OpenVPN|NordLynx`).
5. Catch CIM Error 50 / `NotSupported` cleanly as `SKIPPED_HARDWARE_UNSUPPORTED`.

---

### `NET-06` — Safe NIC RX Ring Buffer Floor (`*ReceiveBuffers >= 1024 / 2048`)
- **Verdict:** **`NEEDS FIX/GUARD`** *(Demote from **Tier 2A Auto** to **Tier 2B Opt-In**)*

#### Real-World Failure Modes Identified
1. **Guaranteed 1–5s NIC Link Flap (Unacceptable in Tier 2A Auto):**
   - `Set-NetAdapterAdvancedProperty -RegistryKeyword '*ReceiveBuffers'` ALWAYS resets the NIC miniport (1–5s disconnect — often 3–5s on 2.5GbE Intel I225-V/I226-V link re-negotiation), severing RDP, VPNs, calls, and downloads.
2. **PowerShell `RegistryValue` Array-Comparison Bug:**
   - On many Realtek/Intel drivers, `(Get-NetAdapterAdvancedProperty ...).RegistryValue` is a `string[]` array (`@('512')`). Evaluating `$rx.RegistryValue -lt 1024` in PowerShell performs **array filtering** instead of integer comparison, producing wrong branches!
3. **Driver Bound & Step-Size Rejections (I225-V/I226-V & Realtek RTL8111/8125B):**
   - Raising `*ReceiveBuffers` to `2048` on Intel I225-V/I226-V and Realtek RTL8125B/8126 is confirmed beneficial for burst packet-loss/dropout mitigation, **provided** it stays within driver bounds. However, many inbox OEM drivers cap `*ReceiveBuffers` at `512` (Realtek 8111/8168) or `1024` (certain Intel Win11 inbox drivers), and some require discrete `ValidRegistryValues` or specific `NumericParameterStepValue` increments (e.g., multiples of 64 or 128).

#### Exact Required Fixes & Guards
1. **Demote to Tier 2B (Opt-In)** so users explicitly accept the brief NIC link flap.
2. Cast `[int]($rx.RegistryValue | Select-Object -First 1)` before any numeric comparison.
3. Strictly clamp `$targetRx` (`1024` for 1GbE, `2048` for `>=2.5GbE`):
   - If `$rx.ValidRegistryValues` is non-empty: pick the largest valid integer `<= $targetRx` (if `> $currentRx`).
   - Else use `NumericParameterMinValue`, `NumericParameterMaxValue`, `NumericParameterStepValue`: clamp to `[Min, Max]` and align to `Min + [Math]::Floor(($val - $Min) / $Step) * $Step`.
4. Never touch `*TransmitBuffers`.
5. Skip if RDP or active VPN tunnel is detected; require `LinkSpeed >= 1 Gbps` and `TotalPhysicalMemory >= 8 GB`.

---

### `NET-07` — Repair `EnablePMTUDiscovery = 1`
- **Verdict:** **`CERTIFIED TIER 1`**

#### Audit Findings
- `HKLM\SYSTEM\CurrentControlSet\Services\Tcpip\Parameters\EnablePMTUDiscovery` (`REG_DWORD`) defaults to `1` on all Windows 10/11 builds.
- Strictly repair-only when existing value equals `0`; never create when absent and never modify `EnablePMTUBHDetect`.
- Zero breakage risk, exact revert, `RebootRequired = $true`.

---

### `NET-08` — Intel Wi-Fi Traffic-Gated Scan Suppression (`ScanDisableOn*Traffic = 1`)
- **Verdict:** **`NEEDS FIX/GUARD`** *(Demote **ALL** of `NET-08` — Desktop & Laptop — to **Tier 2B Opt-In**)*

#### Real-World Failure Modes Identified
1. **Mesh Wi-Fi / Band-Steering Roaming Degradation:**
   - Setting `ScanDisableOnLowTraffic = 1` suppresses background scans even during trivial idle keepalives (Discord, cloud sync, telemetry, browser tabs). On modern home mesh networks (Eero, Orbi, Deco, UniFi) with 2.4/5/6 GHz band steering, even a stationary desktop or laptop can stay pinned to a degraded AP/band indefinitely.
2. **Undocumented Intel Driver Keys:**
   - These four DWORDs are undocumented Intel driver internals not exposed in `Ndi\params` on modern Intel AX200/AX210/BE200 drivers; Intel driver updates may ignore or reset them.
3. **Adapter Restart / Reboot Required:**
   - Writing under `{4d36e972-e325-11ce-bfc1-08002be10318}\<XXXX>` does not apply until adapter restart (dropping Wi-Fi/RDP/VPN) or reboot.

#### Exact Required Fixes & Guards
1. **Demote ALL of `NET-08` to Tier 2B (Opt-In)** with an explicit mesh-Wi-Fi/roaming disclosure.
2. **Drop `ScanDisableOnLowTraffic` from the default set** — write only `ScanDisableOnMediumTraffic = 1`, `ScanDisableOnHighOrMulticast = 1`, and `ScanDisableOnLowLatencyOrQos = 1` so idle/low-traffic roaming and band steering continue working normally.
3. Resolve the class subkey strictly by matching `NetCfgInstanceId -eq $nic.InterfaceGuid` AND `$nic.PnPDeviceID -like 'PCI\VEN_8086*'` AND `$nic.DriverProvider -like '*Intel*'` (never match by `DriverDesc` substring alone).
4. Mark `RebootRequired = $true` instead of forcibly restarting Wi-Fi mid-run (or skip adapter restart if RDP/VPN is active).

---

### `FEAT-01` — Live Handle-Scoped Wi-Fi Gaming Session Guard (`--wifi-session`)
- **Verdict:** **`NEEDS FIX/GUARD`** *(Post-fix: Opt-In Live Mode — zero persistent risk)*

#### Real-World Failure Modes Identified
1. **Windows 11 24H2/25H2 Location Services `ERROR_ACCESS_DENIED` (Error 5) Showstopper:**
   - Starting in Windows 11 24H2, Microsoft restricted `wlanapi.dll` (`WlanEnumInterfaces`, `WlanSetInterface`, `WlanScan`) to require **Location Services** AND **"Let desktop apps access your location"** enabled. If disabled, `wlanapi.dll` returns **`ERROR_ACCESS_DENIED` (5) even when running as Administrator**!
   - Crucially, `trim` v1 `SVC-02` sets `lfsvc` to Manual, and `v2-04` itself advises disabling Location Services — meaning `trim`'s own users are *highly likely* to hit Error 5 on Win11 24H2+.
2. **Per-Driver Opcode Rejections:**
   - Many Realtek, MediaTek, and Qualcomm Wi-Fi drivers return `ERROR_NOT_SUPPORTED (50)` or `ERROR_INVALID_PARAMETER (87)` for opcode `6` (`background_scan_enabled`) while still accepting opcode `9` (`media_streaming_mode`), or vice versa.

#### Exact Required Fixes & Guards
1. **Explicit Win11 24H2+ Location Permission Diagnostic (NEVER Auto-Enable Location):**
   - On `ERROR_ACCESS_DENIED (5)` (or pre-check `HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\CapabilityAccessManager\ConsentStore\location\Value` and `...\location\NonPackaged\Value`), do **NOT** silently turn on Location Services.
   - Print a clear remediation message: *"Windows 11 24H2+ blocks `wlanapi.dll` without Location permission. Enable Settings -> Privacy & security -> Location -> 'Location services' and 'Let desktop apps access your location', or use `NET-08` on Intel Wi-Fi."*
2. **Independent Opcode Application:**
   - Apply opcode `6` (`wlan_intf_opcode_background_scan_enabled = 0`) and opcode `9` (`wlan_intf_opcode_media_streaming_mode = 1`) independently. Report exact per-opcode status; only abort if *both* fail.
3. **Clean Shutdown & Reconnect Handling:**
   - Hook `Console.CancelKeyPress` + `AppDomain.ProcessExit` to call `WlanCloseHandle(clientHandle)` cleanly (with OS kernel handle-close as crash fallback), and re-apply on `wlan_notification_acm_connection_complete` (or 10s state poll).

---

### `NET-09` — Topology-Aware NIC RSS Core Isolation (`Set-NetAdapterRss`)
- **Verdict:** **`NEEDS FIX/GUARD`** *(Post-fix: Tier 2B Opt-In)*

#### Real-World Failure Modes Identified
1. **`-Profile NUMAStatic` Quirk on Consumer Single-NUMA AMD X3D:**
   - `v2-04` specifies `-Profile NUMAStatic` for AMD Dual-CCD X3D. Consumer AM5 desktops expose a single NUMA node (`Node 0`) by default, where `NUMAStatic` can behave erratically or fail on certain drivers.
2. **Hardcoded AMD Dual-CCD X3D LP Index Bug (`16..31`):**
   - `v2-04` assumes CCD1 is always LPs `16..31` on 7950X3D/9950X3D. Depending on AGESA/BIOS/CPPC settings on 9950X3D, the V-Cache CCD can enumerate on either L3 group.
3. **Multi-Group (`>64` LPs), Queue-Cap & Realtek Driver Errors:**
   - On Threadripper/HEDT (`>64` LPs), omitting `-BaseProcessorGroup` / `-MaxProcessorGroup` throws `The parameter is incorrect`.
   - Setting `-MaxProcessors` above `$rss.NumberOfReceiveQueues` (or narrower than the LP range) fails on Intel/Realtek drivers; older Realtek 8111/8168 drivers reject `-BaseProcessorNumber` entirely.
   - Changing RSS resets the NIC (drops RDP/VPN).
4. **Revert Trap on `$null` Default Bounds:**
   - Default Windows `Get-NetAdapterRss` often reports `$null` for `MaxProcessorNumber` / `MaxProcessors`; passing `$null` back to `Set-NetAdapterRss` fails parameter binding.

#### Exact Required Fixes & Guards
1. **Dynamic L3-Size CCD Detection for AMD X3D:** Query `GetLogicalProcessorInformationEx(RelationCache)` and identify the 3D V-Cache CCD by its larger L3 cache (`96 MB` vs `32 MB` Frequency CCD) — never hardcode `16..31`.
2. **Profile Selection:** Use `-Profile ClosestStatic` whenever `NumaNodeCount == 1` (all standard single-socket consumer desktops, including Dual-CCD X3D); only use `NUMAStatic` if `NumaNodeCount > 1`.
3. **Bounds, Group & Queue Clamping:**
   - Skip if `ProcessorGroupCount > 1` (`>64` LPs) unless group indices are explicitly passed.
   - Verify `$rss.Enabled -eq $true` and `$rss.NumberOfReceiveQueues -ge 2`.
   - Clamp `-MaxProcessors` to `[Math]::Min($targetQueues, $rss.NumberOfReceiveQueues)` and verify `($maxLP - $baseLP + 1) -ge $maxProcessors` and `$maxLP -lt $env:NUMBER_OF_PROCESSORS`.
   - Skip if RDP or active VPN tunnel is up; catch CIM/`NotSupported` as `SKIPPED_HARDWARE_UNSUPPORTED`.
4. **Clean Revert:** Snapshot all prior `Get-NetAdapterRss` fields; if prior `MaxProcessorNumber`/`MaxProcessors` were `$null` (OS default), revert via `Disable-NetAdapterRss -Name $nic; Enable-NetAdapterRss -Name $nic` (or splat only non-null saved parameters).

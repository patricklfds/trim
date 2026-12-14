# WinOptimize (`trim`) v2.0 Research: Windows Network Stack, NDIS, UDP/Gaming Jitter, URO/USO, Wi-Fi Background Scanning & Bufferbloat Frontier

**Slice:** 04 — Network Stack, NDIS, UDP/Gaming Jitter, URO/USO, Wi-Fi Scanning & Bufferbloat  
**Baseline Checked:** `research/TWEAK-CATALOG.md` (v1 already covers `NET-01`–`NET-04`, `HW-11`–`HW-12`, `OPT-01`, `OPT-19`–`OPT-21`, `ADV-09`, and Tier 3 exclusions for `bbr2`, Auto-Tuning/RSS/LSO/checksum offloads, lowering ring buffers, Nagle, QoS `NonBestEffortLimit`, Policy QoS DSCP, `UDPNoDelay`, `MaxCacheTtl`, Teredo/IPv6).  
**Target OS:** Windows 10 (21H2/22H2) and Windows 11 (22H2, 23H2, 24H2 Build 26100+, 25H2).

---

## Executive Summary

Most PC optimizers recycle 20-year-old Windows NT/XP registry placebos (`AFD`, `TcpTimedWaitDelay`, `MaxUserPort`, `MaxNegativeCacheTtl`) or break modern Windows 11 networking (`bbr2`, disabling Auto-Tuning/RSS/checksums, persistent `netsh wlan set autoconfig enabled=no`).

First-principles investigation of Windows 11 24H2/25H2 NDIS 6.89, Native Wi-Fi (`wlanapi.dll`), NIC ring/RSS internals, and WAN queueing reveals **six genuine v2.0 frontier additions** (zero overlap with v1) and **four widely circulated myths to formally reject**:

| ID | Proposed v2.0 Addition | Tier | Primary Impact |
| :--- | :--- | :--- | :--- |
| `NET-05` | **Disable Win11 24H2/25H2 UDP Receive Segment Coalescing Offload (URO)** | Tier 2B (Ethernet) / Tier 2A (Wi-Fi) | Eliminates NIC/driver UDP RX coalescing jitter, micro-stutter & 24H2 NDIS 6.89 driver regressions |
| `NET-06` | **Safe NIC Receive Ring Buffer Floor (`*ReceiveBuffers` ≥ 1024)** | Tier 2A (Hardware-Gated) | Eliminates RX packet discards under burst/DPC load without adding TX bufferbloat |
| `NET-07` | **Repair Broken Path MTU Discovery (`EnablePMTUDiscovery`)** | Tier 1 (Repair-Only) | Restores full Path MTU if prior tweaker disabled it (which caps TCP to 576 B) |
| `NET-08` | **Intel Wi-Fi Traffic-Gated Background Scan Suppression** | Tier 2A (Intel Wi-Fi Only) | Suppresses 50–300 ms periodic Wi-Fi scan spikes during active/QoS traffic without breaking roaming |
| `NET-09` | **Topology-Aware NIC RSS Core Isolation (`Set-NetAdapterRss`)** | Tier 2B (Explicit Opt-In) | Moves NIC RSS DPCs off Core 0 (P-core safe on Intel Hybrid; Frequency-CCD safe on Dual-CCD X3D) |
| `FEAT-01` | **Live Wi-Fi Gaming Session Guard (`wlanapi.dll` Handle-Scoped)** | Opt-In Live Mode (`--wifi-session` / GUI) | Eliminates 60s `WlanSvc` scan spikes on *all* Wi-Fi NICs with 0% risk of stranded Wi-Fi on exit/crash |
| `ADV-14` | **Live Path MTU / Blackhole Probe (Read-Only)** | Read-Only Advisory | Detects PPPoE (1492) / VPN MTU mismatches and ICMP blackholes without touching VPN/interface MTUs |
| `ADV-15` | **Native Live Bufferbloat & Jitter Benchmark (`--net-bench`)** | Opt-In Diagnostic | Measures Unloaded vs. DL/UL Loaded RTT (p50/p95/p99, jitter, Waveform A+–F grade) with zero binaries |

**Rejected Myths (Add to Tier 3):**
1. Disabling **UDP Segmentation Offload (`USO` / `*UsoIPv4` / `*UsoIPv6`)** for gaming (TX-only, explicit socket opt-in via `UDP_SEND_MSG_SIZE`; never triggered by game `sendto()` calls).
2. **`AFD\Parameters`** (`FastSendDatagramThreshold`, `FastCopyReceiveThreshold`) — obsolete NT 4.0/2000 thresholds; zero latency impact on modern `afd.sys`.
3. **`TcpTimedWaitDelay` & `MaxUserPort`** — server port-exhaustion parameters; desktop workloads never exhaust Windows' default 16,384 dynamic ports (`49152–65535`).
4. **`Dnscache\Parameters`** (`MaxNegativeCacheTtl = 0`, `NetFailureCacheTime = 0`) — zero in-game latency effect; setting to `0` causes DNS query storms on Pi-hole/AdGuard/hosts-blocked domains.
5. **Persistent `netsh wlan set autoconfig enabled=no`** and **disabling `WlanSvc`** — breaks Wi-Fi UI, new SSID connections, sleep reconnect, and roaming.

---

## 1. Windows 11 24H2/25H2 UDP Receive Segment Coalescing (`URO`) & `USO`

### 1.1 Exact Mechanism: URO vs. USO (NDIS 6.89 / NetAdapterCx)

#### UDP Receive Segment Coalescing Offload (URO)
- **Introduced/Expanded:** Windows 11 24H2 (Build 26100+, NDIS 6.89 `NDIS_OFFLOAD_PARAMETERS.UdpRsc`).
- **How it works:** Analogous to TCP RSC (`NET-02` in v1), URO lets the NIC/miniport driver coalesce multiple incoming UDP datagrams belonging to the same 5-tuple flow (identical L2/IP/UDP headers and identical `UdpHeader.Length`, except the final packet in a Single Coalesced Unit [SCU] which may be smaller) into a single contiguous buffer before indicating it up to NDIS/TCPIP.
- **Why Microsoft built it:** High-bandwidth bulk UDP protocols such as **QUIC / HTTP/3** (where Winsock apps opt in via `UDP_RECV_MAX_COALESCED_SIZE` / `WSASetUdpRecvMaxCoalescedSize` + `WSARecvMsg`).
- **Why it harms competitive UDP gaming & real-time latency:**
  1. **RX Pacing & Coalescing Jitter:** Hardware URO evaluates and holds consecutive same-flow UDP packets at the NIC/miniport layer before indication. When fixed-size game state updates, voice frames, or concurrent QUIC streams arrive in micro-bursts, coalescing introduces variable assembly delay and bursty delivery to the game's receive loop.
  2. **2024–2026 Win11 24H2/25H2 Driver Regressions:** Real-world reports on Windows 11 24H2/25H2 (particularly across early NDIS 6.89 Realtek and Intel drivers) document micro-stuttering, erratic packet loss spikes in UDP shooters (*Valorant, CS2, Fortnite, Apex, League of Legends*), and in severe cases `DRIVER_IRQL_NOT_LESS_OR_EQUAL` BSODs resolved by disabling URO.
- **Verified Live Windows 11 24H2/25H2 Commands & Keywords:**
  - **Global UDP stack control (verified via `netsh int udp set global ?`):**
    - Inspect: `netsh int udp show global` (`Receive Offload State : enabled`)
    - Disable: `netsh int udp set global uro=disabled`
    - Revert: `netsh int udp set global uro=default` (or `enabled`)
  - **Per-Adapter PowerShell `NetAdapter` cmdlets (verified natively present in Win11 24H2/25H2):**
    - Inspect: `Get-NetAdapterUro -Name <AdapterName>`
    - Disable: `Disable-NetAdapterUro -Name <AdapterName>`
    - Revert: `Enable-NetAdapterUro -Name <AdapterName>`
  - **Standardized INF Registry Keyword:** `*UdpRsc` (`0` = Disabled, `1` = Enabled) via `Set-NetAdapterAdvancedProperty` (if exposed by driver).

#### UDP Segmentation Offload (USO) — **REJECTED FOR GAMING (Tier 3)**
- **Keywords / Cmdlets:** `*UsoIPv4`, `*UsoIPv6`, `Disable-NetAdapterUso`, `netsh int udp set global uso=disabled`.
- **First-Principles Proof of Non-Impact on Gaming:** USO is strictly a **TX (send-side) explicit opt-in** offload. `afd.sys` and `tcpip.sys` *only* invoke USO when an application explicitly sets the `IPPROTO_UDP` socket option **`UDP_SEND_MSG_SIZE`** (via `WSASetUdpSendMessageSize`) and passes a large multi-MTU super-buffer (e.g., MsQuic/HTTP3 bulk upload) for the NIC to segment into MTU-sized packets. Standard multiplayer game engines send small discrete packets (60–300 bytes) via `sendto()` / `WSASendTo()` without `UDP_SEND_MSG_SIZE` — they **never enter the USO path**.
- **Verdict:** Do **not** disable USO in `trim`. Disabling USO yields zero gaming latency benefit and only increases host CPU usage during QUIC/HTTP3 uploads.

### 1.2 Candidate Discovery: `NET-05` — Disable Win11 24H2+ UDP Receive Segment Coalescing (URO)
- **Exact Commands / API:**
  1. Adapter-level (if `Get-Command Disable-NetAdapterUro` exists and `Get-NetAdapterUro -Name <NIC>` reports `Enabled -eq $true`):
     ```powershell
     Disable-NetAdapterUro -Name <ActivePhysicalNIC>
     ```
  2. Global UDP stack (if `Build >= 26100` and `netsh int udp show global` shows `Receive Offload State : enabled`):
     ```powershell
     netsh int udp set global uro=disabled
     ```
- **Hardware / OS Conditions:**
  - Windows 11 24H2+ (`Build >= 26100`) or any OS where `Disable-NetAdapterUro` / `netsh int udp show global` reports URO active.
  - **Tiering:**
    - **Tier 2A (Auto) on Active Physical Wi-Fi** (exact parity with v1 `NET-02` Wi-Fi RSC; skip if RDP active; catch Error 50 / unsupported NIC as `SKIPPED_HARDWARE_UNSUPPORTED`).
    - **Tier 2B (Explicit Opt-In) for Global + Ethernet** (avoids slightly higher CPU usage on 2.5G/10G QUIC bulk downloads for non-gaming workstations while giving gamers a 1-click low-jitter UDP toggle).
- **Revert Path:**
  - Record prior `netsh int udp show global` (`Receive Offload State`) and per-adapter `(Get-NetAdapterUro -Name <NIC>).Enabled` in backup JSON.
  - Revert via `Enable-NetAdapterUro -Name <NIC>` and `netsh int udp set global uro=default` (or prior state).
- **Risk Notes for Safety Audit:**
  - **Zero functional breakage:** UDP packets are delivered individually exactly as on Windows 10 and Windows 11 21H2–23H2.
  - **Adapter reset caveat:** `Disable-NetAdapterUro` triggers a brief (<1s) NDIS OID/adapter blip on some drivers — **must skip if RDP session is active** (`SESSIONNAME -like 'RDP-*'`).
  - **CPU tradeoff:** Negligible (<1–2% CPU) on ≤1 Gbps home connections; measurable only during sustained multi-gigabit QUIC/HTTP3 bulk transfers.

---

## 2. Wi-Fi Periodic 60-Second Lag Spikes (`WlanSvc` Background Scanning)

### 2.1 Root-Cause Mechanics
Even when associated with a single stationary Access Point (AP), Windows `WlanSvc` periodically triggers off-channel background SSID scans (~every 60 seconds, or more frequently when `lfsvc` Windows Location Service requests Wi-Fi triangulation). Because consumer Wi-Fi NICs share a single radio chain between data and scanning, leaving the operating channel to probe 2.4/5/6 GHz channels stalls all in-flight packets for **50–300 ms** (up to 1–3 seconds on congested bands).

### 2.2 Evaluation of Mechanisms (Why Most Guides Break Wi-Fi)

| Mechanism | Eliminates 60s Spikes? | Persists Safely? | Verdict |
| :--- | :--- | :--- | :--- |
| **Disable `WlanSvc` service** | N/A (kills Wi-Fi) | Breaks all Wi-Fi | **Tier 3 (NEVER)** |
| **`netsh wlan set autoconfig enabled=no`** | Yes | **Too persistent:** breaks new SSID list, roaming, auto-reconnect after sleep/router reboot; users think Wi-Fi is dead | **Tier 3 (NEVER as persistent tweak)** |
| **`ScanWhenAssociated = 0`** | Only on legacy drivers | Deprecated/ignored on modern Win11 Intel (>22.140.x), Realtek & MediaTek drivers | **Skip unless driver INF exposes it in `Ndi\params`** |
| **Intel Traffic-Gated Scan Keys** (`ScanDisableOnLowTraffic`, etc.) | Yes (Intel Wi-Fi 5/6/6E/7) | Yes, and **safe**: only suppresses scans during active/QoS traffic; idle scanning & roaming still work | **Tier 2A (`NET-08`, Intel Wi-Fi only)** |
| **`wlanapi.dll::WlanSetInterface`** (`wlan_intf_opcode_background_scan_enabled = FALSE`) | **Yes (All Wi-Fi vendors)** | **Handle-scoped (transient):** OS automatically reverts to `TRUE` on `WlanCloseHandle`, process exit/crash, or Wi-Fi disconnect | **Frontier Live Mode (`FEAT-01`)** |

### 2.3 Candidate Discovery: `NET-08` — Intel Wi-Fi Traffic-Gated Scan Suppression
- **Exact Mechanism:** Intel Wireless drivers (`Netwtw08`/`Netwtw10`/`Netwtw12`/`Netwtw14` on Intel AC/AX200/AX201/AX210/AX211/BE200/BE202) honor four traffic-gated scan-suppression DWORDs under the adapter's NDIS class key. Unlike disabling autoconfig, these keys tell the firmware/driver to defer background scans *only while network traffic or low-latency/QoS traffic is active*, preserving normal scanning when idle or disconnected.
- **Exact Registry Path & Values:**
  - Resolve active Wi-Fi adapter's `Driver` key via `Get-NetAdapter` -> `PnPDeviceID` matching `PCI\VEN_8086*` -> `HKLM\SYSTEM\CurrentControlSet\Control\Class\{4d36e972-e325-11ce-bfc1-08002be10318}\<XXXX>` (verify `NetCfgInstanceId` matches the adapter's `InterfaceGuid`):
    - `ScanDisableOnLowTraffic` (`REG_DWORD = 1`)
    - `ScanDisableOnMediumTraffic` (`REG_DWORD = 1`)
    - `ScanDisableOnHighOrMulticast` (`REG_DWORD = 1`)
    - `ScanDisableOnLowLatencyOrQos` (`REG_DWORD = 1`)
- **Hardware / OS Conditions:**
  - **Tier 2A (Hardware-Gated Auto):** Desktop + non-S0ix + bare-metal x64 + active physical Intel Wi-Fi (`PCI\VEN_8086*` and `DriverProvider -like '*Intel*'`); skip if RDP active.
  - **Tier 2B (Opt-In) on Laptops:** Available if user opts in (on laptops that roam across campus/office enterprise APs, deferring scans under constant traffic can delay roaming between APs on the same SSID).
- **Revert Path:** Snapshot prior existence/values of all 4 DWORDs; restore or delete on revert, then restart adapter (or prompt reboot).
- **Risk Notes for Safety Audit:**
  - **Non-Intel adapters:** Strictly gated to `VEN_8086` + Intel driver so zero orphaned keys are written to Realtek/MediaTek/Qualcomm NICs.
  - **Roaming caveat:** Safe on stationary home routers; on multi-AP mesh networks with aggressive client-side roaming, users on laptops may roam slightly later while actively streaming — hence **Desktop-only for Tier 2A**, **Opt-In for laptops**.
  - **Companion Check (Location Services):** Even with `lfsvc` set to Manual (`SVC-02` in v1), if `HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\CapabilityAccessManager\ConsentStore\location\Value == "Allow"`, UWP/system apps can still wake `lfsvc` and trigger Wi-Fi triangulation scans. Surface a Read-Only Advisory in the receipt if Wi-Fi is active and Location Services are enabled.

### 2.4 Candidate Discovery: `FEAT-01` — Live Handle-Scoped Wi-Fi Gaming Session Guard (`wlanapi.dll`)
- **Why this is genuinely frontier:** Because `WlanSetInterface(..., wlan_intf_opcode_background_scan_enabled, FALSE)` is **strictly tied to the `WlanOpenHandle` client handle**, no static one-shot optimizer script can use it persistently. Conversely, `netsh wlan set autoconfig enabled=no` is dangerous because a crash or forgotten toggle leaves Wi-Fi broken.
- **Exact Mechanism (Pure P/Invoke in PowerShell / C# `Add-Type` against `wlanapi.dll`):**
  1. Call `WlanOpenHandle(2, IntPtr.Zero, out negotiatedVersion, out clientHandle)`.
  2. Enumerate connected interfaces via `WlanEnumInterfaces`.
  3. On the connected Wi-Fi `InterfaceGuid`, call:
     - `WlanSetInterface(clientHandle, ref guid, WLAN_INTF_OPCODE.wlan_intf_opcode_background_scan_enabled /* 6 */, 4, ptrFalse, IntPtr.Zero)`
     - `WlanSetInterface(clientHandle, ref guid, WLAN_INTF_OPCODE.wlan_intf_opcode_media_streaming_mode /* 9 */, 4, ptrTrue, IntPtr.Zero)`
  4. Register `WlanRegisterNotification` (or poll `wlan_intf_opcode_interface_state` every 10s) so if Wi-Fi reconnects after a drop, it re-applies cleanly while the session is active.
  5. Keep the lightweight session alive (via `trim --wifi-session` CLI or a toggle in `trim --gui`) while gaming.
  6. On user exit (`Ctrl+C`, GUI close, or even `taskkill /F` / crash), `WlanCloseHandle(clientHandle)` executes (or the Windows kernel automatically closes the handle on process termination), **instantly and atomically restoring normal Windows background scanning**.
- **Hardware / OS Conditions:** Any Windows 10/11 PC connected to Wi-Fi (works across Intel, Realtek, MediaTek, Qualcomm, Killer). Requires interface to be in `wlan_interface_state_connected`.
- **Revert Path:** Automatic on exit/close (`WlanCloseHandle`); zero registry/system state modified!
- **Risk Notes for Safety Audit:** **Zero persistent risk.** Cannot strand a user's Wi-Fi even on hard power loss or crash. Note: some modern drivers return `ERROR_ACCESS_DENIED` or `ERROR_NOT_SUPPORTED` for opcode `6` — catch gracefully and fall back to reporting `UNSUPPORTED_BY_DRIVER`.

---

## 3. NIC Ring Buffers & Topology-Aware RSS Core Placement

### 3.1 Candidate Discovery: `NET-06` — Safe NIC Receive Ring Buffer Floor (`*ReceiveBuffers`)
- **First-Principles Mechanism:**
  - Consumer Ethernet NICs (Intel I219-V, I225-V, I226-V; Realtek RTL8168/8111/8125B/8126) frequently ship with small default RX descriptor rings (`256` or `512`).
  - When a burst of packets arrives while the CPU is servicing a brief DPC/ISR spike, the NIC's DMA RX ring fills up and hardware silently discards incoming frames (`(Get-NetAdapterStatistics).ReceivedDiscardedPackets` increments), causing TCP retransmits or UDP packet loss.
  - **Why *raising* `*ReceiveBuffers` does NOT add latency:** An RX ring is simply a pool of pre-allocated DMA memory descriptors waiting to absorb incoming frames until the NDIS DPC drains them. It does **not** hold or delay packets; it only prevents overflow drops. Each 2 KB descriptor costs ~2 KB of non-paged pool (~2 MB for 1024 descriptors — trivial on 16–64 GB PCs).
  - **Why `*TransmitBuffers` must be handled carefully:** Over-sizing TX rings (e.g., `4096`) on a NIC without Byte Queue Limits (BQL) can allow excess local TX queueing under upload saturation (micro-bufferbloat). Therefore, `*ReceiveBuffers` is the primary target; `*TransmitBuffers` should only be nudged to `512` if currently `< 512` (never blindly maxed to `4096`).
- **Exact PowerShell Query & Apply Logic:**
  ```powershell
  $rx = Get-NetAdapterAdvancedProperty -Name $nic.Name -RegistryKeyword '*ReceiveBuffers' -ErrorAction SilentlyContinue
  # Inspect driver-advertised bounds (NumericParameterMaxValue / ValidRegistryValues)
  # Target: 1024 for 1 Gbps, 2048 for >=2.5 Gbps, strictly clamped to driver's ValidRegistryValues / [Min, Max]
  # Apply ONLY if current RegistryValue < target (never lower!)
  Set-NetAdapterAdvancedProperty -Name $nic.Name -RegistryKeyword '*ReceiveBuffers' -RegistryValue $targetRx
  ```
- **Hardware / OS Conditions:**
  - **Tier 2A (Hardware-Gated Auto):** Desktop + non-S0ix + bare-metal x64 + active physical Ethernet (`LinkSpeed >= 1 Gbps`) + current `*ReceiveBuffers < 1024` (or `ReceivedDiscardedPackets > 0`); skip if RDP active; strictly clamp to driver's `NumericParameterMaxValue` / `ValidRegistryValues` and step size (`NumericParameterStepValue`).
- **Revert Path:** Snapshot prior `*ReceiveBuffers` (and `*TransmitBuffers` if touched) `RegistryValue`; restore via `Set-NetAdapterAdvancedProperty`.
- **Risk Notes for Safety Audit:**
  - Changing ring buffers briefly resets the NIC (~1–2s link flap) -> **must skip if RDP active**.
  - Never set an out-of-range value (causes PowerShell error or driver fallback) — always read `NumericParameterMinValue`, `NumericParameterMaxValue`, `NumericParameterStepValue`, or `ValidRegistryValues` from `Get-NetAdapterAdvancedProperty` first.
  - Non-paged pool RAM cost is ~2–4 MB per queue (safe on any system with `>= 8 GB` RAM; gate on `TotalPhysicalMemory >= 8 GB`).

### 3.2 Candidate Discovery: `NET-09` — Topology-Aware NIC RSS Core Isolation (`Set-NetAdapterRss`)
- **First-Principles Mechanism:**
  - On Windows 10/11, Logical Processor 0 (Core 0) handles the primary system clock tick, ACPI/BIOS interrupts, legacy non-MSI interrupts, and frequently the main thread of games.
  - By default, RSS sets `BaseProcessorNumber = 0`, placing Network Receive Queue 0 DPCs directly onto Core 0, creating DPC preemption jitter on the hottest core in the system.
  - Moving `BaseProcessorNumber` off Core 0 isolates network DPCs onto dedicated cores without disabling RSS.
- **Verified PowerShell Syntax & Valid `Profile` Enum Values (confirmed live on Win11):**
  - Valid `-Profile` enum values: `Closest`, `ClosestStatic`, `NUMA`, `NUMAStatic`, `Conservative`, `Balanced`.
  - Command:
    ```powershell
    Set-NetAdapterRss -Name $nic.Name `
        -BaseProcessorNumber $baseLP `
        -MaxProcessorNumber $maxLP `
        -MaxProcessors $queueCount `
        -Profile ClosestStatic
    ```
- **CRITICAL CPU Topology Matrix (Where Naive Optimizers Break Hybrid & X3D CPUs!):**
  Query CPU topology via `GetLogicalProcessorInformationEx` (`RelationProcessorCore` for `EfficiencyClass` + SMT siblings, and `RelationCache` for L3 cache groups / CCDs):

  | CPU Topology | Detection Predicate | Safe RSS Placement Strategy | Why Naive Placement Fails |
  | :--- | :--- | :--- | :--- |
  | **Homogeneous Single-CCD (`>= 8` Physical Cores)** (e.g., Ryzen 7 7800X3D/9800X3D, Ryzen 7 7700X, non-hybrid 8C+) | `EfficiencyClass` count == 1, `L3Groups == 1`, `PhysicalCores >= 8` | Place RSS on the **last 2–4 physical cores** (or `BaseProcessorNumber = <first LP of Core 2>` skipping Core 0/1; e.g., on 8C/16T: `Base=12, Max=14, MaxProcessors=2` or `Base=8, Max=14, MaxProcessors=4`, `Profile=ClosestStatic`) | Leaving `Base=0` collides with Core 0 OS/timer/game main thread |
  | **Intel Hybrid (P-cores + E-cores)** (12th/13th/14th Gen, Core Ultra 200S) | `EfficiencyClass` count >= 2, `Vendor == GenuineIntel` | Place RSS on **P-cores ONLY, skipping P-core 0**: `BaseProcessorNumber = <first LP of P-core 1>` (e.g., LP `2` with HT, LP `1` without HT), `MaxProcessorNumber = <last LP of highest P-core>`, `Profile = ClosestStatic` | Naive "use last cores" pins NIC DPCs onto **E-cores**, adding cross-ring latency and E-core scheduling stalls! |
  | **AMD Dual-CCD X3D** (7900X3D, 7950X3D, 9900X3D, 9950X3D) | `L3Groups == 2` + X3D model / `amd3dvcacheSvc` present | Place RSS on **CCD1 (Frequency CCD)** (the non-V-Cache L3 group, e.g., LPs `16..31` on 7950X3D/9950X3D; `12..23` on 7900X3D/9900X3D), `Profile = NUMAStatic` | Placing RSS on CCD0 steals cycles and evicts hot game lines from the 3D V-Cache! |
  | **4-Core / 6-Core CPUs & Laptops** | `PhysicalCores < 8` or Laptop | **DO NOT APPLY** (`SKIPPED_BELOW_CORE_THRESHOLD`) | Too few cores; restricting RSS risks saturating a core during gigabit downloads |

- **Hardware / OS Conditions:**
  - **Tier 2B (Explicit Opt-In):** Desktop + bare-metal x64 + `PhysicalCores >= 8` + active physical Ethernet NIC where `(Get-NetAdapterRss -Name $nic).Enabled -eq $true` and `NumberOfReceiveQueues -ge 2` (note: many Realtek 1GbE NICs only support 2–4 queues; respect the NIC's `NumberOfReceiveQueues` cap!). Skip if RDP active.
- **Revert Path:** Snapshot full `Get-NetAdapterRss` object (`BaseProcessorNumber`, `MaxProcessorNumber`, `MaxProcessors`, `NumberOfReceiveQueues`, `Profile`); restore exact prior values (or `Reset` via `Set-NetAdapterRss -BaseProcessorNumber 0 -Profile Closest`).
- **Risk Notes for Safety Audit:**
  - Some consumer NIC drivers (older Realtek 8111/8168) reject `Set-NetAdapterRss -BaseProcessorNumber` with `ERROR_NOT_SUPPORTED` / CIM error — catch and mark `SKIPPED_HARDWARE_UNSUPPORTED`.
  - Brief NIC reset (<1s) on apply -> must skip when RDP is active.
  - Strictly validate `$baseLP` and `$maxLP` against live logical processor count (`0..($env:NUMBER_OF_PROCESSORS - 1)`) so an out-of-bounds LP index is impossible.

---

## 4. AFD / Socket / DNS / MTU / Live Bufferbloat Frontier

### 4.1 Rejected Legacy Tweaks (Add to Tier 3 Permanently Excluded Myths)

1. **`AFD\Parameters` (`FastSendDatagramThreshold`, `FastCopyReceiveThreshold`, `DefaultReceiveWindow`, `DefaultSendWindow`):**
   - **Why rejected:** Legacy Windows NT 4.0 / 2000 `afd.sys` tuning knobs. Modern Windows 10/11 `afd.sys` dynamically manages fast I/O copy paths and TCP/UDP socket buffering. Independent packet-capture and latency benchmarks confirm **0 ms ping/jitter difference**, while arbitrary overrides (e.g., `64000` / `409600`) increase non-paged pool footprint and can degrade burst efficiency.
2. **`Tcpip\Parameters\TcpTimedWaitDelay` & `MaxUserPort`:**
   - **Why rejected:** `TcpTimedWaitDelay` (default `120s`) controls `TIME_WAIT` port recycling; `MaxUserPort` is a legacy pre-Vista key superseded by `netsh int ipv4 set dynamicport tcp` (default `49152–65535` = 16,384 ephemeral ports). Only high-churn web/proxy servers exhaust 16,384 ports; desktop/gaming systems never approach this limit, and slashing `TIME_WAIT` below `30s` weakens RFC 793 protection against stray delayed TCP segments.
3. **`Dnscache\Parameters` (`MaxNegativeCacheTtl = 0`, `NetFailureCacheTime = 0`):**
   - **Why rejected:** Modern Windows 10/11 already uses a short negative cache TTL (~5s default). Zeroing negative caching does nothing for in-game latency (games connect via IP after matchmaking) and causes severe **DNS query storms** for users running Pi-hole, AdGuard, or hosts-file ad/telemetry blocking (where every blocked domain returns `NXDOMAIN`/`0.0.0.0` and gets re-queried continuously).

### 4.2 Candidate Discovery: `NET-07` — Repair Broken Path MTU Discovery (`EnablePMTUDiscovery`)
- **Exact Mechanism:** `HKLM\SYSTEM\CurrentControlSet\Services\Tcpip\Parameters\EnablePMTUDiscovery` defaults to `1` (enabled). Certain legacy "gaming optimizer" scripts erroneously set it to `0`, forcing Windows to cap non-local TCP connections to a 576-byte MTU (destroying throughput and increasing packet-header overhead).
- **Exact Registry Path & Value:** `HKLM\SYSTEM\CurrentControlSet\Services\Tcpip\Parameters\EnablePMTUDiscovery` (`REG_DWORD = 1`).
- **Hardware / OS Conditions:** **Tier 1 (Repair-Only)** — apply **ONLY** if the registry value currently exists and equals `0`. Do **not** touch if unset or already `1`. Do **not** blindly set `EnablePMTUBHDetect = 1` (Microsoft notes it adds retransmission delay before falling back).
- **Revert Path:** Restore prior `REG_DWORD` value.
- **Risk Notes:** Zero risk; strictly restores Windows default when previously damaged.

### 4.3 Candidate Discovery: `ADV-14` — Read-Only Live Path MTU & Blackhole Probe
- **Why Read-Only (Never Auto-Write Interface MTU):** Blindly setting interface MTU (e.g., to `1492` or `1500`) breaks WireGuard/OpenVPN/Tailscale/corporate VPN tunnels and breaks IPv6 (which requires MTU ≥ 1280).
- **Exact Diagnostic Mechanism (Zero Writes, Pure .NET):**
  1. Read active default-route interface IPv4 MTU via `(Get-NetIPInterface -InterfaceIndex $idx -AddressFamily IPv4).NlMtu` (typically `1500`).
  2. Skip if a VPN/tunnel adapter owns the default route (check `InterfaceDescription` / `NlMtu < 1492`).
  3. Run a fast binary search (≤6 probes, `<1s` total) using `System.Net.NetworkInformation.Ping` with `PingOptions(64, $true)` (`DontFragment = $true`) against `1.1.1.1` (fallback `8.8.8.8`) for payload sizes `1472` down to `1200` (`PathMTU = MaxPayload + 28`).
  4. **Advisory Trigger:** If `InterfaceMTU == 1500` and `PathMTU < 1500` (most commonly `1492` on PPPoE DSL/Fiber ISPs or `1480` on 6in4/DS-Lite):
     - Print clear advisory: *"Path MTU mismatch detected: NIC MTU = 1500, Measured WAN Path MTU = 1492 (likely PPPoE). Enable MSS clamping or set WAN MTU to 1492 on your router to prevent fragmentation/blackhole stalls."*
- **Risk Notes:** Zero writes; strictly opt-in alongside `--net-bench` (or gated on non-metered, online check with 1s timeout).

### 4.4 Candidate Discovery: `ADV-15` — Native Live Bufferbloat & Jitter Benchmark (`trim --net-bench`)
- **Why this puts `trim` beyond every existing Windows optimizer:** Bufferbloat (excessive FIFO queueing in ISP modems/routers) causes 50–600 ms latency spikes whenever *any* background upload/download occurs, yet no mainstream PC optimizer tests for it. Measuring it natively gives users an instant, objective before/after diagnostic and tells them honestly when the bottleneck is their router rather than Windows.
- **Zero-Dependency Native Architecture (Single-File PowerShell + .NET `HttpClient` & `Ping`):**
  1. **Pre-flight Safety Checks:**
     - Strictly **opt-in** (`trim --net-bench` or GUI "Bufferbloat Test" button) — never runs unsolicited network traffic during normal `trim` runs.
     - Check Windows metered connection status (`[Windows.Networking.Connectivity.NetworkInformation]`) and warn/abort if metered unless `--force`.
     - Hard 15-second total cap and ~50–100 MB max data budget.
  2. **Phase 1 — Unloaded Baseline (3s):**
     - Send 20 ICMP probes (`System.Net.NetworkInformation.Ping`, 150 ms cadence) to `1.1.1.1` (fallback: HTTPS HEAD timing to `https://speed.cloudflare.com/__down?bytes=0` if ISP blocks ICMP).
     - Compute `Unloaded_p50`, `Unloaded_p95`, `Unloaded_p99`, packet loss %, and **Jitter** (mean `|RTT_i - RTT_{i-1}|`).
  3. **Phase 2 — Download Loaded Latency (4s):**
     - Launch 4 concurrent async `HttpClient` GET tasks streaming `https://speed.cloudflare.com/__down?bytes=25000000` (discarding stream chunks in a 64 KB buffer; `CancellationTokenSource(4000ms)`).
     - Concurrently run the same 150 ms latency probe loop -> compute `DL_Loaded_p50`, `DL_Loaded_p95`, `DL_Added_ms = DL_Loaded_p50 - Unloaded_p50`, and approximate `DL_Mbps`.
  4. **Phase 3 — Upload Loaded Latency (4s):**
     - Launch 4 concurrent async `HttpClient` POST tasks sending 4–8 MB byte payloads to `https://speed.cloudflare.com/__up` (`CancellationTokenSource(4000ms)`).
     - Concurrently run the latency probe loop -> compute `UL_Loaded_p50`, `UL_Loaded_p95`, `UL_Added_ms = UL_Loaded_p50 - Unloaded_p50`, and approximate `UL_Mbps`.
  5. **Waveform-Aligned Bufferbloat Grading (Worst of DL / UL Added Latency):**
     - **A+:** `< 5 ms` added (Clean fiber / working SQM)
     - **A:** `< 30 ms` added (Smooth for competitive gaming)
     - **B:** `< 60 ms` added (Minor spikes under load; router SQM helpful)
     - **C:** `< 200 ms` added (Noticeable lag under load; enable router SQM CAKE/`fq_codel`)
     - **D:** `< 400 ms` added (Severe buffering; real-time voice/games stutter)
     - **F:** `>= 400 ms` added (Heavy unmanaged ISP gateway bufferbloat)
  6. **Optional Wi-Fi 60s Spike Detector (`trim --net-bench --wifi-watch`):**
     - Runs a 70-second unloaded ICMP probe to the default gateway (router IP) at 200 ms intervals. If periodic `> 50 ms` spikes occur to the *local router* (eliminating ISP variables!), `trim` definitively diagnoses **Wi-Fi background scanning / radio interference** and recommends `NET-08` (Intel) or `FEAT-01` (`--wifi-session`).
- **Revert Path:** N/A (100% read-only diagnostic).
- **Risk Notes for Safety Audit:** Zero system modifications; respects metered connections; uses Cloudflare's public speedtest edge endpoints (`speed.cloudflare.com`) with strict cancellation tokens and timeouts so it cannot hang offline or behind corporate proxies.

---

## Summary Table for Safety Audit & Implementation Planning

| ID | Name | Tier | Scope / Guard | Revert |
| :--- | :--- | :--- | :--- | :--- |
| `NET-05` | Disable Win11 24H2+ URO | Tier 2A (Wi-Fi) / Tier 2B (Global+Eth) | Win11 24H2+ (`Build >= 26100`); skip if RDP active; catch Error 50 | `Enable-NetAdapterUro` + `netsh int udp set global uro=default` |
| `NET-06` | Safe NIC RX Ring Buffer Floor (`>=1024`) | Tier 2A (Auto) | Desktop non-S0ix Eth `>=1Gbps`, `RAM >= 8GB`, current `<1024`, clamp to driver max; skip if RDP | Restore prior `*ReceiveBuffers` |
| `NET-07` | Repair `EnablePMTUDiscovery` | Tier 1 (Repair-Only) | Apply ONLY if key exists and equals `0` | Restore prior `REG_DWORD` |
| `NET-08` | Intel Wi-Fi Traffic-Gated Scan Suppression | Tier 2A (Desktop) / Tier 2B (Laptop) | Verified Intel Wi-Fi (`PCI\VEN_8086*` + Intel driver); skip if RDP | Restore/delete 4 `ScanDisableOn*` DWORDs |
| `NET-09` | Topology-Aware NIC RSS Core Isolation | Tier 2B (Opt-In) | Desktop bare-metal, `PhysicalCores >= 8`, Eth RSS enabled `>=2` queues, P-core / Frequency-CCD aware; skip if RDP | Restore full prior `Get-NetAdapterRss` config |
| `FEAT-01` | Live Handle-Scoped Wi-Fi Gaming Session | Opt-In Live Mode | Any connected Wi-Fi NIC via `wlanapi.dll::WlanSetInterface` | Automatic kernel revert on exit/crash |
| `ADV-14` | Read-Only Path MTU / Blackhole Probe | Read-Only Advisory | Non-VPN, online; binary search DF ping (`1472..1200`) | None (read-only) |
| `ADV-15` | Native Live Bufferbloat & Jitter Benchmark | Opt-In Diagnostic (`--net-bench`) | Non-metered, online, 15s hard cap; Cloudflare edge + gateway Wi-Fi watch | None (read-only) |

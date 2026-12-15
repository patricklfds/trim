# trim v3.0 Deep Esports Networking & Bufferbloat Audit

**Scope:** Adversarial audit of `trim` v2.0 networking ([TWEAK-CATALOG.md](TWEAK-CATALOG.md) & [v2-00-CERTIFIED-SPEC.md](v2-00-CERTIFIED-SPEC.md)) against 2024–2026 Overclock.net networking threads, r/OptimizedGaming, r/HomeNetworking, and Microsoft NDIS 6.89 / Windows 11 24H2–25H2 documentation.

**Core Engineering Reality:** Modern esports gameplay traffic is **UDP** (60–128 Hz small datagrams). OS-level TCP stack tweaks do not reduce steady-state in-game UDP ping; genuine OS-side gains come from eliminating **NIC power-state wakeups, DMA/packet coalescing delays, 2.5GbE EEE link drops, Wi-Fi TX bursting/roaming stalls, and broken IPv6/DNS fallback stalls**—while true load-induced ping spikes are governed by **router-side Bufferbloat / SQM (CAKE / `fq_codel`)**.

---

## Executive Classification Matrix

| ID / Item | Domain | Classification | Summary Verdict |
| :--- | :--- | :--- | :--- |
| **`NET-04` Expansion (Intel/Realtek 2.5GbE)** | NIC INF | **`MISSING TIER 1`** | **High-Impact Bug/Gap:** v2.0 `NET-04` missed `EEELinkAdvertisement`, `EnableGreenEthernet`, `AutoDisableGigabit`, `GigaLite`, and `DMACoalescing`—the exact INF keywords behind Intel I225-V/I226-V and Realtek RTL8125/RTL8126 Event ID 27 disconnects and latency jitter. |
| **`NET-01` Repair Expansion (`ScalingHeuristics`, `NonSackRttResiliency`)** | TCP Stack | **`MISSING TIER 1`** | Repair-only additions to `NET-01`: restore `ScalingHeuristics = Disabled` and `NonSackRttResiliency = Disabled` *only if* a legacy tweaker/GPO flipped them to `Enabled`. |
| **NIC `SelectiveSuspend` & `ReduceSpeedOnPowerDown`** | NIC INF | **`MISSING TIER 2A`** | Desktop non-S0ix Ethernet only: prevents USB/PCIe 2.5GbE idle wake-up jitter (`*SelectiveSuspend` / `SelectiveSuspend = 0`) and slow 2.5G renegotiation after sleep (`ReduceSpeedOnPowerDown = 0`). |
| **Intel Wi-Fi `ThroughputBoosterEnabled = 0`** | Wi-Fi 6E/7 | **`MISSING TIER 2A`** | Expand `HW-12` (Desktop non-S0ix Wi-Fi): disables Intel AX210/BE200 TX packet bursting that increases real-time UDP jitter. |
| **Intel `AdaptiveIFS = 0` & `WaitAutoNegComplete = 0`** | NIC INF | **`MISSING TIER 2B (OPT-IN)`** | Expand `OPT-19`: disables obsolete half-duplex inter-frame spacing and auto-neg boot stalls (part of Intel I225/I226 stability workaround; opt-in due to rare PXE/early-boot SMB timing). |
| **WoL Keywords (`*WakeOnMagicPacket`, `*WakeOnPattern`, `*ModernStandbyWoLMagicPacket`)** | NIC INF | **`MISSING TIER 2B (OPT-IN)`** | Expand `OPT-19` alongside `EnablePME = 0` with explicit Wake-on-LAN warning. Never Tier 1/2A (breaks Moonlight/Sunshine/Parsec/remote wake; zero S0 gameplay impact). |
| **Wi-Fi 6E/7 `RoamingPreferredBandType`** | Wi-Fi 6E/7 | **`MISSING TIER 2B (OPT-IN)`** | Opt-in band preference (`5 GHz` / `6 GHz` via `ValidRegistryValues`). Never auto-forced (hurts weak-RSSI rooms and can fight Wi-Fi 7 MLO steering). |
| **`ADV-19` 2.5GbE Event ID 27 Disconnect Health Audit** | Advisory | **`NEW READ-ONLY ADVISORY`** | Detects Intel I225-V/I226-V & Realtek RTL8125/RTL8126 + scans last 7 days of System Event Log for Event ID `27`/`10400` link resets; advises BIOS/NVM + driver update. |
| **`ADV-20` Router Bufferbloat & SQM (`CAKE`/`fq_codel`) Advisory** | Advisory | **`NEW READ-ONLY ADVISORY`** | Zero-write Coverage Receipt advisory pointing users to Waveform Bufferbloat Test and router SQM (`CAKE` / `fq_codel` at 85–95% measured speed). |
| **`ADV-21` Win11 24H2/25H2 IPv6/DNS Blackhole Audit** | Advisory | **`NEW READ-ONLY ADVISORY`** | Flags dead IPv6 DNS servers configured without a valid `::/0` route (causes 1–4s Happy Eyeballs v2 / DDR stalls on Win11 24H2/25H2). |
| `InitialRto` `< 1000`, `MinRto` `< 300`, `InitialCongestionWindow` `> 10`, `MaxSynRetransmissions` `< 4`, `PacingProfile`, USO off | TCP / UDP Stack | **`CONFIRMED MYTH / UNSAFE (TIER 3)`** | TCP-only (0 UDP benefit), read-only on `Internet` template, or breaks flaky/VPN/Wi-Fi handshakes and spikes CPU/bufferbloat. |
| `LogLinkStateEvent = 0`, `TxIntDelay`/`RxIntDelay = 0`, forced `*SpeedDuplex`, forced Wi-Fi `ChannelWidth`, global Wi-Fi 7 downgrade, disabling IPv6, `MaxNegativeCacheTtl = 0` | NIC / Wi-Fi / DNS | **`CONFIRMED MYTH / UNSAFE (TIER 3)`** | Destroys Event ID 27 diagnostics, causes e1000 interrupt storms, breaks 2.5GBASE-T negotiation, cripples Wi-Fi throughput/MLO, or floods DNS. |

---

## 1. Deep Audit: `Get-NetTCPSetting` / `Set-NetTCPSetting` & NDIS 6.89

Empirically verified on Windows 11 (`Get-NetTCPSetting -SettingName Internet` & `netsh int tcp show global` / `netsh int udp show global`):
- Live Win11 defaults on `Internet` template: `AutoTuningLevelLocal = Normal`, `ScalingHeuristics = Disabled`, `CongestionProvider = CUBIC`, `EcnCapability = Disabled`, `Timestamps = Disabled`, `NonSackRttResiliency = Disabled`, `ForceWS = Enabled`, `InitialCongestionWindow = 10`, `InitialRto = 1000`, `MinRto = 300`, `MaxSynRetransmissions = 4`, `CwndRestart = False`, `Pacing Profile = off`, `UDP Receive Offload (URO) = enabled`, `UDP Send Offload (USO) = enabled`.
- **Critical Architecture Note:** On Windows 11, core transport parameters (`InitialCongestionWindow`, `MinRto`, `DelayedAckTimeout`) are **read-only** on the built-in `Internet` template and require switching the stack to `InternetCustom` + `AutomaticUseCustom = Enabled` (which is unnecessary and risky for general users).

### 1.1 `MISSING TIER 1` — Repair-Only Additions to `NET-01`

- **Target:** `ScalingHeuristics` & `NonSackRttResiliency` on `Internet` template.
- **Exact PowerShell:**
  ```powershell
  $tcp = Get-NetTCPSetting -SettingName Internet
  if ($tcp.ScalingHeuristics -ne 'Disabled') {
      Set-NetTCPSetting -SettingName Internet -ScalingHeuristics Disabled
  }
  if ($tcp.NonSackRttResiliency -ne 'Disabled') {
      Set-NetTCPSetting -SettingName Internet -NonSackRttResiliency Disabled
  }
  ```
- **Revert:** Restore prior `ScalingHeuristics` / `NonSackRttResiliency` values from WAL snapshot.
- **Evidence:** Both are already `Disabled` by default on Win10/11 (Vista/7 heuristics relic), so on a stock PC this performs zero writes. However, legacy GPOs or "TCP Optimizer" presets occasionally flip `ScalingHeuristics = Enabled` (silently throttling Receive Window Auto-Tuning on gigabit+ lines) or `NonSackRttResiliency = Enabled` (inflating RTO on non-SACK paths). Repairing them back to Microsoft's modern default is 100% safe.

### 1.2 `CONFIRMED MYTH / UNSAFE (TIER 3)` — Deep TCP & NDIS 6.89 Parameters

| Parameter | Tweaker Claim | Verdict & Technical Evidence |
| :--- | :--- | :--- |
| **`InitialRto`** (default `1000` ms -> `300` ms) | Faster TCP reconnects / lower ping | **UNSAFE / MYTH:** TCP SYN handshake only (zero UDP gameplay impact). Lowering below RFC 6298's `1000` ms causes premature SYN retransmits and connection failures on high-RTT servers, VPNs, Wi-Fi, or Starlink/cellular links. |
| **`MinRto`** (default `300` ms -> `20–100` ms) | Faster packet loss recovery | **UNSAFE / MYTH:** Already `300` ms; read-only on `Internet` template. Lowering below `300` ms triggers spurious TCP retransmissions and CUBIC congestion-window collapses on any connection with >50 ms jitter or Wi-Fi contention. Zero UDP impact. |
| **`InitialCongestionWindow`** (default `10` MSS -> `16–64`) | Faster loading / web speed | **UNSAFE / MYTH:** Already RFC 6928 IW10; read-only on `Internet` template. Forcing IW>10 bursts >15–90 KB instantaneously into shallow ISP ONT/router queues, causing tail drops and worse bufferbloat. Zero UDP impact. |
| **`MaxSynRetransmissions`** (default `4` -> `2`) | Reduces lag | **UNSAFE / MYTH:** Only controls how many SYN retries occur before a *new* TCP connection gives up. Lowering to `2` breaks handshakes on flaky Wi-Fi/VPNs with 0.0 ms latency gain. |
| **`PacingProfile`** (`netsh int tcp set global pacingprofile=...`, default `off`) | Reduces bufferbloat | **MYTH (for gaming):** Not a `Set-NetTCPSetting` property; affects TCP only (zero UDP effect). Setting `always` can interact poorly with NIC LSO/TSO and degrade gigabit LAN/SMB/launcher throughput. Router SQM (`CAKE`) solves upload burst bloat across *all* protocols cleanly. |
| **Disabling UDP Send Offload (`USO`)** (`netsh int udp set global uso=disabled`) | Lowers UDP latency | **MYTH / UNSAFE:** Unlike **URO** (receive coalescing, which v2.0 `NET-05` rightly exposes as Opt-In because coalescing holds incoming packets), USO only segments oversized transmit UDP/QUIC buffers (>MTU). Small esports game datagrams (<200 bytes) bypass USO entirely; disabling USO just increases CPU load on QUIC/HTTP3/streaming. |

---

## 2. Deep Audit: NIC Advanced INF Keywords & 2.5GbE Disconnect Fixes

### 2.1 `MISSING TIER 1` — Critical `NET-04` Coverage Gap (Intel I225-V/I226-V & Realtek RTL8125/RTL8126)

v2.0 `NET-04` currently targets:
`(*EEE, EEE, AdvancedEEE, GreenEthernet, PowerSavingMode, ULPMode, GigabitLite)`

**Audit Finding:** This list **misses the exact INF `RegistryKeyword` names** shipped in the two most common modern gaming 2.5GbE drivers—**Intel `e2f`/`e1d` (I219-V, I225-V, I226-V)** and **Realtek `rt640x64`/`rt25cx21` (RTL8111, RTL8125, RTL8126)**! As a result, `NET-04` silently skips EEE and Green Ethernet on millions of AM5/LGA1700/LGA1851 motherboards that suffer from notorious 2.5GbE Event ID 27 link drops.

- **Missing Keywords to Add to `NET-04` (all validated against `ValidRegistryValues` containing `'0'`):**
  1. **`EEELinkAdvertisement` = `0`** — Intel I219-V / I225-V / I226-V & Realtek IEEE 802.3az EEE keyword. Primary documented software fix for Intel I225/I226 random link drops and wake stalls.
  2. **`EnableGreenEthernet` = `0`** — Realtek RTL8111 / RTL8125 / RTL8126 Green Ethernet keyword (v2.0 had `GreenEthernet` without the `Enable` prefix).
  3. **`AutoDisableGigabit` = `0`** — Realtek keyword that silently downgrades 2.5G/1G links to 100 Mbps on idle/battery/re-link (`0`=Disabled, `1`=Re-Link Battery, `2`=Re-Link Battery or AC).
  4. **`GigaLite` = `0`** — Realtek INF alias alongside `GigabitLite` (limits 4-wire/2-pair power-saving downshifts).
  5. **`DMACoalescing` = `0`** — Intel I219-V / I225-V / I226-V DMA Coalescing. Buffers incoming packets in the NIC's internal FIFO before firing PCIe DMA writes to keep the CPU in deeper C-states; directly adds packet-arrival jitter and exacerbates I225/I226 stalls.
- **Exact PowerShell Pattern (preserving v2.0 guards):**
  ```powershell
  $keywords = @(
      '*EEE', 'EEE', 'AdvancedEEE', 'EEELinkAdvertisement',
      'GreenEthernet', 'EnableGreenEthernet', 'PowerSavingMode',
      'ULPMode', 'GigabitLite', 'GigaLite', 'AutoDisableGigabit',
      'DMACoalescing'
  )
  # Active physical Ethernet only; skip if RDP active; verify ValidRegistryValues -contains '0';
  # batch changes and Restart-NetAdapter ONCE if >= 1 keyword actually changed.
  ```
- **Revert:** Restore exact prior `RegistryValue` per `(InterfaceGuid, RegistryKeyword)` from WAL snapshot, then restart adapter once.

### 2.2 `MISSING TIER 2A` — Desktop Non-S0ix Ethernet Power-State Keywords

- **Target Keywords:** `*SelectiveSuspend` / `SelectiveSuspend` (`0`), `ReduceSpeedOnPowerDown` (`0`).
- **Guard:** Strict Desktop + non-S0ix + bare-metal x64 + active physical Ethernet + skip if RDP active + `ValidRegistryValues -contains '0'`.
- **Evidence:**
  - `*SelectiveSuspend` / `SelectiveSuspend`: Realtek USB 2.5GbE (RTL8156) and modern PCIe NICs can enter D3 low-power suspend during brief idle gaps, causing multi-millisecond wake-up spikes or drops.
  - `ReduceSpeedOnPowerDown`: Intel/Realtek feature that downshifts 2.5G/1G to 10/100 Mbps during sleep/shutdown, triggering slow or failed 2.5GbE auto-negotiation upon wake. Gated to Desktop non-S0ix so laptops retain sleep battery savings.
- **Revert:** Restore prior `RegistryValue` per keyword.

### 2.3 `MISSING TIER 2B (OPT-IN)` — Expand `OPT-19` (Intel 2.5GbE Workarounds & WoL Caveats)

- **Target Keywords (Opt-In Only):**
  1. **`AdaptiveIFS` = `0`** (Intel Adaptive Inter-Frame Spacing): Dynamically delays consecutive TX frames to avoid half-duplex collisions; obsolete on full-duplex switches and part of Intel I225/I226 low-latency tuning.
  2. **`WaitAutoNegComplete` = `0`** (Intel Wait for Link): Prevents driver initialization stalls during boot/resume; documented Intel I225/I226 workaround. Kept **Opt-In** because rare PXE or early-boot SMB/domain scripts expect the driver to block until link-up.
  3. **`*WakeOnMagicPacket` = `0`, `*WakeOnPattern` = `0`, `*ModernStandbyWoLMagicPacket` = `0`** (alongside existing `OPT-19` `EnablePME = 0`): Prevents NIC background wake-state transitions and spurious S0ix/S5 wakes. **Strict Caveat:** Zero latency benefit while awake in S0; explicitly breaks Wake-on-LAN (Moonlight/Sunshine, Parsec, Home Assistant, remote desktop), so it MUST remain **Opt-In** with a clear WoL warning—never Tier 1 or Tier 2A.
- **Revert:** Restore prior `RegistryValue` per keyword.

### 2.4 `CONFIRMED MYTH / UNSAFE (TIER 3)` — NIC Advanced Properties

- **`LogLinkStateEvent = 0`:** **UNSAFE / PLACEBO.** Zero runtime latency or CPU impact during gameplay (only writes an event when the physical link drops/recovers). Disabling it blinds the user and `ADV-19` from seeing Event ID 27 link-drop diagnostics needed to catch failing cables or I225-V/I226-V/RTL8125 hardware resets.
- **`TxIntDelay = 0` / `RxIntDelay = 0`:** **OBSOLETE / UNSAFE.** Legacy Intel e1000/e1000e (2005–2015) keywords superseded by `*InterruptModeration` / `ITR` (already safely handled in v2.0 `OPT-19` with a `>=6` core guard). Setting raw `0` on legacy drivers without core guards causes interrupt storms and DPC audio/frame stutters.
- **Globally forcing `*SpeedDuplex` to `1.0 Gbps Full Duplex`:** **UNSAFE.** Auto-negotiation is mandatory under IEEE 802.3ab/bz; hard-coding breaks link-up on many switches/ONTs and caps 2.5GbE users. Valid only as a manual per-user fallback when Event ID 27 drops persist.

---

## 3. Deep Audit: Wi-Fi 6E / Wi-Fi 7 (Intel BE200, Qualcomm FastConnect 7800, MediaTek MT7925) on Win11 24H2/25H2

v2.0 already covers Wi-Fi RSC off (`NET-02`), AC Wi-Fi Max Performance (`NET-03`), `MIMOPowerSaveMode` -> No SMPS + `uAPSDSupport = 0` + `RoamAggressiveness = 1` (`HW-12`), and Intel traffic-gated scan off (`NET-08`).

### 3.1 `MISSING TIER 2A` — Expand `HW-12` with Intel `ThroughputBoosterEnabled = 0`

- **Target:** `Set-NetAdapterAdvancedProperty -RegistryKeyword 'ThroughputBoosterEnabled' -RegistryValue 0` (also check alias `ThroughputBooster` via `ValidRegistryValues -contains '0'`).
- **Guard:** Desktop + non-S0ix + bare-metal x64 + active physical Wi-Fi + skip if RDP active (same predicate as `HW-12`).
- **Evidence:** On Intel AX210 and Wi-Fi 7 BE200 adapters, Intel Throughput Booster enables aggressive TX packet bursting/aggregation to win single-client speed benchmarks at the cost of increased airtime contention and micro-jitter for real-time UDP streams. Disabling it stabilizes frame pacing on desktop Wi-Fi without harming normal link reliability.
- **Revert:** Restore prior `RegistryValue`.

### 3.2 `MISSING TIER 2B (OPT-IN)` — Wi-Fi 6E / 7 `PreferredBand` (`RoamingPreferredBandType`)

- **Target:** `RoamingPreferredBandType` (Intel AX210 / BE200; inspect `ValidRegistryValues` and `DisplayValue` dynamically—typically `0`=No Preference, `1`=2.4 GHz, `2`=5 GHz, and on 6E/7 drivers `3`=6 GHz).
- **Why Opt-In Only:** Forcing 6 GHz (`3`) or 5 GHz (`2`) through thick walls/floors degrades RSSI and increases retransmits/packet loss. Furthermore, on Wi-Fi 7 **MLO (Multi-Link Operation)** routers (supported natively in Win11 24H2/25H2 on BE200, FastConnect 7800, and MT7925), locking a single preferred band can interfere with dynamic 5+6 GHz multi-link steering. Expose only as an explicit opt-in choice when a user wants to prevent 2.4 GHz band-steering drops.
- **Revert:** Restore prior `RegistryValue` (default `0`).

### 3.3 `CONFIRMED MYTH / UNSAFE (TIER 3)` — Wi-Fi 6E / 7 Tweaks

- **Forcing Client `ChannelWidth` (`ChannelWidth24`, `ChannelWidth52`, `ChannelWidth6`):** **UNSAFE / COUNTERPRODUCTIVE.** Default `Auto` lets the AP and client negotiate clean 80/160/320 MHz operation. Forcing `20 MHz` on 5/6 GHz destroys throughput without fixing AP-side contention, while forcing 160/320 MHz in congested airspace increases DFS radar drops and retries. Channel width belongs in router/AP settings.
- **Globally downgrading Wi-Fi 7 (`802.11be`) to `802.11ax` / disabling MLO:** **UNSAFE.** On Win11 24H2/25H2 with current router firmware, Wi-Fi 7 MLO (especially Qualcomm FastConnect 7800 HBS and Intel BE200) achieves sub-2ms local hop latency. Downgrading to `802.11ax` is strictly a manual troubleshooting step for buggy early-firmware Wi-Fi 7 routers, never an automated tweak.

---

## 4. Deep Audit: DNS, IPv6 Happy Eyeballs & Router Bufferbloat / SQM Advisories

### 4.1 `NEW READ-ONLY ADVISORY` — `ADV-19`: 2.5GbE Disconnect & Event ID 27 Health Check

- **Detection Mechanism (Zero Writes, Zero Network Calls):**
  1. Check active physical Ethernet PnP IDs for known 2.5GbE families: Intel I225-V/I226-V (`VEN_8086&DEV_15F3`, `DEV_125C`, `DEV_5502`) and Realtek RTL8125/RTL8126 (`VEN_10EC&DEV_8125`, `DEV_8126`).
  2. Query System Event Log (`Get-WinEvent -FilterHashtable @{LogName='System'; Id=@(27,10400); StartTime=(Get-Date).AddDays(-7)} -ErrorAction SilentlyContinue`) filtered to NIC providers (`e2fnexpress`, `e2fexpress`, `rt25cx21`, `rt640x64`).
- **Actionable Receipt Output:** If `>=1` link-drop event is detected in the last 7 days, flag the exact NIC and event count and advise: (1) update motherboard BIOS (which bundles Intel I225/I226 NVM firmware) + standalone Intel/Realtek driver, (2) verify Cat 5e/Cat 6 cable, (3) disable EEE/Flow Control on upstream unmanaged switch or test `1.0 Gbps Full Duplex` if switch handshake is buggy.

### 4.2 `NEW READ-ONLY ADVISORY` — `ADV-20`: Router Bufferbloat & SQM (`CAKE` / `fq_codel`) Advisory

- **Detection Mechanism (Zero Writes, Offline-Safe):** Always include a concise, high-signal advisory block in the Network section of the Coverage Receipt (and correlate with `--bench` local gateway p95/jitter if `--bench` is run).
- **Actionable Receipt Output:**
  - Clarify that **OS tweaks cannot eliminate router/ISP modem bufferbloat** (50–300 ms ping spikes when downloads/uploads or household streams saturate the link).
  - Recommend testing loaded latency with the **Waveform Bufferbloat Test** and enabling **SQM (`CAKE` preferred, or `fq_codel`)** on compatible routers (OpenWrt, OPNsense, ASUS Merlin, MikroTik RouterOS v7) capped at **85–95% of measured download and upload throughput** so the queue forms inside the router's AQM rather than the ISP's bloated FIFO buffer.

### 4.3 `NEW READ-ONLY ADVISORY` — `ADV-21`: Win11 24H2/25H2 IPv6 Happy Eyeballs & DNS Blackhole Audit

- **Detection Mechanism (Zero Writes, Zero Network Calls):**
  ```powershell
  $v6Dns   = Get-DnsClientServerAddress -AddressFamily IPv6 | Where-Object { $_.ServerAddresses.Count -gt 0 }
  $v6Route = Get-NetRoute -AddressFamily IPv6 -DestinationPrefix '::/0' -ErrorAction SilentlyContinue
  ```
- **Why It Matters on Win11 24H2/25H2:** Windows 11 24H2/25H2 aggressively prioritizes IPv6 DNS transport, Happy Eyeballs v2 (RFC 8305), and Discovery of Designated Resolvers (DDR via `SVCB` queries to `resolver.arpa`). If a router/VPN hands out an IPv6 DNS address (or `fe80::`/`fd00::` DNS) when no working global IPv6 default route (`::/0`) exists, Windows stalls 1–4 seconds waiting on IPv6 DNS timeouts before falling back to IPv4.
- **Actionable Receipt Output:** Flag mismatched IPv6 DNS without a `::/0` route (advise fixing router RA/DHCPv6 settings) and note `OPT-21` (Cloudflare/Quad9 DoH with UDP fallback) if plaintext ISP DNS is in use.

### 4.4 `CONFIRMED MYTH / UNSAFE (TIER 3)` — DNS & IPv6 Tweaks

- **Disabling IPv6 (`DisabledComponents = 0xFF` or unbinding `ms_tcpip6`):** **UNSAFE** (reaffirmed from v2.0). Breaks Win11 core components, Xbox Live/matchmaking dual-stack paths, and Happy Eyeballs fast-pathing.
- **Setting `MaxNegativeCacheTtl = 0` or `MaxCacheTtl` overrides:** **UNSAFE / COUNTERPRODUCTIVE.** `MaxNegativeCacheTtl = 0` forces Windows to repeatedly re-query every NXDOMAIN lookup (including blocked ad/telemetry hosts), increasing DNS latency and `dnscache` CPU wakeups.

---

## Summary of Recommended v3.0 Deltas

1. **Tier 1 (`MISSING TIER 1`):**
   - Expand **`NET-04`** INF keyword list with `EEELinkAdvertisement`, `EnableGreenEthernet`, `AutoDisableGigabit`, `GigaLite`, and `DMACoalescing` (`= 0`, `ValidRegistryValues`-verified).
   - Expand **`NET-01`** with repair-only `ScalingHeuristics = Disabled` and `NonSackRttResiliency = Disabled`.
2. **Tier 2A (`MISSING TIER 2A`):**
   - Add Desktop non-S0ix Ethernet `*SelectiveSuspend`/`SelectiveSuspend = 0` and `ReduceSpeedOnPowerDown = 0` (alongside `HW-11`).
   - Expand **`HW-12`** Desktop non-S0ix Wi-Fi with `ThroughputBoosterEnabled = 0` (`ThroughputBooster = 0`).
3. **Tier 2B (`MISSING TIER 2B (OPT-IN)`):**
   - Expand **`OPT-19`** with `AdaptiveIFS = 0`, `WaitAutoNegComplete = 0`, and WoL keywords (`*WakeOnMagicPacket`, `*WakeOnPattern`, `*ModernStandbyWoLMagicPacket = 0`, explicit WoL warning).
   - Add optional Wi-Fi 6E/7 `RoamingPreferredBandType` selector (strictly Opt-In, `ValidRegistryValues`-validated).
4. **Read-Only Advisories (`NEW READ-ONLY ADVISORY`):**
   - Add **`ADV-19`** (2.5GbE Intel I225/I226 & Realtek RTL8125 Event ID 27 health check), **`ADV-20`** (Router Bufferbloat / SQM `CAKE` advisory), and **`ADV-21`** (Win11 24H2/25H2 IPv6/DNS Happy Eyeballs mismatch audit).

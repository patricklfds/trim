# trim v5.0 — Full-Coverage Frontier Research Synthesis (Zero Hard Tradeoffs)

Synthesized from 5 parallel research reports (`v5-01` through `v5-05`), audited against `trim` v4.0.0 (195 tweaks, 42 advisories) with cross-agent overlaps deduplicated.

## Source Reports
1. [v5-01-cpu-gpu-memory.md](v5-01-cpu-gpu-memory.md) — CPU (3-tier Hybrid / X3D), GPU Driver/Display/ACM/Mixed-Hz, Memory & Paging
2. [v5-02-input-audio-dpc.md](v5-02-input-audio-dpc.md) — Input, USB xHCI Topology, Audio Subsystem, OEM APOs & DPC/ISR
3. [v5-03-network-dns-latency.md](v5-03-network-dns-latency.md) — Ethernet MSI-X/RSS/Rings, Pure-.NET DNS RTT Benchmark, Bufferbloat & VPN Leaks
4. [v5-04-boot-bloat-hygiene.md](v5-04-boot-bloat-hygiene.md) — Boot Culprits (Event 100–103), OEM/RGB Bloatware Tax, BIOS `0x12F`/Chipset & Cleanup
5. [v5-05-privacy-security-ux.md](v5-05-privacy-security-ux.md) — Firefox/Chrome/Brave Policies, CIS L1 PrintNightmare/Auth, Explorer NAS & Win11 UX

---

## Deduplicated Candidate Counts (Zero Duplication vs v4.0.0)

| Tier | CPU/GPU/Mem | Input/Audio/DPC | Network/DNS | Boot/Bloat/Hygiene | Privacy/Sec/UX | **Deduplicated Total** |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: |
| **Tier 1 (Universal Auto, Zero Tradeoff)** | 1 (`MNT-04`) | 2 (`INP-05`, `AUD-02`) | 2 (`NET-08`, `NET-09`) | 1 (`PRV-21`) | 5 (`SEC-09..11`, `EDG-04`, `SHL-06`) | **11** |
| **Tier 2A (Gated Auto, Zero Tradeoff)** | 3 (`V5-CPU-01/02`, `MEM-05`) | 1 (`HW-05B`) | 3 (`HW-ETH-02..04`) | 1 (`PRV-2A-06`) | 1 (`SEC-2A-03`) | **9** |
| **Tier 2B (Explicit Opt-In)** | 4 | 3 | 5 | 3 *(excl. `OPT-30` dup)* | 8 | **23** |
| **Zero-Write Advisories + `--bench`** | 5 | 6 | 4 + DNS RTT bench | 6 + `ADV-11` fix | 4 | **25 + 1 bench + 1 fix** |
| **Rejected Myths/Hazards Documented** | 12 | 10 | 10 | 10 | 10 | **52** |

*(Cross-agent overlaps removed: `HYG-2A-01` merged into `MNT-04`, `OPT-HYG-02` already exists as `OPT-30`, X3D chipset advisory unified, OEM Audio APO overlap split cleanly between OEM RGB/DPC and Audio FX.)*

---

## 1. Highest-ROI Tier 1 Additions (11 Tweaks — 100% Zero Hard Tradeoff)

- **Self-Healing Repairs (4 tweaks):**
  - `INP-05`: Repair dangerously low `MouseDataQueueSize` / `KeyboardDataQueueSize` (`< 20 -> 100`) set by "FPS boost" scripts (fixes 4k/8k Hz mouse drops).
  - `AUD-02`: Repair disabled `MMCSS` service (`Disabled -> Automatic`) broken by debloaters (restores WASAPI real-time audio scheduling).
  - `NET-08`: Auto-repair broken NCSI Active Probing (`EnableActiveProbing=0` / `NoActiveProbe=1`, non-MDM) restoring Win11 captive portals, Store, and Office activation.
  - `NET-09`: Auto-repair adapter-level disabled RSS and disabled TCP/UDP IPv4 Checksum Offloads (hard NDIS prerequisite for hardware RSS).
- **CIS L1 Security & Auth Hardening (3 tweaks):**
  - `SEC-09`: PrintNightmare defense (`RestrictDriverInstallationToAdministrators = 1`).
  - `SEC-10`: LSA/SMB null-session, blank-password & `NoLMHash = 1` hardening.
  - `SEC-11`: Block WinRM cleartext Basic auth (`AllowBasic = 0`).
- **Storage, Shell & Privacy Hygiene (4 tweaks):**
  - `MNT-04`: Signature-verified (>14d, active-installer guarded) cleanup of unpacked `C:\NVIDIA\DisplayDriver\*` and `C:\AMD\*` setup folders (reclaims 2–15+ GB; hard-excludes `NVIDIA Corporation\Installer2` and `C:\Intel`).
  - `SHL-06`: `NoRemoteRecursiveEvents = 1` (eliminates SMB/NAS Explorer freezes and flicker with zero local or visual tradeoff).
  - `EDG-04`: Edge `ComposeInlineEnabled = 0` + `TabServicesEnabled = 0`.
  - `PRV-21`: Disable WinGet CLI telemetry via interactive-user `settings.json` (`telemetry.disable = true`).

---

## 2. Highest-ROI Tier 2A Additions (9 Hardware/Context-Gated Auto Tweaks — Zero Tradeoff)

- **CPU & Memory Topology Parity (3 tweaks):**
  - `V5-CPU-01`: 3-tier Intel Meteor/Arrow/Lunar Lake AC `PERFEPP2 = 0` (`EfficiencyClassCount >= 3`, closes gap in `V3-CPU-01`).
  - `V5-CPU-02`: Repair disabled `amd3dvcacheSvc` on AMD Dual-CCD X3D systems.
  - `MEM-05`: Repair disabled `MMAgent` `MemoryCompression` strictly on `<= 16 GB` RAM rigs (prevents pagefile thrashing; never touches `>= 32 GB` / `OPT-06`).
- **Physical Ethernet Latency Depth (3 tweaks):**
  - `HW-ETH-02`: Enable PCIe Ethernet NIC MSI/MSI-X Mode (eliminates shared INTx IRQ DPC spikes; mirrors `GPU-06`, zero live link drop).
  - `HW-ETH-03`: Scale single-queue Intel I225/I226 & Realtek RTL8125/8126 Ethernet RSS (`NumberOfReceiveQueues = 1 -> min(4, Max, PhysicalCores/2)`), moving network DPCs off Core 0.
  - `HW-ETH-04`: Raise undersized Ethernet RX/TX ring buffers (`< 512 -> 512`, validated against adapter `ValidRegistryValues`).
- **Desktop USB, Security & App Privacy (3 tweaks):**
  - `HW-05B`: Extend desktop USB/HID power-saving suppression (`SelectiveSuspendOn`, `AllowIdleIrpInD3` on `USB\VID_*`/`HID\VID_*`, excluding BT/USB4/TBT) + fix missing WDF verification in `HW-05.Verify`.
  - `SEC-2A-03`: Block inbound Print Spooler Remote RPC (`RegisterSpoolerRemoteRpcEndPoint = 2`), strictly gated to PCs with **zero** locally shared printers.
  - `PRV-2A-06`: Adobe Acrobat/Reader official `FeatureLockDown\bUsageMeasurement = 0` (gated to installed Adobe, preserves updates/licensing).

---

## 3. High-Impact `--bench` Upgrade, Bug Fix & Zero-Write Advisories

- **`--bench` Zero-Binary Raw UDP DNS RTT Benchmark (`Measure-WinOptDnsUdpRtt`):** Pure PS 5.1 `.NET UdpClient` + `Stopwatch` sending a 29-byte RFC 1035 query directly to UDP/53 (bypassing `Dnscache`), comparing Active DNS vs Cloudflare (`1.1.1.1`), Google (`8.8.8.8`), and Quad9 (`9.9.9.9`) in `<1s`.
- **`ADV-11` Bug Fix:** Filter `Explorer\StartupApproved\Run` (`REG_BINARY` byte 0 odd = disabled) so `ADV-11` stops counting already-disabled startup apps, plus include `Run32`, `StartupFolder`, and UWP `StartupTask`.
- **High-Signal New Advisories:**
  - **Boot Culprits (`Diagnostics-Performance` Event 100/101/102/103):** Locale-independent XML `<Data Name="...">` attribution of exact drivers/apps/services slowing boot.
  - **OEM / RGB / DPC Bloatware Tax:** Detects Armoury Crate, iCUE, Razer Synapse, MSI Center, Gigabyte GCC, Nahimic/A-Volute, Killer Control Center, Overwolf, Norton/McAfee with lightweight replacement hints (never force-uninstalls).
  - **BIOS Age + Intel 13th/14th Gen `0x12F` Microcode Guard & AMD/Intel Chipset Audit:** Flags desktop Intel 13th/14th Gen on pre-May 2025 BIOS as `WARN`.
  - **USB xHCI High-Polling-Rate Topology + 14-Day USB Reset Triage:** Traces mouse `DEVPKEY_Device_Parent` to `USB\ROOT_HUB30` -> `PCI\VEN_*` xHCI to warn on shared hubs/controllers.
  - **Audio Subsystem Health:** OEM Audio APOs (`Nahimic`/`Waves`/`SonicStudio`/`DTS`), Bluetooth HFP mono trap, and active `MMDevices\Audio\Render` sample-rate (`>=192 kHz` or `<44.1 kHz`) + WASAPI Exclusive Mode audit.
  - **Display & Storage Depth:** Secondary NVMe DirectStorage BypassIO check, multi-monitor mixed-Hz DWM / Win11 ACM audit, `DriverStore` bloat & VC++ `v14` runtime check, Discord `settings.json` HW-accel & Steam `steamwebhelper` audit, Router SQM CAKE/`fq_codel` bufferbloat & VPN SMHNR DNS leak advisory, Win11 24H2/25H2 Wi-Fi 7 MLO readiness, and extended ISR (`PercentInterruptTime >= 10%`) / shared PCIe IRQ / `MouseSensitivity != 10` hygiene.

---

## 4. Clean Tier 2B Opt-Ins (23 Explicit Tradeoff Tweaks)
- **Browsers Beyond Edge:** `OPT-BRW-01` (Firefox official enterprise telemetry/Pocket/AI policy), `OPT-BRW-02` (Chrome ~2–4 GB Gemini Nano block & Privacy Sandbox off), `OPT-BRW-03` (Brave Leo/Rewards/Wallet/VPN debloat), `OPT-MEM-01/02` (Chrome/Brave Memory Saver & Edge RAM cap).
- **Input, Audio & Display:** `OPT-INP-01` (Fastest keyboard repeat rate `31`), `OPT-INP-02` (Disable USB mouse phantom sleep wake), `OPT-AUD-01` (Lock BT headsets to A2DP Stereo, disables BT mic), `OPT-GPU-01` (Disable Win11 ACM per-monitor).
- **Network Competitive & VPN:** `OPT-NET-04` (SMHNR VPN DNS leak block `DisableSmartNameResolution=1`), `OPT-NET-05` (Flow Control off), `OPT-NET-06` (Interrupt Moderation Low on >=2.5GbE / Off on <=1GbE), `OPT-NET-07` (`EnableMDNS=0`), `OPT-NET-08` (LSOv2 troubleshooting).
- **Win11 UX, Startup & Privacy:** `OPT-UX-01` (Win11 Classic Right-Click Context Menu), `OPT-UX-02` (Taskbar declutter), `OPT-UX-03` (NAS thumbnail disable), `OPT-BOOT-01` (Non-destructive `StartupApproved` launcher silencer for Steam/Discord/Spotify/Epic), `OPT-PRV-08` (Phone Link/Start Companion off), `OPT-PRV-09` (OneDrive `KFMBlockOptIn=1`), `OPT-HYG-01` (NVIDIA `Installer2` >14d cleanup).

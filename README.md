<div align="center">

# trim

**Hardware-aware Windows 10 & 11 tuning engine for performance, privacy, stability, security hygiene, and diagnostics.**

[![CI](https://img.shields.io/github/actions/workflow/status/patricklfds/trim/ci.yml?branch=main&style=flat-square&label=CI)](https://github.com/patricklfds/trim/actions)
[![Version](https://img.shields.io/badge/version-5.1.0-111827?style=flat-square)](https://github.com/patricklfds/trim)
[![Platform](https://img.shields.io/badge/Windows-10%20%7C%2011-0ea5e9?style=flat-square)](#quick-start)
[![License: MIT](https://img.shields.io/badge/license-MIT-4b5563?style=flat-square)](LICENSE)

[Quick Start](#quick-start) · [What It Covers](#what-it-covers) · [Modes & CLI](#modes--cli) · [Safety Boundary](#safety-boundary) · [Build & Test](#build--test)

</div>

---

## Quick Start

Open **Terminal (Admin)** or **Windows PowerShell (Admin)** *(Right-click Start > Terminal (Admin))*, paste, and press **Enter**:

```powershell
irm https://raw.githubusercontent.com/patricklfds/trim/main/dist/trim.ps1 | iex
```

`trim` probes your CPU, GPU, storage, power topology, and anti-cheats first, then **pauses before writing anything**:

```text
  trim  v5.1.0                                                     [ LIVE ]
  --------------------------------------------------------------------------
  system     Windows 11 Home (26300) / 12th Gen Intel Core i7-12700H (14C Hybrid)
  hardware   31.7 GB RAM / S0ix Laptop (AC) / vgc protected
  --------------------------------------------------------------------------

  +  Hardware & safety probe                                           142 ms

  Ready to evaluate 167 safe optimizations (100% reversible, zero hard tradeoffs).
  [Enter] Optimize  [D] Dry-Run  [C] Drift  [B] Bench  [G] GUI  [R] Revert  [Q] Cancel
```

Press **`[B]`** at any time for a local telemetry & raw UDP DNS latency snapshot:

```text
  processes  210 procs / 3286 threads / 99564 handles
  memory     15.92 / 31.75 GB
  network    Gateway 192.168.15.1 avg 2.2ms, jitter 0.4ms
  dns rtt    Active(192.168.15.1) 9.2ms | 1.1.1.1 8.9ms | 8.8.8.8 10.3ms | 9.9.9.9 5.0ms
```

---

## Why `trim`?

Most Windows optimizers either apply blind desktop hacks to laptops and hybrid CPUs, or strip core OS components until Windows Update, Defender, or anti-cheats break. `trim` is built around **hardware-aware predicates**, **zero hard tradeoffs in default auto-apply**, **read-back verification**, and **transactional 1-key revert**.

| Capability | `trim` | WinUtil | Win11Debloat | AtlasOS / ReviOS |
| :--- | :---: | :---: | :---: | :---: |
| Single PowerShell one-liner (zero install) | **Yes** | Yes | Yes | No (ISO / playbook) |
| Hardware-aware (Intel 2/3-tier Hybrid, AMD X3D, S0ix laptops) | **Yes** | Partial | No | Partial |
| Keeps Defender, Windows Update & all kernel anti-cheats intact | **Yes** | Optional | Yes | No (strips core OS) |
| Per-tweak read-back `Verify` + WAL auto-rollback | **Yes** | No | No | No |
| One-key exact baseline revert (`[R]` / `-Revert`) | **Yes** | Partial | Partial | No |
| Windows Update drift detector (`[C]` / `-Check` / `-Repair`) | **Yes** | No | No | No |
| Built-in Event Viewer, SMART, thermal, boot & DNS diagnostics | **Yes** | No | No | No |

---

## What It Covers

**233 audited tweaks** (**167 automatic** with zero hard tradeoffs + **66 explicit opt-ins**) and **54 read-only diagnostics**, verified against Win10 22H2 and Win11 24H2/25H2:

- **Performance, Input & Frame Pacing:** Closes Win11 `Balanced` Best Performance overlay gaps (`PERFBOOSTPOL`, `PERFCHECK`, `LATENCYHINTUNPARK`, `LATENCYHINTEPP`, 2-tier and 3-tier Hybrid `PERFEPP`/`PERFEPP1`/`PERFEPP2`), Game Mode, Flip Model Windowed Optimizations, VRR, discrete GPU & PCIe Ethernet MSI/MSI-X mode, single-queue 2.5GbE RSS scaling off Core 0, Game DVR off (X3D-safe), Wi-Fi RSC off, Ethernet EEE/DMA off, and desktop USB/HID/audio/NVMe idle wake-lag fixes.
- **Privacy, Telemetry & Win11 24H2/25H2 AI:** CIS Level 1 privacy policies, official ADMX blocks for Recall, Click to Do, Settings AI Agent, 25H2 MCP Agent Connectors, Copilot, Notepad AI, and Paint GenAI (preserving Remove Background), Start/Bing/Spotlight UI ads off (preserving Lock Screen wallpapers), Edge 138+ AI/privacy/Sleeping Tabs policies, gated AMD/Intel/NVIDIA/Office/Adobe/WinGet/Dev-CLI telemetry, 25+ scheduled tasks, ETW AutoLoggers, allowlisted AppX debloat, LLMNR/Wi-Fi Sense/6to4/ISATAP off (preserving Teredo), RFC 8981 IPv6 privacy, and automatic DNS-over-HTTPS when your DNS supports DoH.
- **System Stability & Self-Healing:** Disables Fast Startup (keeping Hibernate intact), WPBT, Fault Tolerant Heap (`FTH`), and ARSO. Automatically repairs damage left by bad third-party scripts: disabled Pagefile, `MemoryCompression` on `<=16 GB` rigs, `ClearPageFileAtShutdown`, harmful kernel memory myths (`DisablePagingExecutive`, `LargeSystemCache`), disabled `AutoRestartShell`, GPU `TdrLevel`, BSOD dump locks, NTFS online self-healing, `StartComponentCleanup`, `VSS`/`swprv`, `MMCSS`, NCSI Active Probing, NIC RSS/Checksum offloads, undersized `MouseDataQueueSize`, and Dual-CCD X3D `amd3dvcacheSvc`.
- **Safe Security Hygiene:** CIS Level 1 removable-media AutoRun/AutoPlay block, PrintNightmare admin-only driver install, inbound Print Spooler Remote RPC block (when zero printers are shared), WDigest cleartext block, inbound SMBv1 Server off, SMB null-session & `NoLMHash` hardening, WinRM Basic auth off, Mark-of-the-Web repair, Lock Screen Camera off (keeping Windows Hello), and anonymous SAM restriction. Zero FPS or UX penalty.
- **Storage Longevity & Laptop Efficiency:** COM-based Windows Search exclusions for Steam, Epic, Riot, and Xbox game libraries, SSD TRIM & `ScheduledDefrag` repair, NTFS LastAccess, non-system 8.3 names, SSD-only `ReadyBoot` ETW disable, Delivery Optimization P2P off (Home & Pro), safe Temp/WER/DO cache, stale crash dump (>30d), and signature-verified unpacked `C:\NVIDIA` & `C:\AMD` (>14d) cleanup, Explorer SMB/NAS freeze fix (`NoRemoteRecursiveEvents`), and zero-tradeoff S0ix Disconnected Standby ("backpack oven" fix).
- **54 Read-Only Diagnostics (`ADV-01`..`ADV-54`), Before/After `--bench` Delta & `[F]` Quick-Fix:** Zero-write detection for stock JEDEC RAM (XMP/EXPO off), single-channel RAM, ReBAR off, per-display refresh rates & mixed-Hz multi-monitor setups, NVMe/SSD SMART wear/temp/errors, primary & secondary DirectStorage BypassIO blockers, 14-day WHEA/TDR/KP41/BugCheck/NTFS-55/USB-reset triage, CPU Event 37 + NVIDIA/AMD/Intel GPU thermal & reset audits, slow-boot culprits (Event 100-103), OEM/RGB DPC bloatware, BIOS age + Intel 13th/14th Gen `0x12F` microcode, battery wear/cycles + OEM 80% charge-cap guidance, S0ix wake-storms, Audio APOs & sample rates, VPN SMHNR DNS leaks, and Defender/SmartScreen/BitLocker/Secure Boot/TPM 2.0/LSA/HVCI posture. Auto-saves a pre-trim benchmark baseline for Before/After `--bench` diffs and offers `[F]` in the interactive footer to apply matched advisory opt-ins in one step.

---

## Modes & CLI

<details>
<summary><b>Interactive keys, scripted CLI flags & opt-in catalog highlights</b></summary>

### Interactive Pre-Flight Keys
| Key | Action |
| :--- | :--- |
| `Enter` / `Y` | Apply all eligible Tier 1 and hardware-gated Tier 2A tweaks (zero hard tradeoffs) |
| `D` | Zero-write Dry-Run preview of every planned action and hardware guard |
| `C` | Check for Windows Update drift against your saved `manifest.json` |
| `B` | Local telemetry, gateway jitter & raw UDP DNS RTT benchmark (`Active` vs `1.1.1.1` / `8.8.8.8` / `9.9.9.9`) |
| `G` | Open dark WPF GUI to pick optional Tier 2B opt-in tweaks |
| `R` | Restore your exact pre-`trim` baseline in reverse order |
| `Q` / `Esc` | Exit with zero changes |

### Scripted CLI Usage
```powershell
# Zero-write preview
& ([scriptblock]::Create((irm 'https://raw.githubusercontent.com/patricklfds/trim/main/dist/trim.ps1'))) -DryRun -Yes

# Local telemetry & DNS RTT benchmark
& ([scriptblock]::Create((irm 'https://raw.githubusercontent.com/patricklfds/trim/main/dist/trim.ps1'))) -Bench -Yes

# Check and repair Windows Update drift
& ([scriptblock]::Create((irm 'https://raw.githubusercontent.com/patricklfds/trim/main/dist/trim.ps1'))) -Check
& ([scriptblock]::Create((irm 'https://raw.githubusercontent.com/patricklfds/trim/main/dist/trim.ps1'))) -Repair

# Extended laptop battery suite (DC-only boost/EPP/Wi-Fi/dim/hibernate-after-30m, 0% AC impact)
& ([scriptblock]::Create((irm 'https://raw.githubusercontent.com/patricklfds/trim/main/dist/trim.ps1'))) -LaptopDc

# Opt-in examples (Win11 Classic Context Menu, Firefox/Chrome/Brave policies, VPN SMHNR, launcher auto-start)
& ([scriptblock]::Create((irm 'https://raw.githubusercontent.com/patricklfds/trim/main/dist/trim.ps1'))) -OptIn OPT-UX-01,OPT-BRW-01,OPT-NET-10,OPT-BOOT-01

# Full exact revert
& ([scriptblock]::Create((irm 'https://raw.githubusercontent.com/patricklfds/trim/main/dist/trim.ps1'))) -Revert
```

</details>

---

## Safety Boundary

The following are **permanently excluded** by design and enforced by automated Gate 1 lints in [build.ps1](build.ps1):

- **Security & Updates:** Never disables Microsoft Defender, Tamper Protection, SmartScreen, Firewall, UAC (`EnableLUA`), Vulnerable Driver Blocklist, or Windows Update (`wuauserv`, `UsoSvc`, `BITS`, `DoSvc`, `WaaSMedicSvc`).
- **Anti-Cheats & Firmware:** Never modifies Secure Boot, TPM 2.0, VBS/HVCI, IOMMU, or `bcdedit` entries. Compatible with **Riot Vanguard**, **FACEIT AC**, **Easy Anti-Cheat**, **BattlEye**, **Ricochet**, and **EA Javelin**.
- **Core OS & Apps:** Hard allowlist protects Microsoft Store, `winget`, WebView2, `SecHealthUI`, `Microsoft.GetHelp` (Troubleshooters), `Microsoft.BingSearch` (Start Search), `Microsoft.ZuneMusic`, media codecs, Xbox Gaming Services, and Xbox Game Bar.
- **Rejected Myths & Hazards:** Never disables Pagefile, write-cache buffer flushing, CPU C-states (`IDLEDISABLE`), or TCP Auto-Tuning; never applies HPET/`bcdedit` writes, `fsutil memoryusage 2`, `bbr2`, `GlobalUserDisabled = 1`, Win11 consumer "Native NVMe" registry hacks, `MouseDataQueueSize` reductions, `NVIDIA\Installer2` deletion, or `HDAudBus` forced MSI.

### Transactional Rollback & Post-Flight Verification
1. Creates a pre-flight **System Restore Point** (with crash-safe frequency-sentinel recovery).
2. Records a first-touch, append-only baseline (`%ProgramData%\trim\snapshots\baseline-initial.json`) and logs every step to an `AutoFlush` Write-Ahead Log (`journal.jsonl`).
3. Runs per-tweak read-back `Verify`. Any error or mismatch automatically reverts that tweak (`FAILED_AUTO_ROLLED_BACK`).
4. Runs a **6-point post-flight health check** comparing Network/DNS, Security/UAC, Windows Update, GPU/Audio/NIC PnP errors, Store/Game Bar, and Rollback integrity, and saves a full receipt to `%ProgramData%\trim\reports\latest.txt`.

---

## Build & Test

`dist/trim.ps1` is bundled from modular PowerShell 5.1 source files under `src/` with zero minification, zero external binaries, and full AMSI hygiene:

```powershell
# Compile src/00..07*.ps1 -> dist/trim.ps1 and run Gate 1 AST, encoding, safety & AMSI lints
.\build.ps1

# Run all 65 unit, sandbox rollback, and 7-fixture mock-hardware matrix tests
.\tests\Run-Tests.ps1
```

<details>
<summary><b>Repository layout</b></summary>

- `src/`: Modular PowerShell 5.1 source (`00-Header.ps1` through `07-UI-And-Main.ps1`)
- `dist/trim.ps1`: Compiled single-file release artifact (UTF-8 no-BOM, CRLF)
- `build.ps1`: Bundler + Gate 1 AST, encoding, safety-boundary & AMSI lints
- `tests/Run-Tests.ps1`: Gate 2 & 3 automated unit, sandbox rollback & 7-fixture hardware matrix tests (65 assertions)
- `.github/workflows/ci.yml`: Automated 4-gate Windows CI workflow
- `research/`: Full v1-v5 engineering research, tweak catalogs, and adversarial QA audits

</details>

---

## License

MIT. See [LICENSE](LICENSE).

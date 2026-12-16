<div align="center">

# trim

**One-line, hardware-aware Windows 10 & 11 optimizer for low latency, stability, and background silence.**

Zero external binaries · Plain-text auditable · Anti-cheat safe · 100% reversible

[![Version](https://img.shields.io/badge/version-5.0.0-111827?style=flat-square)](https://github.com/patricklfds/trim)
[![CI](https://img.shields.io/github/actions/workflow/status/patricklfds/trim/ci.yml?branch=main&style=flat-square&label=CI)](https://github.com/patricklfds/trim/actions/workflows/ci.yml)
[![Platform](https://img.shields.io/badge/platform-Windows%2010%20%7C%2011-0ea5e9?style=flat-square)](#quick-start)
[![PowerShell](https://img.shields.io/badge/PowerShell-5.1%2B-2563eb?style=flat-square)](#quick-start)
[![Safety](https://img.shields.io/badge/anti--cheat-Vanguard%20%7C%20FACEIT%20%7C%20EAC-16a34a?style=flat-square)](#hard-safety-boundary)
[![License: MIT](https://img.shields.io/badge/license-MIT-4b5563?style=flat-square)](LICENSE)

</div>

---

## Quick start

Open **Terminal (Admin)** or **Windows PowerShell (Admin)** *(Right-click Start → Terminal (Admin))*, paste, and press **Enter**:

```powershell
irm https://raw.githubusercontent.com/patricklfds/trim/main/dist/trim.ps1 | iex
```

`trim` probes your hardware first and **pauses before making any changes**:

```text
  trim  v5.0.0                                                     [ LIVE ]
  ──────────────────────────────────────────────────────────────────────────
  system     Windows 11 Home (26300) · 12th Gen Intel Core i7-12700H (14C Hybrid)
  hardware   31.7 GB RAM · S0ix Laptop (AC) · vgk, vgc protected
  ──────────────────────────────────────────────────────────────────────────

  ✓  Hardware & safety probe                                         142 ms

  Ready to evaluate 168 safe optimizations (100% reversible, zero hard tradeoffs).
  [Enter] Optimize  [D] Dry-Run  [C] Drift  [B] Bench  [G] GUI  [R] Revert  [Q] Cancel
```

After completion, you receive an aligned executive summary, a 6-point post-flight health scorecard, read-only BIOS/hardware/Event Viewer advisories, and a saved receipt at `%ProgramData%\trim\reports\latest.txt`.

```text
  ╭────────────────────────────────────────────────────────────────────────╮
  │   APPLIED          OPTIMAL          GUARDED          ROLLED BACK       │
  │   58               25               24               0                 │
  ╰────────────────────────────────────────────────────────────────────────╯

  POST-FLIGHT HEALTH
    ✓ Network & DNS       ✓ Security & UAC      ✓ Windows Update
    ✓ GPU/Audio/NIC PnP   ✓ Store & Game Bar    ✓ Rollback & Restore
```

---

## Why `trim`?

Most Windows optimizers fall into two traps: static tweak lists that apply dangerous desktop hacks to laptops/hybrid CPUs, or invasive OS strippers that break Defender, Windows Update, and kernel anti-cheats. `trim` is built around **hardware-aware predicates**, **first-principles verification**, and **transactional rollback**.

| Capability | `trim` | WinUtil | Win11Debloat | AtlasOS / ReviOS |
| :--- | :---: | :---: | :---: | :---: |
| Single PowerShell one-liner (zero install) | **Yes** | Yes | Yes | No (ISO / playbook) |
| Hardware-aware (Intel Hybrid, AMD X3D, S0ix laptops) | **Yes** | Partial | No | Partial |
| Keeps Defender, Windows Update & all anti-cheats intact | **Yes** | Optional | Yes | No (strips core OS) |
| Per-tweak read-back `Verify` + WAL auto-rollback | **Yes** | No | No | No |
| One-key exact baseline revert (`[R]` / `-Revert`) | **Yes** | Partial | Partial | No |
| Windows Update drift detector (`[C]` / `-Check`) | **Yes** | No | No | No |
| Built-in Event Viewer, thermal & BIOS advisories | **Yes** | No | No | No |

---

## What `trim` v5.0 optimizes

Every single tweak in `trim` passed a line-by-line adversarial QA audit requiring **zero bugs**, **100% safety**, **strictly positive (`> 0`) impact**, and **zero hard tradeoffs** in the default auto-apply tiers.

- **CPU, Scheduler & Power:** Closes Windows 11 `Balanced` Best Performance overlay gaps (`PERFBOOSTPOL=100`, `PERFCHECK=15`, topology-aware `LATENCYHINTUNPARK` across 2-tier and 3-tier Hybrid CPUs, AC-only `LATENCYHINTEPP=0`, and desktop `PERFEPP`/`PERFEPP1=0`), enables Game Mode, repairs disabled boost/idle states, disables Fast Startup (keeping Hibernate intact), WPBT, and Fault Tolerant Heap (`FTH`). Automatically protects Intel Thread Director, AMD Dual-CCD X3D core parking, and S0ix laptops.
- **GPU, Display, Audio & Input:** Disables Game DVR background capture (X3D-safe), enables VRR and Win11 Windowed Game Optimizations (token-preserving), enables discrete GPU MSI mode, repairs disabled AMD UMD Shader Cache, disables communications audio ducking, suppresses accessibility shortcut popups (skipping active accessibility users), and disables desktop USB/audio/Bluetooth idle wake-lag.
- **System Stability & Self-Healing:** Repairs harmful third-party kernel memory/shell myths (`DisablePagingExecutive`, `LargeSystemCache`, `IoPageLockLimit`, `AlwaysUnloadDll`), repairs disabled `AutoRestartShell`, GPU `TdrLevel`, BSOD crash dump locks, NTFS online self-healing, `StartComponentCleanup` (`WinSxS`), and disabled `VSS`/`swprv` System Restore services.
- **Storage Longevity, Memory & Search:** Auto-discovers Steam, Epic, Riot, and Xbox game libraries and excludes them from Windows Search via COM (`ISearchCrawlScopeManager`). Verifies TRIM & `ScheduledDefrag`, fixes NTFS LastAccess, sets non-system 8.3 short names, disables HDD-era `ReadyBoot` circular boot-trace writes on SSD/NVMe, repairs disabled disk write caching (preserving buffer flushing), stops Delivery Optimization P2P (Home & Pro), and cleans expired Temp/WER/DO cache and stale `>30d` crash dumps.
- **Network Performance & Privacy:** Enforces healthy TCP (`CUBIC`, RSS, Normal Auto-Tuning, repairs `bbr2`), repairs `EnablePMTUDiscovery`, disables Wi-Fi RSC and Ethernet energy-saving/2.5GbE DMA keywords, disables deprecated LLMNR, Wi-Fi Sense, and obsolete 6to4/ISATAP tunnels (preserving Teredo for Xbox Live), enforces RFC 8981 IPv6 privacy extensions and CIS L1 TCP/IP anti-spoofing, and auto-enables DNS-over-HTTPS (with fallback) when your active DNS already supports DoH.
- **Debloat, Privacy & Win11 24H2/25H2 AI:** Removes 8 allowlist-guarded Microsoft bloat stubs, applies CIS L1 & official ADMX policies for Telemetry, Recall (`AllowRecallExport=0`), Click to Do, Settings AI Agent, 25H2 MCP Agent Connectors, Copilot, Notepad AI, Paint GenAI, Spotlight UI ads (preserving Lock Screen wallpapers), Edge 138+ AI/privacy/Sleeping Tabs policies, gated AMD/Intel/NVIDIA/Office/Dev-CLI telemetry, 25+ verified telemetry tasks, and surgical background RAM blocks (`WebExperience`, `GameAssist`).
- **Safe Security Hygiene & Zero-Tradeoff Laptop Efficiency:** Hardens removable-media AutoRun/AutoPlay (CIS L1), blocks WDigest cleartext credential caching, disables inbound SMBv1 Server, repairs Mark-of-the-Web, disables Lock Screen Camera (keeping Windows Hello), restricts anonymous SAM enumeration, stops S0ix "backpack oven" sleep drain (`EFF-DC-01`), and pauses battery wallpaper slideshows (`EFF-DC-08`) with zero active performance tradeoff. Optional battery-extension tuning (`EFF-DC-02/03/05/07/09`, `OPT-EFF-01/02/04`) is cleanly isolated under `-LaptopDc`.

<details>
<summary><b>View interactive modes, CLI flags & read-only advisories</b></summary>

### Interactive keys (pre-flight prompt)
| Key | Action |
| :--- | :--- |
| `Enter` / `Y` | Apply all eligible Tier 1 and hardware-gated Tier 2A tweaks |
| `D` | Zero-write Dry-Run preview of every planned action and hardware guard |
| `C` | Check for Windows Update drift against your saved `manifest.json` |
| `B` | Local telemetry snapshot (processes, threads, handles, memory, Cold/Fast boot, gateway RTT & jitter) |
| `G` | Open visual WPF GUI to select optional Tier 2B opt-in tweaks |
| `R` | Restore your exact pre-`trim` baseline in reverse order |
| `Q` / `Esc` | Cancel with zero changes |

### Scripted CLI usage (passing parameters)
```powershell
# Zero-write preview
& ([scriptblock]::Create((irm 'https://raw.githubusercontent.com/patricklfds/trim/main/dist/trim.ps1'))) -DryRun -Yes

# Check and repair Windows Update drift
& ([scriptblock]::Create((irm 'https://raw.githubusercontent.com/patricklfds/trim/main/dist/trim.ps1'))) -Check
& ([scriptblock]::Create((irm 'https://raw.githubusercontent.com/patricklfds/trim/main/dist/trim.ps1'))) -Repair

# Apply Dual AC/DC laptop profile (AC perf + DC battery life + S0ix Disconnected Standby)
& ([scriptblock]::Create((irm 'https://raw.githubusercontent.com/patricklfds/trim/main/dist/trim.ps1'))) -LaptopDc

# Full revert
& ([scriptblock]::Create((irm 'https://raw.githubusercontent.com/patricklfds/trim/main/dist/trim.ps1'))) -Revert
```

### Built-in read-only advisories (zero writes)
`trim` also surfaces hardware, BIOS, and OS issues no script can safely auto-toggle:
- Desktop RAM running at stock JEDEC (XMP/EXPO/DOCP off) or single-channel DIMM configuration
- Resizable BAR disabled, high-refresh monitor stuck at `<=60 Hz`, or GPU driver `>180` days old
- NVIDIA thermal throttling (`nvidia-smi` CSV), elevated per-core DPC load, and write-cache buffer-flushing disabled warnings
- 14-day System Event Log triage (`WHEA-Logger` 17/18/19, `nvlddmkm` 153 / `Display` 4101 TDRs, `Kernel-Power` 41, Intel/Realtek Event ID 27 link drops)
- Laptop battery health/wear (`root\WMI` `BatteryStaticData`), `<15%` SSD free space, `C:` dirty volume bit, duplicate 32/64-bit `GameInput Service`, legacy global FSO disablement, conflicting game overlays (`>=3`), and enabled startup apps audit

</details>

---

## Hard safety boundary

`trim` is built to never break a PC. The following are **permanently excluded** by design and enforced by automated lints:

- **Security & Updates:** Never disables Windows Defender, Tamper Protection, SmartScreen, Firewall, UAC (`EnableLUA`), Vulnerable Driver Blocklist, or Windows Update (`wuauserv`, `UsoSvc`, `BITS`, `DoSvc`, `WaaSMedicSvc`).
- **Anti-Cheats & Firmware:** Never touches Secure Boot, TPM 2.0, VBS/HVCI, IOMMU, or `bcdedit` flags. 100% compatible with **Riot Vanguard**, **FACEIT AC**, **Easy Anti-Cheat**, **BattlEye**, **Ricochet**, and **EA Javelin**.
- **Core OS & Apps:** Hard allowlist protects Microsoft Store, `winget`, WebView2, `SecHealthUI`, `Microsoft.GetHelp` (Win11 Troubleshooters), `Microsoft.BingSearch` (Start Search), `Microsoft.ZuneMusic` (Media Player), media codecs, Xbox Gaming Services, and Xbox Game Bar.
- **Myths & Hazards Rejected:** Never disables Pagefile, write-cache buffer flushing, CPU C-states (`IDLEDISABLE`), or TCP Auto-Tuning; never applies HPET/`bcdedit` hacks, `fsutil memoryusage 2` (BSODs), `bbr2` (Win11 24H2/25H2 loopback stall), `GlobalUserDisabled = 1`, `MouseDataQueueSize` reductions, or `HDAudBus` forced MSI.

### Transactional safety & 100% reversibility

1. Creates a pre-flight **System Restore Point** (with a crash-safe sentinel for `SystemRestorePointCreationFrequency`).
2. Writes a first-touch, append-only baseline (`%ProgramData%\trim\snapshots\baseline-initial.json`) and logs every tweak to an `AutoFlush` Write-Ahead Log (`journal.jsonl`).
3. Runs read-back `Verify` after every tweak — any exception or mismatch automatically reverts that tweak (`FAILED_AUTO_ROLLED_BACK`).
4. Runs a **6-point post-flight health check** comparing before/after Network/DNS, Defender/UAC, Windows Update, PnP device errors, Store/Game Bar, and snapshot integrity.

---

## Building & testing from source

`dist/trim.ps1` is compiled from modular source files under `src/` with zero minification and full AMSI hygiene:

```powershell
# Bundle src/00..07*.ps1 -> dist/trim.ps1 and run Gate 1 static, safety-boundary & AMSI lints
.\build.ps1

# Run all 48 unit, sandbox rollback, and 7-fixture mock-hardware matrix tests
.\tests\Run-Tests.ps1
```

<details>
<summary><b>Repository layout</b></summary>

- `src/` — Modular PowerShell 5.1 source (`00-Header` through `07-UI-And-Main`)
- `dist/trim.ps1` — Compiled single-file release artifact (UTF-8 no-BOM, CRLF)
- `build.ps1` — Bundler + Gate 1 AST, encoding, safety-boundary & AMSI lints
- `tests/Run-Tests.ps1` — Gate 2 & 3 automated unit, sandbox rollback & 7-fixture hardware matrix tests
- `research/` — Full v1–v3 engineering research, tweak catalog, and adversarial safety audits

</details>

---

## License

MIT — see [LICENSE](LICENSE).

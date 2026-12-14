# trim

Single-file Windows 10 and 11 optimizer for maximum performance, low latency, stability, and background silence. Zero dependencies, plain-text auditable, hardware-aware, and 100% reversible.

## Quick start

**Option 1: One-click download (recommended)**
1. Download [`dist/trim.cmd`](dist/trim.cmd).
2. Double-click `trim.cmd` and approve UAC.
3. Review your detected hardware strip and press **Enter** to optimize (or **D** for a zero-write dry-run, **G** for GUI, **R** to revert).

**Option 2: PowerShell one-liner (bypasses Windows 11 24H2/25H2 Smart App Control MotW blocks)**
```powershell
irm https://raw.githubusercontent.com/patricklfds/trim/main/dist/trim.ps1 | iex
```

## What `trim` v2.0 does

- **CPU, Scheduler & Power:** Closes Windows 11 Best Performance Overlay gaps on `Balanced` (`PERFBOOSTPOL=100`, `PERFCHECK=15`, `LATENCYHINTUNPARK`, desktop `PERFEPP=0`), enables Game Mode, repairs disabled boost/idle states, disables Fast Startup (keeping Hibernate intact), WPBT, and Fault Tolerant Heap. Protects Intel Hybrid P/E cores, AMD Dual-CCD X3D parking, and S0ix laptops automatically.
- **GPU, Display, Audio & Input:** Disables Game DVR background capture (X3D-safe), enables VRR and Windowed Game Optimizations (token-preserving), enables discrete GPU MSI mode, repairs AMD UMD Shader Cache, disables communications audio ducking, suppresses accessibility shortcut popups (skipping active accessibility users), and disables wallpaper JPEG compression.
- **Storage, Memory & Search:** Auto-discovers Steam, Epic, Riot, and Xbox game libraries and excludes them from Windows Search via COM (`ISearchCrawlScopeManager`) while keeping Start Menu search instant. Verifies TRIM, NTFS LastAccess, non-system 8.3 short names, disk write caching (preserving buffer flushing), `ClearPageFileAtShutdown=0`, `PageCombining` repair, Delivery Optimization P2P off, and expired temp/WER cleanup.
- **Network:** Enforces healthy TCP baseline (`CUBIC`, RSS, Normal Auto-Tuning, repairs broken `bbr2`), repairs `EnablePMTUDiscovery`, disables Wi-Fi RSC (catching unsupported 6E/7 cards cleanly), sets AC Wi-Fi power to Max Performance, and disables Ethernet energy-saving INF keywords (preserving Wake-on-LAN and skipping active RDP).
- **Debloat, Privacy & 24H2/25H2 AI:** Removes 11 allowlist-guarded Microsoft bloat stubs, applies official ADMX/Group Policy keys for Telemetry (Insiders-safe), Recall, Click to Do, Settings AI Agent, Copilot, Notepad AI, Paint GenAI, Edge bloat/prelaunch/local GenAI models, 30+ verified telemetry/diagnostic tasks, surgical background RAM blocks (`WebExperience`, `GameAssist`), and safe service demotions.
- **Built-in Verification & Adaptive Modes:**
  - `trim.cmd --dry-run` — Zero-write preview of every planned tweak and hardware guard.
  - `trim.cmd --check` / `--repair` — Detects and fixes Windows Update drift against your manifest.
  - `trim.cmd --bench` — Local telemetry snapshot (processes, threads, handles, memory, Cold/Fast boot duration, local gateway RTT and jitter).
  - `trim.cmd --laptop-dc` — Opt-in dual AC/DC laptop profile (AC performance + DC battery life).
  - `trim.cmd --gui` — Visual WPF selector for optional Tier 2B opt-in tweaks.
  - `trim.cmd --revert` — Restores your exact pre-`trim` baseline in reverse order.

## Hard safety boundary

`trim` never disables or weakens Windows Defender, Tamper Protection, SmartScreen, UAC, Windows Update, Secure Boot, TPM 2.0, VBS/HVCI, the Vulnerable Driver Blocklist, Pagefile, write-cache buffer flushing, Microsoft Store, `winget`, WebView2, media codecs, or Xbox Game Bar. Fully compatible with Riot Vanguard, FACEIT AC, Easy Anti-Cheat, BattlEye, Ricochet, and EA Javelin.

Every run creates a System Restore Point, records a first-touch append-only baseline (`%ProgramData%\trim\snapshots\baseline-initial.json`), executes each tweak through an `AutoFlush` WAL with automatic rollback on verify failure, and runs a 6-point post-flight health scorecard.

## Building & testing from source

```powershell
# Compile modular src/ into dist/trim.cmd and dist/trim.ps1 + Gate 1 static/AMSI lints
.\build.ps1

# Run all 44 unit, sandbox rollback, and 7-fixture mock-hardware matrix tests
.\tests\Run-Tests.ps1
```

## License

MIT — see [LICENSE](LICENSE).

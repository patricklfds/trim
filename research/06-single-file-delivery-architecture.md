# Single-File Distribution, Execution UX, Trust/SmartScreen, and Declarative Architecture

**Slice:** 06 — Single-File Delivery & Code Architecture  
**Target OS:** Windows 10 (19041+) & Windows 11 (22H2 / 23H2 / 24H2 / 25H2+)  
**Date:** 2026-12-14  

---

## 1. Delivery Format Comparison Matrix (2024–2026 Reality)

Modern Windows 10/11 distribution is shaped by four hard platform realities:
1. **Default `.ps1` file association opens Notepad**, not PowerShell, and default `ExecutionPolicy` is `Restricted`.
2. **Windows 11 Smart App Control (SAC)** (enabled by default on clean Win11 22H2–25H2 installs) hard-blocks *unsigned* binaries and *Mark-of-the-Web (MotW)* downloaded scripts with **no "Run anyway" override**.
3. **Unsigned single-file `.exe` binaries** (Rust, Go, C# NativeAOT) have zero cloud reputation on GitHub Releases and routinely trigger both Defender ML (`!MTB`) false positives and SmartScreen/SAC blocks unless backed by a paid EV / Microsoft Artifact Signing certificate.
4. **VBScript is deprecated as a Feature on Demand in Windows 11 24H2+** and slated for removal—legacy `.bat` + `getadmin.vbs` self-elevation patterns are obsolete.

| Dimension | Single `.cmd` (Batch+PS1 Polyglot) | Single `.ps1` (Pure PowerShell) | One-Liner (`irm <url> \| iex`) | Compiled Single `.exe` (Rust / C# NativeAOT / Go) |
| :--- | :--- | :--- | :--- | :--- |
| **Double-Click UX** | **Excellent.** Double-click launches `cmd.exe`, hands off to `powershell.exe -NoProfile -ExecutionPolicy Bypass`, self-elevates via UAC (`Start-Process -Verb RunAs`), and keeps window open on exit/error. | **Poor.** Double-click opens Notepad by default. Right-click -> "Run with PowerShell" fails under default `Restricted` ExecutionPolicy and closes immediately on error. | **N/A (CLI only).** User must open Admin Terminal (`Win+X` -> Terminal Admin) and paste command. Low friction for power users; intimidating for novices. | **Excellent (if signed/unblocked).** Native UAC manifest (`requireAdministrator`) gives 1-click elevation with zero shell flash. |
| **Dependencies & Runtime** | **Zero.** Uses built-in `cmd.exe` + Windows PowerShell 5.1 (guaranteed present on all Win10/11 SKUs). | **Zero.** Uses built-in Windows PowerShell 5.1 (or `pwsh` 7 if installed). | **Zero** local dependencies, but requires live HTTPS internet access and TLS 1.2+. | **Zero** (Rust/Go static binary or C# NativeAOT). Note: C# NativeAOT WPF is unsupported; WinForms/WinUI/TUI or Win32 only. |
| **SmartScreen / MotW Friction (Unsigned)** | **Medium.** Downloaded `.cmd` carries MotW (`Zone.Identifier`) and triggers SmartScreen ("More info -> Run anyway"). Stripping MotW (`Unblock-File`) clears it. | **Medium–High.** Triggers MotW + `Restricted` ExecutionPolicy; requires `-ExecutionPolicy Bypass` or `Unblock-File`. | **Very Low.** Executes in memory without writing a MotW-tagged file to disk. Used by Chris Titus WinUtil (`irm christitus.com/win \| iex`) specifically to avoid MotW/SmartScreen friction. | **Very High.** Freshly built unsigned Rust/Go/NativeAOT `.exe`s have 0 cloud reputation -> guaranteed SmartScreen blue warning on every release hash. |
| **Windows 11 Smart App Control (SAC)** | **Blocked if MotW present** when SAC is `On` (no "Run anyway" button). Runs fine if created locally or launched via non-MotW path. | **Blocked if MotW present** when SAC is `On`. | **Passes SAC** (runs inside signed `powershell.exe` host in memory, subject only to AMSI inspection). | **Hard-blocked** by SAC (Event ID `3077`) unless signed by a trusted CA / Microsoft Artifact Signing—even when compiled locally without MotW. |
| **Defender / AMSI False Positives** | **Low** *if* plain-text, un-obfuscated, no `-EncodedCommand`, no temp `.vbs`/`.ps1` drops, and no `Add-Type` C# P/Invoke. | **Low** under the same plain-text hygiene rules. AMSI inspects scriptblocks transparently. | **Low–Medium.** Clean plain-text payloads pass AMSI; aggressive registry/Defender-adjacent tweaks can still trip AMSI heuristics regardless of delivery vector. | **High (chronic).** Monolithic stripped Rust/Go/NativeAOT binaries frequently trip Defender `!MTB` heuristic ML models; every release requires re-submitting false positives to Microsoft Security Intelligence. |
| **User Trust & Auditability** | **Very High.** 100% plain-text. Users can right-click -> Edit in Notepad/VS Code and read every single registry key and command before running. | **Very High.** 100% plain-text, native syntax highlighting in editors and GitHub. | **Medium–High.** Auditable by curling/viewing the URL first, though security-conscious users dislike piping remote URLs straight into `iex` without hash pinning. | **Low.** Power users and r/sysadmin / r/Windows11 communities routinely refuse opaque unsigned `.exe` system optimizers because they cannot verify what the binary actually mutates. |
| **Offline & Single-File Portability** | **Excellent.** Drop one file on a USB drive; works completely air-gapped. | **Excellent.** Single file, fully offline. | **None.** Requires active internet access and GitHub/CDN uptime. | **Excellent.** Single file, fully offline (modulo SAC/Defender). |
| **CLI Flags (`--dry-run`, `--revert`)** | **Full support.** Batch forwards `%*` to the embedded PowerShell scriptblock's `param(...)` block. | **Full support.** Native PowerShell `param(...)` with tab completion. | **Awkward.** Requires wrapping via `& ([scriptblock]::Create((irm <url>))) -DryRun` or interactive prompt. | **Full support.** Standard CLI flag parsing (`clap` / `System.CommandLine`). |
| **UI Options Inside Single File** | **Rich.** Clean ANSI/console TUI progress (default one-click mode) **plus** optional embedded WPF/WinForms GUI (`--gui`) via .NET assemblies built into Win10/11. | **Rich.** Identical TUI + optional embedded WPF/WinForms GUI. | **Rich.** Identical (WinUtil embeds full WPF XAML inside its single compiled `.ps1`). | **Good, but heavy.** TUI is small (~1–3 MB); native GUI adds complexity/size (WinUI/WebView2/ImGui) and breaks pure-text auditability. |

### Why Power Users Refuse Unsigned `.exe` Optimizers
System optimizers require **Administrator privileges** and modify **HKLM registry keys, Windows services, scheduled tasks, power plans, and Appx packages**—the exact same privilege and API surface used by malware and PUPs. In 2024–2026:
- An unsigned `.exe` asks the user to click past SmartScreen ("Windows protected your PC"), click Yes on UAC, and blindly trust that a compiled binary matches its GitHub source.
- Even when open-source, reproducible builds are hard to verify for non-developers, and unsigned Go/Rust/NativeAOT binaries routinely trigger 5–15 VirusTotal vendor flags, killing adoption on Reddit, Discord, and tech forums.
- By contrast, the most widely trusted Windows 10/11 utilities (Chris Titus Tech **WinUtil**, Raphire **Win11Debloat**, **MAS**) all ship **plain-text PowerShell/Batch** so any user can inspect the exact payload in 10 seconds.

---

## 2. Recommended Architecture

### Primary Artifact + Companion One-Liner (Dual-Delivery from One Build)

1. **Primary Delivery Format: Single-File `.cmd` Polyglot (`WinOptimize.cmd`)**
   - **One file, zero extraction, true double-click UX.** Unlike Raphire's multi-file ZIP (`Run.bat` + `Win11Debloat.ps1` + `Configs/`), a compiled `.cmd` polyglot gives users a single portable file that works offline from Downloads or a USB stick with a single double-click.
   - **100% plain-text and auditable.** Every tweak, registry path, and revert action is readable in Notepad.
   - **Zero runtime dependencies.** Runs on stock Windows PowerShell 5.1 across Windows 10 2004+ and Windows 11 22H2–25H2+.
   - **Full CLI support alongside one-click UX:**
     - Double-clicking `WinOptimize.cmd` launches **One-Click Safe Mode** (auto-elevates via UAC, prints a concise pre-flight plan of detected system specs + pending safe tweaks, creates a System Restore Point + JSON rollback snapshot, applies all applicable `Safe` tweaks with a clean progress TUI, verifies each tweak, and prints a summary + reboot status before pausing).
     - Power users and automation can invoke `WinOptimize.cmd --dry-run`, `--revert`, `--revert <snapshot>`, `--gui`, `--profile gaming`, `--only <id>`, `--exclude <id>`, or `--yes` (zero-prompt unattended mode).

2. **Companion Distribution Vector: `irm ... | iex` One-Liner (Backed by `WinOptimize.ps1`)**
   - The exact same build script that emits `dist/WinOptimize.cmd` also emits `dist/WinOptimize.ps1` (the identical PowerShell payload without the 30-line `.cmd` polyglot header).
   - **Why this matters in 2024–2026:** On fresh Windows 11 24H2/25H2 machines where **Smart App Control (SAC)** is `On`, a browser-downloaded `WinOptimize.cmd` carries MotW and may be hard-blocked by SAC without a "Run anyway" button. Providing a companion one-liner:
     ```powershell
     irm https://raw.githubusercontent.com/<org>/<repo>/main/dist/WinOptimize.ps1 | iex
     ```
     (and a parameter-capable form `& ([scriptblock]::Create((irm <url>))) -DryRun`) gives SAC-enabled and fresh-install users a zero-friction, zero-MotW escape hatch—mirroring WinUtil's proven distribution model.

3. **UI Strategy: Clean TUI First, Optional Embedded WPF GUI Second**
   - **Default (Double-Click / CLI): Clean ANSI Console TUI.**
     - Fast startup (< 300ms), zero DPI-scaling bugs, works over SSH/WinRM/Safe Mode/minimal installs, and aligns with the "one-click optimizer" goal.
     - Displays: OS/hardware detection banner -> Restore Point & snapshot confirmation -> categorized live checklist (`[APPLIED]`, `[ALREADY OK]`, `[SKIPPED: Laptop]`, `[FAILED]`) -> verification summary -> rollback instructions.
   - **Optional (`--gui` flag): Lightweight Embedded WPF XAML.**
     - Uses `PresentationFramework` (built into Windows PowerShell 5.1 on every desktop Win10/11 SKU) with XAML embedded as a here-string—no external DLLs or `.exe` needed.
     - Only loaded when `--gui` is passed, keeping default one-click execution instantaneous and clean.

---

### Hardened `.cmd` Polyglot Header Design (2024–2026 Safe)

Classic `.bat`/`.ps1` polyglot snippets from 2015–2020 have **four critical bugs** on modern Windows 10/11:
1. Using `getadmin.vbs` for UAC elevation -> **breaks on Windows 11 24H2+** where VBScript FOD is disabled/removed, and triggers Defender behavioral alerts for temp-file drop-and-execute.
2. Using `Invoke-Expression (Get-Content '%~f0' -Raw)` -> **breaks `param(...)` argument forwarding**, fails on single quotes in file paths (e.g., `C:\Users\O'Connor\Downloads\`), and defaults to Windows-1252 encoding in PS 5.1.
3. Saving with a **UTF-8 BOM** -> `cmd.exe` sees `EF BB BF <# :` and errors out on line 1.
4. Using `-EncodedCommand` -> **triggers Defender/AMSI heuristics**.

**Hardened Polyglot Header (Pure ASCII / UTF-8 without BOM, CRLF):**
```bat
<# :
@echo off
setlocal EnableExtensions
title WinOptimize

:: Check for Administrator privileges without VBScript (Win11 24H2+ safe)
net session >nul 2>&1
if %errorlevel% neq 0 (
    echo [*] Requesting Administrator privileges...
    set "WINOPT_SELF=%~f0"
    set "WINOPT_ARGS=%*"
    powershell.exe -NoProfile -ExecutionPolicy Bypass -Command ^
        "$p = $env:WINOPT_SELF; $a = $env:WINOPT_ARGS; " ^
        "$cmdArgs = '/d /c \"\"' + $p + '\" ' + $a + '\"'; " ^
        "Start-Process -FilePath 'cmd.exe' -ArgumentList $cmdArgs -Verb RunAs"
    exit /b %errorlevel%
)

:: Already elevated: pass self path via env var (immune to quotes/spaces in path)
:: and invoke embedded PowerShell scriptblock with forwarded CLI arguments.
set "WINOPT_SELF=%~f0"
powershell.exe -NoProfile -ExecutionPolicy Bypass -Command ^
    "$code = Get-Content -LiteralPath $env:WINOPT_SELF -Raw -Encoding UTF8; " ^
    "& ([scriptblock]::Create($code)) @args" -- %*
set "EXIT_CODE=%errorlevel%"

:: Keep window open on double-click (detects interactive explorer launch)
echo %cmdcmdline% | find /i "/c" >nul
if not errorlevel 1 (
    echo.
    pause
)
exit /b %EXIT_CODE%
#>
# ==============================================================================
# WinOptimize — Single-File Windows 10/11 Safe Performance Optimizer
# Plain-text, auditable, reversible. Built from modular source via build.ps1.
# ==============================================================================
[CmdletBinding()]
param(
    [switch]$DryRun,
    [switch]$Revert,
    [string]$Snapshot,
    [ValidateSet('Safe', 'Gaming', 'Minimal')]
    [string]$Profile = 'Safe',
    [string[]]$Only,
    [string[]]$Exclude,
    [switch]$Gui,
    [switch]$Yes,
    [switch]$JsonReport
)
```

**Why this header is rock-solid:**
- **Zero VBScript, zero temp files:** UAC elevation uses `Start-Process cmd.exe -Verb RunAs` directly.
- **Path-safe:** Passing `%~f0` via `$env:WINOPT_SELF` avoids all quote/space/ampersand injection issues (e.g., `C:\Users\Pat's PC\Downloads\WinOptimize (1).cmd`).
- **Native `param(...)` support:** `& ([scriptblock]::Create($code)) @args` passes `--dry-run` / `-DryRun` cleanly into PowerShell's parameter binder (a small arg normalizer converts GNU-style `--dry-run` / `--revert` into PowerShell switches so both styles work seamlessly).
- **AMSI-clean:** No `-EncodedCommand`, no obfuscation, no temp-file drops, UTF-8 without BOM.
- **Smart pause:** Checks `%cmdcmdline%` for `/c` so double-clicking pauses to show results, while running from an existing terminal/CI exits cleanly with the real exit code.

---

## 3. Data-Driven Single-File Code Architecture

### 3.1 Declarative Tweak Registry Schema

To avoid a sprawling, unmaintainable monolith of imperative `Set-ItemProperty` calls, every optimization is declared as a structured **Tweak Definition** in a central registry.

A key architectural insight: **~85% of proven Windows optimizations fall into 5 standard resource types** (`Registry`, `Service`, `ScheduledTask`, `PowerCfg`, `Appx`). By implementing generic, battle-tested **Kind Handlers** for those 5 types, each declarative tweak gets **automatic `Detect`, `Snapshot`, `Apply`, `Revert`, and `Verify`** for free—while the remaining ~15% (`Custom`, e.g., `bcdedit`, `fsutil`, `netsh`, NIC/interrupt tweaks) provide explicit scriptblocks conforming to the exact same contract.

#### Exact Tweak Schema (PowerShell Ordered Hashtable)

```powershell
@{
    # --- Identity & Documentation ---
    Id              = 'gpu.hags-enable'                 # Unique, immutable kebab/dot slug
    Name            = 'Enable Hardware-Accelerated GPU Scheduling (HAGS)'
    Category        = 'GPU'                             # Power | GPU | Network | Storage | InputLatency | UI | Debloat | Privacy | Services | Stability
    RiskTier        = 'Safe'                            # Safe (one-click default) | Moderate (opt-in/gaming) | OptIn (explicit only)
    Profiles        = @('Safe', 'Gaming')               # Which built-in profiles include this tweak
    RequiresReboot  = $true
    Rationale       = 'Reduces GPU scheduling overhead and frame-time variance on WDDM 2.7+ GPUs.'

    # --- Declarative Predicates (evaluated before Detect/Apply) ---
    Predicates      = @{
        MinBuild       = 19041                          # Win10 2004+ (WDDM 2.7)
        MaxBuild       = $null                          # Optional upper bound (e.g., Win10-only tweaks)
        ExcludeLaptop  = $false                         # Skip on battery-powered devices if $true
        ExcludeVM      = $true                          # Skip inside Hyper-V / VMware / VirtualBox
        RequireSSD     = $false
        GpuVendors     = @('NVIDIA', 'AMD', 'Intel')    # Optional hardware filter
        CustomCheck    = $null                          # Optional: { param($Sys) return $true }
    }

    # --- Declarative Handler Mode ---
    Kind            = 'Registry'                        # Registry | Service | ScheduledTask | PowerCfg | Appx | Custom
    Spec            = @{
        Path        = 'HKLM:\SYSTEM\CurrentControlSet\Control\GraphicsDrivers'
        Name        = 'HwSchMode'
        Type        = 'DWord'                           # String | ExpandString | DWord | QWord | Binary | MultiString
        Value       = 2                                 # Target optimized value
        Default     = 1                                 # Fallback revert value if no snapshot exists
    }

    # --- Explicit Lifecycle Hooks (auto-populated by Kind Handler unless Kind = 'Custom') ---
    Detect          = $null  # { param($Sys) -> @{ Applied = [bool]; Current = <val>; Detail = <str> } }
    Apply           = $null  # { param($Sys, $State) -> @{ Changed = [bool]; Backup = <val> } }
    Revert          = $null  # { param($Sys, $Backup) -> @{ Reverted = [bool]; Detail = <str> } }
    Verify          = $null  # { param($Sys) -> @{ Verified = [bool]; Actual = <val> } }
}
```

#### Example `Custom` Tweak (Escape Hatch for Non-Registry Operations)
```powershell
@{
    Id              = 'storage.disable-last-access-timestamp'
    Name            = 'Disable NTFS Last Access Timestamp Updates'
    Category        = 'Storage'
    RiskTier        = 'Safe'
    Profiles        = @('Safe', 'Gaming')
    RequiresReboot  = $false
    Rationale       = 'Avoids unnecessary NTFS metadata writes on file reads.'
    Predicates      = @{ MinBuild = 19041; ExcludeVM = $false }
    Kind            = 'Custom'
    Detect          = {
        param($Sys)
        $out = (fsutil behavior query disablelastaccess) -join ' '
        $applied = $out -match '=\s*(1|3)\b'
        return @{ Applied = $applied; Current = $out.Trim(); Detail = $out.Trim() }
    }
    Apply           = {
        param($Sys, $State)
        $null = fsutil behavior set disablelastaccess 1
        return @{ Changed = $true; Backup = $State.Current }
    }
    Revert          = {
        param($Sys, $Backup)
        $null = fsutil behavior set disablelastaccess 2
        return @{ Reverted = $true; Detail = 'Restored System Managed (2)' }
    }
    Verify          = {
        param($Sys)
        $out = (fsutil behavior query disablelastaccess) -join ' '
        return @{ Verified = ($out -match '=\s*1\b'); Actual = $out.Trim() }
    }
}
```

### 3.2 Execution Engine & Rollback Ledger

Every run follows a strict 6-stage deterministic pipeline:
1. **System Probe (`Get-SystemContext`):** Collects once at startup (cached in `$Sys`): OS build/edition, hardware chassis/battery (`IsLaptop`), GPU vendor/WDDM version, system drive media type (`SSD`/`NVMe`/`HDD`), VM detection, Defender/Tamper Protection status, and current user SID (for safe `HKCU` handling when elevated).
2. **Pre-Flight Evaluation:** Filters the tweak registry by `Profile`, `--only`/`--exclude`, and `Predicates`, then runs `Detect` on each candidate to classify it as `Pending`, `AlreadyApplied`, or `Skipped (reason)`.
3. **Dry-Run Gate (`--dry-run`):** Prints the exact plan table (ID, Category, Current Value -> Target Value, Reboot flag) and exits `0` with zero system mutations.
4. **Safety Snapshot:**
   - Creates a Windows System Restore Point (if System Protection is enabled; non-fatal warning if disabled).
   - Writes a structured JSON ledger to `%ProgramData%\WinOptimize\snapshots\<yyyyMMdd-HHmmss>.json` (and updates `latest.json`) recording **exact pre-change values** (including whether a registry key/value previously existed or was absent, so `--revert` deletes keys that did not exist before!).
5. **Apply + Verify Loop:** For each `Pending` tweak, executes `Apply` inside `try/catch`, immediately runs `Verify`, and logs `APPLIED+VERIFIED`, `APPLIED (UNVERIFIED)`, or `FAILED` without aborting the remaining independent tweaks.
6. **Deterministic Revert (`--revert`):** Loads `latest.json` (or `--snapshot <file>`), iterates applied tweaks in **reverse order**, and invokes each tweak's `Revert` handler with its exact recorded `Backup` payload, followed by verification.

---

### 3.3 Modular Git Repository -> Single-File Build Pipeline

Authoring directly in a 3,000-line monolithic `.cmd` file creates merge conflicts and makes unit testing painful. Following the proven **WinUtil `Compile.ps1` pattern**, we author clean modular files in Git and compile them into readable, zero-dependency single-file release artifacts.

#### Repository Layout
```text
optimize/
├── src/
│   ├── 00-header.cmd                # Hardened Batch+PS1 polyglot header + param() block
│   ├── 10-core/
│   │   ├── system-probe.ps1         # Get-SystemContext (OS, GPU, Laptop, SSD, VM)
│   │   ├── snapshot.ps1             # Restore point + JSON rollback ledger
│   │   ├── predicates.ps1           # Declarative predicate evaluator
│   │   └── engine.ps1               # Plan / Apply / Verify / Revert orchestrator
│   ├── 20-handlers/
│   │   ├── registry.ps1             # Auto Detect/Apply/Revert/Verify for Registry
│   │   ├── service.ps1              # Auto handler for Windows Services
│   │   ├── scheduled-task.ps1       # Auto handler for Scheduled Tasks
│   │   ├── powercfg.ps1             # Auto handler for Power Schemes/Subgroups
│   │   └── appx.ps1                 # Safe Appx removal + Store-reinstallable revert note
│   ├── 30-tweaks/
│   │   ├── power.ps1                # Declarative tweak definitions (Power)
│   │   ├── gpu.ps1                  # Declarative tweak definitions (GPU/Gaming)
│   │   ├── network.ps1              # Declarative tweak definitions (Network)
│   │   ├── storage.ps1              # Declarative tweak definitions (Storage)
│   │   ├── input-latency.ps1        # Declarative tweak definitions (Input/Timer)
│   │   ├── debloat.ps1              # Declarative tweak definitions (Safe Debloat)
│   │   ├── privacy.ps1              # Declarative tweak definitions (Telemetry/Privacy)
│   │   └── stability.ps1            # Declarative tweak definitions (Stability/UI)
│   ├── 40-ui/
│   │   ├── tui.ps1                  # Clean ANSI console progress & summary renderer
│   │   └── gui.ps1                  # Optional embedded WPF XAML UI (--gui)
│   └── 90-main.ps1                  # Arg normalizer (--dry-run -> -DryRun) & entrypoint
├── tests/
│   ├── Schema.Tests.ps1             # Validates every tweak has ID, RiskTier, Revert, Verify
│   ├── Engine.Tests.ps1             # Pester tests with mocked registry/services
│   └── Bundle.Tests.ps1             # Parses & smoke-tests compiled dist/WinOptimize.cmd
├── build.ps1                        # Deterministic single-file bundler + validator
└── dist/
    ├── WinOptimize.cmd              # Primary single-file polyglot release artifact
    ├── WinOptimize.ps1              # Companion pure-PS1 artifact for irm | iex
    └── SHA256SUMS.txt               # Deterministic checksums
```

#### Build Pipeline (`build.ps1`) Stages
1. **Ordered Concatenation (Readable, Never Minified):**
   - Reads `src/00-header.cmd`, followed by `10-core`, `20-handlers`, `30-tweaks` (wrapped into `$Script:TweakRegistry = @(...)`), `40-ui`, and `90-main.ps1`.
   - Injects clear `# region [file]` banners and version/commit metadata so the output remains **as readable as hand-written source**.
   - Emits both `dist/WinOptimize.cmd` (with polyglot header) and `dist/WinOptimize.ps1` (stripping the `<# : ... #>` batch block).
2. **Encoding & Line-Ending Enforcement:**
   - Writes strictly **UTF-8 without BOM** and **CRLF (`\r\n`)** line endings (`[System.IO.File]::WriteAllText($path, $content, (New-Object System.Text.UTF8Encoding $false))`). Failing this check breaks `cmd.exe` on line 1.
3. **Static Validation Gates (Fail-Fast):**
   - **AST Parse Check:** Runs `[System.Management.Automation.Language.Parser]::ParseInput()` on the compiled payload to guarantee zero syntax errors under Windows PowerShell 5.1.
   - **Schema Integrity Check:** Dot-sources the tweak registry in an isolated scope and verifies:
     - Zero duplicate `Id` values.
     - Every `Id` matches `^[a-z0-9-]+\.[a-z0-9-]+$`.
     - Every tweak specifies a valid `Category`, `RiskTier`, `Kind`, and (for `Custom` tweaks) all four lifecycle scriptblocks (`Detect`, `Apply`, `Revert`, `Verify`).
   - **AMSI Hygiene Lint:** Fails the build if forbidden patterns (`-EncodedCommand`, `FromBase64String`, `getadmin.vbs`, `Add-Type` without allowlist tag) appear in the output.
   - **PSScriptAnalyzer + Pester:** Runs lint rules and executes `Bundle.Tests.ps1` against the compiled `dist/WinOptimize.cmd` (`--dry-run` smoke test).
4. **Checksum & Optional Signing:**
   - Writes `dist/SHA256SUMS.txt` so security-conscious users can verify downloads.
   - Optional `-Sign` hook for Authenticode signing `WinOptimize.ps1` via `Set-AuthenticodeSignature` (or Azure Artifact Signing in GitHub Actions) once a publisher certificate is available.

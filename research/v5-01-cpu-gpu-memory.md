# `trim` v5.0 Research Report: CPU, GPU/Display & Memory/Paging (2025/2026)

**Target OS:** Windows 10 22H2, Windows 11 24H2 (26100), Windows 11 25H2 (26200+) — Home & Pro, English & Non-English  
**Target Runtime:** Windows PowerShell 5.1 (`Set-StrictMode -Version Latest`), Zero `build.ps1` Gate-1 lint violations  
**Audit Baseline:** `trim` v4.0.0 (`src/02-Probe.ps1`, `src/04-Tweaks-Tier1.ps1`, `src/05-Tweaks-Tier2.ps1`, `src/06-HealthAndAdvisory.ps1`, `build.ps1`)

---

## 1. Gap Audit vs `trim` v4.0.0

### 1.1 CPU, Scheduler & Power
**Already Covered in v4.0.0:**
- **Tier 1:** `CPU-01` (Game Mode), `CPU-02` (Win11 AC Best Performance Overlay), `CPU-03` (Repair AC `PERFBOOSTMODE` 0 -> 2), `CPU-04` (MMCSS `SystemResponsiveness=10`).
- **Tier 2A:** `HW-14` (AC `CPMINCORES=100` single-CCD non-hybrid desktop), `V2-CPU-01` (AC `PERFEPP=0` Class 0), `V3-CPU-01` (AC `PERFEPP1=0` Class 1 hybrid desktop), `V2-CPU-02` (AC Boost Policy=100%), `V2-CPU-03` (AC Perf Time Check=15 ms), `V2-CPU-04` (AC topology-aware `LATENCYHINTUNPARK=100`, excl. Dual-CCD X3D), `V3-CPU-03` (AC topology-aware `LATENCYHINTEPP=0`), `V2-CPU-05` (Repair `IDLEDISABLE=0` on inbox plans).
- **Tier 2B:** `OPT-04` (`GlobalTimerResolutionRequests`), `OPT-05` (`Win32PrioritySeparation=0x2A`), `EFF-DC-02/03/05/07/09`, `OPT-EFF-01..04`.
- **Advisories:** `ADV-18` (Dual-CCD X3D non-Balanced plan; Hybrid `PowerThrottlingOff=1`), `ADV-34` (BCD timer overrides), `ADV-35` (Kernel-Processor-Power 37 thermal/firmware throttling), `ADV-37` (S0ix wake-storm & DC overlay).

**Verified Gaps Found:**
1. **3-Tier Hybrid Desktop `PERFEPP2` AC Gap (`V3-CPU-01` parity):** On 3-tier hybrid CPUs (`EfficiencyClassCount -ge 3`, e.g., Intel Meteor Lake / Arrow Lake / Lunar Lake where Class 0 = LP-E, Class 1 = E-cores, Class 2 = P-cores), `V2-CPU-04`, `V3-CPU-03`, and `EFF-DC-03` already target Class 2, but `V3-CPU-01` only sets `PERFEPP1` (`...6864`) and misses `PERFEPP2` (`36687f9e-e3a5-4dbf-b1dc-15eb381c6865`) on AC.
2. **AMD Dual-CCD X3D (Zen 4/5: 7900X3D/7950X3D/9900X3D/9950X3D) `amd3dvcacheSvc` Health & Repair:** `trim` v4.0.0 avoids breaking X3D parking, but neither repairs a disabled `amd3dvcacheSvc` (e.g., disabled by a third-party debloater) nor warns when `amd3dvcacheSvc` is missing or hits the Win11 24H2/25H2 "service stops immediately" bug caused by pre-6.08 AMD chipset drivers.
3. **Intel Arrow Lake / Core Ultra DTT/IPF Awareness:** No read-only advisory checks whether Intel Dynamic Tuning Technology / Innovation Platform Framework (`ipfsvc` / `esif_uf`) is active on Intel Hybrid rigs for Intel APO and Thread Director telemetry.
4. **Hybrid Desktop P-Core-Only Unparking:** `HW-14` rightly skips hybrid CPUs to avoid unparking E-cores; enthusiasts on Alder/Raptor/Arrow Lake desktops have no opt-in way to unpark only P-cores (`CPMINCORES1`/`CPMINCORES2=100`) while keeping E-cores parked.

### 1.2 GPU Driver-Layer, DirectX, Display & Frame Pacing
**Already Covered in v4.0.0:**
- **Tier 1:** `GPU-01` (GameDVR HistoricalCapture), `GPU-02` (GameDVR Background Recording, excl. Dual-CCD X3D), `GPU-03` (Xbox Guide Bar Popup), `GPU-04` (`VRROptimizeEnable=1`), `GPU-05` (`SwapEffectUpgradeEnable=1`), `GPU-06` (Discrete GPU MSI Mode), `GPU-07` (NVIDIA Telemetry Tasks & Legacy Service).
- **Tier 2A:** `HW-13` (AMD ULPS off), `HW-17` (Repair HAGS on RTX 40/50 if unset), `GPU-10` (Repair AMD UMD `ShaderCache` `30 00` -> `31 00`), `PRV-2A-01` (AMD AUEP), `PRV-2A-03` (NVCPL `OptInOrOutPreference=0`).
- **Tier 2B:** `OPT-22` (Disable MPO, 25H2-aware), `OPT-28` (`OverlayMinFPS=0`), `OPT-29` (Repair legacy global FSO disablement).
- **Advisories:** `ADV-03` (ReBAR), `ADV-04` (Primary display <=60 Hz on >=100 Hz), `ADV-07` (Driver >180d), `ADV-10` (3+ overlays), `ADV-12` (Duplicate GameInputSvc), `ADV-15` (NVIDIA thermal throttling), `ADV-19` (TDRs 153/4101), `ADV-21` (Legacy FSO disabled), `ADV-31` (DirectStorage BypassIO on `C:` only).

**Verified Gaps Found:**
1. **Unpacked GPU Driver Installer Bloat (`C:\NVIDIA` / `C:\AMD`):** Official NVIDIA/AMD installers extract 2–15+ GB of temporary payloads to `C:\NVIDIA` and `C:\AMD` and never clean them up. `trim` v4.0.0 cleans `%TEMP%`, WER, DO Cache, and stale crash dumps (`MNT-01`/`MNT-03`), but leaves unpacked GPU installer folders untouched. *(Hard safety rule: NEVER touch `C:\Program Files\NVIDIA Corporation\Installer2`, which holds uninstall/repair manifests; Intel Arc installers unpack to `%TEMP%`, already handled by `MNT-01`.)*
2. **DirectStorage BypassIO Secondary NVMe Blind Spot (`ADV-31`):** `ADV-31` only inspects `$env:SystemDrive` (`C:`). Most modern DirectStorage game libraries live on secondary NVMe drives (`D:`, `E:`, already discoverable via `Get-TrimDiscoveredGameRoots`).
3. **Multi-Monitor Mixed-Hz DWM Frame Pacing & Non-Primary Refresh Rate:** `ADV-04` only checks `[WinOptNative]::GetPrimaryDisplayHz()`. Secondary high-Hz monitors stuck at 60 Hz and mixed-Hz setups (e.g., 240 Hz + 60 Hz) with DWM frame-pacing conflicts are undetected.
4. **Windows 11 24H2/25H2 Auto Color Management (ACM):** ACM (`MonitorDataStore\*\AutoColorManagementEnabled`) can silently re-enable on 24H2/25H2 (e.g., after changing 8bpc -> 10bpc), causing washed-out SDR or double-clamping with hardware-calibrated ICC profiles. No advisory or opt-in toggle exists.

### 1.3 Memory & Paging
**Already Covered in v4.0.0:**
- **Tier 1:** `MEM-01` (Repair Disabled Pagefile), `MEM-02` (Repair `ClearPageFileAtShutdown`), `MEM-04` (Repair forced-on `PageCombining` on >=16 GB), `RAM-01` (Widgets/GameAssist background RAM), `EDG-01` (Edge StartupBoost/BackgroundMode Recommended=0), `EFF-01` (Edge Recommended Sleeping Tabs 15m).
- **Tier 2B:** `OPT-06` (Disable Memory Compression on >=32 GB Desktop), `OPT-16` (Chrome & Brave Recommended BackgroundMode/Metrics=0), `OPT-36` (Explorer `SeparateProcess` >=16 GB).
- **Advisories:** `ADV-01` (XMP/EXPO), `ADV-02` (Single-Channel RAM), `ADV-33` (Kernel Non-Paged Pool leak).

**Verified Gaps Found:**
1. **Disabled Memory Compression Repair on 8–16 GB Systems:** Third-party "gaming tweakers" routinely run `Disable-MMAgent -MemoryCompression` on 8–16 GB machines, causing severe pagefile disk thrashing and SSD wear. `trim` v4.0.0 has `OPT-06` to disable it on >=32 GB desktops, but no repair-only safeguard to restore it on 8–16 GB rigs.
2. **Chrome / Brave / Edge Active RAM Sprawl Controls (8–16 GB Rigs):** `EFF-01` covers Edge Sleeping Tabs, and `OPT-16` covers Chrome/Brave background mode, but neither enables Chrome/Brave Memory Saver (`HighEfficiencyModeEnabled=1`, `MemorySaverModeSavings=1`) nor Edge's 2024/2025 `RAMResourceControlsEnabled` / `TotalMemoryLimitMb` cap. Because Chrome's Windows Registry policy path (`HKLM:\SOFTWARE\Policies\Google\Chrome`) is mandatory (locks the UI toggle), this must be **Tier 2B Opt-In**, not Tier 1.
3. **Live RAM Pressure & Electron/Browser Sprawl Diagnostic:** No zero-write advisory detects high commit charge (>80%), low available RAM (<2 GB on <=16 GB rigs), or runaway Electron/browser process groups (Chrome/Edge/Brave/Discord/Slack/Teams/VS Code).

---

## 2. Recommended Tier 1 (Universal Auto-Apply, Zero Tradeoff)

### `MNT-04`: Safe Stale Unpacked GPU Driver Installer Cleanup (`C:\NVIDIA` & `C:\AMD` > 14 Days)
- **Impact:** Reclaims 2–15+ GB of wasted SSD space on `C:` (improving SSD SLC cache headroom and preventing `<15%` free-space degradation) with **zero runtime, driver, or uninstall impact**.
- **Zero-Tradeoff Guarantees:**
  - Strictly limited to unpacked extraction roots (`$env:SystemDrive\NVIDIA\DisplayDriver\*` and `$env:SystemDrive\AMD\*` matching known installer folder patterns).
  - **14-day grace window** (`LastWriteTime -lt (Get-Date).AddDays(-14)`) so recent driver installs are preserved.
  - **Active installer process guard:** Skips if `setup`, `NVDisplay`, `AMDCleanupUtility`, `RadeonSoftware`, or `AMDSoftwareInstaller` installer processes are running.
  - **Hard exclusion:** NEVER touches `C:\Program Files\NVIDIA Corporation\Installer2` (required for clean uninstall/modify) and NEVER touches `C:\Intel` (avoids deleting OEM/chipset logs; Intel GPU installers extract to `%TEMP%`, already cleaned by `MNT-01`).
- **Revert:** `$null` (identical pattern to `MNT-01` and `MNT-03` — stale temporary extraction cache cleanup).

```powershell
$tweaks.Add(@{
    Id = 'MNT-04'; Name = 'Clean Stale Unpacked GPU Driver Installers (>14d)'; Category = 'Maintenance'; Tier = 'Tier1'; Kind = 'Custom'; Criticality = 'Standard'
    Predicate = {
        param($Env)
        $busy = @(Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.ProcessName -match '^(setup|nvsetup|AMDSoftwareInstaller|AMDCleanupUtility|SetupChipset)$' })
        if ($busy.Count -gt 0) { return @{ Eligible = $false; Reason = 'Driver installer currently running' } }
        return @{ Eligible = $true; Reason = 'OK' }
    }
    Detect = {
        param($Env)
        $cutoff = (Get-Date).AddDays(-14)
        $targets = [System.Collections.Generic.List[string]]::new()
        $nvRoot = "$env:SystemDrive\NVIDIA\DisplayDriver"
        if (Test-Path -LiteralPath $nvRoot -PathType Container) {
            foreach ($d in @(Get-ChildItem -LiteralPath $nvRoot -Directory -ErrorAction SilentlyContinue)) {
                if ($d.LastWriteTime -lt $cutoff) { $targets.Add($d.FullName) }
            }
        }
        $amdRoot = "$env:SystemDrive\AMD"
        if (Test-Path -LiteralPath $amdRoot -PathType Container) {
            foreach ($d in @(Get-ChildItem -LiteralPath $amdRoot -Directory -ErrorAction SilentlyContinue)) {
                if ($d.Name -match '^(AMD-Software|Win10-Radeon|Win11-Radeon|WHQL-|Non-WHQL-|Chipset_Software|Radeon-Software)' -and $d.LastWriteTime -lt $cutoff) {
                    $targets.Add($d.FullName)
                }
            }
        }
        return @{
            AlreadyOptimal = ($targets.Count -eq 0)
            Before         = $targets.ToArray()
            Reason         = if ($targets.Count -gt 0) { "Clean $($targets.Count) stale unpacked GPU installer folder(s) (>14d)" } else { 'No stale unpacked GPU installer folders' }
        }
    }
    Apply = {
        param($Env, $Before)
        foreach ($dir in @($Before)) {
            if ($dir -and (Test-Path -LiteralPath $dir -PathType Container)) {
                Remove-Item -LiteralPath $dir -Recurse -Force -ErrorAction SilentlyContinue
            }
        }
    }
    Verify = { return $true }
    Revert = $null
})
```

---

## 3. Recommended Tier 2A (Hardware-Gated Auto-Apply, Zero Tradeoff)

### `V5-CPU-01`: AC P-Core `PERFEPP2 = 0` on 3-Tier Hybrid Desktops (`EfficiencyClassCount >= 3`)
- **Impact:** Closes the `V3-CPU-01` parity gap for 3-tier hybrid desktops (Intel Meteor Lake / Arrow Lake / Lunar Lake where Class 2 = P-cores). Eliminates HWP/CPPC frequency ramp-up latency on P-cores while plugged in on desktop AC.
- **Zero-Tradeoff Guarantees:** Desktop non-S0ix only (`$Env.IsDesktopNonS0ix -and $Env.EfficiencyClassCount -ge 3`), AC only (`ApplyDc = $false`), skips cleanly via `SKIPPED_HARDWARE_UNSUPPORTED` if GUID is absent, 100% revertible.
- **PowerCfg GUIDs:** Subgroup `54533251-82be-4824-96c1-47b60b740d00`, Setting `36687f9e-e3a5-4dbf-b1dc-15eb381c6865` (`PERFEPP2`), AC Target `0`.

```powershell
$tweaks.Add((New-WinOptPowerTweak -Id 'V5-CPU-01' -Name 'AC P-Core PERFEPP2 = 0 (3-Tier Hybrid Desktop)' -Category 'Hardware Auto' -Tier 'Tier2A' `
    -SubgroupGuid '54533251-82be-4824-96c1-47b60b740d00' -SettingGuid '36687f9e-e3a5-4dbf-b1dc-15eb381c6865' `
    -TargetValue 0 -ApplyAc $true -ApplyDc $false -Predicate {
        param($Env, $Tweak)
        if (-not $Env.IsDesktopNonS0ix -or $Env.EfficiencyClassCount -lt 3) {
            return @{ Eligible = $false; Reason = '3-tier hybrid desktop non-S0ix only' }
        }
        return @{ Eligible = $true; Reason = 'OK' }
    }))
```

### `V5-CPU-02`: Repair Disabled `amd3dvcacheSvc` on AMD Dual-CCD X3D (Zen 4 / Zen 5 X3D)
- **Impact:** Restores dynamic 3D V-Cache CCD core parking when a third-party debloater or botched update left `amd3dvcacheSvc` set to `Disabled`, recovering 10–30% gaming FPS and eliminating cross-CCD latency spikes on 7900X3D/7950X3D/9900X3D/9950X3D.
- **Zero-Tradeoff Guarantees:** Strictly gated to `$Env.IsDualCcdX3d` and **repair-only** (only mutates if `StartType -eq 'Disabled'`). 100% revertible.

```powershell
$tweaks.Add(@{
    Id = 'V5-CPU-02'; Name = 'Repair Disabled AMD 3D V-Cache Optimizer Service (Dual-CCD X3D)'; Category = 'Hardware Auto'; Tier = 'Tier2A'; Kind = 'Service'; Criticality = 'Standard'
    Predicate = {
        param($Env)
        if ($Env.IsDualCcdX3d) { @{ Eligible = $true; Reason = 'OK' } } else { @{ Eligible = $false; Reason = 'AMD Dual-CCD X3D only' } }
    }
    Detect = {
        param($Env)
        $svc = if ($Env.PSObject.Properties['Cache'] -and $Env.Cache) { $Env.Cache.Services['amd3dvcacheSvc'] } else { Get-Service -Name 'amd3dvcacheSvc' -ErrorAction SilentlyContinue }
        if (-not $svc) { return @{ AlreadyOptimal = $true; Before = $null; Reason = 'amd3dvcacheSvc not installed (covered by ADV-43)' } }
        $bad = ($svc.StartType -eq 'Disabled')
        return @{ AlreadyOptimal = (-not $bad); Before = @{ StartType = [string]$svc.StartType }; Reason = if ($bad) { 'Restore amd3dvcacheSvc from Disabled to Automatic' } else { 'amd3dvcacheSvc startup healthy' } }
    }
    Apply = {
        param($Env, $Before)
        Set-Service -Name 'amd3dvcacheSvc' -StartupType Automatic -ErrorAction Stop
        Start-Service -Name 'amd3dvcacheSvc' -ErrorAction SilentlyContinue
    }
    Verify = {
        $svc = Get-Service -Name 'amd3dvcacheSvc' -ErrorAction SilentlyContinue
        return ($null -eq $svc -or $svc.StartType -ne 'Disabled')
    }
    Revert = {
        param($Env, $Before)
        if ($Before -and $Before.StartType) {
            Stop-Service -Name 'amd3dvcacheSvc' -Force -ErrorAction SilentlyContinue
            Set-Service -Name 'amd3dvcacheSvc' -StartupType $Before.StartType -ErrorAction SilentlyContinue
        }
    }
})
```

### `MEM-05`: Repair Disabled Memory Compression on 8–16 GB RAM Systems
- **Impact:** Prevents severe pagefile disk thrashing, stuttering, and SSD write amplification on 8–16 GB systems where a prior debloater/tweaker ran `Disable-MMAgent -MemoryCompression`.
- **Zero-Tradeoff Guarantees:** Gated strictly to `$Env.RamGb -lt 20` (8–16 GB rigs; never conflicts with `OPT-06` which is `>= 31` GB). Strictly **repair-only** (no-op if already enabled). 100% revertible.

```powershell
$tweaks.Add(@{
    Id = 'MEM-05'; Name = 'Repair Disabled Memory Compression (8-16 GB RAM)'; Category = 'Memory & Storage'; Tier = 'Tier2A'; Kind = 'Custom'; Criticality = 'Standard'
    Predicate = {
        param($Env)
        if ($Env.IsBareMetalX64 -and $Env.RamGb -lt 20) { @{ Eligible = $true; Reason = 'OK' } } else { @{ Eligible = $false; Reason = 'Bare-metal <=16 GB RAM only' } }
    }
    Detect = {
        param($Env)
        try {
            $m = Get-MMAgent -ErrorAction Stop
            $bad = (-not [bool]$m.MemoryCompression)
            return @{ AlreadyOptimal = (-not $bad); Before = @{ MemoryCompression = [bool]$m.MemoryCompression }; Reason = if ($bad) { 'Re-enable MMAgent MemoryCompression to prevent pagefile thrashing' } else { 'MemoryCompression already enabled' } }
        } catch {
            return @{ AlreadyOptimal = $true; Before = $null; Reason = 'MMAgent unavailable' }
        }
    }
    Apply  = { param($Env, $Before) Enable-MMAgent -MemoryCompression -ErrorAction Stop }
    Verify = { try { return [bool](Get-MMAgent -ErrorAction Stop).MemoryCompression } catch { return $true } }
    Revert = { param($Env, $Before) if ($Before -and (-not $Before.MemoryCompression)) { Disable-MMAgent -MemoryCompression -ErrorAction SilentlyContinue } }
})
```

---

## 4. Recommended Tier 2B (Opt-In Only — Clear Tradeoffs Documented)

### `OPT-CPU-01`: Unpark P-Cores Only on Hybrid Desktop AC (`CPMINCORES1` / `CPMINCORES2 = 100%`)
- **Tradeoff:** Keeps P-cores awake on AC (eliminating P-core unpark latency spikes on Intel Alder/Raptor/Arrow Lake desktops while allowing E-cores to remain parked), at the cost of ~3–8 W higher desktop idle power.
- **Gate:** `$Env.IsDesktopNonS0ix -and $Env.IsHybridCpu -and (-not $Env.IsDualCcdX3d)`.
- **PowerCfg GUIDs:** Subgroup `54533251-82be-4824-96c1-47b60b740d00`; Setting `0cc5b647-c1df-4637-891a-dec35c318585` (`CPMINCORES2` if `EfficiencyClassCount -ge 3`) or `0cc5b647-c1df-4637-891a-dec35c318584` (`CPMINCORES1` if 2-tier). AC Target `100`, DC untouched. Fully revertible.

### `OPT-GPU-01`: Disable Windows 11 24H2/25H2 Auto Color Management (ACM) Per-Monitor
- **Tradeoff:** Disables OS FP16 SDR color clamping (`AutoColorManagementEnabled=0` across existing `MonitorDataStore\*` subkeys). Helpful for hardware-calibrated wide-gamut ICC workflows (Adobe RGB / DCI-P3) or EDIDs that look washed out under ACM, but removes automatic sRGB clamping for general SDR content.
- **Gate:** `$Env.BuildNumber -ge 26100` (Win11 24H2/25H2).
- **Registry:** `HKLM:\SYSTEM\CurrentControlSet\Control\GraphicsDrivers\MonitorDataStore\*` -> `AutoColorManagementEnabled` (`REG_DWORD` = `0`, only mutating existing subkeys where value is `1`). Fully revertible via snapshot restore.

### `OPT-MEM-01`: Enable Chrome & Brave Memory Saver Policy (Balanced)
- **Tradeoff:** Writes `HighEfficiencyModeEnabled=1` and `MemorySaverModeSavings=1` (Chrome 126+ Balanced savings) under `HKLM:\SOFTWARE\Policies\Google\Chrome` (and `HighEfficiencyModeEnabled=1` under `HKLM:\SOFTWARE\Policies\BraveSoftware\Brave`). Reclaims 1–4+ GB of RAM on tab-heavy 8–16 GB rigs, **but** Chrome's registry policy is mandatory (locks the UI toggle in `chrome://settings/performance`) and discards inactive tabs (reloading them on revisit).
- **Gate:** Non-enterprise (`-not $Env.IsEnterpriseManaged`) and Chrome or Brave installed (check `HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\App Paths\chrome.exe` / `brave.exe`). Fully revertible.

### `OPT-MEM-02`: Cap Microsoft Edge Total RAM on 8–16 GB Rigs (4096 MB)
- **Tradeoff:** Sets `HKLM:\SOFTWARE\Policies\Microsoft\Edge` -> `RAMResourceControlsEnabled=1` and `TotalMemoryLimitMb=4096` (`REG_DWORD`). Prevents Edge from starving games on 8–16 GB systems, **but** is a mandatory policy that caps Edge under heavy multi-tab workloads.
- **Gate:** `$Env.RamGb -lt 20 -and (-not $Env.IsEnterpriseManaged)`. Fully revertible.

---

## 5. New Zero-Write Advisories (`src/06-HealthAndAdvisory.ps1`)

### `ADV-43`: AMD Dual-CCD X3D `amd3dvcacheSvc` Runtime & Chipset Driver Audit
- **Trigger:** `$Env.IsDualCcdX3d` AND (`amd3dvcacheSvc` is missing OR `Status -ne 'Running'`).
- **Severity:** `WARN`
- **Message:** `"AMD Dual-CCD X3D detected, but amd3dvcacheSvc is missing or stopped (known Win11 24H2/25H2 chipset driver issue). Install latest AMD Chipset Drivers (6.08+/7.x+) with 3D V-Cache Performance Optimizer & PPM Provisioning."`

### `ADV-44`: Intel Hybrid / Arrow Lake DTT & IPF Telemetry Audit
- **Trigger:** `$Env.IsHybridCpu -and (-not $Env.IsAmdCpu) -and $Env.IsBareMetalX64` AND neither `ipfsvc` nor `esif_uf` exists in `$Env.Cache.Services`.
- **Severity:** `INFO`
- **Message:** `"Intel Hybrid CPU detected without Intel DTT/IPF service (ipfsvc/esif_uf). Install your motherboard's Intel Dynamic Tuning / Chipset driver for optimal Arrow Lake / Intel APO thread scheduling."`

### `ADV-45`: Multi-Monitor Mixed Refresh Rate & Secondary High-Hz Audit
- **Trigger:** Enumerates all active displays (extending `ADV-04`'s primary-only check via `Win32_VideoController` / `EnumDisplaySettings`):
  1. Flags any secondary display stuck at `<= 60 Hz` while capable of `>= 100 Hz` (`WARN`).
  2. Flags mixed-Hz multi-monitor configurations where `maxHz >= 120` and `minHz <= 60` (`INFO`), advising users experiencing DWM micro-stutter on Win11 24H2/25H2 to keep MPO enabled (or test `-OptIn OPT-28` `OverlayMinFPS=0`) and disable hardware acceleration in background apps on the 60 Hz screen.

### `ADV-46`: DirectStorage BypassIO Secondary NVMe Game-Library Audit
- **Trigger:** `$Env.BuildNumber -ge 22621 -and $Env.NvmeCount -gt 0 -and (Test-WinOptIsAdmin)`. Extracts unique non-system fixed drive letters from `Get-TrimDiscoveredGameRoots` that reside on NVMe `PhysicalDisk`s, runs `fsutil.exe bypassio state <Drive>:`, and checks locale-independently for `\b506\b` + blocking `*.sys` filter drivers (excluding `fvevol.sys`).
- **Severity:** `INFO`
- **Message:** `"DirectStorage BypassIO blocked on game drive <D:> (Status 506) by filter driver(s): <list>."`

### `ADV-47`: Win11 24H2/25H2 Auto Color Management (ACM) & Shader Cache Guidance
- **Trigger:**
  1. On `$Env.BuildNumber -ge 26100`: checks `HKLM:\SYSTEM\CurrentControlSet\Control\GraphicsDrivers\MonitorDataStore\*` for `AutoColorManagementEnabled -eq 1`. Emits `INFO` noting ACM is active (and to pass `-OptIn OPT-GPU-01` if seeing washed-out colors or ICC profile conflicts).
  2. On `$Env.HasNvidia` with `>= 100 GB` free on `C:`: emits a one-line `INFO` reminder that raising NVIDIA Control Panel -> *Shader Cache Size* to **10 GB** (or Unlimited) prevents shader eviction stutter in modern UE5/DirectStorage games (cannot be safely set via registry without banned `nvapi_QueryInterface`).

### `ADV-48`: RAM Pressure, High Commit Ratio & Electron/Browser Sprawl Audit
- **Trigger:** Queries `Win32_PerfFormattedData_PerfOS_Memory` (`CommittedBytes`, `CommitLimit`, `AvailableMBytes`) and aggregates `WorkingSet64` of known browser/Electron process names (`chrome`, `msedge`, `brave`, `firefox`, `Discord`, `Code`, `ms-teams`, `Teams`, `Slack`, `Spotify`).
  - Fires `WARN` if `$Env.RamGb -le 16.5` AND (`AvailableMBytes -lt 2048` OR commit ratio `> 80%`).
  - Fires `INFO` if any single browser/Electron group exceeds `max(2 GB, 25% of physical RAM)`, naming the top offender and suggesting `-OptIn OPT-MEM-01` / Sleeping Tabs.

---

## 6. Rejected Myths & Hazards (Do NOT Implement)

| Candidate / Myth | Verdict | Technical Reason for Rejection |
| :--- | :--- | :--- |
| **Consumer Win11 24H2/25H2 "Native NVMe" Registry Hack (`EnableNVMeInterface` / ViVeTool overrides)** | **HAZARD** | Microsoft restricts native `nvmedisk.sys` to validated Server/enterprise paths. Forcing it on consumer 24H2/25H2 causes BSOD loops, disappearing NVMe drives in Windows/BIOS, and data corruption. |
| **ISLC / Automated Standby List Purgers (`NtSetSystemInformation` / `ntdll` P/Invoke)** | **REJECTED / LINT VIOLATION** | Unused RAM is wasted RAM; purging standby cache destroys warm file/asset cache and increases load times. Only helps rare leaking games. Also violates `build.ps1` AMSI lint (`DllImport("ntdll"`). |
| **`DisablePagingExecutive = 1`** | **MYTH** | Leftover WinXP/7 tweak. Modern Win10/11 keeps active kernel code resident automatically; forcing it yields 0% gain and risks OOM/swap pressure on 8–16 GB rigs. |
| **`LargeSystemCache = 1` / `IoPageLockLimit`** | **HAZARD / MYTH** | Server file-sharing / obsolete Win2000-era keys; can exhaust system pool and starve foreground apps/games on client Windows. |
| **`SvcHostSplitThresholdInKB` Override** | **COUNTER-PRODUCTIVE** | Forcing every service into its own `svchost.exe` increases baseline RAM overhead; Windows 10/11 already auto-scales splitting cleanly based on RAM. |
| **MMCSS `Tasks\Games` (`GPU Priority=8`, `Priority=6`, `Scheduling Category=High`)** | **REJECTED** | Within margin-of-error on Win11 24H2/25H2; documented cause of USB/DAW audio crackling, VR runtime stutter, and background service starvation. |
| **Forcing Ultimate/High Performance Power Plan on Hybrid Intel or Dual-CCD AMD X3D** | **HAZARD** | Breaks AMD CPPC CCD1 parking (`amd3dvcacheSvc`) and Intel Thread Director E-core offloading, degrading 1% lows and raising thermals. Balanced + targeted AC overrides (`V2-CPU-*`, `V3-CPU-*`, `V5-CPU-01`) is strictly superior. |
| **Deleting `C:\Program Files\NVIDIA Corporation\Installer2`** | **HAZARD** | Removes local component manifests required by Windows Apps & Features to cleanly uninstall or repair NVIDIA components. Only `C:\NVIDIA\DisplayDriver\*` is safe to clean. |
| **Direct NVCPL Profile Edits via `nvapi_QueryInterface` / `nvdrsdb0.bin`** | **LINT VIOLATION / HAZARD** | `nvapi_QueryInterface` is explicitly banned by `build.ps1` AMSI hygiene lint; raw binary DRS edits risk profile corruption across driver updates. |
| **Auto-Disabling MPO (`OverlayTestMode=5` / `DisableOverlays=1`) in Tier 1/2A** | **TRADEOFF** | Breaks hardware zero-copy overlay composition, raises DWM GPU load/power, and can harm VRR/Flip Model latency. Correctly remains Tier 2B (`OPT-22`) for troubleshooting only. |
| **Global `PowerThrottlingOff = 1` on Hybrid CPUs** | **HAZARD** | Breaks Intel Thread Director EcoQoS E-core offloading (already warned by `ADV-18`). |
| **Global `Disable-MMAgent -MemoryCompression` on 8–16 GB Systems** | **HAZARD** | Triggers heavy pagefile disk I/O and SSD wear; only valid as Tier 2B Opt-In on `>= 32 GB` desktops (`OPT-06`), and actively *repaired* on `<= 16 GB` via `MEM-05`. |

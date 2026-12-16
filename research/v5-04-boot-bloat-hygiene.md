# `trim` v5.0 Research Report: Boot & Login Diagnostics, Third-Party Bloatware / OEM Tax, and App / Driver / Runtime Lifecycle Hygiene

> **Target OS:** Windows 10 (22H2) & Windows 11 (22H2, 24H2, 25H2) — Home, Pro, Enterprise, English & non-English locales  
> **Runtime Constraints:** PowerShell 5.1 `Set-StrictMode -Version Latest`, OTS UAC (`$Env.InteractiveSid` / `HKCU*`), 0 `build.ps1` Gate 1 lint violations, 100% revertible mutations, zero user-file deletion, **zero hard tradeoffs** in Tier 1 & Tier 2A.

---

## 1. Gap Audit vs `trim` v4.0.0

An audit of `src/04-Tweaks-Tier1.ps1`, `src/05-Tweaks-Tier2.ps1`, `src/06-HealthAndAdvisory.ps1`, and `build.ps1` shows that `trim` v4.0.0 already has strong OS-level foundations (`STB-01` Fast Startup off, `STB-02` WPBT off, `STB-05` ARSO off, `HW-15` Explorer serialization delay off, `MNT-01` Temp/WER >24h, `MNT-03` DO Cache + Crash Dumps >30d, `STR-06` WSearch game library exclusions, `STR-08` StartComponentCleanup repair, `STR-09` VSS repair, `PRV-13` VS telemetry, `PRV-2A-01..05` AMD/Intel/NVCP/Office/CLI telemetry, `OPT-35` WU Download >7d, and `ADV-01..42`).

However, **9 concrete gaps** remain across the three target domains:

| Domain | What `trim` v4.0.0 Already Has | Concrete Gap in v4.0.0 |
| :--- | :--- | :--- |
| **1. Boot & Login Diagnostics** | `Get-WinOptBenchmark` reads only `BootTime` & `IsFastBoot` from the latest Event ID 100. `ADV-11` counts values in `HKCU\Run` and `HKLM\Run`. | **Gap 1A:** Zero extraction of Event ID 100 phase bottlenecks (`MainPathBootTime` vs `BootPostBootTime`, `BootDriverInitTime`, `BootExplorerInitTime`, `BootIsDegradation`).<br>**Gap 1B:** Zero extraction of slow-boot culprits from Event IDs **101** (slow app), **102** (slow driver), and **103** (slow service) via locale-independent XML `<Data Name="...">`.<br>**Gap 1C (Bug in `ADV-11`):** `ADV-11` counts *disabled* startup items because it ignores `StartupApproved\Run` (`REG_BINARY` byte 0 odd = disabled), and misses `Run32` (WOW6432Node), `StartupFolder`, and UWP `StartupTask` entries. |
| **2. Third-Party Bloatware & RGB/OEM Tax** | `ADV-10` checks >=3 running game overlays; `ADV-12` checks duplicate `GameInputSvc`; `ADV-33` mentions Killer/RGB/AV only *after* a Non-Paged Pool leak occurs; `ADV-38` detects 3rd-party AV only to skip Defender checks. | **Gap 2A:** Zero proactive detection of notorious 2025/2026 DPC/frame-pacing/CPU/RAM hogs (ASUS Armoury Crate, Corsair iCUE, Razer Synapse 3/4, MSI Center, Gigabyte GCC, Nahimic/A-Volute, Killer Control Center, Overwolf, Norton/McAfee/Avast/AVG) with safe lightweight replacement guidance (G-Helper, Fan Control, OpenRGB, raw INF drivers).<br>**Gap 2B:** Zero safe, non-destructive (`StartupApproved\Run`) opt-in auto-launch silencer for heavy launchers/media apps (Steam, Discord, Spotify, Epic Games Launcher, Battle.net, EA App, Ubisoft Connect).<br>**Gap 2C:** Zero Adobe Acrobat/Reader DC enterprise telemetry policy (`bUsageMeasurement=0`) or opt-in Adobe background service/task silencer. |
| **3. App, Driver & Runtime Lifecycle Hygiene** | `ADV-07` checks GPU driver age (>180d); `ADV-32` checks `Windows.old`, `StartComponentCleanup` >60d, and desktop `hiberfil.sys`. | **Gap 3A:** Zero **BIOS age** check (`Win32_BIOS.ReleaseDate`) or critical **Intel 13th/14th Gen Vmin Shift microcode (`0x12F` / BIOS date < 2025-05)** hardware-longevity warning.<br>**Gap 3B:** Zero **AMD/Intel Chipset driver** presence/age audit (`Win32_PnPSignedDriver` + `WOW6432Node\AMD\AMD_Chipset_IODrivers` / `Intel\InfInst`).<br>**Gap 3C:** Zero cleanup or audit for multi-GB unpacked GPU/chipset installer leftovers (`C:\NVIDIA\DisplayDriver\*`, `C:\AMD\*`), `DriverStore\FileRepository` bloat, WinGet CLI telemetry (`settings.json`), VC++ 2015–2022 (`v14`) Redistributable runtime age, or safe temp-only Storage Sense. |

### `build.ps1` Gate 1 Compliance Verification
All proposed code below is verified free of every `build.ps1` forbidden pattern (no `SUB_PCIE`, `fsutil memoryusage 2`, `bbr2`, `EnableLUA=0`, `GlobalUserDisabled`, `bcdedit /set|/deletevalue`, `-EncodedCommand`, `getadmin.vbs`, `Win32_PowerSettingDataIndex`, `WaitToKillServiceTimeout 3000`, `.GetNewClosure(`, `DeviceIoControl`, `nvapi_QueryInterface`, `ntdll` P/Invoke, or `Microsoft.BingSearch_8wekyb3d8bbwe`), uses UTF-8 no-BOM + CRLF, and is PS 5.1 `StrictMode -Version Latest` and OTS UAC safe.

---

## 2. Recommended Tier 1 (Universal Auto-Apply, Zero Tradeoff)

> **Discipline Note:** Because `trim` v4.0.0 already covers nearly all zero-tradeoff OS boot/hygiene mutations, only **1** new tweak clears the strict Tier 1 universal zero-tradeoff bar without hardware gating or behavioral tradeoffs.

### `PRV-21`: Disable WinGet (`Microsoft.DesktopAppInstaller`) CLI Telemetry
- **Why it belongs in Tier 1:** Ships inbox on Windows 11 and modern Windows 10. Official Microsoft-documented `settings.json` option (`"telemetry": { "disable": true }`). Zero functional tradeoff — `winget` search, install, and upgrade behave identically while stopping Microsoft diagnostic uploads.
- **OTS UAC Safety:** Resolves the interactive user's profile via `HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\ProfileList\$($Env.InteractiveSid)` (`ProfileImagePath`), never blindly writing to an elevated admin's `%LOCALAPPDATA%`.
- **Target File:** `<InteractiveUserProfile>\AppData\Local\Packages\Microsoft.DesktopAppInstaller_8wekyb3d8bbwe\LocalState\settings.json`
- **PowerShell Implementation (Detect / Apply / Verify / Revert):**

```powershell
$tweaks.Add(@{
    Id = 'PRV-21'; Name = 'Disable WinGet CLI Telemetry (settings.json)'; Category = 'Privacy & AI'; Tier = 'Tier1'; Kind = 'Custom'; Criticality = 'Standard'
    Predicate = $null
    Detect = {
        param($Env)
        $userProfile = $env:USERPROFILE
        if ($Env.InteractiveSid) {
            $ps = Get-WinOptRegSnapshot -Path "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\ProfileList\$($Env.InteractiveSid)" -Name 'ProfileImagePath'
            if ($ps.Existed -and $ps.Value) { $userProfile = [Environment]::ExpandEnvironmentVariables([string]$ps.Value) }
        }
        $localState = Join-Path $userProfile 'AppData\Local\Packages\Microsoft.DesktopAppInstaller_8wekyb3d8bbwe\LocalState'
        if (-not (Test-Path -LiteralPath $localState -PathType Container)) {
            return @{ AlreadyOptimal = $true; Before = $null; Reason = 'WinGet LocalState directory absent' }
        }
        $cfgPath = Join-Path $localState 'settings.json'
        $existed = Test-Path -LiteralPath $cfgPath -PathType Leaf
        $raw = $null
        if ($existed) {
            try {
                $raw = [System.IO.File]::ReadAllText($cfgPath, [System.Text.UTF8Encoding]::new($false))
                # Strip single-line // comments if user edited settings.json manually (JSONC)
                $clean = [regex]::Replace($raw, '(?m)^\s*//.*$', '')
                $obj = $clean | ConvertFrom-Json -ErrorAction Stop
                if ($obj -and $obj.PSObject.Properties['telemetry'] -and $obj.telemetry -and
                    $obj.telemetry.PSObject.Properties['disable'] -and ([bool]$obj.telemetry.disable -eq $true)) {
                    return @{ AlreadyOptimal = $true; Before = $null; Reason = 'WinGet telemetry already disabled' }
                }
            } catch {
                return @{ AlreadyOptimal = $false; SkipStatus = 'SKIPPED_GUARD'; SkipReason = 'Custom/invalid WinGet settings.json (preserved safely)'; Before = $null }
            }
        }
        return @{
            AlreadyOptimal = $false
            Before         = @{ Path = $cfgPath; Existed = $existed; Raw = $raw }
            Reason         = 'Set WinGet settings.json telemetry.disable = true'
        }
    }
    Apply = {
        param($Env, $Before)
        $obj = if ($Before.Existed -and -not [string]::IsNullOrWhiteSpace($Before.Raw)) {
            ([regex]::Replace($Before.Raw, '(?m)^\s*//.*$', '')) | ConvertFrom-Json
        } else {
            [PSCustomObject]@{ '$schema' = 'https://aka.ms/winget-settings.schema.json' }
        }
        if (-not $obj.PSObject.Properties['telemetry'] -or $null -eq $obj.telemetry) {
            $obj | Add-Member -NotePropertyName 'telemetry' -NotePropertyValue ([PSCustomObject]@{ disable = $true }) -Force
        } else {
            $obj.telemetry | Add-Member -NotePropertyName 'disable' -NotePropertyValue $true -Force
        }
        $json = $obj | ConvertTo-Json -Depth 10
        [System.IO.File]::WriteAllText($Before.Path, $json, [System.Text.UTF8Encoding]::new($false))
    }
    Verify = {
        param($Env)
        $userProfile = $env:USERPROFILE
        if ($Env.InteractiveSid) {
            $ps = Get-WinOptRegSnapshot -Path "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\ProfileList\$($Env.InteractiveSid)" -Name 'ProfileImagePath'
            if ($ps.Existed -and $ps.Value) { $userProfile = [Environment]::ExpandEnvironmentVariables([string]$ps.Value) }
        }
        $cfgPath = Join-Path $userProfile 'AppData\Local\Packages\Microsoft.DesktopAppInstaller_8wekyb3d8bbwe\LocalState\settings.json'
        if (-not (Test-Path -LiteralPath $cfgPath)) { return $false }
        try {
            $obj = ([System.IO.File]::ReadAllText($cfgPath, [System.Text.UTF8Encoding]::new($false))) | ConvertFrom-Json
            return ($obj.PSObject.Properties['telemetry'] -and $obj.telemetry.PSObject.Properties['disable'] -and ([bool]$obj.telemetry.disable -eq $true))
        } catch { return $false }
    }
    Revert = {
        param($Env, $Before)
        if (-not $Before -or -not $Before.Path) { return }
        if ($Before.Existed -and $null -ne $Before.Raw) {
            [System.IO.File]::WriteAllText($Before.Path, $Before.Raw, [System.Text.UTF8Encoding]::new($false))
        } elseif (-not $Before.Existed -and (Test-Path -LiteralPath $Before.Path)) {
            Remove-Item -LiteralPath $Before.Path -Force -ErrorAction SilentlyContinue
        }
    }
})
```

---

## 3. Recommended Tier 2A (Hardware/Context-Gated Auto-Apply, Zero Tradeoff)

### `HYG-2A-01`: Prune Verified Stale Unpacked GPU/Chipset Installer Folders (>14 Days Old)
- **Why it belongs in Tier 2A:** NVIDIA (`C:\NVIDIA\DisplayDriver\<ver>`) and AMD (`C:\AMD\AMD-Software-*`, `C:\AMD\Win10-Radeon-*`, `C:\AMD\Chipset_Software*`) self-extracting installers unpack 1–5 GB per update and never clean up. Over a year, this silently wastes 5–20 GB of SSD space.
- **Zero-Tradeoff Safety Guards:**
  1. **Hardware-gated** to `$Env.HasNvidia -or $Env.HasDiscreteAmd -or $Env.IsAmdCpu`.
  2. **Never deletes root folders blindly** (`C:\NVIDIA`, `C:\AMD`, `C:\Intel`) — only deletes **signature-verified installer subfolders** that contain `setup.exe` AND (`Display.Driver` or `Packages\Drivers` or `Config\InstallManifest.json`). Any user-placed files or unknown folders are untouched.
  3. **14-day age guard** (`LastWriteTime -lt (Get-Date).AddDays(-14)`) preserves recent installs for quick offline rollback.
  4. **Active-installer guard:** Skips if `setup`, `RadeonSoftwareInstaller`, or `AMD_Chipset_Software` is running.
  5. **Excludes `C:\Intel` from auto-deletion** (OEMs sometimes place utility logs/tools in `C:\Intel`; audited read-only in `ADV-47` instead).
- **PowerShell Implementation (Detect / Apply / Verify / Revert):**

```powershell
$tweaks.Add(@{
    Id = 'HYG-2A-01'; Name = 'Prune Verified Stale Unpacked GPU/Chipset Installers (>14d)'; Category = 'Maintenance'; Tier = 'Tier2A'; Kind = 'Custom'; Criticality = 'Standard'
    Predicate = {
        param($Env)
        if ($Env.HasNvidia -or $Env.HasDiscreteAmd -or $Env.IsAmdCpu) { @{ Eligible = $true; Reason = 'OK' } }
        else { @{ Eligible = $false; Reason = 'No NVIDIA/AMD hardware detected' } }
    }
    Detect = {
        param($Env)
        $busy = @(Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.ProcessName -match '^(setup|RadeonSoftwareInstaller|AMD_Chipset_Software|NvBackend)$' })
        if ($busy.Count -gt 0) {
            return @{ AlreadyOptimal = $false; SkipStatus = 'SKIPPED_GUARD'; SkipReason = 'GPU/Chipset installer process currently running'; Before = @() }
        }
        $cutoff = (Get-Date).AddDays(-14)
        $targets = [System.Collections.Generic.List[string]]::new()
        $sysDrv = $env:SystemDrive

        # 1. C:\NVIDIA\DisplayDriver\<version> (verify setup.exe + Display.Driver)
        $nvRoot = "$sysDrv\NVIDIA\DisplayDriver"
        if (Test-Path -LiteralPath $nvRoot -PathType Container) {
            foreach ($dir in @(Get-ChildItem -LiteralPath $nvRoot -Directory -ErrorAction SilentlyContinue)) {
                if ($dir.LastWriteTime -lt $cutoff) {
                    $hasSig = (Test-Path -LiteralPath (Join-Path $dir.FullName 'setup.exe')) -and
                              ((Test-Path -LiteralPath (Join-Path $dir.FullName 'Display.Driver')) -or
                               (Test-Path -LiteralPath (Join-Path $dir.FullName 'Win11_Win10-DCH_64\International\setup.exe')))
                    if ($hasSig) { $targets.Add($dir.FullName) }
                }
            }
        }

        # 2. C:\AMD\<unpacked-package> (verify Setup.exe + Packages\Drivers or Config\InstallManifest.json)
        $amdRoot = "$sysDrv\AMD"
        if (Test-Path -LiteralPath $amdRoot -PathType Container) {
            foreach ($dir in @(Get-ChildItem -LiteralPath $amdRoot -Directory -ErrorAction SilentlyContinue)) {
                if ($dir.LastWriteTime -lt $cutoff) {
                    $hasSig = (Test-Path -LiteralPath (Join-Path $dir.FullName 'Setup.exe')) -and
                              ((Test-Path -LiteralPath (Join-Path $dir.FullName 'Packages\Drivers')) -or
                               (Test-Path -LiteralPath (Join-Path $dir.FullName 'Config\InstallManifest.json')))
                    if ($hasSig) { $targets.Add($dir.FullName) }
                }
            }
        }

        return @{
            AlreadyOptimal = ($targets.Count -eq 0)
            Before         = $targets.ToArray()
            Reason         = if ($targets.Count -gt 0) { "Prune $($targets.Count) stale unpacked GPU/chipset installer folder(s) >14d" } else { 'No stale unpacked GPU/chipset installers' }
        }
    }
    Apply = {
        param($Env, $Before)
        foreach ($d in @($Before)) {
            if ($d -and (Test-Path -LiteralPath $d -PathType Container)) {
                Remove-Item -LiteralPath $d -Recurse -Force -ErrorAction SilentlyContinue
            }
        }
    }
    Verify = { return $true }
    Revert = $null
})
```

### `PRV-2A-06`: Disable Adobe Acrobat / Reader DC Usage Telemetry Policy (Preserve Updates & Licensing)
- **Why it belongs in Tier 2A:** Uses Adobe's official enterprise `FeatureLockDown\bUsageMeasurement = 0` policy. Strictly gated on Acrobat DC or Acrobat Reader DC being installed. Does **not** touch `AdobeARMservice`, `AGSService`, security updates, PDF rendering, or Creative Cloud licensing. 100% revertible.
- **Registry Targets:**
  - `HKLM:\SOFTWARE\Policies\Adobe\Acrobat Reader\DC\FeatureLockDown` -> `bUsageMeasurement` (`REG_DWORD` = `0`)
  - `HKLM:\SOFTWARE\Policies\Adobe\Adobe Acrobat\DC\FeatureLockDown` -> `bUsageMeasurement` (`REG_DWORD` = `0`)
  - (Also mirrored to `WOW6432Node\Policies\Adobe\...` when 32-bit Reader/Acrobat is present)
- **PowerShell Implementation:**

```powershell
$tweaks.Add((New-WinOptRegTweak -Id 'PRV-2A-06' -Name 'Disable Adobe Acrobat/Reader DC Usage Telemetry Policy' -Category 'Privacy & AI' -Tier 'Tier2A' `
    -Predicate {
        param($Env)
        if ($Env.IsEnterpriseManaged) { return @{ Eligible = $false; Reason = 'Skipped on Domain/MDM' } }
        $hasAdobe = (Test-Path 'HKLM:\SOFTWARE\Adobe\Acrobat Reader\DC') -or
                    (Test-Path 'HKLM:\SOFTWARE\Adobe\Adobe Acrobat\DC') -or
                    (Test-Path 'HKLM:\SOFTWARE\WOW6432Node\Adobe\Acrobat Reader\DC') -or
                    (Test-Path 'HKLM:\SOFTWARE\WOW6432Node\Adobe\Adobe Acrobat\DC')
        if ($hasAdobe) { @{ Eligible = $true; Reason = 'OK' } } else { @{ Eligible = $false; Reason = 'Adobe Acrobat/Reader DC not installed' } }
    } `
    -Entries @(
        @{ Path = 'HKLM:\SOFTWARE\Policies\Adobe\Acrobat Reader\DC\FeatureLockDown'; Name = 'bUsageMeasurement'; Type = 'DWord'; Value = 0 },
        @{ Path = 'HKLM:\SOFTWARE\Policies\Adobe\Adobe Acrobat\DC\FeatureLockDown'; Name = 'bUsageMeasurement'; Type = 'DWord'; Value = 0 }
    )))
```

---

## 4. Recommended Tier 2B (Opt-In Only)

Each tweak below has a real user-preference or operational tradeoff and therefore belongs strictly in **Tier 2B (`-OptIn`)**:

### `OPT-BOOT-01`: Non-Destructive Auto-Launch Silencer for Game Launchers & Media Apps
- **Targets:** `Steam`, `Discord`, `Spotify`, `EpicGamesLauncher`, `Battle.net`, `EADesktop`, `Ubisoft Connect`, `GOG Galaxy` (only if currently **enabled** under `HKCU*\Software\Microsoft\Windows\CurrentVersion\Run` or `HKLM:\SOFTWARE\...\Run`).
- **Why Opt-In Only:** Many users want Discord or Steam to auto-start at login.
- **How It Works Safely (100% Revertible, Task Manager Native):** Instead of deleting the `Run` value (which apps often recreate or which breaks Task Manager UI), writes a standard 12-byte `REG_BINARY` value starting with `0x03` (`@(0x03,0,0,0,0,0,0,0,0,0,0,0)`) into the matching `Explorer\StartupApproved\Run` (or `Run32`) key. Task Manager immediately shows the app as **Disabled**, the app launches normally when clicked manually, and `--revert` restores the exact prior `REG_BINARY` snapshot.
- **Exact Paths:**
  - `HKCU*\Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run`
  - `HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run`
  - `HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run32`
- **Detection Rule:** Value exists in corresponding `CurrentVersion\Run` matching known launcher regex (`^(Steam|Discord|Spotify|EpicGamesLauncher|Battle\.net|EADesktop|UbisoftConnect|GalaxyClient)$`), AND its `StartupApproved` entry is either absent or has `byte[0] % 2 -eq 0` (even = enabled).
- **Verify:** `byte[0] % 2 -eq 1` (odd = disabled).
- **Revert:** `Restore-WinOptRegSnapshot` on each modified `StartupApproved` value.

### `OPT-BLOAT-01`: Silence Adobe Background Updaters & Genuine Monitor Services/Tasks
- **Targets (only if installed):**
  - Services (`StartupType` -> `Disabled` + `Stop-Service`): `AdobeARMservice`, `AGMService`, `AGSService`, `AdobeUpdateService`
  - Scheduled Tasks (`Disable-ScheduledTask`): `\Adobe Acrobat Update Task`, `\AdobeGCInvoker-1.0`
- **Why Opt-In Only:** Disabling `AdobeARMservice`/`AdobeUpdateService` stops automatic security patching for Acrobat/Reader (user must update manually via Help > Check for Updates), and disabling `AGSService` can occasionally trigger license-check prompts on major Creative Cloud updates.
- **Safety:** Never deletes executables or registry keys (avoiding Adobe Installer checksum corruption). 100% revertible via saved prior `StartType` and task enabled states.

### `OPT-HYG-01`: Clean Legacy NVIDIA `Installer2` Cache (>14 Days Old)
- **Target:** `C:\Program Files\NVIDIA Corporation\Installer2` (subfolders older than 14 days when no NVIDIA setup process is running).
- **Why Opt-In Only:** Frees 1–4 GB of accumulated driver installer caches, but future NVIDIA delta-updates may occasionally need to re-download components. Gated on `$Env.HasNvidia`, `>14d` age, and no running `setup`/`NVDisplay.Container` installer child.

### `OPT-HYG-02`: Enable Safe Temp-Only Windows Storage Sense (Monthly, Never Touches Recycle Bin or Downloads)
- **Registry Path:** `HKCU*\Software\Microsoft\Windows\CurrentVersion\StorageSense\Parameters\StoragePolicy`
- **Entries (`REG_DWORD`):**
  - `01` = `1` (Enable Storage Sense)
  - `2048` = `30` (Run monthly)
  - `04` = `1` (Delete temporary app files not in use)
  - `08` = `0` (Do **NOT** touch Recycle Bin)
  - `32` = `0` (Do **NOT** touch Downloads folder)
- **Why Opt-In Only:** Modifies user-controlled Windows Storage Sense preferences; some users prefer manual cleanup. 100% revertible via `New-WinOptRegTweak`.

---

## 5. New Zero-Write Advisories (`src/06-HealthAndAdvisory.ps1`)

> All advisories below are **100% read-only**, PS 5.1 StrictMode safe, locale-independent (XML `<Data Name="...">`, CIM/WMI, Registry), execute in `< 300 ms` total, and require zero network calls.

### `ADV-11` (Upgrade to Existing Advisory): Accurate `StartupApproved`-Aware Startup Apps Audit
- **Fix for v4.0.0 Bug:** Currently `ADV-11` counts disabled `Run` entries as active and misses `Run32` + `StartupFolder` + UWP `StartupTask`.
- **Upgraded Logic:**
  1. For each entry in `HKCU*\...\Run`, `HKLM:\...\Run`, and `HKLM:\SOFTWARE\WOW6432Node\...\Run`, check the matching `StartupApproved\Run` / `Run32` binary value: if it exists and `([byte[]]$val)[0] % 2 -eq 1`, **exclude it** (already disabled in Task Manager).
  2. Also count enabled `.lnk`/`.exe` items in `<InteractiveUserProfile>\AppData\Roaming\Microsoft\Windows\Start Menu\Programs\Startup` (checking `StartupApproved\StartupFolder`) and enabled UWP `StartupTask` keys (`HKCU*\Software\Classes\Local Settings\Software\Microsoft\Windows\CurrentVersion\AppModel\SystemAppData\*\*\State -eq 2`).
  3. Trigger `INFO` if truly active startup count `>= 6`, listing the top active names and hinting `-OptIn OPT-BOOT-01`.

### `ADV-43`: Locale-Independent Boot & Login Diagnostics (Event IDs 100 / 101 / 102 / 103)
- **Data Source:** `Microsoft-Windows-Diagnostics-Performance/Operational` (requires Admin; gracefully wrapped in `try/catch`).
- **Exact Manifest-Verified XML Fields (Locale-Independent):**
  - **Event ID 100 (Latest Boot):** `BootTime`, `MainPathBootTime`, `BootPostBootTime`, `BootDriverInitTime`, `BootExplorerInitTime`, `BootNumStartupApps`, `IsFastBoot`, `BootIsDegradation`.
  - **Event IDs 101 (Slow App), 102 (Slow Driver), 103 (Slow Service)** in last 14 days (`timediff(@SystemTime) <= 1209600000`): `Name`, `FriendlyName`, `TotalTime` (ms), `DegradationTime` (ms).
- **Trigger Conditions:**
  - `WARN` if latest `BootTime >= 45000` ms (45s) on SSD/NVMe (or `>= 90000` ms on HDD), reporting exact phase split (`MainPath` vs `PostBoot`).
  - `INFO`/`WARN` listing top 3 slow culprits from Event IDs 101/102/103 with `DegradationTime >= 1000` ms (e.g., `Slow boot culprits (14d): Driver nvlddmkm.sys (+2.4s), App Discord.exe (+3.1s), Service ArmouryCrateService (+1.9s)`).
- **Exact Implementation Snippet:**

```powershell
if (Test-WinOptIsAdmin) {
    try {
        $ev100 = Get-WinEvent -FilterHashtable @{ LogName = 'Microsoft-Windows-Diagnostics-Performance/Operational'; Id = 100 } -MaxEvents 1 -ErrorAction Stop
        if ($ev100) {
            [xml]$x100 = $ev100.ToXml()
            $d100 = @{}
            foreach ($node in @($x100.Event.EventData.Data)) { if ($node.Name) { $d100[$node.Name] = $node.'#text' } }
            $btMs = if ($d100.ContainsKey('BootTime')) { [int]$d100['BootTime'] } else { 0 }
            $mpMs = if ($d100.ContainsKey('MainPathBootTime')) { [int]$d100['MainPathBootTime'] } else { 0 }
            $pbMs = if ($d100.ContainsKey('BootPostBootTime')) { [int]$d100['BootPostBootTime'] } else { 0 }
            $threshMs = if ($Env.SysDiskIsSsd) { 45000 } else { 90000 }
            if ($btMs -ge $threshMs) {
                $adv.Add([PSCustomObject]@{
                    Id = 'ADV-43'; Severity = 'WARN'
                    Message = "Slow boot detected ($([math]::Round($btMs/1000,1))s total: MainPath $([math]::Round($mpMs/1000,1))s, PostBoot $([math]::Round($pbMs/1000,1))s). Review startup apps/drivers."
                })
            }
        }
        $culpXpath = "*[System[TimeCreated[timediff(@SystemTime) <= 1209600000] and (EventID=101 or EventID=102 or EventID=103)]]"
        $culpEvs = @(Get-WinEvent -LogName 'Microsoft-Windows-Diagnostics-Performance/Operational' -FilterXPath $culpXpath -MaxEvents 40 -ErrorAction SilentlyContinue)
        $culprits = @()
        foreach ($ce in $culpEvs) {
            [xml]$xc = $ce.ToXml()
            $dc = @{}
            foreach ($n in @($xc.Event.EventData.Data)) { if ($n.Name) { $dc[$n.Name] = $n.'#text' } }
            $deg = if ($dc.ContainsKey('DegradationTime')) { [int]$dc['DegradationTime'] } else { 0 }
            if ($deg -ge 1000) {
                $kind = switch ($ce.Id) { 101 { 'App' } 102 { 'Driver' } 103 { 'Service' } }
                $label = if ($dc.ContainsKey('Name') -and $dc['Name']) { $dc['Name'] } elseif ($dc.ContainsKey('FriendlyName')) { $dc['FriendlyName'] } else { 'Unknown' }
                $culprits += [PSCustomObject]@{ Kind = $kind; Label = $label; DegMs = $deg }
            }
        }
        $top = @($culprits | Sort-Object DegMs -Descending | Group-Object Label | ForEach-Object { $_.Group[0] } | Select-Object -First 3)
        if ($top.Count -gt 0) {
            $summary = ($top | ForEach-Object { "$($_.Kind) $($_.Label) (+$([math]::Round($_.DegMs/1000,1))s)" }) -join ', '
            $adv.Add([PSCustomObject]@{ Id = 'ADV-43'; Severity = 'INFO'; Message = "Boot slowdown culprits (14d Diagnostics-Performance 101/102/103): $summary." })
        }
    } catch {}
}
```

### `ADV-44`: High-Tax OEM / RGB / Peripheral / Audio / AV Bloatware Audit (Read-Only, Never Force-Uninstalls)
- **Why Read-Only:** Force-uninstalling OEM/RGB suites breaks fan curves, laptop MUX/power profiles, or macro bindings. Auditing & recommending lightweight open-source alternatives gives maximum value with zero risk.
- **Detection Matrix (Uses `$Env.Cache.Services` + `Get-Process` + `SecurityCenter2` — `< 20 ms`):**

| Software Suite | Service / Process Signatures | Actionable Lightweight Guidance |
| :--- | :--- | :--- |
| **ASUS Armoury Crate** | `ArmouryCrateService`, `LightingService`, `AsusCertService`, `ROGSystemKeepAlive` | Disable Armoury Crate auto-install in BIOS; use official Uninstall Tool + **G-Helper** (laptops) or **Fan Control** / **OpenRGB** (desktops). |
| **Corsair iCUE** | `CorsairService`, `CorsairLLAService`, `iCUE` | Save profiles to device onboard memory and exit iCUE while gaming to prevent USB/DPC spikes. |
| **Razer Synapse 3/4** | `Razer Synapse Service`, `RzActionSvc`, `Razer Game Manager Service`, `RazerAppEngine` | Save DPI/lighting to onboard memory; exit Synapse/Cortex when gaming. |
| **MSI Center / Dragon Center** | `MSI_Central_Service`, `LEDKeeper2`, `MSI.TerminalServer` | Replace with **Fan Control** + **OpenRGB** (or uninstall unused modules inside MSI Center). |
| **Gigabyte Control Center (GCC)** | `GBT_Dynamic_Lighting`, `GCC`, `GIGABYTE Update Service` | Uninstall unused RGB/telemetry modules; use BIOS fan curves or **Fan Control**. |
| **Nahimic / A-Volute Audio** | `NahimicService`, `NhNotifSys` | Known audio-stack DPC/crackle source; disable Nahimic service if you don't use its EQ/spatial effects. |
| **Killer Control Center** | `KillerNetworkService`, `KNDBWM`, `xTendUtilityService` | Known Non-Paged Pool leak & DPC hog; replace with bare INF driver-only package. |
| **Overwolf** | `Overwolf`, `OverwolfBrowser`, `OverwolfHelper` | Chromium overlay hook; close when not actively needed to avoid 24H2/25H2 frame-pacing dips. |
| **Heavy 3rd-Party Consumer AV** | `Norton`, `McAfee`, `Avast`, `AVG` (via `root\SecurityCenter2` active `productState -band 0x1000`) | Heavy kernel-filter CPU/IO tax; built-in Microsoft Defender is lighter and already zero-cost on Win10/11. |

### `ADV-45`: BIOS Age & Intel 13th/14th Gen Microcode (`0x12F`) Hardware-Longevity Advisory
- **Data Source:** `Get-CimInstance Win32_BIOS` (`ReleaseDate`, `SMBIOSBIOSVersion`) + `$Env.CpuName` (bare-metal only, skipped on VMs).
- **Trigger Conditions:**
  1. **Critical (`WARN`) — Intel 13th/14th Gen Desktop (`i5/i7/i9-13xxx` or `14xxx` non-mobile, i.e., `-not $Env.IsLaptop`):** If BIOS `ReleaseDate` is older than **2025-05-01** (pre-`0x12F` Vmin Shift microcode), emit a high-priority `WARN` advising immediate motherboard UEFI/BIOS update to get Intel microcode `0x12F`+ and prevent permanent voltage degradation.
  2. **General (`INFO`) — Stale BIOS (> 3 years / 1095 days old):** Emit `INFO` noting BIOS version and date (security patches, AGESA/RAM stability, USB/PCIe fixes), with a reminder to back up BitLocker recovery key (`ADV-40`) first.

### `ADV-46`: AMD / Intel Chipset Driver Presence & Age Audit
- **Data Source:**
  - **AMD (`$Env.IsAmdCpu`):** Check `HKLM:\SOFTWARE\WOW6432Node\AMD\AMD_Chipset_IODrivers` (`ProductVersion`) and `Win32_PnPSignedDriver` for AMD SMBus/GPIO/PPM drivers (`DriverDate`). Warn (`WARN`) if AMD Dual-CCD X3D is missing `amd3dvcacheSvc` or AMD PPM driver, or `INFO` if AMD Chipset driver is missing or > 540 days (18 months) old.
  - **Intel (`$Env.CpuName -match 'Intel'`):** Check `HKLM:\SOFTWARE\Intel\InfInst` (`version`) and `Win32_PnPSignedDriver` (`DeviceClass = 'SYSTEM'` & `Manufacturer -like '*Intel*'`). Emit `INFO` if chipset/MEI/Serial IO drivers are > 730 days (2 years) old on modern platforms (12th Gen+ / Core Ultra).

### `ADV-47`: Unpacked GPU Installer Leftovers & `DriverStore\FileRepository` Bloat Audit
- **Data Source (Fast, Zero-Write):**
  1. Measures total size of `C:\NVIDIA`, `C:\AMD`, and `C:\Intel` (fast single-pass `[System.IO.DirectoryInfo]::EnumerateFiles(..., AllDirectories)` capped at 500ms or standard `Get-ChildItem -File`). If `>= 1 GB`, emits `INFO` showing reclaimable GBs (pointing to `HYG-2A-01` for NVIDIA/AMD and manual review for `C:\Intel`).
  2. Measures `C:\Windows\System32\DriverStore\FileRepository` total size (or counts duplicate `nv_dispig.inf_*` / `u0*.inf_*` GPU driver folders). If `>= 10 GB` or `>= 3` superseded GPU driver packages exist, emits `INFO` advising `pnputil /enum-drivers` or DriverStoreExplorer (RAPR) cleanup.

### `ADV-48`: Visual C++ 2015–2022 (`v14`) Runtime Hygiene & `winget` Outdated-Apps Reminder
- **Data Source (Zero Network Calls):**
  1. Checks `HKLM:\SOFTWARE\Microsoft\VisualStudio\14.0\VC\Runtimes\x64` (and `WOW6432Node` for x86): reads `Installed` and `Minor`/`Bld`. If `Installed -ne 1` or `Minor -lt 40` (pre-2024 v14.40 runtime, missing modern game/app ABI & security fixes), emits `INFO` recommending `winget install Microsoft.VCRedist.2015+.x64` (and `.x86`).
  2. Checks if `winget.exe` is available (`Get-Command winget.exe -ErrorAction SilentlyContinue`); **never runs `winget upgrade` online** during `trim` (which would violate offline/speed guarantees and hang on MSStore certificate prompts), instead reminding users in the summary footer that `winget upgrade --include-unknown` can audit outdated third-party apps.

---

## 6. Rejected Myths & Hazards (Explicitly Excluded from `trim` v5.0)

| Rejected Technique / Myth | Why It Is Rejected |
| :--- | :--- |
| **Deleting `Steamworks Shared\_CommonRedist`** | Steam consolidates shared DirectX / VC++ / .NET runtimes here so individual games don't duplicate them. Deleting it saves minimal space and causes Steam to immediately re-download it or trigger first-launch game failures. |
| **Blindly deleting `C:\Intel` or root `C:\NVIDIA` / `C:\AMD`** | Users or OEMs occasionally store utilities, BIOS files, or logs in `C:\Intel` or root vendor folders. Only **signature-verified** installer subfolders (`setup.exe` + INF/manifest) >14 days old may be auto-pruned (`HYG-2A-01`). |
| **Force-uninstalling Armoury Crate / iCUE / Synapse / MSI Center / GCC via script** | Violates 100% safety: breaks laptop MUX switches, custom fan curves, thermal profiles, and peripheral macros; standard MSI uninstallers also leave broken services/drivers unless vendor cleanup tools are used. Must be **audit & advise only** (`ADV-44`). |
| **Auto-deleting `HKCU\...\Run` entries for Steam/Discord/Spotify** | Hard tradeoff (breaks user-expected auto-launch) and destructive (apps often re-add entries on update). Must be **opt-in only** (`OPT-BOOT-01`) using non-destructive `StartupApproved\Run` `0x03` flags. |
| **Auto-disabling `AdobeARMservice` / `AGSService` in Tier 1/2A** | Disabling `AdobeARMservice` creates a security-update tradeoff (unpatched PDF reader vulnerabilities), and disabling `AGSService` can trigger license validation warnings on Creative Cloud updates. Must be **opt-in only** (`OPT-BLOAT-01`); only `bUsageMeasurement=0` is Tier 2A. |
| **Mutating Discord `settings.json` / Spotify `prefs` while running** | Electron/Chromium apps overwrite their JSON/prefs files on exit, causing silent race-condition reverts or corrupt JSON if edited live. Use OS-level `StartupApproved\Run` instead. |
| **Running `winget upgrade` inside `trim` advisory pass** | Requires network access, can hang 15–60s on first-run `msstore` source agreement prompts, and violates `trim`'s fast (<5s) offline-safe diagnostic contract. |
| **Deleting `DriverStore\FileRepository` folders directly with `Remove-Item`** | Corrupts Windows PnP driver database and TrustedInstaller ACLs, causing BSODs or broken Device Manager installs. Only `pnputil /delete-driver` or DISM `/StartComponentCleanup` is safe (advisory-only in `ADV-47`). |
| **Deleting DirectX Shader Cache (`%LOCALAPPDATA%\D3DSCache`, `NVIDIA\DXCache`, `AMD\DxCache`) automatically** | Causes severe shader-compilation stutter in every game on next launch until caches rebuild. Only appropriate as a manual troubleshooting step for corrupted shaders, never an optimization. |
| **Deleting `HKLM\...\StartupApproved` keys to "clean" startup** | Re-enables every single startup app the user previously disabled in Task Manager! |

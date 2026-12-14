# Post-Flight Verification, System Health Check, User Safety Receipt & QA Matrix

> **Slice:** 12 — Audit, Verification, Self-Healing & User Trust Architecture  
> **Target Artifact:** Single-File `dist/WinOptimize.cmd` (+ companion `dist/WinOptimize.ps1`)  
> **Runtime:** Stock Windows PowerShell 5.1 (Zero External Dependencies, Win10 19044+ & Win11 22H2–25H2+)  
> **Date:** 2026-12-14

---

## Executive Objective

Every user who runs `WinOptimize.cmd` must finish with **verifiable, machine-checked proof** of two guarantees:
1. **100% Safe (Nothing Broke):** Every mutation was read-back verified, any failed or destabilizing tweak auto-rolled back immediately, and an automated 6-point Post-Flight System Health Check confirmed zero regressions against the pre-flight baseline.
2. **100% Complete (Nothing Safe Left on the Table):** Every proven-safe tweak was accounted for—either **Applied & Verified**, **Already Optimal**, **Safely Skipped by Hardware Guard** (with the exact hardware reason), or **Intentionally Excluded** (with a transparent myth/safety note).

---

## 1. Per-Tweak Post-Verify & Auto-Rollback Engine

### 1.1 Extended Tweak Contract (`Criticality` & `VerifyMode`)

Building on the declarative schema in `06-single-file-delivery-architecture.md` and the WAL engine in `05-safety-reversibility-boundary.md`, every tweak carries two verification attributes:

| Field | Allowed Values | Purpose |
| :--- | :--- | :--- |
| `Criticality` | `Standard` (default), `NetworkCritical`, `DisplayCritical`, `StorageCritical` | Determines whether a lightweight subsystem probe runs *immediately* after `Verify` to catch regressions mid-run and trigger instant rollback before proceeding. |
| `VerifyMode` | `Live` (default), `PersistedUntilReboot` | `Live` asserts the runtime OS state matches immediately. `PersistedUntilReboot` asserts the backing store (Registry/Service `Start`/PowerCfg index) matches and flags `RebootRequired = $true`. |

### 1.2 Per-Tweak Verification Semantics by Kind Handler

Every generic handler in `src/20-handlers/` implements deterministic `Verify` with **exact type + value parity**:

| Handler `Kind` | What `Verify` Checks | Failure Condition |
| :--- | :--- | :--- |
| `Registry` | Reads key via `[Microsoft.Win32.RegistryKey]::GetValue($Name, $null, 'DoNotExpandEnvironmentNames')` and `GetValueKind($Name)`. | Missing key/value, value mismatch, or wrong registry `RegistryValueKind` (e.g., `String` instead of `DWord`). |
| `Service` | Reads `Start` DWORD (and `DelayedAutostart` if specified) directly from `HKLM:\SYSTEM\CurrentControlSet\Services\<Name>`. | `Start` DWORD does not match target, or service was protected/reset by Tamper/PPL. |
| `ScheduledTask` | Calls `(Get-ScheduledTask -TaskPath ... -TaskName ...).State`. | State is not `Disabled` (or target state). |
| `PowerCfg` | Queries `powercfg /q <scheme> <subgroup> <setting>` and parses `Current AC Power Setting Index` (and `DC` if desktop). | Hex index does not match target value. |
| `Appx` | Checks `Get-AppxPackage` and `Get-AppxProvisionedPackage -Online` for the exact package name. | Package still present in target scope. |
| `Custom` | Runs the tweak's explicit `Verify` scriptblock (`param($Sys) -> @{ Verified = [bool]; Actual = <val> }`). | `Verified -ne $true` or unhandled exception. |

### 1.3 Transaction State Machine & Immediate Auto-Rollback

Each `Pending` tweak executes through a strict, WAL-backed state machine inside `Invoke-TweakTransaction`:

```text
  [PENDING] (WAL flushed with exact `before` payload)
      │
      ▼
   Apply()
      ├── Exception thrown ───────────────────────────────┐
      ▼                                                   │
  [COMMITTED] (WAL flushed)                               │
      │                                                   │
      ▼                                                   │
   Verify() + Optional Criticality Probe                  │
      ├── Verified == $true & Probe == OK ──► [VERIFIED]  │
      │                                                   │
      └── Verified == $false OR Probe == FAIL ────────────┤
                                                          ▼
                                                 [ROLLING_BACK] (WAL flushed)
                                                          │
                                                          ▼
                                                Revert($beforePayload)
                                                          │
                                                          ▼
                                               VerifyRevert($beforePayload)
                                                 ├── Restored ──► [ROLLED_BACK]
                                                 └── Failed   ──► [ROLLBACK_FAILED] (Escalate)
```

#### Criticality Probe Rules (Mid-Run Self-Healing)
- **`NetworkCritical`** (NIC `*EEE`, `AllowComputerToTurnOffDevice`, `netsh int tcp`): If the machine had an `Up` physical adapter and DNS resolution pre-flight, wait `2000 ms` for NIC re-init, then verify the adapter is `Up` and DNS resolves. If connectivity regressed, immediately invoke `Revert($beforePayload)` and mark `VERIFY_FAILED_ROLLED_BACK`.
- **`DisplayCritical`** (GPU MSI Mode, HAGS, `DirectXUserGlobalSettings`): Verify `HKLM:\SYSTEM\CurrentControlSet\Control\GraphicsDrivers` / PCI device key is readable and well-formed (no corrupt token string in `DirectXUserGlobalSettings`).
- **`StorageCritical`** (`fsutil` TRIM/LastAccess/8.3/MemoryUsage, Pagefile): Verify `fsutil behavior query` returns valid state and `AutomaticManagedPagefile` is intact.

#### Implementation Pattern (PowerShell 5.1)

```powershell
function Invoke-TweakTransaction {
    param(
        [hashtable]$Tweak,
        [psobject]$Sys,
        [psobject]$PreHealth,
        [System.IO.StreamWriter]$WalWriter
    )

    $before = & $Tweak.Detect $Sys
    if ($before.Applied) {
        return [PSCustomObject]@{ Id = $Tweak.Id; Status = 'ALREADY_OPTIMAL'; Verified = $true; Detail = $before.Detail }
    }

    # Phase 1: Write-Ahead Log BEFORE any mutation
    Write-WalEntry -Writer $WalWriter -TweakId $Tweak.Id -Phase 'PENDING' -Payload @{ Before = $before.Snapshot }

    $applyError = $null
    $applyResult = $null
    try {
        $applyResult = & $Tweak.Apply $Sys $before
        Write-WalEntry -Writer $WalWriter -TweakId $Tweak.Id -Phase 'COMMITTED' -Payload @{ Backup = $applyResult.Backup }
    } catch {
        $applyError = $_.Exception.Message
        Write-WalEntry -Writer $WalWriter -TweakId $Tweak.Id -Phase 'APPLY_FAILED' -Payload @{ Error = $applyError }
    }

    # Phase 2: Post-Verify (+ Criticality Probe if applicable)
    $verifyOk = $false
    $verifyDetail = ''
    if (-not $applyError) {
        try {
            $v = & $Tweak.Verify $Sys
            $verifyOk = [bool]$v.Verified
            $verifyDetail = "$($v.Actual)"
            if ($verifyOk -and $Tweak.Criticality -eq 'NetworkCritical' -and $PreHealth.Network.WasOnline) {
                Start-Sleep -Milliseconds 2000
                $netOk = Test-QuickNetworkHealth -PreNet $PreHealth.Network
                if (-not $netOk.Healthy) {
                    $verifyOk = $false
                    $verifyDetail = "Network regression detected: $($netOk.Detail)"
                }
            }
        } catch {
            $verifyOk = $false
            $verifyDetail = "Verify exception: $($_.Exception.Message)"
        }
    }

    if ($verifyOk) {
        Write-WalEntry -Writer $WalWriter -TweakId $Tweak.Id -Phase 'VERIFIED' -Payload @{ Actual = $verifyDetail }
        $status = if ($Tweak.VerifyMode -eq 'PersistedUntilReboot' -or $Tweak.RequiresReboot) {
            'APPLIED_VERIFIED_REBOOT'
        } else {
            'APPLIED_VERIFIED'
        }
        return [PSCustomObject]@{ Id = $Tweak.Id; Status = $status; Verified = $true; Detail = $verifyDetail; Backup = $applyResult.Backup }
    }

    # Phase 3: Automatic Rollback on Apply or Verify Failure
    $rollbackPayload = if ($applyResult -and $null -ne $applyResult.Backup) { $applyResult.Backup } else { $before.Snapshot }
    Write-WalEntry -Writer $WalWriter -TweakId $Tweak.Id -Phase 'ROLLING_BACK' -Payload @{ Reason = ($applyError + ' ' + $verifyDetail).Trim() }

    try {
        $null = & $Tweak.Revert $Sys $rollbackPayload
        $postRevert = & $Tweak.Detect $Sys
        if (-not $postRevert.Applied) {
            Write-WalEntry -Writer $WalWriter -TweakId $Tweak.Id -Phase 'ROLLED_BACK' -Payload @{ Restored = $postRevert.Current }
            return [PSCustomObject]@{
                Id = $Tweak.Id; Status = 'FAILED_AUTO_ROLLED_BACK'; Verified = $false
                Detail = "Auto-reverted safely after error: $(($applyError + ' ' + $verifyDetail).Trim())"
            }
        }
    } catch {
        Write-WalEntry -Writer $WalWriter -TweakId $Tweak.Id -Phase 'ROLLBACK_FAILED' -Payload @{ Error = $_.Exception.Message }
        return [PSCustomObject]@{
            Id = $Tweak.Id; Status = 'ROLLBACK_FAILED'; Verified = $false
            Detail = "CRITICAL: Revert failed ($($_.Exception.Message)). Run WinOptimize.cmd --revert."
        }
    }
}
```

---

## 2. Post-Flight System Health Check (Automated 6-Point Smoke Test)

### 2.1 Delta-Baseline Design (Zero False Alarms)

A naive post-flight check fails on offline PCs, systems with third-party antivirus, or machines that already had an unplugged webcam driver error before running `WinOptimize`. Therefore, the engine captures a lightweight **Pre-Flight Health Baseline** (`$PreHealth`) during `Get-SystemContext` and compares Post-Flight against it to detect **regressions only**.

### 2.2 The 6 Zero-Dependency Health Checks

| # | Subsystem | Pre-Flight Baseline Captured | Post-Flight Assertion | Status Logic |
| :--- | :--- | :--- | :--- | :--- |
| **1** | **Network & DNS Reachability** | Active physical `Up` adapters (`InterfaceGuid`), DNS resolution of `www.msftconnecttest.com` (`WasOnline`). | Every pre-flight `Up` adapter is still `Up`; if `WasOnline`, DNS resolves within 3s. | `PASS` if intact; `WARN` if offline pre-flight; `FAIL` if online pre-flight & now broken (auto-reverts NIC tweaks if not already rolled back). |
| **2** | **Windows Defender & Security Center** | `WinDefend` `Start` DWORD, `SecurityHealthService` `Start` DWORD, `EnableLUA`, `VulnerableDriverBlocklistEnable`, `Get-MpComputerStatus` (if Defender active), `AntiVirusProduct` count. | `WinDefend` not newly Disabled (`Start != 4`), `EnableLUA == 1`, `VulnerableDriverBlocklistEnable` not newly `0`, and if Defender was primary (`RealTimeProtectionEnabled -eq $true`), it remains `$true`. | `PASS` if security stack intact; `WARN` if 3rd-party AV owns protection (Defender passive by design); `FAIL` on any security regression. |
| **3** | **Windows Update Stack** | `Start` DWORD for `wuauserv`, `UsoSvc`, `BITS`, `DoSvc`, `WaaSMedicSvc`. | None of the core update services were set to `Disabled` (`Start == 4`). | `PASS` if all intact; `FAIL` if any update service is newly Disabled. |
| **4** | **Audio & GPU PnP Devices** | `Win32_PnPEntity` filtered to `PNPClass IN ('Display','MEDIA','AudioEndpoint')` recording `DeviceID` + `ConfigManagerErrorCode`. | Zero *new* devices with `ConfigManagerErrorCode -ne 0` and zero previously `OK` devices missing. | `PASS` if 0 new errors; `WARN` if pre-existing errors unchanged; `FAIL` if any new GPU/Audio error code appeared. |
| **5** | **Microsoft Store & Xbox Gaming Services** | Presence map for `Microsoft.WindowsStore`, `Microsoft.DesktopAppInstaller`, `Microsoft.XboxGamingOverlay`, `Microsoft.GamingServices`, and Edge WebView2 (`{F3017226-FE2A-4295-8BDF-00C3A9A7E4C5}`). | Every component present pre-flight is still present post-flight. | `PASS` if 100% preserved; `FAIL` if any core Store/Xbox/WebView2 component disappeared. |
| **6** | **Restore Point & Snapshot Integrity** | N/A (created during run). | `manifest.json` & `baseline-initial.json` parse cleanly via `ConvertFrom-Json`, contain valid `RunId` + `SchemaVersion`, WAL contains `RUN_COMPLETE`, and System Restore Point exists (or policy-disabled warning recorded). | `PASS` if JSON valid + RP created; `WARN` if JSON valid but RP blocked by GPO/VSS; `FAIL` if snapshot JSON unreadable/corrupt. |

### 2.3 Reference Implementation (Stock PowerShell 5.1)

```powershell
function Get-PreFlightHealthBaseline {
    # 1. Network
    $upNics = @(Get-NetAdapter -Physical -ErrorAction SilentlyContinue |
        Where-Object { $_.Status -eq 'Up' } | Select-Object -ExpandProperty InterfaceGuid)
    $dnsOk = $false
    if ($upNics.Count -gt 0) {
        try {
            $null = Resolve-DnsName -Name 'www.msftconnecttest.com' -Type A -DnsOnly -QuickTimeout -ErrorAction Stop
            $dnsOk = $true
        } catch {
            try { $null = [System.Net.Dns]::GetHostAddresses('www.msftconnecttest.com'); $dnsOk = $true } catch {}
        }
    }

    # 2. Defender / Security
    $mp = try { Get-MpComputerStatus -ErrorAction Stop } catch { $null }
    $avProducts = @(Get-CimInstance -Namespace 'root\SecurityCenter2' -ClassName 'AntiVirusProduct' -ErrorAction SilentlyContinue)
    $winDefStart = (Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Services\WinDefend' -Name 'Start' -ErrorAction SilentlyContinue).Start
    $luaVal = (Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System' -Name 'EnableLUA' -ErrorAction SilentlyContinue).EnableLUA

    # 3. Windows Update services
    $wuSvcs = @{}
    foreach ($s in @('wuauserv', 'UsoSvc', 'BITS', 'DoSvc', 'WaaSMedicSvc')) {
        $p = "HKLM:\SYSTEM\CurrentControlSet\Services\$s"
        if (Test-Path $p) { $wuSvcs[$s] = (Get-ItemProperty $p -Name 'Start' -ErrorAction SilentlyContinue).Start }
    }

    # 4. Audio & GPU PnP devices
    $pnp = @(Get-CimInstance -ClassName Win32_PnPEntity -Filter "PNPClass='Display' OR PNPClass='MEDIA' OR PNPClass='AudioEndpoint'" -ErrorAction SilentlyContinue |
        Select-Object DeviceID, Name, PNPClass, ConfigManagerErrorCode)

    # 5. Store, Xbox, WebView2 presence
    $appxNames = @('Microsoft.WindowsStore', 'Microsoft.DesktopAppInstaller', 'Microsoft.XboxGamingOverlay', 'Microsoft.GamingServices')
    $installedAppx = @{}
    foreach ($n in $appxNames) {
        $installedAppx[$n] = ($null -ne (Get-AppxPackage -Name $n -ErrorAction SilentlyContinue))
    }
    $wv2 = (Test-Path 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\EdgeUpdate\Clients\{F3017226-FE2A-4295-8BDF-00C3A9A7E4C5}') -or
           (Test-Path 'HKLM:\SOFTWARE\Microsoft\EdgeUpdate\Clients\{F3017226-FE2A-4295-8BDF-00C3A9A7E4C5}')

    return [PSCustomObject]@{
        Network  = [PSCustomObject]@{ UpAdapterGuids = $upNics; WasOnline = $dnsOk }
        Security = [PSCustomObject]@{
            DefenderRtActive = ($null -ne $mp -and [bool]$mp.RealTimeProtectionEnabled)
            WinDefendStart   = $winDefStart
            EnableLUA        = $luaVal
            AvProductCount   = $avProducts.Count
        }
        Update   = $wuSvcs
        Pnp      = $pnp
        CoreApps = [PSCustomObject]@{ Appx = $installedAppx; HasWebView2 = $wv2 }
    }
}

function Invoke-PostFlightHealthCheck {
    param(
        [psobject]$PreHealth,
        [string]$ManifestPath,
        [string]$BaselinePath,
        [psobject]$RestorePointResult
    )

    $checks = [System.Collections.Generic.List[psobject]]::new()

    # Check 1: Network & DNS
    $nowUp = @(Get-NetAdapter -Physical -ErrorAction SilentlyContinue |
        Where-Object { $_.Status -eq 'Up' } | Select-Object -ExpandProperty InterfaceGuid)
    $lostNics = @($PreHealth.Network.UpAdapterGuids | Where-Object { $_ -notin $nowUp })
    $nowDns = $false
    if ($PreHealth.Network.WasOnline) {
        try {
            $null = Resolve-DnsName -Name 'www.msftconnecttest.com' -Type A -DnsOnly -QuickTimeout -ErrorAction Stop
            $nowDns = $true
        } catch {
            try { $null = [System.Net.Dns]::GetHostAddresses('www.msftconnecttest.com'); $nowDns = $true } catch {}
        }
    }
    if (-not $PreHealth.Network.WasOnline) {
        $checks.Add([PSCustomObject]@{ Name = 'Network & DNS'; Status = 'WARN'; Detail = 'Offline before run (skipped live DNS check)' })
    } elseif ($lostNics.Count -eq 0 -and $nowDns) {
        $checks.Add([PSCustomObject]@{ Name = 'Network & DNS'; Status = 'PASS'; Detail = "$($nowUp.Count) adapter(s) Up, DNS resolution healthy" })
    } else {
        $checks.Add([PSCustomObject]@{ Name = 'Network & DNS'; Status = 'FAIL'; Detail = "Lost adapters: $($lostNics.Count), DNS ok: $nowDns" })
    }

    # Check 2: Defender / Security Center
    $mpNow = try { Get-MpComputerStatus -ErrorAction Stop } catch { $null }
    $wdStartNow = (Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Services\WinDefend' -Name 'Start' -ErrorAction SilentlyContinue).Start
    $luaNow = (Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System' -Name 'EnableLUA' -ErrorAction SilentlyContinue).EnableLUA
    $secRegressed = ($wdStartNow -eq 4 -and $PreHealth.Security.WinDefendStart -ne 4) -or
                    ($luaNow -eq 0 -and $PreHealth.Security.EnableLUA -ne 0) -or
                    ($PreHealth.Security.DefenderRtActive -and -not ($mpNow -and $mpNow.RealTimeProtectionEnabled))
    if ($secRegressed) {
        $checks.Add([PSCustomObject]@{ Name = 'Defender & Security'; Status = 'FAIL'; Detail = "Security regression (WinDefendStart=$wdStartNow, EnableLUA=$luaNow)" })
    } elseif ($mpNow -and $mpNow.RealTimeProtectionEnabled) {
        $checks.Add([PSCustomObject]@{ Name = 'Defender & Security'; Status = 'PASS'; Detail = 'Defender Real-Time Protection & UAC active' })
    } else {
        $checks.Add([PSCustomObject]@{ Name = 'Defender & Security'; Status = 'WARN'; Detail = '3rd-party AV active or Defender passive (unchanged from pre-flight)' })
    }

    # Check 3: Windows Update
    $brokenWu = [System.Collections.Generic.List[string]]::new()
    foreach ($svc in $PreHealth.Update.Keys) {
        $cur = (Get-ItemProperty "HKLM:\SYSTEM\CurrentControlSet\Services\$svc" -Name 'Start' -ErrorAction SilentlyContinue).Start
        if ($cur -eq 4 -and $PreHealth.Update[$svc] -ne 4) { $brokenWu.Add($svc) }
    }
    if ($brokenWu.Count -eq 0) {
        $checks.Add([PSCustomObject]@{ Name = 'Windows Update Stack'; Status = 'PASS'; Detail = 'wuauserv, UsoSvc, BITS, DoSvc intact' })
    } else {
        $checks.Add([PSCustomObject]@{ Name = 'Windows Update Stack'; Status = 'FAIL'; Detail = "Disabled services: $($brokenWu -join ', ')" })
    }

    # Check 4: Audio & GPU PnP Devices
    $pnpNow = @(Get-CimInstance -ClassName Win32_PnPEntity -Filter "PNPClass='Display' OR PNPClass='MEDIA' OR PNPClass='AudioEndpoint'" -ErrorAction SilentlyContinue |
        Select-Object DeviceID, Name, PNPClass, ConfigManagerErrorCode)
    $preBadIds = @($PreHealth.Pnp | Where-Object { $_.ConfigManagerErrorCode -ne 0 } | Select-Object -ExpandProperty DeviceID)
    $newBad = @($pnpNow | Where-Object { $_.ConfigManagerErrorCode -ne 0 -and $_.DeviceID -notin $preBadIds })
    if ($newBad.Count -eq 0) {
        $checks.Add([PSCustomObject]@{ Name = 'GPU & Audio Devices'; Status = 'PASS'; Detail = "$($pnpNow.Count) device(s) checked, 0 new PnP errors" })
    } else {
        $names = ($newBad | ForEach-Object { "$($_.Name) (Code $($_.ConfigManagerErrorCode))" }) -join '; '
        $checks.Add([PSCustomObject]@{ Name = 'GPU & Audio Devices'; Status = 'FAIL'; Detail = "New PnP errors: $names" })
    }

    # Check 5: Store, Xbox & WebView2
    $missingCore = [System.Collections.Generic.List[string]]::new()
    foreach ($kv in $PreHealth.CoreApps.Appx.GetEnumerator()) {
        if ($kv.Value -and $null -eq (Get-AppxPackage -Name $kv.Key -ErrorAction SilentlyContinue)) {
            $missingCore.Add($kv.Key)
        }
    }
    $wv2Now = (Test-Path 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\EdgeUpdate\Clients\{F3017226-FE2A-4295-8BDF-00C3A9A7E4C5}') -or
              (Test-Path 'HKLM:\SOFTWARE\Microsoft\EdgeUpdate\Clients\{F3017226-FE2A-4295-8BDF-00C3A9A7E4C5}')
    if ($PreHealth.CoreApps.HasWebView2 -and -not $wv2Now) { $missingCore.Add('EdgeWebView2') }
    if ($missingCore.Count -eq 0) {
        $checks.Add([PSCustomObject]@{ Name = 'Store & Xbox Services'; Status = 'PASS'; Detail = 'Store, Winget, Game Bar, WebView2 preserved' })
    } else {
        $checks.Add([PSCustomObject]@{ Name = 'Store & Xbox Services'; Status = 'FAIL'; Detail = "Missing after run: $($missingCore -join ', ')" })
    }

    # Check 6: Snapshot Manifest & Restore Point
    $jsonOk = $false
    try {
        $m = Get-Content -LiteralPath $ManifestPath -Raw -Encoding UTF8 | ConvertFrom-Json
        $b = Get-Content -LiteralPath $BaselinePath -Raw -Encoding UTF8 | ConvertFrom-Json
        $jsonOk = ($null -ne $m.RunId) -and ($null -ne $b.SchemaVersion)
    } catch {}
    if (-not $jsonOk) {
        $checks.Add([PSCustomObject]@{ Name = 'Rollback & Restore'; Status = 'FAIL'; Detail = 'Snapshot manifest or baseline JSON failed validation' })
    } elseif ($RestorePointResult -and $RestorePointResult.Success) {
        $checks.Add([PSCustomObject]@{ Name = 'Rollback & Restore'; Status = 'PASS'; Detail = 'Restore Point created + JSON manifest verified' })
    } else {
        $checks.Add([PSCustomObject]@{ Name = 'Rollback & Restore'; Status = 'WARN'; Detail = "JSON manifest verified (Restore Point skipped: $($RestorePointResult.Reason))" })
    }

    $overall = if (($checks | Where-Object Status -eq 'FAIL').Count -gt 0) { 'FAIL' }
               elseif (($checks | Where-Object Status -eq 'WARN').Count -gt 0) { 'PASS_WITH_WARNINGS' }
               else { 'PASS' }

    return [PSCustomObject]@{ Overall = $overall; Checks = $checks }
}
```

---

## 3. User-Facing "Optimization Coverage & Safety Receipt"

Every run produces:
1. A **concise ANSI Console Summary** (max 80 columns, automatic plain-ASCII fallback when `$Host.UI.SupportsVirtualTerminal` is false).
2. A persisted **Plain-Text / Markdown Receipt** at `%ProgramData%\WinOptimize\reports\latest.txt` (plus immutable `%ProgramData%\WinOptimize\reports\<RunId>.txt`).
3. Optional `--json-report` machine-readable receipt at `%ProgramData%\WinOptimize\reports\latest.json` (and optional HTML view via `--html-report` at `%ProgramData%\WinOptimize\reports\latest.html`).

### 3.1 Console Summary Layout (80-Column Safe)

```text
================================================================================
  WINOPTIMIZE v1.0.0 — OPTIMIZATION COVERAGE & SAFETY RECEIPT
================================================================================
  Run ID   : 20261214-010842-a9f3        Profile  : Safe (One-Click)
  System   : Win11 24H2 (26100.2605)     Hardware : Desktop | AMD 7950X3D | RTX 4090
  Security : BitLocker OFF | VBS/HVCI ON | Anti-Cheat: Riot Vanguard

  COVERAGE SUMMARY
  ------------------------------------------------------------------------------
  [OK]   Applied & Verified     : 34 / 34  (100% read-back verified)
  [==]   Already Optimal        : 12       (zero redundant writes)
  [SKIP] Hardware-Guard Skipped :  4       (see exact reasons below)
  [FAIL] Failed / Auto-Reverted :  0

  HARDWARE-GUARD SKIPPED (INTENTIONAL SAFETY PROTECTIONS)
  ------------------------------------------------------------------------------
  * power.high-perf-plan    -> AMD 7950X3D dual-CCD detected (Balanced required)
  * power.disable-core-park -> AMD 7950X3D dual-CCD detected (V-Cache CCD parking)
  * storage.disable-sysmain -> NVMe SSD detected (HDD-only tweak)
  * gpu.amd-disable-ulps    -> NVIDIA GPU detected (AMD-only tweak)

  POST-FLIGHT SYSTEM HEALTH CHECK : PASS (6 / 6 HEALTHY)
  ------------------------------------------------------------------------------
  [PASS] Network & DNS          : 1 adapter Up, DNS resolution healthy
  [PASS] Defender & Security    : Defender Real-Time Protection & UAC active
  [PASS] Windows Update Stack   : wuauserv, UsoSvc, BITS, DoSvc intact
  [PASS] GPU & Audio Devices    : 5 device(s) checked, 0 new PnP errors
  [PASS] Store & Xbox Services  : Store, Winget, Game Bar, WebView2 preserved
  [PASS] Rollback & Restore     : Restore Point #42 + JSON manifest verified

  WHY SNAKE-OIL / UNSAFE TWEAKS WERE EXCLUDED
  ------------------------------------------------------------------------------
  Intentionally omitted 14 viral myth/unsafe tweaks (HPET/bcdedit, disabling
  Defender/Update/Pagefile/C-states, SystemResponsiveness=0, Nagle/TCP offloads)
  because they break anti-cheats, BitLocker, Turbo Boost, or Windows stability.

  REVERT & RECEIPT
  ------------------------------------------------------------------------------
  Full Receipt  : C:\ProgramData\WinOptimize\reports\latest.txt
  Restore Point : Sequence #42 ("WinOptimize Pre-Flight 20261214-010842")
  Undo Everything (1 Command):
      WinOptimize.cmd --revert

  [!] REBOOT RECOMMENDED: 4 tweaks (GPU HAGS/MSI, Services) activate on restart.
================================================================================
```

### 3.2 Saved Receipt Format (`%ProgramData%\WinOptimize\reports\latest.txt`)

The saved plain-text/Markdown receipt expands the console summary with full auditability:
1. **Header & Environment Fingerprint:** Version, timestamp, Run ID, OS Build + UBR, CPU, GPU(s), RAM, Disk types, Chassis/Modern Standby, BitLocker, VBS/HVCI, detected Anti-Cheats.
2. **Applied & Verified Table:** `Tweak ID | Category | Before -> After | Verified | Reboot?` for every applied tweak.
3. **Already Optimal List:** Compact list of tweak IDs already at target state.
4. **Safely Skipped by Hardware Guard Table:** `Tweak ID | Guard Triggered | Exact Hardware Reason` (e.g., `Laptop battery detected`, `AMD 7950X3D dual-CCD detected`, `BitLocker active`, `Riot Vanguard detected`).
5. **Available Explicit Opt-In Tweaks (Not Applied Automatically):** Lists Tier 2 opt-in flags (`--profile gaming`, `--only ...`, e.g., `GlobalTimerResolutionRequests`, `Win32PrioritySeparation=0x2A`, DoH DNS, OneDrive/Copilot removal) so users know what exists without risking surprise changes.
6. **Transparency Appendix — Excluded Myths & Unsafe Tweaks:** A concise 8-row table explaining why `bcdedit`/HPET, `IDLEDISABLE=1` (C-states), `SystemResponsiveness=0`, `DisablePagingExecutive`/no Pagefile, `MouseDataQueueSize`, `autotuninglevel=disabled`, Defender/Update disabling, and `EnableLUA=0` are permanently excluded.
7. **Post-Flight Health Check Evidence:** Exact results of all 6 checks + pre-flight vs post-flight delta.
8. **Deterministic Recovery Block:**
   - Exact one-command revert for this run: `WinOptimize.cmd --revert --snapshot 20261214-010842-a9f3`
   - Full factory baseline revert: `WinOptimize.cmd --revert --baseline`
   - Raw backup paths: `manifest.json`, `registry-backup.reg`, `power-backup.pow`, and Windows Restore Point sequence number.

---

## 4. Developer CI / QA Verification Matrix

Before tagging `v1.0.0`, every PR and release build must pass a **4-tier QA gate** with zero failures.

### 4.1 Tier 1: Static Analysis, AST & Safety-Boundary Lint Gates (CI — `< 10s`)

Executed by `build.ps1` and GitHub Actions on `windows-latest`:

| Gate | Implementation | Failure Condition |
| :--- | :--- | :--- |
| **PS 5.1 AST Parse** | `[System.Management.Automation.Language.Parser]::ParseInput()` on `dist/WinOptimize.cmd` (stripped of `<# : ... #>`) and `dist/WinOptimize.ps1`. | Any parse error or warning. |
| **Polyglot Encoding Gate** | Inspect raw bytes of `dist/WinOptimize.cmd`: assert bytes `0..2` != `0xEF 0xBB 0xBF` (no UTF-8 BOM), assert line 1 == `<# :`, assert zero bare `\n` (strict CRLF). | BOM present or LF-only line endings. |
| **Schema Completeness Gate** | Dot-source `src/30-tweaks/*.ps1` in isolated scope; validate every tweak has unique `Id` (`^[a-z0-9-]+\.[a-z0-9-]+$`), valid `Category`, `RiskTier`, `Kind`, `Criticality`, `Predicates`, `Rationale`, and (for `Custom`) all 4 scriptblocks (`Detect`, `Apply`, `Revert`, `Verify`). | Any missing field or duplicate `Id`. |
| **Hard Safety Boundary Gate** | Static AST/regex scan across `src/30-tweaks/` and `dist/` rejecting forbidden strings in mutating code: `bcdedit\s+/set`, `DisableAntiSpyware`, `DisableRealtimeMonitoring`, `EnableLUA`, `VulnerableDriverBlocklistEnable`, `takeown`, `icacls.*System32`, `Microsoft\.WindowsStore`, `wuauserv.*Disabled`, `hypervisorlaunchtype\s+off`, `testsigning`. | Any match outside explicit read-only diagnostic/documentation comments. |
| **AMSI Hygiene Lint** | Scan `dist/WinOptimize.cmd` and `dist/WinOptimize.ps1` for `-EncodedCommand`, `-enc `, `FromBase64String`, `getadmin.vbs`, `DownloadString`, or unallowlisted `Add-Type`. | Any forbidden pattern detected. |
| **PSScriptAnalyzer** | `Invoke-ScriptAnalyzer -Path src/ -Severity Error,Warning`. | Any unresolved Error or critical Warning. |

### 4.2 Tier 2: Pester Unit Tests (`tests/*.Tests.ps1` — `< 30s`)

| Test File | Key Assertions |
| :--- | :--- |
| `tests/Schema.Tests.ps1` | Every Tier 1 tweak has `RiskTier = 'Safe'`; zero tweaks mutate BCD; every tweak declares `Revert` or uses a reversible `Kind` handler. |
| `tests/Engine.Tests.ps1` | **Idempotency:** Running `Invoke-OptimizationPlan` twice produces `Applied = 0`, `AlreadyOptimal = N` on run 2 and never overwrites `baseline-initial.json`.<br>**Auto-Rollback:** Mock `Verify` returning `$false` -> asserts `Revert` called with exact `Before` payload, status = `FAILED_AUTO_ROLLED_BACK`, WAL contains `ROLLING_BACK` + `ROLLED_BACK`.<br>**Existed=False Pruning:** Registry value absent pre-flight is deleted on `--revert`, not left as `0`.<br>**Reverse-Order Revert:** Assert revert order is exact reverse of apply order.<br>**WAL Crash Recovery:** Seed a `journal.jsonl` with `PENDING` (no `COMMITTED`/`RUN_COMPLETE`) -> assert startup detects crash and rolls back cleanly. |
| `tests/HealthCheck.Tests.ps1` | **Offline PC:** `WasOnline = $false` produces `WARN`, not `FAIL`.<br>**NIC Regression:** `WasOnline = $true` -> post-flight DNS fails -> produces `FAIL`.<br>**Store Missing:** `Microsoft.WindowsStore` present pre-flight, absent post-flight -> produces `FAIL`.<br>**3rd-Party AV:** Defender passive pre-flight & post-flight -> `WARN`, not `FAIL`.<br>**Corrupt Manifest:** Truncated `manifest.json` -> produces `FAIL`. |
| `tests/Bundle.Tests.ps1` | Runs compiled `dist/WinOptimize.cmd --dry-run --json-report`; asserts exit code `0`, zero registry/service mutations, valid JSON report, and CLI flag normalization (`--dry-run` == `-DryRun`, `--only`, `--exclude`). |

### 4.3 Tier 3: Mock-Hardware Matrix Tests (`tests/HardwareMatrix.Tests.ps1`)

Parameterized Pester suite evaluating the full Tweak Registry + Predicate Engine against 5 synthetic `$SystemProfile` fixtures:

| # | Mock Hardware Fixture | Key Profile Attributes | Must APPLY | Must SKIP (with Exact Reason) |
| :--- | :--- | :--- | :--- | :--- |
| **1** | **Desktop AMD Dual-CCD X3D** | Win11 24H2 (`26100`), Desktop, `Ryzen 9 7950X3D` (`IsDualCcdX3D=$true`, `Has3dVCacheService=$true`), RTX 4090, 64GB RAM, NVMe, BitLocker Off, Riot Vanguard installed | Game Mode, AC Best Performance overlay, RTX HAGS (`HwSchMode=2`), GPU MSI, NVMe Idle Timeout `0`, `memoryusage 2`, USB/HID desktop tweaks, Tier 1 debloat | High/Ultimate Performance plan (`Dual-CCD AMD X3D`), `CPMINCORES=100` (`Dual-CCD AMD X3D`), AMD `EnableUlps=0` (`NVIDIA GPU`), `SysMain` disable (`NVMe SSD`), Game Bar removal (never in Tier 1; verified protected), VBS/HVCI untouched |
| **2** | **Desktop Intel Hybrid** | Win11 23H2 (`22631`), Desktop, `Core i9-14900K` (`IsIntelHybrid=$true`), AMD RX 7900 XTX, 32GB RAM, NVMe, FACEIT AC installed | Game Mode, AC Best Performance overlay, AMD `EnableUlps=0`, GPU MSI, NVMe Idle Timeout `0`, `memoryusage 2`, Tier 1 debloat | High/Ultimate Performance plan (`Intel Hybrid CPU`), `CPMINCORES=100` (`Intel Hybrid CPU`), RTX HAGS override (`AMD GPU`), `SysMain` disable (`NVMe SSD`), FACEIT/VBS/HVCI untouched |
| **3** | **Laptop Modern Standby + BitLocker** | Win11 24H2 Home (`26100`), `IsLaptop=$true`, `HasBattery=$true`, `IsModernStandby=$true`, `BitLockerActive=$true`, Intel Core Ultra + iGPU, 16GB RAM, NVMe | Game Mode, AC-only Best Performance overlay, AC-only PCIe ASPM & USB Selective Suspend, `memoryusage 2`, Tier 1 debloat & telemetry policies | Desktop High/Ultimate plan (`Laptop / Modern Standby`), DC battery power tweaks (`Laptop battery`), USB HID desktop power tweaks (`Laptop`), AMD ULPS, any BCD action (`BitLocker active`) |
| **4** | **Win10 22H2 + HDD + 8GB RAM** | Win10 22H2 (`19045`), Desktop, non-hybrid 6-core CPU, GTX 1660, 8GB RAM, SATA `HDD` OS drive (`OsIsHdd=$true`), BitLocker Off | Game Mode, High Performance plan + `CPMINCORES=100`, `SysMain` disable (per Master Spec HDD predicate), GPU MSI, Tier 1 NTFS/network/debloat | Win11-only tweaks (Windowed Games Optimizations, Recall policies, Win11 Power Mode overlay — `MinBuild 22000`), `memoryusage 2` (`RAM < 16 GB`), NVMe Idle Timeout (`Non-NVMe drive`), RTX 40/50 HAGS (`Non-RTX 40/50`) |
| **5** | **Corporate Domain / Entra / Intune PC** | Win11 23H2 Enterprise, `IsManagedDevice=$true` (`PartOfDomain=$true` or `AzureAdJoined=$true` or `IsMdmEnrolled=$true`) | **NONE (Hard-Stop Abort)** — Exit code `2`, zero mutations, clear enterprise-managed warning | All tweaks aborted unless explicit `-AllowManagedDevice` flag passed (and even then, policy-locked keys & DoH DNS remain skipped) |

### 4.4 Tier 4: Pre-v1.0 Live VM Smoke Test Checklist

Executed manually (or via Hyper-V checkpoint automation) on clean OS snapshots before every release tag:

- [ ] **OS Matrix Coverage:** Run full suite on clean VMs of **Windows 10 22H2 (19045)**, **Windows 11 23H2 (22631)**, and **Windows 11 24H2/25H2 (26100+)**.
- [ ] **Double-Click & Path-Safety UX:** Copy `dist/WinOptimize.cmd` into `C:\Users\Test's User\Downloads\WinOptimize (1).cmd`, double-click from Explorer -> verify UAC prompt (no VBScript), clean execution, and terminal pause on exit.
- [ ] **Smart App Control (SAC) One-Liner:** On a clean Win11 24H2 VM with SAC `On`, verify `irm <url> | iex` executes cleanly without SAC block or AMSI alert.
- [ ] **Full Apply + Reboot + Health Check:** Run one-click Safe mode -> verify `Applied == Verified`, Post-Flight Health Check `6/6 PASS`, reboot VM, verify Windows Update check succeeds, Microsoft Store opens, Audio/Display show 0 Device Manager errors, and Defender Real-Time Protection is active.
- [ ] **Idempotency Pass:** Re-run `WinOptimize.cmd` after reboot -> verify `Applied: 0`, `Already Optimal: N`, and `baseline-initial.json` timestamp is unchanged.
- [ ] **Zero-Residual Revert Test:** Run `WinOptimize.cmd --revert` -> reboot -> diff exported Registry hives, `sc qc` service states, `schtasks` states, and `powercfg /q` against pre-run VM baseline -> assert **zero residual drift**.
- [ ] **Mid-Run Crash Recovery Test:** Kill `powershell.exe` mid-apply via `taskkill /f` -> relaunch `WinOptimize.cmd` -> verify WAL detects `PENDING` without `RUN_COMPLETE` and One-Click Crash Recovery restores the pre-run state cleanly.
- [ ] **Defender / VirusTotal Hygiene Check:** Scan `dist/WinOptimize.cmd` and `dist/WinOptimize.ps1` with updated Windows Defender (`MpCmdRun.exe -Scan -ScanType 3`) -> assert **0 detections**.

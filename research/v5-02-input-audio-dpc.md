# `trim` v5.0 Research Report — Input, USB, Peripherals, Audio Subsystem & DPC/ISR Latency

**Target OS:** Windows 10 22H2, Windows 11 24H2 & 25H2 (Home & Pro, non-English locales, PowerShell 5.1 `Set-StrictMode -Version Latest`)  
**Scope:** Cutting-edge 2025/2026 optimizations across (1) Input, USB & Peripherals and (2) Audio Subsystem & DPC/ISR Latency  
**Safety Contract:** Zero bugs, 100% revertible, zero `build.ps1` Gate 1 lint violations, zero breakage of accessibility, laptops, Bluetooth headsets/mics, USB audio interfaces, controllers, or kernel anti-cheats, strictly positive (`> 0`) impact, and **zero hard tradeoffs** in Tier 1 / Tier 2A.

---

## 1. Gap Audit vs `trim` v4.0.0

### 1.1 Already Implemented in `trim` v4.0.0 (Do NOT Duplicate)

| Tier | ID | Scope in `trim` v4.0.0 | Source |
| :--- | :--- | :--- | :--- |
| **Tier 1** | `AUD-01` | Disable Communications Audio Ducking (`UserDuckingPreference = 3`) | `04-Tweaks-Tier1.ps1` |
| **Tier 1** | `INP-01..04` | Suppress StickyKeys, FilterKeys, ToggleKeys, MouseKeys hotkey popups (bit 4 clear, skips if bit 0 active) | `04-Tweaks-Tier1.ps1` |
| **Tier 1** | `GPU-03` | Disable Xbox Controller Guide Button Game Bar popup (`UseNexusForGameBarEnabled = 0`) | `04-Tweaks-Tier1.ps1` |
| **Tier 1** | `GPU-06` | Enable Discrete GPU MSI Mode (`MSISupported = 1`) | `04-Tweaks-Tier1.ps1` |
| **Tier 1** | `CPU-04` | MMCSS `SystemResponsiveness = 10` (repairs both default `20` and broken `0`) | `04-Tweaks-Tier1.ps1` |
| **Tier 2A** | `HW-01` | Disable PCIe ASPM (AC, desktop non-S0ix) | `05-Tweaks-Tier2.ps1` |
| **Tier 2A** | `HW-02` | Disable USB Selective Suspend (AC+DC, desktop non-S0ix) | `05-Tweaks-Tier2.ps1` |
| **Tier 2A** | `HW-03` | Disable USB 3 Link Power Management (AC, desktop non-S0ix) | `05-Tweaks-Tier2.ps1` |
| **Tier 2A** | `HW-04` | Disable USB Root & Motherboard Hub power-off (`MSPower_DeviceEnable = $false`, excl. USB4/TBT) | `05-Tweaks-Tier2.ps1` |
| **Tier 2A** | `HW-05` | Disable USB HID / Audio 2.0 WDF / Controller power-saving (`EnhancedPowerManagementEnabled`, `SelectiveSuspendEnabled` on `USB\VID_*`; `WDF\IdleInWorkingState`, `AllowIdleIrpInD3` on `usbaudio`/`usbaudio2`) | `05-Tweaks-Tier2.ps1` |
| **Tier 2A** | `HW-06` | Disable PortCls Physical Audio Idle Timers (`PerformanceIdleTime`/`ConservationIdleTime = 0`) | `05-Tweaks-Tier2.ps1` |
| **Tier 2A** | `HW-07` | Disable Bluetooth Radio Power-Off (`MSPower_DeviceEnable = $false` on USB/PCI BT radios) | `05-Tweaks-Tier2.ps1` |
| **Tier 2B** | `OPT-01` | `NetworkThrottlingIndex = 0xFFFFFFFF` (explicit DAW/USB Audio warning) | `05-Tweaks-Tier2.ps1` |
| **Tier 2B** | `OPT-02` | **Disable Mouse Pointer Acceleration** (`MouseSpeed/MouseThreshold1/2 = '0'` + `SetMouseAccel($false)`) — *already covered!* | `05-Tweaks-Tier2.ps1` |
| **Tier 2B** | `OPT-03` | **Fastest Keyboard Repeat Delay** (`KeyboardDelay = '0'`) — *already covered!* | `05-Tweaks-Tier2.ps1` |
| **Tier 2B** | `OPT-04` | Win11 `GlobalTimerResolutionRequests = 1` (Desktop only) | `05-Tweaks-Tier2.ps1` |
| **Tier 2B** | `OPT-05` | `Win32PrioritySeparation = 0x2A` | `05-Tweaks-Tier2.ps1` |
| **Advisory** | `ADV-12` | Duplicate GameInput Service (32-bit x86 or 2025/2026 64-bit `GameInputRedistService` collision) | `06-HealthAndAdvisory.ps1` |
| **Advisory** | `ADV-16` | Language-neutral per-core DPC load triage (`PercentDPCTime >= 15%`) | `06-HealthAndAdvisory.ps1` |
| **Advisory** | `ADV-34` | Read-only BCD timer override check (`useplatformclock`, `disabledynamictick`, `useplatformtick`, `tscsyncpolicy`) | `06-HealthAndAdvisory.ps1` |

### 1.2 Concrete Gaps Identified for v5.0

1. **Input / USB / Peripherals Gaps:**
   - **`HW-05` coverage & verify gap:** `HW-05` only checks `EnhancedPowerManagementEnabled` and `SelectiveSuspendEnabled` on `USB\VID_*`. On Windows 10/11, Device Manager and OEM INFs also set `SelectiveSuspendOn = 1` and `AllowIdleIrpInD3 = 1` on `USB\VID_*` and `HID\VID_*` `Device Parameters`. Furthermore, `HW-05`'s `Verify` scriptblock omits verification of the `WDF` subkey (`IdleInWorkingState`, `AllowIdleIrpInD3`).
   - **No self-healing for harmful third-party input queue tweaks:** Popular "FPS booster" scripts set `MouseDataQueueSize` / `KeyboardDataQueueSize` to `10`–`16`, which overflows within 2.0 ms on 4k/8k Hz mice during normal DPC jitter and drops clicks/movement.
   - **No `KeyboardSpeed` (repeat rate) opt-in:** `OPT-03` sets `KeyboardDelay = '0'`, leaving `KeyboardSpeed` untouched.
   - **No USB mouse phantom sleep-wakeup opt-in:** High-DPI desktop mice frequently wake sleeping PCs on desk vibration or optical sensor drift.
   - **No high-polling-rate (2k/4k/8k Hz) USB xHCI topology audit:** No advisory detects mice plugged through external/daisy-chained USB hubs or sharing a single xHCI controller with high-bandwidth isochronous devices (webcams, capture cards, USB DACs) when a second xHCI controller is available.
   - **No 14-day USB controller/hub reset Event Log triage.**
   - **No non-1:1 Windows pointer speed (`MouseSensitivity != 10`) audit.**

2. **Audio Subsystem & DPC/ISR Latency Gaps:**
   - **No self-healing for disabled `MMCSS` service:** Third-party "debloaters" disable the `MMCSS` service (`Automatic` by default on Win10/11), breaking real-time audio thread scheduling in `AudioSrv` and causing pops/crackling.
   - **No OEM Audio APO bloat detection:** No advisory detects Nahimic (`NahimicService`), Waves MaxxAudio (`WavesSysSvc` / `WavesAudioService`), ASUS Sonic Studio / Sonic Radar, or DTS/THX APO hooks alongside enabled `FxProperties` audio enhancements.
   - **No Bluetooth Hands-Free Telephony (HFP) audio-degradation advisory or opt-in:** Windows silently switches Bluetooth headsets from stereo A2DP to muffled 16 kHz mono HFP whenever any app opens the mic. Neither an advisory nor an explicit opt-in (for users with external mics) exists.
   - **No audio endpoint format / Exclusive Mode / Spatial Sound audit:** Active `MMDevices\Audio\Render` endpoints stuck at `>= 192 kHz` (wasting CPU/DPC on shared WASAPI resampling), `< 44.1 kHz` (stuck telephony), or with Exclusive Mode disabled go undetected.
   - **No ISR (`PercentInterruptTime`) or legacy shared-IRQ audit beyond `ADV-16`.**

### 1.3 `build.ps1` Gate 1 Lint Compliance Check
All proposed code below strictly avoids every forbidden pattern in `build.ps1`: no `SUB_PCIE`, no `bcdedit /set|/deletevalue`, no `Win32_PowerSettingDataIndex`, no `.GetNewClosure(`, no `DeviceIoControl`, no `DllImport("ntdll`, no `-EncodedCommand`, and 100% PS 5.1 `Set-StrictMode -Version Latest` compliant.

---

## 2. Recommended Tier 1 (Universal Auto-Apply, Zero Tradeoff)

Tier 1 enforces **zero hard tradeoffs**. Both Tier 1 additions are **repair-only self-healing tweaks** (zero-op on healthy stock Windows; strictly positive impact when repairing third-party script sabotage).

### 2.1 `INP-05`: Repair Dangerously Low `MouseDataQueueSize` / `KeyboardDataQueueSize` (< 20)
- **Category:** `Input & Audio` | **Criticality:** `Standard` | **Scope:** Universal (Win10 22H2 + Win11 24H2/25H2, Home & Pro, Laptop & Desktop)
- **Why Tier 1 (Zero Tradeoff):** Stock Windows defaults to `100` (values absent from registry). Third-party "latency" scripts lower `MouseDataQueueSize` to `10`–`16`. At 4000–8000 Hz polling, 16 packets is only **2.0–4.0 ms** of ring-buffer headroom—any minor DPC spike overflows `mouclass.sys` and drops clicks or deltas. Repairing only values `< 20` back to `100` (while leaving default/absent or conservative `>= 20` values untouched) has zero tradeoff and strictly prevents dropped inputs.
- **Registry Paths:**
  - `HKLM:\SYSTEM\CurrentControlSet\Services\mouclass\Parameters` -> `MouseDataQueueSize` (DWord)
  - `HKLM:\SYSTEM\CurrentControlSet\Services\kbdclass\Parameters` -> `KeyboardDataQueueSize` (DWord)
- **Detect / Apply / Verify / Revert (PS 5.1 StrictMode):**
```powershell
$tweaks.Add(@{
    Id = 'INP-05'; Name = 'Repair Dangerously Low Mouse/Keyboard Input Queue (<20)'; Category = 'Input & Audio'; Tier = 'Tier1'; Kind = 'Custom'; Criticality = 'Standard'
    Predicate = $null
    Detect = {
        param($Env)
        $targets = @(
            @{ Path = 'HKLM:\SYSTEM\CurrentControlSet\Services\mouclass\Parameters'; Name = 'MouseDataQueueSize' },
            @{ Path = 'HKLM:\SYSTEM\CurrentControlSet\Services\kbdclass\Parameters'; Name = 'KeyboardDataQueueSize' }
        )
        $bad = @()
        foreach ($t in $targets) {
            $s = Get-WinOptRegSnapshot -Path $t.Path -Name $t.Name
            if ($s.Existed -and $s.Type -eq 'DWord' -and [int]$s.Value -gt 0 -and [int]$s.Value -lt 20) {
                $bad += $s
            }
        }
        return @{
            AlreadyOptimal = ($bad.Count -eq 0)
            Before         = $bad
            Reason         = if ($bad.Count -gt 0) { "Restore $($bad.Count) undersized input queue(s) (<20) to default 100" } else { 'Input class queues healthy' }
        }
    }
    Apply  = { param($Env, $Before) foreach ($s in @($Before)) { Set-WinOptRegValue -Path $s.Path -Name $s.Name -Type 'DWord' -Value 100 } }
    Verify = {
        param($Env)
        foreach ($t in @(
            @{ Path = 'HKLM:\SYSTEM\CurrentControlSet\Services\mouclass\Parameters'; Name = 'MouseDataQueueSize' },
            @{ Path = 'HKLM:\SYSTEM\CurrentControlSet\Services\kbdclass\Parameters'; Name = 'KeyboardDataQueueSize' }
        )) {
            $s = Get-WinOptRegSnapshot -Path $t.Path -Name $t.Name
            if ($s.Existed -and $s.Type -eq 'DWord' -and [int]$s.Value -gt 0 -and [int]$s.Value -lt 20) { return $false }
        }
        return $true
    }
    Revert = { param($Env, $Before) foreach ($s in @($Before)) { Restore-WinOptRegSnapshot -Snap $s } }
})
```

### 2.2 `AUD-02`: Repair Disabled `MMCSS` (Multimedia Class Scheduler) Service
- **Category:** `Input & Audio` | **Criticality:** `Standard` | **Scope:** Universal (Win10 22H2 + Win11 24H2/25H2)
- **Why Tier 1 (Zero Tradeoff):** Verified on live Windows 11: `MMCSS` is an `Automatic` / `Running` core service used by `AudioSrv`, WASAPI, and DAWs (`AvSetMmThreadCharacteristics`) to guarantee real-time audio thread priority. Aggressive third-party debloaters disable `MMCSS`, causing audio crackling, dropouts, and elevated buffer underruns. Repairing `Disabled -> Automatic` is 100% safe, zero-op on healthy machines, and 100% revertible.
- **Detect / Apply / Verify / Revert:**
```powershell
$tweaks.Add(@{
    Id = 'AUD-02'; Name = 'Repair Disabled MMCSS Audio Scheduler Service'; Category = 'Input & Audio'; Tier = 'Tier1'; Kind = 'Service'; Criticality = 'Standard'
    Predicate = $null
    Detect = {
        param($Env)
        $svc = if ($Env.PSObject.Properties['Cache'] -and $Env.Cache) { $Env.Cache.Services['MMCSS'] } else { Get-Service -Name 'MMCSS' -ErrorAction SilentlyContinue }
        if (-not $svc -or $svc.StartType -ne 'Disabled') {
            return @{ AlreadyOptimal = $true; Before = $null; Reason = 'MMCSS service healthy' }
        }
        return @{ AlreadyOptimal = $false; Before = @{ StartType = [string]$svc.StartType }; Reason = 'Restore disabled MMCSS service to Automatic' }
    }
    Apply = {
        param($Env, $Before)
        Set-Service -Name 'MMCSS' -StartupType Automatic -ErrorAction Stop
        Start-Service -Name 'MMCSS' -ErrorAction SilentlyContinue
    }
    Verify = {
        $svc = Get-Service -Name 'MMCSS' -ErrorAction SilentlyContinue
        return (-not $svc -or $svc.StartType -ne 'Disabled')
    }
    Revert = {
        param($Env, $Before)
        if ($Before -and $Before.StartType) {
            Set-Service -Name 'MMCSS' -StartupType $Before.StartType -ErrorAction SilentlyContinue
        }
    }
})
```

---

## 3. Recommended Tier 2A (Hardware-Gated Auto-Apply, Zero Tradeoff)

### 3.1 `HW-05` v5.0 Upgrade (or `HW-05B`): Complete USB & HID Selective Suspend Elimination (`SelectiveSuspendOn` + `AllowIdleIrpInD3` + `HID\VID_*` + Full WDF Verify)
- **Category:** `Hardware Auto` | **Tier:** `Tier2A` | **Gate:** `$desktopNonS0ix` (`IsBareMetalX64 -and -not IsLaptop -and -not IsS0ix`)
- **Why Tier 2A (Zero Tradeoff on AC Desktops):**
  - Existing `HW-05` checks only `USB\VID_*` for `EnhancedPowerManagementEnabled` and `SelectiveSuspendEnabled` (plus `usbaudio`/`usbaudio2` `WDF` subkeys).
  - Microsoft's USB/HID power stack also honors `SelectiveSuspendOn` (DWord) and `AllowIdleIrpInD3` (DWord) under `Device Parameters` on both `USB\VID_*` and `HID\VID_*` nodes (mice, 2.4 GHz wireless dongles, keyboards, controllers, USB DACs).
  - Modifying ONLY existing `DWord != 0` keys on `$desktopNonS0ix` eliminates 10–50 ms first-movement wake stutter and USB DAC pop-on-resume with zero battery impact (desktops only) and zero Bluetooth peripheral battery drain (explicitly excludes `BTHENUM\*` / `BTHLEDevice\*` / `USB4` / `TBT`).
  - Also fixes the existing `HW-05` `Verify` gap where `WDF\IdleInWorkingState` and `WDF\AllowIdleIrpInD3` were not verified.
- **Exact Implementation (PS 5.1 StrictMode):**
```powershell
$tweaks.Add(@{
    Id = 'HW-05B'; Name = 'Disable HID/USB SelectiveSuspendOn & AllowIdleIrpInD3 (Desktop)'; Category = 'Hardware Auto'; Tier = 'Tier2A'; Kind = 'Custom'; Criticality = 'Standard'
    Predicate = $desktopNonS0ix
    Detect = {
        param($Env)
        $pnp = if ($Env.PSObject.Properties['Cache'] -and $Env.Cache) { $Env.Cache.PnpOk } else { @(Get-PnpDevice -Status OK -ErrorAction SilentlyContinue) }
        $devs = @($pnp | Where-Object {
            ($_.InstanceId -like 'USB\VID_*' -or $_.InstanceId -like 'HID\VID_*') -and
            $_.InstanceId -notmatch 'BTHENUM|BTHLE|USB4|TBT' -and
            ($_.Class -in @('Mouse','Keyboard','HIDClass','MEDIA','XboxComposite') -or $_.Service -in @('usbaudio','usbaudio2'))
        })
        $snaps = @()
        $seen = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
        foreach ($d in $devs) {
            if (-not $seen.Add($d.InstanceId)) { continue }
            $dp = "HKLM:\SYSTEM\CurrentControlSet\Enum\$($d.InstanceId)\Device Parameters"
            if (Test-Path $dp) {
                foreach ($vn in @('SelectiveSuspendOn','AllowIdleIrpInD3')) {
                    $s = Get-WinOptRegSnapshot -Path $dp -Name $vn
                    if ($s.Existed -and $s.Type -eq 'DWord' -and [int]$s.Value -ne 0) { $snaps += $s }
                }
            }
        }
        return @{
            AlreadyOptimal = ($snaps.Count -eq 0)
            Before         = $snaps
            Reason         = if ($snaps.Count -gt 0) { "Disable SelectiveSuspendOn/AllowIdleIrpInD3 on $($snaps.Count) HID/USB key(s)" } else { 'Already optimal' }
        }
    }
    Apply  = { param($Env, $Before) foreach ($s in @($Before)) { Set-WinOptRegValue -Path $s.Path -Name $s.Name -Type 'DWord' -Value 0 } }
    Verify = {
        param($Env)
        $devs = @(Get-PnpDevice -Status OK -ErrorAction SilentlyContinue | Where-Object {
            ($_.InstanceId -like 'USB\VID_*' -or $_.InstanceId -like 'HID\VID_*') -and
            $_.InstanceId -notmatch 'BTHENUM|BTHLE|USB4|TBT' -and
            ($_.Class -in @('Mouse','Keyboard','HIDClass','MEDIA','XboxComposite') -or $_.Service -in @('usbaudio','usbaudio2'))
        })
        foreach ($d in $devs) {
            $dp = "HKLM:\SYSTEM\CurrentControlSet\Enum\$($d.InstanceId)\Device Parameters"
            if (Test-Path $dp) {
                foreach ($vn in @('SelectiveSuspendOn','AllowIdleIrpInD3')) {
                    $s = Get-WinOptRegSnapshot -Path $dp -Name $vn
                    if ($s.Existed -and $s.Type -eq 'DWord' -and [int]$s.Value -ne 0) { return $false }
                }
            }
        }
        return $true
    }
    Revert = { param($Env, $Before) foreach ($s in @($Before)) { Restore-WinOptRegSnapshot -Snap $s } }
})
```
*(Implementation note: `HW-05B` can either ship standalone or be merged directly into `HW-05` along with adding the missing `WDF` verification loop to `HW-05.Verify`.)*

---

## 4. Recommended Tier 2B (Opt-In Only — Has Explicit User/Hardware Tradeoff)

*(Note: `OPT-02` Mouse Pointer Acceleration `MouseSpeed=0` and `OPT-03` Keyboard Repeat Delay `KeyboardDelay=0` already exist in `trim` v4.0.0 and are NOT duplicated here.)*

### 4.1 `OPT-INP-01`: Fastest Keyboard Repeat Rate (`KeyboardSpeed = '31'`)
- **Category:** `Opt-In` | **Tier:** `Tier2B`
- **Tradeoff:** Sets key repeat speed to maximum (~30 chars/sec). Some users prefer slower repeat speed to avoid accidental over-deletion when holding Backspace/Arrow keys.
- **Registry:** `HKCU*\Control Panel\Keyboard` -> `KeyboardSpeed` (`REG_SZ` = `'31'`).
- **Implementation:** Uses `New-WinOptRegTweak` (100% revertible via `Restore-WinOptRegSnapshot`, works across elevation via `HKCU*`).
```powershell
$tweaks.Add((New-WinOptRegTweak -Id 'OPT-INP-01' -Name 'Fastest Keyboard Repeat Rate (KeyboardSpeed=31)' -Category 'Opt-In' -Tier 'Tier2B' -Entries @(
    @{ Path = 'HKCU*\Control Panel\Keyboard'; Name = 'KeyboardSpeed'; Type = 'String'; Value = '31' }
)))
```

### 4.2 `OPT-INP-02`: Disable USB Mouse Phantom Sleep Wakeup (Keep Keyboard & Power Button Wake)
- **Category:** `Opt-In` | **Tier:** `Tier2B` | **Gate:** `$desktopNonS0ix`
- **Tradeoff:** Prevents accidental sleep wakeups from desk vibration or high-DPI optical sensor drift; requires pressing a keyboard key or the chassis power button to wake the PC.
- **Mechanism:** Queries `root\wmi` `MSPower_DeviceWakeEnable` strictly matched to active `Get-PnpDevice -Class Mouse -Status OK` (`HID\VID_*` or `USB\VID_*`), never touching keyboards or ACPI wake sources.
```powershell
$tweaks.Add(@{
    Id = 'OPT-INP-02'; Name = 'Disable USB Mouse Sleep Wakeup (Keep Keyboard Wake)'; Category = 'Opt-In'; Tier = 'Tier2B'; Kind = 'Custom'; Criticality = 'Standard'
    Predicate = $desktopNonS0ix
    Detect = {
        param($Env)
        $mouseIds = @(Get-PnpDevice -Class Mouse -Status OK -ErrorAction SilentlyContinue |
            Where-Object { $_.InstanceId -like 'HID\VID_*' -or $_.InstanceId -like 'USB\VID_*' } |
            Select-Object -ExpandProperty InstanceId)
        $wakeOn = @(Get-CimInstance -Namespace 'root\wmi' -ClassName 'MSPower_DeviceWakeEnable' -ErrorAction SilentlyContinue | Where-Object { $_.Enable -eq $true })
        $hits = @()
        foreach ($w in $wakeOn) {
            foreach ($mid in $mouseIds) {
                if ($w.InstanceName.StartsWith($mid, [System.StringComparison]::OrdinalIgnoreCase)) { $hits += $w.InstanceName; break }
            }
        }
        return @{ AlreadyOptimal = ($hits.Count -eq 0); Before = $hits; Reason = if ($hits.Count -gt 0) { "Disable sleep wake on $($hits.Count) USB/HID mouse device(s)" } else { 'Mouse wake already disabled' } }
    }
    Apply = {
        param($Env, $Before)
        foreach ($inst in @($Before)) {
            $obj = Get-CimInstance -Namespace 'root\wmi' -ClassName 'MSPower_DeviceWakeEnable' -ErrorAction SilentlyContinue | Where-Object { $_.InstanceName -eq $inst }
            if ($obj) { Set-CimInstance -InputObject $obj -Property @{ Enable = $false } -ErrorAction SilentlyContinue }
        }
    }
    Verify = {
        $mouseIds = @(Get-PnpDevice -Class Mouse -Status OK -ErrorAction SilentlyContinue | Where-Object { $_.InstanceId -like 'HID\VID_*' -or $_.InstanceId -like 'USB\VID_*' } | Select-Object -ExpandProperty InstanceId)
        $wakeOn = @(Get-CimInstance -Namespace 'root\wmi' -ClassName 'MSPower_DeviceWakeEnable' -ErrorAction SilentlyContinue | Where-Object { $_.Enable -eq $true })
        foreach ($w in $wakeOn) {
            foreach ($mid in $mouseIds) {
                if ($w.InstanceName.StartsWith($mid, [System.StringComparison]::OrdinalIgnoreCase)) { return $false }
            }
        }
        return $true
    }
    Revert = {
        param($Env, $Before)
        foreach ($inst in @($Before)) {
            $obj = Get-CimInstance -Namespace 'root\wmi' -ClassName 'MSPower_DeviceWakeEnable' -ErrorAction SilentlyContinue | Where-Object { $_.InstanceName -eq $inst }
            if ($obj) { Set-CimInstance -InputObject $obj -Property @{ Enable = $true } -ErrorAction SilentlyContinue }
        }
    }
})
```

### 4.3 `OPT-AUD-01`: Lock Bluetooth Headsets to A2DP Stereo (Disable Hands-Free Telephony HFP)
- **Category:** `Opt-In` | **Tier:** `Tier2B` | **Gate:** Bluetooth radio present (`Get-PnpDevice -Class Bluetooth -Status OK`)
- **Tradeoff (EXPLICIT WARNING):** Permanently locks Bluetooth headphones into high-quality A2DP stereo mode (eliminating muffled 16 kHz mono audio drops in games/Discord), **but disables the built-in microphone on Bluetooth headsets**. Strictly for users who use a standalone USB/XLR/laptop microphone.
- **Registry & Service:**
  - `HKLM:\SYSTEM\CurrentControlSet\Control\Bluetooth\Audio\Hfp\AudioGateway` -> `Enabled` (`DWord` = `0`)
  - `HKLM:\SYSTEM\CurrentControlSet\Control\Bluetooth\Audio\Hfp\HandsFree` -> `Enabled` (`DWord` = `0`)
  - `BTAGService` (Bluetooth Audio Gateway Service) -> `StartupType = Disabled` (verified present on live Win11; `Revert` restores prior `StartType` + registry snapshots).
```powershell
$tweaks.Add(@{
    Id = 'OPT-AUD-01'; Name = 'Lock Bluetooth Audio to A2DP Stereo (Disables BT Headset Mic!)'; Category = 'Opt-In'; Tier = 'Tier2B'; Kind = 'Custom'; Criticality = 'Standard'
    Predicate = {
        param($Env)
        $bt = @(Get-PnpDevice -Class Bluetooth -Status OK -ErrorAction SilentlyContinue)
        if ($bt.Count -gt 0) { @{ Eligible = $true; Reason = 'OK' } } else { @{ Eligible = $false; Reason = 'No Bluetooth radio detected' } }
    }
    Detect = {
        param($Env)
        $p1 = 'HKLM:\SYSTEM\CurrentControlSet\Control\Bluetooth\Audio\Hfp\AudioGateway'
        $p2 = 'HKLM:\SYSTEM\CurrentControlSet\Control\Bluetooth\Audio\Hfp\HandsFree'
        $s1 = Get-WinOptRegSnapshot -Path $p1 -Name 'Enabled'
        $s2 = Get-WinOptRegSnapshot -Path $p2 -Name 'Enabled'
        $svc = Get-Service -Name 'BTAGService' -ErrorAction SilentlyContinue
        $ok1 = ($s1.Existed -and $s1.Type -eq 'DWord' -and [int]$s1.Value -eq 0)
        $ok2 = ($s2.Existed -and $s2.Type -eq 'DWord' -and [int]$s2.Value -eq 0)
        $okSvc = (-not $svc -or $svc.StartType -eq 'Disabled')
        return @{
            AlreadyOptimal = ($ok1 -and $ok2 -and $okSvc)
            Before         = @{ S1 = $s1; S2 = $s2; SvcStart = if ($svc -and $svc.StartType -ne 'Disabled') { [string]$svc.StartType } else { $null } }
            Reason         = if ($ok1 -and $ok2 -and $okSvc) { 'Bluetooth HFP already disabled' } else { 'Disable Bluetooth HFP AudioGateway/HandsFree & BTAGService (A2DP stereo lock)' }
        }
    }
    Apply = {
        param($Env, $Before)
        Set-WinOptRegValue -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\Bluetooth\Audio\Hfp\AudioGateway' -Name 'Enabled' -Type 'DWord' -Value 0
        Set-WinOptRegValue -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\Bluetooth\Audio\Hfp\HandsFree' -Name 'Enabled' -Type 'DWord' -Value 0
        if ($Before.SvcStart) {
            Stop-Service -Name 'BTAGService' -Force -ErrorAction SilentlyContinue
            Set-Service -Name 'BTAGService' -StartupType Disabled -ErrorAction SilentlyContinue
        }
    }
    Verify = {
        $s1 = Get-WinOptRegSnapshot -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\Bluetooth\Audio\Hfp\AudioGateway' -Name 'Enabled'
        $s2 = Get-WinOptRegSnapshot -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\Bluetooth\Audio\Hfp\HandsFree' -Name 'Enabled'
        $svc = Get-Service -Name 'BTAGService' -ErrorAction SilentlyContinue
        return (($s1.Existed -and [int]$s1.Value -eq 0) -and ($s2.Existed -and [int]$s2.Value -eq 0) -and (-not $svc -or $svc.StartType -eq 'Disabled'))
    }
    Revert = {
        param($Env, $Before)
        if ($Before.S1) { Restore-WinOptRegSnapshot -Snap $Before.S1 }
        if ($Before.S2) { Restore-WinOptRegSnapshot -Snap $Before.S2 }
        if ($Before.SvcStart) { Set-Service -Name 'BTAGService' -StartupType $Before.SvcStart -ErrorAction SilentlyContinue }
    }
})
```

---

## 5. New Zero-Write Advisories (`ADV-43`..`ADV-48`)

All advisories are **100% read-only**, locale-independent, PS 5.1 StrictMode safe, and fast (`< 300 ms`).

### 5.1 `ADV-43`: High-Polling-Rate Mouse USB xHCI Controller Contention & External Hub Topology Audit
- **Why:** High-polling-rate mice (2k/4k/8k Hz) generate up to 8,000 interrupts/sec. Routing a mouse through an external/front-panel USB hub or sharing the same PCIe xHCI controller with high-bandwidth isochronous devices (USB cameras, capture cards, USB audio DACs) causes polling jitter and micro-stutter.
- **Detection Logic (Verified on Live Win11):**
  - Walk `Get-PnpDeviceProperty -InstanceId $cur -KeyName 'DEVPKEY_Device_Parent'` (max 6 hops) from every active `Class=Mouse` (`HID\VID_*` / `USB\VID_*`) up to its `USB\ROOT_HUB*` and `PCI\VEN_*` xHCI host controller.
  - Count total active PCIe xHCI controllers (`Get-PnpDevice -Class USB -Status OK | Where-Object { $_.Service -eq 'USBXHCI' }`).
  - **Trigger A (`INFO`):** Mouse parent chain traverses an intermediate `USB\VID_*` hub (`Service -in @('USBHUB3','USBHUB')`) between the mouse and `USB\ROOT_HUB*` -> advise plugging directly into a rear motherboard I/O port (ideally CPU-routed).
  - **Trigger B (`INFO`):** System has `>= 2` xHCI controllers AND the mouse's PCIe xHCI controller also hosts an active USB Camera/Capture Card (`Class -in @('Camera','Image')`) or USB Audio DAC (`Service -in @('usbaudio','usbaudio2')`) -> advise moving the mouse to a separate xHCI controller port (rear I/O USB 3.x vs USB 2.0/chipset) for dedicated 2k/4k/8k Hz polling headroom.

### 5.2 `ADV-44`: 14-Day USB xHCI / Hub Port Reset & Enumeration Failure Triage
- **Why:** Catches flaky front-panel USB cables, overloaded bus power, or AMD/Intel chipset USB dropouts that cause periodic mouse freezes or USB DAC disconnects.
- **Detection Logic:** Single-pass XPath on `System` log (last 14 days, `-MaxEvents 30`):
  - `Provider[@Name='Microsoft-Windows-USB-USBXHCI' or @Name='Microsoft-Windows-USB-USBHUB3']` with `Level <= 3` (Warning/Error/Critical).
  - Trigger `WARN` if `>= 3` events in 14 days -> advise checking rear I/O ports, BIOS/chipset drivers, or powered USB hub.

### 5.3 `ADV-45`: Bloated OEM Audio APO & Service Audit (Nahimic, Sonic Studio, Waves MaxxAudio, DTS/THX)
- **Why:** OEM audio suites inject kernel/user-mode Audio Processing Objects (APOs) into `MMDevices\...\FxProperties` that are among the #1 causes of `LatencyMon` DPC spikes, audio pops, and game micro-stutters on Windows 11. Because disabling them can reduce laptop speaker loudness or break Dell/Alienware jack-sensing, this MUST be an advisory rather than an auto-tweak.
- **Detection Logic:**
  - Check active/non-disabled OEM APO services: `NahimicService`, `WavesSysSvc`, `WavesAudioService`, `RtkAudioUniversalService` (only flag `RtkAudioUniversalService` if paired with Nahimic/Sonic/Waves!), `SonicStudio*`, `A-Volute*`, `DTSApo4Service`, `THXService`.
  - Check active `HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\MMDevices\Audio\Render\{GUID}` (`DeviceState -eq 1`) for `FxProperties` where `{1da5d803-d492-4edd-8c23-e0c0ffee7f0e},5` (`PKEY_AudioEndpoint_Disable_SysFx`) is absent or `0` (enhancements ON).
  - If known heavy OEM APO service (`NahimicService`, `WavesSysSvc`, `WavesAudioService`, `SonicStudio*`, `A-Volute*`, `DTSApo4Service`) is running AND enhancements are ON -> emit `INFO` advising to test disabling **Audio Enhancements** in *Settings > System > Sound* if experiencing audio crackling or DPC spikes (noting laptop speaker EQ caveat).

### 5.4 `ADV-46`: Bluetooth Headset Hands-Free Telephony (HFP) Trap & Win11 24H2+ LE Audio Guidance
- **Why:** Users frequently report "muffled/underwater audio" in games or voice chat when using Bluetooth headphones because Windows switches from A2DP Stereo to 16 kHz mono HFP.
- **Detection Logic:**
  - Check for active/OK Bluetooth Hands-Free Audio endpoints (`Get-PnpDevice -Status OK | Where-Object { $_.InstanceId -like 'BTHHFENUM\*' -or $_.Service -eq 'BthHFAud' }`) alongside an active Bluetooth A2DP stereo audio device (`BTHENUM\*`).
  - Emit `INFO`: explain the HFP mono-audio trap, recommend `-OptIn OPT-AUD-01` if the user has a dedicated external/laptop mic, and on Win11 `BuildNumber -ge 26100` (24H2/25H2) note that Bluetooth LE Audio headsets support super-wideband stereo mic without HFP degradation.

### 5.5 `ADV-47`: Active Audio Endpoint Sample Rate, WASAPI Exclusive Mode & Spatial Sound Audit
- **Why:** Misconfigured audio formats either waste CPU/DPC on shared-mode resampling (`192 kHz` / `384 kHz` in Windows mixer for games/media mastered at `48 kHz`) or leave an endpoint stuck in low-bandwidth telephony mode (`< 44.1 kHz`).
- **Detection Logic (Verified Live Byte Offsets):**
  - Enumerate `HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\MMDevices\Audio\Render\{GUID}` where `DeviceState -eq 1`.
  - Read `Properties\{f19f064d-082c-4e27-bc73-6882a1bb8e4c},0` (`PKEY_AudioEngine_DeviceFormat`, `REG_BINARY`, length `>= 24`):
    - `nChannels = [BitConverter]::ToUInt16($fmt, 10)`
    - `nSamplesPerSec = [BitConverter]::ToUInt32($fmt, 12)`
    - `wBitsPerSample = [BitConverter]::ToUInt16($fmt, 22)`
  - **Trigger A (`INFO`):** `nSamplesPerSec -ge 192000` -> advise lowering to **48,000 Hz / 24-bit** to eliminate unnecessary Windows Audio Engine resampling CPU/DPC overhead.
  - **Trigger B (`WARN`):** `nSamplesPerSec -gt 0 -and nSamplesPerSec -lt 44100` -> warn endpoint is running at low telephony sample rate (`$sr Hz`).
  - **Trigger C (`INFO`):** `Properties\{b3f8fa53-0004-438e-9003-51a46e139bfc},3` exists and equals `0` -> note WASAPI Exclusive Mode is disabled (blocks low-latency/bit-perfect audio in DAWs and supported games).

### 5.6 `ADV-48`: Extended DPC / Hardware Interrupt (ISR) Storm, Legacy Shared IRQ & Non-1:1 Mouse Sensitivity Audit
- **Why:** `ADV-16` only inspects `PercentDPCTime >= 15%`. It misses runaway hardware interrupt (ISR) storms, legacy line-based IRQ collisions on GPUs/NICs/Audio, and accidental non-1:1 Windows pointer scaling.
- **Detection Logic:**
  - **ISR Storm (`WARN`):** Query `Win32_PerfFormattedData_Counters_ProcessorInformation` (per-core, excluding `_Total`): if max `PercentInterruptTime -ge 10` -> warn of elevated hardware interrupt (ISR) load (inspect ACPI/USB/NIC/GPU drivers).
  - **Legacy Shared PCIe IRQ (`INFO`):** On bare-metal x64, inspect `Get-WinOptRegSnapshot` on discrete GPU (`$Env.DiscreteGpus`) and physical NICs (`MSISupported != 1`) or `Win32_IRQResource` positive shared IRQs -> advise verifying MSI mode on discrete GPU/NIC if `GPU-06` was not applied.
  - **Non-1:1 Windows Pointer Speed (`INFO`):** Read `HKCU*\Control Panel\Mouse\MouseSensitivity`. Default 6/11 (exact 1:1 pixel mapping, zero skipping/interpolation) is `'10'`. If present and `!= '10'` -> inform user that Windows pointer speed is off 6/11 (recommend keeping Windows at 6/11 and adjusting mouse DPI instead for non-raw-input desktop/legacy games).

---

## 6. Rejected Myths & Hazards (Explicitly Excluded from `trim` v5.0)

| # | Tweak / Myth | Verdict | Technical Evidence & Hazard |
| :--- | :--- | :--- | :--- |
| 1 | **Lowering `MouseDataQueueSize` / `KeyboardDataQueueSize` to `16`–`20`** | **REJECTED (Inverted to Tier 1 Repair `INP-05`)** | Modern competitive games use Raw Input (`WM_INPUT`), rendering queue shrinking placebo. On 4k/8k Hz mice, a 16-packet buffer overflows in 2.0 ms during minor DPC jitter, causing dropped clicks and erratic cursor stalls. |
| 2 | **Forcing `MSISupported = 1` on USB xHCI & HDAudio Controllers** | **REJECTED (Hazard)** | Unlike discrete GPUs (`GPU-06`), forcing MSI on USB xHCI or HDAudio controllers causes USB Code 10/43 dropouts, `usbaudio.sys` BSODs, and HDAudio popping or complete silence after sleep/wake. Modern xHCI controllers already negotiate MSI/MSI-X natively when supported. |
| 3 | **Hardcoding PCIe `InterruptAffinity` / `AssignmentSetOverride` Masks** | **REJECTED (Hardware-Fragile)** | Pinning xHCI/GPU/NIC interrupts to static cores (e.g., Core 2/4) breaks on Intel Hybrid (P/E-core), AMD Dual-CCD X3D (parked CCD1), and low-core-count CPUs, often worsening latency by pinning interrupts onto E-cores or parked cores. |
| 4 | **`MMCSS\SystemResponsiveness = 0` & `Tasks\Games` (`GPU Priority=8`, `Priority=6`)** | **REJECTED (Placebo / Audio Hazard)** | `SystemResponsiveness = 0` starves background/audio threads (Windows clamps to 10% for non-Pro Audio; `CPU-04` already sets optimal `10`). `GPU Priority` in MMCSS is legacy/ignored by modern WDDM, and most modern games do not register with the MMCSS `Games` task. |
| 5 | **BCD Timer Overrides (`disabledynamictick yes`, `useplatformclock yes`, `useplatformtick yes`)** | **REJECTED (Forbidden by `build.ps1`)** | Explicitly banned by `build.ps1` Gate 1 lint (`ADV-34` warns against them). Breaks tickless idle, increases laptop power draw/thermals, and degrades timer latency on modern Win10/11 TSC hardware. |
| 6 | **Writing Directly to `MMDevices\...\FxProperties` to Force-Disable Enhancements** | **REJECTED (ACL / Tradeoff Hazard)** | Owned by `TrustedInstaller`; requires fragile ACL takeover, breaks laptop speaker EQ/loudness (tinny/quiet audio), breaks Dell Waves jack-sensing, and disables user-configured Dolby Atmos / DTS:X. Handled safely via zero-write `ADV-45`. |
| 7 | **Disabling `AudioEndpointBuilder` or `RtkAudioUniversalService` Blindly** | **REJECTED (Breaks Audio)** | Breaks headphone jack detection, front-panel switching, and Realtek UAD/HDA audio routing. |
| 8 | **Disabling Bluetooth Peripheral Power Saving (`BTHENUM\*` / `BTHLEDevice\*`)** | **REJECTED (Battery Tradeoff)** | Drains wireless Bluetooth mouse/keyboard/headset batteries rapidly with negligible latency benefit beyond radio-level `HW-07`. |
| 9 | **MarkC Mouse Fix (`SmoothMouseXCurve` / `SmoothMouseYCurve` 40-byte overrides)** | **REJECTED (Obsolete)** | Completely redundant when `MouseSpeed = 0` (`OPT-02`) is set or in Raw Input (`WM_INPUT`) games. |
| 10 | **Undocumented `USBXHCI` / `USBHUB3` Kernel Flags (`ThreadDpcEnable=0`, etc.)** | **REJECTED (Stability Hazard)** | Undocumented, brittle across Win11 24H2/25H2 cumulative updates, and risks kernel instability under HVCI/VBS. |

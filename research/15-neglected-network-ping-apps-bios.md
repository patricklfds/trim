# Underserved Areas Audit: Ping/Jitter Frontier, App Ecosystem Hygiene, and BIOS/Hardware Read-Only Advisory

This report closes the final pre-implementation research gaps across three underserved domains—**network ping/jitter frontier**, **non-invasive app ecosystem hygiene**, and **zero-dependency BIOS/hardware read-only advisories**—for inclusion in `WinOptimize` (`dist/WinOptimize.cmd` / `dist/WinOptimize.ps1`, stock Windows 10/11 PowerShell 5.1).

Every recommendation respects the Hard Safety Boundary in [00-MASTER-SPEC.md](00-MASTER-SPEC.md): zero security/update/anti-cheat breakage, zero third-party app config corruption, and 100% reversibility.

---

## 1. Ping & Jitter Frontier

### 1.1 Verdict Matrix: New Tweaks vs. Rejected Myths

| Candidate | Tier / Disposition | Evidence & Engineering Verdict |
|---|---|---|
| **`bbr2` TCP Congestion Provider** (Win11 24H2/25H2) | **Tier 3 — REJECTED (Hazard) + Read-Only Repair Advisory** | Enabling `bbr2` via `netsh int tcp set supplemental ... congestionprovider=bbr2` triggers a confirmed loopback (`127.0.0.1` / `localhost`) TCP stall bug on Win11 24H2/25H2: Steam (`steamwebhelper.exe`) hangs invisibly, and local servers (Node, IIS, Sunshine, Docker/WSL) stall indefinitely unless `loopbacklargemtu=disable` is also forced. Moreover, online games overwhelmingly use UDP, so TCP `bbr2` offers zero gaming ping benefit over `cubic`. **Action:** Never enable `bbr2`. Keep Tier 1 `cubic` baseline, and add a read-only detection/repair check if a user previously enabled `bbr2` via another tweaker. |
| **`ReceiveBuffers` / `TransmitBuffers` Reduction** (`*ReceiveBuffers` / `*TransmitBuffers`) | **Tier 3 — REJECTED (Myth)** | NIC receive/transmit buffers are **DMA descriptor ring slots in host RAM**, not router bufferbloat queues. Packets do not wait for the ring to "fill up" before delivery. Microsoft's Network Adapter Performance Tuning docs confirm that lowering descriptor rings causes **hardware-level packet drops/discards** under burst traffic (inducing millisecond-to-second TCP retransmissions and jitter spikes). **Action:** Never lower NIC ring buffers. Leave at driver defaults; optionally surface `Get-NetAdapterStatistics` receive-discard warnings in diagnostics. |
| **`*PMARPOffload` / `*PMNSOffload`** | **Tier 3 — REJECTED (Myth / Sleep Hazard)** | Power-management ARP (IPv4) and Neighbor Solicitation (IPv6) offloads operate **strictly in low-power sleep states (S3/S4/Modern Standby)** and are 100% inactive during ACPI `S0` active gameplay. Disabling them yields zero latency gain and can break Wake-on-LAN (WoL) or cause spurious sleep wakeups. **Action:** Never touch. |
| **`*PacketCoalescing` (NDIS Packet Coalescing)** | **Tier 2 — Explicit Opt-In Only (Desktop non-S0ix)** | Per Microsoft NDIS 6.30+ docs, `*PacketCoalescing` caches only *matching broadcast/multicast* receive-filter chatter; non-matching unicast game packets bypass the filter and trigger immediate interrupts. However, buggy NIC drivers occasionally exhibit `ndis.sys` DPC spikes with it enabled. **Never disable on S0ix Modern Standby laptops** (required for connected-standby residency). **Action:** Explicit opt-in (`--opt-in`) on desktop non-S0ix Ethernet/Wi-Fi only, skipped if RDP is active. |
| **`InterruptModerationRate` (`ITR` / `*InterruptModeration`)** | **Tier 2 — Explicit Opt-In (Extend Existing)** | Already have `*InterruptModeration = 0` in Tier 2 opt-in (`>=6` cores, desktop Ethernet). Some Intel drivers expose `ITR` (`InterruptModerationRate` = `0` / `Off`) separately from `*InterruptModeration`. Extend the existing opt-in tweak to also set `ITR = 0` when present and non-zero. |
| **RSS Queues (`*NumRssQueues`)** | **Tier 3 — REJECTED for Auto-Override** | Tier 1 already enforces `netsh int tcp set global rss=enabled`. Forcing fixed `*NumRssQueues` (e.g., 2 or 4) across heterogeneous Intel I225/I226 and Realtek OEM drivers can fail silently, trigger driver resets, or increase inter-core cache-miss jitter on low-core CPUs. **Action:** Keep `rss=enabled` in Tier 1; leave queue count at driver/OS default. |
| **`IPv4` vs `IPv6` Priority (`DisabledComponents = 0x20`)** | **Tier 3 — REJECTED for Default (ISP-Dependent)** | Preferring IPv4 (`HKLM\SYSTEM\CurrentControlSet\Services\Tcpip6\Parameters\DisabledComponents = 0x20`) helps *only* when an ISP has broken IPv6 peering, and **hurts** ping/throughput when an ISP has clean native IPv6 and congested CGNAT IPv4. Never force in Tier 1; never unbind IPv6 from adapters. |
| **Policy-Based QoS (DSCP Tagging)** | **Tier 3 — REJECTED for One-Click (Advisory Only)** | Residential ISPs universally strip/zero DSCP markings at the WAN edge (CMTS/ONT/DSLAM). Windows Policy-based QoS only helps *local* LAN/Wi-Fi WMM contention, requires brittle per-game `.exe` paths (breaking across launcher/anti-cheat wrappers) plus `Tcpip\QoS\Do not use NLA = 1`, and is ineffective without router-side WMM/SQM support. **Action:** Do not write QoS policies; show an advisory recommending Ethernet + router SQM (`CAKE`/`fq_codel`) if jitter/bufferbloat is suspected. |

---

### 1.2 New Tier 2 Opt-In Network Tweak (Exact Code & Guards)

#### Tweak: Disable NDIS Packet Coalescing + Intel `ITR` Extension (Desktop Non-S0ix Opt-In)
- **Guards:** Desktop (`IsLaptop -eq $false`), non-S0ix (`IsModernStandby -eq $false`), no active RDP session (`HasActiveRDP -eq $false`), physical Ethernet adapter Up, `PhysicalCores -ge 6` (for `ITR`).
- **Criticality:** `NetworkCritical` (auto-rollback via WAL if adapter drops or DNS probe fails).

```powershell
# Tier 2 Opt-In: Disable *PacketCoalescing on desktop non-S0ix active physical NICs
$adapters = Get-NetAdapter -Physical | Where-Object { $_.Status -eq 'Up' }
foreach ($nic in $adapters) {
    $prop = Get-NetAdapterAdvancedProperty -Name $nic.Name -RegistryKeyword '*PacketCoalescing' -ErrorAction SilentlyContinue
    if ($prop -and $prop.RegistryValue -ne '0') {
        # Snapshot $prop.RegistryValue before applying
        Set-NetAdapterAdvancedProperty -Name $nic.Name -RegistryKeyword '*PacketCoalescing' -RegistryValue '0' -NoRestart
    }
    # Companion to existing *InterruptModeration opt-in (Ethernet only, >=6 physical cores)
    if ($nic.MediaType -eq '802.3' -and $Profile.PhysicalCores -ge 6) {
        $itr = Get-NetAdapterAdvancedProperty -Name $nic.Name -RegistryKeyword 'ITR' -ErrorAction SilentlyContinue
        if ($itr -and $itr.RegistryValue -ne '0') {
            Set-NetAdapterAdvancedProperty -Name $nic.Name -RegistryKeyword 'ITR' -RegistryValue '0' -NoRestart
        }
    }
}
```

---

### 1.3 Read-Only Network Diagnostics (Zero Writes, Shown in Coverage Receipt)

1. **Wi-Fi 2.4 GHz Band & Weak Signal Warning:** Gaming on 2.4 GHz Wi-Fi suffers severe channel congestion and jitter spikes compared to 5 GHz, 6 GHz, or wired Ethernet.
2. **Ethernet Link Speed / Duplex Sanity Check:** Detects a 1 Gbps/2.5 Gbps NIC negotiated down to `100 Mbps` (damaged Cat5e/Cat6 cable or bad switch port).
3. **`bbr2` Loopback Hazard Detection:** Warns if a prior tweaker set `congestionprovider=bbr2` (with `loopbacklargemtu` still enabled), explaining why Steam/localhost may hang and noting Tier 1 `cubic` repair fixes it.
4. **NIC Hardware Discard / Bufferbloat Awareness:** Checks `Get-NetAdapterStatistics` for non-zero `ReceivedDiscardedPackets` and reminds Wi-Fi/high-jitter users about router SQM (`CAKE`/`fq_codel`).

```powershell
function Get-NetworkReadOnlyAdvisories {
    $advisories = @()

    # 1. Active physical NIC link speed check (Ethernet negotiated at <=100 Mbps)
    $upNics = Get-NetAdapter -Physical -ErrorAction SilentlyContinue | Where-Object { $_.Status -eq 'Up' }
    foreach ($nic in $upNics) {
        if ($nic.PhysicalMediaType -match '802\.3' -and $nic.LinkSpeed -match '^(\d+)\s*Mbps$' -and [int]$Matches[1] -le 100) {
            $advisories += "[WARN] Ethernet '$($nic.Name)' negotiated at $($nic.LinkSpeed) (check cable/router port for 1Gbps+)."
        }
        $stats = Get-NetAdapterStatistics -Name $nic.Name -ErrorAction SilentlyContinue
        if ($stats -and $stats.ReceivedDiscardedPackets -gt 100) {
            $advisories += "[INFO] NIC '$($nic.Name)' has $($stats.ReceivedDiscardedPackets) receive discards (do NOT lower ReceiveBuffers)."
        }
    }

    # 2. Wi-Fi 2.4 GHz band & signal check (locale-resilient numeric channel parsing)
    $wlanRaw = & netsh wlan show interfaces 2>$null
    if ($LASTEXITCODE -eq 0 -and $wlanRaw) {
        $connected = ($wlanRaw -join "`n") -match ':\s*(connected|verbunden|conectado|connect)'
        if ($connected) {
            $chLine  = $wlanRaw | Where-Object { $_ -match '^\s*(Channel|Canal|Kanal)\s*:\s*(\d+)' } | Select-Object -First 1
            $sigLine = $wlanRaw | Where-Object { $_ -match ':\s*(\d+)%\s*$' } | Select-Object -First 1
            if ($chLine -and $chLine -match ':\s*(\d+)') {
                $ch = [int]$Matches[1]
                if ($ch -ge 1 -and $ch -le 14) {
                    $advisories += "[WARN] Connected on 2.4 GHz Wi-Fi (Channel $ch). Switch to 5/6 GHz or Ethernet to cut ping jitter."
                }
            }
            if ($sigLine -and $sigLine -match ':\s*(\d+)%') {
                $sig = [int]$Matches[1]
                if ($sig -lt 65) {
                    $advisories += "[WARN] Weak Wi-Fi signal (${sig}%). Expect packet loss/jitter; move closer or use Ethernet."
                }
            }
        }
    }

    # 3. Prior-tweaker bbr2 loopback bug detection
    $tcpSupp = & netsh int tcp show supplemental 2>$null
    if ($tcpSupp -and (($tcpSupp -join "`n") -match 'bbr2')) {
        $advisories += "[WARN] Experimental TCP 'bbr2' detected (known Win11 24H2/25H2 Steam/localhost hang). Tier 1 restores safe 'cubic'."
    }

    return $advisories
}
```

---

## 2. App Ecosystem Hygiene (Non-Invasive)

### 2.1 Third-Party Browser Policies (Chrome & Brave)

- **Critical Safety Finding on `BackgroundModeEnabled = 0`:**
  - Setting `BackgroundModeEnabled = 0` under the **mandatory** policy key (`HKLM\SOFTWARE\Policies\Google\Chrome` or `BraveSoftware\Brave`) causes three user-visible regressions:
    1. Triggers the **"Managed by your organization"** banner in the browser UI.
    2. Locks the Settings toggle so the user cannot re-enable it.
    3. **Breaks background Web Push notifications** for installed PWAs (e.g., WhatsApp Web, Gmail, Slack, calendar reminders) and background extension alarms when all browser windows are closed.
- **Disposition:** **Tier 2 — Explicit Opt-In Only (`--opt-in` / `--gui`)**, guarded by verifying the browser is actually installed.
  - For **Google Chrome**, use the **`\Recommended`** subkey (`HKLM\SOFTWARE\Policies\Google\Chrome\Recommended`) so the user can override it in Settings without a hard lockout.
  - For **Brave**, Brave's Chromium policy engine reads `HKLM\SOFTWARE\Policies\BraveSoftware\Brave` (optional `BackgroundModeEnabled = 0`, `BraveRewardsDisabled = 1`, `BraveWalletDisabled = 1`, `BraveAIChatEnabled = 0` — strictly opt-in, never Tier 1).

```powershell
# Tier 2 Opt-In: Chrome Recommended background/metrics hygiene (only if Chrome is installed)
$chromeInstalled = (Test-Path "${env:ProgramFiles}\Google\Chrome\Application\chrome.exe") -or
                   (Test-Path "${env:ProgramFiles(x86)}\Google\Chrome\Application\chrome.exe")
if ($chromeInstalled) {
    $regPath = 'HKLM:\SOFTWARE\Policies\Google\Chrome\Recommended'
    New-Item -Path $regPath -Force | Out-Null
    Set-ItemProperty -Path $regPath -Name 'BackgroundModeEnabled'   -Value 0 -Type DWord
    Set-ItemProperty -Path $regPath -Name 'MetricsReportingEnabled' -Value 0 -Type DWord
}
```

### 2.2 Adobe, Updater & Third-Party Telemetry Bloat

- **Why Tier 1 Must NEVER Auto-Disable Third-Party Updaters or License Services:**
  - `AdobeARMservice` (Acrobat Updater) delivers critical PDF security patches; silently disabling it creates a security regression.
  - `AGSService` / `AGMService` (Adobe Genuine Service/Monitor) can trigger license validation warnings on Creative Cloud installs and are automatically restored by Adobe updates.
  - `GoogleUpdaterService` / `MozillaMaintenance` deliver browser zero-day patches.
- **Disposition:**
  - **Tier 3 (Rejected for Tier 1 Auto-Disable):** Never auto-disable third-party updaters (`AdobeARMservice`, Google/Mozilla updaters) or Creative Cloud core services (`CoreSync`, `AGSService`).
  - **Read-Only Bloat Advisory (Zero Writes):** Detect known heavy background bloatware/OEM suites running at idle (`CCXProcess`, `CoreSync`, `AGSService`, `ArmouryCrate.UserSessionHelper`, `RazerAppEngine`, `RazerCortex`, `iCUE`, `Norton*`, `McAfee*`) and list them in the Coverage Receipt so the user can disable their "Launch at login" toggles cleanly in-app.

### 2.3 Multi-Overlay Conflict Detection (Read-Only Advisory Only)

- **Why Never Auto-Modify Third-Party App Configs:**
  - Editing `%APPDATA%\discord\settings.json`, Steam's `localconfig.vdf`, or NVIDIA/AMD registry hooks behind the user's back risks corrupting JSON/VDF files, breaking Steam invites/purchase checkout, or killing ShadowPlay/Instant Replay clips the user actively relies on.
- **Disposition:** **Read-Only Multi-Overlay Conflict Advisory.** Detect active/installed overlay injectors and emit an advisory **only when `>= 3` simultaneous overlays are running** (or when notoriously conflicting pairs like NVIDIA Overlay + Discord + Overwolf/RTSS are active concurrently).

```powershell
function Get-OverlayAndBloatAdvisories {
    $advisories = @()
    $procs = (Get-Process -ErrorAction SilentlyContinue).Name | Select-Object -Unique

    # Detect active overlay injectors (read-only)
    $overlayMap = [ordered]@{
        'NVIDIA Overlay' = @('NVIDIA Share', 'NVIDIA Overlay')
        'AMD Adrenalin'  = @('RadeonSoftware')
        'Discord'        = @('Discord')
        'Steam'          = @('steam')
        'RTSS/Afterburn' = @('RTSS', 'MSIAfterburner')
        'Overwolf'       = @('Overwolf')
        'Xbox Game Bar'  = @('GameBar')
    }
    $activeOverlays = @()
    foreach ($kv in $overlayMap.GetEnumerator()) {
        if ($procs | Where-Object { $kv.Value -contains $_ }) {
            $activeOverlays += $kv.Key
        }
    }
    if ($activeOverlays.Count -ge 3) {
        $advisories += "[INFO] $($activeOverlays.Count) overlay apps running ($($activeOverlays -join ', ')). If experiencing DX12/Vulkan stutter or CTDs, disable unused in-game overlays."
    }

    # Detect heavy background third-party bloat (read-only)
    $bloatMap = [ordered]@{
        'Adobe CC Background' = @('CCXProcess', 'CoreSync', 'AGSService')
        'ASUS Armoury Crate'  = @('ArmouryCrate.UserSessionHelper', 'LightingService')
        'Razer Cortex/Synapse'= @('RazerCortex', 'RazerAppEngine')
        'Corsair iCUE'        = @('iCUE')
    }
    $foundBloat = @()
    foreach ($kv in $bloatMap.GetEnumerator()) {
        if ($procs | Where-Object { $kv.Value -contains $_ }) {
            $foundBloat += $kv.Key
        }
    }
    if ($foundBloat.Count -gt 0) {
        $advisories += "[INFO] Heavy background suites active: $($foundBloat -join ', '). Consider disabling Launch-at-Login in their app settings."
    }

    return $advisories
}
```

---

## 3. BIOS & Hardware Read-Only Advisory ("Nothing Left To Do")

All 7 checks below are **100% read-only**, require **zero external binaries** (stock PowerShell 5.1 + CIM/WMI/PnP/Win32 P/Invoke), run in `< 1.5 s` total, and print directly into the final **Coverage & Safety Receipt** so the user knows every remaining hardware/BIOS bottleneck outside Windows' control.

### 3.1 RAM XMP / EXPO / DOCP & Single-Channel vs. Dual-Channel Check

- **SMBIOS Type Mapping (DMTF SMBIOS 3.4+ Spec):**
  - `26` = DDR4, `30` = LPDDR4, `34` = DDR5, `35` = LPDDR5. *(Do NOT map `27` to DDR5; `27` is LPDDR1.)*
- **XMP/EXPO Heuristic:**
  - **DDR4 (`26`)** with `ConfiguredClockSpeed -le 2400` (e.g., 2133/2400 MT/s JEDEC base) on a desktop motherboard → warn that XMP/DOCP is likely disabled in BIOS.
  - **DDR5 (`34`)** with `ConfiguredClockSpeed -le 4800` (4800 MT/s JEDEC base) on a desktop motherboard → warn that XMP/EXPO is likely disabled in BIOS.
  - Skip XMP warning on laptops (`IsLaptop -eq $true`) and soldered `LPDDR4`/`LPDDR5` (`30`/`35`) where BIOS XMP toggles do not exist.
- **Single-Channel vs. Dual-Channel Heuristic:**
  - `Win32_PhysicalMemory` does not expose a direct channel boolean, so evaluate populated DIMM count and capacities:
    - `Count -eq 1` (non-LPDDR desktop/laptop with 1 DIMM) → **Single-Channel detected** (significant gaming 1% low FPS loss; DDR5 single-DIMM runs two 32-bit sub-channels, still half of dual-DIMM 128-bit bandwidth).
    - `Count -eq 2` with mismatched capacities → **Flex/Asymmetric channel** advisory.
    - `Count -eq 2` with matching capacities whose `DeviceLocator` indicates adjacent slots on the same channel (e.g., `DIMM_A1` + `DIMM_A2`) → warn to verify alternating slots (`A2`/`B2`).

```powershell
function Get-MemoryHardwareAdvisories {
    param([bool]$IsLaptop)
    $advisories = @()
    $dimms = @(Get-CimInstance -ClassName Win32_PhysicalMemory -ErrorAction SilentlyContinue)
    if ($dimms.Count -eq 0) { return $advisories }

    $smbiosType = $dimms[0].SMBIOSMemoryType
    $clk = ($dimms | Measure-Object -Property ConfiguredClockSpeed -Minimum).Minimum
    if (-not $clk) { $clk = ($dimms | Measure-Object -Property Speed -Minimum).Minimum }

    # 1. XMP / EXPO / DOCP check (desktop non-LPDDR only)
    if (-not $IsLaptop) {
        if ($smbiosType -eq 26 -and $clk -gt 0 -and $clk -le 2400) {
            $advisories += "[BIOS] DDR4 running at $clk MT/s (JEDEC base). Enable XMP/DOCP in BIOS if your kit is rated higher."
        } elseif ($smbiosType -eq 34 -and $clk -gt 0 -and $clk -le 4800) {
            $advisories += "[BIOS] DDR5 running at $clk MT/s (JEDEC base). Enable XMP/EXPO in BIOS if your kit is rated higher."
        }
    }

    # 2. Single-Channel / Slot placement check (skip soldered LPDDR4/LPDDR5)
    $isSoldered = ($smbiosType -in 27, 28, 29, 30, 35)
    if (-not $isSoldered) {
        if ($dimms.Count -eq 1) {
            $advisories += "[HW] Single RAM stick detected (Single-Channel). Adding a matched 2nd stick boosts gaming 1% lows."
        } elseif ($dimms.Count -eq 2) {
            $locs = ($dimms.DeviceLocator -join ',')
            if ($locs -match 'A1.*A2|A2.*A1|B1.*B2|B2.*B1|ChannelA.*ChannelA|ChannelB.*ChannelB') {
                $advisories += "[HW] 2 RAM sticks appear in the same memory channel ($locs). Move to alternating slots (e.g., A2+B2) for Dual-Channel."
            }
        }
    }
    return $advisories
}
```

### 3.2 Resizable BAR (ReBAR) / Above 4G Decoding Check

- **Exact Detection Logic:**
  - Checking `StartingAddress > 4GB` alone only proves *Above 4G Decoding*, NOT Resizable BAR (a non-ReBAR GPU still has a 256 MB BAR1).
  - True **Resizable BAR / AMD SAM** is confirmed when a discrete PCIe GPU (`VEN_10DE` / `VEN_1002` / `VEN_8086` Arc) has a `Win32_DeviceMemoryAddress` allocation **strictly larger than 256 MB** (`(EndingAddress - StartingAddress + 1) -gt 268435456`, typically 4 GB–24 GB = "Large Memory Range").
- **Guard:** Run only on verified discrete modern GPUs (skip iGPUs and VMs).

```powershell
function Get-ReBarAdvisory {
    param([string]$DiscreteGpuPnpId)
    if (-not $DiscreteGpuPnpId) { return @() }

    $escaped = $DiscreteGpuPnpId -replace '\\', '\\'
    $allocs = Get-CimInstance -ClassName Win32_PNPAllocatedResource -ErrorAction SilentlyContinue |
              Where-Object { $_.Dependent.DeviceID -eq $DiscreteGpuPnpId -and $_.Antecedent.CimClass.CimClassName -eq 'Win32_DeviceMemoryAddress' }

    $hasLargeBar = $false
    foreach ($a in $allocs) {
        $start = [uint64]$a.Antecedent.StartingAddress
        $mem   = Get-CimInstance -ClassName Win32_DeviceMemoryAddress -Filter "StartingAddress='$start'" -ErrorAction SilentlyContinue
        if ($mem) {
            $sizeBytes = ([uint64]$mem.EndingAddress - [uint64]$mem.StartingAddress) + 1
            if ($sizeBytes -gt 268435456) { $hasLargeBar = $true; break } # > 256 MB = ReBAR active
        }
    }

    if (-not $hasLargeBar) {
        return @("[BIOS] Resizable BAR / AMD SAM not detected (GPU BAR <= 256 MB). Enable 'Above 4G Decoding' + 'Resizable BAR' in BIOS (requires UEFI/CSM Off).")
    }
    return @()
}
```

### 3.3 Monitor Refresh Rate Stuck at 60 Hz on High-Refresh Display

- **Why WMI `Win32_VideoController.MaxRefreshRate` Is Insufficient:** WMI frequently reports `MaxRefreshRate` for a lower resolution or misreports multi-monitor setups.
- **Zero-Dependency Solution:** Use a compact `Add-Type` P/Invoke to `user32.dll` `EnumDisplaySettingsEx` to compare each active monitor's **current** `dmDisplayFrequency` against the **maximum supported** `dmDisplayFrequency` **at the exact same active resolution (`dmPelsWidth x dmPelsHeight`)**.

```powershell
function Get-RefreshRateAdvisories {
    $advisories = @()
    if (-not ('WinOpt.DisplayCheck' -as [type])) {
        Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
namespace WinOpt {
    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Ansi)]
    public struct DEVMODE {
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)] public string dmDeviceName;
        public short dmSpecVersion, dmDriverVersion, dmSize, dmDriverExtra;
        public int dmFields, dmPositionX, dmPositionY, dmDisplayOrientation, dmDisplayFixedOutput;
        public short dmColor, dmDuplex, dmYResolution, dmTTOption, dmCollate;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)] public string dmFormName;
        public short dmLogPixels; public int dmBitsPerPel, dmPelsWidth, dmPelsHeight, dmDisplayFlags, dmDisplayFrequency;
        public int dmICMMethod, dmICMIntent, dmMediaType, dmDitherType, dmReserved1, dmReserved2, dmPanningWidth, dmPanningHeight;
    }
    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Ansi)]
    public struct DISPLAY_DEVICE {
        public int cb;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)] public string DeviceName;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 128)] public string DeviceString;
        public int StateFlags;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 128)] public string DeviceID;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 128)] public string DeviceKey;
    }
    public static class DisplayCheck {
        [DllImport("user32.dll")] public static extern bool EnumDisplayDevices(string lpDevice, uint iDevNum, ref DISPLAY_DEVICE lpDisplayDevice, uint dwFlags);
        [DllImport("user32.dll")] public static extern bool EnumDisplaySettings(string lpszDeviceName, int iModeNum, ref DEVMODE lpDevMode);
    }
}
'@
    }
    $dd = New-Object WinOpt.DISPLAY_DEVICE; $dd.cb = [Runtime.InteropServices.Marshal]::SizeOf($dd)
    for ($i = 0; [WinOpt.DisplayCheck]::EnumDisplayDevices($null, $i, [ref]$dd, 0); $i++) {
        if (($dd.StateFlags -band 1) -eq 0) { continue } # DISPLAY_DEVICE_ATTACHED_TO_DESKTOP
        $cur = New-Object WinOpt.DEVMODE; $cur.dmSize = [Runtime.InteropServices.Marshal]::SizeOf($cur)
        if (-not [WinOpt.DisplayCheck]::EnumDisplaySettings($dd.DeviceName, -1, [ref]$cur)) { continue }
        $maxHz = $cur.dmDisplayFrequency
        $mode = New-Object WinOpt.DEVMODE; $mode.dmSize = [Runtime.InteropServices.Marshal]::SizeOf($mode)
        for ($m = 0; [WinOpt.DisplayCheck]::EnumDisplaySettings($dd.DeviceName, $m, [ref]$mode); $m++) {
            if ($mode.dmPelsWidth -eq $cur.dmPelsWidth -and $mode.dmPelsHeight -eq $cur.dmPelsHeight -and $mode.dmDisplayFrequency -gt $maxHz) {
                $maxHz = $mode.dmDisplayFrequency
            }
        }
        if ($cur.dmDisplayFrequency -le 60 -and $maxHz -ge 100) {
            $advisories += "[DISPLAY] $($dd.DeviceName) ($($cur.dmPelsWidth)x$($cur.dmPelsHeight)) is running at $($cur.dmDisplayFrequency) Hz, but supports $maxHz Hz! Change in Settings > Display > Advanced."
        }
    }
    return $advisories
}
```

### 3.4 PCIe GPU Link Width Check (Avoiding Idle Link-Speed False Positives)

- **Exact PnP Property Keys (`pciprop.h` GUID `{3ab22e31-8264-4b4e-9af5-a8d2d8e33e62}`):**
  - `DEVPKEY_PciDevice_CurrentLinkWidth` = `{3ab22e31-8264-4b4e-9af5-a8d2d8e33e62} 10`
  - `DEVPKEY_PciDevice_MaxLinkWidth` = `{3ab22e31-8264-4b4e-9af5-a8d2d8e33e62} 12`
  - `DEVPKEY_PciDevice_CurrentLinkSpeed` = `{3ab22e31-8264-4b4e-9af5-a8d2d8e33e62} 9` (`1`=Gen1 .. `5`=Gen5)
  - `DEVPKEY_PciDevice_MaxLinkSpeed` = `{3ab22e31-8264-4b4e-9af5-a8d2d8e33e62} 11`
- **Critical Guard against False Positives:**
  - **NEVER warn on `CurrentLinkSpeed < MaxLinkSpeed`!** Modern GPUs intentionally drop to PCIe Gen1/Gen2 at desktop idle to save power and ramp up under 3D load.
  - **DO warn on `CurrentLinkWidth < MaxLinkWidth`** on **desktop** discrete GPUs (e.g., an x16 GPU running at x4 or x8 due to bottom chipset slot placement, M.2 lane-sharing, or poor riser seating).

```powershell
function Get-GpuPcieWidthAdvisory {
    param([string]$DiscreteGpuPnpId, [bool]$IsLaptop)
    if (-not $DiscreteGpuPnpId -or $IsLaptop) { return @() }

    $curW = (Get-PnpDeviceProperty -InstanceId $DiscreteGpuPnpId -KeyName '{3ab22e31-8264-4b4e-9af5-a8d2d8e33e62} 10' -ErrorAction SilentlyContinue).Data
    $maxW = (Get-PnpDeviceProperty -InstanceId $DiscreteGpuPnpId -KeyName '{3ab22e31-8264-4b4e-9af5-a8d2d8e33e62} 12' -ErrorAction SilentlyContinue).Data
    if ($curW -and $maxW -and $curW -lt $maxW) {
        return @("[HW] Discrete GPU running at PCIe x$curW instead of x$maxW. Verify top CPU PCIe x16 slot seating and BIOS M.2 lane-sharing.")
    }
    return @()
}
```

### 3.5 Outdated GPU Driver Age Check

- Uses `Get-CimInstance Win32_VideoController` (returns native `[datetime]` for `DriverDate`, avoiding WMI DMTF parsing).
- **Guard:** Check discrete GPUs only; warn if driver age `> 180` days (6 months).

```powershell
function Get-GpuDriverAgeAdvisories {
    $advisories = @()
    $gpus = Get-CimInstance -ClassName Win32_VideoController -ErrorAction SilentlyContinue |
            Where-Object { $_.PNPDeviceID -match '^PCI\\VEN_(10DE|1002|8086)' -and $_.DriverDate }
    foreach ($g in $gpus) {
        $ageDays = [int]((Get-Date) - $g.DriverDate).TotalDays
        if ($ageDays -gt 180) {
            $advisories += "[DRIVER] GPU '$($g.Name)' driver is $ageDays days old ($($g.DriverDate.ToString('yyyy-MM-dd'))). Update for latest game optimizations & security fixes."
        }
    }
    return $advisories
}
```

### 3.6 Disk SMART / Reliability Health & Low SSD Free Space (<15%) Check

- **Why `<15%` Free Space Matters on NVMe/SATA SSDs:** Modern TLC/QLC NVMe drives rely on dynamic pseudo-SLC write caching and background garbage collection; filling an SSD past 85–90% collapses SLC cache size and causes severe write latency and frame-time hitches during asset streaming/shader compilation.
- **SMART / Health Check:** Combines `Get-PhysicalDisk` (`HealthStatus -ne 'Healthy'`) with `Get-StorageReliabilityCounter` (`Wear -ge 85`, `ReadErrorsUncorrected -gt 0`, `WriteErrorsUncorrected -gt 0`, `Temperature -ge 70`). Gracefully handles blank counters on USB/RAID/VMs.

```powershell
function Get-StorageHealthAdvisories {
    $advisories = @()

    # 1. SMART / PhysicalDisk Health & Reliability Counters
    $disks = Get-PhysicalDisk -ErrorAction SilentlyContinue
    foreach ($d in $disks) {
        if ($d.HealthStatus -and $d.HealthStatus -ne 'Healthy') {
            $advisories += "[STORAGE-CRIT] Disk '$($d.FriendlyName)' HealthStatus=$($d.HealthStatus) ($($d.OperationalStatus)). Back up data immediately!"
        }
        $rc = $d | Get-StorageReliabilityCounter -ErrorAction SilentlyContinue
        if ($rc) {
            if ($rc.ReadErrorsUncorrected -gt 0 -or $rc.WriteErrorsUncorrected -gt 0) {
                $advisories += "[STORAGE-CRIT] Disk '$($d.FriendlyName)' reports uncorrected errors (R:$($rc.ReadErrorsUncorrected) / W:$($rc.WriteErrorsUncorrected)). Back up now!"
            }
            if ($null -ne $rc.Wear -and $rc.Wear -ge 85) {
                $advisories += "[STORAGE-WARN] SSD '$($d.FriendlyName)' wear is at $($rc.Wear)% of rated endurance."
            }
            if ($null -ne $rc.Temperature -and $rc.Temperature -ge 70) {
                $advisories += "[STORAGE-WARN] Disk '$($d.FriendlyName)' temperature is $($rc.Temperature)C (thermal throttling risk)."
            }
        }
    }

    # 2. Low Free Space (<15%) on fixed SSD/NVMe volumes
    $vols = Get-Volume -ErrorAction SilentlyContinue | Where-Object { $_.DriveLetter -and $_.DriveType -eq 'Fixed' -and $_.Size -gt 0 }
    foreach ($v in $vols) {
        $pctFree = [math]::Round(($v.SizeRemaining / $v.Size) * 100, 1)
        if ($pctFree -lt 15) {
            $freeGB = [math]::Round($v.SizeRemaining / 1GB, 1)
            $advisories += "[STORAGE-WARN] Drive $($v.DriveLetter):\ has only $pctFree% free ($freeGB GB). Keep >=15% free on SSDs to preserve NVMe SLC cache & write speed."
        }
    }
    return $advisories
}
```

---

## 4. Summary of Integration into `00-MASTER-SPEC.md`

1. **New Tier 2 Opt-In Tweaks:**
   - Desktop non-S0ix `*PacketCoalescing = 0` + Intel `ITR = 0` (`>=6` cores Ethernet, skip if RDP active).
   - Chrome (`HKLM\SOFTWARE\Policies\Google\Chrome\Recommended`) / Brave opt-in background/telemetry policies (guarded by install check; never Tier 1 to avoid breaking PWA notifications or showing "Managed by organization").
2. **New Tier 3 Rejected Myths Added:**
   - `bbr2` TCP congestion provider on Win11 24H2/25H2 (loopback/Steam hang bug).
   - Lowering `ReceiveBuffers` / `TransmitBuffers` (DMA descriptor starvation causes packet drops).
   - Disabling `*PMARPOffload` / `*PMNSOffload` (sleep-only, zero S0 gaming impact, breaks WoL/sleep).
   - Forcing `*NumRssQueues`, `DisabledComponents = 0x20` (ISP-dependent), Policy-based QoS DSCP tagging (stripped by ISPs), auto-disabling third-party updaters (`AdobeARMservice`), or auto-modifying Steam/Discord/NVIDIA overlay configs.
3. **New Read-Only Advisories (Zero Writes, Coverage Receipt):**
   - **Network:** 2.4 GHz Wi-Fi band & `<65%` signal warning, Ethernet `<=100 Mbps` link-speed warning, NIC receive-discards check, prior-tweaker `bbr2` detection.
   - **App Ecosystem:** `>=3` active overlay injectors conflict warning, heavy OEM/Adobe background bloatware advisory.
   - **BIOS / Hardware:** RAM XMP/EXPO/DOCP (`SMBIOSMemoryType` 26/34), Single-Channel / same-channel DIMM placement, Resizable BAR (`>256 MB` GPU BAR allocation), Monitor stuck at `<=60 Hz` (`EnumDisplaySettings`), Desktop GPU PCIe link width (`CurrentLinkWidth < MaxLinkWidth`, never flagging idle `LinkSpeed`), GPU driver age (`>180` days), and Disk SMART/Wear/Temp + `<15%` SSD free space warning.

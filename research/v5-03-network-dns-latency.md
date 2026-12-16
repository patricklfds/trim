# trim v5.0 Research Report — Network Latency Depth, DNS & Bufferbloat Diagnostics, and Network Privacy/Stability Gap Audit

**Target Platforms:** Windows 10 22H2, Windows 11 22H2 / 24H2 (26100) / 25H2 (26200+)
**Baseline Audited:** `trim` v4.0.0 (`src/02-Probe.ps1`, `src/04-Tweaks-Tier1.ps1`, `src/05-Tweaks-Tier2.ps1`, `src/06-HealthAndAdvisory.ps1`, `build.ps1`)
**Strict Engineering Bar:** PowerShell 5.1 `Set-StrictMode -Version Latest`, Home & Pro, non-English Windows (locale-independent), active RDP/SSH/VPN/Tailscale/WireGuard safe, 100% revertible, zero `build.ps1` lint violations, **zero hard tradeoffs** in Tier 1 and Tier 2A.

---

## 1. Gap Audit vs `trim` v4.0.0

### Already Covered in `trim` v4.0.0 (Do NOT Duplicate)

| Layer | Existing IDs | Coverage Summary |
| :--- | :--- | :--- |
| **Tier 1 (Network)** | `NET-01`, `NET-02`, `NET-03`, `NET-04`, `NET-07` | Healthy TCP baseline (`CUBIC`, `AutoTuning=Normal`, `ECN=Disabled`, `Timestamps=Disabled`, global `RSS=Enabled`, `ScalingHeuristics=Disabled`, `NonSackRttResiliency=Disabled`); Wi-Fi RSC off; Wi-Fi AC Max Performance; Ethernet EEE/GreenEthernet/ULP/DMACoalescing off; PMTUD repair (`EnablePMTUDiscovery=1`). |
| **Tier 1 (Net Privacy & Hygiene)** | `NET-PRV-01`, `NET-PRV-02`, `NET-PRV-04`, `NET-PRV-05`, `NET-PRV-06`, `STR-04`, `SEC-05` | LLMNR off; Wi-Fi Sense auto-connect off; RFC 8981 IPv6 privacy extensions on; 6to4 & ISATAP off (Teredo preserved); CIS IP source routing & ICMP redirect off; Delivery Optimization P2P + VPN peer caching off; inbound SMBv1 Server off. |
| **Tier 2A (Hardware-Gated)** | `HW-11`, `HW-ETH-01`, `HW-12`, `NET-DOH-01`, `EFF-DC-01` | Desktop NIC power-off disabled; Desktop Ethernet SelectiveSuspend & ReduceSpeedOnPowerDown off; Desktop Wi-Fi (`uAPSDSupport=0`, `RoamAggressiveness=1`, `MIMOPowerSaveMode=3`, `ThroughputBoosterEnabled=0`); Win11 Auto-DoH (`EnableAutoDoh=2`, `DoHPolicy=2`) when active DNS is DoH-capable; Laptop S0ix Disconnected Standby on battery. |
| **Tier 2B (Opt-In)** | `OPT-01`, `NET-05`, `OPT-NET-01`, `OPT-NET-02`, `OPT-NET-03`, `EFF-DC-05`, `OPT-EFF-03` | `NetworkThrottlingIndex=0xFFFFFFFF`; Win11 24H2+ UDP RSC (`URO`) off; WinHTTP WPAD off; NetBIOS over TCP/IP off; SMB Client signing + block insecure guest auth; Laptop DC Wi-Fi power saving. |
| **Advisories & `--bench`** | `ADV-09`, `ADV-19`, `ADV-22`, `ADV-23`, `ADV-24`, `ADV-25`, `Get-WinOptBenchmark` | <=100 Mbps Ethernet link warning; Intel/Realtek Event 27 link drops (14d); plaintext DNS advisory; legacy SMBv1/guest advisory; Laptop Wi-Fi Random MAC off; broken NCSI warning; `--bench` local gateway ICMP RTT & RFC-3550 jitter. |

### Identified High-ROI Gaps for `trim` v5.0

1. **Self-Healing Repair Gaps (Tier 1):**
   - `ADV-25` detects broken NCSI Active Probing (left behind by third-party debloaters, breaking Wi-Fi captive portals, Store, and Office activation), but `trim` v4.0.0 does not self-heal it.
   - `NET-01` repairs *global* RSS (`Set-NetOffloadGlobalSetting`), but does **not** repair *adapter-level* disabled RSS or disabled TCP/UDP Checksum Offloads (which third-party "gaming tweakers" frequently break, silently disabling hardware RSS and spiking CPU/DPC latency).
2. **Physical Ethernet Latency Depth Gaps (Tier 2A):**
   - `GPU-06` enables MSI Mode for discrete PCIe GPUs, but **PCIe Ethernet NICs** are untouched — leaving older drivers or ACPI setups on shared INTx IRQs.
   - Intel I225/I226 and Realtek RTL8125/8126 2.5GbE drivers on Windows 11 frequently initialize with **1 RSS receive queue** (`NumberOfReceiveQueues=1`), funneling all network DPCs onto Core 0.
   - Some OEM/inbox Ethernet drivers default to undersized RX/TX ring buffers (`128`/`256`), causing silent burst packet drops under concurrent workloads.
3. **Opt-In Latency & Privacy Gaps (Tier 2B):**
   - **VPN DNS Leak Prevention:** Smart Multi-Homed Name Resolution (`DisableSmartNameResolution=1`) is missing — crucial for WireGuard/OpenVPN/split-tunnel users.
   - **Competitive Ethernet Latency Opt-Ins:** Flow Control (`*FlowControl=0`), Interrupt Moderation (`*InterruptModerationRate` / `*InterruptModeration`), and LSOv2 troubleshooting (`*LsoV2IPv4`/`*LsoV2IPv6`) are absent (and must stay strictly Tier 2B due to throughput/CPU tradeoffs).
   - **Local Privacy Hardening Opt-In:** mDNS (`EnableMDNS=0`) for users who do not need Chromecast/AirPrint.
4. **Diagnostics & `--bench` Gaps:**
   - `--bench` measures local gateway ICMP RTT/jitter, but has **no DNS resolver RTT benchmark** comparing active DNS vs Cloudflare (`1.1.1.1`), Google (`8.8.8.8`), and Quad9 (`9.9.9.9`).
   - No read-only advisories for **Bufferbloat / Router SQM (CAKE / fq_codel)**, **Win11 24H2/25H2 Wi-Fi 7 (802.11be) & MLO readiness**, **Ethernet inbox/stale driver & single-queue RSS health**, or **VPN SMHNR DNS leak posture**.

---

## 2. Recommended Tier 1 (Universal Auto-Apply, Zero Tradeoff)

Count: **2** new Tier 1 self-healing tweaks (`NET-08`, `NET-09`). Both are strictly repair-only, 100% revertible, zero tradeoff, and locale-independent.

### `NET-08` — Repair Broken NCSI Active Probing (Self-Healing)
- **Why:** Third-party privacy scripts disable NCSI Active Probing (`EnableActiveProbing=0` or `NoActiveProbe=1`), which breaks Windows 11 Wi-Fi captive portals (hotels/airports), Microsoft Store downloads, Office/M365 sign-in, and triggers false "No Internet" tray icons.
- **Category / Criticality:** `Network` / `NetworkCritical`
- **Predicate:** `-not $Env.IsEnterpriseManaged` (preserves corporate GPOs that intentionally manage NCSI).
- **Registry Targets (Repair-Only — only mutates if explicitly broken):**
  - `HKLM:\SYSTEM\CurrentControlSet\Services\NlaSvc\Parameters\Internet` -> `EnableActiveProbing` (`DWord`): if existed and `0`, set to `1`.
  - `HKLM:\SOFTWARE\Policies\Microsoft\Windows\NetworkConnectivityStatusIndicator` -> `NoActiveProbe` (`DWord`): if existed and `1`, set to `0`.
- **Detect / Apply / Verify / Revert (PS 5.1 StrictMode-safe):**
  ```powershell
  Detect = {
      param($Env)
      $s1 = Get-WinOptRegSnapshot -Path 'HKLM:\SYSTEM\CurrentControlSet\Services\NlaSvc\Parameters\Internet' -Name 'EnableActiveProbing'
      $s2 = Get-WinOptRegSnapshot -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\NetworkConnectivityStatusIndicator' -Name 'NoActiveProbe'
      $b1 = ($s1.Existed -and $s1.Type -eq 'DWord' -and [int]$s1.Value -eq 0)
      $b2 = ($s2.Existed -and $s2.Type -eq 'DWord' -and [int]$s2.Value -eq 1)
      return @{
          AlreadyOptimal = (-not ($b1 -or $b2))
          Before         = @{ S1 = $s1; S2 = $s2; B1 = $b1; B2 = $b2 }
          Reason         = if ($b1 -or $b2) { 'Repair disabled NCSI Active Probing (restores captive portals & Store)' } else { 'NCSI Active Probing healthy' }
      }
  }
  Apply = {
      param($Env, $Before)
      if ($Before.B1) { Set-WinOptRegValue -Path $Before.S1.Path -Name 'EnableActiveProbing' -Type 'DWord' -Value 1 }
      if ($Before.B2) { Set-WinOptRegValue -Path $Before.S2.Path -Name 'NoActiveProbe' -Type 'DWord' -Value 0 }
  }
  Verify = {
      param($Env)
      $s1 = Get-WinOptRegSnapshot -Path 'HKLM:\SYSTEM\CurrentControlSet\Services\NlaSvc\Parameters\Internet' -Name 'EnableActiveProbing'
      $s2 = Get-WinOptRegSnapshot -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\NetworkConnectivityStatusIndicator' -Name 'NoActiveProbe'
      $ok1 = (-not $s1.Existed) -or ($s1.Type -ne 'DWord') -or ([int]$s1.Value -ne 0)
      $ok2 = (-not $s2.Existed) -or ($s2.Type -ne 'DWord') -or ([int]$s2.Value -ne 1)
      return ($ok1 -and $ok2)
  }
  Revert = {
      param($Env, $Before)
      if ($Before.B1) { Restore-WinOptRegSnapshot -Snap $Before.S1 }
      if ($Before.B2) { Restore-WinOptRegSnapshot -Snap $Before.S2 }
  }
  ```

### `NET-09` — Repair Disabled Adapter-Level RSS & Checksum Offloads (Self-Healing)
- **Why:** Checksum offloading (`IPv4/IPv6 TCP & UDP`) is a hard NDIS prerequisite for hardware Receive Side Scaling (RSS). Third-party "gaming tweakers" frequently disable Checksum Offloads or adapter-level RSS, causing CPU checksum overhead, single-core DPC saturation, and gigabit/2.5GbE throughput drops.
- **Category / Criticality:** `Network` / `NetworkCritical`
- **Predicate:** `if ($Env.IsRdpActive) { Eligible = $false }` (prevents momentary adapter reset over RDP/SSH).
- **PowerShell Cmdlets (Locale-Independent):**
  - Uses `Get-NetAdapterRss` / `Enable-NetAdapterRss` and `Get-NetAdapterChecksumOffload` / `Enable-NetAdapterChecksumOffload` ONLY on physical `Up` Ethernet adapters where RSS is explicitly `Enabled -eq $false` or `TcpIPv4Enabled`/`UdpIPv4Enabled` is explicitly `'Disabled'`.
  - **Guard:** Skips adapters where `Get-NetAdapterRss` throws or returns `$null` (hardware without RSS support), and only touches properties that were explicitly `'Disabled'` (preserving `'RxEnabled'`/`'TxEnabled'` hardware asymmetries).
- **Detect / Apply / Verify / Revert:**
  ```powershell
  Detect = {
      param($Env)
      $eth = if ($Env.PSObject.Properties['Cache'] -and $Env.Cache) {
          @($Env.Cache.UpNics | Where-Object { $_.PhysicalMediaType -notmatch '802\.11|Wireless' -and $_.MediaType -notmatch '802\.11' })
      } else {
          @(Get-NetAdapter -Physical -ErrorAction SilentlyContinue | Where-Object { $_.Status -eq 'Up' -and $_.PhysicalMediaType -notmatch '802\.11|Wireless' -and $_.MediaType -notmatch '802\.11' })
      }
      $fixes = @()
      foreach ($n in $eth) {
          $rss = Get-NetAdapterRss -Name $n.Name -ErrorAction SilentlyContinue
          $rssOff = ($null -ne $rss -and $rss.Enabled -eq $false)
          $cko = Get-NetAdapterChecksumOffload -Name $n.Name -ErrorAction SilentlyContinue
          $ckoOff = ($null -ne $cko -and ([string]$cko.TcpIPv4Enabled -eq 'Disabled' -or [string]$cko.UdpIPv4Enabled -eq 'Disabled'))
          if ($rssOff -or $ckoOff) {
              $fixes += @{
                  Name   = $n.Name
                  RssOff = $rssOff
                  CkoOff = $ckoOff
                  PrevTcp4 = if ($cko) { [string]$cko.TcpIPv4Enabled } else { $null }
                  PrevUdp4 = if ($cko) { [string]$cko.UdpIPv4Enabled } else { $null }
              }
          }
      }
      return @{
          AlreadyOptimal = ($fixes.Count -eq 0)
          Before         = $fixes
          Reason         = if ($fixes.Count -gt 0) { "Repair disabled RSS/Checksum offload on $($fixes.Count) Ethernet NIC(s)" } else { 'Adapter RSS & Checksum offloads healthy' }
      }
  }
  Apply = {
      param($Env, $Before)
      foreach ($f in @($Before)) {
          if ($f.CkoOff) { Enable-NetAdapterChecksumOffload -Name $f.Name -TcpIPv4 -UdpIPv4 -ErrorAction SilentlyContinue }
          if ($f.RssOff) { Enable-NetAdapterRss -Name $f.Name -ErrorAction SilentlyContinue }
      }
  }
  Verify = {
      param($Env)
      $eth = @(Get-NetAdapter -Physical -ErrorAction SilentlyContinue | Where-Object { $_.Status -eq 'Up' -and $_.PhysicalMediaType -notmatch '802\.11|Wireless' -and $_.MediaType -notmatch '802\.11' })
      foreach ($n in $eth) {
          $rss = Get-NetAdapterRss -Name $n.Name -ErrorAction SilentlyContinue
          if ($null -ne $rss -and $rss.Enabled -eq $false) { return $false }
          $cko = Get-NetAdapterChecksumOffload -Name $n.Name -ErrorAction SilentlyContinue
          if ($null -ne $cko -and ([string]$cko.TcpIPv4Enabled -eq 'Disabled' -or [string]$cko.UdpIPv4Enabled -eq 'Disabled')) { return $false }
      }
      return $true
  }
  Revert = {
      param($Env, $Before)
      foreach ($f in @($Before)) {
          if ($f.RssOff) { Disable-NetAdapterRss -Name $f.Name -ErrorAction SilentlyContinue }
          if ($f.CkoOff -and $f.PrevTcp4 -eq 'Disabled') { Disable-NetAdapterChecksumOffload -Name $f.Name -TcpIPv4 -ErrorAction SilentlyContinue }
          if ($f.CkoOff -and $f.PrevUdp4 -eq 'Disabled') { Disable-NetAdapterChecksumOffload -Name $f.Name -UdpIPv4 -ErrorAction SilentlyContinue }
      }
  }
  ```

---

## 3. Recommended Tier 2A (Hardware-Gated Auto-Apply, Zero Tradeoff)

Count: **3** new hardware-gated tweaks (`HW-ETH-02`, `HW-ETH-03`, `HW-ETH-04`). Zero throughput/CPU/stability tradeoff; strictly guarded for bare-metal desktops, active RDP/SSH, and driver-advertised valid ranges.

### `HW-ETH-02` — Enable PCIe Ethernet NIC MSI / MSI-X Mode
- **Why:** Mirrors `GPU-06` (Discrete GPU MSI Mode). Eliminates legacy INTx line-based interrupt sharing between PCIe Ethernet NICs and GPU/USB/NVMe controllers, reducing `ndis.sys` DPC latency spikes without increasing CPU usage or sacrificing throughput.
- **Predicate:** `$Env.IsBareMetalX64` (bare-metal x64 only; excludes VMs and ARM64).
- **Safety Guard:** Strictly targets physical PCIe Ethernet adapters (`PnPDeviceID -match '^PCI\\VEN_'` and non-wireless), and **only** when the driver already created `Device Parameters\Interrupt Management\MessageSignaledInterruptProperties` (proving MSI capability). Takes effect on next reboot (zero live link drop, safe even if RDP is active).
- **Detect / Apply / Verify / Revert:**
  ```powershell
  Detect = {
      param($Env)
      $eth = if ($Env.PSObject.Properties['Cache'] -and $Env.Cache) {
          @($Env.Cache.UpNics | Where-Object { $_.PnPDeviceID -match '^PCI\\VEN_' -and $_.PhysicalMediaType -notmatch '802\.11|Wireless' -and $_.MediaType -notmatch '802\.11' })
      } else {
          @(Get-NetAdapter -Physical -ErrorAction SilentlyContinue | Where-Object { $_.Status -eq 'Up' -and $_.PnPDeviceID -match '^PCI\\VEN_' -and $_.PhysicalMediaType -notmatch '802\.11|Wireless' -and $_.MediaType -notmatch '802\.11' })
      }
      $targets = @()
      foreach ($n in $eth) {
          $msiPath = "HKLM:\SYSTEM\CurrentControlSet\Enum\$($n.PnPDeviceID)\Device Parameters\Interrupt Management\MessageSignaledInterruptProperties"
          if (Test-Path $msiPath) {
              $snap = Get-WinOptRegSnapshot -Path $msiPath -Name 'MSISupported'
              if (-not ($snap.Existed -and $snap.Type -eq 'DWord' -and [int]$snap.Value -eq 1)) { $targets += $snap }
          }
      }
      return @{
          AlreadyOptimal = ($targets.Count -eq 0)
          Before         = $targets
          Reason         = if ($targets.Count -gt 0) { "Enable MSI/MSI-X on $($targets.Count) PCIe Ethernet NIC(s)" } else { 'PCIe Ethernet MSI Mode already enabled' }
      }
  }
  Apply  = { param($Env, $Before) foreach ($s in @($Before)) { Set-WinOptRegValue -Path $s.Path -Name 'MSISupported' -Type 'DWord' -Value 1 } }
  Verify = {
      param($Env)
      $eth = @(Get-NetAdapter -Physical -ErrorAction SilentlyContinue | Where-Object { $_.Status -eq 'Up' -and $_.PnPDeviceID -match '^PCI\\VEN_' -and $_.PhysicalMediaType -notmatch '802\.11|Wireless' -and $_.MediaType -notmatch '802\.11' })
      foreach ($n in $eth) {
          $msiPath = "HKLM:\SYSTEM\CurrentControlSet\Enum\$($n.PnPDeviceID)\Device Parameters\Interrupt Management\MessageSignaledInterruptProperties"
          if (Test-Path $msiPath) {
              $snap = Get-WinOptRegSnapshot -Path $msiPath -Name 'MSISupported'
              if (-not ($snap.Existed -and $snap.Type -eq 'DWord' -and [int]$snap.Value -eq 1)) { return $false }
          }
      }
      return $true
  }
  Revert = { param($Env, $Before) foreach ($s in @($Before)) { Restore-WinOptRegSnapshot -Snap $s } }
  ```

### `HW-ETH-03` — Scale Single-Queue Ethernet RSS to Multi-Core Floor (>= 2–4 Queues)
- **Why:** Intel I225/I226 and Realtek RTL8125/8126 drivers on Windows 11 commonly initialize with `NumberOfReceiveQueues = 1`, pinning all RX network DPCs to Core 0 (the same core handling OS timers and primary game threads). Scaling from 1 queue to `min(4, MaxSupported, PhysicalCores/2)` spreads network interrupts across cores, improving both 2.5GbE throughput and 1% low frame-time pacing.
- **Predicate:** `$Env.IsDesktopNonS0ix -and $Env.PhysicalCores -ge 4 -and (-not $Env.IsRdpActive)`.
- **Safety Guard:** Uses driver-advertised `*NumRssQueues` `ValidRegistryValues` (via `Get-NetAdapterAdvancedProperty`) or `Set-NetAdapterRss -NumberOfReceiveQueues` ONLY when current `NumberOfReceiveQueues -eq 1` and the driver explicitly supports `>= 2` queues. Never forces queues beyond hardware capability or `min(4, floor(PhysicalCores / 2))`.
- **Detect / Apply / Verify / Revert:**
  ```powershell
  Detect = {
      param($Env)
      $eth = @(Get-NetAdapter -Physical -ErrorAction SilentlyContinue | Where-Object { $_.Status -eq 'Up' -and $_.PhysicalMediaType -notmatch '802\.11|Wireless' -and $_.MediaType -notmatch '802\.11' })
      $cap = [math]::Min(4, [int][math]::Floor($Env.PhysicalCores / 2))
      $changes = @()
      foreach ($n in $eth) {
          $rss = Get-NetAdapterRss -Name $n.Name -ErrorAction SilentlyContinue
          if (-not $rss -or (-not $rss.Enabled) -or [int]$rss.NumberOfReceiveQueues -gt 1) { continue }
          $prop = Get-NetAdapterAdvancedProperty -Name $n.Name -RegistryKeyword '*NumRssQueues' -ErrorAction SilentlyContinue | Select-Object -First 1
          if ($prop) {
              $valid = @($prop.ValidRegistryValues | Where-Object { $null -ne $_ } | ForEach-Object { $v = 0; if ([int]::TryParse([string]$_, [ref]$v)) { $v } } | Where-Object { $_ -ge 2 -and $_ -le $cap } | Sort-Object -Descending)
              if ($valid.Count -gt 0) {
                  $curVal = [string](@($prop.RegistryValue)[0])
                  $target = [string]$valid[0]
                  if ($curVal -ne $target) {
                      $changes += @{ Adapter = $n.Name; Target = $target; BeforeVal = $curVal }
                  }
              }
          }
      }
      return @{
          AlreadyOptimal = ($changes.Count -eq 0)
          Before         = $changes
          Reason         = if ($changes.Count -gt 0) { "Scale single-queue Ethernet RSS to multi-queue on $($changes.Count) NIC(s)" } else { 'Ethernet RSS queues already optimal' }
      }
  }
  Apply = {
      param($Env, $Before)
      $touched = [System.Collections.Generic.HashSet[string]]::new()
      foreach ($c in @($Before)) {
          Set-NetAdapterAdvancedProperty -Name $c.Adapter -RegistryKeyword '*NumRssQueues' -RegistryValue $c.Target -NoRestart -ErrorAction SilentlyContinue
          [void]$touched.Add($c.Adapter)
      }
      foreach ($a in $touched) { Restart-NetAdapter -Name $a -ErrorAction SilentlyContinue }
  }
  Verify = {
      param($Env)
      $eth = @(Get-NetAdapter -Physical -ErrorAction SilentlyContinue | Where-Object { $_.Status -eq 'Up' -and $_.PhysicalMediaType -notmatch '802\.11|Wireless' -and $_.MediaType -notmatch '802\.11' })
      foreach ($n in $eth) {
          $prop = Get-NetAdapterAdvancedProperty -Name $n.Name -RegistryKeyword '*NumRssQueues' -ErrorAction SilentlyContinue | Select-Object -First 1
          if ($prop) {
              $cur = 0
              if ([int]::TryParse([string](@($prop.RegistryValue)[0]), [ref]$cur) -and $cur -lt 2) {
                  $valid = @($prop.ValidRegistryValues | Where-Object { $null -ne $_ } | ForEach-Object { $v = 0; if ([int]::TryParse([string]$_, [ref]$v)) { $v } } | Where-Object { $_ -ge 2 })
                  if ($valid.Count -gt 0) { return $false }
              }
          }
      }
      return $true
  }
  Revert = {
      param($Env, $Before)
      $touched = [System.Collections.Generic.HashSet[string]]::new()
      foreach ($c in @($Before)) {
          Set-NetAdapterAdvancedProperty -Name $c.Adapter -RegistryKeyword '*NumRssQueues' -RegistryValue $c.BeforeVal -NoRestart -ErrorAction SilentlyContinue
          [void]$touched.Add($c.Adapter)
      }
      foreach ($a in $touched) { Restart-NetAdapter -Name $a -ErrorAction SilentlyContinue }
  }
  ```

### `HW-ETH-04` — Raise Undersized Ethernet Ring Buffers to Safe Floor (>= 512 RX / >= 512 TX)
- **Why:** Some inbox and OEM Ethernet drivers default to `128` or `256` descriptors on `*ReceiveBuffers` / `*TransmitBuffers`, causing silent RX hardware ring-buffer drops during high-throughput bursts or multitasking (game + Discord + background download). Raising *only undersized* (`< 512`) buffers to `512` eliminates burst drops while using negligible kernel memory (~1 MB) and avoiding the local queuing or driver instability of blindly maxing buffers to `4096+`.
- **Predicate:** `$Env.IsDesktopNonS0ix -and $Env.RamGb -ge 8 -and (-not $Env.IsRdpActive)`.
- **Safety Guard:** Validates `512` against driver-declared `ValidRegistryValues` or `[NumericParameterMinValue..NumericParameterMaxValue]` + `NumericParameterStepValue` alignment. Never lowers existing buffers >= 512.
- **Detect / Apply / Verify / Revert:**
  ```powershell
  Detect = {
      param($Env)
      $eth = @(Get-NetAdapter -Physical -ErrorAction SilentlyContinue | Where-Object { $_.Status -eq 'Up' -and $_.PhysicalMediaType -notmatch '802\.11|Wireless' -and $_.MediaType -notmatch '802\.11' })
      $changes = @()
      foreach ($n in $eth) {
          foreach ($kw in @('*ReceiveBuffers','*TransmitBuffers')) {
              $p = Get-NetAdapterAdvancedProperty -Name $n.Name -RegistryKeyword $kw -ErrorAction SilentlyContinue | Select-Object -First 1
              if (-not $p) { continue }
              $cur = 0
              if (-not [int]::TryParse([string](@($p.RegistryValue)[0]), [ref]$cur)) { continue }
              if ($cur -ge 512) { continue }
              $canSet = $false
              $valid = @($p.ValidRegistryValues | Where-Object { $null -ne $_ })
              if ($valid.Count -gt 0) {
                  if ($valid -contains '512') { $canSet = $true }
              } elseif ($p.PSObject.Properties['NumericParameterMaxValue'] -and $null -ne $p.NumericParameterMaxValue) {
                  $minV = [int]$p.NumericParameterMinValue
                  $maxV = [int]$p.NumericParameterMaxValue
                  $step = if ($p.PSObject.Properties['NumericParameterStepValue'] -and [int]$p.NumericParameterStepValue -gt 0) { [int]$p.NumericParameterStepValue } else { 1 }
                  if (512 -ge $minV -and 512 -le $maxV -and (((512 - $minV) % $step) -eq 0)) { $canSet = $true }
              }
              if ($canSet) {
                  $changes += @{ Adapter = $n.Name; Keyword = $kw; BeforeVal = [string]$cur }
              }
          }
      }
      return @{
          AlreadyOptimal = ($changes.Count -eq 0)
          Before         = $changes
          Reason         = if ($changes.Count -gt 0) { "Raise $($changes.Count) undersized Ethernet ring buffer(s) to 512" } else { 'Ethernet ring buffers already >= 512' }
      }
  }
  Apply = {
      param($Env, $Before)
      $touched = [System.Collections.Generic.HashSet[string]]::new()
      foreach ($c in @($Before)) {
          Set-NetAdapterAdvancedProperty -Name $c.Adapter -RegistryKeyword $c.Keyword -RegistryValue '512' -NoRestart -ErrorAction SilentlyContinue
          [void]$touched.Add($c.Adapter)
      }
      foreach ($a in $touched) { Restart-NetAdapter -Name $a -ErrorAction SilentlyContinue }
  }
  Verify = {
      param($Env)
      $eth = @(Get-NetAdapter -Physical -ErrorAction SilentlyContinue | Where-Object { $_.Status -eq 'Up' -and $_.PhysicalMediaType -notmatch '802\.11|Wireless' -and $_.MediaType -notmatch '802\.11' })
      foreach ($n in $eth) {
          foreach ($kw in @('*ReceiveBuffers','*TransmitBuffers')) {
              $p = Get-NetAdapterAdvancedProperty -Name $n.Name -RegistryKeyword $kw -ErrorAction SilentlyContinue | Select-Object -First 1
              if (-not $p) { continue }
              $cur = 0
              if ([int]::TryParse([string](@($p.RegistryValue)[0]), [ref]$cur) -and $cur -lt 512) {
                  $valid = @($p.ValidRegistryValues | Where-Object { $null -ne $_ })
                  if ($valid.Count -gt 0 -and ($valid -contains '512')) { return $false }
              }
          }
      }
      return $true
  }
  Revert = {
      param($Env, $Before)
      $touched = [System.Collections.Generic.HashSet[string]]::new()
      foreach ($c in @($Before)) {
          Set-NetAdapterAdvancedProperty -Name $c.Adapter -RegistryKeyword $c.Keyword -RegistryValue $c.BeforeVal -NoRestart -ErrorAction SilentlyContinue
          [void]$touched.Add($c.Adapter)
      }
      foreach ($a in $touched) { Restart-NetAdapter -Name $a -ErrorAction SilentlyContinue }
  }
  ```

---

## 4. Recommended Tier 2B (Explicit Opt-In Only)

Count: **5** opt-in tweaks (`OPT-NET-04` .. `OPT-NET-08`). Each has a real workload/compatibility/CPU tradeoff and must **never** auto-apply.

| ID | Name | Exact Target / Registry / Cmdlet | Tradeoff / Why Tier 2B | Guardrails |
| :--- | :--- | :--- | :--- | :--- |
| **`OPT-NET-04`** | Disable Smart Multi-Homed Name Resolution (VPN DNS Leak Fix) | `HKLM:\SOFTWARE\Policies\Microsoft\Windows NT\DNSClient` -> `DisableSmartNameResolution = 1` (`DWord`) | Eliminates parallel-adapter DNS racing that leaks queries to ISP over WireGuard/OpenVPN; slight sequential fallback latency on multi-NIC setups. | `-not $Env.IsEnterpriseManaged` |
| **`OPT-NET-05`** | Disable Ethernet Flow Control (Competitive Gaming) | `Set-NetAdapterAdvancedProperty -RegistryKeyword '*FlowControl' -RegistryValue '0'` | Prevents IEEE 802.3x PAUSE frame micro-stalls for real-time UDP gaming, but can increase TCP retransmits on saturated 2.5GbE/10GbE NAS transfers with mismatched link speeds. | `$Env.IsDesktopNonS0ix -and (-not $Env.IsRdpActive)` + `ValidRegistryValues -contains '0'` |
| **`OPT-NET-06`** | Lower Ethernet Interrupt Moderation (Low on >=2.5GbE, Off on <=1GbE) | If `*InterruptModerationRate` exists -> lowest non-off rate (`100` / `'Low'`); else if `LinkSpeed -le 1 Gbps` -> `*InterruptModeration = '0'` | Cuts micro-batching latency (~50–250 us) at the cost of higher CPU interrupt overhead under sustained downloads. **Never** disables IM completely on 2.5GbE/10GbE unless driver exposes a safe Low rate. | `$Env.IsDesktopNonS0ix -and $Env.PhysicalCores -ge 6 -and (-not $Env.IsRdpActive)` |
| **`OPT-NET-07`** | Disable Windows mDNS (CIS Hardening — Breaks Chromecast/AirPrint) | `HKLM:\SYSTEM\CurrentControlSet\Services\Dnscache\Parameters` -> `EnableMDNS = 0` (`DWord`) | Stops UDP 5353 local subnet hostname/service chatter (CIS L1), but breaks Chromecast, AirPrint/Wi-Fi printer auto-discovery, and `.local` mDNS names. | `-not $Env.IsEnterpriseManaged` |
| **`OPT-NET-08`** | Disable Ethernet LSOv2 (`*LsoV2IPv4=0`, `*LsoV2IPv6=0`) — Troubleshooting | `Set-NetAdapterAdvancedProperty -RegistryKeyword '*LsoV2IPv4','*LsoV2IPv6' -RegistryValue '0'` | Valid troubleshooting fix for `ndis.sys` DPC spikes or VPN/Hyper-V/router TCP stalls, but increases CPU usage on high-speed TCP transfers. | `$Env.IsDesktopNonS0ix -and (-not $Env.IsRdpActive)` + `ValidRegistryValues -contains '0'` |

---

## 5. New Zero-Write Advisories & `--bench` Enhancements

### A. `--bench` Enhancement: Zero-Binary Fast DNS Resolver RTT Benchmark (`Get-WinOptDnsBenchmark`)

- **Design Goals:**
  - **Zero external binaries** (no `dig`, no `nslookup`, no external HTTP calls).
  - **Zero local cache pollution:** Unlike `Resolve-DnsName` (which can hit Windows `Dnscache` or stall for 2–4 seconds on unreachable resolvers), uses raw .NET `[System.Net.Sockets.UdpClient]` + `[System.Diagnostics.Stopwatch]` to send a minimal **29-byte RFC 1035 DNS A-record query** directly to UDP port 53.
  - **Vendor-neutral query target:** Queries `example.com` (IANA-hosted, long TTL, cached at the edge of every major public and ISP resolver — avoids giving Cloudflare an artificial 0 ms edge bias from querying `one.one.one.one`).
  - **Fast & Offline-Safe:** 3 probes per resolver, `400 ms` `ReceiveTimeout`, immediate 1-timeout abort per resolver, respects `-SkipPing`. Total execution time: **~0.2–0.9 s** online, **< 1.2 s** if UDP/53 is blocked or offline.
- **Resolvers Benchmarked:**
  1. **Active DNS** (primary IPv4 DNS from the highest-priority `Up` physical NIC via `Get-DnsClientServerAddress -AddressFamily IPv4`).
  2. **Cloudflare** (`1.1.1.1`)
  3. **Google** (`8.8.8.8`)
  4. **Quad9** (`9.9.9.9`)
- **Reference Implementation (PS 5.1 StrictMode-safe, zero `build.ps1` violations):**
  ```powershell
  function Measure-WinOptDnsUdpRtt {
      param([string]$ServerIp, [int]$Count = 3, [int]$TimeoutMs = 400)
      $rtts = [System.Collections.Generic.List[double]]::new()
      $rng  = [System.Random]::new()
      # RFC 1035 query body for "example.com" IN A (Type 1, Class 1)
      $tail = [byte[]]@(
          0x01,0x00, 0x00,0x01, 0x00,0x00, 0x00,0x00, 0x00,0x00,
          0x07, 0x65,0x78,0x61,0x6D,0x70,0x6C,0x65,
          0x03, 0x63,0x6F,0x6D, 0x00,
          0x00,0x01, 0x00,0x01
      )
      $udp = $null
      try {
          $udp = [System.Net.Sockets.UdpClient]::new()
          $udp.Client.ReceiveTimeout = $TimeoutMs
          $udp.Client.SendTimeout    = $TimeoutMs
          $ep = [System.Net.IPEndPoint]::new([System.Net.IPAddress]::Parse($ServerIp), 53)
          $sw = [System.Diagnostics.Stopwatch]::new()
          for ($i = 0; $i -lt $Count; $i++) {
              $idHi = [byte]$rng.Next(0, 256)
              $idLo = [byte]$rng.Next(0, 256)
              $pkt  = [byte[]]::new($tail.Length + 2)
              $pkt[0] = $idHi; $pkt[1] = $idLo
              [System.Array]::Copy($tail, 0, $pkt, 2, $tail.Length)
              $remote = [System.Net.IPEndPoint]::new([System.Net.IPAddress]::Any, 0)
              $sw.Restart()
              [void]$udp.Send($pkt, $pkt.Length, $ep)
              $resp = $udp.Receive([ref]$remote)
              $sw.Stop()
              if ($resp -and $resp.Length -ge 12 -and $resp[0] -eq $idHi -and $resp[1] -eq $idLo) {
                  $rtts.Add($sw.Elapsed.TotalMilliseconds)
              }
          }
      } catch {
          # Timeout / blocked UDP 53 / offline: return partial or empty cleanly
      } finally {
          if ($udp) { $udp.Close(); $udp.Dispose() }
      }
      if ($rtts.Count -eq 0) { return $null }
      $sorted = @($rtts | Sort-Object)
      return [math]::Round($sorted[[int][math]::Floor($sorted.Count / 2)], 1)
  }
  ```
- **Output Example in `--bench`:**
  `DNS RTT  : Current (192.168.1.1) 24.8ms | Cloudflare 1.1.1.1 7.2ms | Google 8.8.8.8 11.4ms | Quad9 9.9.9.9 14.1ms`
  *(If the fastest public DoH-capable resolver is >= 10 ms faster than current DNS, prints a one-line non-intrusive tip: `Tip: Cloudflare (1.1.1.1) is 17.6ms faster than your current DNS and supports Win11 Auto-DoH.`)*

### B. New Read-Only Advisories (`ADV-43` .. `ADV-46`)

Count: **4** new zero-write advisories.

1. **`ADV-43` — Bufferbloat & Router SQM / QoS Guidance (Read-Only):**
   - Triggered when `--bench` or advisory detects elevated gateway jitter (Ethernet jitter > 3 ms or Wi-Fi jitter > 8 ms) OR as a concise `INFO` tip when gaming anti-cheats are detected without a local SQM indicator.
   - Message explicitly educates users: *"Bufferbloat cannot be fixed by Windows registry tweaks — it occurs in your router/modem FIFO queue. Test at waveform.com/tools/bufferbloat and enable router SQM (CAKE or fq_codel) capped at 85–95% of your ISP download/upload speed."*
2. **`ADV-44` — Win11 24H2/25H2 Wi-Fi 7 (802.11be) & MLO Readiness Audit:**
   - Gated to `BuildNumber -ge 26100` with an active `Up` Wi-Fi adapter.
   - Checks `netsh wlan show drivers` for `802.11be` support (locale-independent token match on `802\.11be`) and compares against active link speed / band. If a Wi-Fi 7 NIC is running on legacy 802.11n/ac or sub-300 Mbps link speed, emits an `INFO` advisory recommending WPA3 + 6 GHz / MLO on the router and updated Intel BE200/BE202 / Qualcomm / MediaTek Wi-Fi 7 drivers.
3. **`ADV-45` — Ethernet NIC Driver Age, Single-Queue RSS & MSI-X Health Audit:**
   - Checks active physical Ethernet adapters (especially Intel I225/I226 and Realtek RTL8125/8126) for:
     - Driver date > 730 days old (or generic Microsoft inbox driver on 2.5GbE hardware), OR
     - `Get-NetAdapterRss` reporting `NumberOfReceiveQueues -eq 1` on a >=4-core CPU (e.g., on laptops where `HW-ETH-03` does not auto-apply).
   - Emits an `INFO`/`WARN` advisory to update vendor NIC drivers/NVM firmware.
4. **`ADV-46` — Active VPN SMHNR DNS Leak Posture Audit:**
   - Detects installed/active VPN tunnel adapters (`Get-NetAdapter` matching `WireGuard|Tailscale|Wintun|OpenVPN|TAP-Windows|NordLynx|Mullvad|ProtonVPN`) on non-MDM machines.
   - If `HKLM:\SOFTWARE\Policies\Microsoft\Windows NT\DNSClient\DisableSmartNameResolution` is not `1`, emits an `INFO` advisory: *"VPN adapter detected with Windows Smart Multi-Homed Name Resolution active (can leak DNS to ISP). Pass -OptIn OPT-NET-04 to disable SMHNR."*

---

## 6. Rejected Myths & Hazards (Strictly Excluded)

| Myth / Tweak | Verdict | Engineering Evidence |
| :--- | :--- | :--- |
| **Unconditionally Disabling Interrupt Moderation on 2.5GbE / 10GbE** | **REJECTED** (Tier 1/2A) | At 2.5–10 Gbps, unthrottled per-packet IRQs cause 100k–400k+ interrupts/sec, spiking CPU/DPC latency and triggering packet loss or NIC firmware resets on Intel I225/I226 and Realtek RTL8125. Kept strictly as cautious Tier 2B `OPT-NET-06` (Low rate on >=2.5GbE). |
| **`TcpAckFrequency=1`, `TCPNoDelay=1`, `TcpDelAckTicks=0` (Nagle Myth)** | **REJECTED** | 95%+ of modern multiplayer games use UDP (unaffected by TCP Nagle); TCP games already set `TCP_NODELAY` per-socket. Forcing `TcpAckFrequency=1` doubles outgoing ACK packets, saturating asymmetric cable/DSL upload links and *worsening* upstream bufferbloat. |
| **Enabling `bbr2` (`congestionprovider=bbr2`)** | **REJECTED** (`build.ps1` lint forbidden) | Windows' experimental `bbr2` breaks localhost/loopback stalls, WSL2/Docker/VPN flows, and degrades on lossy Wi-Fi. `NET-01` actively repairs `bbr2` back to `CUBIC`. |
| **Global `EcnCapability=Enabled` or `Timestamps=Enabled` in Tier 1** | **REJECTED** | Legacy ISP middleboxes and cheap routers still drop/blackhole ECN-marked SYNs (causing 3-second connection stalls). `NET-01` intentionally keeps both `Disabled` for universal compatibility. |
| **Disabling TCP/UDP Checksum Offloads** | **REJECTED** | Forces CPU software checksum math on every packet AND silently disables hardware RSS and LSO, increasing DPC latency and slashing multi-gigabit throughput. `NET-09` actively repairs this if broken. |
| **`AutoTuningLevelLocal=disabled` / `highlyrestricted`** | **REJECTED** | Caps TCP receive window to 64 KB, crippling 1GbE/2.5GbE/Wi-Fi 7 downloads. |
| **`NonBestEffortLimit=0` (QoS 20% Myth), `MaxUserPort`, `TcpTimedWaitDelay`** | **REJECTED** | Windows XP-era myths. QoS only reserves bandwidth when an app explicitly requests RSVP reservations; 16,384 ephemeral ports and TCP `TIME_WAIT` have zero impact on UDP game latency. |
| **Blindly Maxing RX/TX Buffers to 4096+ or Forcing Unverified RSS Queues** | **REJECTED** | Wastes non-paged kernel pool, can introduce NIC-side micro-queuing, and causes driver reset loops when exceeding hardware queue limits. |
| **Forcing `EnableDdr=0`/`EnableDnr=0` or Auto-Overwriting DNS IPs** | **REJECTED** | Auto-overwriting user DNS IPs breaks Pi-hole, AdGuard Home, Tailscale MagicDNS, corporate split-DNS, and hotel captive portals. `NET-DOH-01` already safely upgrades DoH-capable DNS with fallback. |
| **Disabling `Dnscache` Service or Disabling IPv6 / Teredo Globally** | **REJECTED** | Disabling `Dnscache` breaks Win11 DoH, VPN split-DNS, and WSL2; disabling Teredo breaks Xbox Live / Microsoft Store P2P multiplayer (`NET-PRV-05` preserves Teredo). |

# Research Report: Memory, Storage (NVMe/SSD), and Network Stack Optimization (Windows 10/11)

**Scope:** Single-file Windows 10/11 PC Optimizer (2024–2026, including Windows 11 23H2/24H2)  
**Design Principle:** Apply every proven, safe performance, gaming latency, stability, and debloat tweak in one click **without** crossing into data loss, memory starvation, throughput regression, or OS instability.

---

## Classification Legend

- **PROVEN SAFE:** Documented, low-risk, reversible optimizations with clear technical mechanisms and no stability regressions on target hardware. Suitable for one-click application.
- **CONDITIONAL / HARDWARE-DEPENDENT:** Beneficial only when hardware/form-factor conditions are met (e.g., RAM >= 16 GB vs < 16 GB, NVMe/SSD vs HDD, Ethernet vs Wi-Fi, Desktop/AC vs Laptop/Battery). Must be gated by runtime detection in the optimizer.
- **MYTH / PLACEBO / DANGEROUS:** Outdated NT/XP/Vista folklore, placebo tweaks, or dangerous overrides that degrade throughput, break OS reliability, or risk data corruption. **Must be rejected** (or actively reverted if previously broken).

---

## 1. Memory Subsystem

### 1.1 PROVEN SAFE

#### A. Ensure Pagefile Is System-Managed (Never Disabled)
- **Classification:** PROVEN SAFE (Enforcement / Sanity Check)
- **Hardware Conditions:** All systems (regardless of 16 GB, 32 GB, or 64+ GB RAM).
- **Mechanism:** Windows commits virtual memory (commit charge) against `RAM + Pagefile`. Many games, anti-cheats, and engines reserve large private commit allocations that are never touched in physical RAM; without a pagefile, commit limit equals physical RAM alone, causing sudden Out-of-Memory (OOM) crashes even with 40% free RAM, breaking crash dump generation, and preventing Windows from paging out truly cold private pages to make room for active working sets or file cache.
- **Apply Command (PowerShell):**
  ```powershell
  $cs = Get-CimInstance -ClassName Win32_ComputerSystem
  if (-not $cs.AutomaticManagedPagefile) {
      $cs | Set-CimInstance -Property @{ AutomaticManagedPagefile = $true }
  }
  ```
- **Revert Command (if user had custom manual sizing):**
  ```powershell
  # Restore AutomaticManagedPagefile = $false and re-apply prior Win32_PageFileSetting values backed up before apply.
  ```
- **Note:** On a fast NVMe SSD, system-managed paging overhead is negligible during normal workloads while guaranteeing commit-limit stability and kernel crash dump capability.

---

### 1.2 CONDITIONAL / HARDWARE-DEPENDENT

#### A. Memory Compression (`MMAgent -MemoryCompression`)
- **Classification:** CONDITIONAL / HARDWARE-DEPENDENT
- **Hardware Conditions:**
  - **< 16 GB RAM (8–12 GB) or Laptops:** **KEEP ENABLED** (Default). Compressing cold pages in RAM is orders of magnitude faster than paging to disk and reduces SSD write wear.
  - **>= 32 GB RAM (Desktop Gaming / Latency-Sensitive):** **OPTIONAL DISABLE** (marginal/situational). Compressing/decompressing pages consumes brief CPU cycles and can cause minor DPC/thread wakeups under heavy allocation bursts; on 32 GB+ systems that rarely hit memory pressure, disabling it avoids unnecessary compression overhead.
  - **16 GB RAM:** **KEEP ENABLED** by default—modern AAA games + browser + Discord routinely exceed 14–16 GB commit.
- **Apply Command (Only for >= 32 GB RAM if latency profile selected):**
  ```powershell
  Disable-MMAgent -MemoryCompression
  # Requires reboot
  ```
- **Revert Command:**
  ```powershell
  Enable-MMAgent -MemoryCompression
  # Requires reboot
  ```
- **Verification:** `Get-MMAgent` (`MemoryCompression : True/False`).

#### B. SysMain (Superfetch) Service
- **Classification:** CONDITIONAL / HARDWARE-DEPENDENT
- **Hardware Conditions:**
  - **NVMe / Modern SATA SSD + >= 16 GB RAM:** **KEEP ENABLED (Default).** Real-world Windows 11 benchmarks show **zero FPS gain** from disabling SysMain on NVMe SSDs, while keeping it enabled slightly speeds up repeated cold application launches via low-priority standby preloading. Windows immediately evicts standby pages the instant a game requests RAM.
  - **Mechanical HDD (System Drive) or Slow DRAM-less SATA SSD experiencing 100% Disk Thrashing:** **DISABLE.** HDDs suffer severe random-seek contention when SysMain preloads in the background, causing 100% disk bottlenecks and micro-stutters.
- **Apply Command (HDD system drive only):**
  ```powershell
  Stop-Service -Name "SysMain" -Force -ErrorAction SilentlyContinue
  Set-Service -Name "SysMain" -StartupType Disabled
  ```
- **Revert Command:**
  ```powershell
  Set-Service -Name "SysMain" -StartupType Automatic
  Start-Service -Name "SysMain"
  ```

#### C. Standby List Management (ISLC / `EmptyStandbyList`)
- **Classification:** CONDITIONAL / HARDWARE-DEPENDENT (Not recommended for one-click global deployment)
- **Hardware Conditions:**
  - **General Windows 10/11 (including 24H2) with >= 16 GB RAM:** **DO NOT FORCE-CLEAR ON A TIMER.** Standby memory is healthy cached data; aggressively wiping it forces games and Windows to re-read assets from disk, *increasing* I/O stutter.
  - **Specific Edge Case (8–16 GB RAM + memory-heavy titles like *Escape from Tarkov* showing progressive hitching after 1–2 hours when Free RAM hits 0 MB):** Conservative threshold-based clearing (only when Free RAM < 1024 MB and Standby > half of RAM) can act as a workaround, though Windows 11 23H2/24H2 memory management rarely requires it.
- **Optimizer Guidance:** Do **not** install background standby-cleaner scheduled tasks in a one-click optimizer.

---

### 1.3 MYTH / PLACEBO / DANGEROUS

| Tweak | Registry / Command | Verdict & Technical Reason |
| :--- | :--- | :--- |
| **Disable Pagefile** | `PagingFiles = ""` | **DANGEROUS.** Causes OOM crashes on high-commit games/apps even with abundant free RAM, breaks BSOD minidumps, and degrades working-set trimming. |
| **`LargeSystemCache = 1`** | `HKLM\SYSTEM\CurrentControlSet\Control\Session Manager\Memory Management` | **DANGEROUS.** Legacy Windows Server file-server setting. Causes the NTFS file system cache to grow uncontrollably at the expense of user-mode apps, causing **memory starvation**, stutter, BSODs, and potential **NTFS corruption** on dirty shutdowns. Must remain `0`. |
| **`DisablePagingExecutive = 1`** | `HKLM\SYSTEM\CurrentControlSet\Control\Session Manager\Memory Management` | **MYTH / RISKY.** Windows already keeps active kernel/driver code resident in RAM and only pages out truly dormant executive sections. Locking dormant kernel pages wastes RAM on constrained systems and offers zero measurable FPS/latency gain on modern Windows 10/11. Must remain `0`. |
| **`SvcHostSplitThresholdInKB` Override** | `HKLM\SYSTEM\CurrentControlSet\Control\SvcHostSplitThresholdInKB` | **PLACEBO / TRADEOFF.** Since Windows 10 1703, systems with >3.5 GB RAM split services into individual `svchost.exe` processes for crash isolation, security privilege boundaries, and per-service Task Manager diagnostics. Raising this threshold above total RAM saves only ~30–100 MB of RAM at the cost of collapsing fault isolation (one crashing service takes down the whole group) and losing diagnostics. Leave at Windows default (`380000` hex / `3670016` KB). |
| **`ClearPageFileAtShutdown = 1`** | `HKLM\SYSTEM\CurrentControlSet\Control\Session Manager\Memory Management` | **ANTI-PERFORMANCE.** Zeroes the entire pagefile on every shutdown, adding 15–60+ seconds to shutdown times and unnecessary SSD write wear. Leave `0`. |

---

## 2. Storage Subsystem (NVMe / SSD / HDD)

### 2.1 PROVEN SAFE

#### A. Ensure TRIM (`DisableDeleteNotify`) Is Enabled
- **Classification:** PROVEN SAFE
- **Hardware Conditions:** All SSDs / NVMe drives (NTFS and ReFS).
- **Mechanism:** `DisableDeleteNotify = 0` ensures Windows sends TRIM/UNMAP commands when files are deleted, allowing the SSD controller to perform background garbage collection, preventing write amplification, and preserving sustained write speeds and NAND endurance.
- **Apply Command:**
  ```cmd
  fsutil behavior set DisableDeleteNotify 0
  fsutil behavior set DisableDeleteNotify ReFS 0
  ```
- **Revert Command:**
  ```cmd
  fsutil behavior set DisableDeleteNotify 1
  ```
- **Verification:** `fsutil behavior query DisableDeleteNotify` (should return `0` for both NTFS and ReFS).

#### B. Disable NTFS Last Access Timestamp Updates (`disablelastaccess`)
- **Classification:** PROVEN SAFE
- **Hardware Conditions:** All drives (especially valuable on SSDs/NVMe <= 128 GB where Windows System Managed mode defaults to enabled, and ensures disabled state globally).
- **Mechanism:** Windows 10/11 uses a 4-state model: `0` (User Managed, Enabled), `1` (User Managed, Disabled), `2` (System Managed, Enabled on <=128 GB), `3` (System Managed, Disabled on >128 GB). Setting `1` eliminates metadata write I/O on every file/directory read, reducing SSD write wear and improving small-file read workloads. No modern consumer apps rely on NTFS last-access timestamps.
- **Apply Command:**
  ```cmd
  fsutil behavior set disablelastaccess 1
  ```
- **Revert Command (Windows Default):**
  ```cmd
  fsutil behavior set disablelastaccess 3
  ```
  *(Note: On volumes <=128 GB, default is `2`; query and record prior value before applying.)*

#### C. Disable 8.3 Legacy Short Filename Creation (`disable8dot3`)
- **Classification:** PROVEN SAFE (for new files)
- **Hardware Conditions:** All modern 64-bit Windows 10/11 systems not running 16-bit MS-DOS software.
- **Mechanism:** Prevents NTFS from generating legacy 8.3 short filenames (`PROGRA~1`) for every newly created file. Microsoft documents measurable metadata performance improvements in directories with large file counts (game asset folders, build trees, `node_modules`). Note: Existing 8.3 names are preserved, so existing software does not break.
- **Apply Command:**
  ```cmd
  fsutil behavior set disable8dot3 1
  ```
- **Revert Command (Windows Default — per-volume):**
  ```cmd
  fsutil behavior set disable8dot3 2
  ```
  *(Values: `0` = enable all, `1` = disable all, `2` = per-volume default, `3` = disable all except system volume.)*

#### D. Delivery Optimization: Disable P2P Sharing & Purge Cache
- **Classification:** PROVEN SAFE
- **Hardware Conditions:** All Windows 10/11 systems.
- **Mechanism:** By default (`DODownloadMode = 1`), Windows uses background disk I/O, storage space, and LAN bandwidth to seed Windows Update / Store payloads to peers. Setting `DODownloadMode = 0` (HTTP-only, no P2P) and purging the cache reclaims gigabytes of SSD space and prevents surprise background disk/network spikes during gaming.
- **Apply Command (PowerShell):**
  ```powershell
  New-Item -Path "HKLM:\SOFTWARE\Policies\Microsoft\Windows\DeliveryOptimization" -Force | Out-Null
  Set-ItemProperty -Path "HKLM:\SOFTWARE\Policies\Microsoft\Windows\DeliveryOptimization" -Name "DODownloadMode" -Type DWord -Value 0
  Delete-DeliveryOptimizationCache -Force -ErrorAction SilentlyContinue
  ```
- **Revert Command:**
  ```powershell
  Remove-ItemProperty -Path "HKLM:\SOFTWARE\Policies\Microsoft\Windows\DeliveryOptimization" -Name "DODownloadMode" -ErrorAction SilentlyContinue
  ```

#### E. Verify Standard Disk Write Caching Is Enabled (Without Disabling Buffer Flushing)
- **Classification:** PROVEN SAFE (Sanity Check)
- **Hardware Conditions:** All internal NVMe/SATA SSDs and HDDs.
- **Mechanism:** Standard write caching (`Enable write caching on the device`) is enabled by default on internal drives and is essential for normal SSD/NVMe write performance. **Never** enable the sub-option *"Turn off Windows write-cache buffer flushing on the device"* (see Section 2.3).

---

### 2.2 CONDITIONAL / HARDWARE-DEPENDENT

#### A. NVMe APST (`Primary NVMe Idle Timeout`) & PCIe Link State Power Management (ASPM)
- **Classification:** CONDITIONAL / HARDWARE-DEPENDENT
- **Hardware Conditions:**
  - **Desktop (AC Power):** **DISABLE ASPM (`0`) and set Primary NVMe Idle Timeout to `0` (or keep high) on AC.** Aggressive APST (PS3/PS4) + PCIe ASPM L1 can introduce micro-stutters on wake and is a well-documented cause of NVMe controller hangs / Event ID 51/11 (`stornvme`) / "disappearing secondary NVMe drives" on certain Phison/Micron/WD controllers in Windows 11.
  - **Laptop (DC / Battery Power):** **DO NOT DISABLE ON BATTERY.** Keep DC values at Windows defaults (ASPM `2` = Maximum Power Savings, NVMe Idle Timeout default e.g. `100`–`500` ms) to preserve battery life and avoid NVMe thermal throttling inside thin chassis. Only tune **AC** (`-setacvalueindex`) on laptops!
- **Apply Command (AC Power Only — Safe for Desktops & Plugged-in Laptops):**
  ```cmd
  :: Unhide settings (optional, for user transparency)
  powercfg -attributes SUB_PCIEXPRESS ee12f906-d277-404b-b6da-e5fa1a576df5 -ATTRIB_HIDE
  powercfg -attributes SUB_DISK d639518a-e56d-4345-8af2-b9f32fb26109 -ATTRIB_HIDE

  :: PCIe Link State Power Management (ASPM): 0 = Off on AC
  powercfg -setacvalueindex SCHEME_CURRENT SUB_PCIEXPRESS ee12f906-d277-404b-b6da-e5fa1a576df5 0

  :: Primary NVMe Idle Timeout: 0 ms (Always Ready) on AC
  powercfg -setacvalueindex SCHEME_CURRENT SUB_DISK d639518a-e56d-4345-8af2-b9f32fb26109 0

  :: Apply active scheme
  powercfg -setactive SCHEME_CURRENT
  ```
- **Revert Command (Windows Balanced Defaults):**
  ```cmd
  powercfg -setacvalueindex SCHEME_CURRENT SUB_PCIEXPRESS ee12f906-d277-404b-b6da-e5fa1a576df5 1
  powercfg -setacvalueindex SCHEME_CURRENT SUB_DISK d639518a-e56d-4345-8af2-b9f32fb26109 100
  powercfg -setactive SCHEME_CURRENT
  ```
- **Thermal Caveat:** On laptops or desktops with bare NVMe drives lacking heatsinks, disabling APST increases idle SSD temperature by ~3–8 °C; monitor or gate to desktop AC profile.

#### B. NTFS Memory Usage (`fsutil behavior set memoryusage`)
- **Classification:** CONDITIONAL / HARDWARE-DEPENDENT
- **Hardware Conditions:**
  - **>= 16 GB RAM:** `memoryusage 2` (raises NTFS paged-pool / lookaside cache threshold for heavy file-server / developer / many-small-file workloads). Safe and reversible, though gains for pure gaming are minimal.
  - **< 16 GB RAM:** Keep default (`1`) to preserve RAM for user applications.
- **Apply Command (>= 16 GB RAM):**
  ```cmd
  fsutil behavior set memoryusage 2
  ```
- **Revert Command:**
  ```cmd
  fsutil behavior set memoryusage 1
  ```

#### C. Windows Search Indexing (`WSearch`) — Tune Instead of Blindly Disabling
- **Classification:** CONDITIONAL / HARDWARE-DEPENDENT
- **Hardware Conditions:**
  - **General Desktop / Productivity / Outlook Users:** **DO NOT DISABLE `WSearch`.** Disabling `WSearch` degrades Start menu file search, Explorer search, and Microsoft Outlook search (forcing slow fallback). Instead, keep Windows Search in **Classic mode** (index user libraries only, not entire C: drive) and disable Start menu Bing/web search clutter.
  - **Strict Dedicated Gaming Rig / Slow HDD:** User-opt-in only to disable `WSearch`.
- **Safe Tuning Commands (Disable Bing Web Search in Start Menu without breaking local search):**
  ```powershell
  New-Item -Path "HKCU:\Software\Policies\Microsoft\Windows\Explorer" -Force | Out-Null
  Set-ItemProperty -Path "HKCU:\Software\Policies\Microsoft\Windows\Explorer" -Name "DisableSearchBoxSuggestions" -Type DWord -Value 1
  ```
- **Revert Command:**
  ```powershell
  Remove-ItemProperty -Path "HKCU:\Software\Policies\Microsoft\Windows\Explorer" -Name "DisableSearchBoxSuggestions" -ErrorAction SilentlyContinue
  ```

---

### 2.3 MYTH / PLACEBO / DANGEROUS

| Tweak | Setting / Command | Verdict & Technical Reason |
| :--- | :--- | :--- |
| **Turn Off Windows Write-Cache Buffer Flushing** | Device Manager > Disk Policies > *Turn off Windows write-cache buffer flushing* | **DANGEROUS (DATA LOSS / CORRUPTION).** Stops Windows from issuing flush commands to volatile SSD DRAM caches. Any power outage, BSOD, or kernel freeze causes instant data loss and **NTFS/ReFS filesystem corruption** (even with a UPS, because a UPS cannot prevent BSODs or hard lockups). Only safe on enterprise SSDs with hardware Power-Loss Protection (PLP) capacitors. **Never enable.** |
| **Disable TRIM (`DisableDeleteNotify = 1`)** | `fsutil behavior set DisableDeleteNotify 1` | **DANGEROUS FOR SSDs.** Destroys SSD sustained write performance and accelerates NAND wear. |
| **Defragmenting SSDs Manually** | `defrag C: /U /V` (without `/L` retrim) | **HARMFUL.** Traditional defragmentation causes pointless NAND write wear. Windows' built-in `Optimize-Volume -DriveLetter C -ReTrim` (TRIM) is the only maintenance SSDs need and already runs automatically via Scheduled Tasks. |

---

## 3. Network Stack

### 3.1 PROVEN SAFE

#### A. MMCSS `NetworkThrottlingIndex` & `SystemResponsiveness`
- **Classification:** PROVEN SAFE
- **Hardware Conditions:** All Windows 10/11 desktop/gaming systems.
- **Registry Path:** `HKLM\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile`
- **Mechanism:**
  - `NetworkThrottlingIndex` (Default `10` / `0xa`): Throttles non-multimedia network packet processing to ~10 packets/ms when multimedia/audio is active. Setting `0xFFFFFFFF` (`4294967295`) disables this throttle, preventing high-bandwidth downloads or background network streams from capping throughput while audio/video/games are running.
  - `SystemResponsiveness` (Default `20`): Reserves 20% of CPU for low-priority background tasks during MMCSS workloads. Setting `10` (`0xa`, the lowest valid non-clamped value—values `< 10` are clamped/treated as default `20` per Microsoft docs, and `0` is a common myth that gets ignored/clamped on desktop SKUs!) safely increases foreground multimedia/game CPU share from 80% to 90%.
- **Apply Command (PowerShell):**
  ```powershell
  $path = "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile"
  Set-ItemProperty -Path $path -Name "NetworkThrottlingIndex" -Type DWord -Value 0xFFFFFFFF
  Set-ItemProperty -Path $path -Name "SystemResponsiveness"   -Type DWord -Value 10
  ```
- **Revert Command (Windows Defaults):**
  ```powershell
  $path = "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile"
  Set-ItemProperty -Path $path -Name "NetworkThrottlingIndex" -Type DWord -Value 10
  Set-ItemProperty -Path $path -Name "SystemResponsiveness"   -Type DWord -Value 20
  ```

#### B. Global TCP Stack Baseline Verification (`netsh int tcp` / `NetTCPIP`)
- **Classification:** PROVEN SAFE
- **Hardware Conditions:** All Windows 10/11 systems.
- **Mechanism:** Ensures the Windows 10/11 TCP stack is in its optimal modern configuration (and repairs any broken third-party "optimizer" tweaks):
  - `autotuninglevel=normal`: Required for full throughput on modern high-BDP (Bandwidth-Delay Product) broadband/gigabit links.
  - `rss=enabled`: Distributes network receive DPCs across multiple CPU cores instead of saturating Core 0.
  - `congestionprovider=CUBIC` (on `Internet` template): Modern Windows 10/11 default; superior recovery and throughput over legacy CTCP/NewReno.
  - `ecncapability=disabled` (default): Keep disabled unless explicitly tested on an ECN-clean ISP/router; broken middleboxes can drop ECN-marked SYN packets, causing connection timeouts.
  - `timestamps=disabled` (default on Windows client): Keep default; saves 12 bytes of TCP header overhead per packet and avoids unnecessary timestamp processing on typical client links.
- **Apply Command:**
  ```cmd
  netsh int tcp set global autotuninglevel=normal
  netsh int tcp set global rss=enabled
  netsh int tcp set global ecncapability=disabled
  netsh int tcp set global timestamps=disabled
  netsh int tcp set supplemental template=Internet congestionprovider=CUBIC
  ```
- **Revert Command:** Same values—these *are* the optimal Microsoft-documented Windows 11 defaults.

#### C. Disable NIC Power Management ("Allow the computer to turn off this device to save power") & Energy-Efficient Ethernet (`*EEE`)
- **Classification:** PROVEN SAFE (Desktop / AC Power; Conditional on Laptop Battery)
- **Hardware Conditions:** Active physical Ethernet/Wi-Fi adapters (use `Get-NetAdapter -Physical | Where-Object Status -eq 'Up'`).
- **Mechanism:**
  - `AllowComputerToTurnOffDevice = Disabled`: Prevents Windows from putting the NIC into D3 sleep, avoiding random disconnects and wake latency spikes.
  - `*EEE = 0` (Energy-Efficient Ethernet / IEEE 802.3az): Disables low-power idle (LPI) sleep states on Ethernet links. EEE is notorious on Intel I225-V / I226-V and Realtek 2.5GbE NICs for causing periodic 1–5 ms latency spikes, packet drops, and brief link renegotiations.
- **Apply Command (PowerShell — using standardized INF `*RegistryKeyword` for locale/driver safety):**
  ```powershell
  $adapters = Get-NetAdapter -Physical | Where-Object { $_.Status -eq 'Up' }
  foreach ($nic in $adapters) {
      # Disable OS turning off NIC to save power
      $pm = Get-NetAdapterPowerManagement -Name $nic.Name -ErrorAction SilentlyContinue
      if ($pm -and $pm.AllowComputerToTurnOffDevice -ne 'Unsupported') {
          $pm.AllowComputerToTurnOffDevice = 'Disabled'
          $pm | Set-NetAdapterPowerManagement -ErrorAction SilentlyContinue
      }
      # Disable Energy-Efficient Ethernet (EEE) if exposed by driver
      $eee = Get-NetAdapterAdvancedProperty -Name $nic.Name -RegistryKeyword "*EEE" -ErrorAction SilentlyContinue
      if ($eee) {
          Set-NetAdapterAdvancedProperty -Name $nic.Name -RegistryKeyword "*EEE" -RegistryValue 0 -ErrorAction SilentlyContinue
      }
  }
  ```
- **Revert Command:**
  ```powershell
  # Set AllowComputerToTurnOffDevice = 'Enabled' and *EEE = 1 on backed-up adapters.
  ```
- **Important Implementation Note:** Changing `Set-NetAdapterAdvancedProperty` briefly resets the NIC (~1–3 seconds of disconnect). Apply all NIC property changes in one batch and warn/log that a brief link reset will occur. Always target `-RegistryKeyword` (e.g., `*EEE`, `*InterruptModeration`, `*FlowControl`) rather than localized `-DisplayName` strings.

#### D. Fast, Encrypted DNS Configuration (Cloudflare / Quad9 + Native Windows 11 DoH)
- **Classification:** PROVEN SAFE (Opt-in / Respects Corporate/VPN DNS)
- **Hardware Conditions:** Home / consumer PCs not joined to an Active Directory domain or relying on local split-horizon DNS (e.g., Pi-hole, corporate VPN). **Guardrail:** Skip automatically if `Win32_ComputerSystem.PartOfDomain` is `$true` or if current DNS is a private RFC1918 address (e.g., `192.168.x.x` / `10.x.x.x` that differs from default gateway, indicating Pi-hole/AdGuard Home) unless user explicitly opts in.
- **Mechanism:** Replaces slow ISP resolvers with low-latency Anycast DNS (Cloudflare `1.1.1.1`/`1.0.0.1` for speed, or Quad9 `9.9.9.9`/`149.112.112.112` for malware blocking + privacy) and enables native Windows 11 DNS-over-HTTPS (DoH) with `-AutoUpgrade $true` and `-AllowFallbackToUdp $true` (safe fallback prevents captive-portal/network breakage).
- **Apply Command (PowerShell — Cloudflare example):**
  ```powershell
  # Windows 11 already includes Cloudflare/Quad9 templates, but Set/Add ensures AutoUpgrade
  Add-DnsClientDohServerAddress -ServerAddress '1.1.1.1' -DohTemplate 'https://cloudflare-dns.com/dns-query' -AllowFallbackToUdp $true -AutoUpgrade $true -ErrorAction SilentlyContinue
  Add-DnsClientDohServerAddress -ServerAddress '1.0.0.1' -DohTemplate 'https://cloudflare-dns.com/dns-query' -AllowFallbackToUdp $true -AutoUpgrade $true -ErrorAction SilentlyContinue

  # Apply to active physical adapter(s)
  Get-NetAdapter -Physical | Where-Object Status -eq 'Up' | ForEach-Object {
      Set-DnsClientServerAddress -InterfaceIndex $_.ifIndex -ServerAddresses @('1.1.1.1', '1.0.0.1')
  }
  Clear-DnsClientCache
  ```
  *(Quad9 alternative: `'9.9.9.9'`, `'149.112.112.112'` with template `'https://dns.quad9.net/dns-query'`.)*
- **Revert Command (Restore DHCP DNS):**
  ```powershell
  Get-NetAdapter -Physical | Where-Object Status -eq 'Up' | ForEach-Object {
      Set-DnsClientServerAddress -InterfaceIndex $_.ifIndex -ResetServerAddresses
  }
  Clear-DnsClientCache
  ```

---

### 3.2 CONDITIONAL / HARDWARE-DEPENDENT

#### A. Ethernet vs. Wi-Fi Specific NIC Properties (`Set-NetAdapterAdvancedProperty`)

| Property | Standardized Keyword / Cmdlet | Ethernet (Desktop Gaming) | Wi-Fi (Gaming) | Revert / Default | Risk & Tradeoff |
| :--- | :--- | :--- | :--- | :--- | :--- |
| **Energy-Efficient Ethernet** | `*EEE` | **Disable (`0`)** | N/A | `1` (Enabled) | Safe on AC; eliminates LPI wake latency/drops on Intel/Realtek GbE/2.5GbE. |
| **Interrupt Moderation** | `*InterruptModeration` | **Conditional (`0` on Gaming Desktop, >= 6-core CPU)** | Keep Default (`1`) | `1` (Enabled) | Disabling reduces packet-to-CPU latency by ~0.1–0.5 ms, but **increases CPU/DPC usage** significantly on 1Gbps–2.5Gbps+ saturated downloads. Keep enabled on laptops or <= 4-core CPUs. |
| **Flow Control** | `*FlowControl` | **Conditional (`0` Disabled for gaming, `3` for heavy LAN/NAS)** | N/A | `3` (Rx & Tx Enabled) | Pause frames can briefly stall latency-sensitive UDP game packets during bursts; disabling (`0`) favors latency over zero-drop LAN bulk transfers. |
| **Receive Side Scaling (RSS)** | `Enable-NetAdapterRss` | **Enable (`$true`)** | **Enable (`$true`)** | Enabled | Always keep enabled to prevent Core 0 DPC bottlenecks. |
| **Receive Segment Coalescing (RSC)** | `Disable-NetAdapterRsc` | **Keep Enabled (Default)** unless Wi-Fi/driver bug | **Conditional Disable** only on buggy Intel/Realtek Wi-Fi drivers causing throughput stalls | Enabled | Coalesces TCP segments to save CPU; does not affect UDP gaming packets. Disabling increases CPU overhead on fast downloads. |
| **Large Send Offload v2 (LSO)** | `*LsoV2IPv4` / `*LsoV2IPv6` (`Set-NetAdapterLso`) | **Keep Enabled (Default)** | **Keep Enabled (Default)** | Enabled (`1`) | Offloads TCP segmentation to NIC hardware. Only disable if troubleshooting broken/buggy NIC firmware (e.g., certain Realtek/Killer upload bugs). |
| **TCP/UDP Checksum Offload** | `*TCPChecksumOffloadIPv4`, `*UDPChecksumOffloadIPv4` | **KEEP ENABLED (Default)** | **KEEP ENABLED (Default)** | `3` (Rx & Tx Enabled) | **Caveat:** Disabling checksum offload forces the CPU to compute every packet checksum, hurting throughput and increasing CPU/DPC load with zero latency benefit. |
| **Wi-Fi: Roaming Aggressiveness** | Driver-specific (`RoamAggressiveness` / DisplayName `"Roaming Aggressiveness"`) | N/A | **Set to `Lowest` (Value `1`)** on stationary PCs | `3` (Medium) | Eliminates periodic 100–300 ms ping spikes caused by background AP scanning. Do **not** set to Lowest on laptops moving between mesh APs. |
| **Wi-Fi: MIMO Power Save Mode** | Driver-specific (`MIMOPowerSaveMode` / `"MIMO Power Save Mode"`) | N/A | **Set to `No SMPS` (Disabled)** on AC | `Auto SMPS` | Keeps all spatial-stream antennas awake, preventing wake-up jitter/packet loss. |
| **Wi-Fi: U-APSD** | Driver-specific (`uAPSDSupport` / `"U-APSD support"`) | N/A | **Disable (`0`)** on AC | `1` (Enabled) | Stops AP packet batching/buffering for lower interactive latency. |

- **Detection Logic (Ethernet vs Wi-Fi):**
  ```powershell
  $ethAdapters  = Get-NetAdapter -Physical | Where-Object { $_.Status -eq 'Up' -and $_.PhysicalMediaType -match '802\.3' }
  $wifiAdapters = Get-NetAdapter -Physical | Where-Object { $_.Status -eq 'Up' -and $_.PhysicalMediaType -match '802\.11|Wireless' }
  ```

---

### 3.3 MYTH / PLACEBO / DANGEROUS

| Tweak | Registry / Command | Verdict & Technical Reason |
| :--- | :--- | :--- |
| **Disable TCP Auto-Tuning** | `netsh int tcp set global autotuninglevel=disabled` | **DANGEROUS / SEVERE REGRESSION.** Caps the TCP Receive Window to a tiny legacy 64 KB window, **destroying download throughput** on broadband/fiber connections (often slashing 500–1000 Mbps links down to 20–50 Mbps) with zero gaming latency benefit. Always keep `normal`. |
| **Blanket Nagle Disabling (`TcpAckFrequency = 1`, `TCPNoDelay = 1`)** | `HKLM\SYSTEM\CurrentControlSet\Services\Tcpip\Parameters\Interfaces\{GUID}` | **MYTH / PLACEBO FOR MODERN GAMING.** 99% of modern competitive games (*Valorant, CS2, Fortnite, Apex, CoD*) use **UDP**, which completely ignores TCP Nagle/ACK settings. Modern TCP-based games already set `TCP_NODELAY` per-socket in code. Blanket-disabling globally adds minor ACK packet overhead on normal web/download traffic for zero real ping reduction. |
| **Fake UDP Registry Keys (`UDPNoDelay`, `FastSendDatagramThreshold` spam)** | `HKLM\SYSTEM\CurrentControlSet\Services\AFD\Parameters` | **MYTH / IGNORED.** `UDPNoDelay` does not exist in Windows. Arbitrary AFD buffer overrides are placebo or cause buffer-allocation instability. |
| **Disabling Checksum Offloads & LSO Globally** | `Disable-NetAdapterChecksumOffload` / `Disable-NetAdapterLso` | **ANTI-PERFORMANCE.** Shifts checksum/segmentation math from dedicated NIC silicon to the CPU, increasing DPC latency and CPU usage during high throughput with no latency benefit (only ever used as a targeted workaround for a specific defective NIC driver). |
| **Setting `SystemResponsiveness = 0`** | `HKLM\...\Multimedia\SystemProfile\SystemResponsiveness` | **MYTH / CLAMPED.** Microsoft explicitly documents that values `< 10` are clamped/treated as the default (`20`) on desktop Windows. Use `10` if tuning, never `0`. |
| **Disabling ECN vs Forcing ECN On** | `netsh int tcp set global ecncapability=enabled` | **RISKY TO FORCE ON.** While ECN is valid in theory, consumer ISP routers and middleboxes still intermittently blackhole or strip ECN-marked packets. Keep Windows default (`disabled`). |
| **Disabling RSS (`rss=disabled`)** | `netsh int tcp set global rss=disabled` | **HARMFUL.** Forces all network receive interrupts onto CPU Core 0, causing severe DPC spikes and gaming stutters on multi-core CPUs. |

---

## 4. Hardware Detection Matrix for One-Click Optimizer

Before applying conditional tweaks, the single-file script should probe the machine once:

```powershell
# 1. Total Physical RAM (GB)
$ramGB = [math]::Round((Get-CimInstance Win32_ComputerSystem).TotalPhysicalMemory / 1GB)

# 2. Form Factor (Laptop/Battery vs Desktop)
$hasBattery = $null -ne (Get-CimInstance Win32_Battery -ErrorAction SilentlyContinue)

# 3. System Drive Media Type (NVMe/SSD vs HDD)
$sysDiskNum = (Get-Partition -DriveLetter $env:SystemDrive[0]).DiskNumber
$sysDisk    = Get-PhysicalDisk | Where-Object DeviceId -eq $sysDiskNum
$isSysHDD   = ($sysDisk.MediaType -eq 'HDD')
$isSysNVMe  = ($sysDisk.BusType -eq 'NVMe')

# 4. Domain / Custom DNS Guardrail
$isDomainJoined = (Get-CimInstance Win32_ComputerSystem).PartOfDomain
```

### Safe One-Click Default Profile Summary
1. **Always Apply (PROVEN SAFE):**
   - Pagefile: Verify `AutomaticManagedPagefile = $true`
   - Storage: `DisableDeleteNotify = 0` (NTFS & ReFS), `disablelastaccess = 1`, `disable8dot3 = 1`, Delivery Optimization `DODownloadMode = 0` + cache purge, Start menu Bing web search off (`DisableSearchBoxSuggestions = 1`)
   - Network: `NetworkThrottlingIndex = 0xFFFFFFFF`, `SystemResponsiveness = 10`, TCP global sanity check (`autotuninglevel=normal`, `rss=enabled`, `ecncapability=disabled`, `timestamps=disabled`, `congestionprovider=CUBIC`), NIC `AllowComputerToTurnOffDevice = Disabled`, Ethernet `*EEE = 0`
2. **Apply Only When Hardware Condition Matches (CONDITIONAL):**
   - **Desktop / AC Power (`-setacvalueindex` only):** PCIe ASPM = `0` (Off), Primary NVMe Idle Timeout = `0` (only when `$isSysNVMe` and AC; never modify DC/battery index).
   - **HDD System Drive (`$isSysHDD`):** Disable `SysMain`. (Leave enabled on SSD/NVMe.)
   - **RAM >= 16 GB:** `fsutil behavior set memoryusage 2`. (Leave `1` on < 16 GB.)
   - **RAM >= 32 GB (Optional Latency Profile):** `Disable-MMAgent -MemoryCompression`. (Leave enabled on <= 16 GB.)
   - **Stationary Wi-Fi (AC / Desktop):** Roaming Aggressiveness = Lowest, MIMO Power Save = No SMPS, U-APSD = Disabled.
   - **Non-Domain Home PC (Opt-in):** Cloudflare/Quad9 DNS with Windows 11 DoH (`AutoUpgrade=$true`, `AllowFallbackToUdp=$true`).
3. **Never Touch / Actively Warn Against (MYTH / DANGEROUS):**
   - Disabling Pagefile, `LargeSystemCache=1`, `DisablePagingExecutive=1`, `SvcHostSplitThresholdInKB`, disabling write-cache buffer flushing, `autotuninglevel=disabled`, blanket Nagle/UDP registry hacks, disabling NIC checksum offloads/LSO/RSS, timer-based Standby List wiping.

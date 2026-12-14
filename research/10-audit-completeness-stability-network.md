# Completeness Gap Audit: System Stability, Network Latency/Jitter, and Background ETW/Maintenance Noise

**Audit Target:** `00-MASTER-SPEC.md` and `03-memory-storage-network.md`  
**Scope:** Windows 10 (22H2) and Windows 11 (23H2 / 24H2 / 25H2) — 2024–2026 verified evidence  
**Classification Tiers:**
- **Tier 1 (Proven Safe — One-Click Default):** Zero functional breakage, verified stability or latency improvement, 100% deterministic revert.
- **Tier 2 (Conditional / Hardware-Gated or Explicit Opt-In):** Valuable for specific hardware, editions, or power-user workflows, but has a real tradeoff or edge-case risk if applied blindly.
- **Tier 3 (Myth / Placebo / Unsafe — Never Default):** Debunked folklore, inert/deprecated keys, or changes that degrade security, stability, or core OS/gaming functionality.

---

## 1. System Stability & Update Hygiene

### 1.1 NEW Tier 1 Additions (Proven Safe — One-Click Default)

#### 1.1.1 Disable Fast Startup (`HiberbootEnabled = 0`)
- **Gap Status:** Missing from `00-MASTER-SPEC.md`.
- **Classification:** **Tier 1 (Proven Safe)**
- **Evidence (2024–2026):** Fast Startup hibernates the Windows kernel and initialized drivers into `hiberfil.sys` on Shutdown instead of performing a cold boot. On Windows 11 24H2+, stale kernel/driver hibernation state is a leading cause of GPU driver hangs (black screens, Code 41/43), USB/Realtek audio dropouts after resume, multi-week kernel uptime memory leaks, and dual-boot/BIOS access issues. On modern NVMe/SSD systems, cold boot adds only ~1–3 seconds while guaranteeing a clean kernel and driver handshake every shutdown.
- **Hardware / OS Guard:** All Windows 10/11 systems. **Critical Guard:** Do **NOT** run `powercfg /hibernate off` automatically on laptops—laptops rely on hibernation for critical-battery shutdown. Setting `HiberbootEnabled = 0` disables Fast Startup while keeping normal Hibernation intact.
- **Exact Apply Command (PowerShell):**
  ```powershell
  Set-ItemProperty -Path "HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Power" -Name "HiberbootEnabled" -Type DWord -Value 0
  ```
- **Exact Revert Command:**
  ```powershell
  Set-ItemProperty -Path "HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Power" -Name "HiberbootEnabled" -Type DWord -Value 1
  ```

#### 1.1.2 Prevent Forced Windows Update Reboots While Logged In (`NoAutoRebootWithLoggedOnUsers = 1`)
- **Gap Status:** Missing from `00-MASTER-SPEC.md`.
- **Classification:** **Tier 1 (Proven Safe)**
- **Evidence (2024–2026):** Prevents Windows Update from forcibly restarting an active session during scheduled update installations while a user is logged in. Does **not** disable Windows Update, security patches, or `wuauserv` (compliance deadlines still apply if reboots are deferred indefinitely).
- **Hardware / OS Guard:** All Windows 10/11 systems.
  - *Edition Caveat:* Enforced natively on Pro/Education/Enterprise; on Windows 10/11 Home, modern Update Orchestrator compliance deadlines may override this policy if a pending reboot is ignored for days. Pair with Active Hours (Tier 2 below) for full Home coverage.
- **Exact Apply Command (PowerShell):**
  ```powershell
  New-Item -Path "HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate\AU" -Force | Out-Null
  Set-ItemProperty -Path "HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate\AU" -Name "NoAutoRebootWithLoggedOnUsers" -Type DWord -Value 1
  ```
- **Exact Revert Command:**
  ```powershell
  Remove-ItemProperty -Path "HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate\AU" -Name "NoAutoRebootWithLoggedOnUsers" -ErrorAction SilentlyContinue
  ```

#### 1.1.3 Safe Temporary File & WER Queue Bloat Cleanup
- **Gap Status:** Missing from `00-MASTER-SPEC.md` (which only purges Delivery Optimization cache).
- **Classification:** **Tier 1 (Proven Safe — One-Shot Maintenance Hygiene)**
- **Evidence (2024–2026):** `%TEMP%`, `C:\Windows\Temp`, and Windows Error Reporting (`WER\ReportQueue` and `WER\ReportArchive`) accumulate gigabytes of stale crash dumps and installer residue over months. Deleting contents (while leaving parent folders intact and skipping locked/recent files) is 100% safe and never harms OS stability.
- **Hardware / OS Guard:** All Windows 10/11 systems. **Safety Guard:** For `%TEMP%` and `C:\Windows\Temp`, only delete items older than 24 hours (`LastWriteTime -lt (Get-Date).AddHours(-24)`) and silently skip in-use/locked files so active installers or running apps are never disrupted. For WER, delete contents inside `ReportQueue` and `ReportArchive` only—never delete the parent directories.
- **Exact Apply Command (PowerShell):**
  ```powershell
  $cutoff = (Get-Date).AddHours(-24)
  foreach ($dir in @($env:TEMP, "$env:SystemRoot\Temp")) {
      if (Test-Path $dir) {
          Get-ChildItem -Path $dir -Force -ErrorAction SilentlyContinue |
              Where-Object { $_.LastWriteTime -lt $cutoff } |
              Remove-Item -Recurse -Force -ErrorAction SilentlyContinue
      }
  }
  foreach ($werDir in @(
      "$env:ProgramData\Microsoft\Windows\WER\ReportQueue",
      "$env:ProgramData\Microsoft\Windows\WER\ReportArchive",
      "$env:LOCALAPPDATA\Microsoft\Windows\WER\ReportQueue",
      "$env:LOCALAPPDATA\Microsoft\Windows\WER\ReportArchive"
  )) {
      if (Test-Path $werDir) {
          Get-ChildItem -Path $werDir -Force -ErrorAction SilentlyContinue |
              Remove-Item -Recurse -Force -ErrorAction SilentlyContinue
      }
  }
  ```
- **Exact Revert Path:** Non-destructive cache/temp purge (nothing to revert; Windows recreates WER entries on demand). Record reclaimed byte count in run log; skip completely in `--dry-run`.

---

### 1.2 NEW Tier 2 Additions (Conditional or Explicit Opt-In)

#### 1.2.1 Stop Windows Update From Overwriting Drivers (`ExcludeWUDriversInQualityUpdate = 1`)
- **Gap Status:** Missing from `00-MASTER-SPEC.md`.
- **Classification:** **Tier 2 (Explicit Opt-In — Pro/Desktop Gaming Users Only)**
- **Evidence (2024–2026):** Prevents Windows Update from silently downgrading or overwriting manually installed NVIDIA/AMD Radeon/Intel Arc GPU drivers during cumulative updates.
- **Why NOT Tier 1 Default:**
  1. **Home vs. Pro limitation:** Officially supported on Pro/Education/Enterprise; Windows 10/11 Home frequently ignores this GPO key (and even on Pro, PnP hardware-ID fallback or OEM Store extensions can still deliver baseline drivers if a device drops to Basic Display Adapter).
  2. **Laptop / non-technical downside:** Blocking all WU drivers also blocks Wi-Fi/Bluetooth security patches, chipset/ACPI/touchpad/audio drivers, and OEM UEFI firmware capsules that laptop users rely on.
- **Hardware / OS Guard:** Explicit opt-in flag/toggle. Display a clear warning on laptops and Windows Home editions (note that Home may require `SearchOrderConfig = 0` under `HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\DriverSearching` as a companion toggle, which also stops automatic PnP driver downloads).
- **Exact Apply Command (PowerShell):**
  ```powershell
  New-Item -Path "HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate" -Force | Out-Null
  Set-ItemProperty -Path "HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate" -Name "ExcludeWUDriversInQualityUpdate" -Type DWord -Value 1
  ```
- **Exact Revert Command:**
  ```powershell
  Remove-ItemProperty -Path "HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate" -Name "ExcludeWUDriversInQualityUpdate" -ErrorAction SilentlyContinue
  ```

#### 1.2.2 Maximize Windows Update Active Hours (18-Hour Window — Works on Home & Pro)
- **Gap Status:** Missing from `00-MASTER-SPEC.md`.
- **Classification:** **Tier 2 (Explicit Opt-In)**
- **Evidence (2024–2026):** Unlike `NoAutoRebootWithLoggedOnUsers`, the UX Active Hours keys under `HKLM\SOFTWARE\Microsoft\WindowsUpdate\UX\Settings` work natively on **both Windows 10/11 Home and Pro**. Setting an 18-hour manual window (e.g., `08:00` to `02:00`) prevents daytime/evening gaming reboots. Kept Tier 2 Opt-In because users have different active schedules.
- **Hardware / OS Guard:** All Windows 10/11 Home and Pro systems; skip if user already customized manual Active Hours unless explicitly requested.
- **Exact Apply Command (PowerShell — e.g., 08:00 to 02:00):**
  ```powershell
  $ux = "HKLM:\SOFTWARE\Microsoft\WindowsUpdate\UX\Settings"
  Set-ItemProperty -Path $ux -Name "SmartActiveHoursState" -Type DWord -Value 0 -ErrorAction SilentlyContinue
  Set-ItemProperty -Path $ux -Name "ActiveHoursStart"      -Type DWord -Value 8
  Set-ItemProperty -Path $ux -Name "ActiveHoursEnd"        -Type DWord -Value 2
  ```
- **Exact Revert Command:** Restore backed-up `SmartActiveHoursState`, `ActiveHoursStart`, and `ActiveHoursEnd` values from `manifest.json` (default `SmartActiveHoursState = 1` for automatic adjustment).

#### 1.2.3 Small Memory Dump (`CrashDumpEnabled = 3`) for Low-Disk / Multi-Crash History
- **Gap Status:** Missing from `00-MASTER-SPEC.md`.
- **Classification:** **Tier 2 (Explicit Opt-In or Low-Disk Conditional `< 30 GB` Free)**
- **Evidence (2024–2026):** Windows defaults to `CrashDumpEnabled = 7` (Automatic Memory Dump -> `C:\Windows\Memory.dmp`), which already scales pagefile requirements intelligently while capturing full kernel memory for deep WinDbg analysis. Switching to `3` (Small Memory Dump -> 256 KB–few MB minidumps in `C:\Windows\Minidump\`) saves gigabytes on cramped SSDs and preserves multiple historical crash logs instead of overwriting a single `Memory.dmp`, but loses full kernel pool context for rare indirect driver crashes.
- **Hardware / OS Guard:** Opt-in toggle (or auto-suggested when system drive free space `< 30 GB`). Never set `CrashDumpEnabled = 0` (disabling crash dumps blinds BSOD troubleshooting).
- **Exact Apply Command (PowerShell):**
  ```powershell
  Set-ItemProperty -Path "HKLM:\SYSTEM\CurrentControlSet\Control\CrashControl" -Name "CrashDumpEnabled" -Type DWord -Value 3
  ```
- **Exact Revert Command (Windows Default):**
  ```powershell
  Set-ItemProperty -Path "HKLM:\SYSTEM\CurrentControlSet\Control\CrashControl" -Name "CrashDumpEnabled" -Type DWord -Value 7
  ```

#### 1.2.4 Guarded `SoftwareDistribution\Download` & Component Store Cleanup
- **Gap Status:** Missing from `00-MASTER-SPEC.md`.
- **Classification:** **Tier 2 (Explicit Opt-In — Strictly Pending-Reboot Guarded)**
- **Evidence (2024–2026):** Clearing `C:\Windows\SoftwareDistribution\Download` reclaims gigabytes of old update payloads, **but** deleting it while an update is staged and waiting for reboot destroys required installation payloads and triggers update failures (`0x800f0831` / `0x8024200d`) or rollback loops. Similarly, `DISM /Online /Cleanup-Image /StartComponentCleanup` safely compacts WinSxS but takes 1–5 minutes and prevents uninstalling older superseded updates.
- **Hardware / OS Guard:** **Hard Pre-Check:** Abort `SoftwareDistribution\Download` cleanup if ANY pending-reboot key exists (`HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired` or `HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootPending`).
- **Exact Apply Command (PowerShell):**
  ```powershell
  $pending = (Test-Path "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired") -or
             (Test-Path "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootPending")
  if (-not $pending) {
      Stop-Service -Name wuauserv, BITS -Force -ErrorAction SilentlyContinue
      Get-ChildItem "$env:SystemRoot\SoftwareDistribution\Download" -Force -ErrorAction SilentlyContinue |
          Remove-Item -Recurse -Force -ErrorAction SilentlyContinue
      Start-Service -Name BITS, wuauserv -ErrorAction SilentlyContinue
  }
  # Optional WinSxS cleanup (separate opt-in flag, slow):
  # Dism.exe /Online /Cleanup-Image /StartComponentCleanup
  ```
- **Exact Revert Path:** Non-destructive cache purge (Windows Update repopulates `Download` automatically on next check).

---

### 1.3 Rejected Stability Tweaks (Tier 3 — Myth / Unsafe for Default)

| Tweak | Registry / Command | Verdict & 2024–2026 Evidence |
| :--- | :--- | :--- |
| **Extend GPU `TdrDelay` (e.g., `8` or `10`)** | `HKLM\SYSTEM\CurrentControlSet\Control\GraphicsDrivers\TdrDelay` | **TIER 3 FOR DEFAULT (Troubleshooting-Only).** Extending the 2-second TDR timeout provides **zero** FPS or latency gain. While useful as a manual diagnostic workaround for false-positive shader-compile TDRs, applying it globally masks genuine GPU hardware/overclock/driver hangs, turning a quick 2-second driver recovery into an 8–10 second hard freeze before escalating to `VIDEO_TDR_FAILURE (0x116)`. Leave at Windows default (2s). |
| **Disable Automatic Maintenance (`MaintenanceDisabled = 1`)** | `HKLM\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Schedule\Maintenance\MaintenanceDisabled` | **TIER 3 (UNSAFE).** Silently disables scheduled idle SSD ReTrim (`Optimize-Volume`), Defender scheduled maintenance, disk health checks, and WinSxS housekeeping. Instead of killing Automatic Maintenance, disable only telemetry tasks (already in `00-MASTER-SPEC.md`). |

---

## 2. Network Completeness (Gaming Jitter & Ping Spikes)

### 2.1 NEW Tier 1 Additions (Proven Safe — One-Click Default)

#### 2.1.1 Disable Wi-Fi Receive Segment Coalescing (`RSC`) — Wi-Fi Adapters ONLY
- **Gap Status:** Omitted from `00-MASTER-SPEC.md` (and only briefly footnoted in `03-memory-storage-network.md`).
- **Classification:** **Tier 1 (Proven Safe — Hardware-Gated to Wi-Fi Adapters ONLY)**
- **Evidence (2024–2026):** Wi-Fi RSC on Windows 11 (especially Intel AX200/AX210/AX211/BE200, Killer Wireless, Realtek, and MediaTek Wi-Fi 6/6E/7 cards) is one of the most widely documented causes of periodic ping spikes, jitter, and micro-stalls in real-time gaming and VoIP. Disabling RSC on **Wi-Fi adapters only** eliminates coalescing buffer delays with negligible CPU impact on Wi-Fi links. **Ethernet RSC MUST remain untouched (enabled)** to avoid unnecessary CPU overhead on 1Gbps–10Gbps wired downloads.
- **Hardware / OS Guard:** Target ONLY active physical Wi-Fi adapters (`$_.PhysicalMediaType -match '802\.11|Wireless'`). Never run blanket `Disable-NetAdapterRsc` across Ethernet adapters.
- **Exact Apply Command (PowerShell):**
  ```powershell
  Get-NetAdapter -Physical | Where-Object { $_.Status -eq 'Up' -and $_.PhysicalMediaType -match '802\.11|Wireless' } | ForEach-Object {
      $rsc = Get-NetAdapterRsc -Name $_.Name -ErrorAction SilentlyContinue
      if ($rsc -and ($rsc.IPv4Enabled -or $rsc.IPv6Enabled)) {
          Disable-NetAdapterRsc -Name $_.Name -IPv4 -IPv6 -ErrorAction SilentlyContinue
      }
  }
  ```
- **Exact Revert Command:**
  ```powershell
  # For each Wi-Fi adapter whose prior IPv4Enabled/IPv6Enabled state was True in manifest.json:
  Enable-NetAdapterRsc -Name "<AdapterName>" -IPv4 -IPv6 -ErrorAction SilentlyContinue
  ```

#### 2.1.2 Expanded Standardized NIC Power-Saving INF Keywords (Intel / Realtek / Killer / MediaTek)
- **Gap Status:** `00-MASTER-SPEC.md` only sets `*EEE = 0`, missing vendor-specific power-saving keywords exposed by Realtek, Intel, and Killer drivers.
- **Classification:** **Tier 1 (Proven Safe — Active Physical Ethernet Adapters on AC/Desktop)**
- **Evidence (2024–2026):** Realtek (2.5GbE RTL8125/8126), Intel (I219/I225-V/I226-V), and Killer (E2600/E3100G) drivers expose multiple green/power-saving keywords beyond `*EEE`: `EEE`, `AdvancedEEE`, `GreenEthernet`, `PowerSavingMode`, `ULPMode`, and `GigabitLite`. Each can trigger low-power PHY transitions, spurious 1Gbps-to-100Mbps link downgrades, or 1–5 ms latency spikes and packet drops. Querying by `-RegistryKeyword` is locale-independent and only touches properties actually exposed by the installed driver.
- **Hardware / OS Guard:** Active physical Ethernet adapters (`PhysicalMediaType -match '802\.3'`). Apply in a single pass per adapter (changing advanced properties causes a brief ~1–3s link reset). **Important:** Exclude `EnablePME` from Tier 1 (disabling `EnablePME` breaks Wake-on-LAN; move to Tier 2 Opt-In).
- **Exact Apply Command (PowerShell):**
  ```powershell
  $powerKeywords = @('*EEE', 'EEE', 'AdvancedEEE', 'GreenEthernet', 'PowerSavingMode', 'ULPMode', 'GigabitLite')
  $ethAdapters = Get-NetAdapter -Physical | Where-Object { $_.Status -eq 'Up' -and $_.PhysicalMediaType -match '802\.3' }
  foreach ($nic in $ethAdapters) {
      $props = Get-NetAdapterAdvancedProperty -Name $nic.Name -ErrorAction SilentlyContinue
      foreach ($kw in $powerKeywords) {
          $match = $props | Where-Object { $_.RegistryKeyword -eq $kw }
          if ($match -and $match.RegistryValue -ne '0') {
              Set-NetAdapterAdvancedProperty -Name $nic.Name -RegistryKeyword $kw -RegistryValue '0' -NoRestart -ErrorAction SilentlyContinue
          }
      }
      Restart-NetAdapter -Name $nic.Name -ErrorAction SilentlyContinue
  }
  ```
- **Exact Revert Command:** Restore exact per-adapter, per-keyword `RegistryValue` recorded in `manifest.json` using `Set-NetAdapterAdvancedProperty -NoRestart` followed by a single `Restart-NetAdapter`.

#### 2.1.3 Wi-Fi Power Saving Mode = Maximum Performance (AC Power Only)
- **Gap Status:** Missing from `00-MASTER-SPEC.md`.
- **Classification:** **Tier 1 (Proven Safe — AC Power Only)**
- **Evidence (2024–2026):** Windows power plans default Wireless Adapter Settings (`19cbb8fa-5279-450e-9fac-8a3d5fedd0c1` / `12bbebe6-58d6-4636-95bb-3217ef867c1a`) to Medium/Low Power Saving on many OEM images, causing periodic Wi-Fi radio sleep states and latency spikes even when plugged in. Setting AC index to `0` (Maximum Performance) eliminates OS-induced Wi-Fi sleep while preserving battery life on DC.
- **Hardware / OS Guard:** All systems with Wi-Fi adapters (safe no-op if absent). **AC power only (`-setacvalueindex`)**—never modify DC/battery index on laptops.
- **Exact Apply Command (CMD / PowerShell):**
  ```cmd
  powercfg /setacvalueindex SCHEME_CURRENT 19cbb8fa-5279-450e-9fac-8a3d5fedd0c1 12bbebe6-58d6-4636-95bb-3217ef867c1a 0
  powercfg /setactive SCHEME_CURRENT
  ```
- **Exact Revert Command:** Restore prior AC value from `manifest.json` (typically `0` on Desktop Balanced or `1`/`2` on OEM Laptop Balanced), then `powercfg /setactive SCHEME_CURRENT`.

---

### 2.2 NEW Tier 2 Additions (Hardware-Gated or Explicit Opt-In)

#### 2.2.1 Stationary Desktop Wi-Fi Latency Tuning (`MIMOPowerSaveMode`, `uAPSDSupport`, `RoamAggressiveness`)
- **Gap Status:** Present in `03-memory-storage-network.md` table, but omitted from `00-MASTER-SPEC.md`.
- **Classification:** **Tier 2 (Hardware-Gated to Desktop / Non-Battery Wi-Fi Only)**
- **Evidence (2024–2026):** Intel/Killer/Realtek Wi-Fi drivers default to Medium Roaming Aggressiveness (causing 100–300 ms background AP scan ping spikes every 30–60s), Auto SMPS (sleeping MIMO spatial-stream antennas), and U-APSD packet batching. Disabling these on a stationary desktop PC dramatically flattens Wi-Fi ping jitter.
- **Hardware / OS Guard:** **Desktop only (`!$hasBattery`)** with active Wi-Fi adapter. **Never** set `RoamAggressiveness = 1` on laptops that move between mesh Wi-Fi nodes.
- **Exact Apply Command (PowerShell):**
  ```powershell
  # Guard: Desktop only ($null -eq (Get-CimInstance Win32_Battery -ErrorAction SilentlyContinue))
  $wifi = Get-NetAdapter -Physical | Where-Object { $_.Status -eq 'Up' -and $_.PhysicalMediaType -match '802\.11|Wireless' }
  foreach ($nic in $wifi) {
      $props = Get-NetAdapterAdvancedProperty -Name $nic.Name -ErrorAction SilentlyContinue
      # Roaming Aggressiveness -> 1 (Lowest)
      if ($props | Where-Object RegistryKeyword -eq 'RoamAggressiveness') {
          Set-NetAdapterAdvancedProperty -Name $nic.Name -RegistryKeyword 'RoamAggressiveness' -RegistryValue '1' -NoRestart -ErrorAction SilentlyContinue
      }
      # U-APSD Support -> 0 (Disabled)
      if ($props | Where-Object RegistryKeyword -eq 'uAPSDSupport') {
          Set-NetAdapterAdvancedProperty -Name $nic.Name -RegistryKeyword 'uAPSDSupport' -RegistryValue '0' -NoRestart -ErrorAction SilentlyContinue
      }
      # MIMO Power Save Mode -> No SMPS (value '3' on Intel; match DisplayValue 'No SMPS' safely)
      $mimo = $props | Where-Object { $_.RegistryKeyword -eq 'MIMOPowerSaveMode' }
      if ($mimo) {
          Set-NetAdapterAdvancedProperty -Name $nic.Name -RegistryKeyword 'MIMOPowerSaveMode' -DisplayValue 'No SMPS' -NoRestart -ErrorAction SilentlyContinue
      }
      Restart-NetAdapter -Name $nic.Name -ErrorAction SilentlyContinue
  }
  ```
- **Exact Revert Command:** Restore backed-up `RegistryValue` for each modified keyword and `Restart-NetAdapter`.

#### 2.2.2 Ethernet `*FlowControl = 0`, `*InterruptModeration = 0`, and `EnablePME = 0`
- **Gap Status:** Partially noted in `03-memory-storage-network.md`, omitted from `00-MASTER-SPEC.md`.
- **Classification:** **Tier 2 (Explicit Opt-In — Gaming Desktop Ethernet Only)**
- **Evidence & Tradeoffs (2024–2026):**
  - `*FlowControl = 0`: Prevents IEEE 802.3x PAUSE frames from stalling latency-sensitive UDP game packets, at the cost of slightly more TCP retransmits during heavy local NAS transfers.
  - `*InterruptModeration = 0`: Reduces packet-to-CPU interrupt latency by ~0.1–0.5 ms, **but** significantly increases CPU/DPC load on 1Gbps–2.5Gbps+ saturated downloads. **Gate strictly to Desktop Ethernet with >= 6 physical CPU cores and explicit opt-in.**
  - `EnablePME = 0`: Prevents NIC Wake-on-LAN standby power states, **but** breaks Wake-on-LAN (WoL). Explicit opt-in only.
- **Exact Apply Command (PowerShell — per opted-in keyword):**
  ```powershell
  Set-NetAdapterAdvancedProperty -Name $nic.Name -RegistryKeyword '*FlowControl' -RegistryValue '0' -ErrorAction SilentlyContinue
  # Opt-in + >= 6 cores only:
  Set-NetAdapterAdvancedProperty -Name $nic.Name -RegistryKeyword '*InterruptModeration' -RegistryValue '0' -ErrorAction SilentlyContinue
  # Opt-in (no WoL) only:
  Set-NetAdapterAdvancedProperty -Name $nic.Name -RegistryKeyword 'EnablePME' -RegistryValue '0' -ErrorAction SilentlyContinue
  ```
- **Exact Revert Command:** Restore prior values (`*FlowControl = 3`, `*InterruptModeration = 1`, `EnablePME = 1`).

#### 2.2.3 Disable Legacy Local Broadcast Chatter: LLMNR (`EnableMulticast = 0`) & NetBIOS over TCP/IP (`NetbiosOptions = 2`)
- **Gap Status:** Missing from `00-MASTER-SPEC.md`.
- **Classification:** **Tier 2 (Explicit Opt-In — Privacy / Security Hardening Only)**
- **Evidence (2024–2026):** Disabling LLMNR and NetBIOS eliminates legacy LAN multicast/broadcast chatter and blocks NTLM/Responder credential-relay attacks. **Why NOT Tier 1 Default:** Consumer home NAS devices (`\\MyNAS`), legacy SMB shares, and older network printers that do not register with router DNS or mDNS frequently stop resolving by hostname when LLMNR and NetBIOS are disabled.
- **Hardware / OS Guard:** Explicit opt-in only, with warning that legacy home printers/NAS shares may require static IP or `.local` mDNS access.
- **Exact Apply Command (PowerShell):**
  ```powershell
  # Disable LLMNR
  New-Item -Path "HKLM:\SOFTWARE\Policies\Microsoft\Windows NT\DNSClient" -Force | Out-Null
  Set-ItemProperty -Path "HKLM:\SOFTWARE\Policies\Microsoft\Windows NT\DNSClient" -Name "EnableMulticast" -Type DWord -Value 0

  # Disable NetBIOS over TCP/IP (2 = Disable) on active interfaces
  Get-CimInstance Win32_NetworkAdapterConfiguration -Filter "IPEnabled=True" | ForEach-Object {
      $_ | Invoke-CimMethod -MethodName SetTcpipNetbios -Arguments @{ TcpipNetbiosOptions = [uint32]2 } | Out-Null
  }
  ```
- **Exact Revert Command:**
  ```powershell
  Remove-ItemProperty -Path "HKLM:\SOFTWARE\Policies\Microsoft\Windows NT\DNSClient" -Name "EnableMulticast" -ErrorAction SilentlyContinue
  Get-CimInstance Win32_NetworkAdapterConfiguration -Filter "IPEnabled=True" | ForEach-Object {
      $_ | Invoke-CimMethod -MethodName SetTcpipNetbios -Arguments @{ TcpipNetbiosOptions = [uint32]0 } | Out-Null
  }
  ```

---

### 2.3 Rejected Network Tweaks (Tier 3 — Myths, Deprecated, or Dangerous)

| Tweak | Registry / Command | Verdict & 2024–2026 Evidence |
| :--- | :--- | :--- |
| **QoS `NonBestEffortLimit = 0`** | `HKLM\SOFTWARE\Policies\Microsoft\Windows\Psched\NonBestEffortLimit` | **TIER 3 (CLASSIC MYTH).** Microsoft documentation confirms the default 20% is a *ceiling* for apps requesting QoS reservations—not a permanent bandwidth reservation. When no app requests QoS, 100% of bandwidth is already available. Setting `0` gives zero speed gain and can hurt VoIP/streaming prioritization under congestion. |
| **DNS Cache `MaxCacheTtl` / `MaxNegativeCacheTtl`** | `HKLM\SYSTEM\CurrentControlSet\Services\Dnscache\Parameters` | **TIER 3 (PLACEBO).** Windows cannot cache records longer than the authoritative server's DNS TTL, local cache lookups take <1 ms, and DNS is never involved after a game/TCP/UDP connection is established. Zero gaming or browsing speedup. |
| **Wi-Fi Sense (`AutoConnectAllowedOEM = 0`)** | `HKLM\SOFTWARE\Microsoft\WcmSvc\wifinetworkmanager\config` | **TIER 3 (DEPRECATED / INERT).** Wi-Fi Sense credential sharing was removed in Windows 10 1607 (2016) and the hotspot crowdsourcing backend is defunct. Inert clutter on Windows 11 23H2–25H2. |
| **Disable Teredo / ISATAP / IPv6** | `netsh int teredo set state disabled` / `DisabledComponents = 0xFF` | **TIER 3 (DANGEROUS — BREAKS XBOX & ISPs).** Disabling Teredo breaks Xbox Party Chat, Xbox Live NAT qualification, and Microsoft/Game Pass multiplayer (*Forza*, *Halo*). Disabling IPv6 is unsupported by Microsoft and breaks modern dual-stack/CGNAT ISPs and Windows internal components. Never touch! |

---

## 3. AutoLogger ETW Trace Sessions (`HKLM\SYSTEM\CurrentControlSet\Control\WMI\Autologger`)

### 3.1 NEW Tier 1 Additions (100% Safe Telemetry/Setup-Only ETW Sessions)
- **Gap Status:** Completely missing from `00-MASTER-SPEC.md`.
- **Classification:** **Tier 1 (Proven Safe — One-Click Default)**
- **Evidence (2024–2026):** Even after disabling `DiagTrack` service and scheduled tasks, Windows boots several WMI/ETW AutoLogger trace sessions in kernel/user space that allocate trace buffers and write background `.etl` logs strictly for telemetry or one-time OOBE setup. Setting `Start = 0` on the verified telemetry-only allowlist below stops buffer allocation and disk trace writes on next reboot with zero stability or feature impact.
- **Verified Safe Tier 1 Allowlist (ONLY if subkey exists and `Start -ne 0`):**
  1. `AutoLogger-Diagtrack-Listener` — Connected User Experiences & Telemetry listener (orphaned once `DiagTrack` is disabled).
  2. `DiagLog` — Diagnostic data telemetry trace session.
  3. `SQMLogger` — Legacy Software Quality Metrics telemetry logger.
  4. `CloudExperienceHostOobe` — Out-Of-Box Experience (OOBE) setup trace (completely useless after initial OS installation).
  5. `Telemetry` — Legacy/build-specific telemetry session (if present).
- **Hardware / OS Guard:** Requires elevated Administrator privileges (standard for `WinOptimize`). Check `Test-Path` per session before modifying; record exact prior `Start` DWORD in `manifest.json`. Reboot required to stop active boot-time sessions.
- **Exact Apply Command (PowerShell):**
  ```powershell
  $safeAutoLoggers = @(
      'AutoLogger-Diagtrack-Listener',
      'DiagLog',
      'SQMLogger',
      'CloudExperienceHostOobe',
      'Telemetry'
  )
  $base = "HKLM:\SYSTEM\CurrentControlSet\Control\WMI\Autologger"
  foreach ($name in $safeAutoLoggers) {
      $key = Join-Path $base $name
      if (Test-Path $key) {
          Set-ItemProperty -Path $key -Name "Start" -Type DWord -Value 0 -ErrorAction SilentlyContinue
      }
  }
  ```
- **Exact Revert Command:**
  ```powershell
  # Restore each modified session's backed-up Start value (typically 1) from manifest.json
  Set-ItemProperty -Path "HKLM:\SYSTEM\CurrentControlSet\Control\WMI\Autologger\<Name>" -Name "Start" -Type DWord -Value 1
  ```

### 3.2 NEW Tier 2 AutoLogger Sessions (Conditional / Opt-In)
- **`WiFiSession`** (`Start = 0`): **Tier 2 Hardware-Gated (Ethernet-Only Desktops) or Opt-In.** Safe to disable on desktops without Wi-Fi; on Wi-Fi laptops, keeping it enabled preserves `netsh wlan show wlanreport` troubleshooting logs.
- **`LwtNetLog`** (`Start = 0`): **Tier 2 Explicit Opt-In.** Lightweight Network Log for `netsh trace` diagnostics; safe to disable, minor loss of built-in network troubleshooting traces.

### 3.3 Hard Safety Boundary — AutoLogger Sessions NEVER to Touch (Tier 3 / Unsafe)

| AutoLogger Session | Why It MUST NEVER Be Disabled |
| :--- | :--- |
| **`EventLog-System`**, **`EventLog-Application`**, **`EventLog-Security`** | Core Windows Event Log backbone. Disabling blinds OS diagnostics, crash analysis, and security auditing. |
| **`DefenderApiLogger`**, **`DefenderAuditLogger`** | Microsoft Defender security & audit logging. Protected by Tamper Protection/TrustedInstaller; modifying them violates the Hard Safety Boundary and is a high-severity malware defense-evasion indicator (MITRE T1562.002). |
| **`ReadyBoot`** | Boot-phase I/O trace that optimizes startup prefetching (`ReadyBoot.etl`). Disabling can regress boot times (especially on HDDs) with zero runtime gaming benefit. |
| **`Circular Kernel Context Logger`** | Core kernel trace used by Task Manager/Resource Monitor and Windows Performance Recorder. |
| **`WdiContextLog`**, **`NtfsLog`**, **`NetCore`**, **`TPM`**, **`UBPM`**, **`SetupPlatform`** | Core OS storage, networking, TPM/attestation, and servicing diagnostics; negligible overhead, high diagnostic value. |

---

## 4. Summary Table of Recommended Updates to `00-MASTER-SPEC.md`

| Tier | New Tweak | Scope / Guard |
| :--- | :--- | :--- |
| **Tier 1** | Disable Fast Startup (`HiberbootEnabled = 0`) | All Win10/11 (keep Hibernation enabled on laptops!) |
| **Tier 1** | Prevent forced WU reboots while logged in (`NoAutoRebootWithLoggedOnUsers = 1`) | All Win10/11 (Pro enforced; pair with Active Hours on Home) |
| **Tier 1** | Safe Temp (>24h old) & WER `ReportQueue`/`ReportArchive` cleanup | All Win10/11 (skip locked files; preserve parent dirs) |
| **Tier 1** | Disable Wi-Fi RSC (`Disable-NetAdapterRsc -IPv4 -IPv6`) | Active physical **Wi-Fi adapters ONLY** (never Ethernet) |
| **Tier 1** | Expanded NIC power-saving INF keywords (`*EEE`, `EEE`, `AdvancedEEE`, `GreenEthernet`, `PowerSavingMode`, `ULPMode`, `GigabitLite` = `0`) | Active physical Ethernet adapters (AC/Desktop); exclude `EnablePME` |
| **Tier 1** | Wi-Fi Power Saving Mode = Maximum Performance (`powercfg` AC = `0`) | AC power only (`-setacvalueindex`), preserve DC on laptops |
| **Tier 1** | Disable telemetry-only AutoLogger ETW sessions (`AutoLogger-Diagtrack-Listener`, `DiagLog`, `SQMLogger`, `CloudExperienceHostOobe`, `Telemetry`) | All Win10/11; strict allowlist (never touch EventLog/Defender/ReadyBoot) |
| **Tier 2** | `ExcludeWUDriversInQualityUpdate = 1` | Explicit Opt-In (Pro/Desktop gaming; warn laptops & Home) |
| **Tier 2** | Active Hours 18h window (`UX\Settings`) | Explicit Opt-In (works on Home & Pro) |
| **Tier 2** | Small Memory Dump (`CrashDumpEnabled = 3`) | Explicit Opt-In or `< 30 GB` free system disk |
| **Tier 2** | Guarded `SoftwareDistribution\Download` & `DISM /StartComponentCleanup` | Explicit Opt-In; hard-blocked if pending reboot detected |
| **Tier 2** | Desktop Wi-Fi latency tuning (`MIMOPowerSaveMode = No SMPS`, `uAPSDSupport = 0`, `RoamAggressiveness = 1`) | Hardware-gated: Desktop (`!$hasBattery`) Wi-Fi only |
| **Tier 2** | Ethernet `*FlowControl = 0`, `*InterruptModeration = 0` (>= 6 cores), `EnablePME = 0` | Explicit Opt-In (Desktop Ethernet) |
| **Tier 2** | LLMNR (`EnableMulticast = 0`) & NetBIOS (`NetbiosOptions = 2`), plus `WiFiSession`/`LwtNetLog` AutoLoggers | Explicit Opt-In (warn home NAS/printer hostname resolution) |
| **Tier 3** | Reject: `TdrDelay` override, `MaintenanceDisabled = 1`, QoS `NonBestEffortLimit = 0`, DNS `MaxCacheTtl`/`MaxNegativeCacheTtl`, Wi-Fi Sense `AutoConnectAllowedOEM`, disabling Teredo/IPv6, touching EventLog/Defender/ReadyBoot AutoLoggers | Never include in default profile |

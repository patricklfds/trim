# `trim` v4.0 Research: Network Privacy, DNS & Protocol Hardening (Windows 10/11 22H2–25H2)

**Date:** 2026-12-15  
**Target OS:** Windows 10 22H2, Windows 11 22H2 / 23H2 / 24H2 / 25H2  
**Hard Safety Invariants:** Zero breakage to Wi-Fi captive portals, VPNs (WireGuard, OpenVPN, ProtonVPN, Mullvad, Tailscale), local LAN printers/NAS/Chromecast/AirPrint, Steam Remote Play, Discord voice, online gaming lobbies (including Xbox Live/Forza/Sea of Thieves), or Windows Update. Every mutating tweak is 100% reversible with explicit `Detect`, `Apply`, `Verify`, and `Revert` blocks.

---

## 1. Audit of Current `trim` v3.1.0 Network Privacy & Hardening Coverage

Inspection of `src/04-Tweaks-Tier1.ps1`, `src/05-Tweaks-Tier2.ps1`, and `src/06-HealthAndAdvisory.ps1` shows that `trim` v3.1.0 focuses almost exclusively on **network performance/latency** and **OS/Edge telemetry**, with minimal **network protocol privacy or attack-surface hardening**:

| File | Existing ID | What It Currently Covers | Privacy / Hardening Gap |
|---|---|---|---|
| `04-Tweaks-Tier1.ps1` | `STR-04` | Sets `HKLM:\SOFTWARE\Policies\Microsoft\Windows\DeliveryOptimization\DODownloadMode = 0` | **24H2/25H2 Home Edition Gap:** Windows 11 Home can ignore the `Policies\` hive unless `HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\DeliveryOptimization\Config\DODownloadMode = 0` is also set. Missing `DOAllowVPNPeerCaching = 0`. |
| `04-Tweaks-Tier1.ps1` | `NET-01` | Normalizes TCP `Internet` template (`AutoTuning=Normal`, `CUBIC`, `ECN=Disabled`, `Timestamps=Disabled`, `RSS=Enabled`, `ScalingHeuristics=Disabled`, `NonSackRttResiliency=Disabled`) | Performance/stability only; no IPv6 privacy, LLMNR, or IP spoofing hardening. |
| `04-Tweaks-Tier1.ps1` | `NET-02`, `NET-03`, `NET-04`, `NET-07` | Wi-Fi RSC off, Wi-Fi AC Max Perf, Ethernet EEE/2.5GbE DMA off, PMTUD repair | Performance/power only. |
| `04-Tweaks-Tier1.ps1` | `SVC-01` | Disables `RetailDemo`, `MapsBroker`, `DiagTrack`, `dmwappushservice`. *(Note: `RemoteRegistry` was intentionally pruned in v3.1.0 because it is already `Disabled` by default on Win10/11.)* | Do not re-add `RemoteRegistry`. |
| `05-Tweaks-Tier2.ps1` | `HW-11`, `HW-ETH-01`, `HW-12` | NIC power-off, Ethernet selective suspend, Desktop Wi-Fi latency tuning (`uAPSD`, `RoamAggressiveness`, `MIMOPowerSaveMode`, `ThroughputBoosterEnabled`) | Hardware power/latency only. |
| `05-Tweaks-Tier2.ps1` | `OPT-01`, `NET-05` | `NetworkThrottlingIndex = -1`, Win11 24H2 UDP RSC (`URO`) off | Opt-in latency only. |
| `06-HealthAndAdvisory.ps1` | `ADV-09`, `ADV-19` | `ADV-09`: Ethernet <=100 Mbps bottleneck; `ADV-19`: Intel/Realtek Event ID 27 link drops | **Zero** advisories for plaintext DNS / missing DoH, legacy SMBv1 / insecure guest auth, disabled NCSI active probing, or disabled laptop Wi-Fi MAC randomization. |

**Key Audit Takeaway:** `trim` v3.1.0 has **zero** protocol-level network privacy/hardening tweaks (no LLMNR hardening, no Wi-Fi Sense/open-hotspot blocking, no IPv6 privacy-extension repair, no 6to4/ISATAP cleanup, no IP source-routing/ICMP-redirect hardening, and no DoH auto-upgrade or DNS privacy advisories).

---

## 2. Recommended Tier 1 (Universal Auto-Apply) Tweaks

All Tier 1 tweaks below are strictly positive value, 100% reversible, and proven safe against captive portals, VPNs, LAN discovery, gaming, and Windows Update.

### 2.1 `NET-PRV-01`: Disable LLMNR (Link-Local Multicast Name Resolution)
* **Why:** Microsoft officially deprecated LLMNR in Windows 11 / Server 2025. When DNS fails, Windows broadcasts queries over UDP 5355 to the local subnet, enabling trivial NTLM hash capture and spoofing (e.g., Responder) on public/shared Wi-Fi or compromised LANs.
* **Predicate:** `$null` (Universal; safe on Home, Pro, Enterprise, Laptops, Desktops).
* **Registry Path:** `HKLM:\SOFTWARE\Policies\Microsoft\Windows NT\DNSClient`
* **Value:** `EnableMulticast` (`REG_DWORD`) = `0`
* **Implementation (`New-WinOptRegTweak`):**
  ```powershell
  $tweaks.Add((New-WinOptRegTweak -Id 'NET-PRV-01' -Name 'Disable Legacy LLMNR Multicast Name Resolution' -Category 'Network Privacy' -Entries @(
      @{ Path = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows NT\DNSClient'; Name = 'EnableMulticast'; Type = 'DWord'; Value = 0 }
  )))
  ```
* **Verify Logic:** `Test-WinOptRegEqual` confirms `EnableMulticast == 0` (`DWord`).
* **Revert Logic:** `Restore-WinOptRegSnapshot` (deletes value if absent before, or restores prior DWORD).
* **Safety Proof:** Chromecast and AirPrint use **mDNS/SSDP** (not LLMNR); Steam Remote Play uses **UDP 27036 broadcast/mDNS**; modern printers use **WSD/mDNS**; VPNs/Discord/gaming/captive portals use standard DNS. Because `trim` keeps mDNS (`EnableMDNS`) and NetBIOS intact in Tier 1, local discovery remains 100% functional.

---

### 2.2 `NET-PRV-02`: Disable Wi-Fi Sense & Auto-Connect to Suggested Open Hotspots
* **Why:** Prevents Windows from automatically connecting to crowdsourced open Wi-Fi hotspots, networks shared by contacts, or paid hotspot portals (which expose traffic to rogue APs/evil twins).
* **Predicate:** `$null` (Official Microsoft GPO/MDM policy `AllowAutoConnectToWiFiSenseHotspots`).
* **Registry Path:** `HKLM:\SOFTWARE\Microsoft\WcmSvc\wifinetworkmanager\config`
* **Value:** `AutoConnectAllowedOEM` (`REG_DWORD`) = `0`
* **Implementation (`New-WinOptRegTweak`):**
  ```powershell
  $tweaks.Add((New-WinOptRegTweak -Id 'NET-PRV-02' -Name 'Block Auto-Connect to Suggested Open Wi-Fi Hotspots' -Category 'Network Privacy' -Entries @(
      @{ Path = 'HKLM:\SOFTWARE\Microsoft\WcmSvc\wifinetworkmanager\config'; Name = 'AutoConnectAllowedOEM'; Type = 'DWord'; Value = 0 }
  )))
  ```
* **Verify Logic:** `Test-WinOptRegEqual` confirms `AutoConnectAllowedOEM == 0` (`DWord`).
* **Revert Logic:** `Restore-WinOptRegSnapshot`.
* **Safety Proof:** Does **not** affect saved Wi-Fi profiles, manual connections to hotel/airport/cafe Wi-Fi, captive portal sign-ins, or user-configured Hotspot 2.0/Passpoint networks.

---

### 2.3 `NET-PRV-03`: Upgrade `STR-04` — Delivery Optimization P2P Lockdown (Win11 24H2/25H2 Home-Safe)
* **Why:** Existing `STR-04` only writes `Policies\...\DeliveryOptimization\DODownloadMode = 0`, which Windows 11 **Home** 24H2/25H2 can ignore unless the runtime `Config` key is also set. Adding `DOAllowVPNPeerCaching = 0` also ensures no P2P chunk uploads ever traverse VPN tunnels.
* **Predicate:** `if (-not $Env.IsEnterpriseManaged)` (Respects corporate WSUS/DO group policies).
* **Registry Entries:**
  1. `HKLM:\SOFTWARE\Policies\Microsoft\Windows\DeliveryOptimization` -> `DODownloadMode` (`DWord`) = `0`
  2. `HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\DeliveryOptimization\Config` -> `DODownloadMode` (`DWord`) = `0`
  3. `HKLM:\SOFTWARE\Policies\Microsoft\Windows\DeliveryOptimization` -> `DOAllowVPNPeerCaching` (`DWord`) = `0`
* **Verify Logic:** `Test-WinOptRegEqual` on all 3 DWORDs (`0`).
* **Revert Logic:** `Restore-WinOptRegSnapshot` for all 3 entries.
* **Safety Proof:** Mode `0` (HTTP-only, no peering) is Microsoft's supported non-P2P mode. We explicitly avoid deprecated Mode `100` (Bypass), which causes Microsoft Store, `winget`, and Windows Update failures (`0x80D03002`) on Windows 11 24H2/25H2.

---

### 2.4 `NET-PRV-04`: Repair Disabled IPv6 Privacy Extensions (`UseTemporaryAddresses` & `RandomizeIdentifiers`)
* **Why:** RFC 4941 / RFC 8981 privacy extensions prevent external websites and game servers from tracking a PC's permanent hardware MAC address embedded in EUI-64 IPv6 addresses. Windows enables these by default, but third-party "network tweakers" sometimes disable them.
* **Predicate:** `if (-not $Env.IsEnterpriseManaged)` (Avoids overriding enterprise IPv6 NAC/static-EUI policies).
* **Detect / Apply / Verify / Revert:**
  ```powershell
  Detect = {
      param($Env)
      $p = Get-NetIPv6Protocol -ErrorAction Stop
      $opt = ($p.UseTemporaryAddresses -eq 'Enabled') -and ($p.RandomizeIdentifiers -eq 'Enabled')
      return @{
          AlreadyOptimal = $opt
          Before         = @{ Temp = [string]$p.UseTemporaryAddresses; Rand = [string]$p.RandomizeIdentifiers }
          Reason         = if ($opt) { 'IPv6 privacy extensions active' } else { "Enable IPv6 privacy (Temp=$($p.UseTemporaryAddresses), Rand=$($p.RandomizeIdentifiers))" }
      }
  }
  Apply = {
      param($Env, $Before)
      Set-NetIPv6Protocol -UseTemporaryAddresses Enabled -RandomizeIdentifiers Enabled -ErrorAction Stop
  }
  Verify = {
      $p = Get-NetIPv6Protocol -ErrorAction SilentlyContinue
      return ($null -ne $p -and $p.UseTemporaryAddresses -eq 'Enabled' -and $p.RandomizeIdentifiers -eq 'Enabled')
  }
  Revert = {
      param($Env, $Before)
      Set-NetIPv6Protocol -UseTemporaryAddresses $Before.Temp -RandomizeIdentifiers $Before.Rand -ErrorAction SilentlyContinue
  }
  ```
* **Safety Proof:** Uses native `Set-NetIPv6Protocol` (persists across reboots on 24H2, unlike legacy `netsh`). Restores Windows' own secure default; zero impact on VPNs, gaming, or LAN devices.

---

### 2.5 `NET-PRV-05`: Disable Obsolete IPv6 Transition Tunnels (6to4 & ISATAP Only — Preserves Teredo)
* **Why:** 6to4 (RFC 7526 historic/deprecated) and ISATAP (legacy enterprise intranet tunnel) are obsolete IPv6-in-IPv4 tunneling protocols that expand network attack surface and can cause routing leaks.
* **Predicate:** `if (-not $Env.IsEnterpriseManaged)` (Protects rare legacy corporate ISATAP deployments).
* **Detect / Apply / Verify / Revert:**
  ```powershell
  Detect = {
      param($Env)
      $s6 = (Get-Net6to4Configuration -ErrorAction Stop).State
      $si = (Get-NetIsatapConfiguration -ErrorAction Stop).State
      $opt = ($s6 -eq 'Disabled') -and ($si -eq 'Disabled')
      return @{
          AlreadyOptimal = $opt
          Before         = @{ State6to4 = [string]$s6; StateIsatap = [string]$si }
          Reason         = if ($opt) { '6to4 & ISATAP already disabled' } else { "Disable 6to4 ($s6) & ISATAP ($si)" }
      }
  }
  Apply = {
      param($Env, $Before)
      if ($Before.State6to4 -ne 'Disabled')  { Set-Net6to4Configuration -State Disabled -ErrorAction SilentlyContinue }
      if ($Before.StateIsatap -ne 'Disabled') { Set-NetIsatapConfiguration -State Disabled -ErrorAction SilentlyContinue }
  }
  Verify = {
      $s6 = (Get-Net6to4Configuration -ErrorAction SilentlyContinue).State
      $si = (Get-NetIsatapConfiguration -ErrorAction SilentlyContinue).State
      return ($s6 -eq 'Disabled' -and $si -eq 'Disabled')
  }
  Revert = {
      param($Env, $Before)
      if ($Before.State6to4)   { Set-Net6to4Configuration -State $Before.State6to4 -ErrorAction SilentlyContinue }
      if ($Before.StateIsatap) { Set-NetIsatapConfiguration -State $Before.StateIsatap -ErrorAction SilentlyContinue }
  }
  ```
* **Safety Proof:** **Teredo is intentionally untouched** because disabling Teredo breaks Xbox Live multiplayer (Forza Horizon, Sea of Thieves, Halo) on IPv4-only networks. Neither 6to4 nor ISATAP is used by any modern game, VPN, browser, or LAN device.

---

### 2.6 `NET-PRV-06`: Harden TCP/IP Against IP Source Routing & Forged ICMP Redirects (CIS Level 1)
* **Why:** Disables IPv4/IPv6 source routing (RFC 5095 deprecated; abused for IP spoofing/MitM) and ignores forged ICMP Redirect packets attempting to hijack local routing tables.
* **Predicate:** `if (-not $Env.IsEnterpriseManaged)` (Avoids interfering with rare enterprise OSPF/ICMP-redirect topologies).
* **Registry Entries:**
  1. `HKLM:\SYSTEM\CurrentControlSet\Services\Tcpip\Parameters` -> `DisableIPSourceRouting` (`DWord`) = `2`
  2. `HKLM:\SYSTEM\CurrentControlSet\Services\Tcpip6\Parameters` -> `DisableIPSourceRouting` (`DWord`) = `2`
  3. `HKLM:\SYSTEM\CurrentControlSet\Services\Tcpip\Parameters` -> `EnableICMPRedirect` (`DWord`) = `0`
* **Verify Logic:** `Test-WinOptRegEqual` on all 3 DWORDs.
* **Revert Logic:** `Restore-WinOptRegSnapshot` (cleanly handles legacy MSS registry tattooing by restoring exact prior state or deleting if previously absent).
* **Safety Proof:** Verified compatible with WireGuard, Tailscale (`Wintun`), OpenVPN, ProtonVPN, Mullvad, home routers, gaming lobbies, and PMTUD (`EnablePMTUDiscovery` remains `1`).

---

## 3. Recommended Tier 2A (Gated Auto-Apply) Tweaks

### 3.1 `NET-DOH-01`: Enable Automatic DNS-over-HTTPS (DoH) Upgrade for Known DoH Resolvers
* **Why:** Many users manually configure Cloudflare (`1.1.1.1`), Google (`8.8.8.8`), Quad9 (`9.9.9.9`), or AdGuard (`94.140.14.14`) in Windows without enabling DoH encryption, leaving all DNS queries in plaintext UDP port 53. Setting `EnableAutoDoh = 2` (and `DoHPolicy = 2` = Allow/Optional, never `3` = Require) tells Windows 11 to automatically upgrade matching resolvers to encrypted DoH while gracefully falling back to plaintext on captive portals, local router DNS, or VPN DNS.
* **Strict Gate (Predicate):**
  1. `$Env.IsWin11` (Windows 11 Build >= 22000)
  2. `-not $Env.IsEnterpriseManaged` (Never overrides corporate DNS/DoH policies)
  3. Active physical NIC has at least one configured DNS server IP that matches an entry in `Get-DnsClientDohServerAddress` (proves the user already uses a DoH-capable public resolver and is not solely on plaintext ISP/router DNS).
* **Registry Entries:**
  1. `HKLM:\SYSTEM\CurrentControlSet\Services\Dnscache\Parameters` -> `EnableAutoDoh` (`DWord`) = `2`
  2. `HKLM:\SOFTWARE\Policies\Microsoft\Windows NT\DNSClient` -> `DoHPolicy` (`DWord`) = `2` *(Only if `DoHPolicy` is not already `3`; never downgrade a user's stricter `DoHPolicy = 3`!)*
* **Detect Guard:** If `DoHPolicy` already equals `3` (Require), return `AlreadyOptimal = $true` (never weaken existing strict DoH).
* **Verify Logic:** `EnableAutoDoh == 2` and `DoHPolicy -in @(2, 3)`.
* **Revert Logic:** `Restore-WinOptRegSnapshot` for both values.
* **Safety Proof:** `EnableAutoDoh = 2` + `DoHPolicy = 2` **never blocks plaintext fallback** (`udpfallback` remains allowed), so hotel/airport captive portals, local LAN DNS, and split-tunnel VPN DNS continue working seamlessly.

---

## 4. Recommended Tier 2B (Opt-In) Tweaks

These tweaks provide strong hardening for security-focused users but carry known compatibility trade-offs with legacy LAN hardware or corporate proxies, so they MUST require explicit user opt-in (`-OptIn` / GUI checkbox) with clear warnings.

### 4.1 `OPT-NET-01`: Disable WinHTTP WPAD Auto-Proxy Discovery (`DisableWpad = 1`)
* **Warning Label:** *Warn: Skip if your workplace, university, or corporate VPN uses automatic proxy (PAC/WPAD).*
* **Predicate:** `if (-not $Env.IsEnterpriseManaged)`
* **Registry Path:** `HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Internet Settings\WinHttp`
* **Value:** `DisableWpad` (`REG_DWORD`) = `1`
* **Verify / Revert:** Standard `New-WinOptRegTweak` snapshot/verify/revert.
* **Safety Note:** Uses Microsoft's official `DisableWpad = 1` toggle — **never** disables `WinHttpAutoProxySvc` (which breaks `WcmSvc` and Tailscale) and **never** uses the broken `WpadOverride = 1` myth.

### 4.2 `OPT-NET-02`: Disable NetBIOS over TCP/IP on Active Adapters (`NetbiosOptions = 2`)
* **Warning Label:** *Warn: May break legacy workgroup file shares (`\\OLDNAS`) or older network printers/scanners.*
* **Predicate:** `if (-not $Env.IsEnterpriseManaged -and -not $Env.IsRdpActive)`
* **Target:** `HKLM:\SYSTEM\CurrentControlSet\Services\NetBT\Parameters\Interfaces\Tcpip_{AdapterGuid}` -> `NetbiosOptions` (`DWord`) = `2` (for physical Up NICs only; skip VPN/virtual adapters).
* **Detect / Apply / Verify / Revert:** Snapshot prior `NetbiosOptions` per physical NIC GUID (`0` = Default/DHCP, `1` = Enable, `2` = Disable), set to `2`, verify all targeted GUIDs equal `2`, revert via `Restore-WinOptRegSnapshot`.

### 4.3 `OPT-NET-03`: Harden SMB Client (Block Insecure Guest Logons & Require SMB Signing)
* **Warning Label:** *Warn: May break older consumer NAS drives (Synology/QNAP/WD) or router USB Samba shares. (Already default on Win11 24H2 Pro+).*
* **Predicate:** `if (-not $Env.IsEnterpriseManaged)`
* **Registry / PS Targets:**
  * `HKLM:\SYSTEM\CurrentControlSet\Services\LanmanWorkstation\Parameters` -> `AllowInsecureGuestAuth` (`DWord`) = `0`
  * `Set-SmbClientConfiguration -RequireSecuritySignature $true -Confirm:$false`
* **Detect / Verify / Revert:** Read `(Get-SmbClientConfiguration).RequireSecuritySignature` and `AllowInsecureGuestAuth` snapshot; restore exact prior boolean and registry snapshot on revert.

### 4.4 `OPT-NET-04`: Disable Legacy SMBv1 Protocol (Server & Client)
* **Warning Label:** *Warn: Breaks 15+ year old SMBv1-only NAS boxes or ancient network scanners.*
* **Detect:** Checks `(Get-SmbServerConfiguration).EnableSMB1Protocol -eq $true` or `(Get-WindowsOptionalFeature -Online -FeatureName SMB1Protocol).State -eq 'Enabled'`.
* **Apply:** `Set-SmbServerConfiguration -EnableSMB1Protocol $false -Force` and `Disable-WindowsOptionalFeature -Online -FeatureName SMB1Protocol -NoRestart`.
* **Revert:** Re-enables whichever component(s) were active in `$Before`.

---

## 5. New Zero-Write Network Privacy / DNS Advisories

Add the following read-only advisories to `Get-WinOptAdvisories` in `src/06-HealthAndAdvisory.ps1` (zero registry/system writes, fast local queries, zero external HTTP):

| Advisory ID | Severity | Detection Logic (PowerShell) | Actionable User Message |
|---|---|---|---|
| **`ADV-22`** | `INFO` | On Win11, inspect `Get-DnsClientServerAddress -AddressFamily IPv4` for active physical NICs (`Up`). Cross-check against `Get-DnsClientDohServerAddress` and `HKLM:\SYSTEM\CurrentControlSet\Services\Dnscache\Parameters\EnableAutoDoh`. If active DNS is a private gateway IP (`192.168.*`, `10.*`, `172.16-31.*`) or ISP IP not in the DoH table and no DoH policy is active, flag it. | *"Active DNS ($dnsIp) appears unencrypted (no Windows DoH template). Consider enabling DNS-over-HTTPS (e.g., Cloudflare 1.1.1.1 or Quad9 9.9.9.9) in Settings > Network & Internet."* |
| **`ADV-23`** | `WARN` | Check `(Get-SmbServerConfiguration).EnableSMB1Protocol -eq $true` OR `HKLM:\SYSTEM\CurrentControlSet\Services\LanmanWorkstation\Parameters\AllowInsecureGuestAuth == 1`. | *"Legacy SMBv1 or insecure guest SMB fallback is enabled (security risk on untrusted networks). Run with `-OptIn OPT-NET-03,OPT-NET-04` if you don't use an ancient NAS."* |
| **`ADV-24`** | `INFO` | **Laptop + Wi-Fi only:** Check `HKLM:\SOFTWARE\Microsoft\WlanSvc\Interfaces\{WifiGuid}\RandomMacState`. If `0` (Disabled), emit info advisory. | *"Wi-Fi Random Hardware Addresses (MAC randomization) is OFF on this laptop. Enable it in Settings > Network & Internet > Wi-Fi to reduce tracking on public Wi-Fi."* |
| **`ADV-25`** | `WARN` | Check `HKLM:\SYSTEM\CurrentControlSet\Services\NlaSvc\Parameters\Internet\EnableActiveProbing`. If `0` (Disabled by a third-party debloater script), warn user. | *"NCSI Active Probing is disabled (`EnableActiveProbing=0`). On Windows 11 24H2 this breaks Wi-Fi captive portals, Microsoft Store, and Office activation. Restore to `1`."* |

---

## 6. Popular Network Privacy Tweaks EXPLICITLY REJECTED

These tweaks appear frequently in viral Windows "privacy/hardening" scripts but violate `trim`'s hard safety invariants:

| Rejected Tweak | Registry / Command | Exact Breakage Mechanism |
|---|---|---|
| **Disable mDNS (`EnableMDNS = 0`)** | `HKLM:\SYSTEM\CurrentControlSet\Services\Dnscache\Parameters\EnableMDNS = 0` | Directly breaks **Chromecast**, **Apple AirPrint/AirPlay**, modern network printers (DNS-SD), `.local` IoT/Linux/Home Assistant devices, and local peer discovery. Microsoft uses mDNS as the modern replacement for LLMNR. |
| **Disable NCSI Active Probing** | `EnableActiveProbing = 0` or `NoActiveProbe = 1` | Causes Windows 11 24H2 NLA to report false **"No Internet"** states, immediately breaking **Wi-Fi captive portals** (hotels/airports/cafes), **Microsoft Store** downloads, **Microsoft 365/Office** sign-in/licensing, and **OneDrive** sync. |
| **Disable Teredo Tunneling (Auto-Apply)** | `Set-NetTeredoConfiguration -Type Disabled` | Immediately breaks **Xbox Live multiplayer** on IPv4-only networks — causes infinite matchmaking / server connectivity failures in **Forza Horizon 4/5**, **Sea of Thieves**, **Halo**, and Xbox Party Chat. |
| **Disable `WinHttpAutoProxySvc`** | `Set-Service WinHttpAutoProxySvc -StartupType Disabled` (`Start = 4`) | Breaks the Windows 11 24H2 `WcmSvc` network dependency chain and causes **Tailscale** (`tailscaled.exe` `NoState` error), corporate VPN clients, and WinHTTP-dependent apps to fail initialization. |
| **`WpadOverride = 1` Myth** | `HKCU\...\Internet Settings\Wpad\WpadOverride = 1` | **Does NOT disable WPAD.** Actually bypasses WPAD fallback throttling, causing Windows to retry WPAD discovery *more* aggressively. Use `WinHttp\DisableWpad = 1` (Opt-In `OPT-NET-01`) instead. |
| **Force `DoHPolicy = 3` (Require DoH, No Fallback)** | `HKLM:\SOFTWARE\Policies\Microsoft\Windows NT\DNSClient\DoHPolicy = 3` | Causes **total DNS/internet blackout** on any network whose DHCP DNS server (ISP, home router, hotel captive portal, corporate VPN) does not support DoH. |
| **Disable IPv6 Globally (`DisabledComponents = 0xFF`)** | `Tcpip6\Parameters\DisabledComponents = 0xFF` | Microsoft explicitly warns this breaks internal Windows services, Loopback/WinRM/cluster components, and degrades dual-stack connectivity on IPv6-native ISPs. |
| **Auto-Enable Wi-Fi MAC Randomization** | `WlanSvc\Interfaces\{GUID}\RandomMacState = 1` | Breaks home router **static DHCP reservations**, MAC-based QoS/port-forwarding, university/corporate 802.1X/NAC, and hotel captive portals that bind sessions to MAC; also overwritten by `WlanSvc` profile XMLs at runtime. Handled safely via read-only `ADV-24`. |
| **Disable Administrative Shares (`AutoShareWks = 0`)** | `LanmanServer\Parameters\AutoShareWks = 0` | Breaks `PsExec`, RMM/helpdesk tools, local backup/patching agents, and credentialed scanners. Not a core CIS Workstation mandate. |
| **Delivery Optimization Mode `100` (Bypass)** | `DODownloadMode = 100` | Deprecated on Windows 11 24H2/25H2; causes **Microsoft Store, `winget`, and Windows Update failures (`0x80D03002`)**. Use Mode `0` (HTTP-only) instead. |
| **Auto-Force SMB Signing / Block Guest Auth in Tier 1** | `RequireSecuritySignature = 1` / `AllowInsecureGuestAuth = 0` | Breaks older consumer **NAS devices** (Synology/QNAP/WD) and **router USB Samba shares** on Win10 / Win11 Home / 22H2–23H2. Handled safely via Opt-In `OPT-NET-03` + Advisory `ADV-23`. |

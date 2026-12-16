# `trim` v4.0 Research: Safe Security Hygiene & Attack-Surface Reduction (Zero UX/Gaming Breakage)

**Target Scope:** Windows 10 (22H2+) & Windows 11 (23H2 / 24H2 / 25H2) Home, Pro, and Gaming/Developer PCs  
**Standards Cross-Referenced:** CIS Microsoft Windows 11 Stand-Alone Benchmark (v3/v4, Level 1 & Level 2), Microsoft Windows 11 24H2/25H2 Security Baseline, ACSC Essential Eight, UK NCSC Device Security Guidance  
**Core Safety Invariant:** Zero breakage to gaming, kernel anti-cheats (Vanguard, EAC, BattlEye, Ricochet, Javelin), Steam/Epic/Riot, Discord, OBS, mod loaders, developer workflows (PowerShell 5.1/7, Python, Node, Git, WSL2), or standard home networking. Every write tweak is 100% reversible and strictly positive value.

---

## 1. Audit of Current `trim` v3.1.0 Security Hygiene Coverage

Inspection of `src\04-Tweaks-Tier1.ps1`, `src\05-Tweaks-Tier2.ps1`, and `src\06-HealthAndAdvisory.ps1` shows that `trim` v3.1.0 already implements several high-value security-adjacent controls, but lacks a dedicated Security Hygiene & Attack-Surface Reduction layer and has zero Security Posture Advisories.

### Already Implemented (Do NOT Duplicate)

| ID | Tier | Current Implementation | Security / Attack-Surface Value |
| :--- | :--- | :--- | :--- |
| `STB-02` | Tier 1 | `HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\DisableWpbtExecution = 1` | Blocks ACPI WPBT OEM firmware binary injection at boot (major supply-chain/rootkit vector). |
| `STB-04` | Tier 1 | `HKLM:\SYSTEM\CurrentControlSet\Control\Remote Assistance\fAllowToGetHelp = 0` | Disables Solicited Remote Assistance (CIS L1 18.9.55.1). |
| `STB-05` | Tier 1 | `HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System\DisableAutomaticRestartSignOn = 1` | Disables ARSO so Windows does not auto-sign-in and cache unlock credentials across Windows Update reboots (CIS L1). |
| `STR-04` | Tier 1 | `HKLM:\SOFTWARE\Policies\Microsoft\Windows\DeliveryOptimization\DODownloadMode = 0` | Eliminates LAN/WAN P2P update sharing attack surface. |
| `PRV-04B` | Tier 1 | `HKLM:\SOFTWARE\Policies\Microsoft\Dsh\DisableWidgetsOnLockScreen = 1` (+ Widgets Board off) | Removes Lock Screen Widgets web-content surface on Win11. |
| `PRV-12` | Tier 1 | `HKCU*\Software\Microsoft\Windows\CurrentVersion\CapabilityAccessManager\ConsentStore\appDiagnostics\Value = 'Deny'` | Denies background UWP app diagnostics via non-locking `ConsentStore` (keeps Win+H intact). |
| `AI-01`..`AI-07` | Tier 1 | Disables Recall, Click to Do, Settings AI Agent, Copilot, Notepad AI, Paint GenAI, and 25H2 AI Agent Connectors (`ConfigureAgentConnectors = 2`) | Eliminates local screen-scraping (Recall) and autonomous agent connector exposure. |
| `EDG-02` | Tier 1 | Edge local GenAI block & telemetry policies | Reduces browser-level local model and telemetry exposure. |
| `HW-PRV-01` | Tier 2A | `AllowFindMyDevice = 0` (stationary non-MDM desktops only) | Reduces background location telemetry without harming laptop theft recovery. |
| `OPT-15` | Tier 2B | `HideFileExt = 0` + `LaunchTo = 1` | Shows file extensions (anti-spoofing) bundled with "Open Explorer to This PC". |
| Health #2 | Post-Flight | Verifies `WinDefend` service is `Running` and `EnableLUA != 0` | Basic anti-regression guard only. |

### Major Security Hygiene Gaps in v3.1.0

1. **Defender PUA Protection** is untouched (frequently OFF by default on Windows 10/11 Home/Pro, allowing bundled adware/PUP installers).
2. **USB / Media AutoRun & AutoPlay** (`NoDriveTypeAutoRun`, `NoAutorun`, `NoAutoplayfornonVolume`) are unhardened.
3. **Legacy Protocol / Credential Attack Surface** is unaddressed: SMBv1 Server, LLMNR multicast poisoning, WDigest cleartext credential caching, and PowerShell v2 downgrade engine (on Win10 / Win11 ≤ 23H2).
4. **Mark-of-the-Web (MotW) Repair** is absent (many third-party "debloaters" set `SaveZoneInformation = 1`, silently stripping download zone protection).
5. **Lock Screen & Clipboard Data Leaks** (`NoLockScreenCamera`, `NoToastApplicationNotificationOnLockScreen`, `AllowCrossDeviceClipboard`) are unaddressed.
6. **UWP App Capabilities**: Only 1 of 9 privacy-sensitive capabilities (`appDiagnostics`) is covered; `userDataTasks` and personal-data capabilities remain open.
7. **Zero Security Posture Advisories**: `06-HealthAndAdvisory.ps1` has 21 hardware/perf advisories (`ADV-01`..`ADV-21`) and **0** advisories for Tamper Protection, SmartScreen, BitLocker/Device Encryption recovery key safety, weakened UAC, Secure Boot/TPM 2.0, LSA Protection, or HVCI.

---

## 2. Recommended Tier 1 (Universal Auto-Apply) Security Hygiene Tweaks

All Tier 1 tweaks follow `trim`'s strict contract: idempotent `Detect`, atomic `Apply`, real `Verify`, 100% `Revert`, OTS-safe `HKCU*` hive resolution, and zero gaming/dev/UX breakage.

### `SEC-01`: Enable Microsoft Defender PUA Protection (Adware / Crapware Blocker)
- **Standard:** Microsoft Security Baseline, ACSC Essential Eight, NCSC
- **Category:** `Security Hygiene` | **Kind:** `Custom` | **Criticality:** `Standard`
- **Predicate:** Skip if `$Env.IsEnterpriseManaged` (let MDM/GPO manage Defender).
- **Detect:**
  - Verify `WinDefend` service is `Running` AND `(Get-MpComputerStatus).AMServiceEnabled -eq $true` AND `(Get-MpComputerStatus).RealTimeProtectionEnabled -eq $true` (safely skips if a 3rd-party AV like Bitdefender, Kaspersky, or Malwarebytes owns Security Center and placed Defender in passive/disabled mode).
  - Read `(Get-MpPreference).PUAProtection` (`0` = Disabled, `1` = Enabled, `2` = AuditMode).
  - `AlreadyOptimal = ($pref.PUAProtection -eq 1)`. Save `Before = [int]$pref.PUAProtection`.
- **Apply:**
  ```powershell
  Set-MpPreference -PUAProtection Enabled -ErrorAction Stop
  ```
- **Verify:**
  ```powershell
  ((Get-MpPreference -ErrorAction Stop).PUAProtection -eq 1)
  ```
- **Revert:**
  ```powershell
  # Note: If Tamper Protection is ON, Windows may block downgrading PUAProtection back to 0 via PS;
  # catch gracefully and log instructions to toggle in Windows Security > App & browser control.
  try { Set-MpPreference -PUAProtection ([byte]$Before) -ErrorAction Stop } catch { Write-WinOptLog "Tamper Protection blocked reverting PUAProtection to $Before; toggle manually in Windows Security." }
  ```
- **Zero-Breakage Proof:** Runs inside the already-active Defender scan engine on installer/download creation; **0% gaming FPS or frame-time impact**. Only blocks Microsoft-classified adware, cryptominers, and bundleware installers (e.g., fake "driver updaters", bundled adware wrappers). Does not block Steam, Epic, Riot, mod loaders, or dev toolchains.

---

### `SEC-02`: Harden AutoRun & Non-Volume AutoPlay Policies
- **Standard:** CIS Benchmark L1 (18.9.8.1, 18.9.8.2, 18.9.8.3), Microsoft Security Baseline
- **Category:** `Security Hygiene` | **Kind:** `Registry` (`New-WinOptRegTweak`)
- **Registry Entries:**
  - `HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Explorer` → `NoDriveTypeAutoRun` (`DWord`) = `255` (`0xFF` — all drive types)
  - `HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Explorer` → `NoAutorun` (`DWord`) = `1` (Do not execute any autorun commands)
  - `HKLM:\SOFTWARE\Policies\Microsoft\Windows\Explorer` → `NoAutoplayfornonVolume` (`DWord`) = `1` (Disallow AutoPlay for MTP phones/cameras)
- **Verify / Revert:** Handled natively by `New-WinOptRegTweak` (`Test-WinOptRegEqual` / `Restore-WinOptRegSnapshot`).
- **Zero-Breakage Proof:** USB flash drives, external NVMe enclosures, SD cards, Android/iPhone MTP connections, audio interfaces, and game controllers mount and function identically in File Explorer. Only silent `autorun.inf` execution and unsolicited AutoPlay popups are blocked.

---

### `SEC-03`: Disable LLMNR Multicast Name Resolution (Anti-Poisoning)
- **Standard:** CIS Benchmark L1 (18.6.4.2), Microsoft Security Baseline
- **Category:** `Security Hygiene` | **Kind:** `Registry` (`New-WinOptRegTweak`)
- **Predicate:** Skip if `$Env.IsEnterpriseManaged`.
- **Registry Entries:**
  - `HKLM:\SOFTWARE\Policies\Microsoft\Windows NT\DNSClient` → `EnableMulticast` (`DWord`) = `0`
- **Verify / Revert:** Native `New-WinOptRegTweak`.
- **Zero-Breakage Proof:** LLMNR is a legacy unencrypted fallback name-resolution broadcast exploited by *Responder* on untrusted Wi-Fi/LANs to steal NTLMv2 hashes. Disabling it does **not** affect standard DNS, mDNS (`.local` / Bonjour / Steam Local Network Game Transfers / AirPrint / Chromecast), UPnP, or multiplayer matchmaking.

---

### `SEC-04`: Disable WDigest Cleartext Credential Caching
- **Standard:** CIS Benchmark L1 (18.4.8), Microsoft Security Baseline
- **Category:** `Security Hygiene` | **Kind:** `Registry` (`New-WinOptRegTweak`)
- **Registry Entries:**
  - `HKLM:\SYSTEM\CurrentControlSet\Control\SecurityProviders\WDigest` → `UseLogonCredential` (`DWord`) = `0`
- **Verify / Revert:** Native `New-WinOptRegTweak`.
- **Zero-Breakage Proof:** Explicitly prevents LSASS from caching plaintext logon passwords in RAM (defense against Mimikatz and infostealers) and repairs systems where legacy tools enabled it. Default-off on Windows 10/11; zero impact on Microsoft Accounts, Windows Hello, PIN, or local logins.

---

### `SEC-05`: Disable SMBv1 Server Protocol (Inbound EternalBlue/Ransomware Surface)
- **Standard:** CIS Benchmark L1 (18.4.6), Microsoft Security Baseline, ACSC Essential Eight
- **Category:** `Security Hygiene` | **Kind:** `Custom` | **Criticality:** `NetworkCritical`
- **Predicate:** Skip if `$Env.IsEnterpriseManaged`.
- **Detect:**
  - Check `(Get-SmbServerConfiguration -ErrorAction SilentlyContinue).EnableSMB1Protocol` AND `HKLM:\SYSTEM\CurrentControlSet\Services\LanmanServer\Parameters\SMB1`.
  - `AlreadyOptimal = ($cfg.EnableSMB1Protocol -eq $false)` (if cmdlet unavailable, fall back to `$snap.Existed -and [int]$snap.Value -eq 0`).
  - `Before = @{ Enabled = [bool]$cfg.EnableSMB1Protocol; Snap = $snap }`.
- **Apply:**
  ```powershell
  Set-SmbServerConfiguration -EnableSMB1Protocol $false -Force -ErrorAction Stop
  ```
- **Verify:**
  ```powershell
  ((Get-SmbServerConfiguration -ErrorAction Stop).EnableSMB1Protocol -eq $false)
  ```
- **Revert:**
  ```powershell
  if ($Before.Enabled) { Set-SmbServerConfiguration -EnableSMB1Protocol $true -Force -ErrorAction SilentlyContinue }
  else { Restore-WinOptRegSnapshot -Snap $Before.Snap }
  ```
- **Zero-Breakage Proof:** Disables only the **inbound SMBv1 Server** on the local PC (does NOT remove SMBv1 Client if a user manually installed it for an ancient 2008 NAS). Modern Windows, macOS, Linux, Synology, TrueNAS, Steam Deck, and phones all use SMBv2/SMBv3. Zero gaming or home LAN impact.

---

### `SEC-06`: Repair Disabled Mark-of-the-Web (MotW) Zone Tagging (Repair-Only)
- **Standard:** Microsoft Security Baseline, CIS Benchmark L1 (Attachment Manager)
- **Category:** `Security Hygiene` | **Kind:** `Custom`
- **Detect:**
  - Read `HKCU*\Software\Microsoft\Windows\CurrentVersion\Policies\Attachments\SaveZoneInformation`.
  - Only flag `AlreadyOptimal = $false` if `$snap.Existed -and [int]$snap.Value -eq 1` (value `1` explicitly *disables* writing `Zone.Identifier` ADS on downloaded files — a notorious damage pattern from unsafe "tweaker" scripts that silently blinds SmartScreen and Office Protected View).
- **Apply:**
  ```powershell
  # Remove the harmful override (restoring Windows default = preserve zone info)
  Remove-ItemProperty -Path $Before.Path -Name 'SaveZoneInformation' -ErrorAction Stop
  ```
- **Verify:**
  ```powershell
  $s = Get-WinOptRegSnapshot -Path (Resolve-WinOptRegPath -Path 'HKCU*\Software\Microsoft\Windows\CurrentVersion\Policies\Attachments' -Env $Env) -Name 'SaveZoneInformation'
  return ((-not $s.Existed) -or ([int]$s.Value -ne 1))
  ```
- **Revert:** `Restore-WinOptRegSnapshot -Snap $Before`.
- **Zero-Breakage Proof:** Repair-only; does nothing on healthy machines. On damaged machines, restores standard Windows download safety without blocking any dev tool or mod.

---

### `SEC-07`: Prevent Lock Screen Camera Access
- **Standard:** CIS Benchmark L1 (18.1.1.1)
- **Category:** `Security Hygiene` | **Kind:** `Registry` (`New-WinOptRegTweak`)
- **Registry Entries:**
  - `HKLM:\SOFTWARE\Policies\Microsoft\Windows\Personalization` → `NoLockScreenCamera` (`DWord`) = `1`
- **Verify / Revert:** Native `New-WinOptRegTweak`.
- **Zero-Breakage Proof:** Blocks launching the Camera app while the workstation is locked. Does **not** affect Windows Hello IR facial login, Discord, OBS, Zoom, Teams, or browser webcams once unlocked.

---

### `SEC-08`: Deny Legacy UWP Tasks Capability (Non-Locking `ConsentStore`)
- **Standard:** Principle of Least Privilege (extends existing `PRV-12` `appDiagnostics` pattern)
- **Category:** `Security Hygiene` | **Kind:** `Registry` (`New-WinOptRegTweak`)
- **Registry Entries:**
  - `HKCU*\Software\Microsoft\Windows\CurrentVersion\CapabilityAccessManager\ConsentStore\userDataTasks` → `Value` (`String`) = `'Deny'`
- **Verify / Revert:** Native `New-WinOptRegTweak`.
- **Zero-Breakage Proof:** Uses `HKCU*` `ConsentStore` (never locks the Windows Settings toggle, unlike `HKLM\...\AppPrivacy`). `userDataTasks` is a legacy UWP Tasks API unused by Win32 apps, browsers, Discord, OBS, games, or modern web-based Microsoft To Do. *(More personal capabilities like `contacts`/`appointments`/`email`/`phoneCallHistory`/`chat` are intentionally placed in Tier 2B `OPT-SEC-02` so Phone Link and legacy Mail/Calendar users are never disrupted.)*

---

### Evaluation: Show File Extensions (`HideFileExt = 0`) — Promote from Tier 2B (`OPT-15`) to Tier 1 (`SEC-09`)?
- **Current state in v3.1.0:** Bundled inside Tier 2B `OPT-15` alongside `LaunchTo = 1` ("Open Explorer to This PC").
- **Security Impact:** **Very High.** Hiding known file extensions is the #1 Windows social-engineering vector for double-extension payloads (`invoice.pdf.exe`, `readme.txt.scr`, `mod_pack.zip.lnk`). Both UK NCSC and ACSC recommend showing file extensions by default.
- **UX Impact:** Strictly positive for developers, gamers/modders, and security-conscious users; zero application breakage; 100% reversible (`HideFileExt = 1`).
- **Recommendation:** **Promote `HideFileExt = 0` to Tier 1 as `SEC-09` ("Show File Extensions in Explorer")**, and keep `LaunchTo = 1` ("Open Explorer to This PC") in Tier 2B `OPT-15`. *(Alternative if strict visual conservatism is preferred: keep `HideFileExt = 0` in Tier 2B and emit an `INFO` advisory when hidden, but promotion to Tier 1 is the stronger security + usability win.)*

---

## 3. Recommended Tier 2A (Gated Auto-Apply) Tweaks

Automatic only when strict OS build, hardware form-factor, and management predicates pass.

### `SEC-2A-01`: Disable Legacy PowerShell 2.0 Engine (Win10 / Win11 ≤ 23H2 Only)
- **Standard:** CIS Benchmark L1, ACSC Essential Eight, Microsoft Security Baseline
- **Predicate:** `$Env.BuildNumber -lt 26100` (Windows 11 24H2/25H2 completely removed PowerShell 2.0 from the OS image in late 2025) AND `(-not $Env.IsEnterpriseManaged)`.
- **Detect:**
  ```powershell
  $feat = Get-WindowsOptionalFeature -Online -FeatureName 'MicrosoftWindowsPowerShellV2Root' -ErrorAction SilentlyContinue
  $enabled = ($null -ne $feat -and $feat.State -eq 'Enabled')
  return @{ AlreadyOptimal = (-not $enabled); Before = @{ Enabled = $enabled }; Reason = if ($enabled) { 'Disable legacy PowerShell 2.0 engine' } else { 'Already disabled or absent' } }
  ```
- **Apply:** `Disable-WindowsOptionalFeature -Online -FeatureName 'MicrosoftWindowsPowerShellV2Root' -NoRestart -ErrorAction Stop | Out-Null`
- **Verify:** `((Get-WindowsOptionalFeature -Online -FeatureName 'MicrosoftWindowsPowerShellV2Root' -ErrorAction SilentlyContinue).State -ne 'Enabled')`
- **Revert:** `if ($Before.Enabled) { Enable-WindowsOptionalFeature -Online -FeatureName 'MicrosoftWindowsPowerShellV2Root' -NoRestart -ErrorAction SilentlyContinue | Out-Null }`
- **Zero-Breakage Proof:** Eliminates the `powershell.exe -Version 2` downgrade attack (which bypasses AMSI and Script Block Logging) on Win10/Win11 22H2–23H2 while auto-skipping 24H2/25H2. Zero impact on PowerShell 5.1, PowerShell 7+, Python, Node, Git, WSL, or games.

### `SEC-2A-02`: Restrict Anonymous SAM & Share Enumeration (Non-Domain Home PCs)
- **Standard:** CIS Benchmark L1 (2.3.10.2, 2.3.10.5), Microsoft Security Baseline
- **Predicate:** `(-not $Env.IsEnterpriseManaged)` (non-domain/non-MDM).
- **Registry Entries (`New-WinOptRegTweak`):**
  - `HKLM:\SYSTEM\CurrentControlSet\Control\Lsa` → `RestrictAnonymousSAM` (`DWord`) = `1`
  - `HKLM:\SYSTEM\CurrentControlSet\Control\Lsa` → `EveryoneIncludesAnonymous` (`DWord`) = `0`
- **Zero-Breakage Proof:** Prevents unauthenticated devices on shared Wi-Fi/LANs from enumerating local Windows usernames or inheriting `Everyone` share permissions. Authenticated local file shares, NAS mounts, and media servers continue working normally.

### `SEC-2A-03`: Hide Lock Screen Toast Notifications on Portable Laptops
- **Standard:** CIS Benchmark L1 (18.9.52.1 / User Notifications)
- **Predicate:** `$Env.IsLaptop` (portable devices exposed to shoulder-surfing in public/offices; stationary home desktops unaffected).
- **Registry Entries (`New-WinOptRegTweak`):**
  - `HKCU*\Software\Policies\Microsoft\Windows\CurrentVersion\PushNotifications` → `NoToastApplicationNotificationOnLockScreen` (`DWord`) = `1`
- **Zero-Breakage Proof:** Prevents 2FA codes, emails, and Discord/Slack DMs from displaying on a locked laptop screen. All notifications still appear normally once unlocked.

---

## 4. Recommended Tier 2B (Opt-In) Tweaks

High-value security hardening with minor UX preferences or edge-case compatibility considerations; applied only via `--opt-in` or GUI selection.

| ID | Name | Exact Implementation | Verify / Revert | Why Opt-In (Tier 2B) |
| :--- | :--- | :--- | :--- | :--- |
| `OPT-SEC-01` | Disable Cross-Device Clipboard Cloud Sync | `HKLM:\SOFTWARE\Policies\Microsoft\Windows\System\AllowCrossDeviceClipboard = 0` (`DWord`) | Native `New-WinOptRegTweak` | CIS L2. Stops copied passwords/API keys from syncing to Microsoft cloud, but some multi-PC users intentionally use Cloud Clipboard. |
| `OPT-SEC-02` | Lock Down Personal-Data UWP Capabilities (Non-Locking) | `HKCU*\Software\Microsoft\Windows\CurrentVersion\CapabilityAccessManager\ConsentStore\<cap>\Value = 'Deny'` for `contacts`, `appointments`, `email`, `phoneCallHistory`, `chat` | Native `New-WinOptRegTweak` | Protects personal PIM data without locking Settings UI. Opt-in so Phone Link or legacy Mail/Calendar users are not disrupted. **Explicitly excludes** `webcam`, `microphone`, `location`, `radios`, and `userAccountInformation`. |
| `OPT-SEC-03` | Enable Defender Network Protection (Block Mode) | `Set-MpPreference -EnableNetworkProtection Enabled` (gated on active Defender, `!IsEnterpriseManaged`) | Verify `(Get-MpPreference).EnableNetworkProtection -eq 1`; Revert to `$Before` | Blocks outbound C2/phishing/malicious IPs system-wide (Chrome, Firefox, curl, scripts). Opt-in because rare indie/mod sites can trigger SmartScreen false positives. |
| `OPT-SEC-04` | Hide Lock Screen Toast Notifications (Desktop) | `HKCU*\Software\Policies\Microsoft\Windows\CurrentVersion\PushNotifications\NoToastApplicationNotificationOnLockScreen = 1` (`DWord`) | Native `New-WinOptRegTweak` | Extends `SEC-2A-03` lock-screen privacy to stationary desktops for users who want it. |
| `OPT-SEC-05` | Enable LSA Protection (`RunAsPPL`) | `HKLM:\SYSTEM\CurrentControlSet\Control\Lsa\RunAsPPL = 1` + `RunAsPPLBoot = 1` (`DWord`, requires reboot) | Native `New-WinOptRegTweak` | CIS L1 credential-theft defense (`lsass.exe` PPL). Opt-in because upgraded machines with ancient unsigned LSA/smartcard plugins can fail to load those plugins. |
| `OPT-SEC-06` | Purge SMBv1 Optional Feature Completely | `Disable-WindowsOptionalFeature -Online -FeatureName 'SMB1Protocol' -NoRestart` | Verify `State -ne 'Enabled'`; Revert via `Enable-WindowsOptionalFeature` | Removes both SMBv1 client and server binaries (reboot required). Opt-in in case a user still accesses a legacy 2000s NAS over SMBv1 client. |

---

## 5. New Zero-Write Security Posture Advisories (`06-HealthAndAdvisory.ps1`)

Continuing sequentially from `ADV-21`, all advisories below are **strictly read-only (zero writes)**, PS 5.1-compatible, and execute in <200 ms total.

| ID | Severity | Check & Detection Logic | Actionable Advisory Message |
| :--- | :--- | :--- | :--- |
| `ADV-22` | `WARN` | **Defender Tamper Protection & Active AV Check:** Query `Get-MpComputerStatus` (`AMServiceEnabled`, `RealTimeProtectionEnabled`, `IsTamperProtected`). If Defender is active (`AMServiceEnabled -eq $true`) and `IsTamperProtected -eq $false`, warn. If `AMServiceEnabled -eq $false`, check `Get-CimInstance -Namespace root\SecurityCenter2 -ClassName AntiVirusProduct` to avoid false-warning users with a 3rd-party AV. | *"Microsoft Defender Tamper Protection is OFF. Re-enable in Windows Security > Virus & threat protection settings to block malware from disabling Defender."* |
| `ADV-23` | `WARN` | **SmartScreen App & File Reputation Status:** Check `HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\SmartScreenEnabled` (`-eq 'Off'`) OR `HKLM:\SOFTWARE\Policies\Microsoft\Windows\System\EnableSmartScreen` (`-eq 0`). | *"Microsoft Defender SmartScreen is disabled. Re-enable in Windows Security > App & browser control to protect against malicious downloads."* |
| `ADV-24` | `WARN` / `INFO` | **BitLocker / Device Encryption Recovery Key Check:** Query `Get-CimInstance -Namespace root\CIMV2\Security\MicrosoftVolumeEncryption -ClassName Win32_EncryptableVolume -Filter "DriveLetter='C:'"` (works on **both Windows Home Device Encryption and Pro BitLocker**, unlike `Get-BitLockerVolume`). Alert if `ProtectionStatus -eq 1` (Encrypted) as a recovery-key backup reminder, or `WARN` if `ConversionStatus -eq 1 -and ProtectionStatus -eq 0` (Encrypted but protection suspended / waiting for activation). | *"BitLocker / Device Encryption is active on C:. Ensure your 48-digit recovery key is backed up (account.microsoft.com/devices/recoverykey) before any BIOS update or hardware swap."* |
| `ADV-25` | `WARN` | **Weakened UAC Elevation Level:** Check `HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System`: `ConsentPromptBehaviorAdmin` (`-eq 0` = silent elevation without prompt) or `PromptOnSecureDesktop` (`-eq 0` = UI-injection exposure). | *"UAC is set to Never Notify (ConsentPromptBehaviorAdmin=0) or Secure Desktop is disabled. Raise UAC to Default in User Account Control Settings."* |
| `ADV-26` | `WARN` | **Secure Boot & TPM 2.0 Readiness (Anti-Cheat + Win11):** Call `Confirm-SecureBootUEFI` (in `try/catch` for legacy BIOS/VMs) and `Get-Tpm` (`TpmPresent`, `TpmReady`) + `Get-CimInstance -Namespace root\CIMV2\Security\MicrosoftTpm -ClassName Win32_Tpm` (`SpecVersion -like '2.0*'`). Gate to bare-metal (`$Env.IsBareMetalX64`). | *"Secure Boot is OFF or TPM 2.0 is not ready. Required by modern kernel anti-cheats (Valorant Vanguard, Battlefield/Javelin, CoD Ricochet) and Windows 11 security."* |
| `ADV-27` | `INFO` | **LSA Protection (`RunAsPPL`) Status:** Check `HKLM:\SYSTEM\CurrentControlSet\Control\Lsa` (`RunAsPPL` in `1,2` or `RunAsPPLBoot -eq 1`). | *"LSA Protection (RunAsPPL) is not enabled. Enable in Windows Security > Device security > Core isolation (or opt into OPT-SEC-05) to block LSASS credential dumping."* |
| `ADV-28` | `INFO` | **VBS / Memory Integrity (HVCI) Posture Awareness:** Query `Get-CimInstance -Namespace root\Microsoft\Windows\DeviceGuard -ClassName Win32_DeviceGuard` (`VirtualizationBasedSecurityStatus -eq 2` and `SecurityServicesRunning -contains 2`). | *"Memory Integrity (HVCI) is OFF. Keep off only if intentionally disabled for legacy drivers or competitive FPS benchmarking; otherwise enable in Core Isolation."* |

---

## 6. Rejected Hardening Tweaks (Too Invasive or Breaks Dev/Gaming UX)

The following CIS/enterprise hardening controls were evaluated and **explicitly rejected** for `trim` v4.0:

| Rejected Tweak | Why Rejected |
| :--- | :--- |
| **Disable Windows Script Host (`WSH\Settings\Enabled = 0`)** | Breaks legacy game installers, OEM driver/motherboard utilities, `.vbs`/`.js` build helpers, and developer automation scripts. |
| **PowerShell Constrained Language Mode (`__PSLockdownPolicy = 4`)** | Breaks `trim` itself, Winget/Scoop/Chocolatey, VS Code integrated terminals, Python `venv\Scripts\Activate.ps1`, Node/npm/pnpm shims, and Git hooks. |
| **Defender ASR Rules in Block Mode** (PSExec/WMI, Untrusted USB, Office Child Process, Obfuscated Scripts) | High false-positive rate on Python/Node/Rust/Go toolchains, game mod loaders (SKSE, BepInEx, Vortex, MO2), ReShade/Special K, and local build scripts; lacks enterprise Defender portal to manage per-hash exclusions. |
| **Forcing `HKLM\...\AppPrivacy` (`Force Deny = 2`)** | Locks the Windows Settings Privacy UI with *"Managed by your organization"*, preventing home users from granting a single app access later. `HKCU*` `ConsentStore` achieves the same goal without locking the UI. |
| **Global NTLM Block (`RestrictSendingNTLMTraffic = 2`) / Mandatory SMB Signing Override** | Breaks local workgroup file sharing, home NAS devices (Synology/TrueNAS/Unraid/router USB shares), and LAN printers on non-domain home networks. |
| **Disabling Print Spooler (`Spooler`)** | Breaks physical printers as well as *Microsoft Print to PDF* and virtual document printers. |
| **Auto-Enabling HVCI / Memory Integrity or Credential Guard** | Can cause BSODs or driver load failures with older signed peripheral drivers (RGB hubs, DACs, capture cards) and carries a measurable FPS tradeoff on older CPUs lacking MBEC. Covered safely as read-only `ADV-28`. |
| **Blocking Office Macros / VBA Globally** | Breaks legitimate user Excel/Word workflows; out of scope for an OS optimizer. |
| **Disabling NetBIOS over TCP/IP Globally or Killing IPv6** | Breaks ISP dual-stack gaming, Xbox Live/Party Chat, and legacy home LAN device discovery. |
| **Auto-Mutating UAC Slider (`ConsentPromptBehaviorAdmin`)** | If a power user deliberately lowered UAC, silently flipping it back violates user intent. Reported safely as `ADV-25` (`WARN`) instead. |
| **Unconditionally Disabling RDP / OpenSSH / WinRM** | Breaks developers and homelab users who intentionally enabled remote access. |

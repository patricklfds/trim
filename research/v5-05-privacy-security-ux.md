# `trim` v5.0 Research Report — Browser Ecosystem, Win11 25H2+ Privacy/AI/Security Hygiene, & Shell UX Polish

**Target OS Scope:** Windows 10 22H2 (19045), Windows 11 24H2 (26100), Windows 11 25H2+ (26200 / 26300), Home & Pro, non-English Windows, PowerShell 5.1 `Set-StrictMode -Version Latest`, OTS-elevation safe (`HKCU*` / `InteractiveSid`), 100% revertible, zero `build.ps1` Gate 1 lint violations.

---

## 1. Gap Audit vs `trim` v4.0.0

### What `trim` v4.0.0 Already Covers (Do NOT Duplicate)
| Domain | Implemented IDs in `trim` v4.0.0 | Notes |
| :--- | :--- | :--- |
| **Edge Policies** | `EDG-01` (Recommended: StartupBoost, BackgroundMode, HubsSidebar, ShoppingAssistant), `EDG-02` (GenAI local model, Rewards, Telemetry, NTP, FirstRun, PDF promos), `EDG-03` (Edge 138+ HistoryAISearch, BuiltInAIAPIs, AlternateErrorPages, PaymentMethodQuery), `EFF-01` (SleepingTabs 15m) | Strong Edge baseline; minor 2025/2026 gap in inline AI writing (`ComposeInlineEnabled`) & cloud tab services (`TabServicesEnabled`). |
| **Chrome & Brave** | `OPT-16` (Recommended: `BackgroundModeEnabled=0`, `MetricsReportingEnabled=0`) | Missing Chrome local GenAI model block (~2–4 GB Gemini Nano) & Privacy Sandbox opt-in; missing Brave Leo AI / Rewards / Wallet / VPN debloat opt-in. |
| **Firefox** | *None* | Complete gap. Mozilla Enterprise Policy Templates (`HKLM\SOFTWARE\Policies\Mozilla\Firefox`) are fully absent. |
| **Discord & Steam** | `ADV-10` (overlay count only), `STR-06` (Steam library WSearch exclusion) | Missing zero-write advisories for Discord Electron HW-accel (`settings.json`) and Steam `steamwebhelper.exe` GPU/RAM bloat. |
| **Win11 24H2/25H2 Privacy & AI** | `PRV-01..20`, `PRV-2A-01..05`, `OPT-PRV-01..07`, `AI-01..08` (Recall, Click to Do, Settings AI Agent, Copilot, Notepad AI, Paint GenAI, 25H2 Agent Connectors `ConfigureAgentConnectors=2`, HKCU mirrors), `TSK-01..03`, `ETW-01`, `SVC-01..03`, `RAM-01` | Comprehensive OS AI & telemetry baseline. Gaps: Phone Link / Start Menu Mobile Companion opt-in (`EnableMmx`, `Start\Companions`), OneDrive KFM backup nag suppression (`KFMBlockOptIn`), and 25H2 Explorer AI Actions awareness. |
| **CIS L1 Security Hygiene** | `SEC-02` (AutoRun/AutoPlay), `SEC-04` (WDigest), `SEC-05` (SMBv1 Server), `SEC-06` (MotW repair), `SEC-07` (Lock Screen Camera), `SEC-08` (UWP userDataTasks), `SEC-2A-02` (RestrictAnonymousSAM, EveryoneIncludesAnonymous), `NET-PRV-01..06`, `OPT-NET-01..03`, `OPT-SEC-02/04/05/PS2`, `ADV-22..42` | Missing CIS L1 PrintNightmare mitigations (`RestrictDriverInstallationToAdministrators=1`, `RegisterSpoolerRemoteRpcEndPoint=2`), CIS L1 LSA/SMB null-session & blank-password/LM-hash baseline (`RestrictNullSessAccess`, `LimitBlankPasswordUse`, `NoLMHash`), and WinRM Basic Auth block (`AllowBasic=0`). |
| **Shell & Explorer UX** | `SHL-01` (FolderType=NotSpecified), `SHL-02` (MenuShowDelay=100), `SHL-04` (TaskbarEndTask=1), `SHL-05` (ShowRecommendations=0), `HW-15` (StartupDelayInMSec=0, WaitForIdleState=0 on SSD), `OPT-14` (VisualFX), `OPT-15` (HideFileExt=0, LaunchTo=1), `OPT-36` (SeparateProcess=1) | Missing zero-tradeoff network-share responsiveness (`NoRemoteRecursiveEvents=1`), plus high-demand Tier 2B opt-ins: Win11 Classic Context Menu, Taskbar declutter (Search icon / Task View / Chat), and Network Folder Thumbnail toggle. |

---

## 2. Recommended Tier 1 (Universal Auto-Apply — Zero Tradeoff)

All 5 Tier 1 additions have **strictly positive (>0) impact**, **zero visible UX tradeoffs**, **zero breakage of Store/WU/Defender/Anti-Cheat/MSA/Hello**, and **100% clean rollback**.

### `SEC-09`: Enforce PrintNightmare Driver Admin-Only Restriction (CIS L1)
* **Why:** Mitigates CVE-2021-34481 / Point-and-Print privilege escalation by requiring admin elevation to install any printer driver. Microsoft made `1` the default in Aug 2021 (KB5005652); this enforces/repairs it against legacy scripts or downgrades. Zero consumer tradeoff.
* **Gate / Predicate:** `$nonEnterprise` (`-not $Env.IsEnterpriseManaged`).
* **Registry:**
  * `HKLM:\SOFTWARE\Policies\Microsoft\Windows NT\Printers\PointAndPrint` -> `RestrictDriverInstallationToAdministrators` (`DWord` = `1`)
* **PowerShell (`New-WinOptRegTweak`):**
  ```powershell
  $tweaks.Add((New-WinOptRegTweak -Id 'SEC-09' -Name 'Enforce Admin-Only Printer Driver Install (CIS L1)' -Category 'Security Hygiene' -Predicate $nonEnterprise -Entries @(
      @{ Path = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows NT\Printers\PointAndPrint'; Name = 'RestrictDriverInstallationToAdministrators'; Type = 'DWord'; Value = 1 }
  )))
  ```
* **Verify / Revert:** Built into `New-WinOptRegTweak` (exact `Test-WinOptRegEqual` + `Restore-WinOptRegSnapshot`).

### `SEC-10`: Enforce CIS L1 LSA & SMB Null-Session / LM-Hash Baseline
* **Why:** Closes three classic CIS L1 authentication/enumeration gaps that third-party scripts or legacy migrations occasionally weaken: blocks anonymous null-session access to named pipes/shares, blocks network logons with blank local passwords, and prevents weak LAN Manager (LM) password hashes from ever being stored. All three are modern Windows defaults — enforcing them has zero breakage of home file sharing, gaming, or MSA.
* **Gate / Predicate:** `$nonEnterprise`.
* **Registry:**
  * `HKLM:\SYSTEM\CurrentControlSet\Services\LanManServer\Parameters` -> `RestrictNullSessAccess` (`DWord` = `1`)
  * `HKLM:\SYSTEM\CurrentControlSet\Control\Lsa` -> `LimitBlankPasswordUse` (`DWord` = `1`)
  * `HKLM:\SYSTEM\CurrentControlSet\Control\Lsa` -> `NoLMHash` (`DWord` = `1`)
* **PowerShell (`New-WinOptRegTweak`):**
  ```powershell
  $tweaks.Add((New-WinOptRegTweak -Id 'SEC-10' -Name 'Enforce CIS L1 Null-Session, Blank-Pass & NoLMHash Baseline' -Category 'Security Hygiene' -Predicate $nonEnterprise -Entries @(
      @{ Path = 'HKLM:\SYSTEM\CurrentControlSet\Services\LanManServer\Parameters'; Name = 'RestrictNullSessAccess'; Type = 'DWord'; Value = 1 },
      @{ Path = 'HKLM:\SYSTEM\CurrentControlSet\Control\Lsa'; Name = 'LimitBlankPasswordUse'; Type = 'DWord'; Value = 1 },
      @{ Path = 'HKLM:\SYSTEM\CurrentControlSet\Control\Lsa'; Name = 'NoLMHash'; Type = 'DWord'; Value = 1 }
  )))
  ```
* **Verify / Revert:** Built into `New-WinOptRegTweak`.

### `SEC-11`: Disable WinRM Cleartext Basic Authentication (CIS L1)
* **Why:** CIS L1 rule preventing WinRM client/service from transmitting credentials in cleartext Basic auth. Preserves Kerberos/Negotiate if WinRM is ever used; zero impact on consumer/gaming systems.
* **Gate / Predicate:** `$nonEnterprise`.
* **Registry:**
  * `HKLM:\SOFTWARE\Policies\Microsoft\Windows\WinRM\Client` -> `AllowBasic` (`DWord` = `0`)
  * `HKLM:\SOFTWARE\Policies\Microsoft\Windows\WinRM\Service` -> `AllowBasic` (`DWord` = `0`)
* **PowerShell (`New-WinOptRegTweak`):**
  ```powershell
  $tweaks.Add((New-WinOptRegTweak -Id 'SEC-11' -Name 'Disable WinRM Cleartext Basic Auth (CIS L1)' -Category 'Security Hygiene' -Predicate $nonEnterprise -Entries @(
      @{ Path = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WinRM\Client'; Name = 'AllowBasic'; Type = 'DWord'; Value = 0 },
      @{ Path = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WinRM\Service'; Name = 'AllowBasic'; Type = 'DWord'; Value = 0 }
  )))
  ```
* **Verify / Revert:** Built into `New-WinOptRegTweak`.

### `EDG-04`: Edge 2025/2026 Inline AI Writing & Cloud Tab Services Off
* **Why:** Extends `EDG-02`/`EDG-03` (which already write mandatory Edge policies) to disable Edge's inline AI text-box rewriting (`ComposeInlineEnabled=0`) and cloud-backed tab suggestion services (`TabServicesEnabled=0`). Zero impact on local tabs, sync, or browsing.
* **Gate / Predicate:** `$null` (universal, identical to `EDG-02`/`EDG-03`).
* **Registry:**
  * `HKLM:\SOFTWARE\Policies\Microsoft\Edge` -> `ComposeInlineEnabled` (`DWord` = `0`)
  * `HKLM:\SOFTWARE\Policies\Microsoft\Edge` -> `TabServicesEnabled` (`DWord` = `0`)
* **PowerShell (`New-WinOptRegTweak`):**
  ```powershell
  $tweaks.Add((New-WinOptRegTweak -Id 'EDG-04' -Name 'Edge Inline AI Compose & Cloud Tab Services Off' -Category 'Edge Policies' -Entries @(
      @{ Path = $edgeMan; Name = 'ComposeInlineEnabled'; Type = 'DWord'; Value = 0 },
      @{ Path = $edgeMan; Name = 'TabServicesEnabled'; Type = 'DWord'; Value = 0 }
  )))
  ```
* **Verify / Revert:** Built into `New-WinOptRegTweak`.

### `SHL-06`: Eliminate Explorer Network Share Recursive Change-Notify Stalls
* **Why:** Stops File Explorer from subscribing to deep recursive SMB Change Notify floods on NAS/network shares, which cause Explorer "Not Responding" hangs, UI flicker, and random auto-scroll-to-top bugs on Win10/11. Zero effect on local drives and zero visual tradeoff.
* **Gate / Predicate:** `$nonEnterprise`.
* **Registry:**
  * `HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Explorer` -> `NoRemoteRecursiveEvents` (`DWord` = `1`)
* **PowerShell (`New-WinOptRegTweak`):**
  ```powershell
  $tweaks.Add((New-WinOptRegTweak -Id 'SHL-06' -Name 'Disable Explorer Remote Recursive Change-Notify Stalls' -Category 'Shell & UX' -Predicate $nonEnterprise -Entries @(
      @{ Path = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Explorer'; Name = 'NoRemoteRecursiveEvents'; Type = 'DWord'; Value = 1 }
  )))
  ```
* **Verify / Revert:** Built into `New-WinOptRegTweak`.

---

## 3. Recommended Tier 2A (Hardware/Context-Gated Auto-Apply — Zero Tradeoff)

### `SEC-2A-03`: Block Inbound Print Spooler Remote RPC (CIS L1 PrintNightmare — Non-Print-Server Only)
* **Why:** Implements CIS L1 mitigation for PrintNightmare (CVE-2021-34527) by instructing Print Spooler to reject inbound remote RPC client connections (`RegisterSpoolerRemoteRpcEndPoint = 2`). Local USB printers and outbound printing *to* Wi-Fi/network printers remain 100% functional.
* **Context Gate (Zero-Tradeoff Guarantee):** Only eligible on non-Enterprise machines that do **not** share any local printer (`Get-Printer | Where-Object { $_.Shared -eq $true }` returns 0 items; if Spooler is stopped/absent, `Get-Printer` is safely skipped and the machine is not sharing printers).
* **Registry:**
  * `HKLM:\SOFTWARE\Policies\Microsoft\Windows NT\Printers` -> `RegisterSpoolerRemoteRpcEndPoint` (`DWord` = `2`)
* **PowerShell (`New-WinOptRegTweak`):**
  ```powershell
  $tweaks.Add((New-WinOptRegTweak -Id 'SEC-2A-03' -Name 'Block Inbound Print Spooler Remote RPC (Non-Shared Printers)' -Category 'Security Hygiene' -Tier 'Tier2A' `
      -Predicate {
          param($Env)
          if ($Env.IsEnterpriseManaged) { return @{ Eligible = $false; Reason = 'Skipped on Domain/MDM' } }
          $sp = if ($Env.PSObject.Properties['Cache'] -and $Env.Cache) { $Env.Cache.Services['Spooler'] } else { Get-Service -Name 'Spooler' -ErrorAction SilentlyContinue }
          if ($sp -and $sp.Status -eq 'Running' -and (Get-Command 'Get-Printer' -ErrorAction SilentlyContinue)) {
              $shared = @(Get-Printer -ErrorAction SilentlyContinue | Where-Object { $_.Shared -eq $true })
              if ($shared.Count -gt 0) { return @{ Eligible = $false; Reason = "Skipped ($($shared.Count) locally shared printer(s) detected)" } }
          }
          return @{ Eligible = $true; Reason = 'OK' }
      } `
      -Entries @(
          @{ Path = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows NT\Printers'; Name = 'RegisterSpoolerRemoteRpcEndPoint'; Type = 'DWord'; Value = 2 }
      )))
  ```
* **Verify / Revert:** Built into `New-WinOptRegTweak` (takes effect cleanly after next reboot or Spooler restart; never disrupts an active print job).

---

## 4. Recommended Tier 2B (Explicit Opt-In Only — Visible UX / Banner / Feature Tradeoffs)

Every tweak below changes visible UI (Taskbar/Context Menu/Browser "Managed by your organization" banner) or disables an intentional user feature (Phone Link, OneDrive KFM wizard, NAS thumbnails), so it **MUST** remain Tier 2B Opt-In.

### `OPT-BRW-01`: Firefox Telemetry, Studies, Pocket, Sponsored Tiles & Generative AI Off
* **Why:** Hardens Mozilla Firefox via official Mozilla Enterprise Policy Templates (`HKLM:\SOFTWARE\Policies\Mozilla\Firefox`) without touching user `prefs.js` or profiles. Disables telemetry, Shield Studies, Pocket, sponsored New Tab tiles/stories, onboarding/feature nags, and built-in Generative AI (sidebar chatbot, AI tab groups, AI link previews).
* **Tradeoff:** Displays *"Your browser is being managed by your organization"* in Firefox Settings and locks those specific features.
* **Predicate:** Firefox installed (`Test-Path "$env:ProgramFiles\Mozilla Firefox\firefox.exe"` or `Test-Path "${env:ProgramFiles(x86)}\Mozilla Firefox\firefox.exe"` or `Test-Path 'HKLM:\SOFTWARE\Mozilla\Mozilla Firefox'`).
* **Registry (`HKLM:\SOFTWARE\Policies\Mozilla\Firefox`):**
  * `DisableTelemetry` (`DWord` = `1`)
  * `DisableFirefoxStudies` (`DWord` = `1`)
  * `DisablePocket` (`DWord` = `1`)
  * `FirefoxHome\SponsoredTopSites` (`DWord` = `0`)
  * `FirefoxHome\SponsoredPocket` (`DWord` = `0`)
  * `FirefoxHome\Pocket` (`DWord` = `0`)
  * `GenerativeAI\Enabled` (`DWord` = `0`)
  * `GenerativeAI\Chatbot` (`DWord` = `0`)
  * `GenerativeAI\LinkPreviews` (`DWord` = `0`)
  * `GenerativeAI\TabGroups` (`DWord` = `0`)
  * `UserMessaging\FeatureRecommendations` (`DWord` = `0`)
  * `UserMessaging\SkipOnboarding` (`DWord` = `1`)
* **Verify / Revert:** Standard `Test-WinOptRegEqual` on all values; **Revert** restores snapshots AND prunes empty `FirefoxHome`, `GenerativeAI`, `UserMessaging`, and `Firefox` policy subkeys if they did not exist beforehand (cleanly removing the "Managed" banner!).

### `OPT-BRW-02`: Chrome Local GenAI Model Block & Privacy Sandbox Off
* **Why:** Prevents Google Chrome from silently downloading multi-gigabyte on-device Gemini Nano weights (`GenAILocalFoundationalModelSettings=1`) and disables Chrome Privacy Sandbox ad-tracking APIs (`PrivacySandboxPromptEnabled=0`, `PrivacySandboxAdMeasurementEnabled=0`, `PrivacySandboxSiteEnabledAdsEnabled=0`).
* **Tradeoff:** Mandatory `HKLM:\SOFTWARE\Policies\Google\Chrome` keys display the *"Managed by your organization"* banner in Chrome.
* **Predicate:** Chrome installed (`Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\App Paths\chrome.exe'` or `Test-Path 'HKCU:\Software\Google\Chrome'`).
* **Registry (`HKLM:\SOFTWARE\Policies\Google\Chrome`):**
  * `GenAILocalFoundationalModelSettings` (`DWord` = `1`)
  * `PrivacySandboxPromptEnabled` (`DWord` = `0`)
  * `PrivacySandboxAdMeasurementEnabled` (`DWord` = `0`)
  * `PrivacySandboxSiteEnabledAdsEnabled` (`DWord` = `0`)
* **Verify / Revert:** Exact snapshot restore + prune empty policy key if newly created.

### `OPT-BRW-03`: Brave Debloat (Disable Leo AI, Rewards, Crypto Wallet & VPN)
* **Why:** Uses Brave's official enterprise policies to cleanly remove Brave Leo AI, Brave Rewards/ads, Web3 Crypto Wallet, and Brave VPN buttons/services from memory and UI.
* **Tradeoff:** Mandatory `HKLM:\SOFTWARE\Policies\BraveSoftware\Brave` keys display *"Managed by your organization"* and hide those features.
* **Predicate:** Brave installed (`Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\App Paths\brave.exe'` or `Test-Path "$env:ProgramFiles\BraveSoftware\Brave-Browser\Application\brave.exe"`).
* **Registry (`HKLM:\SOFTWARE\Policies\BraveSoftware\Brave`):**
  * `BraveAIChatEnabled` (`DWord` = `0`)
  * `BraveRewardsDisabled` (`DWord` = `1`)
  * `BraveWalletDisabled` (`DWord` = `1`)
  * `BraveVPNDisabled` (`DWord` = `1`)
* **Verify / Revert:** Exact snapshot restore + prune empty policy key if newly created.

### `OPT-PRV-08`: Disable Phone Link & Start Menu Mobile Device Companion
* **Why:** Disables Windows Phone Link / Mobile Device integration (`EnableMmx=0`) and hides the Win11 24H2/25H2 Start Menu phone companion sidebar (`IsEnabled=0`) for users who do not link a smartphone to Windows.
* **Tradeoff:** Disables Phone Link app pairing and Start Menu phone sidebar.
* **Predicate:** `$nonEnterprise2`.
* **Registry:**
  * `HKLM:\SOFTWARE\Policies\Microsoft\Windows\System` -> `EnableMmx` (`DWord` = `0`)
  * `HKCU*\Software\Microsoft\Windows\CurrentVersion\Start\Companions\Microsoft.YourPhone_8wekyb3d8bbwe` -> `IsEnabled` (`DWord` = `0`)
* **Verify / Revert:** Built into `New-WinOptRegTweak`.

### `OPT-PRV-09`: Block OneDrive "Back Up Your Folders" (KFM) Opt-In Nags
* **Why:** Uses Microsoft's official OneDrive policy `KFMBlockOptIn=1` to stop OneDrive / Windows Backup from nagging users to redirect Desktop, Documents, and Pictures into OneDrive, **without** breaking existing OneDrive file sync.
* **Tradeoff:** Blocks the OneDrive Known Folder Move opt-in wizard until reverted.
* **Predicate:** `$nonEnterprise2`.
* **Registry:**
  * `HKLM:\SOFTWARE\Policies\Microsoft\OneDrive` -> `KFMBlockOptIn` (`DWord` = `1`)
* **Verify / Revert:** Built into `New-WinOptRegTweak`.

### `OPT-UX-01`: Restore Classic Windows 10 Right-Click Context Menu (Win11)
* **Why:** Bypasses Win11's sluggish XAML "Show more options" wrapper so right-clicking files/folders opens the full classic context menu immediately.
* **Tradeoff:** Visible shell UI change (replaces modern Win11 context menu).
* **Predicate:** `$Env.IsWin11`.
* **Registry:**
  * `HKCU*\Software\Classes\CLSID\{86ca1aa0-34aa-4e8b-a509-50c905bae2a2}\InprocServer32` -> `(default)` (`String` = `""`)
* **Implementation Note:** Must use `Kind = 'Custom'` so `Revert` deletes `{86ca1aa0-34aa-4e8b-a509-50c905bae2a2}` recursively if it did not exist beforehand (leaving an empty `InprocServer32` key keeps the classic menu active!). Takes effect on Explorer restart or sign-out.

### `OPT-UX-02`: Clean Win11 Taskbar Clutter (Search Icon Only, Hide Task View & Legacy Chat)
* **Why:** Replaces the bulky Win11 Search box with a compact Search icon (`2`), hides the Task View button (`0`), and hides the legacy Win11 22H2 Chat button (`0`). Keyboard shortcuts (`Win+S`, `Win+Tab`) remain 100% functional.
* **Tradeoff:** Visible Taskbar layout change.
* **Predicate:** `$Env.IsWin11`.
* **Registry:**
  * `HKCU*\Software\Microsoft\Windows\CurrentVersion\Search` -> `SearchboxTaskbarMode` (`DWord` = `2`)
  * `HKCU*\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced` -> `ShowTaskViewButton` (`DWord` = `0`)
  * `HKCU*\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced` -> `TaskbarMn` (`DWord` = `0`) *(only when `$Env.BuildNumber -lt 26100`)*
* **Verify / Revert:** Built into `New-WinOptRegTweak`.

### `OPT-UX-03`: Disable File Explorer Thumbnails on Network/NAS Folders
* **Why:** Prevents Explorer from downloading full media files over SMB/NAS links just to render thumbnails, drastically accelerating browsing of remote photo/video shares while keeping local drive thumbnails 100% intact.
* **Tradeoff:** Visible UX tradeoff (shows generic file icons on network shares).
* **Predicate:** `$null`.
* **Registry:**
  * `HKCU*\Software\Microsoft\Windows\CurrentVersion\Policies\Explorer` -> `DisableThumbnailsOnNetworkFolders` (`DWord` = `1`)
* **Verify / Revert:** Built into `New-WinOptRegTweak`.

---

## 5. New Zero-Write Advisories (`ADV-43..ADV-46`)

All 4 advisories are strictly **read-only** (`Get-WinOptAdvisories` in `src/06-HealthAndAdvisory.ps1`), PS 5.1 StrictMode safe, and OTS-profile aware.

### `ADV-43`: Discord Hardware Acceleration & Electron GPU Contention
* **Detection:** Resolve interactive user profile via `ProfileList\$($Env.InteractiveSid)\ProfileImagePath`, check `%APPDATA%\discord\settings.json` (if `<1 MB`), parse JSON (`ENABLE_HARDWARE_ACCELERATION`), and check if `Discord` is running alongside a discrete GPU.
* **Advisory (`INFO`):** If `ENABLE_HARDWARE_ACCELERATION` is `false`, note higher CPU usage during voice/video; if `true` AND user has recent TDR/overlay warnings (`ADV-10`/`ADV-19`), advise toggling **Discord > Settings > Advanced > Hardware Acceleration** off to isolate GPU frame-time spikes. Never mutates `settings.json`.

### `ADV-44`: Steam `steamwebhelper.exe` High RAM / GPU Web-View Advisory
* **Detection:** Check `HKCU*\Software\Valve\Steam` (`GPUAccelWebViewsV3` / `H264HWAccel`) and sum `WorkingSet64` of running `steamwebhelper` processes.
* **Advisory (`INFO`):** Trigger when `steamwebhelper` exceeds `600 MB` RAM (or `GPUAccelWebViewsV3 = 1` with `ADV-10` overlay conflict). Advise enabling **Steam > Settings > Library > Low Performance Mode** and toggling **Interface > Enable GPU accelerated rendering in web views** if experiencing in-game stutter.

### `ADV-45`: Browser Ecosystem Privacy & GenAI Bloat Audit (Firefox / Chrome / Brave)
* **Detection:** Check for installed Firefox, Chrome, and Brave whose corresponding `HKLM:\SOFTWARE\Policies\...` keys are absent (`DisableTelemetry`, `GenAILocalFoundationalModelSettings`, `BraveAIChatEnabled`).
* **Advisory (`INFO`):** Emit a single consolidated message listing detected unmanaged browsers and their matching opt-in flags (`-OptIn OPT-BRW-01` Firefox, `OPT-BRW-02` Chrome GenAI/Privacy Sandbox, `OPT-BRW-03` Brave Leo/Crypto/VPN), explicitly noting that browser policies display a *"Managed by your organization"* notice.

### `ADV-46`: Win11 25H2+ Explorer AI Actions & OneDrive KFM Nag Guidance
* **Detection:** On Win11 Build >= 26200, check if `OPT-PRV-09` (`KFMBlockOptIn`) is unset and OneDrive is installed.
* **Advisory (`INFO`):** Note that Win11 25H2 File Explorer "AI Actions" can be natively toggled off in **Settings > Apps > Actions** without registry hacks, and mention `-OptIn OPT-PRV-09` to silence OneDrive "Back up your folders" prompts.

---

## 6. Rejected Myths & Hazards (Do NOT Implement)

| Candidate | Verdict | Reason for Rejection |
| :--- | :--- | :--- |
| **`EnableCertPaddingCheck = 1`** (CVE-2013-3900) | **REJECTED (Hazard)** | Breaks legacy `.msi`/`.exe` installers, older games, and some anti-cheat/DRM wrappers that append trailing metadata after Authenticode signatures. Violates `trim`'s zero-anti-cheat/gaming-breakage bar. |
| **Auto-applying Firefox/Chrome/Brave mandatory policies in Tier 1** | **REJECTED for Tier 1** | Triggers the visible *"Your browser is being managed by your organization"* banner in browser settings/menus. Must be Tier 2B Opt-In only. |
| **`RemoveDefaultMicrosoftStorePackages` (Win11 25H2 GPO)** | **REJECTED** | Enterprise & Education editions only; silently ignored on Windows 11 Home and Pro. `trim`'s `New-WinOptAppxTweak` works across all editions. |
| **`DisableFileSyncNGSC = 1` (Nuke OneDrive)** | **REJECTED (Hard Tradeoff)** | Hard-breaks OneDrive sync and Microsoft 365 AutoSave for users who rely on cloud storage. Replaced by safe `OPT-PRV-09` (`KFMBlockOptIn=1`). |
| **`EnableCdp = 0` (Kill Connected Devices Platform)** | **REJECTED (Hazard)** | Breaks Nearby Sharing, Phone Link, and Win11 25H2 cross-device passkey synchronization. Replaced by targeted `OPT-PRV-08` (`EnableMmx=0`). |
| **CBS / TrustedInstaller AI Package Stripping (`RemoveWindowsAI` / `WinSlop`)** | **REJECTED (Hazard)** | Non-revertible, corrupts servicing store (`sfc` / `DISM`), and risks breaking Windows Update cumulative patches. |
| **Direct Mutation of Discord `settings.json` / Steam `local.vdf`** | **REJECTED** | Overwritten by running clients or requires fragile read-only file-locking. Handled cleanly via Zero-Write Advisories (`ADV-43`, `ADV-44`). |
| **`LmCompatibilityLevel = 5` in Tier 1** | **REJECTED for Tier 1** | Can break older consumer NAS appliances/routers requiring NTLMv1 fallback. |
| **`NoResolveTrack=1` / `NoResolveSearch=1` / `LinkResolveIgnoreLinkInfo=1`** | **REJECTED (Tradeoff)** | Breaks automatic shortcut repair when moved executables/documents are launched from Desktop/Start Menu. |
| **Explorer `DisableThumbnailsOnNetworkFolders=1` in Tier 1** | **REJECTED for Tier 1** | Visible UX change on NAS photo/video shares; placed in Tier 2B (`OPT-UX-03`). |

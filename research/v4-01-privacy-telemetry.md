# `trim` v4.0 Research Report: Privacy & Telemetry (Windows 10 22H2 / Windows 11 24H2 & 25H2)

> **Scope:** Cutting-edge 2025/2026 privacy, telemetry, and AI-governance hardening for `trim` v4.0.
> **Hard Safety Invariants:** Zero breakage of Windows Update, Microsoft Defender, VBS/HVCI, Microsoft Store, Xbox / Game Bar, Microsoft Account sign-in, Windows Hello, Anti-Cheat (Vanguard / EAC / BattlEye), Printing, Bluetooth, or Wi-Fi. Every registry/task/service/env-var tweak is 100% reversible via `trim`'s snapshot/rollback engine and provides strictly positive value (> 0) on Windows 10 22H2 and Windows 11 24H2/25H2.

---

## 1. Audit of Current `trim` v3.1.0 Privacy Coverage

### 1.1 Existing Coverage Inventory (Do Not Duplicate)
Inspected from `src/04-Tweaks-Tier1.ps1`, `src/05-Tweaks-Tier2.ps1`, `src/00-Header.ps1`, and `src/06-HealthAndAdvisory.ps1`:

| Area | Implemented in v3.1.0 |
| :--- | :--- |
| **Core Telemetry & Ads** | `PRV-01` (`AllowTelemetry` = 0 Ent / 1 Home+Pro), `PRV-02` (`CloudContent`: `DisableWindowsConsumerFeatures`, `DisableSoftLanding`, `DisableConsumerAccountStateContent`), `PRV-03` (Start/Search web/Bing/Cloud/Location/MSA cloud search), `PRV-04` (Win10 Meet Now/Feeds), `PRV-04B` (Win11 Widgets/LockScreen Widgets/WidgetsBoard), `PRV-05` (Start Iris/Account/TrackProgs/SyncProvider), `PRV-06` (ContentDeliveryManager 14 values + Scoobe + Suggested toast), `PRV-07` (SIUF + Feedback Notifications + `WER\Disabled=1`), `PRV-08` (Activity Feed/Publish/Upload + HKCU `AdvertisingInfo\Enabled=0` + HKCU `TailoredExperiencesWithDiagnosticDataEnabled=0`), `PRV-09` (Ink/Typing/Contacts/TIPC), `PRV-10` (Share Sheet Promo), `PRV-11` (OOBE Privacy + CloudOptimized + ThirdPartySuggestions), `PRV-12` (ConsentStore `appDiagnostics=Deny`), `PRV-13` (Visual Studio Telemetry if installed). |
| **Win11 24H2/25H2 AI** | `AI-01` (Recall: `DisableAIDataAnalysis=1`, `AllowRecallEnablement=0`, `AllowRecallExport=0`), `AI-02` (`DisableClickToDo=1`), `AI-03` (`DisableSettingsAgent=1`), `AI-04` (Copilot HKLM+HKCU `TurnOffWindowsCopilot=1`), `AI-05` (Notepad `DisableAIFeatures=1`), `AI-06` (Paint `DisableCocreator/GenerativeFill/ImageCreator/GenerativeErase=1`), `AI-07` (`ConfigureAgentConnectors=2`), `RAM-01` (WebExperience + Edge GameAssist background RAM block). |
| **Browser Policies** | `EDG-01` (Edge Recommended: StartupBoost, BackgroundMode, HubsSidebar, ShoppingAssistant), `EDG-02` (Edge Mandatory: `GenAILocalFoundationalModelSettings=1`, FirstRun, AutoImport, PersonalizationReporting, DiagnosticData=1, Recommendations, Spotlight, NTP Content, DefaultBrowser, UserFeedback, AIGenThemes, PDFDefaultRecs, AddressBarTrending, Rewards), `OPT-16` (Chrome & Brave Recommended Background/Metrics). |
| **Tasks, ETW & Services** | `TSK-01` (11 core tasks: Appraiser, StartupAppTask, Consolidator, UsbCeip, DmClient/Scenario, DiskDiagnostic, WER QueueReporting, MapsToast/Update, Power Efficiency AnalyzeSystem), `TSK-02` (14 additional 24H2/25H2 tasks: DiskFootprint, Diagnosis Scheduled/Troubleshooting, SustainabilityTelemetry, PerformanceTrace toasts, WinSAT, NetTrace, Sqm-Tasks, Device/Device User, Flighting UsageData, MareBackup), `ETW-01` (SQMLogger, Telemetry, AutoLogger-Diagtrack-Listener, DiagLog), `SVC-01` (Disable RetailDemo, MapsBroker, DiagTrack, dmwappushservice), `SVC-02` (Manual: TrkWks, WerSvc, lfsvc, wisvc), `SVC-03` (Manual: whesvc, WSAIFabricSvc, InventorySvc). |
| **Hardware & AppX** | `GPU-07` (NVIDIA `NvTmRep*`/`NvTmMon*` tasks + `NvTelemetryContainer`), `HW-PRV-01` (Find My Device off on stationary non-MDM desktops), `APP-01..11` (8 safe consumer bloat stubs; hard allowlist in `00-Header.ps1` protects Store, Defender, Xbox/Game Bar, Codecs, WebExperience, Edge, GetHelp). |
| **Privacy Advisories** | **None.** `06-HealthAndAdvisory.ps1` has 21 hardware/stability advisories (`ADV-01..21`) and **0** privacy/telemetry advisories. |

### 1.2 Gaps Identified for `trim` v4.0
1. **CIS Windows 11 L1 / Enterprise Policy Gaps:**
   - `PRV-08` only sets HKCU `AdvertisingInfo\Enabled=0` and HKCU `TailoredExperiencesWithDiagnosticDataEnabled=0`, missing the machine-level Group Policy overrides (`HKLM\...\AdvertisingInfo\DisabledByGroupPolicy=1` and `HKLM\...\CloudContent\DisableTailoredExperiencesWithDiagnosticData=1`) that prevent per-user/OS resets.
   - `DataCollection` lacks CIS L1 hardening keys: `LimitDiagnosticLogCollection=1`, `LimitDumpCollection=1`, `AllowDeviceNameInTelemetry=0`, and `MaxTelemetryAllowed`.
   - `AppCompat` (`AITEnable=0`, `DisableInventory=1`) and `SQMClient` (`CEIPEnable=0`) policies are missing.
   - `HandwritingErrorReports` & `TabletPC` data sharing policies are missing.
   - `WER` has `Disabled=1` (`PRV-07`), but lacks `DontSendAdditionalData=1` and `LoggingDisabled=1`.
   - `CloudContent` lacks Spotlight-in-Settings, Welcome Experience, and Action Center Spotlight suppression (`DisableWindowsSpotlightOnSettings`, `DisableWindowsSpotlightWindowsWelcomeExperience`, `DisableWindowsSpotlightOnActionCenter`).
   - `HttpAcceptLanguageOptOut=1` (browser/OS language list fingerprinting) and `AllowExperimentation=0` (A/B feature flighting telemetry) are missing.
2. **2025/2026 Edge & Windows 11 24H2/25H2 AI Gaps:**
   - Edge >= 138 introduced `EdgeHistoryAISearchEnabled` and `BuiltInAIAPIsEnabled` (LanguageModel/Summarization/Writer/Rewriter web APIs), plus privacy leaks via `AlternateErrorPagesEnabled` and `PaymentMethodQueryEnabled`.
   - `AI-01`/`AI-02` only write `HKLM\...\WindowsAI`; Microsoft's `WindowsAI` Policy CSP also evaluates `HKCU\Software\Policies\Microsoft\Windows\WindowsAI` for `DisableClickToDo` and `DisableAIDataAnalysis`.
3. **Remaining Safe Telemetry Scheduled Tasks:**
   - 5 well-documented CEIP/AppCompat/SQM tasks are still enabled on clean 24H2/25H2 installs: `ProgramDataUpdater`, `AitAgent`, `KernelCeipTask`, `Autochk\Proxy`, and `Bluetooth\BthSQM`.
4. **App-Level & Vendor Telemetry Gaps (Tier 2A):**
   - **AMD:** No AMD User Experience Program (`AUEPLauncher` / `AUEPDU`) telemetry disablement (only NVIDIA has `GPU-07`).
   - **Intel:** No Intel Computing Improvement Program / `IntelSURQC*` / `IntelSoftwareAssetManagerService` telemetry disablement.
   - **NVIDIA:** Missing `OptInOrOutPreference=0` for NVIDIA Control Panel telemetry opt-in flag.
   - **Microsoft 365 / Office:** No gated Office telemetry policy (`SendTelemetry=3`, `QMEnable=0`, `SendCustomerData=0`).
   - **Developer CLIs:** No gated machine-level opt-out env vars (`DOTNET_CLI_TELEMETRY_OPTOUT`, `POWERSHELL_TELEMETRY_OPTOUT`, `DO_NOT_TRACK`).
5. **UX-Visible Privacy Opt-Ins (Tier 2B):**
   - No opt-ins for Cross-Device Cloud Clipboard Sync, Full Windows Spotlight off, SettingSync off, Location Services off, strict offline Office Connected Experiences, Online Speech/Voice Typing off, or optional removal of standalone `Microsoft.Copilot` / `Clipchamp.Clipchamp`.
6. **Zero-Write Privacy Advisories:**
   - Completely absent from `06-HealthAndAdvisory.ps1`.

---

## 2. Recommended Tier 1 (Universal Auto-Apply) New Privacy Tweaks

All Tier 1 tweaks below use `New-WinOptRegTweak` (or standard `ScheduledTask` pattern), snapshot prior values before writing, verify exact post-write state, and restore exact prior values (or delete newly created values) on `-Revert`.

### `PRV-14` — Enforce Machine-Wide Advertising ID & Tailored Experiences Policies (CIS L1)
- **Registry Entries:**
  - `HKLM:\SOFTWARE\Policies\Microsoft\Windows\AdvertisingInfo` | `DisabledByGroupPolicy` | `DWord` | `1`
  - `HKLM:\SOFTWARE\Policies\Microsoft\Windows\CloudContent` | `DisableTailoredExperiencesWithDiagnosticData` | `DWord` | `1`
- **Predicate:** `$null` (universal Win10 22H2 / Win11 24H2 / 25H2)
- **Verify:** Both `DWord` values equal `1` via `Test-WinOptRegEqual`.
- **Revert:** `Restore-WinOptRegSnapshot` for both entries.
- **Why 100% Safe:** Official CIS Windows 11 Benchmark L1 policies (`User Profiles` & `CloudContent.admx`). Machine-scope enforcement of settings `PRV-08` already toggles at HKCU; prevents Windows feature updates from re-enabling Ad ID or tailored diagnostic offers. Zero impact on Store, MSA, Xbox, or Defender.

### `PRV-15` — CIS DataCollection Hardening (Log/Dump Limits & Device Name Stripping)
- **Registry Entries:**
  - `HKLM:\SOFTWARE\Policies\Microsoft\Windows\DataCollection` | `LimitDiagnosticLogCollection` | `DWord` | `1`
  - `HKLM:\SOFTWARE\Policies\Microsoft\Windows\DataCollection` | `LimitDumpCollection` | `DWord` | `1`
  - `HKLM:\SOFTWARE\Policies\Microsoft\Windows\DataCollection` | `AllowDeviceNameInTelemetry` | `DWord` | `0`
  - `HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\DataCollection` | `MaxTelemetryAllowed` | `DWord` | `0` (if `$Env.IsEnterprise`) else `1`
- **Predicate:** `if ($Env.IsInsider) { Eligible = $false; Reason = 'Skipped on Windows Insider build' } else { Eligible = $true }`
- **Verify:** All 4 `DWord` values match expected targets (`1, 1, 0, 0|1`).
- **Revert:** `Restore-WinOptRegSnapshot` for all 4 entries.
- **Why 100% Safe:** Official `DataCollection.admx` / CIS L1 policies. Caps diagnostic log/dump uploads to minimal triage data and strips hostname from outbound telemetry packets. Respects Insider builds (gated out) and Home/Pro minimum floor (`1`), keeping Windows Update and Defender completely intact. *(Note: Intentionally omits `DisableOneSettingsDownloads`, which can interfere with WU/Autopatch metadata.)*

### `PRV-16` — Disable AppCompat Inventory Collector, AIT & CEIP Policies
- **Registry Entries:**
  - `HKLM:\SOFTWARE\Policies\Microsoft\Windows\AppCompat` | `AITEnable` | `DWord` | `0`
  - `HKLM:\SOFTWARE\Policies\Microsoft\Windows\AppCompat` | `DisableInventory` | `DWord` | `1`
  - `HKLM:\SOFTWARE\Policies\Microsoft\SQMClient\Windows` | `CEIPEnable` | `DWord` | `0`
- **Predicate:** `$null`
- **Verify:** `AITEnable -eq 0`, `DisableInventory -eq 1`, `CEIPEnable -eq 0`.
- **Revert:** `Restore-WinOptRegSnapshot` for all 3 entries.
- **Why 100% Safe:** Stops Application Impact Telemetry (`AIT`) and the Inventory Collector (which enumerates installed apps/drivers for Microsoft) and disables legacy CEIP/SQM telemetry. **Crucially does NOT set `DisablePCA=1`**, preserving Program Compatibility Assistant for legacy installers and games.

### `PRV-17` — Disable Handwriting Error Reporting & Data Sharing Policies
- **Registry Entries:**
  - `HKLM:\SOFTWARE\Policies\Microsoft\Windows\HandwritingErrorReports` | `PreventHandwritingErrorReports` | `DWord` | `1`
  - `HKLM:\SOFTWARE\Policies\Microsoft\Windows\TabletPC` | `PreventHandwritingDataSharing` | `DWord` | `1`
- **Predicate:** `$null`
- **Verify:** Both `DWord` values equal `1`.
- **Revert:** `Restore-WinOptRegSnapshot` for both entries.
- **Why 100% Safe:** Official Internet Communication Management policies. Stops pen/stylus/touch handwriting samples and error reports from being uploaded to Microsoft without affecting touchscreens, Surface Pen, Wacom tablets, or on-screen keyboards.

### `PRV-18` — Harden Windows Error Reporting (No Additional Data / No Local WER Logging)
- **Registry Entries:**
  - `HKLM:\SOFTWARE\Policies\Microsoft\Windows\Windows Error Reporting` | `DontSendAdditionalData` | `DWord` | `1`
  - `HKLM:\SOFTWARE\Policies\Microsoft\Windows\Windows Error Reporting` | `LoggingDisabled` | `DWord` | `1`
- **Predicate:** `$null`
- **Verify:** Both `DWord` values equal `1`.
- **Revert:** `Restore-WinOptRegSnapshot` for both entries.
- **Why 100% Safe:** Complements `PRV-07` (`Disabled=1`). Ensures that even if an app or OS component invokes WER directly, no supplementary memory/file attachments are uploaded and no redundant WER log files are written. Local BSOD minidumps (`CrashControl`) and Event Viewer crash logs remain 100% functional.

### `PRV-19` — Disable Spotlight Ads in Settings, Welcome Experience & Action Center
- **Registry Entries:**
  - `HKLM:\SOFTWARE\Policies\Microsoft\Windows\CloudContent` | `DisableWindowsSpotlightOnSettings` | `DWord` | `1`
  - `HKLM:\SOFTWARE\Policies\Microsoft\Windows\CloudContent` | `DisableWindowsSpotlightWindowsWelcomeExperience` | `DWord` | `1`
  - `HKLM:\SOFTWARE\Policies\Microsoft\Windows\CloudContent` | `DisableWindowsSpotlightOnActionCenter` | `DWord` | `1`
- **Predicate:** `$null`
- **Verify:** All 3 `DWord` values equal `1`.
- **Revert:** `Restore-WinOptRegSnapshot` for all 3 entries.
- **Why 100% Safe:** Official `CloudContent.admx` policies. Removes cloud-fetched Spotlight promos from Settings, post-update Edge welcome popups, and Action Center while **preserving** Lock Screen / Desktop Spotlight wallpapers for users who like them (full Spotlight disablement is in Tier 2B `OPT-PRV-02`).

### `PRV-20` — Opt Out of Website Language List Fingerprinting
- **Registry Entries:**
  - `HKCU*\Control Panel\International\User Profile` | `HttpAcceptLanguageOptOut` | `DWord` | `1`
- **Predicate:** `$null`
- **Verify:** `HttpAcceptLanguageOptOut -eq 1`.
- **Revert:** `Restore-WinOptRegSnapshot`.
- **Why 100% Safe:** Direct equivalent of *Settings > Privacy & security > General > Let websites show locally relevant content by accessing my language list = Off*. Reduces browser/OS fingerprinting surface with zero functional breakage; users' OS display language and keyboard layouts are unaffected.

### `PRV-21` — Disable Windows A/B Feature Experimentation Telemetry
- **Registry Entries:**
  - `HKLM:\SOFTWARE\Microsoft\PolicyManager\default\System\AllowExperimentation` | `value` | `DWord` | `0`
- **Predicate:** `if ($Env.IsInsider -or $Env.IsEnterpriseManaged) { Eligible = $false; Reason = 'Skipped on Insider or MDM-managed devices' } else { Eligible = $true }`
- **Verify:** `value -eq 0`.
- **Revert:** `Restore-WinOptRegSnapshot`.
- **Why 100% Safe:** Official Windows System Policy CSP (`AllowExperimentation`). Stops Microsoft from enrolling consumer PCs in silent A/B UI/feature experiments and collecting comparative telemetry. Gated off on Insider and MDM-managed machines.

### `EDG-03` — Microsoft Edge 2025/2026 AI APIs & Privacy Leak Policies
- **Registry Entries:**
  - `HKLM:\SOFTWARE\Policies\Microsoft\Edge` | `EdgeHistoryAISearchEnabled` | `DWord` | `0`
  - `HKLM:\SOFTWARE\Policies\Microsoft\Edge` | `BuiltInAIAPIsEnabled` | `DWord` | `0`
  - `HKLM:\SOFTWARE\Policies\Microsoft\Edge` | `AlternateErrorPagesEnabled` | `DWord` | `0`
  - `HKLM:\SOFTWARE\Policies\Microsoft\Edge` | `PaymentMethodQueryEnabled` | `DWord` | `0`
- **Predicate:** `$null`
- **Verify:** All 4 `DWord` values equal `0`.
- **Revert:** `Restore-WinOptRegSnapshot` for all 4 entries.
- **Why 100% Safe:** All 4 policies are verified active (non-deprecated) on Microsoft Learn for Edge 138+ (2025/2026). Disables AI semantic indexing of browsing history, blocks websites from invoking Edge's built-in on-device AI APIs (`LanguageModel`, `Summarization`, `Writer`, `Rewriter`), stops mistyped URLs/DNS errors from being sent to Bing, and blocks websites from probing saved payment methods via `PaymentRequest.canMakePayment`. Zero impact on normal browsing, extensions, DRM, or Edge updates.

### `AI-08` — Mirror Click to Do & Recall Disablement to User Policy Scope (24H2/25H2)
- **Registry Entries:**
  - `HKCU*\Software\Policies\Microsoft\Windows\WindowsAI` | `DisableClickToDo` | `DWord` | `1`
  - `HKCU*\Software\Policies\Microsoft\Windows\WindowsAI` | `DisableAIDataAnalysis` | `DWord` | `1`
- **Predicate:** `if ($Env.BuildNumber -ge 26100) { Eligible = $true } else { Eligible = $false; Reason = 'Requires Win11 24H2+ (Build >= 26100)' }`
- **Verify:** Both `DWord` values equal `1` under resolved `HKCU*`.
- **Revert:** `Restore-WinOptRegSnapshot` for both entries.
- **Why 100% Safe:** Microsoft's `WindowsCopilot.admx` / `WindowsAI` Policy CSP supports both Device (`HKLM`) and User (`HKCU`) scopes for `DisableClickToDo` and `DisableAIDataAnalysis`. Mirroring `AI-01`/`AI-02` to `HKCU*` guarantees user-scoped shell components honor the policy consistently on Home and Pro editions.

### `TSK-03` — Disable Remaining Safe CEIP / AppCompat / SQM Scheduled Tasks
- **Scheduled Tasks (Exact `TaskPath` + `TaskName` pairs):**
  - `\Microsoft\Windows\Application Experience\` | `ProgramDataUpdater`
  - `\Microsoft\Windows\Application Experience\` | `AitAgent`
  - `\Microsoft\Windows\Customer Experience Improvement Program\` | `KernelCeipTask`
  - `\Microsoft\Windows\Autochk\` | `Proxy`
  - `\Microsoft\Windows\Bluetooth\` | `BthSQM`
- **Predicate:** `$null` (Detect skips any task absent on the current SKU/build)
- **Verify:** Every task in the list that exists on the system has `State -eq 'Disabled'`.
- **Revert:** `Enable-ScheduledTask` for every task recorded in `$Before` (only those that were enabled before `trim` ran).
- **Why 100% Safe:** Pure telemetry collectors (`CompatTelRunner` / CEIP / Autochk telemetry proxy / Bluetooth SQM quality metrics). `Autochk\Proxy` only uploads chkdsk telemetry (does not disable boot-time `chkdsk`), and `Bluetooth\BthSQM` only uploads Bluetooth diagnostic metrics (zero effect on Bluetooth pairing, audio, or HID devices).

---

## 3. Recommended Tier 2A (Gated Auto-Apply) New Privacy Tweaks

Each Tier 2A tweak only runs when the corresponding vendor/software stack is actively detected on the machine.

### `PRV-2A-01` — Disable AMD User Experience Program (AUEP) Telemetry
- **Predicate:** `$Env.HasAmd` (or presence of service `AUEPLauncher`/`AUEPDU` or scheduled task matching `AUEP*` / `AMD*UserExperience*`).
- **Targets:**
  - Services (if present & not Disabled): `AUEPLauncher`, `AUEPDU` → `Stop-Service -Force` + `Set-Service -StartupType Disabled`
  - Scheduled Tasks (if present & not Disabled): Tasks matching `*AUEP*` or `*AMDUserExperience*` → `Disable-ScheduledTask`
  - Registry (if `HKLM:\SOFTWARE\AMD\CN` exists): `HKLM:\SOFTWARE\AMD\CN` | `AUEP` | `DWord` | `0`
- **Verify:** Target services are `Disabled` (if present), target tasks are `Disabled` (if present), and `AUEP` is `0` (if key exists).
- **Revert:** Restore prior `StartType` of modified services, `Enable-ScheduledTask` for disabled tasks, and `Restore-WinOptRegSnapshot` for `AUEP`.
- **Why 100% Safe:** Strictly targets AMD's opt-in User Experience telemetry uploader. **Explicitly preserves `AMDExternalEventsUtility` and `AMDRyzenMasterDriver`** so FreeSync, display hotkeys, Adrenalin overlay, and chipset drivers remain 100% functional.

### `PRV-2A-02` — Disable Intel Computing Improvement Program & SURQC Telemetry
- **Predicate:** Presence of scheduled tasks matching `IntelSURQC*` or `*Intel*Telemetry*` or services `IntelSoftwareAssetManagerService` / `esrv_svc_queen` / `Intel(R) Telemetry*`.
- **Targets:**
  - Scheduled Tasks (if present & not Disabled): `IntelSURQC*`, `*Intel*Telemetry*`, `*ComputingImprovementProgram*` → `Disable-ScheduledTask`
  - Services (if present & not Disabled): `IntelSoftwareAssetManagerService`, `esrv_svc_queen` → `Stop-Service -Force` + `Set-Service -StartupType Disabled`
- **Verify:** All detected Intel telemetry tasks and services report `Disabled`.
- **Revert:** Re-enable previously enabled tasks and restore prior service `StartType`.
- **Why 100% Safe:** Targets only Intel's usage-reporting and software-asset telemetry daemons. Never touches Intel Graphics (`igfx*`), Intel Audio, Intel Management Engine (`LMS`/`jhi_service`), Intel Dynamic Tuning (`DPTF`/`ipfsvc`), or Intel Wi-Fi/Bluetooth services.

### `PRV-2A-03` — Disable NVIDIA Control Panel Telemetry Opt-In Flag
- **Predicate:** `$Env.HasNvidia` AND `Test-Path (Resolve-WinOptRegPath 'HKCU*\Software\NVIDIA Corporation\NvControlPanel2\Client' -Env $Env)`.
- **Registry Entries:**
  - `HKCU*\Software\NVIDIA Corporation\NvControlPanel2\Client` | `OptInOrOutPreference` | `DWord` | `0`
- **Verify:** `OptInOrOutPreference -eq 0`.
- **Revert:** `Restore-WinOptRegSnapshot`.
- **Why 100% Safe:** Complements `GPU-07` (which disables `NvTmRep*`/`NvTmMon*` tasks and `NvTelemetryContainer`). Sets NVIDIA Control Panel's built-in privacy preference to Opt-Out (`0`) without touching NVIDIA Display Container, Reflex, ShadowPlay, or G-SYNC.

### `PRV-2A-04` — Minimize Microsoft 365 / Office Diagnostic Telemetry Policy
- **Predicate:** Office 16.0 / Microsoft 365 detected (`Test-Path 'HKLM:\SOFTWARE\Microsoft\Office\ClickToRun'` or `Test-Path 'HKLM:\SOFTWARE\Microsoft\Office\16.0\Common\InstallRoot'`).
- **Registry Entries:**
  - `HKCU*\Software\Policies\Microsoft\office\common\clienttelemetry` | `SendTelemetry` | `DWord` | `3` *(3 = Neither required nor optional telemetry where honored; falls back cleanly to minimum required on M365)*
  - `HKCU*\Software\Policies\Microsoft\office\16.0\Common` | `QMEnable` | `DWord` | `0`
  - `HKCU*\Software\Policies\Microsoft\office\16.0\Common` | `SendCustomerData` | `DWord` | `0`
- **Verify:** `SendTelemetry -eq 3`, `QMEnable -eq 0`, `SendCustomerData -eq 0`.
- **Revert:** `Restore-WinOptRegSnapshot` for all 3 entries.
- **Why 100% Safe:** Official Microsoft Office ADMX privacy keys. Stops CEIP (`QMEnable`), customer data uploads, and optional telemetry. **Explicitly omits `disconnectedstate=2` and `usercontentdisabled=2`** (moved to Tier 2B `OPT-PRV-05`) so OneDrive cloud save, Office sign-in, co-authoring, and online templates continue working seamlessly.

### `PRV-2A-05` — Disable Developer CLI Telemetry (.NET / PowerShell 7 / Cross-Tool `DO_NOT_TRACK`)
- **Predicate:** Developer CLI detected (`(Get-Command dotnet -ErrorAction SilentlyContinue)` OR `(Get-Command pwsh -ErrorAction SilentlyContinue)` OR `(Test-Path "${env:ProgramFiles}\dotnet\dotnet.exe")` OR `(Test-Path "${env:ProgramFiles}\PowerShell\7\pwsh.exe")`).
- **Registry Entries (Machine Environment Variables — 100% reversible via Registry snapshot):**
  - `HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Environment` | `DOTNET_CLI_TELEMETRY_OPTOUT` | `String` | `'1'`
  - `HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Environment` | `POWERSHELL_TELEMETRY_OPTOUT` | `String` | `'1'`
  - `HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Environment` | `DO_NOT_TRACK` | `String` | `'1'`
- **Verify:** All 3 `String` values equal `'1'` under `Session Manager\Environment`.
- **Revert:** `Restore-WinOptRegSnapshot` for all 3 entries (plus broadcast `WM_SETTINGCHANGE` if needed).
- **Why 100% Safe:** Official, documented opt-out environment variables for Microsoft .NET SDK, PowerShell 7+, and the cross-industry `consoledonottrack.com` (`DO_NOT_TRACK=1`) standard (honored by Go, Rust/Cargo tools, Homebrew, Vercel, Stripe, Next.js, etc.). Zero runtime overhead and zero impact on builds or scripts.

---

## 4. Recommended Tier 2B (Opt-In) Privacy Tweaks

These tweaks have **UX-visible tradeoffs** (cloud sync, wallpapers, voice typing, or optional app removal) and must only run when explicitly requested via `--opt-in` or GUI selection.

| ID | Name | Exact Target(s) & Values | Verify / Revert | UX Tradeoff Warning |
| :--- | :--- | :--- | :--- | :--- |
| **`OPT-PRV-01`** | Disable Cross-Device Cloud Clipboard Sync | `HKLM:\SOFTWARE\Policies\Microsoft\Windows\System` \| `AllowCrossDeviceClipboard` \| `DWord` \| `0` | RegEqual `0` / `Restore-WinOptRegSnapshot` | Disables MSA clipboard sync between PCs/phones. Local `Win+V` clipboard history stays intact. |
| **`OPT-PRV-02`** | Disable All Windows Spotlight Features (Incl. Lock Screen) | `HKLM:\SOFTWARE\Policies\Microsoft\Windows\CloudContent` \| `DisableWindowsSpotlightFeatures` \| `DWord` \| `1` | RegEqual `1` / `Restore-WinOptRegSnapshot` | Disables rotating Bing Lock Screen & Desktop Spotlight wallpapers (reverts to static wallpaper). |
| **`OPT-PRV-03`** | Disable Windows Settings Cloud Sync | `HKLM:\SOFTWARE\Policies\Microsoft\Windows\SettingSync` \| `DisableSettingSync` (`DWord=2`), `DisableSettingSyncUserOverride` (`DWord=1`) | RegEqual `2, 1` / `Restore-WinOptRegSnapshot` | Stops syncing Windows themes, passwords, and preferences across devices via Microsoft Account. |
| **`OPT-PRV-04`** | Disable Windows Location Services System-Wide | `HKLM:\SOFTWARE\Policies\Microsoft\Windows\LocationAndSensors` \| `DisableLocation` \| `DWord` \| `1` | RegEqual `1` / `Restore-WinOptRegSnapshot` | Disables automatic time-zone detection, local Weather, Maps GPS, and Find My Device. |
| **`OPT-PRV-05`** | Disable Office Connected Experiences (Strict Offline) | `HKCU*\Software\Policies\Microsoft\office\16.0\common\privacy` \| `usercontentdisabled=2`, `downloadcontentdisabled=2`, `controllerconnectedservicesenabled=2` (`DWord`, gated on Office 16.0) | RegEqual `2, 2, 2` / `Restore-WinOptRegSnapshot` | Disables cloud templates, Office Designer, Researcher, Translate, and AI/cloud content analysis in Office apps. |
| **`OPT-PRV-06`** | Remove Standalone Copilot & Clipchamp AppX | `New-WinOptAppxTweak` for `Microsoft.Copilot` and `Clipchamp.Clipchamp` (both verified absent from `AppxHardAllowlist`) | Appx absent / Reinstallable via Microsoft Store | Removes standalone Copilot app and Clipchamp video editor from Start Menu. |
| **`OPT-PRV-07`** | Disable Online Speech Recognition & Model Updates | `HKCU*\Software\Microsoft\Speech_OneCore\Settings\OnlineSpeechPrivacy` \| `HasAccepted` (`DWord=0`); `HKLM:\SOFTWARE\Policies\Microsoft\Speech` \| `AllowSpeechModelUpdate` (`DWord=0`) | RegEqual `0, 0` / `Restore-WinOptRegSnapshot` | Disables cloud-backed `Win+H` Voice Typing dictation. |

---

## 5. New Zero-Write Privacy Advisories (for `06-HealthAndAdvisory.ps1`)

`trim` v3.1.0 currently has **0** privacy advisories. Adding these 6 read-only checks gives users immediate visibility into privacy/telemetry posture even during `--check` or `--dry-run`:

1. **`ADV-PRV-01` (WARN) — Optional Diagnostic Data / Full Telemetry Active:**
   - **Check:** On non-Insider builds, inspect `HKLM:\SOFTWARE\Policies\Microsoft\Windows\DataCollection\AllowTelemetry` and `HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\DataCollection\AllowTelemetry`. Warn if missing or `>= 2`.
   - **Message:** `"Windows Optional Diagnostic Data (AllowTelemetry >= 2) is enabled. Run trim default Tier 1 to enforce minimum required telemetry."`
2. **`ADV-PRV-02` (WARN) — Windows Recall Feature Active on 24H2+:**
   - **Check:** On `BuildNumber -ge 26100`, check `HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsAI\AllowRecallEnablement` and `DisableAIDataAnalysis` (and optionally `Get-WindowsOptionalFeature -Online -FeatureName Recall` if cached/fast). Warn if Recall policy is not disabled.
   - **Message:** `"Windows Recall policy is not disabled on this 24H2/25H2 build. Run trim Tier 1 (AI-01) to block snapshot capture."`
3. **`ADV-PRV-03` (INFO) — Standalone Copilot App Installed:**
   - **Check:** Check `$Env.Cache.UserAppx` for `Microsoft.Copilot`.
   - **Message:** `"Standalone Microsoft.Copilot AppX package is installed. Use -OptIn OPT-PRV-06 to remove it if unused."`
4. **`ADV-PRV-04` (INFO) — Broad App Privacy Permissions Audit:**
   - **Check:** Count non-system subkeys under `HKCU*\Software\Microsoft\Windows\CurrentVersion\CapabilityAccessManager\ConsentStore\location\NonPackaged` (and `appDiagnostics`) with `Value -eq 'Allow'`. Report if `>= 5`.
   - **Message:** `"$count desktop/Store apps currently hold Location or App Diagnostics permission. Review Settings > Privacy & security."`
5. **`ADV-PRV-05` (INFO) — Third-Party Vendor Telemetry Agents Active:**
   - **Check:** Read-only check of `$Env.Cache.Services` and `$Env.Cache.Tasks` for running/enabled `NvTelemetryContainer`, `AUEPLauncher`, `AUEPDU`, `IntelSoftwareAssetManagerService`, or `IntelSURQC*` tasks.
   - **Message:** `"Active vendor telemetry agent(s) detected ($list). trim Tier 1/2A can safely disable these without affecting drivers."`
6. **`ADV-PRV-06` (WARN) — Aggressive Hosts-File Microsoft Domain Blocking Detected:**
   - **Check:** Read `%SystemRoot%\System32\drivers\etc\hosts` (if `< 2 MB`); count non-comment lines pointing `microsoft.com`, `msn.com`, `live.com`, or `windowsupdate.com` to `0.0.0.0` / `127.0.0.1`. Warn if `>= 25`.
   - **Message:** `"$count Microsoft domains are blocked in the Windows hosts file. Aggressive hosts blocking frequently breaks Microsoft Store, Xbox sign-in, and Windows Update."`

---

## 6. Popular Online Privacy Tweaks EXPLICITLY REJECTED (and What They Break)

These tweaks are widely promoted by O&O ShutUp10++ (red/aggressive tier), privacy.sexy (strict), WPD, and viral GitHub debloaters, but **violate `trim`'s hard safety invariants** and are explicitly rejected:

| Rejected Tweak | Commonly Found In | What It Breaks |
| :--- | :--- | :--- |
| **1. Blocking Microsoft telemetry domains via `hosts` file or Windows Firewall rules** | WPD, privacy.sexy, Spybot Anti-Beacon | Breaks Microsoft Store downloads, Xbox Live / Game Pass auth, Windows Update metadata, Defender cloud signatures, and Office activation. |
| **2. Disabling `AllowTelemetry=0` on Windows Home/Pro** | Many PowerShell scripts | Ignored by OS on Home/Pro (floor is `1`), and on Insider builds causes Windows Update flighting stalls. `trim` correctly sets `0` on Enterprise and `1` on Home/Pro. |
| **3. Setting `DisableOneSettingsDownloads=1`** | CIS L2 / strict privacy scripts | Microsoft explicitly documents this breaks Windows Update for Business / Autopatch reporting and can stall dynamic OS component updates. |
| **4. Disabling `PcaSvc` or setting `AppCompat\DisablePCA=1`** | Legacy debloat scripts | Breaks Program Compatibility Assistant, causing silent failures in older game installers, anti-cheat bootstrappers, and legacy Win32 apps. |
| **5. Disabling `CDPSvc` / `CDPUserSvc` or `EnableCdp=0`** | O&O ShutUp10++ (red), privacy.sexy | Breaks Nearby Sharing, Phone Link, Xbox App device handoff, and Bluetooth/cross-device pairing flows. |
| **6. Disabling `WpnService` / `WpnUserService` or `NoCloudApplicationNotification=1`** | Aggressive privacy scripts | Breaks Windows toast notifications, Microsoft Store install progress, Defender security alerts, and Calendar/Mail/Teams notifications. |
| **7. Globally disabling Background Apps (`BackgroundAccessApplications\GlobalUserDisabled=1`)** | O&O ShutUp10++, Win10 scripts | Breaks Microsoft Store auto-updates, Clock/Alarms, Xbox Game Bar hooks, Phone Link, and Security Health notifications. (`trim` `RAM-01` surgically targets only `WebExperience` and `GameAssist`.) |
| **8. Disabling `WSearch` (Windows Search service)** | Gaming/privacy scripts | Breaks Start Menu instant search, File Explorer search, Outlook search, and Windows Settings search. (`trim` `STR-06` instead excludes game libraries while keeping `WSearch` intact.) |
| **9. Disabling `ClipSVC`, `LicenseManager`, or `AppXSvc`** | Extreme debloaters | Permanently breaks Microsoft Store, Xbox Game Pass PC, UWP apps, and Windows App Runtime licensing. |
| **10. Disabling `DeviceAssociationService`, `bthserv`, or `SensorService`** | Minimalist service scripts | Breaks Bluetooth pairing/reconnect, Wi-Fi Direct, printers, and 2-in-1 laptop auto-rotation/ambient light sensors. |
| **11. Disabling `AMDExternalEventsUtility` (`AUEP` confusion)** | Reddit/YouTube AMD guides | Breaks AMD FreeSync toggling, display hot-plug detection, and Adrenalin hotkeys. (`trim` `PRV-2A-01` targets only `AUEPLauncher`/`AUEPDU`.) |
| **12. Removing `Microsoft.XboxGamingOverlay` to kill Gaming Copilot** | 2025/2026 Gaming Copilot guides | Violates hard allowlist (`00-Header.ps1`); breaks Xbox Game Bar, AMD Dual-CCD X3D core parking (`3D V-Cache Performance Optimizer`), and Game Pass invites. |
| **13. Disabling Windows Defender MAPS / Cloud-Delivered Protection / Spynet** | O&O ShutUp10++ (red), privacy.sexy | Severely degrades Microsoft Defender zero-day malware detection; violates the Defender safety invariant. |
| **14. Deleting `DiagTrack` service or stripping `TrustedInstaller` ACLs on system binaries** | Aggressive debloat scripts | Irreversible without repair install; triggers `sfc /scannow` corruption and breaks cumulative Windows Updates. (`trim` `SVC-01` cleanly sets `StartType=Disabled` so `-Revert` restores it.) |
| **15. Obsolete/Deprecated Edge Policies (`EdgeCopilotEnabled`, `CopilotCDPPageContext`, `EdgeWalletCheckoutEnabled`, `EdgeCollectionsEnabled`)** | Outdated 2023/2024 scripts | Mobile-only, obsolete, or removed in Edge 138–153+; zero effect on desktop Edge (dead registry clutter). |

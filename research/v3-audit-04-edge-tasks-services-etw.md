# trim v3.0 Deep Audit — Edge Policies, Scheduled Tasks, WMI AutoLoggers & Services

**Scope:** Exhaustive source-code and v3.0 proposal audit of `EDG-01`, `EDG-02`, `EDG-03` (v3), `TSK-01`, `TSK-02`, `ETW-01`, `SVC-01`, `SVC-02`, `SVC-03`, `SVC-05`, and `OPT-16` against three strict bars:
1. **Zero bugs / edge cases** in actual PowerShell source (`src/04-Tweaks-Tier1.ps1`, `src/05-Tweaks-Tier2.ps1`, `src/03-Rollback.ps1`).
2. **100% OS & workflow safety** (no breakage to MSA sign-in, OOBE, hardware plug-and-play, or user-enabled services).
3. **Strictly positive contribution (> 0)** — prune dead, deprecated, legacy-EdgeHTML, mobile-only, Entra-only no-ops, or already-Manual/Stopped zero-value entries.

**Verification Sources:** Official Microsoft Learn `deployedge` policy docs (Edge 130–145+), Google Chrome Enterprise (`chromeenterprise.google` / Chromium `policy_templates`), Brave Group Policy docs, and live empirical inspection on Windows 11 Build 26300.

---

## 1. Master Tweak-Level Verdict Table

| Id | Code/Edge-Case Check | Safety | Value (>0?) | Verdict |
| :--- | :--- | :--- | :--- | :--- |
| `EDG-01` | Contains `EdgeCopilotEnabled = 0`, which is **Android/iOS mobile-only** (no-op on Windows desktop). Other 4 policies are valid and support `\Recommended`. | 100% safe (non-locking `\Recommended`). | 4/5 > 0; 1/5 = 0 (mobile-only). | **FIX CODE** |
| `EDG-02` | Contains `AllowPrelaunch` and `AllowTabPreloading` under `Policies\Microsoft\Edge` — both are **Legacy EdgeHTML (pre-2020 UWP)** policies that do not exist in Chromium Edge. Other 10 policies are valid in Edge 130–145+. | 100% safe. | 10/12 > 0; 2/12 = 0 (dead EdgeHTML). | **FIX CODE** |
| `EDG-03` *(v3)* | 6 of 10 proposed policies are **Entra ID / Edge for Business only** (no-ops on consumer MSA/local Edge; `EdgeEntraCopilotPageContext` is even skipped on Domain/MDM/Entra in `v3-05`, making it a 100% guaranteed no-op). 4 of 10 are valid consumer desktop policies. | 100% safe. | 4/10 > 0; 6/10 = 0 on consumer Windows. | **FIX CODE** |
| `TSK-01` | **2 bugs:** (1) Matches `$t.TaskName` without `$t.TaskPath`, causing `CreateObjectTask` to hit BOTH `\Shell\CreateObjectTask` and `\CloudExperienceHost\CreateObjectTask`; (2) Blind `Verify = { return $true }`. Also includes dead tasks (`ProgramDataUpdater`, `BthSQM`). | **UNSAFE** on `CreateObjectTask` (can break MSA sign-in / OOBE / shell COM helpers). Other 11 valid tasks are safe. | 11/14 > 0; 2 dead; 1 unsafe. | **FIX CODE** |
| `TSK-02` | **3 bugs:** (1) `$safePaths` omits `\Microsoft\Windows\Sustainability\` and `\Microsoft\Windows\PerformanceTrace\`, so `SustainabilityTelemetry`, `ShowFeedbackToast`, and `WhesvcToast` are **never disabled** (verified `[Ready]` on Win11 26300); (2) `'Siuf'` (folder name), `'DmClientScenarioDownload'` (typo), and `\Feedback\Siuf\` wildcard duplicate `TSK-01`; (3) Blind `Verify = { return $true }`. | 100% safe (with existing Insider/MDM guards). | High once fixed; currently misses 3 active Win11 24H2/25H2 tasks. | **FIX CODE** |
| `ETW-01` | **3 bugs:** (1) `Set-WinOptRegValue` lacks `-ErrorAction Stop`, so permission errors are non-terminating and bypass `try/catch`; (2) Registry access denied throws `System.Security.SecurityException`, not `UnauthorizedAccessException`; (3) Blind `Verify = { return $true }` reports success even when all writes fail. | 100% safe (Insider-guarded for DiagTrack/DiagLog). | 4/5 > 0 where writable; `CloudExperienceHostOobe` is ~0 post-OOBE. | **FIX CODE** |
| `SVC-01` | Blind `Verify = { return $true }`; `StartType` revert drops `DelayedAutostart` bit on `MapsBroker`/`dmwappushservice`. Includes 3 zero-value/counterproductive services (`RemoteRegistry`, `Fax`, `WalletService`). | Safe for telemetry/bloat services; disabling `RemoteRegistry`/`Fax` can break opt-in user setups. | 4/7 > 0 (`DiagTrack`, `MapsBroker`, `dmwappushservice`, `RetailDemo`); 3/7 = 0. | **FIX CODE** |
| `SVC-02` | Blind `Verify = { return $true }`. 4 of 5 services (`WMPNetworkSvc`, `WerSvc`, `lfsvc`, `wisvc`) are already `Manual` by default on stock Win10/11; demoting `WMPNetworkSvc` only triggers if the user explicitly enabled media sharing. | Safe (`Auto -> Manual` only), except `WMPNetworkSvc` overrides intentional media-sharing config. | `TrkWks` > 0 (Automatic by default); `WerSvc`/`lfsvc`/`wisvc` repair-only; `WMPNetworkSvc` = 0/negative. | **FIX CODE** |
| `SVC-03` | Blind `Verify = { return $true }`; `StartType` revert drops `DelayedAutostart` bit on `whesvc`/`InventorySvc`. | 100% safe (`Auto -> Manual` only; `InventorySvc` guarded against Insider & MDM). | > 0 (`whesvc`, `InventorySvc` are Auto-Delayed and `WSAIFabricSvc` is Auto on 25H2). | **FIX CODE** |
| `SVC-05` | `WwanSvc` is **Manual (Trigger Start) and Stopped** by default on Win10/11 (confirmed `RegStart=3`, `Stopped` on Win11 26300). Comment mentions "WWAN Tasks" but code only touches `WwanSvc`. | Breaks future USB LTE/5G dongle plug-and-play if a desktop user later connects one. | **0** (0 bytes RAM, 0% CPU saved when already Manual/Stopped). | **PRUNE** |
| `OPT-16` | All 4 policies (`BackgroundModeEnabled`, `MetricsReportingEnabled` under Chrome & Brave `\Recommended`) are valid and confirmed `can_be_recommended: true`. | 100% safe (user-overridable `\Recommended`, Tier 2B opt-in). | > 0 (disables background persistence & Chromium telemetry by default). | **KEEP** |

---

## 2. Sub-Item Granular Audit

### 2.1 `EDG-01` — Edge Recommended Policies (`HKLM:\SOFTWARE\Policies\Microsoft\Edge\Recommended`)

| Id | Sub-Item | Code/Edge-Case Check | Safety | Value (>0?) | Verdict |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `EDG-01.1` | `StartupBoostEnabled = 0` | Valid in Edge 130–145+; `Can be recommended: Yes`. | 100% safe | > 0 (stops Edge pre-spawning at sign-in) | **KEEP** |
| `EDG-01.2` | `BackgroundModeEnabled = 0` | Valid in Edge 130–145+; `Can be recommended: Yes`. | 100% safe | > 0 (stops Edge lingering after close) | **KEEP** |
| `EDG-01.3` | `HubsSidebarEnabled = 0` | Valid in Edge 130–145+; `Can be recommended: Yes`. | 100% safe | > 0 (hides right-hand sidebar/Copilot host) | **KEEP** |
| `EDG-01.4` | `EdgeShoppingAssistantEnabled = 0` | Valid in Edge 130–145+; `Can be recommended: Yes`. | 100% safe | > 0 (disables coupon/shopping nag engine) | **KEEP** |
| `EDG-01.5` | `EdgeCopilotEnabled = 0` | **BUG:** Officially documented on Microsoft Learn as **Android & iOS mobile-only**. Ignored on Windows desktop. | Safe (no-op) | **0** (desktop no-op) | **PRUNE** |

---

### 2.2 `EDG-02` — Edge Mandatory Policies (`HKLM:\SOFTWARE\Policies\Microsoft\Edge`)

| Id | Sub-Item | Code/Edge-Case Check | Safety | Value (>0?) | Verdict |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `EDG-02.1` | `AllowPrelaunch = 0` | **BUG:** Legacy EdgeHTML (UWP) policy (`Policies\Microsoft\MicrosoftEdge\Main`). Unrecognized/dead under `Policies\Microsoft\Edge`. | Safe (no-op) | **0** (dead legacy policy) | **PRUNE** |
| `EDG-02.2` | `AllowTabPreloading = 0` | **BUG:** Legacy EdgeHTML (UWP) policy (`Policies\Microsoft\MicrosoftEdge\TabPreloader`). Unrecognized/dead under `Policies\Microsoft\Edge`. | Safe (no-op) | **0** (dead legacy policy) | **PRUNE** |
| `EDG-02.3` | `GenAILocalFoundationalModelSettings = 1` | Valid in Edge 130–145+; `1` = Disallowed and deletes downloaded local GenAI model. | 100% safe | > 0 (saves multi-GB disk + local NPU/RAM) | **KEEP** |
| `EDG-02.4` | `HideFirstRunExperience = 1` | Valid, active on Windows desktop Edge. | 100% safe | > 0 (suppresses first-run wizard/nag) | **KEEP** |
| `EDG-02.5` | `AutoImportAtFirstRun = 4` | Valid, active (`4` = Disable auto-import). | 100% safe | > 0 (stops Edge scraping Chrome/Firefox data) | **KEEP** |
| `EDG-02.6` | `PersonalizationReportingEnabled = 0` | Valid, active on Windows desktop Edge. | 100% safe | > 0 (blocks ad/history personalization telemetry) | **KEEP** |
| `EDG-02.7` | `DiagnosticData = 1` | Valid, active on Win10/11 since Edge 122+ (`1` = RequiredData; replaces obsolete `MetricsReportingEnabled`). | 100% safe | > 0 (blocks optional Edge telemetry) | **KEEP** |
| `EDG-02.8` | `ShowRecommendationsEnabled = 0` | Valid, active on Windows desktop Edge. | 100% safe | > 0 (stops in-browser feature nag banners) | **KEEP** |
| `EDG-02.9` | `SpotlightExperiencesAndRecommendationsEnabled = 0` | Valid, active on Windows desktop Edge. | 100% safe | > 0 (blocks Spotlight promo cards/tips) | **KEEP** |
| `EDG-02.10` | `NewTabPageContentEnabled = 0` | Valid, active on Windows desktop Edge. | 100% safe | > 0 (removes MSN news feed & cards from NTP) | **KEEP** |
| `EDG-02.11` | `DefaultBrowserSettingEnabled = 0` | Valid; while `= 1` cannot force-register on Win10/11, `= 0` suppresses Edge's startup default-browser check & nag banner. | 100% safe | > 0 (stops "Set Edge as default" nags) | **KEEP** |
| `EDG-02.12` | `UserFeedbackAllowed = 0` | Valid, active on Windows desktop Edge. | 100% safe | > 0 (removes feedback telemetry & survey prompts) | **KEEP** |

---

### 2.3 `EDG-03` (v3 Proposed) — Desktop Edge AI & Nag Policies (`HKLM:\SOFTWARE\Policies\Microsoft\Edge`)

| Id | Sub-Item | Code/Edge-Case Check | Safety | Value (>0?) | Verdict |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `EDG-03.1` | `Microsoft365CopilotChatIconEnabled = 0` | **Entra ID (Edge for Business) profiles ONLY.** Microsoft Learn explicitly states it does not apply to personal MSA or local profiles. | Safe (no-op) | **0** on consumer Windows | **PRUNE** |
| `EDG-03.2` | `CopilotPageContext = 0` | **Entra ID profiles ONLY** (controls side-pane page context for Entra ID). | Safe (no-op) | **0** on consumer Windows | **PRUNE** |
| `EDG-03.3` | `EdgeEntraCopilotPageContext = 0` | **Entra ID profiles ONLY**, AND `v3-05` explicitly guards it with *"skip on Domain/MDM/Entra"* — making it a **100% guaranteed no-op** on every machine it touches. | Safe (no-op) | **0** (paradoxical no-op) | **PRUNE** |
| `EDG-03.4` | `ComposeInlineEnabled = 0` | **Entra ID / Microsoft 365 Copilot Chat ("Commercial Writing") ONLY.** | Safe (no-op) | **0** on consumer Windows | **PRUNE** |
| `EDG-03.5` | `NewTabPageBingChatEnabled = 0` | **Enterprise New Tab Page ONLY** (not consumer NTP). | Safe (no-op) | **0** on consumer Windows | **PRUNE** |
| `EDG-03.6` | `M365LinksAutoOpenCopilotEnabled = 0` | **Entra ID / Outlook same-tenant work links ONLY.** | Safe (no-op) | **0** on consumer Windows | **PRUNE** |
| `EDG-03.7` | `AIGenThemesEnabled = 0` | Valid on consumer + enterprise desktop Edge (`>= 122`). | 100% safe | > 0 (disables DALL-E AI theme generator) | **KEEP** |
| `EDG-03.8` | `ShowPDFDefaultRecommendationsEnabled = 0` | Valid on consumer + enterprise desktop Edge. | 100% safe | > 0 (stops "Make Edge default PDF reader" nags) | **KEEP** |
| `EDG-03.9` | `AddressBarTrendingSuggestEnabled = 0` | Valid on consumer + enterprise desktop Edge. | 100% safe | > 0 (stops Bing trending queries in address bar) | **KEEP** |
| `EDG-03.10` | `ShowMicrosoftRewards = 0` | Valid on consumer MSA desktop Edge (explicitly excludes Entra ID). | 100% safe | > 0 (hides Microsoft Rewards nags/UI) | **KEEP** |

---

### 2.4 `TSK-01` — Telemetry Scheduled Tasks (`04-Tweaks-Tier1.ps1` L744–761)

**Tweak-level code bugs to fix:**
1. Matches by `$names -contains $t.TaskName` **without checking `$t.TaskPath`**. Must switch to exact `(TaskPath, TaskName)` pairs.
2. `Verify = { return $true }` is blind — must re-query modified tasks and confirm `State -eq 'Disabled'` (or handle protected tasks explicitly).

| Id | Task Name (Expected Path) | Code/Edge-Case Check | Safety | Value (>0?) | Verdict |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `TSK-01.1` | `Microsoft Compatibility Appraiser` (`\Microsoft\Windows\Application Experience\`) | Valid on Win10 / Win11 23H2–24H2 (replaced/absent on 26300; skipped cleanly if missing). | 100% safe | > 0 (high CPU/disk telemetry scan) | **KEEP** |
| `TSK-01.2` | `ProgramDataUpdater` (`\Microsoft\Windows\Application Experience\`) | Legacy Win7/early-Win10 task; removed on modern Win10/11 (absent on 26300). | Safe | **0** (obsolete) | **PRUNE** |
| `TSK-01.3` | `StartupAppTask` (`\Microsoft\Windows\Application Experience\`) | Present on Win11 26300. Disabling freezes Task Manager's Startup Impact column but does not break startup apps. | 100% safe | > 0 | **KEEP** |
| `TSK-01.4` | `Consolidator` (`\Microsoft\Windows\Customer Experience Improvement Program\`) | Present on Win11 26300. | 100% safe | > 0 (CEIP telemetry) | **KEEP** |
| `TSK-01.5` | `UsbCeip` (`\Microsoft\Windows\Customer Experience Improvement Program\`) | Present on Win11 26300. | 100% safe | > 0 (USB CEIP telemetry) | **KEEP** |
| `TSK-01.6` | `DmClient` (`\Microsoft\Windows\Feedback\Siuf\`) | Present on Win11 26300. | 100% safe | > 0 (SIUF feedback telemetry) | **KEEP** |
| `TSK-01.7` | `DmClientOnScenarioDownload` (`\Microsoft\Windows\Feedback\Siuf\`) | Present on Win11 26300. | 100% safe | > 0 (SIUF feedback telemetry) | **KEEP** |
| `TSK-01.8` | `DiskDiagnosticDataCollector` (`\Microsoft\Windows\DiskDiagnostic\`) | Present on Win10/11 SKUs with legacy disk diagnostics; absent on 26300. | 100% safe | > 0 (where present) | **KEEP** |
| `TSK-01.9` | `QueueReporting` (`\Microsoft\Windows\Windows Error Reporting\`) | Present on Win11 26300. | 100% safe | > 0 (WER telemetry upload) | **KEEP** |
| `TSK-01.10` | `BthSQM` (`\Microsoft\Windows\Bluetooth\`) | Removed in modern Win10/11 (absent on 26300). | Safe | **0** (obsolete) | **PRUNE** |
| `TSK-01.11` | `MapsToastTask` (`\Microsoft\Windows\Maps\`) | Present on Win11 26300. | 100% safe | > 0 | **KEEP** |
| `TSK-01.12` | `MapsUpdateTask` (`\Microsoft\Windows\Maps\`) | Present on Win11 26300. | 100% safe | > 0 | **KEEP** |
| `TSK-01.13` | `AnalyzeSystem` (`\Microsoft\Windows\Power Efficiency Diagnostics\`) | Present on Win11 26300. | 100% safe | > 0 (stops background power trace) | **KEEP** |
| `TSK-01.14` | `CreateObjectTask` (`\Shell\` AND `\CloudExperienceHost\`) | **BUG:** Unscoped name matches **both** `\Microsoft\Windows\Shell\CreateObjectTask` (shell COM helper) and `\Microsoft\Windows\CloudExperienceHost\CreateObjectTask` (MSA/OOBE broker). | **UNSAFE** (can break MSA sign-in, account linking, OOBE dialogs, shell COM helpers) | **Negative** | **PRUNE** |

---

### 2.5 `TSK-02` — 24H2/25H2 Telemetry & Diagnostic Tasks (`04-Tweaks-Tier1.ps1` L966–1008)

**Tweak-level code bugs to fix:**
1. **`$safePaths` missing 2 real paths:** `\Microsoft\Windows\Sustainability\` and `\Microsoft\Windows\PerformanceTrace\` are omitted, so `SustainabilityTelemetry`, `ShowFeedbackToast`, and `WhesvcToast` are **100% skipped** (confirmed live on Win11 26300: all three remain `[Ready]` with `InSafePaths=False`).
2. **Dead/duplicate entries:** `'Siuf'` (folder name, not a task), `'DmClientScenarioDownload'` (typo for `DmClientOnScenarioDownload`), and `$t.TaskPath -eq '\Microsoft\Windows\Feedback\Siuf\'` (duplicates `TSK-01`).
3. **Blind `Verify = { return $true }`.** Replace `$names` + `$safePaths` with exact `(TaskPath, TaskName)` pairs and real `Verify`.

| Id | Task / Wildcard | Code/Edge-Case Check | Safety | Value (>0?) | Verdict |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `TSK-02.1` | `\Microsoft\Windows\DiskFootprint\Diagnostics` | Present on Win11 26300; matched. | 100% safe | > 0 | **KEEP** |
| `TSK-02.2` | `\Microsoft\Windows\Diagnosis\Scheduled` | Present on Win11 26300; matched. | 100% safe | > 0 | **KEEP** |
| `TSK-02.3` | `\Microsoft\Windows\Diagnosis\RecommendedTroubleshootingScanner` | Present on Win11 26300; matched. | 100% safe | > 0 | **KEEP** |
| `TSK-02.4` | `\Microsoft\Windows\Sustainability\SustainabilityTelemetry` | **BUG:** Live `[Ready]` on Win11 26300, but `\Microsoft\Windows\Sustainability\` is **missing from `$safePaths`** — never disabled! | 100% safe | > 0 | **FIX CODE** |
| `TSK-02.5` | `\Microsoft\Windows\PerformanceTrace\ShowFeedbackToast` | **BUG:** Live `[Ready]` on Win11 26300, but `\Microsoft\Windows\PerformanceTrace\` is **missing from `$safePaths`** — never disabled! | 100% safe | > 0 | **FIX CODE** |
| `TSK-02.6` | `\Microsoft\Windows\PerformanceTrace\WhesvcToast` | **BUG:** Live `[Ready]` on Win11 26300, but `\Microsoft\Windows\PerformanceTrace\` is **missing from `$safePaths`** — never disabled! | 100% safe | > 0 | **FIX CODE** |
| `TSK-02.7` | `\Microsoft\Windows\Maintenance\WinSAT` | Present on Win11 26300; matched. | 100% safe | > 0 (stops idle benchmark runs) | **KEEP** |
| `TSK-02.8` | `\Microsoft\Windows\NetTrace\GatherNetworkInfo` | Present on Win10/11 24H2 (absent on 26300; skipped cleanly). | 100% safe | > 0 (where present) | **KEEP** |
| `TSK-02.9` | `\Microsoft\Windows\PI\Sqm-Tasks` | Present on Win10/11 24H2 (absent on 26300; skipped cleanly). | 100% safe | > 0 (where present) | **KEEP** |
| `TSK-02.10` | `'Siuf'` (and `\Feedback\Siuf\` folder wildcard) | **BUG:** `'Siuf'` is a folder name, not a task name; wildcard duplicates `TSK-01`'s `DmClient` & `DmClientOnScenarioDownload`. | Safe | **0** (duplicate/invalid) | **PRUNE** |
| `TSK-02.11` | `'DmClientScenarioDownload'` | **BUG:** Typo for `DmClientOnScenarioDownload` (which is already in `TSK-01`). | Safe | **0** (typo/duplicate) | **PRUNE** |
| `TSK-02.12` | `\Microsoft\Windows\Device Information\Device` | Present on Win11 26300; Insider-guarded. | 100% safe | > 0 | **KEEP** |
| `TSK-02.13` | `\Microsoft\Windows\Device Information\Device User` | Present on Win11 26300; Insider-guarded. | 100% safe | > 0 | **KEEP** |
| `TSK-02.14` | `\Microsoft\Windows\Flighting\FeatureConfig\UsageDataFlushing` | Present on Win11 26300; Insider-guarded. | 100% safe | > 0 | **KEEP** |
| `TSK-02.15` | `\Microsoft\Windows\Flighting\FeatureConfig\UsageDataReporting` | Present on Win11 26300; Insider-guarded. | 100% safe | > 0 | **KEEP** |
| `TSK-02.16` | `\Microsoft\Windows\Application Experience\MareBackup` | Present on Win11 26300; Enterprise/MDM-guarded. | 100% safe | > 0 | **KEEP** |
| `TSK-02.17` | `\Microsoft\Windows\RetailDemo\*` wildcard | Safe; disables RetailDemo cleanup tasks if RetailDemo exists. | 100% safe | > 0 (where present) | **KEEP** |

---

### 2.6 `ETW-01` — WMI AutoLoggers (`04-Tweaks-Tier1.ps1` L763–794)

**Tweak-level code bugs to fix:**
1. `Set-WinOptRegValue` (`03-Rollback.ps1` L144) calls `New-ItemProperty ... -Force` **without `-ErrorAction Stop`**. Registry permission errors are non-terminating and never enter `catch`.
2. Even with `-ErrorAction Stop`, Windows Registry access denied throws `System.Security.SecurityException` (not `UnauthorizedAccessException`), so `catch [System.UnauthorizedAccessException]` misses it. Catch both `[System.Security.SecurityException]` and `[System.UnauthorizedAccessException]`.
3. Blind `Verify = { return $true }` reports `APPLIED_VERIFIED` even if every AutoLogger was blocked by TrustedInstaller.

| Id | AutoLogger Key | Code/Edge-Case Check | Safety | Value (>0?) | Verdict |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `ETW-01.1` | `SQMLogger` | Exists on Win11 26300. Writable by Admin on most builds. | 100% safe | > 0 (stops CEIP SQM logging) | **KEEP** |
| `ETW-01.2` | `CloudExperienceHostOobe` | Exists on Win11 26300, but OOBE-only (`Start` is already `0` post-OOBE on normal installs). | 100% safe | **~0** (post-OOBE no-op) | **PRUNE** |
| `ETW-01.3` | `Telemetry` | Exists on Win11 26300. | 100% safe | > 0 | **KEEP** |
| `ETW-01.4` | `AutoLogger-Diagtrack-Listener` | Exists on Win11 26300; Insider-guarded. Often TrustedInstaller-protected on Win11 24H2/25H2 (requires proper `SecurityException` handling). | 100% safe | > 0 (when writable) | **KEEP** *(with error-handling fix)* |
| `ETW-01.5` | `DiagLog` | Exists on Win11 26300; Insider-guarded. May be TrustedInstaller-protected on some builds. | 100% safe | > 0 (when writable) | **KEEP** *(with error-handling fix)* |

---

### 2.7 `SVC-01`, `SVC-02`, `SVC-03`, `SVC-05` — Services

**Shared code bug (`SVC-01`, `SVC-02`, `SVC-03`):** All three have blind `Verify = { return $true }` and drop `DelayedAutostart` on revert because `Get-Service.StartType` in PS 5.1 collapses `Automatic (Delayed Start)` into `'Automatic'`.

| Id | Service | Code/Edge-Case Check | Safety | Value (>0?) | Verdict |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `SVC-01.1` | `DiagTrack` (Disable) | Insider-guarded. Automatic by default. | 100% safe | > 0 (primary telemetry service) | **KEEP** |
| `SVC-01.2` | `MapsBroker` (Disable) | Automatic (Delayed Start) by default. | 100% safe | > 0 (stops background map sync) | **KEEP** |
| `SVC-01.3` | `dmwappushservice` (Disable) | MDM-guarded. Automatic-Delayed/Manual by default. | 100% safe | > 0 (stops WAP push telemetry) | **KEEP** |
| `SVC-01.4` | `RetailDemo` (Disable) | Manual by default; ensures retail demo never triggers. | 100% safe | > 0 (minor hardening) | **KEEP** |
| `SVC-01.5` | `RemoteRegistry` (Disable) | **Already `Disabled` by default** on Win10/11 Consumer. Only non-disabled if user intentionally enabled it for remote admin. | Breaks opt-in remote admin | **0** | **PRUNE** |
| `SVC-01.6` | `Fax` (Disable) | Optional feature (absent on Win11 26300); Manual if installed. Only present if user explicitly installed Windows Fax. | Breaks opt-in Fax | **0** | **PRUNE** |
| `SVC-01.7` | `WalletService` (Disable) | Deprecated/Manual/Disabled by default on Win11 (`Disabled` on 26300). | Safe | **0** | **PRUNE** |
| `SVC-02.1` | `TrkWks` (Auto -> Manual) | **Automatic** by default on Win10/11. | 100% safe | > 0 (saves always-on background service) | **KEEP** |
| `SVC-02.2` | `WMPNetworkSvc` (Auto -> Manual) | Manual by default; only Automatic if user explicitly enabled WMP media sharing. | Overrides user media-sharing config | **0** | **PRUNE** |
| `SVC-02.3` | `WerSvc` (Auto -> Manual) | Manual (Trigger Start) by default; repair-only if flipped to Auto. | 100% safe | > 0 (repair-only) | **KEEP** |
| `SVC-02.4` | `lfsvc` (Auto -> Manual) | Manual (Trigger Start) by default; repair-only if flipped to Auto. | 100% safe | > 0 (repair-only) | **KEEP** |
| `SVC-02.5` | `wisvc` (Auto -> Manual) | Manual (Trigger Start) by default; repair-only if flipped to Auto. | 100% safe | > 0 (repair-only) | **KEEP** |
| `SVC-03.1` | `whesvc` (Auto -> Manual) | Auto-Delayed on 24H2/25H2 (confirmed `Delayed=1` on 26300). | 100% safe | > 0 | **KEEP** |
| `SVC-03.2` | `WSAIFabricSvc` (Auto -> Manual) | Automatic on 25H2 Copilot+ / newer builds. | 100% safe | > 0 (stops idle AI workload host) | **KEEP** |
| `SVC-03.3` | `InventorySvc` (Auto -> Manual) | Auto-Delayed on 24H2/25H2 (`Delayed=1` on 26300); Insider & MDM guarded. | 100% safe | > 0 | **KEEP** |
| `SVC-05` | `WwanSvc` (Disable) | **Manual (Trigger Start) & Stopped** by default (`RegStart=3`, `Stopped` on 26300). Comment references "WWAN Tasks" not in code. | Breaks future USB LTE/5G dongle plug-and-play | **0** (0 MB RAM, 0% CPU saved) | **PRUNE** |

---

### 2.8 `OPT-16` — Chrome & Brave Recommended Policies (`05-Tweaks-Tier2.ps1` L433–438)

| Id | Sub-Item | Code/Edge-Case Check | Safety | Value (>0?) | Verdict |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `OPT-16.1` | `Chrome\Recommended\BackgroundModeEnabled = 0` | Verified `can_be_recommended: true` on `chromeenterprise.google`. | 100% safe (user-overridable) | > 0 | **KEEP** |
| `OPT-16.2` | `Chrome\Recommended\MetricsReportingEnabled = 0` | Verified `can_be_recommended: true` in Chromium `MetricsReportingEnabled.yaml` & `chromeenterprise.google`. | 100% safe (user-overridable) | > 0 | **KEEP** |
| `OPT-16.3` | `Brave\Recommended\BackgroundModeEnabled = 0` | Valid Chromium-inherited policy under `Policies\BraveSoftware\Brave\Recommended`. | 100% safe (user-overridable) | > 0 | **KEEP** |
| `OPT-16.4` | `Brave\Recommended\MetricsReportingEnabled = 0` | Valid under `Brave\Recommended` (disables Chromium crash/metrics reporting; note Brave's own telemetry uses `BraveP3AEnabled` / `BraveStatsPingEnabled`). | 100% safe (user-overridable) | > 0 | **KEEP** |

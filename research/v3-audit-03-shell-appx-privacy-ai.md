# trim v3.0 Strict Audit: Shell, AppX Debloat, Privacy, Ads & Win11 24H2/25H2 AI

**Scope:** Line-by-line audit of all 46 Shell, AppX Debloat, Privacy/Ads, RAM/Widgets, and Win11 24H2/25H2 AI tweaks across `src/04-Tweaks-Tier1.ps1`, `src/05-Tweaks-Tier2.ps1`, `src/03-Rollback.ps1`, `src/02-Probe.ps1`, and v3.0 proposals (`research/v3-00-DEEP-AUDIT-SUMMARY.md`, `research/v3-05-deep-debloat-privacy-win11-25h2.md`).

**Three Strict Bars:**
1. **Zero bugs / edge cases** in actual PowerShell 5.1 (`Set-StrictMode -Version Latest`) code, including OTS UAC (`HKCU*` / `-User $Env.InteractiveSid`), OS build gating, and rollback.
2. **100% safe** — zero breakage of Settings UI, built-in Troubleshooters, Voice Typing, OCR/accessibility, Store, Search, or user data.
3. **Strictly positive contribution (`> 0`)** — prune any placebo, dead/deprecated Win10-on-Win11 key, or redundant tweak.

---

## Summary Counts (46 Tweaks Audited)

| Verdict | Count | IDs |
| :--- | :---: | :--- |
| **KEEP** | 22 | `SHL-01`, `SHL-02`, `SHL-04`, `SHL-05`, `PRV-01`, `PRV-02`, `PRV-05`, `PRV-06`, `PRV-07`, `PRV-08`, `PRV-09`, `AI-01`, `AI-02`, `AI-03`, `AI-04`, `AI-05`, `AI-06`, `AI-07`, `AI-09`, `PRV-10`, `HW-PRV-01`, `OPT-10` |
| **FIX CODE** | 16 | `APP-01`, `APP-02`, `APP-06`, `APP-07`, `APP-08`, `APP-09`, `APP-10`, `APP-11`, `PRV-03`, `PRV-04`, `PRV-04B`, `RAM-01`, `PRV-11`, `PRV-13`, `OPT-14`, `OPT-15` |
| **DEMOTE** | 2 | `AI-08`, `PRV-12` |
| **PRUNE** | 6 | `SHL-03`, `APP-03`, `APP-04`, `APP-05`, `RAM-04`, `OPT-09` |

*(Exact tally: 22 `KEEP` + 16 `FIX CODE` + 2 `DEMOTE` + 6 `PRUNE` = **46**.)*

---

## Cross-Cutting Code & Architecture Findings

1. **Shared OTS UAC Bug in `New-WinOptAppxTweak` (`src/04-Tweaks-Tier1.ps1:119-172`):**
   - `Detect` properly queries `Get-AppxPackage -Name $pat -User $Env.InteractiveSid`, but `Apply` calls `Remove-AppxPackage -Package $pf` **without `-User $Env.InteractiveSid`** (or `-AllUsers`). Under Over-the-Shoulder (OTS) UAC (admin SID != interactive user SID), removal silently fails for the interactive user.
   - `Verify` calls `Get-AppxPackage -Name $pat` **without `-User $Env.InteractiveSid`** and completely ignores `Get-AppxProvisionedPackage`, producing false-positive `APPLIED_VERIFIED` results under OTS UAC.
   - **Fix:** Pass `-User $Env.InteractiveSid` (fallback to current user if SIDs match) in both `Remove-AppxPackage` and `Verify`, and verify provisioned packages were also removed when admin.
2. **Duplicate / Scattered Widgets & Search Keys (`PRV-03`, `PRV-04`, `PRV-04B`, `RAM-01`, `RAM-04`, `PRV-10`):**
   - Widgets are currently touched by 4 separate tweaks (`PRV-04B`, `RAM-01`, `RAM-04`, `PRV-10`). Consolidate `Dsh` policy keys (`AllowNewsAndInterests`, `DisableWidgetsOnLockScreen`, `DisableWidgetsBoard`) into `PRV-04B` (Win11-gated), keep `RAM-01` for `GameAssist` + `WebExperience` defense-in-depth, and prune `RAM-04` after moving `IsMSACloudSearchEnabled = 0` into `PRV-03`.
3. **Deprecated Win10 / Early-Win11 Keys Running Unconditionally on Win11 24H2/25H2:**
   - `DisableWebSearch = 1` (`PRV-03`) — dead since Win10 2004 / completely ignored on Win11.
   - `HideSCAMeetNow = 1` (`PRV-04`) — Win10-only.
   - `TaskbarMn = 0` (`PRV-04`) & `ChatIcon = 3` (`PRV-04B`) — Win11 21H2/22H2 only (Teams Chat taskbar flyout removed in Win11 23H2+).
   - `EnableFeeds = 0` (`PRV-04B`) — Win10-only.
   - `DisableWindowsSpotlightOnActionCenter = 1` (`PRV-11`) — Win10-only (Action Center replaced in Win11).
   - `EnableAeroPeek = 0` (`OPT-14`) — Win10-only (Aero Peek removed in Win11).
4. **"Managed by your organization" Banners in Settings UI:**
   - Triggered by `HKLM\SOFTWARE\Policies\...` keys on Home/Pro: `PRV-01` (`AllowTelemetry`), `PRV-03` (`EnableDynamicContentInWSB`), `PRV-04B` (`AllowNewsAndInterests`), `PRV-07` (`DoNotShowFeedbackNotifications`), `PRV-08` (`EnableActivityFeed`/`PublishUserActivities`), `AI-08` (`AppPrivacy\LetAppsAccessForegroundText` — **locks toggle gray**), `HW-PRV-01` (`AllowFindMyDevice`), `OPT-09` (`NoAutoRebootWithLoggedOnUsers`), `OPT-10` (`ExcludeWUDriversInQualityUpdate`), `OPT-15` (`SettingsPageVisibility`).
   - Most are acceptable, non-breaking policy notices for a debloat/privacy tool, **except `AI-08`** (hard-locks user out of Foreground Text Access for OCR/accessibility) and **`OPT-09`** (shows banner in Windows Update while doing nothing without `AUOptions = 4`).
5. **`StrictMode` & `HKCU*` Resolution (`src/03-Rollback.ps1`):**
   - `Resolve-WinOptRegPath`, `Get-WinOptRegSnapshot`, `Set-WinOptRegValue`, and `Restore-WinOptRegSnapshot` are clean under `Set-StrictMode -Version Latest` and correctly target `$Env.UserHiveRoot` (`Registry::HKEY_USERS\$interactiveSid` under OTS UAC). No StrictMode bugs found in `New-WinOptRegTweak`.

---

## Complete Tweak-by-Tweak Audit Table (All 46 IDs)

### Tier 1 — Shell & UX (`SHL-01..05`)

| Id | Code/Edge-Case Check | Safety | Value (>0?) | Verdict |
| :--- | :--- | :--- | :--- | :--- |
| `SHL-01` | Clean `New-WinOptRegTweak` (`HKCU*\...\Bags\AllFolders\Shell\FolderType = 'NotSpecified'`). Only affects uncached/future folders (preserves existing user folder views). | 100% safe. | **Yes (>0):** Eliminates Explorer folder-sniffing stalls on large Downloads/media folders. | **KEEP** |
| `SHL-02` | Clean (`HKCU*\Control Panel\Desktop\MenuShowDelay = '100'`, `String`). Takes effect on next sign-in/Explorer restart. Safe floor (`100` ms avoids `0` ms submenu vanish bug). | 100% safe. | **Yes (>0):** Noticeably snappier cascading context menus. | **KEEP** |
| `SHL-03` | Clean code (`WaitToKillAppTimeout = '5000'`, `HungAppTimeout = '3000'`), but legacy XP/HDD-era tuning. Windows does not wait for these timeouts when apps close normally. | **Mild risk:** Shortening shutdown grace from 20s to 5s risks cutting off slow-flushing apps/DBs/editors mid-save. | **No (=0, Placebo):** Zero speedup on normal shutdowns on modern SSDs; only triggers when an app is genuinely busy/saving. | **PRUNE** |
| `SHL-04` | Clean, properly gated (`BuildNumber -ge 22621`). Sets `TaskbarDeveloperSettings\TaskbarEndTask = 1`. | 100% safe (native Settings toggle). | **Yes (>0):** Fast taskbar kill for frozen games/apps without Task Manager. | **KEEP** |
| `SHL-05` | Clean, properly gated (`$Env.IsWin11`). Sets `Explorer\ShowRecommendations = 0`. | 100% safe (native Folder Options toggle). | **Yes (>0):** Removes cloud/M365 recommendation clutter in Explorer Home. | **KEEP** |

---

### Tier 1 — AppX Debloat (`APP-01..11`)

| Id | Code/Edge-Case Check | Safety | Value (>0?) | Verdict |
| :--- | :--- | :--- | :--- | :--- |
| `APP-01` | **Code bug in `New-WinOptAppxTweak`:** `Apply` omits `-User $Env.InteractiveSid` on `Remove-AppxPackage`; `Verify` omits `-User` and skips provisioned package check (false pass under OTS UAC). | 100% safe (`Microsoft.BingNews`, Store-reinstallable). | **Yes (>0):** Removes ad/news bloat & Store updates. | **FIX CODE** |
| `APP-02` | Same `New-WinOptAppxTweak` OTS UAC `-User` & `Verify` bug. | 100% safe (`Microsoft.BingWeather`, Store-reinstallable). | **Yes (>0):** Removes preinstalled weather bloat & background updates. | **FIX CODE** |
| `APP-03` | Same helper bug; plus `Microsoft.BingFinance` is a **discontinued Win10 legacy app** that does not ship on Win11. | 100% safe. | **No (=0 on Win11):** Dead/discontinued MSN Money app. | **PRUNE** |
| `APP-04` | Same helper bug; plus `Microsoft.BingSports` is a **discontinued Win10 legacy app** that does not ship on Win11. | 100% safe. | **No (=0 on Win11):** Dead/discontinued MSN Sports app. | **PRUNE** |
| `APP-05` | Same helper bug; **critical functional breakage** on Win11. | **UNSAFE in Tier 1:** Win11 22H2–25H2 migrated built-in Troubleshooters (Network, Audio, Bluetooth, Windows Update) into `Microsoft.GetHelp`. Removing it breaks *Settings > System > Troubleshoot*. | **Negative (<0):** Breaks core OS self-repair troubleshooters. | **PRUNE** |
| `APP-06` | Same `New-WinOptAppxTweak` OTS UAC `-User` & `Verify` bug. (`Microsoft.Getstarted` / Tips — deprecated in late Win11, still present on Win10/22H2). | 100% safe (Store-reinstallable). | **Yes (>0):** Removes Tips bloat on Win10 & upgraded Win11. | **FIX CODE** |
| `APP-07` | Same `New-WinOptAppxTweak` OTS UAC `-User` & `Verify` bug. (`Microsoft.WindowsFeedbackHub`). | 100% safe (Store-reinstallable). | **Yes (>0):** Removes feedback nag target & background updates. | **FIX CODE** |
| `APP-08` | Same `New-WinOptAppxTweak` OTS UAC `-User` & `Verify` bug. (`Microsoft.MicrosoftSolitaireCollection`). | 100% safe (Store-reinstallable). | **Yes (>0):** Removes ad-heavy preinstalled game bloat. | **FIX CODE** |
| `APP-09` | Same `New-WinOptAppxTweak` OTS UAC `-User` & `Verify` bug. (`Microsoft.PowerAutomateDesktop`). | 100% safe (Store-reinstallable). | **Yes (>0):** Removes ~500 MB+ preinstalled enterprise RPA bloat. | **FIX CODE** |
| `APP-10` | Same `New-WinOptAppxTweak` OTS UAC `-User` & `Verify` bug. (`Microsoft.MicrosoftOfficeHub`). | 100% safe (ad stub only; never touches Office desktop apps). | **Yes (>0):** Removes M365 nag stub & background updates. | **FIX CODE** |
| `APP-11` | Same `New-WinOptAppxTweak` OTS UAC `-User` & `Verify` bug. (`Microsoft.549981C3F5F10`, Legacy Cortana). | 100% safe. | **Yes (>0):** Cleans dead legacy Cortana on Win10 & upgraded Win11. | **FIX CODE** |

---

### Tier 1 — Privacy, Telemetry, Ads & RAM/Widgets (`PRV-01..09`, `RAM-01`, `RAM-04`)

| Id | Code/Edge-Case Check | Safety | Value (>0?) | Verdict |
| :--- | :--- | :--- | :--- | :--- |
| `PRV-01` | Clean custom tweak (`AllowTelemetry = 0` on Ent/Edu/LTSC, `1` on Home/Pro; skips Insider). Note: shows expected "Managed by your organization" notice on *Diagnostics & feedback* page without breaking WU or Settings. | 100% safe. | **Yes (>0):** Reduces OS telemetry to minimum supported floor. | **KEEP** |
| `PRV-02` | Clean (`DisableWindowsConsumerFeatures`, `DisableSoftLanding`, `DisableConsumerAccountStateContent` = `1`). Note: `DisableWindowsConsumerFeatures` is Pro/Ent (harmless on Home, where `PRV-06` covers it); `DisableSoftLanding` complements `PRV-06`'s user toggle machine-wide. | 100% safe. | **Yes (>0):** Blocks silent Store app installs, tips, and MSA account state nags. | **KEEP** |
| `PRV-03` | **Dead key:** `Windows Search\DisableWebSearch = 1` is deprecated/ignored since Win10 2004 & dead on Win11. Rest (`DisableSearchBoxSuggestions`, `AllowCloudSearch`, `AllowSearchToUseLocation`, `EnableDynamicContentInWSB`, `IsDynamicSearchBoxEnabled`) are active. Should also absorb `IsMSACloudSearchEnabled = 0` from `RAM-04`. | 100% safe (`EnableDynamicContentInWSB` shows minor policy banner on Search permissions). | **Yes (>0):** Kills Bing web search, Search Highlights, and cloud/location leaks in Start. | **FIX CODE** |
| `PRV-04` | **Dead keys on Win11 23H2+:** `HideSCAMeetNow = 1` is **Win10-only**; `TaskbarMn = 0` is **Win11 21H2/22H2-only** (Chat flyout removed in 23H2+) and **redundant** with `PRV-04B`'s `ChatIcon = 3`. Needs OS build gating (`Build < 22000` for `HideSCAMeetNow`; drop `TaskbarMn` or gate to `22000..22630`). | 100% safe. | **Yes (>0) on Win10 only**; **0 on Win11 23H2/24H2/25H2** as currently written. | **FIX CODE** |
| `PRV-04B` | **Dead/un-gated keys + fragmentation:** `EnableFeeds = 0` is **Win10-only**; `ChatIcon = 3` is **Win11 21H2/22H2-only** (dead on Win10 and Win11 23H2+). `AllowNewsAndInterests = 0` is active on Win11 (shows policy banner on Taskbar Widgets toggle). Should gate `EnableFeeds` to Win10, drop/gate `ChatIcon`, and absorb `PRV-10`'s `Dsh` keys on Win11. | 100% safe. | **Yes (>0):** Stops Widgets/WebView2 (~100–250 MB RAM) and Win10 News & Interests. | **FIX CODE** |
| `PRV-05` | Clean `HKCU*` user toggles (`Start_IrisRecommendations`, `Start_AccountNotifications`, `Start_TrackProgs`, `ShowSyncProviderNotifications` = `0`). Zero policy banners. | 100% safe. | **Yes (>0):** Removes Start ads/account nags, app-launch tracking, and Explorer OneDrive sync ads. | **KEEP** |
| `PRV-06` | Clean 16-entry `HKCU*` CDM/OOBE/Toast anti-nag block. Zero policy banners; covers Home edition where `PRV-02` policies are ignored. Minor Win10 legacy keys (`SystemPaneSuggestionsEnabled`, `338388`) preserve Win10 parity cleanly. | 100% safe. | **Yes (>0):** Primary non-policy shield against ads, tips, silent app installs, and OOBE nags. | **KEEP** |
| `PRV-07` | Clean (`NumberOfSIUFInPeriod = 0`, `DoNotShowFeedbackNotifications = 1`, `Windows Error Reporting\Disabled = 1`). Note: `WER\Disabled = 1` stops WER crash report collection (kernel BSOD minidumps unaffected). | 100% safe. | **Yes (>0):** Stops feedback popups and WER telemetry uploads. | **KEEP** |
| `PRV-08` | Clean (`EnableActivityFeed`, `PublishUserActivities`, `UploadUserActivities`, `AdvertisingInfo\Enabled`, `TailoredExperiencesWithDiagnosticDataEnabled` = `0`). `PublishUserActivities = 0` remains active on Win11. | 100% safe (minor policy banner on Activity history page). | **Yes (>0):** Stops Activity History logging, Ad ID, and tailored telemetry ads. | **KEEP** |
| `PRV-09` | Clean 5-entry `HKCU*` InputPersonalization/TIPC block. Zero policy banners. | 100% safe (normal typing/IME unaffected). | **Yes (>0):** Stops implicit ink/text/contact harvesting for typing personalization. | **KEEP** |
| `RAM-01` | **3 code bugs (`src/04-Tweaks-Tier1.ps1:1011-1038`):** (1) `Get-AppxPackage -Name 'Microsoft.Edge.GameAssist'` omits `-User $Env.InteractiveSid` (misses package under OTS UAC); (2) unconditionally writes `WebExperience` key on Win10 where package doesn't exist; (3) `Verify = { return $true }` is a dummy check. | 100% safe (surgical per-package block; never sets `GlobalUserDisabled`). | **Yes (>0):** Blocks `GameAssist` background WebView2 RAM + Widgets defense-in-depth. | **FIX CODE** |
| `RAM-04` | **Redundant & misgrouped:** `TaskbarDa = 0` is Win11-only and redundant with `PRV-04B` (`AllowNewsAndInterests = 0`); `IsMSACloudSearchEnabled = 0` is a Search privacy setting that belongs in `PRV-03`, not a RAM tweak. | 100% safe. | **Redundant (=0 as standalone):** Move `IsMSACloudSearchEnabled = 0` into `PRV-03` and prune `RAM-04`. | **PRUNE** |

---

### Tier 1 — Win11 24H2/25H2 AI Policies (`AI-01..06` Existing)

| Id | Code/Edge-Case Check | Safety | Value (>0?) | Verdict |
| :--- | :--- | :--- | :--- | :--- |
| `AI-01` | Clean, gated `BuildNumber -ge 26100`. Sets `WindowsAI\DisableAIDataAnalysis = 1` + `AllowRecallEnablement = 0`. | 100% safe. | **Yes (>0):** Blocks Windows Recall snapshot capture. | **KEEP** |
| `AI-02` | Clean, gated `BuildNumber -ge 26100`. Sets `WindowsAI\DisableClickToDo = 1`. | 100% safe. | **Yes (>0):** Disables Click to Do screen-overlay AI. | **KEEP** |
| `AI-03` | Clean, gated `BuildNumber -ge 26100`. Sets `WindowsAI\DisableSettingsAgent = 1`. | 100% safe. | **Yes (>0):** Disables Settings AI Agent. | **KEEP** |
| `AI-04` | Clean (`HKLM` + `HKCU*` `WindowsCopilot\TurnOffWindowsCopilot = 1`). Active on Win10 & Win11 23H2 sidebar; harmless on 24H2/25H2 PWA. | 100% safe. | **Yes (>0):** Disables Windows Copilot shell integration. | **KEEP** |
| `AI-05` | Clean (`HKLM:\SOFTWARE\Policies\WindowsNotepad\DisableAIFeatures = 1`). Harmless on Win10, active on Win11. | 100% safe. | **Yes (>0):** Removes AI Rewrite/Copilot clutter in Notepad. | **KEEP** |
| `AI-06` | Clean (`Policies\Paint\DisableCocreator`, `DisableGenerativeFill`, `DisableImageCreator` = `1`). Keeps local `RemoveBackground`. | 100% safe. | **Yes (>0):** Removes Paint cloud/generative AI bloat without breaking useful local tools. | **KEEP** |

---

### v3.0 Proposals — Tier 1 & Tier 2A (`AI-07..09`, `PRV-10..13`, `HW-PRV-01`)

| Id | Code/Edge-Case Check | Safety | Value (>0?) | Verdict |
| :--- | :--- | :--- | :--- | :--- |
| `AI-07` | Proposal: `WindowsAI\ConfigureAgentConnectors = 2` (25H2, `Build >= 26200`) + `AllowRecallExport = 0` (`Build >= 26100`). Verified official Microsoft Learn policies. Must include `-not $Env.IsEnterpriseManaged` guard. | 100% safe. | **Yes (>0):** Blocks 25H2 MCP AI Agent Connectors and Recall snapshot export. | **KEEP** |
| `AI-08` | Proposal: `AppPrivacy\LetAppsAccessForegroundText = 2` (`Build >= 26200`). **Policy lock-out issue:** `2` = Force Deny grays out the Settings toggle with "Managed by your organization" so users cannot allow specific apps. | **NOT 100% safe for Tier 1:** Breaks accessibility screen readers and OCR/text-extraction tools (e.g., PowerToys Text Extractor) and locks users out of Settings UI. | **Yes (>0) for privacy**, but violates Tier 1 safety bar. | **DEMOTE** *(to Tier 2B Opt-In, or use user-overridable `ConsentStore`)* |
| `AI-09` | Proposal: `Policies\Paint\DisableGenerativeErase = 1` (`Build >= 22000`). Verified official Paint policy; identical key path to `AI-06` — recommend folding into `AI-06` as a 4th entry. | 100% safe (keeps `RemoveBackground`). | **Yes (>0):** Closes 25H2 Paint generative AI gap. | **KEEP** *(fold into `AI-06`)* |
| `PRV-10` | Proposal: `Dsh\DisableWidgetsOnLockScreen = 1`, `Dsh\DisableWidgetsBoard = 1`, `CDP\EnablePromotionalAppsForShare = 0` (`Build >= 22000`). Verified official keys. Recommend folding `Dsh` keys into `PRV-04B` to eliminate `Dsh` duplication. | 100% safe (preserves Nearby Share). | **Yes (>0):** Closes 24H2/25H2 Lock Screen Widget card leak and Share Sheet app ads. | **KEEP** *(fold `Dsh` keys into `PRV-04B`)* |
| `PRV-11` | Proposal: `OOBE\DisablePrivacyExperience = 1`, `CloudContent\DisableCloudOptimizedContent = 1`, `HKCU*\...\CloudContent\DisableThirdPartySuggestions = 1`, `DisableWindowsSpotlightOnActionCenter = 1`. **Dead key:** `DisableWindowsSpotlightOnActionCenter` is **Win10-only** (Action Center removed in Win11). | 100% safe (guard `DisableCloudOptimizedContent` with `-not $Env.IsEnterpriseManaged`). | **Yes (>0)** for the 3 active keys; `0` for `DisableWindowsSpotlightOnActionCenter` on Win11. | **FIX CODE** *(prune/Win10-gate `DisableWindowsSpotlightOnActionCenter`)* |
| `PRV-12` | Proposal: `OnlineSpeechPrivacy\HasAccepted = 0` + `ConsentStore\appDiagnostics\Value = "Deny"`. Clean non-policy user toggles. | **UX Breakage in Tier 1:** `OnlineSpeechPrivacy\HasAccepted = 0` **disables Windows Voice Typing (`Win+H`)** for users who dictate! (`appDiagnostics = "Deny"` alone is 100% safe.) | **Yes (>0)** for privacy, but `OnlineSpeechPrivacy` breaks an intentional user feature (`Win+H`). | **DEMOTE** *(demote `OnlineSpeechPrivacy` to Tier 2B; optionally keep only `appDiagnostics = "Deny"` in Tier 1)* |
| `PRV-13` | Proposal: `Policies\Microsoft\VisualStudio\Feedback\DisableTelemetry = 1` if VS installed. **Detection bug in spec:** Checking `HKLM:\SOFTWARE\Microsoft\VisualStudio` **false-positives on every PC with VC++ Redistributables** (`14.0\VC\Runtimes`). Must check `vswhere.exe` or `HKLM:\SOFTWARE\Microsoft\VisualStudio\SxS\VS7`. | 100% safe (zero IDE breakage). | **Yes (>0)** when Visual Studio IDE is actually installed. | **FIX CODE** *(fix VS install predicate to avoid VC++ Redist false positives)* |
| `HW-PRV-01` | Proposal (Tier 2A): `Policies\Microsoft\FindMyDevice\AllowFindMyDevice = 0`. Must use `$Env.IsDesktopNonS0ix -and -not $Env.IsEnterpriseManaged` (which already checks non-laptop chassis, no battery, no lid, non-S0ix, non-VM). Shows expected policy banner on *Find my device* page. | 100% safe on stationary desktops (fail-safe on laptops/handhelds and even UPS desktops). | **Yes (>0):** Stops background location reporting to Microsoft on stationary towers. | **KEEP** |

---

### Tier 2B — Explicit Opt-In (`OPT-09`, `OPT-10`, `OPT-14`, `OPT-15`)

| Id | Code/Edge-Case Check | Safety | Value (>0?) | Verdict |
| :--- | :--- | :--- | :--- | :--- |
| `OPT-09` | **Broken/No-op policy (`src/05-Tweaks-Tier2.ps1:401-405`):** Sets `WindowsUpdate\AU\NoAutoRebootWithLoggedOnUsers = 1` without `AUOptions = 4`. Per Microsoft Learn, `NoAutoRebootWithLoggedOnUsers` is ignored unless `AUOptions = 4` (and superseded by modern Win11 Active Hours), yet still triggers **"Some settings are managed by your organization"** in Windows Update. | Safe, but misleading banner in Windows Update. | **No (=0):** Effectively a no-op on modern Win11 without `AUOptions = 4`; superseded by Active Hours (`OPT-11b` `SmartActiveHoursState`). | **PRUNE** |
| `OPT-10` | Clean (`src/05-Tweaks-Tier2.ps1:407-411`). Properly gated to Pro/Ent Desktop (`-not $Env.IsHome -and -not $Env.IsLaptop`). Sets `WindowsUpdate\ExcludeWUDriversInQualityUpdate = 1`. Shows expected WU policy notice. | 100% safe as Tier 2B Opt-In on Pro/Ent desktops (protects laptop OEM firmware updates). | **Yes (>0):** Prevents Windows Update from silently downgrading custom AMD/NVIDIA GPU drivers. | **KEEP** |
| `OPT-14` | **Dead key on Win11 (`src/05-Tweaks-Tier2.ps1:417-425`):** Sets `DWM\EnableAeroPeek = 0`, which was **removed in Windows 11** (Win10-only). Other keys (`VisualFXSetting = 3`, `MinAnimate = '0'`, `TaskbarAnimations = 0`, `EnableTransparency = 0`, `FontSmoothing = '2'`, `IconsOnly = 0`) are valid and preserve ClearType/thumbnails. | 100% safe as Tier 2B Opt-In. | **Yes (>0):** Disabling transparency/Mica + window animations measurably cuts DWM overhead and speeds up window switching. | **FIX CODE** *(gate/prune Win10-only `EnableAeroPeek`)* |
| `OPT-15` | **2 bugs (`src/05-Tweaks-Tier2.ps1:427-431`):** (1) Blindly overwrites `Policies\Explorer\SettingsPageVisibility` with `'hide:home'`, **clobbering** any existing `hide:...` or `showonly:...` rules; (2) `hide:home` is **Win11 23H2+ (`Build >= 22621`) only** (dead key on Win10). `HideFileExt = 0` and `LaunchTo = 1` are clean. | Safe once non-clobbering merge is implemented. | **Yes (>0):** High-value power-user Explorer & Settings cleanup. | **FIX CODE** *(gate `SettingsPageVisibility` to `Build >= 22621` and merge/append instead of clobbering)* |

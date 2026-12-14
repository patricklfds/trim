# Completeness Gap Audit: Shell Responsiveness, Visual Effects, Debloat, AI Bloat (24H2/25H2) & Background Apps

> **Audit Scope:** Identify every proven, safe Windows 10/11 (including 23H2, 24H2, and 25H2) UI responsiveness, debloat, privacy, AI-bloat, Edge policy, and background-noise tweak **missing from** [00-MASTER-SPEC.md](00-MASTER-SPEC.md) (and cross-checked against [04-debloat-telemetry-services.md](04-debloat-telemetry-services.md)).
>
> **Tags:**
> - `[NEW]` — Missing from both `00-MASTER-SPEC.md` and `04-debloat-telemetry-services.md`.
> - `[PROMOTE]` — Documented in `04-debloat-telemetry-services.md` but omitted or only loosely summarized in `00-MASTER-SPEC.md`; must be explicitly wired into the implementation schema.
>
> **Tier Definitions:**
> - **Tier 1 (Default One-Click Safe):** Zero breakage, zero aesthetic surprises, 100% reversible, safe across all consumer Windows 10/11 desktops and laptops.
> - **Tier 2 (Hardware-Gated or Explicit Opt-In):** Safe when hardware predicate matches (e.g., SSD/NVMe) or user explicitly opts in (visual/aesthetic changes, Copilot, Phone Link, clipboard sync, Settings Home).
> - **Tier 3 (Rejected / Unsafe / Obsolete):** Breaks core features (Notifications, Store, Clock, Xbox cloud saves), risks data loss, or uses deprecated/obsolete policy keys.

---

## 1. Shell & File Explorer Responsiveness

### 1.1 Tier 1 — Proven Safe (Default One-Click)

| Tag | Tweak | Registry Path & Value | Type | Safe Value | Revert Path | Why 100% Safe |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| `[NEW]` | **Snappy Menu Hover Delay** | `HKCU\Control Panel\Desktop` → `MenuShowDelay` | `REG_SZ` | `"100"` | Restore `"400"` | Cuts cascading context/submenu lag from 400 ms to 100 ms without the accidental-hover jitter of `"0"`. |
| `[NEW]` | **Disable Explorer Auto Folder-Type Discovery** | `HKCU\Software\Classes\Local Settings\Software\Microsoft\Windows\Shell\Bags\AllFolders\Shell` → `FolderType` | `REG_SZ` | `"NotSpecified"` | Delete `FolderType` value & restart Explorer | Eliminates the notorious Win11 File Explorer lag/freeze in `Downloads` and large media folders caused by automatic content sniffing. Manual per-folder view customization still works. |
| `[NEW]` | **Safe Shutdown App/Service Timeout Bounds** | `HKCU\Control Panel\Desktop` → `WaitToKillAppTimeout`<br>`HKCU\Control Panel\Desktop` → `HungAppTimeout`<br>`HKLM\SYSTEM\CurrentControlSet\Control` → `WaitToKillServiceTimeout` | `REG_SZ` | `"3000"`<br>`"2000"`<br>`"3000"` | Restore `"5000"` (or delete if absent) | Speeds up shutdown/restart from 5 s to 2–3 s while leaving ample grace window for apps/services to flush disk writes. *(Never set `< 2000` or `AutoEndTasks = 1`.)* |
| `[NEW]` | **Disable Start Menu Account Nags** | `HKCU\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced` → `Start_AccountNotifications` | `REG_DWORD` | `0` | Set `1` or delete | Hides Microsoft Account / OneDrive backup nag badges on the Start Menu profile button (Win11 23H2/24H2/25H2). |
| `[NEW]` | **Disable App Launch Tracking** | `HKCU\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced` → `Start_TrackProgs` | `REG_DWORD` | `0` | Set `1` | Stops Windows from tracking app launches to populate Start/Search suggestions; zero functional impact. |
| `[NEW]` | **Disable Search Highlights (User-Level)** | `HKCU\Software\Microsoft\Windows\CurrentVersion\SearchSettings` → `IsDynamicSearchBoxEnabled` | `REG_DWORD` | `0` | Set `1` | Complements `EnableDynamicContentInWSB=0` policy on Home editions to ensure Search Highlights art/web clutter stays off. |
| `[PROMOTE]` | **Disable Start Menu Recommendations** | `HKCU\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced` → `Start_IrisRecommendations` | `REG_DWORD` | `0` | Set `1` | Disables promotional "Recommended" tips/app ads in Win11 Start Menu. |
| `[PROMOTE]` | **Disable File Explorer Sync Provider Ads** | `HKCU\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced` → `ShowSyncProviderNotifications` | `REG_DWORD` | `0` | Set `1` | Removes OneDrive/Microsoft 365 upsell banners inside File Explorer without affecting OneDrive sync. |
| `[NEW]` | **Disable Accessibility Shortcut Prompts (Gaming Anti-Alt-Tab)** | `HKCU\Control Panel\Accessibility\StickyKeys` → `Flags`<br>`HKCU\Control Panel\Accessibility\Keyboard Response` → `Flags`<br>`HKCU\Control Panel\Accessibility\ToggleKeys` → `Flags` | `REG_SZ` | `"506"`<br>`"122"`<br>`"58"` | Restore `"510"`, `"126"`, `"62"` (from snapshot) | Prevents Shift×5, Right-Shift 8 s, and NumLock 5 s prompts from minimizing fullscreen games; users can still enable Accessibility features manually in Settings. |

### 1.2 Tier 2 — Hardware-Gated or Explicit Opt-In

| Tag | Tweak | Gate / Condition | Registry Path & Value | Type | Value | Revert Path | Why Tier 2 |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| `[NEW]` | **Remove Startup App Launch Throttle** | **Hardware-Gated:** SSD/NVMe system drive only (skip on HDD) | `HKCU\Software\Microsoft\Windows\CurrentVersion\Explorer\Serialize` → `StartupDelayInMSec` (and `WaitForIdleState`) | `REG_DWORD` | `0` | Delete `Serialize` values | Eliminates artificial post-login startup app delay on SSD/NVMe rigs; skipped on HDDs where parallel launch causes boot I/O thrash. |
| `[NEW]` | **Safe Custom Visual Effects ("Snappy UI" Preset)** | **Explicit Opt-In** (visual preference) | `HKCU\Software\Microsoft\Windows\CurrentVersion\Explorer\VisualEffects` → `VisualFXSetting`<br>`HKCU\Control Panel\Desktop` → `UserPreferencesMask`<br>`HKCU\Control Panel\Desktop` → `FontSmoothing`<br>`HKCU\Control Panel\Desktop` → `DragFullWindows`<br>`HKCU\Control Panel\Desktop\WindowMetrics` → `MinAnimate`<br>`HKCU\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced` → `IconsOnly`<br>`HKCU\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced` → `TaskbarAnimations`<br>`HKCU\Software\Microsoft\Windows\CurrentVersion\DWM` → `EnableAeroPeek`<br>`HKCU\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize` → `EnableTransparency` | `DWORD`<br>`BINARY`<br>`SZ`<br>`SZ`<br>`SZ`<br>`DWORD`<br>`DWORD`<br>`DWORD`<br>`DWORD` | `3`<br>`90 12 03 80 10 00 00 00`<br>`"2"`<br>`"1"`<br>`"0"`<br>`0`<br>`0`<br>`0`<br>`0` | Restore exact pre-flight snapshot values & restart Explorer | Keeps ClearType font smoothing (`FontSmoothing="2"`), thumbnails (`IconsOnly=0`), and live window drag (`DragFullWindows="1"`) while cutting laggy animations, Aero Peek, and Mica/Acrylic transparency. Opt-in because disabling transparency/animations alters desktop aesthetics. |
| `[NEW]` | **Classic Win10 Right-Click Context Menu** | **Explicit Opt-In** (Win11 only) | `HKCU\Software\Classes\CLSID\{86ca1aa0-34aa-4e8b-a509-50c905bae2a2}\InprocServer32` → `(Default)` | `REG_SZ` | `""` | Delete `{86ca1aa0-34aa-4e8b-a509-50c905bae2a2}` key & restart Explorer | Pure UX preference; bypasses Win11's slower XAML context menu and "Show more options" click. |
| `[NEW]` | **Explorer QoL (Open to This PC + Show Extensions)** | **Explicit Opt-In** | `HKCU\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced` → `LaunchTo`<br>`HKCU\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced` → `HideFileExt` | `REG_DWORD` | `1`<br>`0` | Restore snapshot (`2` / `1`) | Faster Explorer open (avoids Home/Recent indexing) and better security awareness, but changes familiar UX. |
| `[NEW]` | **Disable Aero Shake** | **Explicit Opt-In** | `HKCU\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced` → `DisallowShaking` | `REG_DWORD` | `1` | Set `0` or delete | Prevents accidental window minimization when dragging; pure preference. |

---

## 2. Windows 11 24H2/25H2 AI & OOBE Nags

### 2.1 Tier 1 — Proven Safe (Default One-Click)

| Tag | Tweak | Registry Path & Value | Type | Safe Value | Revert Path | Why 100% Safe |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| `[NEW]` | **Disable Click to Do (24H2/25H2 AI Screen Analysis)** | `HKLM\SOFTWARE\Policies\Microsoft\Windows\WindowsAI` → `DisableClickToDo` | `REG_DWORD` | `1` | Delete value | Official Microsoft 24H2/25H2 Group Policy/CSP. Disables AI screen-scanning entry points on Copilot+ PCs without touching OS binaries. |
| `[NEW]` | **Disable SCOOBE ("Finish setting up your device")** | `HKCU\Software\Microsoft\Windows\CurrentVersion\UserProfileEngagement` → `ScoobeSystemSettingEnabled` | `REG_DWORD` | `0` | Set `1` or delete | Stops full-screen post-update Microsoft 365 / OneDrive / AI upsell wizards. |
| `[NEW]` | **Disable Lock Screen Spotlight Tips & Fun Facts** | `HKCU\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager` → `SubscribedContent-338387Enabled` | `REG_DWORD` | `0` | Set `1` | Removes lock screen overlay text ads/tips while keeping the user's wallpaper/Spotlight image intact. |
| `[NEW]` | **Block OEM/Preinstalled App Re-Provisioning (CDM)** | `HKCU\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager` → `OemPreInstalledAppsEnabled`, `PreInstalledAppsEnabled`, `PreInstalledAppsEverEnabled`, `SoftLandingEnabled` | `REG_DWORD` | `0` (all four) | Restore `1` | Closes the remaining Content Delivery Manager flags that allow silent promotional app reinstalls and tip popups after cumulative updates. |
| `[PROMOTE]` | **Complete CDM & Welcome/Settings Ad Suppression** | `HKCU\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager` → `SubscribedContent-310093Enabled`, `SubscribedContent-338388Enabled`, `SubscribedContent-338389Enabled`, `SubscribedContent-338393Enabled`, `SubscribedContent-353694Enabled`, `SubscribedContent-353696Enabled`, `RotatingLockScreenOverlayEnabled` | `REG_DWORD` | `0` (all) | Restore `1` | Explicitly wire all 7 `SubscribedContent` / lock-screen overlay flags from `04-debloat` into the Master Spec schema. |
| `[PROMOTE]` | **Disable Feedback Frequency & Popups** | `HKCU\Software\Microsoft\Siuf\Rules` → `NumberOfSIUFInPeriod`<br>`HKLM\SOFTWARE\Policies\Microsoft\Windows\DataCollection` → `DoNotShowFeedbackNotifications` | `REG_DWORD` | `0`<br>`1` | Delete values | Eliminates Windows feedback nag prompts; zero impact on updates or stability. |
| `[NEW]` | **Hide Taskbar Chat (Win11) & Meet Now (Win10)** | `HKLM\SOFTWARE\Policies\Microsoft\Windows\Windows Chat` → `ChatIcon`<br>`HKCU\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced` → `TaskbarMn`<br>`HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Explorer` → `HideSCAMeetNow` | `REG_DWORD` | `3` (Disabled)<br>`0`<br>`1` | Delete policy values; set `TaskbarMn=1` | Removes consumer Teams Chat (Win11) and Skype Meet Now (Win10) taskbar clutter via official policies; does not break Microsoft Teams work/school app. |
| `[NEW]` | **Disable Cloud Search & Search Location** | `HKLM\SOFTWARE\Policies\Microsoft\Windows\Windows Search` → `AllowCloudSearch`<br>`HKLM\SOFTWARE\Policies\Microsoft\Windows\Windows Search` → `AllowSearchToUseLocation` | `REG_DWORD` | `0`<br>`0` | Delete values | Prevents local Start Menu search from querying OneDrive/cloud endpoints or waking geolocation; local file/app indexing stays 100% functional. |

> **Note on Windows Backup Nags (24H2/25H2):** There is no single safe registry policy that disables consumer Windows Backup nags without risking active OneDrive Known Folder Move (KFM) users. Combining Tier 1 `ShowSyncProviderNotifications=0`, `Start_AccountNotifications=0`, and `ScoobeSystemSettingEnabled=0` suppresses the nags safely without breaking OneDrive or Settings links. Do **not** forcibly remove the `WindowsBackup` inbox package (see Tier 3).

### 2.2 Tier 2 — Explicit Opt-In

| Tag | Tweak | Registry Path & Value | Type | Value | Revert Path | Why Tier 2 |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| `[PROMOTE]` | **Disable Windows Copilot (Policy)** | `HKLM\SOFTWARE\Policies\Microsoft\Windows\WindowsCopilot` → `TurnOffWindowsCopilot`<br>`HKCU\Software\Policies\Microsoft\Windows\WindowsCopilot` → `TurnOffWindowsCopilot` | `REG_DWORD` | `1` | Delete values | 100% safe policy toggle; opt-in because some users intentionally use Copilot. |
| `[NEW]` | **Hide Settings App "Home" Ad Page** | `HKCU\Software\Microsoft\Windows\CurrentVersion\Policies\Explorer` → `SettingsPageVisibility` | `REG_SZ` | `"hide:home"` | Delete value (or restore prior string) | Routes Settings directly to System instead of the Home card dashboard. Opt-in because some users like Home quick cards, and implementation must preserve/append if an existing `SettingsPageVisibility` string is present. |
| `[NEW]` | **Disable Windows Spotlight Features** | `HKLM\SOFTWARE\Policies\Microsoft\Windows\CloudContent` → `DisableWindowsSpotlightFeatures` | `REG_DWORD` | `1` | Delete value | Disables Spotlight wallpaper/lock-screen rotation; opt-in because many users enjoy rotating Bing wallpapers. |

---

## 3. Microsoft Edge Bloat Policies (Edge & WebView2 Preserved)

All policies below use official Microsoft Edge Enterprise ADMX keys under `HKLM\SOFTWARE\Policies\Microsoft\Edge`. They **never** uninstall Edge, break WebView2, or block Edge security updates. Revert for every item is simply deleting the named value under `HKLM\SOFTWARE\Policies\Microsoft\Edge`.

### 3.1 Tier 1 — Proven Safe (Default One-Click)

| Tag | Policy Value Name | Type | Safe Value | Effect | Why 100% Safe |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `[PROMOTE]` | `HubsSidebarEnabled` | `REG_DWORD` | `0` | Disables Edge Sidebar / Copilot pane | Official policy; frees RAM/UI clutter without breaking browsing. |
| `[PROMOTE]` | `EdgeShoppingAssistantEnabled` | `REG_DWORD` | `0` | Disables Shopping coupon/price-tracking popups | Official policy; zero impact on checkout or sites. |
| `[NEW]` | `PersonalizationReportingEnabled` | `REG_DWORD` | `0` | Stops Edge from harvesting browsing history for ad/news personalization | Official privacy policy. |
| `[NEW]` | `DiagnosticData` | `REG_DWORD` | `1` | Limits Edge telemetry to **Required** minimum (`1`); avoids Microsoft's unsupported `0` warning on consumer builds while blocking Optional usage/URL telemetry (`2`) | Official policy; keeps browser security/updates intact. |
| `[NEW]` | `AllowPrelaunch` | `REG_DWORD` | `0` | Stops Edge from pre-launching background processes at Windows logon | Official policy; complements `StartupBoostEnabled=0`. |
| `[NEW]` | `AllowTabPreloading` | `REG_DWORD` | `0` | Stops Edge from pre-loading Start/New Tab pages in background RAM | Official policy; saves memory when Edge is unused. |
| `[NEW]` | `HideFirstRunExperience` | `REG_DWORD` | `1` | Suppresses Edge first-run welcome tour & setup wizard | Official policy; stops post-update onboarding nags. |
| `[NEW]` | `AutoImportAtFirstRun` | `REG_DWORD` | `4` | Disables automatic scraping/importing of Chrome/Firefox bookmarks & tabs on first run (`4` = Disabled) | Official policy; prevents unwanted data import. |
| `[NEW]` | `ShowRecommendationsEnabled` | `REG_DWORD` | `0` | Blocks Edge feature recommendation popups, flyouts, and coach marks | Official policy. |
| `[NEW]` | `SpotlightExperiencesAndRecommendationsEnabled` | `REG_DWORD` | `0` | Disables Microsoft Spotlight promos and tips inside Edge | Official policy. |
| `[NEW]` | `NewTabPageContentEnabled` | `REG_DWORD` | `0` | Turns off MSN news/ad feed on Edge New Tab Page ("Content off") | Official policy; dramatically speeds up NTP load. |
| `[NEW]` | `DefaultBrowserSettingEnabled` | `REG_DWORD` | `0` | Stops Edge from checking default-browser status and showing "Set Edge as default" nags | Official policy; does not alter user's chosen default browser. |
| `[NEW]` | `UserFeedbackAllowed` | `REG_DWORD` | `0` | Disables Edge feedback/survey prompts | Official policy. |

> **Obsolete Edge Policies Rejected (Do Not Ship):** `EdgeCollectionsEnabled`, `EdgeDiscoverEnabled`, and `EdgeWalletCheckoutEnabled` are officially marked **obsolete/deprecated** by Microsoft in current Edge builds and should not be written to the registry.

---

## 4. Background Apps, Privacy & Startup Noise

### 4.1 Tier 1 — Proven Safe (Default One-Click)

| Tag | Tweak | Registry Path / Task Path | Type | Safe Value / Action | Revert Path | Why 100% Safe |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| `[NEW]` | **Disable Ink & Typing Personalization Telemetry** | `HKCU\Software\Microsoft\InputPersonalization` → `RestrictImplicitInkCollection`<br>`HKCU\Software\Microsoft\InputPersonalization` → `RestrictImplicitTextCollection`<br>`HKCU\Software\Microsoft\InputPersonalization\TrainedDataStore` → `HarvestContacts`<br>`HKCU\Software\Microsoft\Personalization\Settings` → `AcceptedPrivacyPolicy`<br>`HKCU\Software\Microsoft\Input\TIPC` → `Enabled` | `REG_DWORD` | `1`<br>`1`<br>`0`<br>`0`<br>`0` | Restore snapshot (`0`, `0`, `1`, `1`, `1`) | Stops Windows from harvesting keystrokes, handwriting, and contacts for cloud personalization; normal keyboard, touch keyboard, and `Win+.` emoji picker remain unaffected. |
| `[NEW]` | **Disable Bluetooth Telemetry Task (`BthSQM`)** | Scheduled Task: `\Microsoft\Windows\Bluetooth\BthSQM` | Task | `Disable-ScheduledTask` | `Enable-ScheduledTask` | Pure Bluetooth Service Quality Management telemetry; Bluetooth audio, mice, and controllers are 100% unaffected. |
| `[PROMOTE]` | **Disable Missed Telemetry/Maps Tasks from `04-debloat`** | `\Microsoft\Windows\Maps\MapsToastTask`<br>`\Microsoft\Windows\Maps\MapsUpdateTask`<br>`\Microsoft\Windows\Power Efficiency Diagnostics\AnalyzeSystem`<br>`\Microsoft\Windows\CloudExperienceHost\CreateObjectTask`<br>`\Microsoft\Windows\Application Experience\PcaPatchDbTask` | Task | `Disable-ScheduledTask` (if present) | `Enable-ScheduledTask` | Already verified safe in `04-debloat-telemetry-services.md` but omitted from `00-MASTER-SPEC.md` Section 4. |

### 4.2 Tier 2 — Explicit Opt-In

| Tag | Tweak | Registry Path / Task Path | Type | Value / Action | Revert Path | Why Tier 2 (Not Tier 1) |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| `[NEW]` | **Disable Clipboard Cloud Sync** | `HKLM\SOFTWARE\Policies\Microsoft\Windows\System` → `AllowCrossDeviceClipboard` | `REG_DWORD` | `0` | Delete value | Stops syncing clipboard to Microsoft cloud while keeping local `Win+V` clipboard history intact. Opt-in because multi-PC/Phone Link users may rely on cloud clipboard sync. *(Never disable local `AllowClipboardHistory`.)* |
| `[NEW]` | **Disable Cross-Device Experience & Phone Link** | `HKLM\SOFTWARE\Policies\Microsoft\Windows\System` → `EnableMmx`<br>`HKCU\Software\Microsoft\Windows\CurrentVersion\Mobility` → `CrossDeviceEnabled` | `REG_DWORD` | `0`<br>`0` | Delete `EnableMmx`; set `CrossDeviceEnabled=1` | Stops `CrossDeviceService` / Phone Link background noise and Start Menu mobile panel. Opt-in because it disconnects Phone Link if the user pairs a phone. |
| `[NEW]` | **Disable Family Safety Tasks** | `\Microsoft\Windows\FamilySafety\FamilySafetyMonitor`<br>`\Microsoft\Windows\FamilySafety\FamilySafetyRefreshTask` | Task | `Disable-ScheduledTask` | `Enable-ScheduledTask` | Safe on adult/solo PCs, but **breaks Microsoft Family Safety parental controls** on shared/child machines — must be opt-in. |

---

## 5. Tier 3 — Rejected / Unsafe / Do Not Include

| Candidate Tweak | Classification | Exact Reason Rejected |
| :--- | :--- | :--- |
| **Global UWP Background App Kill** (`HKCU\...\BackgroundAccessApplications\GlobalUserDisabled=1` & `HKLM\SOFTWARE\Policies\Microsoft\Windows\AppPrivacy\LetAppsRunInBackground=2`) | **Tier 3 (Unsafe)** | **Breaks core Windows features:** stops Windows Push Notification Services (WNS) toast alerts, breaks Microsoft Store automatic app/license updates, breaks Xbox Game Bar invites/DRM background hooks, and breaks Windows Clock alarms & timers. Users should restrict individual bloat apps via Settings or remove bloat AppX packages instead. |
| **`XblGameSaveTask` & `XblGameSaveTaskLogon`** (`\Microsoft\XblGameSave\*`) | **Tier 3 (Do Not Touch by Default)** | **Breaks Xbox / Microsoft Store / Game Pass cloud saves.** Must remain enabled by default on all gaming systems (only ever touch if user explicitly selects an opt-in "Remove all Xbox/Game Pass features" toggle). |
| **`AutoEndTasks = 1`** or **`WaitToKillAppTimeout < 2000`** | **Tier 3 (Unsafe)** | Force-kills applications on shutdown without giving editors, games, or databases time to flush state to disk — risks **unsaved work and save-file corruption**. |
| **`MenuShowDelay = "0"`** | **Tier 3 (Preference/Jitter)** | Instant 0 ms hover triggers cascading submenus accidentally while sweeping the cursor; `"100"` delivers the same perceived speed without UI jitter. |
| **Force-removing `WindowsBackup` inbox AppX / System package** | **Tier 3 (Unsafe)** | Leaves broken links in Settings and can cause servicing/DISM errors on 24H2/25H2 cumulative updates. Suppress nags via policy/HKCU flags instead. |
| **Disabling `MicrosoftEdgeUpdateTaskMachine*` tasks** | **Tier 3 (Unsafe)** | Starves **Edge WebView2** of critical Chromium security patches (WebView2 is used by Windows Settings, Discord, Office, and third-party apps). |
| **Obsolete Edge Policies** (`EdgeCollectionsEnabled`, `EdgeDiscoverEnabled`, `EdgeWalletCheckoutEnabled`) | **Tier 3 (Obsolete)** | Officially deprecated/retired by Microsoft in modern Edge; writing dead policy keys adds registry clutter with no effect. |
| **Disabling local Clipboard History (`AllowClipboardHistory = 0`)** | **Tier 3 (Bad UX)** | Breaks `Win + V` local clipboard history, a widely used productivity feature with negligible overhead. Only cloud sync (`AllowCrossDeviceClipboard = 0`) belongs in Tier 2. |

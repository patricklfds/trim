# Windows 10/11 Debloat, Telemetry, Privacy, Services & Prior Art Comparison (2024–2026)

> **Scope:** Deep technical reference for a single-file, one-click Windows 10/11 PC optimizer that maximizes safe performance, gaming latency, privacy, and debloating **without crossing the stability, security, or compatibility boundary**.

Every item is classified into one of three strict tiers:
1. **PROVEN SAFE TO REMOVE / DISABLE** — Safe for default one-click execution across virtually all gaming and desktop systems; zero breakage to Windows Update, Store, Game Pass, anti-cheats, codecs, winget, WebView2, or Windows Security; fully reversible.
2. **CONDITIONAL / OPTIONAL** — Safe *only* when user intent or hardware profile matches (e.g., OneDrive, Edge, Xbox Game Bar on non-X3D vs. dual-CCD AMD X3D CPUs, Copilot/Recall, Print Spooler, Bluetooth). Must be opt-in or hardware-guarded.
3. **DO NOT TOUCH** — Hard allowlist / never-modify boundary. Removal or disabling breaks Windows Update, Microsoft Store, Game Pass, kernel anti-cheats (Vanguard, EAC, BattlEye, Ricochet), media codecs, `winget`, WebView2, Windows Security, or Windows Hello.

---

## 1. AppX & Provisioned Package Management

### Removal & Provisioning Mechanics
Always remove **both** the installed package (`Remove-AppxPackage`) and the provisioned package (`Remove-AppxProvisionedPackage -Online`) so Windows does not re-provision the app for new user profiles or after feature updates. Always enforce an **explicit allowlist guard** before invoking removal.

```powershell
# Safe removal helper pattern (with allowlist guard)
function Remove-SafeAppx {
    param([string[]]$Patterns, [string[]]$ProtectedAllowlist)
    foreach ($pat in $Patterns) {
        Get-AppxPackage -AllUsers -Name $pat -ErrorAction SilentlyContinue | Where-Object {
            $name = $_.Name
            -not ($ProtectedAllowlist | Where-Object { $name -like $_ })
        } | ForEach-Object {
            Remove-AppxPackage -Package $_.PackageFullName -AllUsers -ErrorAction SilentlyContinue
        }
        Get-AppxProvisionedPackage -Online -ErrorAction SilentlyContinue | Where-Object {
            $dname = $_.DisplayName
            ($dname -like $pat) -and -not ($ProtectedAllowlist | Where-Object { $dname -like $_ })
        } | ForEach-Object {
            Remove-AppxProvisionedPackage -Online -PackageName $_.PackageName -ErrorAction SilentlyContinue | Out-Null
        }
    }
}
```

### 1.1 TIER 1 — PROVEN SAFE TO REMOVE (Default One-Click)

These are consumer promotional stubs, MSN/Bing ad feeds, trialware, and standalone telemetry/marketing apps with zero OS, gaming, or runtime dependencies.

| Package Pattern | App Name | Why Safe to Remove | Revert Method |
| :--- | :--- | :--- | :--- |
| `Microsoft.BingNews` | Microsoft News | Ad-driven MSN feed; background refresh | `winget install 9WZDNCRFHVFW` (Store) |
| `Microsoft.BingWeather` | MSN Weather | Background tile/feed polling | `winget install 9WZDNCRFJ3Q2` |
| `Microsoft.BingFinance` | MSN Money | Promotional finance app | Microsoft Store |
| `Microsoft.BingSports` | MSN Sports | Promotional sports app | Microsoft Store |
| `Microsoft.BingSearch` | Bing Web Search Ext. | Web search integration stub | Microsoft Store |
| `Microsoft.GetHelp` | Get Help | Support web-wrapper | `winget install 9PKDZBMV1H3T` |
| `Microsoft.Getstarted` | Microsoft Tips | Onboarding/promotional tips | Microsoft Store |
| `Microsoft.WindowsFeedbackHub` | Feedback Hub | Telemetry/feedback submission UI | `winget install 9NBLGGH4R32N` |
| `Microsoft.MicrosoftSolitaireCollection` | Solitaire Collection | Ad-supported preinstalled game | `winget install 9WZDNCRFHWD2` |
| `Microsoft.People` | Microsoft People | Legacy contacts stub | Microsoft Store |
| `Microsoft.549981C3F5F10` | Legacy Cortana | Deprecated voice assistant | Deprecated by Microsoft |
| `Microsoft.MixedReality.Portal` | Mixed Reality Portal | Deprecated WMR app (removed in 24H2) | Deprecated |
| `Microsoft.3DBuilder` / `Microsoft.Microsoft3DViewer` / `Microsoft.Print3D` | 3D Viewer / Builder | Legacy consumer 3D apps | Microsoft Store |
| `Microsoft.SkypeApp` | Skype (Consumer) | Deprecated consumer Skype | Microsoft Store |
| `Microsoft.MicrosoftOfficeHub` | Microsoft 365 / Office Hub | Promotional Office upsell wrapper | `winget install 9WZDNCRD29V9` |
| `Microsoft.Todos` | Microsoft To Do | Optional consumer app | `winget install 9NBLGGH5R558` |
| `Microsoft.PowerAutomateDesktop` | Power Automate | Enterprise RPA bloat on consumer PCs | `winget install 9NFTCH6J7FHV` |
| `Clipchamp.Clipchamp` | Clipchamp Video Editor | Heavy Electron/web video editor stub | `winget install 9P1J8S7CCWWT` |
| `MicrosoftCorporationII.QuickAssist` | Quick Assist | Remote assistance app (also an abuse vector) | `winget install 9P7BP5VNWKX5` |
| `Microsoft.ZuneMusic` / `Microsoft.ZuneVideo` | Legacy Groove / Movies & TV | Legacy media stubs (keep codecs!) | Microsoft Store |
| `Microsoft.WindowsMaps` | Windows Maps | Deprecated offline maps app | Microsoft Store |
| `Microsoft.GamingApp` *(NO — see Tier 2/3!)* | — | *Do NOT put in Tier 1; breaks Xbox app* | — |
| `Disney.37853FC22B2CE`, `SpotifyAB.SpotifyMusic`, `BytedancePte.Ltd.TikTok`, `Facebook.*`, `king.com.*`, `2FE3CB00.PicsArt*`, `Clipchamp.*`, `AmazonVideo.PrimeVideo` | OEM / Store Promotional Stubs | Pure sponsored trial/stub apps | Reinstall via Store or `winget` |

### 1.2 TIER 2 — CONDITIONAL / OPTIONAL (Opt-In or Hardware-Guarded)

| Component / Package | Consideration & Breakage Risk | Recommended Handling | Revert Method |
| :--- | :--- | :--- | :--- |
| **`Microsoft.XboxGamingOverlay`** (Xbox Game Bar) | **CRITICAL 2024–2026 HARDWARE CAVEAT:** On **AMD Ryzen dual-CCD X3D CPUs** (7900X3D, 7950X3D, 9900X3D, 9950X3D), AMD's 3D V-Cache Performance Optimizer driver (`amd3dvcacheSvc`) relies on **Xbox Game Bar + Game Mode + PresenceWriter** to detect games and park the non-V-Cache CCD (CCD1). Removing Xbox Game Bar breaks X3D core parking and causes severe stuttering and FPS loss. | **Auto-detect CPU:** NEVER remove on AMD X3D CPUs. On non-X3D systems, prefer disabling DVR/background recording via registry (`AppCaptureEnabled = 0`) rather than uninstalling the package, OR offer package removal as opt-in only. | `winget install 9NZKPSTSNW4P` (Xbox Game Bar) |
| **`Microsoft.Copilot` / `Microsoft.Windows.Ai.Copilot.Provider`** | Safe to remove if user does not use Copilot. In Win11 24H2/25H2, Copilot is a standalone AppX + policy. | Default-off via policy (`TurnOffWindowsCopilot = 1`); package removal as safe opt-in or default with easy restore. | `winget install 9NHT9RB2F4HD` + remove policy key |
| **Windows Recall (`Recall` optional feature)** | Only active on Copilot+ PCs (NPU), but binaries ship on 24H2+. Policy disable is 100% safe; DISM removal (`Disable-WindowsOptionalFeature -Online -FeatureName Recall`) is clean on 24H2+. | **Disable via Policy in Tier 1** (`DisableAIDataAnalysis = 1`, `AllowRecallEnablement = 0`). Offer DISM feature removal in Tier 2 (requires reboot). | `Enable-WindowsOptionalFeature -Online -FeatureName Recall` |
| **OneDrive (`OneDriveSetup.exe`)** | Many users rely on OneDrive Desktop/Documents Known Folder Move (KFM). Blindly uninstalling can confuse users whose files are cloud-only placeholders. | **NEVER auto-remove in one-click.** Offer as explicit opt-in toggle after checking if KFM/sync is active. | `winget install Microsoft.OneDrive` |
| **Microsoft Edge** | **Do NOT uninstall Edge** in a safe one-click tool (breaks WebView2 updates in some builds, Windows Widgets/Sign-in flows, and causes Windows Update reinstall loops). | **Tier 1:** Disable Startup Boost & Background Mode via official Enterprise Policies. **Tier 2:** Never force-delete Edge binaries; leave uninstall to advanced users only. | Remove `HKLM\SOFTWARE\Policies\Microsoft\Edge` keys |
| **`Microsoft.YourPhone`** (Phone Link) | Runs background sync if paired; useless if not used. | Opt-in removal. | `winget install 9NMPJ99VJBWV` |
| **`Microsoft.WindowsCommunicationsApps` / `Microsoft.OutlookForWindows`** | Mail & Calendar / New Outlook. | Opt-in removal (some users rely on it). | `winget install 9NRX63209R7B` |
| **`Microsoft.Windows.Photos`, `Microsoft.ScreenSketch` (Snipping Tool), `Microsoft.WindowsCalculator`, `Microsoft.WindowsNotepad`, `Microsoft.Paint`, `Microsoft.WindowsSoundRecorder`, `Microsoft.WindowsTerminal`, `Microsoft.WindowsCamera`** | Core everyday user utilities. | **Keep by default.** Never strip in one-click debloat. | Microsoft Store / `winget` |
| **`Microsoft.GamingApp` (Xbox App), `Microsoft.Xbox.TCUI`, `Microsoft.XboxIdentityProvider`, `Microsoft.XboxSpeechToTextOverlay`** | Required for **Xbox Game Pass**, Play Anywhere, and Microsoft Store game auth. | **Keep by default** on gaming PCs; only remove if user explicitly selects "I do not use Xbox / Game Pass". | Microsoft Store (`9MV0B5HZVK9Z` for Xbox App) |

### 1.3 TIER 3 — DO NOT TOUCH (Hard Protected Allowlist)

Never remove, disable, or strip permissions on any of the following packages:

| Package Pattern | Component | What Breaks If Removed |
| :--- | :--- | :--- |
| `Microsoft.WindowsStore*`, `Microsoft.StorePurchaseApp*`, `Microsoft.Services.Store.Engagement*` | Microsoft Store & Licensing | Breaks Store downloads, UWP app updates, Game Pass licensing, and paid app entitlements. |
| `Microsoft.DesktopAppInstaller*` | `winget` / App Installer | Breaks `winget` CLI, `.msix`/`.appx` double-click installation, and modern package management. |
| `Microsoft.SecHealthUI*`, `Microsoft.Windows.SecHealthUI*` | Windows Security UI | Breaks Windows Security dashboard, Sysprep, and Defender management UI. |
| `Microsoft.Web.WebView2*`, `MicrosoftEdgeWebView2Runtime` | WebView2 Runtime | Breaks Settings app panels, Discord/Slack/Teams/Office embedded UIs, and third-party apps. |
| `Microsoft.HEIFImageExtension*`, `Microsoft.HEVCVideoExtension*`, `Microsoft.VP9VideoExtensions*`, `Microsoft.WebMediaExtensions*`, `Microsoft.WebpImageExtension*`, `Microsoft.AV1VideoExtension*`, `Microsoft.RawImageExtension*`, `Microsoft.MPEG2VideoExtension*` | Native Media Codecs | Breaks video playback, HEIC iPhone photos, VP9/AV1 hardware decode, and video editors. |
| `Microsoft.VCLibs*`, `Microsoft.UI.Xaml*`, `Microsoft.NET.Native*`, `Microsoft.WindowsAppRuntime*`, `Microsoft.DirectXRuntime*` | Core UWP/WinUI Runtimes | Breaks modern Windows Settings, Terminal, Store apps, and third-party WinUI3 apps. |
| `Microsoft.GamingServices*` | Gaming Services | Breaks Xbox Game Pass installs, updates, and game launches (often unrecoverable without Store repair). |
| `Microsoft.AAD.BrokerPlugin*`, `Microsoft.AccountsControl*`, `Microsoft.Windows.CloudExperienceHost*`, `Microsoft.CredDialogHost*` | Auth & Account Brokers | Breaks Microsoft Account sign-in, Xbox login, OAuth prompts, and Windows Hello. |
| `Microsoft.Windows.ShellExperienceHost*`, `Microsoft.Windows.StartMenuExperienceHost*`, `MicrosoftWindows.Client.CBS*`, `MicrosoftWindows.Client.Core*` | Windows Shell / Taskbar / Start | Breaks Start Menu, Taskbar, Action Center, and Settings. |
| `Microsoft.BioEnrollment*`, `Microsoft.LockApp*` | Biometrics & Lock Screen | Breaks Windows Hello fingerprint/face enrollment and Lock Screen stability. |
| `NVIDIACorp.*`, `AMD.*`, `Intel.*`, `RealtekSemiconductorCorp.*` | Hardware Control Panels | Breaks NVIDIA Control Panel, AMD Software, Intel Graphics Command Center, and Realtek Audio Console. |

---

## 2. Telemetry, Privacy, Ads, AI & Edge Policies (Registry)

Using **official Group Policy / CSP registry paths** (`HKLM\SOFTWARE\Policies\...`) is far superior to hacking binary permissions or deleting system files: policies survive minor updates cleanly, never trigger SFC/DISM corruption, and revert cleanly by deleting the policy value.

> **Important Note on `AllowTelemetry = 0`:** On Windows 10/11 Home & Pro, setting `AllowTelemetry = 0` (Security/Off) is clamped by Windows to `1` (Required/Basic) unless running Enterprise/Education/LTSC, **which is still completely safe** and reduces telemetry to the minimum allowed level without breaking Windows Update or Insider/Store checks.

### 2.1 TIER 1 — PROVEN SAFE REGISTRY POLICIES (Default One-Click)

| Category | Registry Path | Value Name | Type | Safe Value | Effect | Revert Action |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| **Telemetry** | `HKLM\SOFTWARE\Policies\Microsoft\Windows\DataCollection` | `AllowTelemetry` | `DWORD` | `0` | Minimizes diagnostic telemetry to Security/Basic floor | Delete value (or set `3`) |
| **Telemetry** | `HKLM\SOFTWARE\Policies\Microsoft\Windows\DataCollection` | `DoNotShowFeedbackNotifications` | `DWORD` | `1` | Suppresses Windows feedback popups | Delete value |
| **Telemetry** | `HKCU\Software\Microsoft\Siuf\Rules` | `NumberOfSIUFInPeriod` | `DWORD` | `0` | Disables feedback frequency prompts | Delete value |
| **Consumer Features** | `HKLM\SOFTWARE\Policies\Microsoft\Windows\CloudContent` | `DisableWindowsConsumerFeatures` | `DWORD` | `1` | Stops silent auto-install of promoted Store apps (Candy Crush, TikTok, etc.) | Delete value |
| **Cloud Tips / Spotlight** | `HKLM\SOFTWARE\Policies\Microsoft\Windows\CloudContent` | `DisableSoftLanding` | `DWORD` | `1` | Disables Windows tips & tricks notifications | Delete value |
| **Cloud Content** | `HKLM\SOFTWARE\Policies\Microsoft\Windows\CloudContent` | `DisableCloudOptimizedContent` | `DWORD` | `1` | Disables cloud-injected Start/Taskbar promo content | Delete value |
| **Start Bing Search** | `HKLM\SOFTWARE\Policies\Microsoft\Windows\Explorer` | `DisableSearchBoxSuggestions` | `DWORD` | `1` | Stops Bing web suggestions in Start/Search box | Delete value |
| **Start Bing Search** | `HKLM\SOFTWARE\Policies\Microsoft\Windows\Windows Search` | `DisableWebSearch` | `DWORD` | `1` | Disables Bing web search in Start Menu | Delete value |
| **Start Bing Search** | `HKLM\SOFTWARE\Policies\Microsoft\Windows\Windows Search` | `ConnectedSearchUseWeb` | `DWORD` | `0` | Blocks connected web search queries | Delete value |
| **Search Highlights** | `HKLM\SOFTWARE\Policies\Microsoft\Windows\Windows Search` | `EnableDynamicContentInWSB` | `DWORD` | `0` | Removes Search Highlights icons/ads in search box | Delete value |
| **Search Bing (HKCU)** | `HKCU\Software\Microsoft\Windows\CurrentVersion\Search` | `BingSearchEnabled` | `DWORD` | `0` | User-level Bing search disable | Set `1` or delete |
| **Widgets / News & Interests (Win11)** | `HKLM\SOFTWARE\Policies\Microsoft\Dsh` | `AllowNewsAndInterests` | `DWORD` | `0` | Disables Windows 11 Widgets board & background WebView2 process | Delete value |
| **News & Interests (Win10)** | `HKLM\SOFTWARE\Policies\Microsoft\Windows\Windows Feeds` | `EnableFeeds` | `DWORD` | `0` | Disables Windows 10 News & Interests taskbar feed | Delete value |
| **Activity History** | `HKLM\SOFTWARE\Policies\Microsoft\Windows\System` | `EnableActivityFeed` | `DWORD` | `0` | Disables cross-device Activity Feed | Delete value |
| **Activity History** | `HKLM\SOFTWARE\Policies\Microsoft\Windows\System` | `PublishUserActivities` | `DWORD` | `0` | Stops recording local activity history | Delete value |
| **Activity History** | `HKLM\SOFTWARE\Policies\Microsoft\Windows\System` | `UploadUserActivities` | `DWORD` | `0` | Stops uploading activity history to Microsoft | Delete value |
| **Advertising ID** | `HKLM\SOFTWARE\Policies\Microsoft\Windows\AdvertisingInfo` | `DisabledByGroupPolicy` | `DWORD` | `1` | Disables Advertising ID system-wide | Delete value |
| **Advertising ID (HKCU)** | `HKCU\Software\Microsoft\Windows\CurrentVersion\AdvertisingInfo` | `Enabled` | `DWORD` | `0` | Disables per-user Advertising ID | Set `1` |
| **Tailored Experiences** | `HKCU\Software\Microsoft\Windows\CurrentVersion\Privacy` | `TailoredExperiencesWithDiagnosticDataEnabled` | `DWORD` | `0` | Stops personalized ads/tips from diagnostic data | Set `1` |
| **Tailored Experiences (Policy)** | `HKLM\SOFTWARE\Policies\Microsoft\Windows\CloudContent` | `DisableTailoredExperiencesWithDiagnosticData` | `DWORD` | `1` | Policy-level tailored experiences disable | Delete value |
| **Ads & Suggestions (CDM)** | `HKCU\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager` | `ContentDeliveryAllowed` | `DWORD` | `0` | Stops Content Delivery Manager ads | Set `1` |
| **Ads & Suggestions (CDM)** | `HKCU\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager` | `SilentInstalledAppsEnabled` | `DWORD` | `0` | Stops silent background app installs | Set `1` |
| **Ads & Suggestions (CDM)** | `HKCU\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager` | `SystemPaneSuggestionsEnabled` | `DWORD` | `0` | Disables Start pane app suggestions | Set `1` |
| **Ads & Suggestions (CDM)** | `HKCU\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager` | `SubscribedContent-338388Enabled` | `DWORD` | `0` | Disables Start Menu suggestions | Set `1` |
| **Ads & Suggestions (CDM)** | `HKCU\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager` | `SubscribedContent-338389Enabled` | `DWORD` | `0` | Disables Windows tips & suggestions | Set `1` |
| **Ads & Suggestions (CDM)** | `HKCU\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager` | `SubscribedContent-338393Enabled` | `DWORD` | `0` | Disables suggested content in Settings app | Set `1` |
| **Ads & Suggestions (CDM)** | `HKCU\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager` | `SubscribedContent-353694Enabled` | `DWORD` | `0` | Disables Settings app promo banners | Set `1` |
| **Ads & Suggestions (CDM)** | `HKCU\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager` | `SubscribedContent-353696Enabled` | `DWORD` | `0` | Disables Settings app promo banners (variant) | Set `1` |
| **Ads & Suggestions (CDM)** | `HKCU\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager` | `SubscribedContent-310093Enabled` | `DWORD` | `0` | Disables "Welcome Experience" after updates | Set `1` |
| **Ads & Suggestions (CDM)** | `HKCU\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager` | `RotatingLockScreenOverlayEnabled` | `DWORD` | `0` | Removes lock screen facts/tips/ads | Set `1` |
| **Start Recommendations** | `HKCU\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced` | `Start_IrisRecommendations` | `DWORD` | `0` | Disables Start Menu "Recommended" promotional tips (Win11) | Set `1` |
| **File Explorer Ads** | `HKCU\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced` | `ShowSyncProviderNotifications` | `DWORD` | `0` | Removes OneDrive/promo banners in File Explorer | Set `1` |
| **Delivery Optimization P2P** | `HKLM\SOFTWARE\Policies\Microsoft\Windows\DeliveryOptimization` | `DODownloadMode` | `DWORD` | `0` | Disables P2P upload of Windows Updates to internet peers (HTTP only, preserves WU & Store!) | Delete value |
| **Windows Recall (Policy)** | `HKLM\SOFTWARE\Policies\Microsoft\Windows\WindowsAI` | `DisableAIDataAnalysis` | `DWORD` | `1` | Disables Recall screen snapshots & AI data analysis (24H2/25H2) | Delete value |
| **Windows Recall (Policy)** | `HKLM\SOFTWARE\Policies\Microsoft\Windows\WindowsAI` | `AllowRecallEnablement` | `DWORD` | `0` | Blocks Recall activation on supported devices | Delete value |
| **Edge Startup Boost** | `HKLM\SOFTWARE\Policies\Microsoft\Edge` | `StartupBoostEnabled` | `DWORD` | `0` | Stops Edge from pre-launching background processes at login | Delete value |
| **Edge Background Mode** | `HKLM\SOFTWARE\Policies\Microsoft\Edge` | `BackgroundModeEnabled` | `DWORD` | `0` | Stops Edge from lingering in RAM after closing all windows | Delete value |
| **Edge Sidebar / Shopping** | `HKLM\SOFTWARE\Policies\Microsoft\Edge` | `HubsSidebarEnabled` / `EdgeShoppingAssistantEnabled` | `DWORD` | `0` | Disables Edge Sidebar/Copilot pane & Shopping Assistant | Delete value |

> **Tip on Edge Policies:** Using `HKLM\SOFTWARE\Policies\Microsoft\Edge\Recommended` instead of `...\Edge` sets the default to `0` while still letting the user re-enable it in `edge://settings/system` if they ever want to. For a one-click optimizer with a built-in Revert button, `...\Edge` is standard and deterministic.

### 2.2 TIER 2 — CONDITIONAL REGISTRY POLICIES

| Category | Registry Path | Value Name | Safe Value | Condition | Revert Action |
| :--- | :--- | :--- | :--- | :--- | :--- |
| **Windows Copilot** | `HKLM\SOFTWARE\Policies\Microsoft\Windows\WindowsCopilot` | `TurnOffWindowsCopilot` | `1` | Opt-in (or default-on with opt-out if user uses Copilot) | Delete value |
| **Windows Copilot (HKCU)** | `HKCU\Software\Policies\Microsoft\Windows\WindowsCopilot` | `TurnOffWindowsCopilot` | `1` | Same as above | Delete value |
| **GameDVR Background Capture** | `HKCU\Software\Microsoft\Windows\CurrentVersion\GameDVR` & `HKCU\System\GameConfigStore` | `AppCaptureEnabled` = `0`, `GameDVR_Enabled` = `0` | `0` | **Safe on non-X3D CPUs.** On dual-CCD AMD X3D (7900X3D/7950X3D/9900X3D/9950X3D), keep Game Bar enabled or verify core parking still triggers! | Set both to `1` |

---

## 3. Scheduled Tasks Safe to Disable

All tasks below are pure telemetry, Customer Experience Improvement Program (CEIP), compatibility surveying (`CompatTelRunner.exe`, notorious for 100% disk/CPU spikes), or feedback triggers.

### 3.1 TIER 1 — PROVEN SAFE TO DISABLE

| Full Scheduled Task Path | Purpose | Impact of Disabling |
| :--- | :--- | :--- |
| `\Microsoft\Windows\Application Experience\Microsoft Compatibility Appraiser` | Runs `CompatTelRunner.exe` to scan apps/drivers for telemetry & upgrade readiness | Eliminates major background CPU/disk spikes; Windows Update still works normally |
| `\Microsoft\Windows\Application Experience\ProgramDataUpdater` | Collects program telemetry data | None |
| `\Microsoft\Windows\Application Experience\StartupAppTask` | Scans startup apps for telemetry | None |
| `\Microsoft\Windows\Application Experience\PcaPatchDbTask` | Program Compatibility Assistant telemetry | None |
| `\Microsoft\Windows\Customer Experience Improvement Program\Consolidator` | Collects & sends CEIP usage data | None |
| `\Microsoft\Windows\Customer Experience Improvement Program\UsbCeip` | Collects USB device telemetry | None |
| `\Microsoft\Windows\Customer Experience Improvement Program\KernelCeipTask` | Collects kernel CEIP metrics (Win10) | None |
| `\Microsoft\Windows\Feedback\Siuf\DmClient` | Feedback Hub prompt trigger | None |
| `\Microsoft\Windows\Feedback\Siuf\DmClientOnScenarioDownload` | Feedback prompt on scenario download | None |
| `\Microsoft\Windows\DiskDiagnostic\Microsoft-Windows-DiskDiagnosticDataCollector` | Sends disk diagnostic telemetry | None (SMART/chkdsk unaffected) |
| `\Microsoft\Windows\Power Efficiency Diagnostics\AnalyzeSystem` | Periodic power telemetry analysis | None |
| `\Microsoft\Windows\CloudExperienceHost\CreateObjectTask` | Cloud onboarding/OOBE promo task | None |
| `\Microsoft\Windows\Maps\MapsToastTask` | Offline Maps notification | None |
| `\Microsoft\Windows\Maps\MapsUpdateTask` | Offline Maps background updater | None |
| `\Microsoft\Windows\Windows Error Reporting\QueueReporting` | Uploads WER crash dump queues | None (local crash dumps still work) |

**Apply & Revert Commands:**
```powershell
# Disable safely (only if task exists)
$task = Get-ScheduledTask -TaskPath $path -TaskName $name -ErrorAction SilentlyContinue
if ($task) { Disable-ScheduledTask -InputObject $task | Out-Null }

# Revert
if ($task) { Enable-ScheduledTask -InputObject $task | Out-Null }
```

### 3.2 TIER 3 — SCHEDULED TASKS DO NOT TOUCH
- `\Microsoft\Windows\Windows Defender\*` (Antivirus scans & signature updates)
- `\Microsoft\Windows\WindowsUpdate\*` & `\Microsoft\Windows\UpdateOrchestrator\*` (Security updates)
- `\Microsoft\Windows\Defrag\ScheduledDefrag` (Handles SSD TRIM / retrim optimization — disabling degrades SSD performance!)
- `\Microsoft\Windows\Autochk\Proxy` (Leave alone — tied to filesystem integrity checks; minimal overhead)
- `\Microsoft\Windows\Time Synchronization\*` (Clock drift breaks TLS, Kerberos, and anti-cheats)

---

## 4. Windows Services Classification

**Golden Rule of Service Optimization:** Prefer `Manual` (`Demand`) over `Disabled` whenever a service might ever be needed on demand. `Manual` consumes **0% CPU and 0 MB RAM** until explicitly triggered, while avoiding cryptic error codes if an app requests it. Always snapshot each service's original `StartType` to a JSON rollback file before modifying.

### 4.1 TIER 1 — PROVEN SAFE TO DISABLE / SET TO MANUAL (Default One-Click)

| Service Name | Display Name | Recommended State | Default State | Why Safe | Revert Command |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `DiagTrack` | Connected User Experiences and Telemetry | `Disabled` | Automatic | Primary Microsoft telemetry collector; safe to disable without breaking WU, Store, or Game Pass | `Set-Service DiagTrack -StartupType Automatic; Start-Service DiagTrack` |
| `dmwappushservice` | Device Management WAP Push Message Routing | `Disabled` | Manual/Auto | Telemetry/MDM push routing; unused on consumer desktops | `Set-Service dmwappushservice -StartupType Manual` |
| `RetailDemo` | Retail Demo Service | `Disabled` | Manual | Retail store kiosk mode only | `Set-Service RetailDemo -StartupType Manual` |
| `MapsBroker` | Downloaded Maps Manager | `Disabled` | Automatic (Delayed) | Offline Windows Maps cache | `Set-Service MapsBroker -StartupType Automatic` |
| `WerSvc` | Windows Error Reporting Service | `Manual` | Manual | Leave on `Manual` (or `Disabled` if user wants zero WER uploads); `Manual` has zero idle cost | `Set-Service WerSvc -StartupType Manual` |
| `TrkWks` | Distributed Link Tracking Client | `Manual` | Automatic | Tracks moved NTFS links across domain networks; unnecessary on home PCs | `Set-Service TrkWks -StartupType Automatic` |
| `Fax` | Fax | `Disabled` | Manual | Obsolete fax modem service | `Set-Service Fax -StartupType Manual` |
| `RemoteRegistry` | Remote Registry | `Disabled` | Disabled/Manual | Security risk; unused on home PCs | `Set-Service RemoteRegistry -StartupType Disabled` |
| `WMPNetworkSvc` | Windows Media Player Network Sharing | `Disabled` | Manual | Legacy WMP DLNA sharing | `Set-Service WMPNetworkSvc -StartupType Manual` |
| `DiagSvc` / `diagnosticshub.standardcollector.service` | Diagnostics Hub Standard Collector | `Manual` | Manual | Only needed for VS profiling | `Set-Service diagnosticshub.standardcollector.service -StartupType Manual` |
| `WalletService` | WalletService | `Disabled` | Manual | Deprecated Microsoft Pay/NFC wallet | `Set-Service WalletService -StartupType Manual` |
| `wisvc` | Windows Insider Service | `Manual` | Manual | Only needed if enrolled in Windows Insider | `Set-Service wisvc -StartupType Manual` |
| `lfsvc` | Geolocation Service | `Manual` | Manual | On-demand only | `Set-Service lfsvc -StartupType Manual` |

### 4.2 TIER 2 — CONDITIONAL / OPTIONAL SERVICES (Never Auto-Disable)

| Service Name | Display Name | Condition to Disable/Manual | What Breaks If Disabled Blindly |
| :--- | :--- | :--- | :--- |
| `Spooler` | Print Spooler | Only if user **never prints** AND never uses "Microsoft Print to PDF" | All physical printers, network printers, and Print-to-PDF |
| `bthserv`, `BthAvctpSvc`, `BTAGService` | Bluetooth Support / Audio Gateway | Only if PC has no Bluetooth or user never uses BT peripherals | Bluetooth mice, keyboards, headphones, Xbox/PS5 wireless controllers |
| `PhoneSvc` | Phone Service | Only if user never uses Phone Link | Phone Link calls/SMS |
| `WSearch` | Windows Search (Indexer) | **Leave Automatic by default!** Only disable if user uses Everything Search and accepts slow Start/Outlook/Explorer search | Start Menu app search, File Explorer search, Outlook search, Settings search |
| `SysMain` | SysMain (Superfetch) | **Leave Automatic by default on modern Windows 10/11.** On NVMe SSDs it uses minimal resources and accelerates app cold starts; only disable on low-RAM HDD systems experiencing 100% disk thrash | Slightly slower cold-start of frequently used apps |
| `TabletInputService` / `TextInputManagementService` | Touch Keyboard & Handwriting | Only on non-touch desktops (note: breaks Win+`.` emoji picker on some Win10/11 builds — best left untouched!) | Emoji picker (`Win + .`), touchscreens, pen/drawing tablets |

### 4.3 TIER 3 — SERVICES DO NOT TOUCH (Protected Allowlist)

| Subsystem | Service Names | What Breaks If Disabled |
| :--- | :--- | :--- |
| **Windows Security / Defender** | `WinDefend`, `SecurityHealthService`, `wscsvc`, `Sense`, `WdNisSvc`, `mpssvc` (Firewall), `BFE` (Base Filtering Engine) | Breaks Windows Security, Firewall, anti-malware, and triggers anti-cheat/Enterprise compliance failures. |
| **Windows Update & Servicing** | `wuauserv`, `UsoSvc`, `WaaSMedicSvc`, `BITS`, `CryptSvc`, `TrustedInstaller`, `msiserver`, `DoSvc` (leave DoSvc running; control P2P via `DODownloadMode=0` policy instead!) | Breaks security patches, Store app downloads, root certificate updates, and causes anti-cheat "outdated OS" blocks. |
| **Microsoft Store & Game Pass** | `InstallService`, `LicenseManager`, `ClipSVC`, `AppXSvc`, `GamingServices`, `GamingServicesNet`, `XblAuthManager`, `XblGameSave`, `XboxNetApiSvc`, `XboxGipSvc`, `iphlpsvc` (Teredo/Xbox networking) | Breaks Store installs/updates, Game Pass game launches, cloud saves, Xbox multiplayer NAT/Teredo, and Xbox wireless controllers. |
| **Anti-Cheat & Integrity** | `vgc` (Vanguard), `EasyAntiCheat`, `EasyAntiCheat_EOS`, `BEService` (BattlEye), `TPM` / `TBS`, `CryptSvc`, `EventLog`, `WMI` (`Winmgmt`), `nsi`, `Dhcp`, `Dnscache` | Kernel anti-cheats refuse to launch games (`VAN 9001/9003`, EAC/BattlEye init errors) if EventLog, CryptSvc, TPM/TBS, or core network services are killed. |
| **Audio** | `Audiosrv`, `AudioEndpointBuilder`, `MMCSS` | Complete loss of system audio or audio crackling/high latency. |
| **Networking & Wi-Fi** | `WlanSvc`, `Netman`, `NlaSvc`, `netprofm`, `Dhcp`, `Dnscache`, `NcbService`, `WinHttpAutoProxySvc` | Loss of Wi-Fi, Ethernet, DNS resolution, or Store/Xbox connectivity. |
| **Windows Hello & Credentials** | `WbioSrvc`, `VaultSvc`, `KeyIso`, `CredentialManager`, `NgcSvc`, `NgcCtnrSvc` | Breaks PIN login, fingerprint/face unlock, and saved credentials (classic hellzerg Optimizer breakage!). |
| **Hardware & Power** | `Power`, `PlugPlay`, `DeviceInstall`, `DcomLaunch`, `RpcSs`, `SamSs`, `LSM`, `amd3dvcacheSvc` (AMD X3D) | Boot failure, broken USB/GPU drivers, or broken AMD X3D scheduling. |

---

## 5. Prior Art Gap Analysis (2024–2026)

| Tool | Architecture | What It Does Best | Common Breakages & Failure Modes |
| :--- | :--- | :--- | :--- |
| **Chris Titus Tech WinUtil** (`ChrisTitusTech/winutil`) | Open-source PowerShell + WPF GUI driven by transparent `config/tweaks.json` | Transparent JSON-defined tweaks; one-liner execution (`irm christitus.com/win \| iex`); solid "Standard" preset; integrated `winget` app installer; built-in Undo for many tweaks. | 1. **Windows Update presets** ("Security Only" / "Disable") repeatedly break WU or cause pending-update loops after 24H2 cumulative updates.<br>2. **Set Services to Manual** is overly broad for some users (can affect niche peripherals/enterprise features).<br>3. Legacy Start/Taskbar UI tweaks break after major Windows patches.<br>4. PowerShell 7 MSIX COM errors during DISM/AppX operations. |
| **Raphire Win11Debloat** (`Raphire/Win11Debloat`) | Open-source PowerShell script with `Appslist.txt` + modular `Regfiles` | **Gold standard for safe UWP/AppX debloat & AI removal (2024–2026)**; cleanest Copilot/Recall/Widgets/Bing/Telemetry handling; interactive + CLI modes; generally does not touch fragile OS services or WU. | 1. Broad app presets can strip Xbox/Store dependencies if users aren't careful.<br>2. Does **not** cover gaming latency, power plans, network/GPU/storage tuning, or service tuning.<br>3. Windows cumulative updates periodically revert HKCU tweaks without an automated re-apply/status check. |
| **AtlasOS** (AME Wizard Playbook) | Destructive AME Wizard Playbook applied over fresh Windows install | Maximum latency/footprint reduction for dedicated competitive gaming rigs; fully open-source GitHub scripts. | 1. **Irreversible** (requires clean Windows reinstall to undo).<br>2. Disabling Defender, VBS/HVCI, TPM/Secure Boot, or aggressive WU blocking breaks **Valorant Vanguard**, FaceIT, and modern anti-cheats.<br>3. Strips OS components that break Store/Game Pass, printing, or feature updates without manual repair scripts. |
| **ReviOS** (AME Wizard + Revision Tool) | AME Wizard Playbook + custom GUI control panel | Better daily-driver stability than AtlasOS; Revision Tool lets users toggle Defender and some security features post-install. | 1. Still **irreversible** via AME Wizard deep OS mutation.<br>2. Partially proprietary management tooling.<br>3. Deep component removal still breaks niche anti-cheats and Windows Update in-place upgrades. |
| **hellzerg Optimizer** | Compiled C#/.NET WinForms executable | Polished GUI; fast one-click toggles for privacy, telemetry, hosts blocking, and UWP apps. | 1. **Aggressive privacy/service toggles frequently break Windows Hello (PIN/biometrics)** and cause black-screen/login loops.<br>2. Compiled binary triggers frequent Windows Defender / AV false positives.<br>3. Harder for users to audit exact changes compared to a readable single-file script. |

### How Our Single-File Optimizer Beats All Five
1. **Strict 3-Tier Safety Architecture:** Default one-click mode executes **only Tier 1 (Proven Safe)** tweaks — never touching Windows Update, Defender, VBS/TPM/Secure Boot, Store, Game Pass, Winget, WebView2, Codecs, or Windows Hello.
2. **Hardware-Aware Guards:** Automatically detects **AMD Ryzen dual-CCD X3D CPUs** (7900X3D/7950X3D/9900X3D/9950X3D) and protects Xbox Game Bar + Game Mode + `amd3dvcacheSvc` so core parking never breaks.
3. **Hard-Coded Protected Allowlist:** AppX removal and service tuning check against an explicit deny-removal allowlist before touching anything, eliminating accidental Store/SecHealthUI/WebView2/Game Pass breakage.
4. **Full Pre-Flight Snapshot & 1-Click Revert:** Before applying any change, creates a Windows System Restore Point AND writes a machine-local JSON backup of every modified registry value, service `StartType`, and scheduled task state — enabling **100% deterministic rollback** (unlike AtlasOS/ReviOS, and cleaner than WinUtil/Optimizer).
5. **Policy-First & Zero-Binary-Tampering:** Uses official Microsoft Group Policy / CSP registry keys (`HKLM\SOFTWARE\Policies\...`) rather than deleting system binaries or breaking permissions, ensuring `sfc /scannow`, `DISM`, Windows Update, and kernel anti-cheats remain 100% healthy.
6. **Unified Single-File Transparency:** Combines Win11Debloat's safe AppX/AI/telemetry hygiene with WinUtil's service/task discipline and dedicated gaming/latency tuning in a single, human-auditable file with zero AV false positives.

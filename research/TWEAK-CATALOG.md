# WinOptimize Complete Tweak Catalog

Every individual tweak, read-only advisory, and excluded myth from [00-MASTER-SPEC.md](00-MASTER-SPEC.md) is listed below in one flat, auditable catalog.

- **Tier 1 (One-Click Default):** Runs automatically on every eligible PC. 100% safe, reversible, verified.
- **Tier 2A (Hardware-Gated Auto):** Runs automatically only when the strict hardware predicate matches (bare-metal x64, desktop non-S0ix, SSD/HDD, discrete GPU, etc.).
- **Tier 2B (Explicit Opt-In):** Runs only when the user passes `--opt-in` or selects it in `--gui`.
- **Read-Only Advisories:** Zero-write diagnostics printed in the Coverage & Safety Receipt so no BIOS/hardware/network bottleneck is missed.
- **Tier 3 (Permanently Excluded):** Myths, placebos, and dangerous tweaks that WinOptimize intentionally refuses to apply.

*Notation: `HKCU*` means the interactive console user's hive (`HKCU:\` when elevated as self, or `HKU\<InteractiveSID>` when elevated via a separate admin account).*

---

## Tier 1: One-Click Default Tweaks (100% Safe, Automatic)

### 1. CPU, Scheduler, Power & Stability

| ID | Tweak | Exact Target / Command | Type & Value | Guard / Condition | Revert |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `CPU-01` | Enable Windows Game Mode | `HKCU*\Software\Microsoft\GameBar\AutoGameModeEnabled` | `REG_DWORD = 1` | All Win10/11 | Restore prior value / delete |
| `CPU-02` | Win11 AC Power Mode Overlay = Best Performance | `powrprof.dll::PowerSetActiveOverlayScheme(ded574b5-45a0-4f42-8737-46345c09c238)` | GUID | Win11 + Active plan is `Balanced` + AC online | Restore prior overlay GUID |
| `CPU-03` | Repair AC Processor Boost Mode | `powercfg /setacvalueindex SCHEME_CURRENT SUB_PROCESSOR be337238-0d82-4146-a960-4f3749d470c7 2` | `DWORD = 2` | Repair-only: apply ONLY if current AC value is `0` (Disabled) | Restore prior AC value |
| `CPU-04` | MMCSS System Responsiveness | `HKLM\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile\SystemResponsiveness` | `REG_DWORD = 10` | All Win10/11 (never `0`, which clamps to `20`) | Restore prior value (default `20`) |
| `STB-01` | Disable Fast Startup (keep Hibernate intact) | `HKLM\SYSTEM\CurrentControlSet\Control\Session Manager\Power\HiberbootEnabled` | `REG_DWORD = 0` | All Win10/11 | Restore prior value (default `1`) |
| `STB-02` | Disable WPBT (block OEM firmware bloat) | `HKLM\SYSTEM\CurrentControlSet\Control\Session Manager\DisableWpbtExecution` | `REG_DWORD = 1` | All Win10/11 | Restore prior value / delete |
| `STB-03` | Disable Fault Tolerant Heap (micro-stutter shim) | `HKLM\SOFTWARE\Microsoft\FTH\Enabled` | `REG_DWORD = 0` | All Win10/11 | Restore prior value (default `1`) |
| `STB-04` | Disable Solicited Remote Assistance | `HKLM\SYSTEM\CurrentControlSet\Control\Remote Assistance\fAllowToGetHelp` | `REG_DWORD = 0` | All Win10/11 | Restore prior value (default `1`) |
| `STB-05` | Disable ARSO (Auto Restart Sign-On) | `HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System\DisableAutomaticRestartSignOn` | `REG_DWORD = 1` | All Win10/11 | Restore prior value / delete |

### 2. GPU, Display, Audio & Input

| ID | Tweak | Exact Target / Command | Type & Value | Guard / Condition | Revert |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `GPU-01` | Disable Game DVR Historical Capture | `HKCU*\Software\Microsoft\Windows\CurrentVersion\GameDVR\HistoricalCaptureEnabled` | `REG_DWORD = 0` | All Win10/11 (always safe, including AMD X3D) | Restore prior value / delete |
| `GPU-02` | Disable Game DVR Background Recording | `HKCU*\System\GameConfigStore\GameDVR_Enabled` & `HKCU*\Software\Microsoft\Windows\CurrentVersion\GameDVR\AppCaptureEnabled` | `REG_DWORD = 0` | **Skip on AMD Dual-CCD X3D** (`amd3dvcacheSvc` / `7900X3D` / `7950X3D` / `9900X3D` / `9950X3D` / `7945HX3D` / `9955HX3D`) | Restore prior values |
| `GPU-03` | Disable Xbox Controller Guide Button Game Bar Popup | `HKCU*\Software\Microsoft\GameBar\UseNexusForGameBarEnabled` | `REG_DWORD = 0` | All Win10/11 (keeps Game Bar installed) | Restore prior value / delete |
| `GPU-04` | Enable VRR Windowed Optimization | `HKCU*\Software\Microsoft\DirectX\UserGpuPreferences\DirectXUserGlobalSettings` | `REG_SZ` token `VRROptimizeEnable=1;` | `Build >= 18362`; token-preserving parser | Restore prior string |
| `GPU-05` | Enable Win11 Optimizations for Windowed Games | `HKCU*\Software\Microsoft\DirectX\UserGpuPreferences\DirectXUserGlobalSettings` | `REG_SZ` token `SwapEffectUpgradeEnable=1;` | `Build >= 22000` (Win11); token-preserving parser | Restore prior string |
| `GPU-06` | Enable Discrete GPU MSI Mode | `HKLM\SYSTEM\CurrentControlSet\Enum\<GPU_PNP>\Device Parameters\Interrupt Management\MessageSignaledInterruptProperties\MSISupported` | `REG_DWORD = 1` | Bare-metal x64; verified modern discrete NVIDIA/AMD/Intel Arc PCIe GPU only; key must exist and be `0`/unset; never touch `DevicePriority` | Restore prior value |
| `GPU-07` | Disable NVIDIA Telemetry Tasks & Legacy Service | Scheduled tasks `NvTmRep*`, `NvTmMon*`; legacy service `NvTelemetryContainer` if present | Disabled | Only if NVIDIA GPU/tasks exist; never touch `NVDisplay.ContainerLocalSystem` | Re-enable tasks / restore service |
| `AUD-01` | Disable Communications Audio Ducking | `HKCU*\Software\Microsoft\Multimedia\Audio\UserDuckingPreference` | `REG_DWORD = 3` | All Win10/11 | Restore prior value (default `1`) |
| `INP-01` | Suppress StickyKeys Hotkey Popup | `HKCU*\Control Panel\Accessibility\StickyKeys\Flags` | `REG_SZ` bitwise clear `0x4` | Skip if `($flags -band 1) -ne 0` or `($flags -band 4) -eq 0` | Restore prior `REG_SZ` |
| `INP-02` | Suppress FilterKeys Hotkey Popup | `HKCU*\Control Panel\Accessibility\Keyboard Response\Flags` | `REG_SZ` bitwise clear `0x4` | Skip if `($flags -band 1) -ne 0` or `($flags -band 4) -eq 0` | Restore prior `REG_SZ` |
| `INP-03` | Suppress ToggleKeys Hotkey Popup | `HKCU*\Control Panel\Accessibility\ToggleKeys\Flags` | `REG_SZ` bitwise clear `0x4` | Skip if `($flags -band 1) -ne 0` or `($flags -band 4) -eq 0` | Restore prior `REG_SZ` |
| `INP-04` | Suppress MouseKeys Hotkey Popup | `HKCU*\Control Panel\Accessibility\MouseKeys\Flags` | `REG_SZ` bitwise clear `0x4` | Skip if `($flags -band 1) -ne 0` or `($flags -band 4) -eq 0` | Restore prior `REG_SZ` |
| `DSP-01` | Disable Wallpaper JPEG Compression | `HKCU*\Control Panel\Desktop\JPEGImportQuality` | `REG_DWORD = 100` | All Win10/11 | Restore prior value / delete |

### 3. Memory, Storage, Maintenance & Network

| ID | Tweak | Exact Target / Command | Type & Value | Guard / Condition | Revert |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `MEM-01` | Repair Disabled Pagefile | `Win32_ComputerSystem.AutomaticManagedPagefile = $true` | Boolean | Repair-only: apply ONLY if Pagefile is completely disabled | Restore prior setting |
| `STR-01` | Ensure NTFS & ReFS TRIM Enabled | `HKLM\SYSTEM\CurrentControlSet\Control\FileSystem\NtfsDisableDeleteNotify` & `ReFsDisableDeleteNotify` | `REG_DWORD = 0` | Apply only if currently `1` (unset = already `0`) | Restore prior value |
| `STR-02` | Disable NTFS Last-Access Timestamp Writes | `fsutil behavior set disablelastaccess 1` | `DWORD` low 2 bits `1` or `2` | Skip if `($val -band 0x3) -in 1,2` (already disabled) | Restore prior value |
| `STR-03` | Disable 8.3 Short Names on Non-System Volumes | `fsutil behavior set disable8dot3 3` | `REG_DWORD = 3` | Non-system volumes only (preserves `C:` legacy installers) | Restore prior value (default `2`) |
| `STR-04` | Disable Delivery Optimization P2P Uploads | `HKLM\SOFTWARE\Policies\Microsoft\Windows\DeliveryOptimization\DODownloadMode` | `REG_DWORD = 0` | Keeps Windows Update & Store working | Restore prior value / delete |
| `MNT-01` | Safe Temp & WER Queue Cleanup | Delete `>24h` unlocked files in `%TEMP%`, `C:\Windows\Temp`, `%ProgramData%\Microsoft\Windows\WER\ReportQueue` & `ReportArchive` | File cleanup | Skip locked files; never delete `<24h` files | N/A (expired temp/crash logs) |
| `NET-01` | Enforce Healthy TCP Baseline (Repairs Broken `bbr2`) | `Set-NetTCPSetting -SettingName Internet` (`AutoTuningLevelLocal=Normal`, `EcnCapability=Disabled`, `Timestamps=Disabled`, `CongestionProvider=CUBIC`) + `Set-NetOffloadGlobalSetting -ReceiveSideScaling Enabled` | NetTCPIP cmdlets | All Win10/11 | Restore prior TCP properties |
| `NET-02` | Disable Wi-Fi Receive Side Coalescing (RSC) | `Disable-NetAdapterRsc -Name <WiFi> -IPv4 -IPv6` | NetAdapter | Active physical Wi-Fi only (never Ethernet); skip if RDP active; catch Error 50 as `SKIPPED_HARDWARE_UNSUPPORTED` | Restore IPv4/IPv6 RSC state separately |
| `NET-03` | Wi-Fi Power Saving Mode = Max Performance (AC) | `powercfg /setacvalueindex SCHEME_CURRENT 19cbb8fa-5279-450e-9fac-8a3d5fedd0c1 12bbebe6-58d6-4636-95bb-3217ef867c1a 0` | `DWORD = 0` | AC power only | Restore prior AC value |
| `NET-04` | Disable Ethernet Power-Saving INF Keywords | `Set-NetAdapterAdvancedProperty -RegistryKeyword` in `(*EEE, EEE, AdvancedEEE, GreenEthernet, PowerSavingMode, ULPMode, GigabitLite)` = `0` | INF RegistryValue `0` | Active physical Ethernet only; skip if RDP active; verify `ValidRegistryValues` contains `'0'`; preserve `EnablePME`; restart adapter ONLY if >=1 keyword changed | Restore prior keyword values |

### 4. Shell Responsiveness & Explorer

| ID | Tweak | Exact Target / Command | Type & Value | Guard / Condition | Revert |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `SHL-01` | Disable Explorer Folder Type Auto-Discovery | `HKCU*\Software\Classes\Local Settings\Software\Microsoft\Windows\Shell\Bags\AllFolders\Shell\FolderType` | `REG_SZ = "NotSpecified"` | Fixes slow Downloads/folder sniffing lag | Restore prior value / delete |
| `SHL-02` | Snappy Menu Show Delay | `HKCU*\Control Panel\Desktop\MenuShowDelay` | `REG_SZ = "100"` | Safe floor (never `"0"`) | Restore prior value (default `"400"`) |
| `SHL-03` | Safe App Shutdown & Hung App Bounds | `HKCU*\Control Panel\Desktop\WaitToKillAppTimeout = "5000"`, `HungAppTimeout = "3000"` | `REG_SZ` | Keep `WaitToKillServiceTimeout` at default `"5000"` | Restore prior values |
| `SHL-04` | Enable Win11 Taskbar Right-Click "End Task" | `HKCU*\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced\TaskbarDeveloperSettings\TaskbarEndTask` | `REG_DWORD = 1` | `Build >= 22621` (Win11 22H2+) | Restore prior value / delete |
| `SHL-05` | Disable Explorer Home Cloud Recommendations | `HKCU*\Software\Microsoft\Windows\CurrentVersion\Explorer\ShowRecommendations` | `REG_DWORD = 0` | Win11 (`Build >= 22000`); preserves local Quick Access | Restore prior value / delete |

### 5. Debloat (Allowlist-Guarded Consumer AppX Stubs)

| ID | Tweak | Exact Package Pattern | Guard / Condition | Revert |
| :--- | :--- | :--- | :--- | :--- |
| `APP-01` | Remove Bing News | `Microsoft.BingNews` (User + Provisioned) | Hard allowlist check; `Get-AppxPackage -User <InteractiveSID>` | Reinstallable via Microsoft Store / `winget` |
| `APP-02` | Remove Bing Weather | `Microsoft.BingWeather` | Hard allowlist check | Reinstallable via Store / `winget` |
| `APP-03` | Remove Bing Finance | `Microsoft.BingFinance` | Hard allowlist check | Reinstallable via Store / `winget` |
| `APP-04` | Remove Bing Sports | `Microsoft.BingSports` | Hard allowlist check | Reinstallable via Store / `winget` |
| `APP-05` | Remove Get Help | `Microsoft.GetHelp` | Hard allowlist check | Reinstallable via Store / `winget` |
| `APP-06` | Remove Get Started (Tips) | `Microsoft.Getstarted` | Hard allowlist check | Reinstallable via Store / `winget` |
| `APP-07` | Remove Feedback Hub | `Microsoft.WindowsFeedbackHub` | Hard allowlist check | Reinstallable via Store / `winget` |
| `APP-08` | Remove Microsoft Solitaire Collection | `Microsoft.MicrosoftSolitaireCollection` | Hard allowlist check | Reinstallable via Store / `winget` |
| `APP-09` | Remove Power Automate Desktop | `Microsoft.PowerAutomateDesktop` | Hard allowlist check | Reinstallable via Store / `winget` |
| `APP-10` | Remove Microsoft 365 Office Hub Stub | `Microsoft.MicrosoftOfficeHub` | Hard allowlist check | Reinstallable via Store / `winget` |
| `APP-11` | Remove Legacy Cortana | `Microsoft.549981C3F5F10` | Hard allowlist check | Reinstallable via Store / `winget` |

### 6. Telemetry, Privacy, Ads, Notifications & Win11 24H2/25H2 AI Policies

| ID | Tweak | Exact Registry Path & Value | Type & Value | Guard / Condition | Revert |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `PRV-01` | Minimize Windows Diagnostic Telemetry | `HKLM\SOFTWARE\Policies\Microsoft\Windows\DataCollection\AllowTelemetry` | `REG_DWORD = 1` (Home/Pro) / `0` (Ent) | **Skip on Windows Insiders** | Restore / delete |
| `PRV-02` | Disable Consumer Features & Soft Landing | `HKLM\SOFTWARE\Policies\Microsoft\Windows\CloudContent\` `DisableWindowsConsumerFeatures`, `DisableSoftLanding`, `DisableConsumerAccountStateContent` | `REG_DWORD = 1` | Skip MDM/Domain | Restore / delete |
| `PRV-03` | Disable Start & Search Web/Bing/Cloud/Location | `HKCU*\Software\Policies\Microsoft\Windows\Explorer\DisableSearchBoxSuggestions = 1`; `HKLM\SOFTWARE\Policies\Microsoft\Windows\Windows Search\` `DisableWebSearch = 1`, `AllowCloudSearch = 0`, `AllowSearchToUseLocation = 0`, `EnableDynamicContentInWSB = 0`; `HKCU*\Software\Microsoft\Windows\CurrentVersion\SearchSettings\IsDynamicSearchBoxEnabled = 0` | `REG_DWORD` | All Win10/11 | Restore / delete |
| `PRV-04` | Disable Widgets, News & Interests, Chat & Meet Now | `HKLM\SOFTWARE\Policies\Microsoft\Dsh\AllowNewsAndInterests = 0`; `HKLM\SOFTWARE\Policies\Microsoft\Windows\Windows Feeds\EnableFeeds = 0`; `HKLM\SOFTWARE\Policies\Microsoft\Windows\Windows Chat\ChatIcon = 3`; `HKCU*\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced\TaskbarMn = 0`; `HKCU*\Software\Microsoft\Windows\CurrentVersion\Policies\Explorer\HideSCAMeetNow = 1` | `REG_DWORD` | All Win10/11 | Restore / delete |
| `PRV-05` | Disable Start Menu Recommendations, Tracking & Explorer Ads | `HKCU*\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced\` `Start_IrisRecommendations = 0`, `Start_AccountNotifications = 0`, `Start_TrackProgs = 0`, `ShowSyncProviderNotifications = 0` | `REG_DWORD = 0` | All Win10/11 | Restore / delete |
| `PRV-06` | Disable ContentDeliveryManager Ads, Tips, OOBE & Lockscreen Nags | `HKCU*\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager\` `SystemPaneSuggestionsEnabled`, `RotatingLockScreenOverlayEnabled`, `OemPreInstalledAppsEnabled`, `PreInstalledAppsEnabled`, `PreInstalledAppsEverEnabled`, `SoftLandingEnabled`, `SilentInstalledAppsEnabled`, `SubscribedContent-310093Enabled`, `SubscribedContent-338387Enabled`, `SubscribedContent-338388Enabled`, `SubscribedContent-338389Enabled`, `SubscribedContent-338393Enabled`, `SubscribedContent-353694Enabled`, `SubscribedContent-353696Enabled` = `0`; `HKCU*\Software\Microsoft\Windows\CurrentVersion\UserProfileEngagement\ScoobeSystemSettingEnabled = 0`; `HKCU*\Software\Microsoft\Windows\CurrentVersion\Notifications\Settings\Windows.SystemToast.Suggested\Enabled = 0` | `REG_DWORD = 0` | All Win10/11 | Restore / delete |
| `PRV-07` | Disable Feedback Prompts & WER Telemetry Uploads | `HKCU*\Software\Microsoft\Siuf\Rules\NumberOfSIUFInPeriod = 0`; `HKLM\SOFTWARE\Policies\Microsoft\Windows\DataCollection\DoNotShowFeedbackNotifications = 1`; `HKLM\SOFTWARE\Policies\Microsoft\Windows\Windows Error Reporting\Disabled = 1` | `REG_DWORD` | All Win10/11 | Restore / delete |
| `PRV-08` | Disable Activity History, Advertising ID & Tailored Experiences | `HKLM\SOFTWARE\Policies\Microsoft\Windows\System\` `EnableActivityFeed`, `PublishUserActivities`, `UploadUserActivities` = `0`; `HKCU*\Software\Microsoft\Windows\CurrentVersion\AdvertisingInfo\Enabled = 0`; `HKCU*\Software\Microsoft\Windows\CurrentVersion\Privacy\TailoredExperiencesWithDiagnosticDataEnabled = 0` | `REG_DWORD = 0` | All Win10/11 | Restore / delete |
| `PRV-09` | Disable Ink & Typing Personalization Telemetry | `HKCU*\Software\Microsoft\InputPersonalization\RestrictImplicitInkCollection = 1`, `RestrictImplicitTextCollection = 1`; `HKCU*\Software\Microsoft\InputPersonalization\TrainedDataStore\HarvestContacts = 0`; `HKCU*\Software\Microsoft\Personalization\Settings\AcceptedPrivacyPolicy = 0`; `HKCU*\Software\Microsoft\Input\TIPC\Enabled = 0` | `REG_DWORD` | All Win10/11 | Restore / delete |
| `AI-01` | Disable Windows Recall | `HKLM\SOFTWARE\Policies\Microsoft\Windows\WindowsAI\` `DisableAIDataAnalysis = 1`, `AllowRecallEnablement = 0` | `REG_DWORD` | Win11 24H2+ (`Build >= 26100`) | Restore / delete |
| `AI-02` | Disable Windows Click to Do | `HKLM\SOFTWARE\Policies\Microsoft\Windows\WindowsAI\DisableClickToDo = 1` | `REG_DWORD = 1` | Win11 24H2+ (`Build >= 26100`) | Restore / delete |
| `AI-03` | Disable Windows Settings AI Agent | `HKLM\SOFTWARE\Policies\Microsoft\Windows\WindowsAI\DisableSettingsAgent = 1` | `REG_DWORD = 1` | Win11 24H2+ (`Build >= 26100`) | Restore / delete |
| `AI-04` | Disable Windows Copilot Policy | `HKLM` & `HKCU*\SOFTWARE\Policies\Microsoft\Windows\WindowsCopilot\TurnOffWindowsCopilot = 1` | `REG_DWORD = 1` | Win10/11 | Restore / delete |
| `AI-05` | Disable Notepad AI Features | `HKLM\SOFTWARE\Policies\WindowsNotepad\DisableAIFeatures = 1` | `REG_DWORD = 1` | Win11 | Restore / delete |
| `AI-06` | Disable Paint Generative AI (Keep Remove Background) | `HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Paint\` `DisableCocreator = 1`, `DisableGenerativeFill = 1`, `DisableImageCreator = 1` | `REG_DWORD = 1` | Win11 | Restore / delete |

### 7. Microsoft Edge Bloat Policies (Edge & WebView2 Intact)

| ID | Tweak | Exact Registry Path & Value | Type & Value | Guard / Condition | Revert |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `EDG-01` | Edge Recommended Policies (Non-Locking) | `HKLM\SOFTWARE\Policies\Microsoft\Edge\Recommended\` `StartupBoostEnabled = 0`, `BackgroundModeEnabled = 0`, `HubsSidebarEnabled = 0`, `EdgeShoppingAssistantEnabled = 0`, `EdgeCopilotEnabled = 0` | `REG_DWORD = 0` | All Win10/11 | Restore / delete |
| `EDG-02` | Edge Mandatory Policies (Prelaunch, Local GenAI Block, Telemetry) | `HKLM\SOFTWARE\Policies\Microsoft\Edge\` `AllowPrelaunch = 0`, `AllowTabPreloading = 0`, `GenAILocalFoundationalModelSettings = 1`, `HideFirstRunExperience = 1`, `AutoImportAtFirstRun = 4`, `PersonalizationReportingEnabled = 0`, `DiagnosticData = 1`, `ShowRecommendationsEnabled = 0`, `SpotlightExperiencesAndRecommendationsEnabled = 0`, `NewTabPageContentEnabled = 0`, `DefaultBrowserSettingEnabled = 0`, `UserFeedbackAllowed = 0` | `REG_DWORD` | All Win10/11 (benign org badge noted in receipt) | Restore / delete |

### 8. Telemetry Scheduled Tasks, WMI AutoLoggers & Safe Services

| ID | Tweak | Exact Targets | Target State | Guard / Condition | Revert |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `TSK-01` | Disable Telemetry Scheduled Tasks | `Microsoft Compatibility Appraiser`, `ProgramDataUpdater`, `StartupAppTask`, `Consolidator`, `UsbCeip`, `DmClient`, `DmClientOnScenarioDownload`, `DiskDiagnosticDataCollector`, `QueueReporting`, `BthSQM`, `MapsToastTask`, `MapsUpdateTask`, `AnalyzeSystem`, `CreateObjectTask` | Disabled | Skip missing tasks gracefully | Re-enable prior state |
| `ETW-01` | Disable Telemetry-Only WMI AutoLoggers | `HKLM\SYSTEM\CurrentControlSet\Control\WMI\Autologger\` (`AutoLogger-Diagtrack-Listener`, `DiagLog`, `SQMLogger`, `CloudExperienceHostOobe`, `Telemetry`) -> `Start = 0` | `REG_DWORD = 0` | Catch `UnauthorizedAccessException` as `SKIPPED_PROTECTED_BY_OS` (never touch TrustedInstaller ACLs); skip Diagtrack/DiagLog on Insiders | Restore prior `Start` value |
| `SVC-01` | Disable Safe Bloat/Telemetry Services | `DiagTrack` (skip Insiders), `dmwappushservice` (skip MDM/Work), `RetailDemo`, `MapsBroker`, `Fax`, `RemoteRegistry`, `WalletService` | `Disabled` | Only if service exists | Restore prior StartupType |
| `SVC-02` | Set Low-Use Services to Manual | `WMPNetworkSvc`, `TrkWks`, `WerSvc`, `lfsvc`, `wisvc` | `Manual` | Only if service exists | Restore prior StartupType |

---

## Tier 2A: Hardware-Gated Automatic Tweaks (Bare-Metal x64 Only)

| ID | Tweak | Exact Target / Command | Type & Value | Strict Hardware Predicate | Revert |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `HW-01` | Disable PCIe ASPM (AC) | `powercfg /setacvalueindex SCHEME_CURRENT SUB_PCIEXPRESS ee12f906-d277-404b-b6da-e5fa1a576df5 0` | `DWORD = 0` | Desktop + non-S0ix + bare-metal x64 | Restore prior AC index |
| `HW-02` | Disable USB Selective Suspend (AC+DC) | `powercfg /setacvalueindex` & `/setdcvalueindex` `2a737441-1930-4402-8d77-b2bebba308a3 48e6b7a6-50f5-4782-a5d4-53bb8f07e226 0` | `DWORD = 0` | Desktop + non-S0ix + bare-metal x64 | Restore prior AC/DC indices |
| `HW-03` | Disable USB 3 Link Power Management (AC) | `powercfg /setacvalueindex SCHEME_CURRENT 2a737441-1930-4402-8d77-b2bebba308a3 d4e98f31-5ffe-4ce1-be31-1b38b384c009 0` | `DWORD = 0` | Desktop + non-S0ix + bare-metal x64 | Restore prior AC index |
| `HW-04` | Disable USB Root Hub Power-Off | `MSPower_DeviceEnable = $false` on `USB\ROOT_HUB*` | WMI Boolean | Desktop + non-S0ix + bare-metal x64; exclude USB4/Thunderbolt routers | Restore `MSPower_DeviceEnable` |
| `HW-05` | Disable USB HID / Audio 2.0 / Controller Selective Suspend | `EnhancedPowerManagementEnabled = 0`, `SelectiveSuspendEnabled = 0` under active `USB\VID_*` Mouse, Keyboard, `usbaudio`/`usbaudio2`, Game Controller & Xbox Wireless Adapter `Device Parameters` | `REG_DWORD = 0` | Desktop + non-S0ix + bare-metal x64 | Restore prior values |
| `HW-06` | Disable PortCls Physical Audio Idle Timers | `HKLM\SYSTEM\CurrentControlSet\Control\Class\{4d36e96c-e325-11ce-bfc1-08002be10318}\00*\PowerSettings\` `PerformanceIdleTime` & `ConservationIdleTime` | `REG_BINARY = 00 00 00 00` | Desktop + non-S0ix + bare-metal x64; existing keys only; leave `IdlePowerState` intact | Restore prior `REG_BINARY` |
| `HW-07` | Disable Bluetooth Radio Power-Off | `MSPower_DeviceEnable = $false` on active Bluetooth radio PnP instance | WMI Boolean | Desktop + non-S0ix + bare-metal x64 | Restore `MSPower_DeviceEnable` |
| `HW-08` | Primary & Secondary NVMe Idle Timeout = 5000 ms (AC) | `powercfg /setacvalueindex` `SUB_DISK d639518a-e56d-4345-8af2-b9f32fb26109 5000` (and `d3d55efd-c1ff-424e-9dc3-441be7833010 5000` if `>=2` NVMe) | `DWORD = 5000` | Desktop + non-S0ix + NVMe present + bare-metal x64 | Restore prior AC indices |
| `HW-09` | Disable Wake Timers (AC) | `powercfg /setacvalueindex SCHEME_CURRENT SUB_SLEEP bd3b718a-0680-4d9d-8ab2-e1d2b4ac806d 0` | `DWORD = 0` | Desktop + non-S0ix + bare-metal x64 | Restore prior AC index |
| `HW-10` | Disable Hard Disk Idle Spin-Down (AC) | `powercfg /setacvalueindex SCHEME_CURRENT SUB_DISK 6738e2c4-e8a5-4a42-b16a-e040e769756e 0` | `DWORD = 0` | Desktop + non-S0ix + bare-metal x64 | Restore prior AC index |
| `HW-11` | Disable NIC Power-Off (`AllowComputerToTurnOffDevice`) | `Set-NetAdapterPowerManagement -AllowComputerToTurnOffDevice Disabled` | NetAdapter | Desktop + non-S0ix + bare-metal x64; skip if RDP active | Restore prior setting |
| `HW-12` | Desktop Wi-Fi Latency Tuning | `Set-NetAdapterAdvancedProperty -RegistryKeyword` (`MIMOPowerSaveMode` -> No SMPS numeric value, `uAPSDSupport = 0`, `RoamAggressiveness = 1`) | INF RegistryValue | Desktop + non-S0ix + Wi-Fi present; skip if RDP active | Restore prior values |
| `HW-13` | Disable AMD ULPS (Ultra Low Power State) | `EnableUlps = 0` under AMD discrete GPU `Class\{4d36e968-...}\00*` | `REG_DWORD = 0` | Desktop + non-S0ix + discrete AMD GPU (exclude Ryzen 7000/9000 iGPU) | Restore prior value |
| `HW-14` | High/Ultimate Performance Plan + Unpark Cores | Activate High/Ultimate Performance + `CPMINCORES = 100` | PowerPlan | Desktop + non-S0ix + Single-CCD non-hybrid CPU (`EfficiencyClass` count == 1, `PhysicalCores <= 8`, not X3D dual-CCD, not hybrid APU) | Restore prior PowerPlan GUID |
| `HW-15` | Eliminate Explorer Startup Serialization Delay | `HKCU*\Software\Microsoft\Windows\CurrentVersion\Explorer\Serialize\` `StartupDelayInMSec = 0`, `WaitForIdleState = 0` | `REG_DWORD = 0` | SSD or NVMe system drive | Restore / delete |
| `HW-16` | Disable SysMain on HDD System Drives | `Set-Service SysMain -StartupType Disabled` | Service | HDD system drive ONLY (keep enabled on SSD/NVMe) | Restore prior StartupType |
| `HW-17` | Repair HAGS on RTX 40/50 GPUs | `HKLM\SYSTEM\CurrentControlSet\Control\GraphicsDrivers\HwSchMode = 2` | `REG_DWORD = 2` | RTX 40/50 GPU + value currently unset/default (do not override intentional user disable) | Restore prior value |

---

## Tier 2B: Explicit Opt-In Tweaks (`--opt-in` or `--gui` Only)

| ID | Tweak | Exact Target / Command | Caveat / Guard |
| :--- | :--- | :--- | :--- |
| `OPT-01` | Network Throttling Index Off | `HKLM\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile\NetworkThrottlingIndex = 0xFFFFFFFF` | Warn: can cause DAW / USB audio interface dropouts |
| `OPT-02` | Disable Mouse Acceleration | `HKCU*\Control Panel\Mouse\` `MouseSpeed = "0"`, `MouseThreshold1 = "0"`, `MouseThreshold2 = "0"` + `SPI_SETMOUSE` | Subjective UX; raw-input games ignore it |
| `OPT-03` | Fastest Keyboard Repeat Delay | `HKCU*\Control Panel\Keyboard\KeyboardDelay = "0"` | Skip if FilterKeys active |
| `OPT-04` | Win11 Global Timer Resolution Requests | `HKLM\SYSTEM\CurrentControlSet\Control\Session Manager\kernel\GlobalTimerResolutionRequests = 1` | Win11 23H2/24H2 desktop only |
| `OPT-05` | Fixed-Quantum Win32PrioritySeparation | `HKLM\SYSTEM\CurrentControlSet\Control\PriorityControl\Win32PrioritySeparation = 0x2A` | Optional competitive input feel |
| `OPT-06` | Disable Memory Compression | `Disable-MMAgent -MemoryCompression` | Desktop `>=32 GB` RAM only |
| `OPT-07` | Disable Hibernation (`hiberfil.sys`) | `powercfg /h off` | Hard-blocked on laptops |
| `OPT-08` | Disable Desktop Hybrid Sleep | `powercfg` `HYBRIDSLEEP` `94ac6d29-73ce-41a6-809f-6363ba21b47e = 0` | Desktop only; warn UPS/power-loss risk |
| `OPT-09` | No Auto-Reboot With Logged-On Users | `HKLM\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate\AU\NoAutoRebootWithLoggedOnUsers = 1` | Pro/Ent only; shows WU org banner |
| `OPT-10` | Exclude Drivers From Windows Update | `HKLM\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate\ExcludeWUDriversInQualityUpdate = 1` | Pro/Desktop only; ignored on Home |
| `OPT-11` | Windows Update Active Hours (18h) | `HKLM\SOFTWARE\Microsoft\WindowsUpdate\UX\Settings\` `ActiveHoursStart`, `ActiveHoursEnd` | Works on Home & Pro |
| `OPT-12` | Small Crash Dump (256 KB) | `HKLM\SYSTEM\CurrentControlSet\Control\CrashControl\CrashDumpEnabled = 3` | Saves disk space vs kernel dump |
| `OPT-13` | Deep Disk Cleanup (`--cleanup`) | `SoftwareDistribution\Download` + `DISM /Online /Cleanup-Image /StartComponentCleanup` | Guarded: skip if reboot pending |
| `OPT-14` | Safe Custom VisualFX Preset | `VisualFXSetting = 3`, animations/Aero Peek/transparency off, ClearType (`FontSmoothing="2"`) & thumbnails kept | User visual preference |
| `OPT-15` | UI & Explorer Preferences | Classic Win10 context menu, `HideFileExt = 0`, `LaunchTo = 1`, `SettingsPageVisibility = "hide:home"`, Lock-screen toasts off, `ShowCopilotButton = 0`, `TaskbarAl = 0`, `ShowTaskViewButton = 0` | User preference |
| `OPT-16` | Chrome & Brave Recommended Policies | `HKLM\SOFTWARE\Policies\Google\Chrome\Recommended\` & `BraveSoftware\Brave\Recommended\` `BackgroundModeEnabled = 0`, `MetricsReportingEnabled = 0` | Only if browser installed |
| `OPT-17` | Optional AppX & Service Removals | `Clipchamp`, `QuickAssist`, `Todos`, `ZuneVideo`, `MSTeams`, `Microsoft.OutlookForWindows`, `MicrosoftWindows.CrossDevice`, OneDrive (KFM-guarded), `WSAIFabricSvc`, Print `Spooler`, Bluetooth `bthserv` | Explicit user consent |
| `OPT-18` | Duplicate Legacy GameInput Uninstall | Uninstall legacy `Program Files (x86)\Microsoft GameInput` MSI (30s timeout) | Only when native `System32\GameInputSvc.exe` also exists |
| `OPT-19` | Aggressive Ethernet Latency Keywords | `*FlowControl = 0`, `*InterruptModeration = 0` / Intel `ITR = 0` (`>=6` cores), `*PacketCoalescing = 0`, `EnablePME = 0` | Desktop Ethernet only; skip if RDP active |
| `OPT-20` | Disable LLMNR & NetBIOS | `EnableMulticast = 0`, `NetbiosOptions = 2` | Warn home NAS / legacy printer discovery |
| `OPT-21` | Cloudflare / Quad9 DoH DNS | `Set-DnsClientServerAddress` + `Add-DnsClientDohServerAddress -AllowFallbackToUdp $true` | Win11 + non-VPN + non-domain + IPv6 check |
| `OPT-22` | Win11 24H2 MPO Troubleshooting Pair | `OverlayMinFPS = 0` + `OverlayTestMode = 5` | Opt-in troubleshooting only |
| `OPT-23` | Legacy `bcdedit` Timer Override Cleanup | Delete user-set `useplatformclock`, `useplatformtick`, `disabledynamictick`, `tscsyncpolicy` | Only when detected AND BitLocker/Device Encryption inactive |

---

## Read-Only Advisories (Zero Writes — Shown in Coverage Receipt)

| ID | Advisory Check | Detection Mechanism |
| :--- | :--- | :--- |
| `ADV-01` | RAM XMP / EXPO / DOCP Not Enabled | Desktop non-laptop only: `Win32_PhysicalMemory.ConfiguredClockSpeed` at stock JEDEC (DDR4 `<=2400`, DDR5 `<=4800`) |
| `ADV-02` | Single-Channel RAM Misconfiguration | `Win32_PhysicalMemory` count == 1 or populated DIMMs on same channel |
| `ADV-03` | Resizable BAR (ReBAR) Disabled | Discrete GPU `Win32_DeviceMemoryAddress` max range `<= 256 MB` |
| `ADV-04` | High-Refresh Monitor Stuck at `<=60 Hz` | `user32.dll::EnumDisplaySettings` current Hz `<=60` while max supported Hz `>=100` |
| `ADV-05` | Desktop GPU PCIe Link Width Degraded | `DEVPKEY_PciDevice_CurrentLinkWidth < MaxLinkWidth` (never flags idle `LinkSpeed`) |
| `ADV-06` | DirectStorage BypassIO Veto | `fsutil bypassio state <drive>:\` |
| `ADV-07` | Outdated GPU Driver (`>180` days) | `Win32_VideoController.DriverDate` |
| `ADV-08` | Disk SMART Health / Wear / `<15%` SSD Free Space | `Get-StorageReliabilityCounter` + `Get-Volume` free space ratio |
| `ADV-09` | Network Bottlenecks | 2.4 GHz Wi-Fi / `<65%` signal, `<=100 Mbps` Ethernet link, NIC receive discards |
| `ADV-10` | Conflicting Game Overlays (`>=3` active) | Process check across NVIDIA, AMD, Discord, Steam, RTSS, Overwolf, Game Bar |
| `ADV-11` | Startup Apps Audit | Correlate `Run`/`Run32`/`StartupFolder` with `StartupApproved` + UWP `StartupTask` `State = 2` |
| `ADV-12` | Duplicate Legacy `GameInput Service` | Both `Program Files (x86)\Microsoft GameInput` and `System32\GameInputSvc.exe` present |
| `ADV-13` | Legacy `bcdedit` Timer Overrides Present | Read-only check for prior `useplatformclock`/`disabledynamictick`/`useplatformtick` |

---

## Tier 3: Permanently Excluded Myths & Dangerous Tweaks (Never Applied)

- **Security / Update / Anti-Cheat:** Disabling Windows Defender, Tamper Protection, `ScanAvgCPULoadFactor`, AMSI, SmartScreen, Firewall, UAC (`EnableLUA=0`), Vulnerable Driver Blocklist, Windows Update (`wuauserv`/`UsoSvc`/`BITS`/`WaaSMedicSvc`/`DoSvc`), `MaintenanceDisabled`, `MicrosoftEdgeUpdateTaskMachine*`, Secure Boot, TPM 2.0, VBS/HVCI, IOMMU, or `bcdedit` integrity flags.
- **CPU / Kernel / Power Myths:** Forcing HPET (`useplatformclock`), `disabledynamictick`, `useplatformtick`, `tscsyncpolicy`, disabling C-states (`IDLEDISABLE=1`), `PowerThrottlingOff=1`, disabling Spectre/Meltdown (`FeatureSettingsOverride=3`), `SystemResponsiveness=0` (clamps to 20), `Win32PrioritySeparation=0x26` (already default), MMCSS `Tasks\Games` subkeys.
- **Memory / Storage Hazards:** `fsutil memoryusage 2` (Win11 BSODs), `NtfsDisableEncryption=1` (breaks Store/Xbox), `NtfsMftZoneReservation`, disabling Pagefile, `LargeSystemCache=1`, `DisablePagingExecutive=1`, `SvcHostSplitThresholdInKB`, disabling write-cache flushing, Win11 25H2 `nvmedisk.sys` hack, auto-wiping Shader/Thumbnail caches, `WaitToKillServiceTimeout < 5000`.
- **Network Hazards:** `bbr2` on Win11 24H2/25H2 (loopback TCP stall), disabling TCP Auto-Tuning/RSS/LSO/checksum offloads, lowering `ReceiveBuffers`/`TransmitBuffers`, disabling `*PMARPOffload`/`*PMNSOffload`, QoS `NonBestEffortLimit=0`, Policy QoS DSCP, blanket Nagle (`TcpAckFrequency`/`TCPNoDelay`), fake `UDPNoDelay`, DNS `MaxCacheTtl`, disabling Teredo/IPv6.
- **GPU / Input / Audio Myths:** Forced xHCI MSI mode, `hidusbf` overclocking, lowering `MouseDataQueueSize`/`KeyboardDataQueueSize`, globally disabling FSO (`GameDVR_FSEBehaviorMode=2`), `GameDVR_DXGIHonorFSEWindowsCompatible`, NVIDIA P0 force, `RMHdcpKeyglobZero=1`, `dwm.exe` priority, `TdrDelay` override, global Audio Enhancements/AGC/Exclusive Mode/Spatial Sound off, `audiodg.exe` pinning, ACM `MonitorDataStore` deletion.
- **AppX / Shell Breakage:** `GlobalUserDisabled=1`, `AutoEndTasks=1`, `MenuShowDelay="0"`, `QuietHours\Enabled=1`, Lid/Display/Sleep timeout overrides, CBS AI file deletion, `XblGameSaveTask`, `PcaPatchDbTask`, `Microsoft.BingSearch`, `Microsoft.ZuneMusic`, `Microsoft.StartExperiencesApp`, `WindowsBackup`, `EnableAutoTray=0`, removing Store/`winget`/WebView2/Game Bar/codecs/third-party apps.

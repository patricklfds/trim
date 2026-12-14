# Neglected Everyday PC Experience Audit: Shell UX, Notifications/Focus, Boot/Startup, Sleep/Wake & File System Hygiene

> **Purpose:** Close every remaining gap in [00-MASTER-SPEC.md](00-MASTER-SPEC.md) across everyday desktop/laptop quality-of-life areas that optimizers frequently either neglect or break.
>
> **Tier Definitions:**
> - **Tier 1 (100% Safe Default):** Zero breakage, zero subjective UI surprises, 100% reversible, safe across consumer Windows 10/11 desktops and laptops.
> - **Tier 2 (Hardware-Gated Automatic or Explicit Opt-In):** Safe when a strict hardware predicate matches (e.g., Desktop non-S0ix AC) or when the user explicitly opts in via `--opt-in` / `--gui`.
> - **Tier 3 (Rejected — Myth, Unsafe, Deprecated, or Subjective Default Violation):** Breaks OS/Store/hardware behavior, violates the Hard Safety Boundary, offers zero real-world gain, or overrides user preference without consent.

---

## 1. Notifications & Gaming Interruptions

### 1.1 Tier 1 — New Proven-Safe Additions (Default One-Click)

While `00-MASTER-SPEC.md` already suppresses SCOOBE (`ScoobeSystemSettingEnabled`), lock-screen spotlight tips (`SubscribedContent-338387Enabled`), and silent app installs (`SilentInstalledAppsEnabled`, `SoftLandingEnabled`, `OemPreInstalledAppsEnabled`, `PreInstalledAppsEnabled`, `PreInstalledAppsEverEnabled`), several Content Delivery Manager (CDM), CloudContent Group Policy, and System Toast suggestion keys are missing from the v2 Master Spec schema and should be wired into Tier 1:

| Tweak | Exact Registry Path & Value | Type | Safe Value | Hardware / OS Guard | Exact Revert Path | Evidence & Safety Rationale |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| **Disable Start/Settings Pane Suggestions** | `HKCU\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager` → `SystemPaneSuggestionsEnabled` | `REG_DWORD` | `0` | Win10 & Win11 (all editions) | Restore pre-flight value (default `1`) or delete if absent | Disables promotional suggestions in Start and Settings panes; zero effect on search or installed apps. |
| **Complete CDM Welcome, Tips & Settings Ads Suppression** | `HKCU\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager` →<br>• `SubscribedContent-310093Enabled` (Welcome Experience)<br>• `SubscribedContent-338388Enabled` (Start suggestions)<br>• `SubscribedContent-338389Enabled` (Tips & tricks)<br>• `SubscribedContent-338393Enabled` (Settings suggestions)<br>• `SubscribedContent-353694Enabled` (Settings suggestions)<br>• `SubscribedContent-353696Enabled` (Settings suggestions)<br>• `RotatingLockScreenOverlayEnabled` (Lock screen fun facts) | `REG_DWORD` | `0` (all 7) | Win10 & Win11 (all editions) | Restore exact pre-flight snapshot values (defaults `1`) | Explicitly wires all remaining CDM ad/tip flags (promoted from `09-audit` into `00-MASTER-SPEC`). Preserves Spotlight wallpapers while stripping overlay text ads and post-update Welcome Experience popups. |
| **Disable Windows Tips & Cloud Consumer Account Ads (Official Policy)** | `HKLM\SOFTWARE\Policies\Microsoft\Windows\CloudContent` →<br>• `DisableSoftLanding`<br>• `DisableConsumerAccountStateContent` | `REG_DWORD` | `1`<br>`1` | Win10 & Win11 (all editions; skip MDM/Domain) | Delete values (if absent pre-flight) or restore snapshot | Official Microsoft `CloudContent.admx` policies. Suppresses Windows tips ("soft landing") and Microsoft 365 / OneDrive upsell banners tied to consumer Microsoft Accounts in Settings. |
| **Disable "Notification Suggestions" Toast Nags** | `HKCU\Software\Microsoft\Windows\CurrentVersion\Notifications\Settings\Windows.SystemToast.Suggested` → `Enabled` | `REG_DWORD` | `0` | Win10 & Win11 (all editions) | Delete `Enabled` value (or restore `1`) | Stops Windows from popping up "Turn off notifications for apps you rarely use" suggestion toasts. Does **not** affect WNS, app toasts, Calendar, or Clock alarms. |

### 1.2 Tier 2 — Explicit Opt-In Only

| Tweak | Exact Registry Path & Value | Type | Value | Guard | Exact Revert Path | Why Opt-In Only |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| **Hide Toast Notifications on Lock Screen** | `HKCU\Software\Microsoft\Windows\CurrentVersion\Notifications\Settings` → `NOC_GLOBAL_SETTING_ALLOW_TOASTS_ABOVE_LOCK` | `REG_DWORD` | `0` | Explicit `--opt-in` / `--gui` | Delete value or restore `1` | Privacy preference. Safe and reversible, but many users intentionally rely on lock-screen alerts for messages, calendar reminders, and deliveries. |

### 1.3 Tier 3 — Rejected (Already Default or Fragile/Unsafe)

| Candidate | Classification | Evidence & Reason Rejected |
| :--- | :--- | :--- |
| **Forcing Global Do Not Disturb (`HKCU\SOFTWARE\Microsoft\Windows\CurrentVersion\QuietHours\Enabled = 1`)** | **Tier 3 (Unsafe UX)** | `QuietHours\Enabled` is the **manual global DND switch**, not the gaming-only trigger. Setting it to `1` permanently silences all desktop notifications even when not gaming. |
| **Scripting Automatic Gaming / Fullscreen DND Rules (`CloudStore` binary blobs)** | **Tier 3 (Unnecessary & Fragile)** | Windows 10 (1803+) and Windows 11 **already enable** both *"When playing a game"* and *"When using an app in full-screen mode"* Focus Assist / Do Not Disturb triggers **by default** (`ms-settings:quietmomentsgame`). Modifying undocumented `HKCU\...\CloudStore` binary protobuf blobs is fragile across cumulative updates and solves a problem Windows already handles natively. |

---

## 2. Sleep, Wake & Power Hygiene

### 2.1 Tier 2 — Hardware-Gated Automatic (Desktop Non-S0ix AC Only)

Both settings below directly eliminate two of the most common everyday Windows desktop annoyances (3 AM phantom wake-ups and 2–5 second disk spin-up freezes), but **must be strictly hardware-gated** to Desktop (`!IsLaptop && !IsModernStandbyS0ix`) on **AC power only**:

| Tweak | Exact Command | Hardware / OS Guard | Exact Revert Path | Evidence & Safety Rationale |
| :--- | :--- | :--- | :--- | :--- |
| **Disable Wake Timers on Desktop AC (`RTCWAKE = 0`)** | `powercfg /setacvalueindex SCHEME_CURRENT 238c9fa8-0aad-41ed-83f4-97be242c8f20 bd3b718a-0680-4d9d-8ab2-e1d2b4ac806d 0`<br>`powercfg /setactive SCHEME_CURRENT` | **Desktop non-S0ix AC only** (`!IsLaptop && !IsS0ix`). **Never apply on laptops or Modern Standby.** | Restore captured AC index (typically `1` Enable or `2` Important Wake Timers Only) via `powercfg /setacvalueindex ... <before>` + `powercfg /setactive SCHEME_CURRENT` | Stops desktops from waking up at 3 AM for scheduled maintenance/update tasks. **Laptop/S0ix caveat:** On laptops and S0ix systems, `Important Wake Timers Only (2)` is needed for Modern Standby adaptive hibernate/thermal transitions and Clock alarms; disabling wake timers there can cause battery drain or missed alarms. Note in receipt that desktop users who rely on Windows Clock alarms to wake a sleeping PC can revert. |
| **Disable Hard Disk Idle Spin-Down on Desktop AC (`DISKIDLE = 0`)** | `powercfg /setacvalueindex SCHEME_CURRENT 0012ee47-9041-4b5d-9b77-535fba8b1442 6738e2c4-e8a5-4a42-b16a-e040e769756e 0`<br>`powercfg /setactive SCHEME_CURRENT` | **Desktop non-S0ix AC only** (`!IsLaptop && !IsS0ix`). Never touch DC battery index. | Restore captured AC index (Balanced default `1200` seconds / 20 min) via `powercfg /setacvalueindex ... <before>` + `powercfg /setactive SCHEME_CURRENT` | Windows Balanced defaults to spinning down/idling disks after 20 minutes (`1200 s`), causing 2–5 s File Explorer and game-load stalls when accessing secondary HDDs/SATA drives and excessive head-park wear on desktop HDDs. Setting `0` (Never) on AC desktops eliminates stalls with negligible wall power impact. |

### 2.2 Tier 2 — Explicit Opt-In Only

| Tweak | Exact Command | Hardware / OS Guard | Exact Revert Path | Why Opt-In Only |
| :--- | :--- | :--- | :--- | :--- |
| **Disable Hybrid Sleep on Desktop (`HYBRIDSLEEP = 0`)** | `powercfg /setacvalueindex SCHEME_CURRENT 238c9fa8-0aad-41ed-83f4-97be242c8f20 94ac6d29-73ce-41a6-809f-6363ba21b47e 0`<br>`powercfg /setactive SCHEME_CURRENT` | **Explicit `--opt-in` / `--gui`, Desktop non-S0ix only** (warn: requires UPS or acceptance of RAM-only sleep) | Restore captured AC index (desktop default `1`) + `powercfg /setactive SCHEME_CURRENT` | Hybrid Sleep mirrors RAM to `hiberfil.sys` before sleeping so a power outage does not destroy open work. Disabling it speeds up sleep entry and reduces SSD writes, **but risks unsaved data loss during a blackout** on desktops without a UPS. (Already subsumed if user opts into `powercfg /h off`.) |

### 2.3 Tier 3 — Rejected (Never Override User Preference)

| Candidate | Classification | Evidence & Reason Rejected |
| :--- | :--- | :--- |
| **Overriding Display Timeout (`VIDEOIDLE`), Sleep Timeout (`STANDBYIDLE`), or Lid Close Action (`LIDACTION`)** | **Tier 3 (Never Touch)** | Strictly user preference and hardware-safety sensitive. Extending display timeout risks **OLED burn-in**; overriding lid close action can cause **laptops to overheat inside backpacks**; changing sleep timeout wastes electricity and violates user expectations. |

---

## 3. Boot, Startup & File System Hygiene

### 3.1 Tier 1 — New Read-Only Pre-Flight Advisory Diagnostic (Zero Writes)

| Diagnostic | Exact Inspection Paths (Read-Only) | Guard | Revert Path | Evidence & Safety Rationale |
| :--- | :--- | :--- | :--- | :--- |
| **Heavy Startup Apps Read-Only Audit** | Correlate entries against Windows' `StartupApproved` state (skip entries whose binary byte `[0] -eq 0x03`, which indicates already disabled in Task Manager):<br>1. `HKCU\Software\Microsoft\Windows\CurrentVersion\Run` ↔ `HKCU\...\Explorer\StartupApproved\Run`<br>2. `HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Run` ↔ `HKLM\...\Explorer\StartupApproved\Run`<br>3. `HKLM\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Run` ↔ `HKLM\...\Explorer\StartupApproved\Run32`<br>4. `%AppData%\Microsoft\Windows\Start Menu\Programs\Startup` & `%ProgramData%\Microsoft\Windows\Start Menu\Programs\Startup` ↔ `StartupApproved\StartupFolder`<br>5. UWP/MSIX `StartupTask`: `HKCU\Software\Classes\Local Settings\Software\Microsoft\Windows\CurrentVersion\AppModel\SystemAppData\*\*\State` (`State -eq 2` = Enabled) | **Read-only on all Windows 10/11 systems** (zero registry/file writes) | N/A (zero writes) | Third-party startup bloat (launchers, RGB suites, updaters) is the #1 cause of slow boot and idle RAM consumption, **but silently disabling user startup apps breaks peripherals, VPNs, audio interfaces, and user workflows**. Printing a clean, categorized list of currently **Enabled** startup items in the Coverage & Safety Receipt (pointing users to Task Manager → Startup Apps) delivers maximum boot-hygiene value with **0% breakage risk**. |

### 3.2 Tier 3 — Rejected File System, Cache & Defender Tweaks

| Candidate | Classification | Evidence & Reason Rejected |
| :--- | :--- | :--- |
| **`NtfsDisableEncryption = 1`** (`HKLM\SYSTEM\CurrentControlSet\Control\FileSystem`) | **Tier 3 (Unsafe / Breaks Store & EFS)** | Disables NTFS Encrypting File System (EFS) globally. Breaks access to EFS-encrypted files and triggers Microsoft Store / Xbox App / MSIX installation failures (*"Disk volume does not support file encryption"*). BitLocker is volume-level and separate, but modern Store/DRM packaging assumes unconstrained NTFS encryption support. Zero measurable performance gain. |
| **`NtfsMftZoneReservation` (`2`–`4`)** (`HKLM\SYSTEM\CurrentControlSet\Control\FileSystem`) | **Tier 3 (Legacy HDD Myth)** | Default `1` (12.5% dynamic MFT reservation) is optimal. On NVMe/SATA SSDs there is no mechanical head-seek penalty for MFT fragmentation; raising this to `2`–`4` gives **0% speed increase** and prematurely fragments/restricts regular user free space on full drives. |
| **Automatic DirectX / GPU Shader Cache Wiping** (`D3DSCache`, `NVIDIA\DXCache`, `AMD\DxCache`) | **Tier 3 (Actively Harmful)** | Forces DirectX 12 / Vulkan games to recompile every shader from scratch, causing **severe frame-time stutter** until rebuilt. Only valid as a manual troubleshooting action for corrupted graphics after a broken driver update — never automate. |
| **Clearing Windows Event Logs or Disabling `EventLog`** | **Tier 3 (Unsafe / Zero Gain)** | Passive diagnostic logs have negligible runtime overhead. Wiping or disabling them destroys critical crash/hardware telemetry (`nvlddmkm`, `WHEA-Logger`, `Disk` failing-sector warnings) needed to diagnose stutters and BSODs. |
| **Wiping Thumbnail Cache (`thumbcache_*.db`) or `DisableThumbnailCache = 1`** | **Tier 3 (Counterproductive)** | Wiping forces File Explorer to re-decode every image/video preview on next open; disabling caching makes media folders permanently sluggish. Zero gaming or system benefit. |
| **Windows Defender `ScanAvgCPULoadFactor`** (`Set-MpPreference -ScanAvgCPULoadFactor <N>`) | **Tier 3 (Violates Hard Safety Boundary)** | **Hard Safety Boundary violation (`00-MASTER-SPEC` §2.1):** WinOptimize must **never** mutate Windows Defender configuration. Although `ScanAvgCPULoadFactor` (default `50`, guidance target for scheduled scans) does not disable AV, invoking `Set-MpPreference` in an optimizer script: (1) breaks the strict "zero security-stack mutations" trust guarantee, (2) can be silently blocked/reverted by Tamper Protection or enterprise baselines, and (3) risks AMSI/EDR heuristic flags. Defender already defers scheduled scans when the PC is active/in Game Mode. |

---

## 4. Everyday Stability & Responsiveness: Search, Taskbar & Explorer Cleanup vs. Subjective UI

`00-MASTER-SPEC.md` already covers Bing/web search removal (`DisableSearchBoxSuggestions`, `DisableWebSearch`, `EnableDynamicContentInWSB`, `IsDynamicSearchBoxEnabled`, `AllowCloudSearch`, `AllowSearchToUseLocation`), News/Widgets (`AllowNewsAndInterests`, `EnableFeeds`), Start/Explorer ads (`Start_IrisRecommendations`, `Start_AccountNotifications`, `Start_TrackProgs`, `ShowSyncProviderNotifications`), Taskbar Chat/Meet Now (`ChatIcon = 3`, `TaskbarMn = 0`, `HideSCAMeetNow = 1`), and shell speedups (`FolderType = "NotSpecified"`, `MenuShowDelay = "100"`, `TaskbarEndTask = 1`).

Below is the strict boundary between **remaining objectively safe clutter cleanup**, **subjective UI preferences (Opt-In only)**, and **deprecated/broken keys**:

### 4.1 Tier 1 — New Proven-Safe Addition (Default One-Click)

| Tweak | Exact Registry Path & Value | Type | Safe Value | Hardware / OS Guard | Exact Revert Path | Evidence & Safety Rationale |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| **Hide File Explorer Home "Recommended" Cloud Cards** | `HKCU\Software\Microsoft\Windows\CurrentVersion\Explorer` → `ShowRecommendations` | `REG_DWORD` | `0` | Windows 11 (22H2/23H2/24H2/25H2) | Restore pre-flight value (default `1`) or delete | Removes Microsoft 365 / OneDrive cloud "Recommended" card clutter from File Explorer Home without hiding local Quick Access pins or Recent Files (`ShowRecent` / `ShowFrequent` remain untouched). |

### 4.2 Tier 2 — Explicit Opt-In Only (Subjective UI Preferences — Never Default)

| Tweak | Exact Registry Path & Value | Type | Value | Exact Revert Path | Why Subjective / Opt-In Only |
| :--- | :--- | :--- | :--- | :--- | :--- |
| **Hide Taskbar Copilot Button** *(pair with existing Tier 2 `TurnOffWindowsCopilot = 1`)* | `HKCU\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced` → `ShowCopilotButton` | `REG_DWORD` | `0` | Restore `1` or delete | Complements `TurnOffWindowsCopilot = 1` on Win11 23H2/24H2 when user opts in to disable Copilot. |
| **Left-Align Win11 Taskbar** | `HKCU\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced` → `TaskbarAl` | `REG_DWORD` | `0` | Restore `1` (Center) | Pure visual/muscle-memory preference. |
| **Hide Task View Button** | `HKCU\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced` → `ShowTaskViewButton` | `REG_DWORD` | `0` | Restore `1` | Pure preference; breaks one-click Virtual Desktops access for users who use multiple desktops. |
| **Compact / Hide Taskbar Search Box** | `HKCU\Software\Microsoft\Windows\CurrentVersion\Search` → `SearchboxTaskbarMode` | `REG_DWORD` | `1` (Icon) or `0` (Hidden) | Restore snapshot (`2` = Box) | Pure taskbar layout preference. |
| **Hide Recent / Frequent / Cloud Files in Quick Access** | `HKCU\Software\Microsoft\Windows\CurrentVersion\Explorer` → `ShowRecent`, `ShowFrequent`, `ShowCloudFilesInQuickAccess` | `REG_DWORD` | `0` | Restore `1` | Many users rely on Recent Files in File Explorer Home for daily workflow. |

### 4.3 Tier 3 — Rejected (Deprecated / Ineffective)

| Candidate | Classification | Evidence & Reason Rejected |
| :--- | :--- | :--- |
| **Force-Show All System Tray Icons (`HKCU\Software\Microsoft\Windows\CurrentVersion\Explorer\EnableAutoTray = 0`)** | **Tier 3 (Deprecated / Broken on Win11 22H2+)** | Microsoft refactored the Windows 11 22H2+ notification area to a new XAML shell model that ignores `EnableAutoTray`. Writing it has no effect on modern Win11 builds and adds dead registry clutter (and on Win10 it is purely a subjective tray-density preference anyway). |

---

## 5. Summary of Delta Recommendations for `00-MASTER-SPEC.md`

- **Add to Tier 1 (Default One-Click):**
  1. Complete CDM tip/ad flags: `SystemPaneSuggestionsEnabled = 0`, `SubscribedContent-310093Enabled = 0`, `338388`, `338389`, `338393`, `353694`, `353696`, `RotatingLockScreenOverlayEnabled = 0`.
  2. Official `CloudContent` policies: `DisableSoftLanding = 1`, `DisableConsumerAccountStateContent = 1`.
  3. Notification suggestion toast suppression: `Notifications\Settings\Windows.SystemToast.Suggested\Enabled = 0`.
  4. Explorer Home cloud cards off: `Explorer\ShowRecommendations = 0`.
  5. **Read-only Pre-Flight Diagnostic:** Enabled Startup Apps audit (`Run`/`Run32`/`StartupFolder` correlated with `StartupApproved` + UWP `StartupTask` `State = 2`) printed in the receipt with zero writes.
- **Add to Tier 2 (Hardware-Gated Automatic — Desktop Non-S0ix AC Only):**
  1. Disable Wake Timers (`powercfg` `RTCWAKE` `bd3b718a-0680-4d9d-8ab2-e1d2b4ac806d = 0` on AC).
  2. Disable Hard Disk Idle Spin-Down (`powercfg` `DISKIDLE` `6738e2c4-e8a5-4a42-b16a-e040e769756e = 0` on AC).
- **Add to Tier 2 (Explicit Opt-In Only):**
  1. Lock-screen toast suppression (`NOC_GLOBAL_SETTING_ALLOW_TOASTS_ABOVE_LOCK = 0`).
  2. Desktop Hybrid Sleep off (`HYBRIDSLEEP` `94ac6d29-73ce-41a6-809f-6363ba21b47e = 0`, with UPS/blackout warning).
  3. Subjective UI prefs (`ShowCopilotButton = 0` paired with `TurnOffWindowsCopilot`, `TaskbarAl = 0`, `ShowTaskViewButton = 0`, `SearchboxTaskbarMode`, `ShowRecent`/`ShowFrequent`).
- **Add to Tier 3 (Explicitly Rejected):**
  - Global `QuietHours\Enabled = 1`, undocumented `CloudStore` DND blobs, `LIDACTION`/`VIDEOIDLE`/`STANDBYIDLE` overrides, `NtfsDisableEncryption = 1`, `NtfsMftZoneReservation`, automatic Shader/Thumbnail cache wiping, Event Log clearing/disabling, Defender `ScanAvgCPULoadFactor`, and deprecated `EnableAutoTray = 0`.

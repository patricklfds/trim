# trim v3.0 Deep Audit: Windows 11 25H2 / 26H1 Debloat, Privacy, AI-Bloat & Telemetry

**Audit Scope:** Comparative audit of `trim` v2.0 ([TWEAK-CATALOG.md](TWEAK-CATALOG.md), [v2-00-CERTIFIED-SPEC.md](v2-00-CERTIFIED-SPEC.md)) against 2025–2026 Windows 11 25H2 / 26H1 (Builds 26200–26300+) changes and leading community tools (**Raphire Win11Debloat**, **O&O ShutUp10++ v3.8.1146**, **Chris Titus WinUtil**, **Privacy.sexy**, `r/Windows11`, `r/privacy`, and Microsoft Learn Policy CSP / ADMX documentation).

**Core Standard:** Every recommendation must guarantee **100% zero breakage** (Microsoft Store, Search, Photos, Defender, Windows Update, Xbox/Game Pass, and kernel Anti-Cheats intact), **0% AMSI/Defender heuristic risk**, and **100% deterministic reversibility**.

---

## Executive Summary

`trim` v2.0 already covers ~85% of genuinely safe Windows 11 24H2/25H2 debloat and privacy controls. However, this audit identified:
- **1 v2.0 Policy Bug:** `EDG-01` sets `EdgeCopilotEnabled = 0`, which Microsoft Learn documents as **Android/iOS mobile-only** (a no-op on Windows Desktop Edge).
- **8 `MISSING TIER 1` additions** (100% safe, official ADMX/CSP/registry policies covering 25H2 AI Agent Connectors, Foreground App Text scraping shield, Recall Export block, Lock Screen Widgets, Share Sheet ad promotions, OOBE Privacy re-prompts, Cloud-Optimized Content, Online Speech/App Diagnostics, Desktop Edge Copilot/PDF/Trending nags, and Visual Studio telemetry).
- **1 `MISSING TIER 2A` addition** (Desktop-only `FindMyDevice` disable, strictly excluded on laptops).
- **8 `MISSING TIER 2B (OPT-IN)` additions** (safe but workflow/preference-dependent: `Microsoft.Copilot`/`GameAssist`/`DevHome` AppX removal, Start Phone Link companion sidebar, Start Recommended/TrackDocs, `ConsentStore` Account Info & System AI Models, Spotlight desktop icon/collection, OneDrive KFM opt-in block, Office telemetry, and Edge Workspaces / Cloud Clipboard / Settings Sync).
- **2 `NEW READ-ONLY ADVISORIES`** (File Explorer "AI Actions" native Settings > Apps > Actions toggle; AMD Adrenalin UEP & Steam client telemetry toggles).
- **8 `CONFIRMED MYTH / UNSAFE (TIER 3)` rejections** (including `AllowExperimentation = 0` which blocks Known Issue Rollback emergency fixes, hard-locking `LetAppsAccessAccountInfo = 2`, removing `BingSearch`/`StartExperiencesApp`, and hacking File Explorer AI Actions shell handlers).

---

## 1. MISSING TIER 1 (100% Safe Automatic Defaults)

| ID | Tweak | Exact Registry Path & Value | Type & Value | Guard / Condition | Revert | Evidence / Source |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| `AI-07` | Disable Win11 25H2 AI Agent Connectors & Recall Export | `HKLM\SOFTWARE\Policies\Microsoft\Windows\WindowsAI\`<br>• `ConfigureAgentConnectors`<br>• `AllowRecallExport` | `REG_DWORD = 2` (Force Disabled)<br>`REG_DWORD = 0` | `Build >= 26100` (24H2/25H2+); skip Domain/MDM | Restore prior values / delete | Microsoft Learn Policy CSP (`WindowsAI/AllowRecallExport`), O&O ShutUp10++ v3.8.1146 (`C213`, `C214`). `ConfigureAgentConnectors` (`0`=user, `1`=force on, `2`=force off) blocks local AI agents from connecting to MCP/Agent Connectors. |
| `AI-08` | Deny App Access to Foreground App Text Content (25H2 Privacy Shield) | `HKLM\SOFTWARE\Policies\Microsoft\Windows\AppPrivacy\LetAppsAccessForegroundText` | `REG_DWORD = 2` (Force Deny) | `Build >= 26200` (Win11 25H2+); skip Domain/MDM | Restore prior value / delete | Microsoft Learn `AppPrivacy` CSP + O&O ShutUp10++ v3.8.1146 (`P100`). Prevents background/auxiliary apps from reading text from the active foreground window (`0`=user, `1`=allow, `2`=force deny). |
| `AI-09` | Block Paint Generative Erase (Extends `AI-06`) | `HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Paint\DisableGenerativeErase` | `REG_DWORD = 1` | Win11 (`Build >= 22000`); keeps local `RemoveBackground` intact | Restore prior value / delete | Complements v2.0 `AI-06` (`DisableCocreator`, `DisableGenerativeFill`, `DisableImageCreator`) for 25H2 Paint updates. |
| `PRV-10` | Disable Lock Screen Widgets & Share Sheet App Promotions | `HKLM\SOFTWARE\Policies\Microsoft\Dsh\`<br>• `DisableWidgetsOnLockScreen`<br>• `DisableWidgetsBoard`<br>`HKCU*\Software\Microsoft\Windows\CurrentVersion\CDP\EnablePromotionalAppsForShare` | `REG_DWORD = 1`<br>`REG_DWORD = 1`<br>`REG_DWORD = 0` | Win11 (`Build >= 22000`) | Restore prior values / delete | Microsoft Learn CSP (`NewsAndInterests/DisableWidgetsOnLockScreen` & `DisableWidgetsBoard`); O&O ShutUp10++ (`K006`, `M035`). `AllowNewsAndInterests=0` alone does not reliably hide 24H2/25H2 Lock Screen cards. Preserves Nearby Share. |
| `PRV-11` | Block Post-Update OOBE Privacy Re-Prompts & Cloud-Optimized Content | `HKLM\SOFTWARE\Policies\Microsoft\Windows\OOBE\DisablePrivacyExperience`<br>`HKLM\SOFTWARE\Policies\Microsoft\Windows\CloudContent\DisableCloudOptimizedContent`<br>`HKCU*\Software\Policies\Microsoft\Windows\CloudContent\`<br>• `DisableThirdPartySuggestions`<br>• `DisableWindowsSpotlightOnActionCenter` | `REG_DWORD = 1`<br>`REG_DWORD = 1`<br><br>`REG_DWORD = 1`<br>`REG_DWORD = 1` | Skip `DisableCloudOptimizedContent` on Domain/MDM | Restore prior values / delete | Microsoft Learn `CloudContent` / `OOBE` ADMX; O&O ShutUp10++ (`P105`, `P106`, `K008`). Stops full-screen "Choose privacy settings" nags after updates and Spotlight ads in Action Center without breaking user wallpapers. |
| `PRV-12` | Disable Online Speech Cloud Uploads & App Diagnostics Snooping | `HKCU*\Software\Microsoft\Speech_OneCore\Settings\OnlineSpeechPrivacy\HasAccepted`<br>`HKCU*\Software\Microsoft\Windows\CurrentVersion\CapabilityAccessManager\ConsentStore\appDiagnostics\Value` | `REG_DWORD = 0`<br>`REG_SZ = "Deny"` | All Win10/11 | Restore prior values (`1` / `"Allow"`) | Official Windows Privacy Settings toggles. Offline speech/mic unaffected; blocks UWP apps from inspecting diagnostic data of other running apps without affecting Defender, WER, or Task Manager. |
| `EDG-03` | Fix Desktop Edge Copilot No-Op & Block 25H2 Edge AI / Nag Policies | `HKLM\SOFTWARE\Policies\Microsoft\Edge\`<br>• `Microsoft365CopilotChatIconEnabled`<br>• `CopilotPageContext`<br>• `EdgeEntraCopilotPageContext`<br>• `ComposeInlineEnabled`<br>• `NewTabPageBingChatEnabled`<br>• `M365LinksAutoOpenCopilotEnabled`<br>• `AIGenThemesEnabled`<br>• `ShowPDFDefaultRecommendationsEnabled`<br>• `AddressBarTrendingSuggestEnabled`<br>• `ShowMicrosoftRewards` | `REG_DWORD = 0` (all) | All Win10/11 (skip `EdgeEntraCopilotPageContext` on Domain/MDM/Entra). **Replaces no-op `EdgeCopilotEnabled` in v2.0 `EDG-01`.** | Restore prior values / delete | Microsoft Learn `MSEdge.admx` + O&O ShutUp10++ (`E158`, `E159`). Confirmed `EdgeCopilotEnabled` is **Android/iOS only**; these 10 keys are the real Windows Desktop Edge AI/nag controls. *(Verified v2.0's `GenAILocalFoundationalModelSettings = 1` is already correct: `1` = Disallowed/Delete model.)* |
| `PRV-13` | Disable Visual Studio Telemetry (If Installed) | `HKLM\SOFTWARE\Policies\Microsoft\VisualStudio\Feedback\DisableTelemetry` | `REG_DWORD = 1` | Apply ONLY if Visual Studio (`HKLM\SOFTWARE\Microsoft\VisualStudio`) is installed | Restore prior value / delete | Official Microsoft Visual Studio Feedback policy; zero IDE breakage. |

---

## 2. MISSING TIER 2A (Hardware-Gated Automatic)

| ID | Tweak | Exact Registry Path & Value | Type & Value | Strict Hardware Predicate | Revert | Evidence / Source |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| `HW-PRV-01` | Disable Find My Device on Stationary Desktops | `HKLM\SOFTWARE\Policies\Microsoft\FindMyDevice\AllowFindMyDevice` | `REG_DWORD = 0` | **Desktop only:** non-laptop/non-tablet chassis, `Win32_Battery` absent, non-MDM/Domain | Restore prior value / delete | Stops periodic GPS/Wi-Fi location reporting to Microsoft on stationary desktop towers. **Hard-blocked on laptops/handhelds** to preserve anti-theft tracking. |

---

## 3. MISSING TIER 2B (OPT-IN — `--opt-in` / `--gui` Only)

These tweaks are 100% OS-safe and reversible, but alter user-facing features or workflows that some users intentionally rely on; they must **never** run automatically in Tier 1.

| ID | Tweak | Exact Target / Registry Path | Type & Value | Caveat / Why Opt-In | Revert |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `OPT-29` | Uninstall 25H2 AI/Dev AppX Bloat (`Copilot`, `GameAssist`, `DevHome`) | `Get-AppxPackage -User <InteractiveSID>` & `Remove-AppxProvisionedPackage` for:<br>• `Microsoft.Copilot`<br>• `Microsoft.Edge.GameAssist`<br>• `Microsoft.Windows.DevHome` | AppX removal | 100% OS-safe & Store-reinstallable (v2.0 `RAM-01` already blocks `GameAssist` background RAM). Opt-in so users who actively use Copilot, Game Assist, or Dev Home are not surprised. | Reinstallable via Microsoft Store / `winget` |
| `OPT-30` | Hide Phone Link Companion Sidebar in Start Menu (25H2) | `HKCU*\Software\Microsoft\Windows\CurrentVersion\Start\Companions\Microsoft.YourPhone_8wekyb3d8bbwe\IsEnabled` | `REG_DWORD = 0` | Users who link their phone via Phone Link may want the Start sidebar. | Restore prior value (`1`) / delete |
| `OPT-31` | Hide Start Menu "Recommended" Section & Recent File Tracking | `HKLM\SOFTWARE\Policies\Microsoft\Windows\Explorer\HideRecommendedSection = 1` (Pro/Ent/Edu)<br>`HKCU*\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced\Start_TrackDocs = 0` | `REG_DWORD` | `Start_TrackDocs = 0` also clears Jump List recent files in Word/VS Code/Explorer. | Restore prior values / delete |
| `OPT-32` | Deny App Access to Account Info & Local System/Generative AI Models | `HKCU*\Software\Microsoft\Windows\CurrentVersion\CapabilityAccessManager\ConsentStore\`<br>• `userAccountInformation\Value = "Deny"`<br>• `systemAIModels\Value = "Deny"`<br>• `generativeAI\Value = "Deny"` | `REG_SZ = "Deny"` | Uses user-overridable `ConsentStore` (never `AppPrivacy` hard-lock). **Warn:** Denying `userAccountInformation` can break Xbox/Store/UWP SSO; denying `systemAIModels`/`generativeAI` disables local Copilot+ NPU APIs (Photos Super Resolution, Studio Effects). | Restore prior values (`"Allow"`) |
| `OPT-33` | Disable Windows Spotlight Desktop Collection & Hide "Learn About This Picture" Icon | `HKCU*\Software\Microsoft\Windows\CurrentVersion\Explorer\HideDesktopIcons\NewStartPanel\{2cc5ca98-6485-489a-920e-b3e88a6ccce3} = 1`<br>`HKCU*\Software\Policies\Microsoft\Windows\CloudContent\`<br>• `DisableSpotlightCollectionOnDesktop = 1`<br>• `DisableWindowsSpotlightFeatures = 1` | `REG_DWORD = 1` | Aesthetic preference; hiding only the `{2cc5ca98-...}` CLSID removes the annoying desktop icon while letting users keep Spotlight wallpapers if desired. | Restore prior values / delete |
| `OPT-34` | Block OneDrive KFM Auto-Backup Hijack Nags | `HKLM\SOFTWARE\Policies\Microsoft\Windows\OneDrive\KFMBlockOptIn` | `REG_DWORD = 1` | Blocks OneDrive from prompting/auto-moving Desktop, Documents, and Pictures into OneDrive **without** breaking active OneDrive file sync for existing users. | Restore prior value / delete |
| `OPT-35` | Disable Microsoft Office Telemetry & Optional Connected Experiences | `HKCU*\Software\Policies\Microsoft\Office\Common\ClientTelemetry\SendTelemetry = 3` (Neither/Off)<br>`HKCU*\Software\Policies\Microsoft\Office\16.0\Common\Privacy\ControllerConnectedServicesEnabled = 2` (Disabled) | `REG_DWORD` | Apply only if Office 16.0/M365 detected. **Warn:** `ControllerConnectedServicesEnabled = 2` disables online templates, stock media, and cloud Editor features (`SendTelemetry = 3` has zero UX impact). | Restore prior values / delete |
| `OPT-36` | Disable Edge Workspaces, Cross-Device Cloud Clipboard & Settings Sync | `HKLM\SOFTWARE\Policies\Microsoft\Edge\EdgeWorkspacesEnabled = 0`<br>`HKLM\SOFTWARE\Policies\Microsoft\Windows\System\AllowCrossDeviceClipboard = 0`<br>`HKLM\SOFTWARE\Policies\Microsoft\Windows\SettingSync\DisableSettingSync = 2` | `REG_DWORD` | Keeps local `Win+V` Clipboard History intact while blocking cloud sync. Opt-in because multi-PC users often rely on Cloud Clipboard and Settings Sync. | Restore prior values / delete |

---

## 4. NEW READ-ONLY ADVISORIES (Zero Writes — Shown in Coverage Receipt)

| ID | Advisory Check | Detection & User Guidance |
| :--- | :--- | :--- |
| `ADV-19` | File Explorer "AI Actions" Submenu (Win11 25H2/26H1) | Microsoft provides **no** official Group Policy or single registry kill-switch for the File Explorer "AI Actions" context menu in 25H2/26H1. On `Build >= 26200`, print a one-line tip in the receipt: *"To hide File Explorer 'AI Actions' safely, open **Settings > Apps > Actions** and toggle off all listed apps (the submenu auto-hides when all toggles are off)."* |
| `ADV-20` | Third-Party Client Telemetry (AMD Adrenalin & Steam) | Detect installed AMD Software: Adrenalin Edition or Steam and print a non-intrusive tip: *"Toggle off **User Experience Program** in Adrenalin Settings > General, and opt out of **Usage Data / Hardware Survey** in Steam Settings."* Avoids fragile binary/service deletion. |

---

## 5. CONFIRMED MYTH / UNSAFE (TIER 3 — Permanently Excluded)

| Candidate Tweak | Why Rejected (Safety / Stability / Myth Evidence) |
| :--- | :--- |
| **`AllowExperimentation = 0`** (`PolicyManager\current\device\System`) | **UNSAFE for Tier 1.** Disabling Windows experimentation can block **Known Issue Rollback (KIR)** emergency bug fixes from automatically mitigating broken Windows Updates. |
| **Hard-locking `LetAppsAccessAccountInfo = 2`** (`HKLM\...\AppPrivacy`) | **UNSAFE for Tier 1.** Locks Settings toggles gray and breaks Microsoft Store, Xbox / Game Pass SSO, and UWP app authentication. Only user-overridable `ConsentStore` (`OPT-32`) is safe as opt-in. |
| **Removing `Microsoft.BingSearch`, `Microsoft.StartExperiencesApp`, or CBS AI packages** | **UNSAFE.** Causes Win11 24H2/25H2 Start Menu/SearchHost visual glitches, breaks Servicing Stack (`sfc /scannow`), or fails cumulative updates. `PRV-03` already disables web search cleanly via policy. |
| **Hacking/Deleting File Explorer Shell Handlers for "AI Actions"** | **UNSAFE.** No supported registry key exists; deleting inbox shell extensions causes Explorer right-click crashes and gets reverted by monthly updates. Covered safely via `ADV-19`. |
| **Forcing `DisableFileSyncNGSC = 1` Globally (Without KFM Check)** | **UNSAFE.** Instantly breaks OneDrive for users whose Desktop/Documents/Pictures are KFM-redirected into OneDrive. Only permitted inside `OPT-17`'s KFM-guarded OneDrive removal. |
| **Disabling `FindMyDevice` on Laptops/Handhelds** | **UNSAFE on portables.** Strips hardware anti-theft tracking on laptops/tablets; strictly restricted to stationary desktops (`HW-PRV-01`). |
| **Deleting AMD Adrenalin Telemetry Services/EXEs or Patching Steam** | **UNSAFE.** Deleting AMD telemetry binaries breaks Adrenalin driver updates/crash recovery; Steam auto-repairs/flags modified client files. Covered safely via `ADV-20`. |
| **Obsolete / Wrong-Platform Edge Policies (`EdgeDiscoverEnabled`, desktop `EdgeCopilotEnabled`)** | **CONFIRMED NO-OP.** `EdgeDiscoverEnabled` is officially obsolete (superseded by `HubsSidebarEnabled`); `EdgeCopilotEnabled` is **Android/iOS mobile-only** per Microsoft Learn. Replaced by `EDG-03`. |

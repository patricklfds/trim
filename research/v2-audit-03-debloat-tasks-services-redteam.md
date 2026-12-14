# v2.0 Adversarial Safety Audit 03: Deep Background Silence (Tasks, RAM Blocks, Services & Maintenance)

**Target Audited:** [v2-05-deep-debloat-background-silence.md](file:///c:/Users/patri/OneDrive/Documentos/Projects/optimize/research/v2-05-deep-debloat-background-silence.md) & [v2-00-FRONTIER-CANDIDATES.md](file:///c:/Users/patri/OneDrive/Documentos/Projects/optimize/research/v2-00-FRONTIER-CANDIDATES.md)  
**Baseline Cross-Checked:** [TWEAK-CATALOG.md](file:///c:/Users/patri/OneDrive/Documentos/Projects/optimize/research/TWEAK-CATALOG.md) (v1.0) + live Windows 11 Build `26300` service/dependency verification + Win10 22H2 / Win11 23H2 / 24H2 / 25H2 web verification.  
**Audit Bar:** Zero breakage to Windows Update (cumulative & feature upgrades), Microsoft Defender, Microsoft Store, Start/Windows Search, Photos, Gaming Services / AMD X3D / anti-cheats, OEM drivers, or Windows Insider rings.

---

## Executive Summary & Verdict Rollup

**Overall Audit Status:** `ISSUES` (multiple high-impact safety hazards, default-Disabled traps, and UI-locking policy writes caught before implementation).

| Category | Total Audited | `CERTIFIED SAFE` | `NEEDS GUARD` | `DEMOTE TO OPT-IN` | `REJECT / CUT` |
| :--- | :---: | :---: | :---: | :---: | :---: |
| **`TSK-02` Scheduled Tasks** *(spec says 18/21; table has 22)* | 22 | 15 | 5 | 2 | 0 |
| **`TSK-03` WWAN Scheduled Tasks** | 3 | 0 | 3 | 0 | 0 |
| **`RAM-01..RAM-05` Idle RAM & Process Blocks** *(6 sub-items)* | 6 | 3 | 2 | 1 | 1 *(BingSearch bg block)* |
| **`SVC-03` (`Auto -> Manual`)** | 3 | 1 | 2 | 0 | 0 |
| **`SVC-04` (`-> Disabled`)** | 8 | 2 | 0 | 0 | 6 *(default-Disabled traps)* |
| **`SVC-05` (HW-Gated `-> Disabled`)** | 3 | 0 | 1 | 2 | 0 |
| **`MNT-02` (Maintenance `WakeUp = 0`)** | 1 | 0 | 1 *(drop Policy key)* | 0 | 0 |

### Top Critical Catches
1. **`RAM-03` (`BackgroundAccessApplications\Microsoft.BingSearch_8wekyb3d8bbwe`):** **`REJECT / CUT`**. Blocking `Microsoft.BingSearch` background execution on Win11 24H2/25H2 causes Start Search (`SearchHost.exe`) to hang on a perpetual spinner or render blank flyouts. Official policy keys in v1 `PRV-03` + `IsMSACloudSearchEnabled`/`IsAADCloudSearchEnabled = 0` already stop Bing/Cloud search cleanly without breaking Search.
2. **`RAM-02` (`BackgroundAccessApplications\Microsoft.Windows.Photos_8wekyb3d8bbwe`):** **`DEMOTE TO OPT-IN`**. Silently blocking Photos background execution breaks iCloud/OneDrive photo background sync, OCR/People indexing, and can trigger 24H2 Photos launch spinners if out of sync with Win11 AppModel state.
3. **`TSK-02` (`Microsoft Compatibility Appraiser Exp`):** **`DEMOTE TO OPT-IN`**. On Win11 24H2/25H2, `appraiser.dll` writes `AppCompatFlags` readiness markers used by Windows Update for **major feature upgrade eligibility and Safeguard Hold clearance**. Disabling it in Tier 1 Auto undermines WU feature-upgrade readiness. *(Base note: v1 `TSK-01` already disables legacy `Microsoft Compatibility Appraiser` — consider adding an Insiders/MDM guard and feature-upgrade note there too.)*
4. **`SVC-04` Default-`Disabled` Trap (6 of 8 services: `RemoteAccess`, `NetTcpPortSharing`, `shpamsvc`, `DialogBlockingService`, `UevAgentService`, `AppVClient`):** **`REJECT / CUT`**. Live-verified `Disabled` (or absent) by default on stock Win10/11. A Tier 1 rule targeting these achieves **0% gain on stock PCs** and **100% breakage** on the only machines where a user/tool explicitly enabled them (e.g., `RemoteAccess` for Incoming Connections/RRAS, `NetTcpPortSharing` for WCF `net.tcp://` dev apps, `shpamsvc` for Shared PC Mode).
5. **`MNT-02` Policy Key UI Lock:** **`NEEDS GUARD`**. Keep `HKLM\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Schedule\Maintenance\WakeUp = 0`, but **drop** `HKLM\SOFTWARE\Policies\Microsoft\Windows\Task Scheduler\Maintenance\WakeUp = 0` (`msched.admx`), which greys out and locks the Control Panel checkbox.
6. **Spec Count Mismatch:** `v2-05` Executive Summary lists `TSK-02 (18 tasks)`, `v2-00` lists `21`, while the `TSK-02` table actually contains **22 distinct tasks** (21 rows, with row 21 combining 2 Work Folders tasks).

---

## 1. Scheduled Tasks Audit (`TSK-02` — All 22 Tasks & `TSK-03` — All 3 Tasks)

### 1.1 `TSK-02` Individual Task Audit

| # | Task Path & Name | Win10 22H2 / Win11 23H2–25H2 Risk Analysis | Verdict | Required Guard / Action |
| :-: | :--- | :--- | :--- | :--- |
| 1 | `\Microsoft\Windows\Application Experience\Microsoft Compatibility Appraiser Exp` | Runs `compattelrunner.exe -m:appraiser.dll -f:DoScheduledTelemetryRun express`. Refreshes `AppCompatFlags` hardware/driver readiness cache used by Windows Update for major feature upgrade offers (24H2→25H2→26H2) and Safeguard Hold clearance. Cumulative monthly updates still work, but feature upgrades can stall. | **`DEMOTE TO OPT-IN`** | Move to Tier 2B Opt-In with explicit warning ("may delay major OS feature upgrades until reverted"). Skip on Insiders & Domain/MDM. |
| 2 | `\Microsoft\Windows\Application Experience\MareBackup` | Runs `compattelrunner.exe -m:aemarebackup.dll -f:BackupMareData`. Win32 app inventory telemetry backup. Zero runtime impact on games/Store/Defender/cumulative WU; used by enterprise Intune/SCCM upgrade readiness. | **`NEEDS GUARD`** | Skip on **Windows Insiders** AND **Domain/MDM-joined PCs**. |
| 3 | `\Microsoft\Windows\Device Information\Device` | `devicecensus.exe SystemCxt`. Hardware census telemetry. Does **not** break WU driver targeting (`UsoSvc`/PnP handles drivers), Defender, or Store. Used by Insider flight targeting. | **`NEEDS GUARD`** | Add **Skip on Windows Insiders** guard (spec currently says "All Win10/11"). |
| 4 | `\Microsoft\Windows\Device Information\Device User` | `devicecensus.exe UserCxt`. Per-user hardware census at logon/idle. Zero WU/Store/Defender breakage on retail builds. | **`NEEDS GUARD`** | Add **Skip on Windows Insiders** guard. |
| 5 | `\Microsoft\Windows\Diagnosis\Scheduled` | Automatic Maintenance background diagnostic script runner. Manual Settings Troubleshooters, WU, Defender, and Store remain 100% intact. | **`CERTIFIED SAFE`** | Skip if absent. |
| 6 | `\Microsoft\Windows\Diagnosis\RecommendedTroubleshootingScanner` | Polls cloud-recommended troubleshooter mitigations. Zero impact on WU, Defender, Store, or manual troubleshooting (suppresses optional cloud nag fixes). | **`CERTIFIED SAFE`** | Skip if absent. |
| 7 | `\Microsoft\Windows\Diagnosis\UnexpectedCodepath` | `UCConfigTask.exe`. Logs diagnostic telemetry for unexpected OS codepaths. Zero functional dependency. | **`CERTIFIED SAFE`** | Skip on Insiders + skip if absent. |
| 8 | `\Microsoft\Windows\DiskFootprint\Diagnostics` | `disksnapshot.exe -z`. Disk footprint diagnostic snapshot. Independent of `StorageSense`, `ScheduledDefrag` (TRIM), and SMART health. | **`CERTIFIED SAFE`** | Strictly preserve `DiskFootprint\StorageSense`. |
| 9 | `\Microsoft\Windows\Sustainability\SustainabilityTelemetry` | `EcoScoreTask.dll` carbon/energy telemetry. Zero effect on power plans, battery life, or WU. | **`CERTIFIED SAFE`** | Win11 22H2+; skip if absent. |
| 10 | `\Microsoft\Windows\PerformanceTrace\ShowFeedbackToast` | Win11 24H2/25H2 perf-trace feedback toast nag. Zero OS dependency. | **`CERTIFIED SAFE`** | Keep existing Insiders guard; skip if absent. |
| 11 | `\Microsoft\Windows\PerformanceTrace\WhesvcToast` | Win11 24H2/25H2 `whesvc` performance toast trigger. Zero OS dependency. | **`CERTIFIED SAFE`** | Keep existing Insiders guard; skip if absent. |
| 12 | `\Microsoft\Windows\Flighting\FeatureConfig\UsageDataFlushing` | Flushes Controlled Feature Rollout (CFR) usage telemetry. Preserves `ReconcileFeatures`, `ReconcileConfigs`, `SafeguardsReconciliation`. | **`CERTIFIED SAFE`** | Keep existing Insiders guard (`EnablePreviewBuilds`). |
| 13 | `\Microsoft\Windows\Flighting\FeatureConfig\UsageDataReporting` | Uploads CFR usage telemetry. Zero WU/Store/Defender breakage. | **`CERTIFIED SAFE`** | Keep existing Insiders guard. |
| 14 | `\Microsoft\Windows\Flighting\FeatureConfig\UsageDataReceiver` | CFR telemetry receiver wakeup. Zero WU/Store/Defender breakage. | **`CERTIFIED SAFE`** | Keep existing Insiders guard. |
| 15 | `\Microsoft\Windows\Flighting\FeatureConfig\GovernedFeatureUsageProcessing` | Processes governed feature usage telemetry. Does not affect feature reconciliation or security mitigations. | **`CERTIFIED SAFE`** | Keep existing Insiders guard. |
| 16 | `\Microsoft\Windows\Maintenance\WinSAT` | Idle hardware benchmark bursts. Legacy Windows Experience Index; zero impact on Win10/11 gaming, DirectX, WU, or Store. | **`CERTIFIED SAFE`** | Skip if absent. |
| 17 | `\Microsoft\Windows\NetTrace\GatherNetworkInfo` | Legacy `gatherNetworkInfo.vbs` diagnostic task (absent on newer Win11 24H2/25H2). | **`CERTIFIED SAFE`** | Skip if absent. |
| 18 | `\Microsoft\Windows\PI\Sqm-Tasks` | Legacy SQM Customer Experience Improvement telemetry. | **`CERTIFIED SAFE`** | Skip if absent. |
| 19 | `\Microsoft\Windows\RetailDemo\CleanupOfflineContent` | Retail demo cleanup; aligns with v1 `SVC-01` (`RetailDemo`). | **`CERTIFIED SAFE`** | Skip if absent. |
| 20 | `\Microsoft\Windows\Location\Notifications` | Manages location privacy alerts and geofencing notification triggers. Disabling can silently suppress location notifications for Weather, Maps, or **Find My Device**, while saving ~0 resources (v1 `SVC-02` already sets `lfsvc` to `Manual`). | **`DEMOTE TO OPT-IN`** | Move to Tier 2B Opt-In (breaks location notification triggers / Find My Device alerts). |
| 21 | `\Microsoft\Windows\Work Folders\Work Folders Logon Synchronization` | Enterprise Work Folders logon sync. Safe on unconfigured consumer PCs, but power users on Pro/Ent can configure Work Folders on non-domain workgroups. | **`NEEDS GUARD`** | Skip on Domain/MDM **AND** skip if `HKCU*\Software\Microsoft\Windows\CurrentVersion\WorkFolders` is configured. |
| 22 | `\Microsoft\Windows\Work Folders\Work Folders Maintenance Work` | Enterprise Work Folders maintenance sync. Same workgroup edge case as #21. | **`NEEDS GUARD`** | Skip on Domain/MDM **AND** skip if Work Folders is configured. |

### 1.2 `TSK-03` Cellular / WWAN Scheduled Tasks Audit

| # | Task Path & Name | Risk Analysis | Verdict | Required Guard / Action |
| :-: | :--- | :--- | :--- | :--- |
| 1 | `\Microsoft\Windows\WwanSvc\NotificationTask` | Safe when no cellular hardware exists, **but** `Get-NetAdapter` misses disabled internal eSIM/WWAN modems and unplugged USB 4G/5G dongles on traveling laptops. | **`NEEDS GUARD`** | Restrict to **Desktop non-laptop (`PCSystemType == 1` & no battery)** + non-MDM + `netsh mbn show interfaces` empty + `Get-PnpDevice` has zero WWAN/MBIM/Cellular devices (including disabled). |
| 2 | `\Microsoft\Windows\WwanSvc\OobeDiscovery` | Same cellular modem / USB dongle detection gap on laptops. | **`NEEDS GUARD`** | Same tightened Desktop + zero-WWAN PnP + non-MDM predicate. |
| 3 | `\Microsoft\Windows\Management\Provisioning\Cellular` | Same cellular carrier provisioning risk on LTE/5G laptops or eSIM devices. | **`NEEDS GUARD`** | Same tightened Desktop + zero-WWAN PnP + non-MDM predicate. |

---

## 2. Idle RAM & Process Elimination Audit (`RAM-01..RAM-05`)

| ID | Target Mechanism | Win10 22H2 / Win11 23H2–25H2 Risk Analysis | Verdict | Required Guard / Action |
| :--- | :--- | :--- | :--- | :--- |
| **`RAM-01`** | `TaskbarDa = 0` + `BackgroundAccessApplications\MicrosoftWindows.Client.WebExperience_cw5n1h2txyewy` (`Disabled=1, DisabledByUser=1`) | `TaskbarDa = 0` is the official Win11 Taskbar Widgets toggle. Per-package `WebExperience` background block does not set `GlobalUserDisabled = 1` and does not uninstall the package; zero impact on Store, Search, Photos, or Defender. Aligns with v1 `PRV-04` (`AllowNewsAndInterests = 0`). | **`CERTIFIED SAFE`** | Win11 `Build >= 22000`; only write `BackgroundAccessApplications` subkey if `MicrosoftWindows.Client.WebExperience` is installed. |
| **`RAM-02`** | `BackgroundAccessApplications\Microsoft.Windows.Photos_8wekyb3d8bbwe` (`Disabled=1, DisabledByUser=1`) | **User feature breakage & 24H2 risk:** Breaks background iCloud/OneDrive photo sync, background OCR/People/Memories indexing, and background video exports. Direct registry writes without matching Win11 Settings AppModel state have also caused occasional Photos launch spinners/hangs on 24H2. | **`DEMOTE TO OPT-IN`** | Move to Tier 2B Opt-In with explicit warning about Photos cloud sync & OCR/People indexing. |
| **`RAM-03` (Part A)** | `SearchSettings\IsMSACloudSearchEnabled = 0`, `IsAADCloudSearchEnabled = 0` | Official Settings toggles (*Privacy & security > Search permissions > Cloud content search*). Verified to **fix** Win11 24H2/25H2 Start Search initialization lag and network-timeout hangs. However, disabling `IsAADCloudSearchEnabled` on Entra-ID/Domain work PCs breaks SharePoint/M365 search in Start. | **`NEEDS GUARD`** | Keep `IsMSACloudSearchEnabled = 0` in Tier 1; **skip `IsAADCloudSearchEnabled = 0` on Domain/MDM/Entra-ID-joined PCs**. |
| **`RAM-03` (Part B)** | `BackgroundAccessApplications\Microsoft.BingSearch_8wekyb3d8bbwe` (`Disabled=1, DisabledByUser=1`) | **CRITICAL WIN11 24H2/25H2 BREAKAGE:** `SearchHost.exe` tightly couples the Start Menu search flyout to `Microsoft.BingSearch` WebView2 IPC. Blocking `Microsoft.BingSearch` under `BackgroundAccessApplications` causes **perpetual loading spinners, 10–30s hangs, or blank Start Search flyouts**. Redundant with v1 `PRV-03` (`DisableSearchBoxSuggestions=1`, `DisableWebSearch=1`, `AllowCloudSearch=0`) + Part A above. | **`REJECT / CUT`** | **Remove completely.** Never write `BackgroundAccessApplications` blocks for `Microsoft.BingSearch`. |
| **`RAM-04`** | `BackgroundAccessApplications\Microsoft.Edge.GameAssist_8wekyb3d8bbwe` (`Disabled=1, DisabledByUser=1`) | Edge Game Assist is an optional Game Bar widget; Microsoft officially supports disabling its background execution or uninstalling it. Zero impact on Xbox Game Bar, Game Mode, AMD Dual-CCD X3D `amd3dvcacheSvc`, Edge, or WebView2. | **`CERTIFIED SAFE`** | Apply only if `Microsoft.Edge.GameAssist` package is installed. |
| **`RAM-05`** | 1) `HKCU*\Software\Microsoft\Windows\Shell\ClickToDo\DisableClickToDo = 1`;<br>2) `WSAIFabricSvc` (`Auto -> Manual`) | 1) `Shell\ClickToDo\DisableClickToDo = 1` is the valid user-preference key complementing v1 `AI-02`'s official policy (`HKLM\SOFTWARE\Policies\Microsoft\Windows\WindowsAI\DisableClickToDo = 1`). Safe.<br>2) `WSAIFabricSvc` (`Manual`, never `Disabled`) avoids boot-time `WorkloadsSessionHost.exe` RAM bloat while allowing on-demand start. **However**, abruptly stopping it mid-session on Copilot+ NPU devices can interrupt Studio Effects / Semantic Search / AI tools. Also duplicates v1 `OPT-17` (which placed `WSAIFabricSvc` in Tier 2B). | **`NEEDS GUARD`** | Keep `ClickToDo` user key (`CERTIFIED SAFE`). For `WSAIFabricSvc`: set `StartupType = Manual` only (do **not** force-stop active sessions; never `Disabled`), skip on Copilot+ NPU devices unless opted in, and deduplicate with `SVC-03` & v1 `OPT-17`. |

---

## 3. Services Audit (`SVC-03`, `SVC-04`, `SVC-05` — All 14 Services)

Live-verified against Windows 11 Build `26300` (`Get-Service` + dependency tree) and cross-checked across Win10 22H2 / Win11 23H2–25H2:

### 3.1 `SVC-03` (`Automatic -> Manual`)

| # | Service | Live Default & Deps | Risk Analysis | Verdict | Required Guard / Action |
| :-: | :--- | :--- | :--- | :--- | :--- |
| 1 | `InventorySvc` | `Automatic` (Running)<br>Deps: `RpcSs`, DepBy: None | RPC host for Compatibility Appraiser (`CompatTelRunner`/`aeinv.dll`). Setting to **`Disabled`** breaks WU feature upgrades and AppCompat caching; setting to **`Manual`** allows SCM demand-start when WU/Setup invokes it. However, Insiders and Intune/SCCM enterprise upgrade readiness expect `Automatic`. | **`NEEDS GUARD`** | Strictly `Manual` (never `Disabled`). Skip on **Windows Insiders** AND **Domain/MDM-joined PCs**. Do not force-stop if Windows Update/Setup is active. |
| 2 | `whesvc` | `Automatic` (Running)<br>Deps: `RpcSs`, DepBy: None | Win11 24H2/25H2 local health/perf ETW tracing (`DiagOutputDir\Whesvc`). `Disabled` causes Task Scheduler error loops; `Manual` eliminates constant idle tracing with zero WU/Defender/Store/anti-cheat breakage. | **`CERTIFIED SAFE`** | Strictly `Manual` (never `Disabled`). Keep existing Insiders guard. |
| 3 | `WSAIFabricSvc` | `Automatic` (Running)<br>Deps: `StateRepository`, `BrokerInfrastructure`, etc.<br>DepBy: None | Windows AI Components Host (`WorkloadsSessionHost.exe`). `Disabled` causes UI hangs/errors; `Manual` stops boot-time auto-launch while permitting demand-start. | **`NEEDS GUARD`** | Win11 24H2+ (`Build >= 26100`), `Manual` only, do not abruptly stop active NPU/Studio Effects sessions, skip on Copilot+ NPU devices unless opted in. |

### 3.2 `SVC-04` (`-> Disabled`) — Default-`Disabled` Trap Audit

> **Key Adversarial Principle:** On stock Win10/11, 6 of the 8 `SVC-04` services are **already `Disabled` (or absent) by default**. Targeting them in Tier 1 Auto yields **0% benefit on stock PCs** and **100% breakage** on the exact niche machines where a user, developer, or VPN/enterprise tool intentionally enabled them.

| # | Service | Live Default & Deps | Risk Analysis | Verdict | Required Guard / Action |
| :-: | :--- | :--- | :--- | :--- | :--- |
| 4 | `AssignedAccessManagerSvc` | `Manual` (Pro/Ent) / Absent (Home)<br>DepBy: None | Single-app kiosk mode only. Zero consumer/gaming dependency. | **`CERTIFIED SAFE`** | Skip on Domain/MDM, skip if absent, and skip if `HKLM\SOFTWARE\Microsoft\Windows\AssignedAccessConfiguration` exists. |
| 5 | `DialogBlockingService` | Absent (Home/Pro) / `Disabled` (Ent/IoT)<br>DepBy: None | Embedded/kiosk dialog filter. Only enabled when Embedded features are deliberately installed. | **`REJECT / CUT`** | Cut from Tier 1 (zero gain on consumer PCs; breaks intentional Embedded/Kiosk setups). |
| 6 | `NetTcpPortSharing` | **`Disabled`** (Stopped)<br>DepBy: None | Already `Disabled` by default. Only non-disabled when a local .NET WCF (`net.tcp://`) developer or enterprise app explicitly enables it. | **`REJECT / CUT`** | Cut from Tier 1 (default-Disabled trap; breaks WCF apps on the only PCs where it's enabled). |
| 7 | `RemoteAccess` | **`Disabled`** (Stopped)<br>Deps: `Http,RasMan,RpcSs,Bfe`<br>DepBy: None | **VPN/RRAS check:** Does **not** break client VPNs (Windows built-in VPN uses `RasMan`/`SstpSvc`/`IKEEXT`; WireGuard/OpenVPN use Wintun/WireGuardNT). **HOWEVER**, `RemoteAccess` is already `Disabled` by default on Win10/11 client — the *only* PCs where it is enabled are machines running **RRAS or Windows Incoming Connections (VPN server)**, which disabling breaks 100%. | **`REJECT / CUT`** | Cut from Tier 1 (default-Disabled trap: 0% gain on stock PCs, breaks RRAS / Incoming Connections VPN servers where enabled). |
| 8 | `shpamsvc` | **`Disabled`** (Stopped)<br>Deps: `RpcSs,ProfSvc`, DepBy: None | Already `Disabled` by default on stock Win10/11. Only enabled when Shared PC Mode is intentionally configured. | **`REJECT / CUT`** | Cut from Tier 1 (default-Disabled trap). |
| 9 | `UevAgentService` | Absent / **`Disabled`**<br>DepBy: None | Enterprise UE-V roaming; already absent or `Disabled` on consumer Win10/11. | **`REJECT / CUT`** | Cut from Tier 1 (default-Disabled trap). |
| 10 | `AJRouter` | `Manual` (Win10 22H2 / Win11 23H2); **Removed in Win11 24H2+**<br>DepBy: None | Deprecated AllJoyn IoT router framework removed by Microsoft in 24H2. Zero modern OS dependencies. | **`CERTIFIED SAFE`** | Skip if absent (already removed on 24H2+). |
| 11 | `AppVClient` | Absent / **`Disabled`**<br>DepBy: None | Enterprise App-V streaming; already absent or `Disabled` on consumer Win10/11. | **`REJECT / CUT`** | Cut from Tier 1 (default-Disabled trap). |

### 3.3 `SVC-05` (Hardware-Gated `-> Disabled`)

| # | Service | Live Default & Deps | Risk Analysis | Verdict | Required Guard / Action |
| :-: | :--- | :--- | :--- | :--- | :--- |
| 12 | `tzautoupdate` | **`Disabled`** (Stopped)<br>DepBy: None | **DST check:** Does **NOT** break Daylight Saving Time (DST is handled by `HKLM\SYSTEM\CurrentControlSet\Control\TimeZoneInformation` + `w32time`). However, `tzautoupdate` is already `Disabled` by default when "Set time zone automatically" is off; if it is `Manual` (`3`), the user explicitly turned that Settings toggle ON, and disabling it breaks their Settings UI toggle for 0 MB RAM savings. | **`DEMOTE TO OPT-IN`** | Move to Tier 2B Opt-In (Desktop-only) or drop — zero gain when already `Disabled`, overrides explicit user Settings toggle if `Manual`. |
| 13 | `SEMgrSvc` | `Manual` (Stopped)<br>Deps: `RpcSs`, DepBy: None | Already `Manual` (`Stopped`, 0 idle RAM/CPU) when no NFC hardware is present. Disabling saves 0 resources while breaking future plug-and-play **USB NFC / FIDO2 tap readers** if connected later. | **`DEMOTE TO OPT-IN`** | Move to Tier 2B Opt-In (0 idle RAM/CPU savings vs `Manual`, risks breaking future USB NFC readers). |
| 14 | `WwanSvc` | `Manual` (Stopped)<br>Deps: `RpcSs,NdisUio`<br>DepBy: `McmSvc,wlpasvc` | Already `Manual` (`Stopped`, 0 idle RAM/CPU) without cellular hardware. Disabling on a laptop breaks future **USB 4G/5G cellular dongles** or disabled internal eSIM modems. | **`NEEDS GUARD`** | Restrict strictly to **Desktop non-laptop (`PCSystemType == 1` & no battery)** + non-MDM + `netsh mbn show interfaces` empty + zero WWAN/MBIM PnP devices (including disabled). Skip all laptops. |

---

## 4. Automatic Maintenance Wake-Up Audit (`MNT-02`)

| Target | Win10 22H2 / Win11 23H2–25H2 Risk Analysis | Verdict | Required Guard / Action |
| :--- | :--- | :--- | :--- |
| **Target 1:** `HKLM\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Schedule\Maintenance\WakeUp = 0` (`REG_DWORD`) | Exact registry backing of *Control Panel > Security and Maintenance > Change maintenance settings > "Allow scheduled maintenance to wake up my computer at the scheduled time"* (unchecked). Does **not** set `MaintenanceDisabled = 1`; SSD TRIM, Defender idle scans, .NET NGEN, and `StartComponentCleanup` continue running normally during daytime idle. Safe on both S3 and Modern Standby (S0ix) systems. | **`CERTIFIED SAFE`** | Keep in Tier 1 Auto (capture prior value for clean revert). |
| **Target 2:** `HKLM\SOFTWARE\Policies\Microsoft\Windows\Task Scheduler\Maintenance\WakeUp = 0` (`REG_DWORD`) | Group Policy override (`msched.admx` `WakeUpPolicy`). **Greys out and locks** the Control Panel maintenance wake-up checkbox so the user cannot change it via Windows UI. Unnecessary on consumer PCs when Target 1 already controls the setting cleanly. | **`REJECT / CUT`** | **Drop Target 2** from Tier 1 Auto. Keep only Target 1 (overall `MNT-02` verdict: **`NEEDS GUARD`**). |

---

## 5. Summary of Required Changes Before Phase 2 Implementation

1. **Cut / Reject (8 items):**
   - `RAM-03` Part B: `BackgroundAccessApplications\Microsoft.BingSearch_8wekyb3d8bbwe` (breaks Win11 24H2/25H2 Start Search).
   - `SVC-04` default-Disabled traps (6 services): `RemoteAccess`, `NetTcpPortSharing`, `shpamsvc`, `DialogBlockingService`, `UevAgentService`, `AppVClient`.
   - `MNT-02` Policy key: `HKLM\SOFTWARE\Policies\Microsoft\Windows\Task Scheduler\Maintenance\WakeUp = 0` (locks Control Panel UI).
2. **Demote to Tier 2B Opt-In (5 items):**
   - `TSK-02`: `Microsoft Compatibility Appraiser Exp` (WU feature-upgrade readiness), `Location\Notifications` (Find My Device / location alerts).
   - `RAM-02`: `BackgroundAccessApplications\Microsoft.Windows.Photos_8wekyb3d8bbwe` (breaks Photos cloud sync / OCR indexing; 24H2 launch spinner risk).
   - `SVC-05`: `tzautoupdate` (does not break DST, but overrides user Settings toggle for 0 savings), `SEMgrSvc` (0 idle savings vs `Manual`, breaks future USB NFC readers).
3. **Add/Tighten Guards (11 items):**
   - `TSK-02`: Add Domain/MDM guard to `MareBackup`; add Insiders guard to `Device Information\Device` & `Device User`; add configured-state check to both `Work Folders\*` tasks.
   - `TSK-03` (3 tasks) & `SVC-05` (`WwanSvc`): Restrict to Desktop non-laptop + non-MDM + `netsh mbn show interfaces` empty + zero WWAN/MBIM PnP devices (including disabled).
   - `RAM-03` Part A: Skip `IsAADCloudSearchEnabled = 0` on Domain/MDM/Entra-ID PCs.
   - `RAM-05` / `SVC-03` (`WSAIFabricSvc`): Set `Manual` only (no abrupt stop of active sessions; skip on Copilot+ NPU devices unless opted in; deduplicate with v1 `OPT-17`).
   - `SVC-03` (`InventorySvc`): Skip on Domain/MDM in addition to Insiders; `Manual` only.
   - `MNT-02`: Write local `Schedule\Maintenance\WakeUp = 0` only.
4. **Fix Spec Count:** Update `v2-05` Executive Summary (`18` -> `22` audited, `15` certified + `5` guarded = `20` remaining in `TSK-02` after 2 demotions).

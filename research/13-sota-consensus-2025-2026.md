# 13 — State-of-the-Art Consensus Sweep (2025–2026 Frontier)

> **Scope:** Final pre-implementation frontier verification against `00-MASTER-SPEC.md` across Windows 11 24H2/25H2 (and Windows 10 22H2), surveying 2025–2026 consensus from `r/OptimizedGaming`, `r/Windows11`, Blur Busters, Calypto, Microsoft Learn ADMX/CSP documentation, and leading open-source optimizers (`WinUtil`, `Win11Debloat`, `RemoveWindowsAI`).

---

## Executive Verdict

`00-MASTER-SPEC.md` (v2) already captures **~95%+ of the proven 2025–2026 performance, latency, and stability consensus** and correctly rejects the major frontier traps (including the Windows 11 25H2 `nvmedisk.sys` FeatureManagement hack, VBS/HVCI auto-disabling, and legacy `bcdedit` myths).

This sweep identifies:
- **6 new Tier 1 (Safe Default) additions** — all official Microsoft ADMX/CSP policies introduced or expanded in 2025–2026 for Windows 11 24H2/25H2 AI bloat (Settings AI Agent, Windows Copilot policy, Notepad AI, Paint generative AI, Edge 132+ local GenAI model download, and Edge Copilot policy).
- **3 new Tier 2 (Opt-In) additions** — newly exposed 2025–2026 service, inbox AppX packages, and Win11 25H2 toggle (`WSAIFabricSvc`, `MSTeams`/`OutlookForWindows`/`CrossDevice`, and File Explorer preloading).
- **5 confirmed Tier 3 (Rejected Frontier Hype / Unsafe) items** — including `bbr2` TCP congestion control (still causes severe localhost/loopback IPC stalls on 24H2/25H2), aggressive CBS AI file stripping (`RemoveWindowsAI` file-deletion routines), `nvmedisk.sys` StorPort/FeatureManagement hacks, `Microsoft.StartExperiencesApp` blanket removal, and forced Xbox Full Screen Experience `DeviceForm` spoofing.

---

## 1. Real-World 2025–2026 Status Verification

### 1.1 Windows 11 24H2/25H2 `bbr2` TCP Congestion Provider — **STILL BROKEN (Tier 3: Reject)**
- **2025–2026 Status:** Still **not safe** for general Windows 11 24H2/25H2 systems. Microsoft continues to default to `CUBIC` for good reason.
- **Documented Failure Modes on 24H2/25H2:**
  - **Loopback / `127.0.0.1` IPC stalls:** Because BBR2's pacing and `ProbeRTT` state machine assumes non-zero RTT and bottleneck bandwidth, applying `bbr2` to `Internet`/`InternetCustom`/`Datacenter` templates breaks zero-RTT localhost IPC.
  - **Real-world breakage:** Steam UI freezes (`steamwebhelper` hangs in background), Battle.net `BLZBNTAGT00000841` ("agent service is asleep"), Sunshine/Moonlight WebUI `ERR_CONNECTION_TIMED_OUT`, VS Code Remote/container proxy timeouts, Firefox `NS_BINDING_ABORT`, and local Python/indexer socket stalls.
  - Even workarounds like `netsh int ipv4/ipv6 set gl loopbacklargemtu=disable` remain unreliable across 24H2/25H2 cumulative updates.
- **Spec Impact:** `00-MASTER-SPEC.md` already enforces `CUBIC` in Tier 1. Explicitly add `bbr2` to Tier 3 (Rejected) with a note explaining loopback IPC breakage, and ensure Tier 1 `CUBIC` enforcement also repairs machines where a prior optimizer forced `bbr2`.

### 1.2 Windows 11 24H2/25H2 AI Features — **Official Safe Policy Map**
`00-MASTER-SPEC.md` currently covers Recall (`DisableAIDataAnalysis`, `AllowRecallEnablement`) and Click to Do (`DisableClickToDo`), plus optional Copilot AppX removal. In 2025–2026, Microsoft expanded AI into **Settings**, **Notepad**, **Paint**, **Edge 132+ local foundational models**, and **Xbox Game Bar (Gaming Copilot)**:

| Feature | 2025–2026 Official Safe Policy / Mechanism | Currently in `00-MASTER-SPEC.md`? | Verdict |
| :--- | :--- | :--- | :--- |
| **Windows Recall** | `HKLM\SOFTWARE\Policies\Microsoft\Windows\WindowsAI`: `DisableAIDataAnalysis = 1`, `AllowRecallEnablement = 0` | Yes | **Keep in Tier 1** (verified against Microsoft Learn `WindowsCopilot.admx` / Policy CSP). |
| **Click to Do** | `HKLM\SOFTWARE\Policies\Microsoft\Windows\WindowsAI`: `DisableClickToDo = 1` | Yes | **Keep in Tier 1** (verified official Policy CSP). |
| **Settings AI Agent** | `HKLM\SOFTWARE\Policies\Microsoft\Windows\WindowsAI`: `DisableSettingsAgent = 1` | **No** | **ADD to Tier 1** (official 24H2/25H2 ADMX/CSP; falls back to classic indexed Settings search without loading local Settings MU LLM). |
| **Windows Copilot Policy** | `HKLM` + `HKCU\SOFTWARE\Policies\Microsoft\Windows\WindowsCopilot`: `TurnOffWindowsCopilot = 1` | **No** (only AppX opt-in) | **ADD to Tier 1** (safe official policy; prevents Copilot hooks even if user keeps or skips AppX removal). |
| **Notepad AI (Rewrite/Summarize)** | `HKLM\SOFTWARE\Policies\WindowsNotepad`: `DisableAIFeatures = 1` *(Note: exact Microsoft ADMX path has NO `\Microsoft\` segment)* | **No** | **ADD to Tier 1** (official Microsoft Learn ADMX; keeps Notepad fast and lightweight with zero breakage). |
| **Paint Generative AI** | `HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Paint`: `DisableCocreator = 1`, `DisableGenerativeFill = 1`, `DisableImageCreator = 1` | **No** | **ADD to Tier 1** (official ADMX; do **not** set `DisableRemoveBackground = 1` by default as many users want local background removal). |
| **Edge Local GenAI Model (Edge 132+)** | `HKLM\SOFTWARE\Policies\Microsoft\Edge`: `GenAILocalFoundationalModelSettings = 1` | **No** | **ADD to Tier 1** (official Edge 132+ policy; stops Edge from silently downloading multi-GB on-device GenAI models and deletes cached models). |
| **Edge Copilot Toggle** | `HKLM\SOFTWARE\Policies\Microsoft\Edge\Recommended` (or `Edge`): `HubsSidebarEnabled = 0` (already in spec) + `EdgeCopilotEnabled = 0` | Partial | **ADD `EdgeCopilotEnabled = 0` to Tier 1**. |
| **Xbox Full Screen Experience (25H2)** | Handheld console-mode UI; off by default on desktops (`Settings > Gaming > Full screen experience`). | N/A | **No Tier 1 write needed.** Never spoof `OEM\DeviceForm` (Tier 3). |
| **Gaming Copilot (Game Bar)** | Runs inside Xbox Game Bar; no dedicated standalone ADMX policy beyond `TurnOffWindowsCopilot = 1` and Game DVR capture disable. | Covered | **Keep Xbox Game Bar installed** (hard safety boundary — required for AMD Dual-CCD X3D `amd3dvcacheSvc` parking and Xbox invites). `TurnOffWindowsCopilot = 1` + Game DVR guard already minimizes overlay overhead safely. |

### 1.3 Display Pipeline, MPO, FSO, DirectFlip, AutoSR, VRR, and AMD Zen 4/5 Branch Prediction
- **AMD Zen 4/5 Branch Prediction:** Native in Windows 11 24H2/25H2 (and backported to 23H2 via KB5041587). Yields double-digit gaming gains on Zen 5 and measurable uplifts on Zen 4/3 **out of the box with zero registry tweaks required**. No optimizer action needed; pre-flight advisory can optionally note if a Zen 4/5 CPU is running Win10 or unpatched 23H2.
- **MPO / FSO / DirectFlip / VRR:** 2025–2026 Blur Busters and `r/OptimizedGaming` consensus **strongly reaffirms** keeping FSO, DirectFlip, Windowed Optimizations (`SwapEffectUpgradeEnable=1`), and VRR (`VRROptimizeEnable=1`) **ON** in Tier 1. Globally disabling MPO remains **opt-in troubleshooting only** (Tier 2: `OverlayMinFPS = 0` + `OverlayTestMode = 5`) because modern 24H2/25H2 DWM relies on MPO for low-latency composition and mixed-refresh-rate VRR stability.
- **AutoSR (Automatic Super Resolution):** NPU-gated OS upscaler on Copilot+ PCs. Does not activate on non-NPU desktops and is user-controlled per-game; **no Tier 1 intervention needed** (leave untouched to avoid breaking handheld/Copilot+ users who rely on it).
- **VBS / HVCI:** Remains the single largest raw FPS delta (5–10% in CPU-bound games), **but** 2025–2026 consensus agrees with `00-MASTER-SPEC.md`'s Hard Safety Boundary: **never disable automatically** because it compromises Core Isolation and breaks anti-cheat/enterprise security expectations. Document it as an informational note only if users ask, never automated.

### 1.4 Newly Exposed Windows 11 24H2/25H2 AppX Packages, Services, and Tasks

| Package / Service | Purpose | Safe in Tier 1 Default? | Recommended Tier & Rationale |
| :--- | :--- | :--- | :--- |
| `Microsoft.Copilot` | Standalone web-backed Copilot app (24H2/25H2). | **No** (some users intentionally use Copilot). | **Keep in Tier 2 Opt-In** (already listed); pair with Tier 1 `TurnOffWindowsCopilot = 1` policy. |
| `MSTeams` / `MicrosoftTeams` | Consumer/New Teams inbox stub. | **No** (heavily used by work/school/personal users). | **ADD to Tier 2 Opt-In** (remove both `AppxPackage` and `AppxProvisionedPackage` only if user opts in). |
| `Microsoft.OutlookForWindows` | WebView2 "New Outlook" inbox app. | **No** (replaces Mail & Calendar; some users rely on it). | **ADD to Tier 2 Opt-In** (safe to remove if user uses Classic Outlook, Thunderbird, or webmail). |
| `MicrosoftWindows.CrossDevice` | Phone Link / Cross-Device Experience Host (`CrossDeviceResume`). | **No** (breaks Phone Link, mobile clipboard/camera continuity). | **ADD to Tier 2 Opt-In** (safe to remove only if user explicitly opts out of Phone Link). |
| `Microsoft.StartExperiencesApp` | Store-backed Start menu / Widgets web-content wrapper (24H2/25H2). | **No — Moderate Risk.** | **Tier 3 (Do NOT remove in automated scripts).** Force-removing can cause Start menu / search flyout quirks on 24H2/25H2; instead disable Widgets/Feeds via official policy (`AllowNewsAndInterests = 0`, `EnableFeeds = 0`, `Start_IrisRecommendations = 0`), which is already in Tier 1. |
| `WSAIFabricSvc` (Windows AI Components Host) | Spawns `WorkloadsSessionHost.exe` for local NPU/AI semantics; known to reserve idle RAM on 24H2/25H2. | **No** (breaks local AI features for users who want them). | **ADD to Tier 2 Opt-In** (set StartupType = `Disabled` only if user opts into "Disable Local AI Fabric Service" and service exists). |
| **File Explorer Window Preloading** (Win11 25H2) | Keeps Explorer preloaded in background (~67 MB vs ~35 MB RAM). | **No** (marginal RAM trade-off vs faster Explorer launch; user preference). | **ADD to Tier 2 Opt-In** (optional low-RAM toggle; not worth disabling by default on `>=16 GB` systems). |

---

## 2. New Consensus Tweaks to Add to `00-MASTER-SPEC.md`

### Tier 1 Additions (Safe Default — Official Microsoft Policies, Zero Breakage)

| # | Tweak | Exact Path / Value | OS / Hardware Guard | Revert Path |
| :--- | :--- | :--- | :--- | :--- |
| **T1-1** | **Disable Settings AI Agent** | `HKLM\SOFTWARE\Policies\Microsoft\Windows\WindowsAI`<br>`DisableSettingsAgent` (`REG_DWORD`) = `1` | Win11 `>= 26100` (24H2/25H2); skip Domain/MDM-managed | Delete value (or restore `Before` from WAL snapshot) |
| **T1-2** | **Disable Windows Copilot Policy** | `HKLM\SOFTWARE\Policies\Microsoft\Windows\WindowsCopilot`<br>`HKCU\Software\Policies\Microsoft\Windows\WindowsCopilot`<br>`TurnOffWindowsCopilot` (`REG_DWORD`) = `1` | Win10 22H2 / Win11 all builds; skip Domain/MDM | Delete value / restore `Before` |
| **T1-3** | **Disable Notepad AI Features** | `HKLM\SOFTWARE\Policies\WindowsNotepad`<br>`DisableAIFeatures` (`REG_DWORD`) = `1` | Win11 `>= 22621` (23H2/24H2/25H2); skip Domain/MDM | Delete value / restore `Before` |
| **T1-4** | **Disable Paint Generative AI** | `HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Paint`<br>`DisableCocreator` = `1`, `DisableGenerativeFill` = `1`, `DisableImageCreator` = `1` (`REG_DWORD`) | Win11 `>= 22621`; skip Domain/MDM *(omit `DisableRemoveBackground`)* | Delete values / restore `Before` |
| **T1-5** | **Block Edge Local GenAI Model Download** | `HKLM\SOFTWARE\Policies\Microsoft\Edge`<br>`GenAILocalFoundationalModelSettings` (`REG_DWORD`) = `1` | Win10/Win11 (Edge `>= 132`); skip Domain/MDM | Delete value / restore `Before` |
| **T1-6** | **Disable Edge Copilot Policy** | `HKLM\SOFTWARE\Policies\Microsoft\Edge\Recommended`<br>`EdgeCopilotEnabled` (`REG_DWORD`) = `0` | Win10/Win11; skip Domain/MDM | Delete value / restore `Before` |

### Tier 2 Additions (Explicit Opt-In Only — `--opt-in` / `--gui`)

| # | Tweak | Exact Command / Path | Guard & Warning | Revert Path |
| :--- | :--- | :--- | :--- | :--- |
| **T2-1** | **Disable Local AI Fabric Service (`WSAIFabricSvc`)** | `Set-Service -Name WSAIFabricSvc -StartupType Disabled` + `Stop-Service -ErrorAction SilentlyContinue` | Guard: Service exists (`Win11 24H2/25H2`). Warn: Disables local Windows AI workloads (`WorkloadsSessionHost.exe`). | Restore original `Start` DWORD from WAL snapshot (`Manual`/`Automatic`). |
| **T2-2** | **Optional Inbox AppX Removals (24H2/25H2)** | Remove `MSTeams`/`MicrosoftTeams`, `Microsoft.OutlookForWindows`, `MicrosoftWindows.CrossDevice` (both `AppxPackage` and `AppxProvisionedPackage`) | Explicit user checkbox per app. Warn: `CrossDevice` breaks Phone Link; `OutlookForWindows` removes New Outlook; `MSTeams` removes Teams. | Reinstallable anytime via Microsoft Store / `winget`. |
| **T2-3** | **Disable File Explorer Preloading (25H2 Low-RAM)** | Explorer Folder Options / `Shell` preloading toggle (when present on Win11 25H2 builds) | Guard: Win11 25H2 (`>= 26200`) + user opt-in (primarily useful on `<= 8 GB` RAM systems). | Re-enable in File Explorer Options → View → "Enable window preloading for faster launch times". |

---

## 3. Rejected 2025–2026 Frontier Hype (Add/Confirm in Tier 3)

1. **Forcing `bbr2` TCP Congestion Provider (`netsh int tcp set supplemental ... congestionprovider=bbr2`):**
   - **Why Tier 3:** Causes severe localhost/loopback (`127.0.0.1`) stalls on Windows 11 24H2/25H2, breaking Steam (`steamwebhelper`), Battle.net (`BLZBNTAGT00000841`), Sunshine WebUI, VS Code Remote tunnels, and local proxies. Keep `CUBIC`.
2. **Windows 11 25H2 Native NVMe Driver Hack (`nvmedisk.sys` via `FeatureManagement\Overrides` or StorPort `EnableNVMeInterface`):**
   - **Why Tier 3:** Already rejected in `00-MASTER-SPEC.md` and confirmed even more strongly in 2026: causes boot loops/BSODs on incompatible NVMe firmware, breaks **Safe Mode** (missing `{75416e63-5912-4dfa-ae8f-3efaccaffb14}` SafeBoot class), breaks **VeraCrypt** system encryption, and Microsoft has actively blocked older `FeatureManagement` overrides in 2026 updates.
3. **Destructive CBS / System-File AI Stripping (e.g., `RemoveWindowsAI` CBS package/file deletion routines):**
   - **Why Tier 3:** Violates our 100% reversibility and zero-breakage guarantee; triggers Windows Defender false positives, breaks `sfc /scannow` / Windows Update servicing integrity, and is unnecessary when official Microsoft ADMX/CSP policies (`WindowsAI`, `WindowsCopilot`, `WindowsNotepad`, `Paint`, `Edge`) cleanly disable AI with 100% reversibility.
4. **Removing `Microsoft.StartExperiencesApp`:**
   - **Why Tier 3:** Tightly coupled to 24H2/25H2 Start/Search UI; force-removal can cause Start menu or search flyout glitches. Official policies (`AllowNewsAndInterests = 0`, `EnableFeeds = 0`, `Start_IrisRecommendations = 0`) achieve the exact same result safely.
5. **Forcing Xbox Full Screen Experience on Desktops (`HKLM\...\CurrentVersion\OEM\DeviceForm` spoofing / ViveTool):**
   - **Why Tier 3:** Unsupported handheld-only shell mode; spoofing `DeviceForm` alters OS form-factor heuristics and can break desktop windowing and updates.

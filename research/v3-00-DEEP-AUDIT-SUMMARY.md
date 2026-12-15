# trim v3.0 Deep-Forum & Cutting-Edge Gap Summary

Synthesizes six deep-forum research reports auditing `trim` v2.0 against Blur Busters, Overclock.net, Calypto, Melody, Special K, r/MouseReview, r/OptimizedGaming, Win11Debloat, Privacy.sexy, O&O ShutUp10++, and Windows 11 25H2/26H1 internals:
- [v3-01-blur-busters-ocn-framepacing.md](v3-01-blur-busters-ocn-framepacing.md)
- [v3-02-ocn-calypto-kernel-dpc-latency.md](v3-02-ocn-calypto-kernel-dpc-latency.md)
- [v3-03-usb-audio-hid-peripherals-deep.md](v3-03-usb-audio-hid-peripherals-deep.md)
- [v3-04-network-esports-bufferbloat-deep.md](v3-04-network-esports-bufferbloat-deep.md)
- [v3-05-deep-debloat-privacy-win11-25h2.md](v3-05-deep-debloat-privacy-win11-25h2.md)
- [v3-06-stability-efficiency-thermals-reliability.md](v3-06-stability-efficiency-thermals-reliability.md)

---

## 1. Real v2.0 Bugs & Coverage Gaps Caught

1. **`V3-CPU-01` (Intel Hybrid Desktop P-Core Gap):** `V2-CPU-01` set `PERFEPP` (`...6863`, Class 0 E-cores) without `PERFEPP1` (`...6864`, Class 1 P-cores) on Intel Hybrid desktops (12th–14th Gen, Arrow Lake-S).
2. **`V3-CPU-02` (3-Tier Hybrid Topology Gap):** On 3-tier Hybrid CPUs (Meteor Lake, Lunar Lake, Arrow Lake-H with 3 `EfficiencyClasses`), `V2-CPU-04` must target Class `N-1` (P-cores), not hardcoded Class 1.
3. **`EDG-01` Desktop No-Op:** `EdgeCopilotEnabled = 0` is Android/iOS mobile-only. Replace with 10 real Windows desktop Edge AI policies (`EDG-03`).
4. **`OPT-22` Win11 25H2+ MPO Fix:** On `Build >= 26200`, DWM ignores `OverlayTestMode = 5`; branch to `GraphicsDrivers\DisableOverlays = 1`.
5. **`NET-04` 2.5GbE Keyword Gap:** Missing Intel I225/I226 & Realtek RTL8125 keywords (`EEELinkAdvertisement`, `EnableGreenEthernet`, `AutoDisableGigabit`, `GigaLite`, `DMACoalescing = 0`).

---

## 2. Certified Missing Tier 1 Automatic Tweaks (12 Additions)

- **Network (`NET-04` & `NET-01` expansions):** Add `EEELinkAdvertisement`, `EnableGreenEthernet`, `AutoDisableGigabit`, `GigaLite`, `DMACoalescing = 0` to `NET-04`; add repair-only `ScalingHeuristics = Disabled` & `NonSackRttResiliency = Disabled` to `NET-01`.
- **Storage & Stability (`STR-07`, `STR-08`):** Repair disabled `\Microsoft\Windows\Defrag\ScheduledDefrag` + `defragsvc = Manual` on SSD/NVMe; set `DeliveryOptimization\DOMaxCacheAge = 86400` (1 day vs 3 days).
- **Win11 25H2/26H1 AI & Privacy (`AI-07..09`, `PRV-10..13`, `EDG-03`):**
  - `AI-07`: `WindowsAI\ConfigureAgentConnectors = 2` (blocks 25H2 MCP AI Agent Connectors) & `AllowRecallExport = 0` (`Build >= 26100`).
  - `AI-08`: `AppPrivacy\LetAppsAccessForegroundText = 2` (25H2+ foreground text scraping shield).
  - `AI-09`: `Paint\DisableGenerativeErase = 1` (keeps `RemoveBackground`).
  - `PRV-10`: `Dsh\DisableWidgetsOnLockScreen = 1`, `DisableWidgetsBoard = 1`, `CDP\EnablePromotionalAppsForShare = 0`.
  - `PRV-11`: `OOBE\DisablePrivacyExperience = 1`, `CloudContent\DisableCloudOptimizedContent = 1`, `DisableThirdPartySuggestions = 1`, `DisableWindowsSpotlightOnActionCenter = 1`.
  - `PRV-12`: `OnlineSpeechPrivacy\HasAccepted = 0`, `ConsentStore\appDiagnostics\Value = "Deny"`.
  - `PRV-13`: `VisualStudio\Feedback\DisableTelemetry = 1` (if VS installed).
  - `EDG-03`: 10 real desktop Edge AI/nag policies (`Microsoft365CopilotChatIconEnabled`, `CopilotPageContext`, `EdgeEntraCopilotPageContext`, `ComposeInlineEnabled`, `NewTabPageBingChatEnabled`, `M365LinksAutoOpenCopilotEnabled`, `AIGenThemesEnabled`, `ShowPDFDefaultRecommendationsEnabled`, `AddressBarTrendingSuggestEnabled`, `ShowMicrosoftRewards` = `0`).

---

## 3. Certified Missing Tier 2A Hardware-Gated Auto Tweaks (7 Additions)

- `V3-CPU-01`: `PERFEPP1 = 0` (`36687f9e-...-6864`) on non-S0ix Intel Hybrid desktops (AC).
- `V3-CPU-02`: 3-tier Hybrid (`Class N-1`) targeting for `V2-CPU-04` (AC).
- `V3-CPU-03`: AC-only `LATENCYHINTEPP = 0` (`4b70f900-...`, Class `N-1`) — drops EPP instantaneously on latency-hint threads without raising idle clocks or unparking X3D CCD1.
- `HW-04` extension: Generic/Internal Motherboard USB Hubs (`USBHUB3`/`USBHUB`, excl. USB4/TBT) `MSPower_DeviceEnable = $false` (Desktop non-S0ix, fixes 4K/8K mouse & HE keyboard hub wake drops).
- `HW-05` extension: WDF USB Audio (`usbaudio`/`usbaudio2`) `Device Parameters\WDF\IdleInWorkingState = 0` & `AllowIdleIrpInD3 = 0` (Desktop non-S0ix, fixes UAC2 DAC & Realtek ALC4080 wake pops).
- `HW-12` & Ethernet extension (Desktop non-S0ix): Ethernet `*SelectiveSuspend`/`SelectiveSuspend = 0` & `ReduceSpeedOnPowerDown = 0`; Intel Wi-Fi `ThroughputBoosterEnabled = 0`.
- `HW-PRV-01`: `FindMyDevice\AllowFindMyDevice = 0` (stationary desktops only; hard-blocked on laptops).

---

## 4. High-Value New Tier 2B Opt-Ins & Read-Only Advisories

- **Opt-In:** `--laptop-dc` S0ix DC `NetworkingConnectivityInStandby = 0` (stops hot-bag drain); `OPT-29` repair legacy global FSO disablement (`GameDVR_FSEBehaviorMode=0`); `OPT-22` 25H2+ `DisableOverlays = 1`; `OPT-30` temp-only Storage Sense; `OPT-11b` `SmartActiveHoursState = 2`; `OPT-18` 64-bit `GameInputRedistService` collision cleanup.
- **Read-Only Advisories (0 AMSI risk, `<500ms`):**
  - Single-pass XPath 14-day System Event Log triage (`WHEA-Logger` 17/18/19, `nvlddmkm` 153 / `Display` 4101 TDRs, `Kernel-Power` 41, `disk`/`stornvme`/`Ntfs` errors, Intel/Realtek Event ID 27 NIC drops).
  - Laptop battery health/wear/cycles (`root\WMI` `BatteryStaticData`) & `C:` `DirtyBitSet` / pending reboot check.
  - Blur Busters display advisories (Dynamic Refresh Rate active, uncalibrated HDR/ACM, legacy global FSO off, multi-monitor mixed-Hz).
  - 64-bit `GameInputRedistService` collision, AMD Zen 5 X3D `AmdAppCompatSvc`, Intel Arrow Lake PPM/microcode, and IPv6 Happy Eyeballs DNS blackhole check.

---

## 5. Deep-Forum Myths Confirmed Excluded (Tier 3)

- `EnablePreemption=0`, `RmGpsPsEnablePerCpuCoreDpc`, `DisableWriteCombining=1`, `TdrDelay`/`TdrLevel=0`.
- `IDLEDEMOTE`/`IDLEPROMOTE`, `CPINCREASETIME`/`CPDECREASETIME`, `HETEROPOLICY`/`SCHEDPOLICY`, `INTSTEERMODE=3`, MMCSS `NoLazyMode`/`LazyModeTimeout`, `csrss.exe` IFEO priority, `DistributeTimers`, `ThreadDpcEnable=0`.
- xHCI `IMOD` MMIO hacks (`RWEverything`/BYOVD), `HDAudBus` forced MSI mode, PortCls `IdlePowerState=0`, `MMCSS\Tasks\Pro Audio` hacks.
- `InitialRto < 1000`, `MinRto < 300`, `LogLinkStateEvent=0`, `TxIntDelay`/`RxIntDelay=0`, forced `*SpeedDuplex`, `AllowExperimentation=0`, `PlatformAoAcOverride=0`, low `DOAbsoluteMaxCacheSize`, auto-`CompactOS`.

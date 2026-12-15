# trim v3.0 Tweak-by-Tweak Code, Safety & Value Audit Verdict

Audited **every single tweak** in `src/04-Tweaks-Tier1.ps1`, `src/05-Tweaks-Tier2.ps1`, and `research/v3-00-DEEP-AUDIT-SUMMARY.md` across four dedicated auditors against three strict bars: (1) zero bugs/edge cases, (2) 100% safety, (3) strictly positive value (`> 0`).

Detailed tweak-by-tweak tables:
- [v3-audit-01-cpu-gpu-audio-input.md](v3-audit-01-cpu-gpu-audio-input.md) — 51 tweaks (38 KEEP, 12 FIX CODE, 0 DEMOTE, 1 PRUNE)
- [v3-audit-02-memory-storage-network.md](v3-audit-02-memory-storage-network.md) — 32 tweaks (17 KEEP, 13 FIX CODE, 1 DEMOTE, 1 PRUNE)
- [v3-audit-03-shell-appx-privacy-ai.md](v3-audit-03-shell-appx-privacy-ai.md) — 46 tweaks (22 KEEP, 16 FIX CODE, 2 DEMOTE, 6 PRUNE)
- [v3-audit-04-edge-tasks-services-etw.md](v3-audit-04-edge-tasks-services-etw.md) — 10 tweak groups (1 KEEP, 8 FIX CODE, 0 DEMOTE, 1 PRUNE)

---

## 1. Pruned Completely (Zero Value, Dead, Redundant, or Unsafe)

| ID | Reason Pruned |
| :--- | :--- |
| `APP-05` (`Microsoft.GetHelp`) | **UNSAFE:** Hosts Windows 11 built-in Troubleshooters; removing it breaks Settings > Troubleshoot. |
| `APP-03`, `APP-04` (`BingFinance`, `BingSports`) | Discontinued Win10 stubs; dead on Win11. |
| `SHL-03` (`WaitToKillAppTimeout` / `HungAppTimeout`) | Placebo on SSDs; risks cutting off slow-saving apps. |
| `DSP-01` (`JPEGImportQuality=100`) | Pure cosmetic wallpaper quality; zero optimization value. |
| `RAM-04` (`TaskbarDa` / `IsMSACloudSearchEnabled`) | Redundant (`TaskbarDa` duplicates `PRV-04B`; move `IsMSACloudSearchEnabled=0` into `PRV-03`). |
| `OPT-09` (`NoAutoRebootWithLoggedOnUsers`) | No-op on Win11 without `AUOptions=4`; triggers WU "managed by your org" banner. |
| `SVC-05` (`WwanSvc`) | Already `Manual` + `Stopped` by default (0 MB RAM / 0% CPU saved); breaks future USB LTE/5G dongles. |
| `STR-08` (v3 `DOMaxCacheAge=86400`) | ~0 value once `STR-04` is set; risks expiring paused multi-day Xbox/Store downloads. |
| Sub-items pruned | `EDG-01`: `EdgeCopilotEnabled` (mobile-only). `EDG-02`: `AllowPrelaunch`, `AllowTabPreloading` (Legacy EdgeHTML). `EDG-03`: 6 Entra-only Edge keys. `TSK-01`: `CreateObjectTask` (unsafe for MSA/OOBE), `ProgramDataUpdater`, `BthSQM`. `TSK-02`: `'Siuf'`, `'DmClientScenarioDownload'`. `ETW-01`: `CloudExperienceHostOobe`. `SVC-01`: `RemoteRegistry`, `Fax`, `WalletService`. `SVC-02`: `WMPNetworkSvc`. `PRV-03`: `DisableWebSearch=1` (dead on Win11). `OPT-14`: `EnableAeroPeek` (removed on Win11). |

---

## 2. Demoted to Tier 2B Opt-In

- `HW-09` (Wake Timers): Breaks user-scheduled backup/alarm wake timers; `MNT-02` already safely disables Automatic Maintenance wakeups in Tier 1.
- `AI-08` (v3 `LetAppsAccessForegroundText=2`): Locks Settings gray and breaks OCR/accessibility tools.
- `PRV-12` (v3 `OnlineSpeechPrivacy=0`): Breaks `Win+H` Voice Typing (keep only `ConsentStore\appDiagnostics\Value = "Deny"` in Tier 1).

---

## 3. Critical Code Bugs Caught & Required Fixes for v3.0.0

1. **`STR-02` (Inverted NTFS bitmask):** Fix `($low -band 1) -eq 1` (`1`/`3` = disabled; `2` = System Managed ENABLED!).
2. **`NET-04` & `HW-12` (PS 5.1 `@($null).Count -eq 1` & array `RegistryValue`):** Filter `$null` before checking `ValidRegistryValues`, normalize `RegistryValue` arrays, add v3 2.5GbE keywords (`EEELinkAdvertisement`, `EnableGreenEthernet`, `AutoDisableGigabit`, `GigaLite`, `DMACoalescing`) and Intel `ThroughputBoosterEnabled = 0`, add real `Verify`.
3. **`HW-14` (Mid-run power plan switch bug):** Convert to active-plan `CPMINCORES = 100` so other `powercfg` tweaks are never orphaned on stale `ActivePlanGuid`, with real `Verify` & `Revert`.
4. **`HW-07` (Bluetooth `MSPower_DeviceEnable` no-op):** Match via `Get-PnpDevice -Class Bluetooth` `InstanceId` prefix instead of `BTHUSB|BLUETOOTH` + real `Verify`.
5. **`HW-05` (`REG_BINARY` crash):** Guard `$s.Type` before `[int]$s.Value`; add v3 WDF USB Audio (`IdleInWorkingState=0`, `AllowIdleIrpInD3=0`) + real `Verify`.
6. **`OPT-DC` (Incomplete snapshot/revert):** Snapshot, verify, and revert ALL mutated AC/DC keys (including DC Wi-Fi, DC ASPM, Hybrid `PERFEPP1`, and v3 S0ix DC `NetworkingConnectivityInStandby=0`).
7. **`TSK-01` & `TSK-02` (Missing paths & bare names):** Match exact `(TaskPath, TaskName)` pairs (adding `\Microsoft\Windows\Sustainability\` and `\Microsoft\Windows\PerformanceTrace\`) + real `Verify`.
8. **`ETW-01` (`SecurityException`):** Catch `[System.Security.SecurityException]` + `[System.UnauthorizedAccessException]`, add `-ErrorAction Stop`, and real `Verify`.
9. **`New-WinOptAppxTweak` (OTS UAC bug):** Pass `-User $Env.InteractiveSid` in `Apply`/`Verify` and verify provisioned removal.
10. **`MNT-01` (WER subdirectories):** Clean `>24h` subdirectories in WER `ReportQueue`/`ReportArchive` while keeping `TEMP` file-only.
11. **`STR-06` (Network drive hang):** Replace `Get-PSDrive` with `[System.IO.DriveInfo]::GetDrives()` (`Fixed` + `IsReady`), add Steam registry path & parse `RiotClientInstalls.json`, real `Verify`.
12. **`STR-05` & `HW-13` (Duplicate disk / iGPU classification):** Deduplicate by `InstanceId` (fixes dual identical NVMe drives); resolve active PnP `Driver` key for `HW-13`; exclude AMD 780M/890M/Vega iGPUs & Intel Arc iGPUs in `02-Probe.ps1`.
13. **`NET-01` & `NET-02` (Partial revert / locale regex):** Revert `CongestionProvider`, add repair-only `ScalingHeuristics`/`NonSackRttResiliency`; disable IPv4 and IPv6 RSC independently catching Error 50 by HResult/code (not English `'not supported'`).
14. **`V2-CPU-01..04` + `V3-CPU-01..03`:** Export `EfficiencyClassCount` in `02-Probe.ps1`; add `PERFEPP1 = 0` on Intel Hybrid desktops, Class `N-1` targeting for 3-tier Hybrid, and AC-only `LATENCYHINTEPP = 0`.
15. **`OPT-02`, `OPT-15`, `OPT-22`:** Restore exact prior mouse tuple & gate `SPI_SETMOUSE`; merge `SettingsPageVisibility` (`Build >= 22621`); branch `OPT-22` on `Build >= 26200` -> `GraphicsDrivers\DisableOverlays = 1`.
16. **Real `Verify` blocks:** Replace remaining dummy `Verify = { return $true }` across `GPU-07`, `HW-04..07`, `HW-11..13`, `GPU-10`, `NET-02`, `NET-04`, `NET-05`, `SVC-01..03`, `STR-05`, `STR-06`, `RAM-01`, `ETW-01`.

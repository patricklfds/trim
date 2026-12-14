# Final Safety Task Force B: Extreme Edge Cases, Localization, Multi-User UAC, Rollback Integrity & Zero-Breakage Certification

> **Scope:** Adversarial pre-implementation certification of the entire `WinOptimize.cmd` / `WinOptimize.ps1` runtime lifecycle across non-English Windows locales, Over-The-Shoulder (OTS) UAC elevation, mid-run crashes, repeat runs, Windows Feature Updates, and exotic hardware/OS configurations.  
> **Audited Inputs:** `00-MASTER-SPEC.md`, `05-safety-reversibility-boundary.md`, `12-audit-verification-and-trust.md`  
> **Runtime Target:** Stock Windows PowerShell 5.1 (Win10 19044+ & Win11 22H2–25H2+, zero external dependencies)  
> **Date:** 2026-12-14

---

## Executive Certification Verdict

**Status:** `ISSUES` (all resolvable in Phase 2 via the exact engineering specifications below; **zero architectural blockers**).

This audit uncovered **6 high-severity real-world breakage traps** in the current research specifications that would silently fail or break machines outside an English, single-admin, bare-metal x64 desktop:
1. **Standard-User OTS UAC `HKCU` Trap:** Elevating as a different Admin account redirects `HKCU:\`, `Get-AppxPackage`, OneDrive KFM checks, and Accessibility `*_ON` guards to the Admin's hive instead of the interactive user's hive.
2. **Non-English Windows Parsing Bugs:** `powercfg /a` (`'Standby (S0 Low Power Idle)'`), `powercfg /q` (`'Current AC Power Setting Index'`), `netsh int tcp show global`, `fsutil behavior query`, `MIMOPowerSaveMode = No SMPS` (`DisplayValue`), and `BUILTIN\Administrators` ACL strings **all break** on pt-BR, es-ES, de-DE, fr-FR, ru-RU, ja-JP, and zh-CN Windows.
3. **VM Detection False Positive Trap:** Relying on `Win32_ComputerSystem.HypervisorPresent` falsely flags every bare-metal Win11 PC running VBS/HVCI or WSL2 as a VM; conversely, failing to detect real VMs allows PCIe/GPU MSI/NIC tweaks to BSOD or drop virtual adapters.
4. **Partial-Crash Restore Point Throttle Leak & First-Touch Baseline Gap:** Hard power loss during `CreateRestorePoint` permanently leaves `SystemRestorePointCreationFrequency = 0`; a strictly immutable `baseline-initial.json` fails to capture newly added `--opt-in` tweaks on Run 2 unless designed as a **first-touch append-only merge**.
5. **32-bit Launcher WOW64 Redirection Trap:** Launching `WinOptimize.cmd` from a 32-bit file manager runs 32-bit `powershell.exe`, silently redirecting `HKLM:\SOFTWARE` to `WOW6432Node` and breaking `fsutil`, `Win32_EncryptableVolume`, and `Get-AppxPackage`.
6. **Stale Contradictions in `12-audit-verification-and-trust.md`:** The Section 4.3 Mock-Hardware Matrix still asserts `memoryusage 2` (banned in `00-MASTER-SPEC.md` due to Win11 BSODs), NVMe Idle Timeout `0` (changed to `5000 ms`), and laptop AC PCIe ASPM/USB Suspend (restricted to desktop non-S0ix).

---

## 1. Standard-User-Elevating-As-Admin (`HKCU`) Trap & Multi-User Hive Safety

### 1.1 The Failure Mode
When a standard (non-admin) interactive user (`DESKTOP\Alice`, SID `S-1-5-21-...-1001`) double-clicks `WinOptimize.cmd` and enters a separate Administrator's credentials at the UAC prompt (`DESKTOP\Admin`, SID `S-1-5-21-...-1002` or built-in `...-500`):
- `HKCU:\` resolves to `HKEY_USERS\<AdminSID>`, **not** Alice's hive.
- All user-scoped tweaks (Game Mode, Game DVR, `DirectXUserGlobalSettings`, Audio Ducking, Explorer `FolderType`, `MenuShowDelay`, Accessibility hotkeys, Search/Start/CDM privacy keys) silently write to the Admin profile and do nothing for Alice.
- **Safety hazard:** Accessibility `*_ON` (`0x1`) checks and OneDrive KFM (`User Shell Folders`) checks inspect the Admin's hive instead of Alice's. If Alice relies on StickyKeys or OneDrive KFM, reading `HKCU:` produces a false negative.
- `Get-AppxPackage` (without `-User` or `-AllUsers`) inspects only the Admin's AppX registrations.

### 1.2 Exact Safe Detection & Hive Redirection Design (PS 5.1)
Do **not** rely solely on `Win32_ComputerSystem.UserName` + `NTAccount.Translate(SecurityIdentifier)`: `Win32_ComputerSystem.UserName` returns `$null` in pure RDP sessions and `NTAccount.Translate` can fail on Microsoft Accounts (`MicrosoftAccount\...`) or Entra ID (`AzureAD\...`) identities.

Use this **3-tier deterministic Interactive SID resolver**:

```powershell
function Resolve-TargetUserContext {
    $currentIdentity = [System.Security.Principal.WindowsIdentity]::GetCurrent()
    $currentSid      = $currentIdentity.User.Value
    $currentName     = $currentIdentity.Name
    $sessionId       = [System.Diagnostics.Process]::GetCurrentProcess().SessionId

    $interactiveSid  = $null
    $interactiveName = $null
    $source          = 'CurrentToken'

    # Tier 1 (Primary): explorer.exe in the SAME logon session (works for Local, Domain, MSA, Entra, AND RDP)
    $explorer = Get-CimInstance Win32_Process -Filter "Name='explorer.exe' AND SessionId=$sessionId" -ErrorAction SilentlyContinue |
        Select-Object -First 1
    if ($explorer) {
        $sidRes = Invoke-CimMethod -InputObject $explorer -MethodName GetOwnerSid -ErrorAction SilentlyContinue
        if ($sidRes -and $sidRes.ReturnValue -eq 0 -and $sidRes.Sid) {
            $interactiveSid = $sidRes.Sid
            $ownRes = Invoke-CimMethod -InputObject $explorer -MethodName GetOwner -ErrorAction SilentlyContinue
            if ($ownRes -and $ownRes.ReturnValue -eq 0) {
                $interactiveName = "$($ownRes.Domain)\$($ownRes.User)".Trim('\')
            }
            $source = 'SessionExplorer'
        }
    }

    # Tier 2 (Fallback): Console user via Win32_ComputerSystem.UserName
    if (-not $interactiveSid) {
        $csUser = (Get-CimInstance Win32_ComputerSystem -ErrorAction SilentlyContinue).UserName
        if ($csUser) {
            try {
                $interactiveSid  = ([System.Security.Principal.NTAccount]$csUser).Translate([System.Security.Principal.SecurityIdentifier]).Value
                $interactiveName = $csUser
                $source          = 'ConsoleComputerSystem'
            } catch {}
        }
    }

    # Tier 3: Evaluate hive availability
    $isSystemToken = ($currentSid -eq 'S-1-5-18')
    $isRedirected  = $false
    $targetSid     = $currentSid
    $hiveLoaded    = $false
    $regRootPs     = 'HKCU:'
    $regRootNative = 'HKCU'

    if ($interactiveSid -and $interactiveSid -ne $currentSid) {
        if (Test-Path "Registry::HKEY_USERS\$interactiveSid") {
            $isRedirected  = $true
            $targetSid     = $interactiveSid
            $hiveLoaded    = $true
            $regRootPs     = "Registry::HKEY_USERS\$interactiveSid"
            $regRootNative = "HKU\$interactiveSid"
        }
    } elseif (-not $isSystemToken) {
        $hiveLoaded = Test-Path "Registry::HKEY_USERS\$currentSid"
    }

    return [PSCustomObject]@{
        CurrentSid      = $currentSid
        CurrentName     = $currentName
        TargetSid       = $targetSid
        TargetName      = if ($interactiveName) { $interactiveName } else { $currentName }
        IsRedirected    = $isRedirected
        IsSystemToken   = $isSystemToken
        UserHiveLoaded  = $hiveLoaded
        RegRootPs       = $regRootPs      # e.g. 'HKCU:' or 'Registry::HKEY_USERS\S-1-5-21-...'
        RegRootNative   = $regRootNative  # e.g. 'HKCU' or 'HKU\S-1-5-21-...' (for reg export & .NET Registry.Users)
        ResolutionSrc   = $source
    }
}
```

### 1.3 Mandatory Behavioral Rules Under Redirection
1. **Unified User-Hive Helper:** No tweak may hardcode `HKCU:\`. Every user-scoped `Detect`, `Apply`, `Verify`, and `Revert` calls `Resolve-UserRegPath -SubPath 'Software\...' -UserCtx $Sys.UserContext`, which maps to `Registry::HKEY_USERS\$TargetSid\Software\...` (or via `[Microsoft.Win32.Registry]::Users.OpenSubKey($TargetSid)`).
2. **No Interactive Hive (`SYSTEM` / Headless):** If `UserHiveLoaded -eq $false` (e.g., running as `NT AUTHORITY\SYSTEM` with no logged-on user), **skip all `HKCU` tweaks** with reason `No interactive user hive loaded` — never pollute `HKU\.DEFAULT` (`S-1-5-18`).
3. **AppX Scope When Redirected:** Query/remove allowlisted bloat using `Get-AppxPackage -User $Sys.UserContext.TargetSid` and `Remove-AppxPackage -Package $pkg.PackageFullName -User $Sys.UserContext.TargetSid` (plus `Remove-AppxProvisionedPackage -Online` for machine provisioning), never bare `Get-AppxPackage`.
4. **Live Shell APIs When Redirected:** When `IsRedirected -eq $true`, `SystemParametersInfo` (e.g., mouse/VisualFX live broadcast) runs under the Admin desktop token, not the interactive user's; therefore mark redirected `HKCU` shell/input tweaks as `PersistedUntilReboot` (take effect cleanly on next sign-in/reboot) and log a clear banner:
   `[INFO] Over-the-shoulder UAC detected (Admin: <Admin>, User: <Alice>). Targeting HKU\<AliceSID>.`
5. **Revert Fidelity:** Persist `TargetUserSid` in `baseline-initial.json` and `manifest.json`. On `--revert`, target `Registry::HKEY_USERS\<SavedTargetUserSid>`. If that SID's hive is not currently loaded (user not signed in), skip those user entries with `SKIPPED_USER_HIVE_UNLOADED` and print: `Sign in as <TargetName> and re-run WinOptimize.cmd --revert to finish restoring user-profile settings.` Never force-mount/risk corrupting an offline `NTUSER.DAT`.

---

## 2. Non-English Windows Localization Audit & Locale-Independent Replacements

Every command and query across `00-MASTER-SPEC.md`, `05-safety-reversibility-boundary.md`, and `12-audit-verification-and-trust.md` was audited against `pt-BR`, `es-ES`, `de-DE`, `fr-FR`, `ru-RU`, `ja-JP`, and `zh-CN` Windows 10/11.

| Command / API in Spec | Localization Failure Mode | Exact Locale-Independent Replacement |
| :--- | :--- | :--- |
| `powercfg /a` matched against `'Standby \(S0 Low Power Idle\)'` (`05` L94) | **BROKEN.** Output is fully localized (`Em espera (S0...)`, `Standby (S0 Niedriger...)`, `スタンバイ (S0...)`). Laptops on non-English Windows would be misclassified as legacy S3 and receive desktop S3 power/ASPM overrides! | Call `powrprof.dll!CallNtPowerInformation(4, ...)` (`SystemPowerCapabilities`) and inspect boolean `AoAc` (`Always On Always Connected`), **or** check `PlatformAoAcOverride` + `CsEnabled` fallback. Zero text parsing. |
| `powercfg /q` parsing `'Current AC Power Setting Index'` (`12` L38) | **BROKEN.** Labels are localized (`Índice de Configuração de Energia CA Atual`, `Aktueller Index für Netzbetrieb`). Every `PowerCfg` tweak would fail `Verify` and auto-rollback on non-English Windows! | Read/Verify via CIM `root\cimv2\power`: `Win32_PowerPlan` (`IsActive=$true` -> parse GUID from `InstanceID`) + `Win32_PowerSettingDataIndex` (`InstanceID -like "*$schemeGuid*\AC\*$settingGuid*"` -> `UInt32 SettingIndexValue`), or `powrprof.dll!PowerReadACValueIndex` / `PowerReadDCValueIndex`. Mutate with `powercfg /setacvalueindex <SchemeGuid> <SubGuid> <SettingGuid> <DecVal>` (GUIDs are invariant) + `$LASTEXITCODE -eq 0`. |
| `netsh int tcp show global` | **BROKEN.** All field names and headers are localized. | **Read/Verify** strictly via `Get-NetTCPSetting -SettingName Internet` (`AutoTuningLevelLocal`, `EcnCapability`, `Timestamps`, `CongestionProvider`) and `Get-NetOffloadGlobalSetting` (`ReceiveSideScaling`). **Mutate** via `netsh int tcp set global ...` (English parameter keywords are accepted on all Windows locales) + verify `$LASTEXITCODE -eq 0` + read-back via `Get-NetTCPSetting`. |
| `fsutil behavior query` (`DisableDeleteNotify`, `DisableLastAccess`, `Disable8dot3`) | **BROKEN.** Sentences and parenthetical states are localized (`Deaktiviert`, `отключено`). | **Read/Verify** directly from `HKLM:\SYSTEM\CurrentControlSet\Control\FileSystem` DWORDs: `NtfsDisableDeleteNotify` (`0`), `RefsDisableDeleteNotify` (`0`), `NtfsDisableLastAccessUpdate` (`($val -band 3) -eq 1` / `0x80000001`), `NtfsDisable8dot3NameCreation` (`3`). **Mutate** via `fsutil behavior set ...` (English keywords work on all locales) + check `$LASTEXITCODE -eq 0`. |
| `fsutil bypassio state <drive>:\` (advisory) | Output prose is localized (`is currently supported` varies by language). | Check `$LASTEXITCODE -eq 0`, extract driver names matching `[\w\-]+\.sys` and hex status codes (`0x[0-9a-fA-F]+`) rather than English prose. |
| `schtasks /query` / `/change` | Output `Status` (`Ready`/`Disabled`) and CSV headers are localized (`Pronto`, `Bereit`, `準備完了`). | Never use `schtasks`. Use `Get-ScheduledTask` / `Disable-ScheduledTask` / `Enable-ScheduledTask` and compare `[int]$task.State` (`1` = Disabled, `3` = Ready, `4` = Running). |
| `Get-NetAdapterAdvancedProperty` (`MIMOPowerSaveMode = No SMPS` in `00` L120) | **BROKEN.** Both `DisplayName` and `DisplayValue` (`No SMPS`, `Disabled`) are localized by NIC INF drivers! | Always filter and set strictly via `-RegistryKeyword` and `-RegistryValue` (numeric string: `'0'` for `*EEE`/`GreenEthernet`/`uAPSDSupport`, `'1'` for `RoamAggressiveness`, and for `MIMOPowerSaveMode` verify `'3'` exists in `ValidRegistryValues` before writing; never hardcode `'No SMPS'`). |
| `Get-NetAdapter` (`Status -eq 'Up'`) | `Status` is normally invariant English in CIM, but numeric properties are strictly safer. | Prefer `$adapter.MediaConnectionState -eq 1 -and $adapter.InterfaceOperationalStatus -eq 1` (or `Status -eq 'Up'` verified against `InterfaceOperationalStatus -eq 1`). |
| `BUILTIN\Administrators` / `NT AUTHORITY\SYSTEM` in `icacls` or `Set-Acl` | **BROKEN.** Group names are localized (`Administratoren`, `Administradores`, `Администраторы`). Creating the `%ProgramData%\WinOptimize` ACL would fail on non-English OS! | Use well-known SIDs exclusively: `[Security.Principal.SecurityIdentifier]::new('S-1-5-32-544')` (Administrators) and `'S-1-5-18'` (SYSTEM) in `.NET` `FileSystemAccessRule`, or `*S-1-5-32-544` / `*S-1-5-18` in `icacls`. Check elevation via `[Security.Principal.WindowsBuiltInRole]::Administrator`. |
| `dsregcmd /status` (`AzureAdJoined : YES`) (`05` L265) | Subprocess overhead + potential timeout on offline/proxy machines. | Primary check via Registry: `HKLM:\SYSTEM\CurrentControlSet\Control\CloudDomainJoin\JoinInfo\*` (presence of subkey with `TenantId`/`UserEmail`) + `Win32_ComputerSystem.PartOfDomain` + `HKLM:\SOFTWARE\Microsoft\Enrollments\*` (`EnrollmentState -eq 1`). |
| `Get-BitLockerVolume` (`ProtectionStatus -eq 'On'`) (`05` L208) | Module absent on Windows Home; string matching risks. | Primary check via CIM `Root\CIMV2\Security\MicrosoftVolumeEncryption:Win32_EncryptableVolume` (`ProtectionStatus -eq 1` OR `ConversionStatus -in @(1, 2)` — numeric `UInt32`, works on Home Device Encryption AND Pro/Enterprise BitLocker). |
| `Win32_OperatingSystem` / `Win32_PnPEntity` / `SystemRestore` | `Caption` is localized; error strings are localized. | Use numeric fields only: `ProductType -ne 1` (Server), `ConfigManagerErrorCode -ne 0` (PnP), `SystemRestore.CreateRestorePoint` `ReturnValue -eq 0`. |
| Numeric/Date Formatting & Parsing | European/pt-BR/de-DE/fr-FR locales use `,` as decimal separator (`1,5`) and localized date formats (`dd/MM/yyyy`). | Use `[Globalization.CultureInfo]::InvariantCulture` for all float parsing/formatting and ISO 8601 (`yyyyMMdd-HHmmss` / `'o'`) for all timestamps and filenames. |
| `.cmd` Polyglot Header & Non-ASCII Paths (`C:\Users\João\...`) | CJK/Cyrillic codepages or premature `chcp 65001` can corrupt `%~f0` or batch labels. | Keep the `.cmd` batch header 100% pure 7-bit ASCII; pass `%~f0` via `set "WINOPT_SELF=%~f0"` (read in PS via `[Environment]::GetEnvironmentVariable('WINOPT_SELF')` in native UTF-16). Inside PS, use ASCII box-drawing fallback whenever VT/UTF-8 console is unavailable. |

---

## 3. Repeat-Run & Partial-Crash Rollback Integrity

### 3.1 Repeat-Run & Profile-Expansion (`baseline-initial.json` First-Touch Merge)
- **Trap:** If Run 1 executes the default Safe profile (34 tweaks) and writes a strictly read-only `baseline-initial.json`, then Run 2 executes `--opt-in` (8 additional tweaks), those 8 new tweaks would be missing from `baseline-initial.json`! Conversely, overwriting `baseline-initial.json` on Run 2 would destroy the original pre-WinOptimize values of the first 34 tweaks.
- **Solution — First-Touch Append-Only Golden Baseline:**
  - `baseline-initial.json` stores a dictionary `Tweaks: { "<TweakId>": { FirstCapturedUtc, FirstRunId, TargetUserSid, Before } }`.
  - **Strict Invariant:** Before mutating any tweak `T`, check `baseline-initial.json`. If `T.Id` **already exists**, **NEVER modify or overwrite it**. If `T.Id` does **not** exist, insert its `Before` snapshot and atomically persist `baseline-initial.json`.
  - **Double-Run Idempotency:** Running Safe twice produces `Applied = 0`, `AlreadyOptimal = N`, and zero changes to `baseline-initial.json`.
  - **Full Revert Cleanup:** Running `--revert --baseline` restores every entry in `baseline-initial.json` in reverse order of `FirstCapturedUtc`. Only when `0` revert errors occur, move `baseline-initial.json` to `snapshots\reverted-<RunId>\baseline-initial.json` so a future fresh run captures a clean new baseline while preserving audit history.
  - **PS 5.1 JSON Serialization Guard:** Always pass `-Depth 10` to `ConvertTo-Json` (PS 5.1 defaults to `-Depth 2` and silently truncates nested backup objects to `"System.Collections.Hashtable"`!) and force array fields with `@(...)`.

### 3.2 Mid-Run Power Loss, `Ctrl+C`, and Concurrency Hardening
| Crash / Interruption Point | Failure Risk Without Guard | Mandatory Hardening Mechanism |
| :--- | :--- | :--- |
| **Power loss / `taskkill /f` during `CreateRestorePoint`** | `finally` block never runs; `SystemRestorePointCreationFrequency = 0` leaks permanently on disk. | Write `%ProgramData%\WinOptimize\pending-sr-throttle.json` (`{ Existed, Value }`) *before* setting frequency to `0`; delete sentinel in `finally`; on every startup, check for and immediately restore any leftover sentinel before doing anything else. |
| **Power loss mid-NIC reset (`*EEE`, `Disable-NetAdapterRsc`)** | Adapter resets while process dies; WAL lacks `COMMITTED`/`RUN_COMPLETE`. | WAL flushes `PENDING` + full `Before` payload via `StreamWriter` (`AutoFlush = $true`) *before* calling the NIC cmdlet. Next launch detects `PENDING` without `RUN_COMPLETE` and offers One-Click Crash Recovery in reverse order. |
| **Truncated trailing line in `journal.jsonl`** | Hard power cut leaves half a JSON line; naive `ConvertFrom-Json` throws and aborts crash recovery! | Parse `journal.jsonl` line-by-line inside `try/catch`. Ignore only a corrupt final line (logging a warning) while recovering every preceding intact entry. |
| **Partial write of `manifest.json` or `baseline-initial.json`** | Power cut mid-write leaves 0-byte or truncated JSON. | Always write to `<file>.tmp`, flush, and atomically replace via `[System.IO.File]::Replace($tmp, $dst, "$dst.bak")` (or `Move-Item -Force` on first create). On read failure, automatically fall back to `<file>.bak`. |
| **`Ctrl+C` (SIGINT) mid-run** | `PipelineStoppedException` aborts loop mid-tweak. | Wrap main execution loop in `try/finally`: flush `INTERRUPTED` entry to WAL, close `StreamWriter`, restore SR throttle sentinel, and print exact `--revert` command. |
| **Double-click race (2 instances launched simultaneously)** | Two elevated processes race on Registry, WAL, and `baseline-initial.json`. | Acquire named global mutex `Global\WinOptimize_SingleInstance_v1` at startup (`WaitOne(0)`). If held, print clean notice and exit with code `3`. |

### 3.3 Resilient `--revert` After Windows Feature Updates or Driver Reinstalls
After a major Windows upgrade (e.g., Win11 23H2 -> 24H2/25H2) or GPU/NIC driver clean install, some saved targets may no longer exist or may have been re-indexed.
- **Per-Tweak Isolation:** Wrap every single tweak's `Revert` call in its own `try/catch`. One missing task, changed NIC `InterfaceGuid`, or rotated PCI GPU path must **never** abort the remaining reverts.
- **Safe Empty-Key-Only Pruning:** When reverting a registry value with `Existed == $false`, delete the value (`Remove-ItemProperty`). Only delete a parent key if `KeyCreatedByOptimizer == $true` **AND** the key currently has `SubKeyCount -eq 0 -and ValueCount -eq 0` (never wipe a key that Windows Update later populated).
- **AppX Bloat Revert Honesty:** Removed AppX packages cannot be offline-restored once deprovisioned. `--revert` must classify AppX entries as `MANUAL_NOTE` (not `ERROR`) and print the exact Store / `winget` reinstall hint, without throwing.
- **Outcome Taxonomy:** Report every reverted tweak as `REVERTED`, `ALREADY_AT_BASELINE`, `SKIPPED_RESOURCE_GONE` (e.g., old NIC/Task removed by OS update), `MANUAL_NOTE` (AppX), or `REVERT_ERROR`.

---

## 4. Exotic Hardware & OS Configuration Matrix

| Environment / Configuration | Authoritative Locale-Independent Detection | Mandatory Safety Behavior |
| :--- | :--- | :--- |
| **Windows 10/11 Home** | `(Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion').EditionID -match '^Core'` | Zero reliance on `gpedit.msc` or `Get-BitLockerVolume`. Set `AllowTelemetry = 1` (never `0`). Skip `ExcludeWUDriversInQualityUpdate`. Use `Win32_EncryptableVolume` for Home Device Encryption detection. Rely on `ContentDeliveryManager` (user hive) in addition to policy keys for consumer app suppression. |
| **Windows S Mode / WDAC Constrained Language** | `HKLM:\SYSTEM\CurrentControlSet\Control\CI\Policy\SkuPolicyRequired -eq 1` OR `$ExecutionContext.SessionState.LanguageMode -ne 'FullLanguage'` | **Hard-stop abort** (Exit code `4`) with clear message explaining S Mode / WDAC blocks unsigned scripts and FullLanguage PowerShell. Document in README that S Mode must be switched off via Microsoft Store first. |
| **Windows on ARM64** (Snapdragon X Elite / X Plus / SQ3) | `(Get-CimInstance Win32_Processor \| Select -First 1).Architecture -eq 12` OR `$env:PROCESSOR_ARCHITECTURE -eq 'ARM64'` | Treat as `IsArm64 = $true`. **Skip** all x86/Intel/AMD CPU power-plan & core-parking tweaks, GPU MSI Mode (`MSISupported`), AMD `EnableUlps`, NVIDIA telemetry, RTX HAGS, PCIe ASPM, USB Selective Suspend, and NVMe Idle Timeout (Snapdragon PEP + S0ix manages these in firmware). **Allow** shell, privacy/telemetry, Edge, AppX allowlist, Game Mode, NTFS TRIM/LastAccess, and TCP baseline. |
| **Virtual Machines** (Hyper-V, VMware, VirtualBox, QEMU/KVM, Parallels, Cloud) | Check `Win32_ComputerSystem.Model`/`Manufacturer` and `Win32_BaseBoard.Manufacturer`/`Product` against `VMware\|VirtualBox\|Virtual Machine\|QEMU\|KVM\|Bochs\|Parallels\|Xen\|HVM\|OpenStack\|Amazon EC2\|Google Compute`. **NEVER** use `HypervisorPresent -eq $true` (false-positives on bare-metal Win11 with VBS/HVCI/WSL2!). | Set `IsVirtualMachine = $true`. **Skip** GPU MSI Mode, AMD ULPS, RTX HAGS, PCIe ASPM, NVMe Idle Timeout, USB HID power tweaks, NIC hardware power/EEE/RSC/offload tweaks, High/Ultimate power plans, `CPMINCORES`, and `powercfg /h off`. **Allow** OS/shell/privacy/Edge/AppX/NTFS/TCP tweaks. |
| **Dual-Boot Linux** | N/A (safe by design) | Disabling Fast Startup (`HiberbootEnabled = 0`) **prevents** Linux NTFS dirty-bit mount failures. **Never** touch `TimeZoneInformation\RealTimeIsUniversal` or `w32time`. Zero automatic `bcdedit` writes preserves GRUB/systemd-boot/rEFInd. |
| **BitLocker & Win11 Home Device Encryption** | `Win32_EncryptableVolume` (`DriveLetter = $env:SystemDrive`): `ProtectionStatus -eq 1` OR `ConversionStatus -in @(1, 2)` (catches Win11 24H2 Home clear-key "waiting for activation" encryption too!). | Zero automatic `bcdedit` writes (global rule) AND **hard-block** even `--opt-in` legacy `bcdedit` timer cleanup whenever `BitLockerActive -eq $true`. |
| **OneDrive Known Folder Move (KFM)** | Read `$TargetUserHive\Software\Microsoft\Windows\CurrentVersion\Explorer\User Shell Folders` (`Desktop`, `Personal`, `My Pictures`). Match `\OneDrive` or `$env:OneDrive` / `$env:OneDriveCommercial`. | **Hard-block** `--opt-in` OneDrive removal whenever any shell folder is redirected into OneDrive, preventing orphaned Desktop/Documents/Pictures folders. |
| **Active RDP / SSH / Citrix Session** | `$env:SESSIONNAME -match '^(RDP-Tcp\|ICA-)'` OR `(Get-NetTCPConnection -LocalPort 3389,22 -State Established -ErrorAction SilentlyContinue).Count -gt 0` OR `Win32_LogonSession` (`LogonType -eq 10`). | Set `IsRemoteSession = $true`. **Skip all NIC-resetting tweaks** (`*EEE`, `GreenEthernet`, `Disable-NetAdapterRsc`, `AllowComputerToTurnOffDevice`, `EnablePME`, `*FlowControl`, `*InterruptModeration`, DoH DNS) to guarantee zero remote disconnects. |
| **32-bit Launcher (WOW64 Redirection)** | Batch: `if defined PROCESSOR_ARCHITEW6432`; PS: `[Environment]::Is64BitOperatingSystem -and -not [Environment]::Is64BitProcess` | Batch shim auto-reexecutes via `%SystemRoot%\Sysnative\WindowsPowerShell\v1.0\powershell.exe`. PS startup asserts 64-bit process on 64-bit OS and aborts cleanly if somehow still 32-bit. |
| **Storage Spaces / RAID / Unknown Disk `MediaType`** | `MSFT_PhysicalDisk.MediaType`: `3` = HDD, `4` = SSD, `0` = Unspecified. | Only set `OsIsHdd = $true` when `MediaType -eq 3` (never treat `0`/Unspecified as HDD). Only set `OsIsSsdOrNvme = $true` when `MediaType -eq 4 -or BusType -eq 17`. |

---

## 5. Final Zero-Breakage Engineering Checklist (Mandatory Phase 2 Invariants)

Phase 2 implementation and Pester tests **MUST** enforce all 20 invariants below before `v1.0.0` can be certified:

### Startup, Elevation & Delivery
1. **`INV-01` (64-Bit Process Enforcement):** The `.cmd` shim MUST route through `%SystemRoot%\Sysnative\WindowsPowerShell\v1.0\powershell.exe` when `PROCESSOR_ARCHITEW6432` is defined, and PowerShell startup MUST assert `[Environment]::Is64BitProcess` on 64-bit OS.
2. **`INV-02` (7-Bit ASCII Batch Header & UTF-16 Path Safety):** The `.cmd` batch preamble MUST contain only 7-bit ASCII characters, pass `%~f0` via `WINOPT_SELF`, and compile with UTF-8 no-BOM + strict CRLF.
3. **`INV-03` (S Mode & Constrained Language Abort):** Startup MUST check `SkuPolicyRequired` and `$ExecutionContext.SessionState.LanguageMode -ne 'FullLanguage'` and exit cleanly (code `4`) with zero mutations.
4. **`INV-04` (Single-Instance Global Mutex):** Startup MUST acquire `Global\WinOptimize_SingleInstance_v1` (`WaitOne(0)`) and exit (code `3`) if another instance is active.
5. **`INV-05` (Interactive User Hive Redirection):** Startup MUST resolve the interactive session's SID via same-session `explorer.exe` (`GetOwnerSid`) with `Win32_ComputerSystem` fallback. Every `HKCU` read/write/verify/revert, Accessibility `*_ON` guard, OneDrive KFM check, and AppX user query MUST target `$Sys.UserContext.RegRootPs` / `TargetSid`. When no interactive hive is loaded (`SYSTEM`), skip all `HKCU` tweaks.

### Locale Independence
6. **`INV-06` (Zero Localized PowerCfg Parsing):** Modern Standby S0ix MUST be detected via `CallNtPowerInformation(SystemPowerCapabilities).AoAc` (not `powercfg /a` text). Power setting reads/verifies MUST use `root\cimv2\power:Win32_PowerSettingDataIndex` or `PowerReadACValueIndex`/`PowerReadDCValueIndex` (not `powercfg /q` text).
7. **`INV-07` (Zero Localized Netsh/Fsutil/Schtasks Parsing):** `netsh` TCP state MUST be read/verified via `Get-NetTCPSetting` / `Get-NetOffloadGlobalSetting`; `fsutil` state via `HKLM:\SYSTEM\CurrentControlSet\Control\FileSystem` DWORDs; Scheduled Tasks via `Get-ScheduledTask` numeric `State` enum.
8. **`INV-08` (RegistryKeyword-Only NIC Properties):** All `Get-NetAdapterAdvancedProperty` / `Set-NetAdapterAdvancedProperty` operations MUST use `-RegistryKeyword` and `-RegistryValue` (validating against `ValidRegistryValues`), never `-DisplayName` or `-DisplayValue` (fixing `MIMOPowerSaveMode = No SMPS`).
9. **`INV-09` (SID-Only ACLs):** All folder/file ACL hardening (`%ProgramData%\WinOptimize`) MUST use SIDs (`S-1-5-32-544`, `S-1-5-18`), never localized group names (`Administrators`).
10. **`INV-10` (InvariantCulture Formatting):** All numeric parsing, decimal formatting, and log/snapshot timestamps MUST use `InvariantCulture` and ISO 8601 (`yyyyMMdd-HHmmss` / `'o'`).

### Exotic Hardware & Environment Guards
11. **`INV-11` (True VM Detection Without HVCI False Positives):** VM detection MUST match SMBIOS/ComputerSystem/BaseBoard hypervisor strings and MUST NEVER use `Win32_ComputerSystem.HypervisorPresent`. When `IsVirtualMachine -eq $true`, skip all PCIe/GPU MSI/ULPS/HAGS/NVMe/USB/NIC-hardware/power-plan tweaks.
12. **`INV-12` (ARM64 Hardware Guard):** When `IsArm64 -eq $true`, skip all x86 CPU/power/parking, PCIe/GPU MSI/ULPS/HAGS, USB Suspend, and NVMe Idle Timeout tweaks.
13. **`INV-13` (BitLocker + Home Device Encryption Guard):** Detect encryption via `Win32_EncryptableVolume` (`ProtectionStatus -eq 1 -or ConversionStatus -in @(1,2)`). Zero automatic BCD writes globally, and hard-block `--opt-in` BCD cleanup whenever encrypted.
14. **`INV-14` (Active RDP/SSH NIC Guard):** Detect remote sessions via `$env:SESSIONNAME`, established TCP `3389`/`22`, and `LogonType -eq 10`; skip all NIC-resetting tweaks when active.
15. **`INV-15` (OneDrive KFM Guard):** Hard-block `--opt-in` OneDrive removal if `$TargetUserHive` `User Shell Folders` redirects `Desktop`, `Personal`, or `My Pictures` into OneDrive.

### Transactional & Rollback Integrity
16. **`INV-16` (First-Touch Append-Only Golden Baseline):** `baseline-initial.json` MUST never overwrite an existing `TweakId` entry, while inserting newly applied `--opt-in` tweaks on subsequent runs.
17. **`INV-17` (Atomic JSON Persistence + `-Depth 10`):** All JSON state writes MUST use `ConvertTo-Json -Depth 10` and atomic `.tmp` -> `[System.IO.File]::Replace()` swap with `.bak` fallback.
18. **`INV-18` (Restore Point Throttle Sentinel):** Persist original `SystemRestorePointCreationFrequency` to `pending-sr-throttle.json` before temporarily setting `0`, delete in `finally`, and auto-recover any leftover sentinel on startup.
19. **`INV-19` (Crash-Tolerant WAL & Resilient `--revert`):** `journal.jsonl` MUST parse line-by-line (ignoring only a truncated trailing line after power loss). `--revert` MUST isolate every tweak in its own `try/catch`, prune parent registry keys ONLY when `KeyCreatedByOptimizer -eq $true -and SubKeyCount -eq 0 -and ValueCount -eq 0`, and classify removed AppX as `MANUAL_NOTE` without failing.
20. **`INV-20` (QA Matrix Alignment & Edge-Case Pester Coverage):** Update the stale Mock-Hardware Matrix in `12-audit-verification-and-trust.md` (remove `memoryusage 2`, change NVMe Idle Timeout to `5000 ms`, restrict ASPM/USB Suspend to desktop non-S0ix) and add Pester fixtures covering: (a) OTS UAC redirected SID, (b) non-English locale culture/mock outputs, (c) ARM64 laptop, (d) VM with `HypervisorPresent` bare-metal contrast, (e) active RDP session, (f) Windows Home + Device Encryption, and (g) truncated WAL + leftover SR throttle sentinel recovery.

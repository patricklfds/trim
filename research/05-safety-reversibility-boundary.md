# Safety Barrier, Anti-Cheat Compatibility, Hardware Detection & Reversibility Architecture

> **Scope:** Authoritative engineering specification for the safety boundary, 2024–2026 anti-cheat compatibility rules, pre-flight hardware/environment detection, and 100% reversible transactional engine for a single-file Windows 10/11 PC optimizer.

---

## 1. The Hard Safety Barrier (Explicit Red-Line List)

Any single-file, one-click Windows optimizer must enforce a **non-negotiable red-line boundary**. The tweaks below must **NEVER** be applied automatically—regardless of user preset—because they either destroy OS security guarantees, break Windows servicing/apps, trigger BitLocker lockouts, or cause immediate anti-cheat bans/blocks.

| Category | Forbidden Action (Red Line) | Why It Must NEVER Be Automated |
| :--- | :--- | :--- |
| **Defender / AMSI / SmartScreen** | Disabling Windows Defender (`DisableAntiSpyware`, `DisableRealtimeMonitoring`, stopping `WinDefend`/`Sense`), patching/disabling AMSI (`AmsiEnable=0`), disabling SmartScreen (`EnableSmartScreen=0`), or attempting to bypass Tamper Protection. | Leaves the machine exposed to commodity malware/infostealers; Tamper Protection blocks registry writes anyway (causing partial/broken states); flags the optimizer itself as malware/PUA by security vendors and triggers enterprise EDR alerts. |
| **Windows Update Destruction** | Disabling/deleting `wuauserv`, `UsoSvc`, `WaaSMedicSvc`, `BITS`, or `DoSvc`; setting bogus WSUS servers (`WUServer`); stripping Servicing Stack components. | Permanently breaks cumulative security patches, Microsoft Store downloads, `winget`, Xbox/Game Pass installs, WSL, and optional feature installs (e.g., .NET, DirectPlay). *Safe alternative:* Deferring feature updates or setting Active Hours / disabling auto-reboot while logged in—never killing the update engine. |
| **Secure Boot / TPM / VBS / HVCI / IOMMU** | Disabling Secure Boot, TPM 2.0, VBS (`EnableVirtualizationBasedSecurity=0`), HVCI / Memory Integrity (`HypervisorEnforcedCodeIntegrity\Enabled=0`), or setting `bcdedit /set hypervisorlaunchtype off` automatically. | **Breaks 2025–2026 anti-cheats** (Vanguard, FACEIT AC, Ricochet, EA Javelin, tournament EAC/BattlEye). Modifying hypervisor/boot settings can also alter TPM PCR measurements and **trigger a 48-digit BitLocker recovery key lockout** on next boot. |
| **Vulnerable Driver Blocklist & Unsigned Drivers** | Setting `HKLM:\SYSTEM\CurrentControlSet\Control\CI\Config\VulnerableDriverBlocklistEnable = 0`, enabling `bcdedit /set testsigning on` or `nointegritychecks on` or `debug on`, or bundling/loading unsigned/BYOVD kernel drivers (e.g., `WinRing0`, `RTCore64`, custom timer drivers). | Opens the kernel to Bring-Your-Own-Vulnerable-Driver (BYOVD) ransomware attacks. **100% of major kernel anti-cheats immediately block game launch** (or flag the system) when `testsigning`, `nointegritychecks`, `debug`, or a broken driver blocklist is detected. |
| **UAC Removal** | Setting `HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System\EnableLUA = 0`. | Completely removes the admin elevation boundary AND **breaks Modern/UWP apps, Microsoft Store, Windows 11 Settings/Widgets, and Xbox App** (which require AppContainer/UAC integrity levels to launch). |
| **Core OS Binary & Permission Stripping** | Running `takeown` / `icacls` against `C:\Windows\System32`, `WinSxS`, or `SystemApps`; disabling `TrustedInstaller` or `CryptSvc`; deleting `WinSxS` files directly. | Corrupts the Component-Based Servicing (CBS) store, breaks `sfc /scannow` and `DISM /RestoreHealth`, causes future Windows Updates to fail with `0x800f081f` / `0x80073701`, and is **irreversible** without an in-place OS repair. |
| **Store, WebView2 & Core Frameworks** | Removing `Microsoft.WindowsStore`, `Microsoft.WebView2` (Edge WebView2 Runtime), `Microsoft.VCLibs`, `Microsoft.UI.Xaml`, `Microsoft.DesktopAppInstaller` (`winget`), or `Microsoft.GamingApp` / `XboxGamingOverlay` (Game Bar) blindly. | **Edge WebView2** is a core OS dependency used by Windows 11 Shell, Widgets, Office, Teams, Discord/game launchers, and modern desktop apps. **Xbox Game Bar** is explicitly required by AMD's `amd3dvcacheSvc` to park the non-V-Cache CCD on dual-CCD Ryzen X3D CPUs (`7900X3D`, `7950X3D`, `9900X3D`, `9950X3D`). |
| **Dangerous BCD & Kernel Memory Myths** | `bcdedit /set useplatformclock yes` (forces slow HPET), `bcdedit /set disabledynamictick yes` (drains laptop batteries and breaks modern standby), `bcdedit /set tscsyncpolicy legacy`, `bcdedit /set nx AlwaysOff` (disables DEP), `DisablePagingExecutive = 1`, disabling Pagefile (`PagingFiles = ""`), or blindly disabling Spectre/Meltdown mitigations (`FeatureSettingsOverride`). | `useplatformclock yes` **increases** DPC/timer latency on modern TSC-invariant CPUs. Removing the pagefile causes out-of-memory crashes in modern games (even with 32 GB RAM) because Windows commit-charge accounting requires backing store. Editing BCD at all risks BitLocker PCR trips. |
| **Critical Subsystem Services** | Disabling `AudioSrv`/`AudioEndpointBuilder`, `Spooler` (if printers exist), `bthserv` (Bluetooth), `WlanSvc` (Wi-Fi), `WbioSrvc` (Windows Hello), `Dhcp`/`Dnscache`/`NlaSvc`, `EventLog`, `Schedule`, or `SecurityHealthService`. | Breaks everyday hardware (printers, headsets, controllers, fingerprint/face login, networking) for zero measurable FPS or latency gain. |

### Architectural Rule: Zero Automatic BCD Writes
In one-click mode, the optimizer **MUST NOT execute any `bcdedit` write commands**. Reading `bcdedit /enum {current}` for pre-flight diagnostics is allowed; mutating BCD is banned in automatic mode because:
1. No `bcdedit` tweak provides a proven, universally safe performance gain on modern Windows 10/11 hardware.
2. Mutating BCD is the #1 cause of unexpected **BitLocker Recovery Key** prompts and **Anti-Cheat** boot-flag rejections.

---

## 2. Anti-Cheat Compatibility Matrix (2024–2026 Verified)

Modern kernel-level anti-cheats enforce strict OS and firmware baselines to counter Ring-0 cheats, DMA hardware cards, and UEFI bootkits. Between 2024 and 2026, enforcement tightened dramatically across all major titles.

### 2.1 Requirements Matrix

| Security / Boot Feature | Riot Vanguard (`vgk`/`vgc`) | FACEIT AC (`FACEIT`) | Ricochet (`randgrid`) | Easy Anti-Cheat (`EAC`/`EOS`) | BattlEye (`BEService`/`BEDaisy`) | EA Javelin (`EAAntiCheat`) | Optimizer Policy |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| **Secure Boot (UEFI/GPT)** | **Mandatory** on Win11; rolling enforcement on Win10 (Ascendant+ & expanding). Error: `VAN9003`. | **Mandatory** for all players (effective Nov 25, 2025). | **Mandatory** for CoD / Warzone ranked & online modes. | **Game-dependent** (mandatory in competitive/tournament builds & newer titles). | **Game-dependent** (increasingly required on newer titles). | **Mandatory** (Battlefield, EA Sports FC, etc.). | **NEVER disable.** Warn if off when AC is detected. |
| **TPM 2.0 (fTPM / PTT)** | **Mandatory** on Win11; rolling on Win10. TPM 1.2 unsupported. Error: `VAN9001`. | **Mandatory** for all players (effective Nov 25, 2025; Measured Boot attestation). | **Mandatory** alongside Secure Boot. | **Game-dependent** (required for HWID/attestation in competitive modes). | **Game-dependent**. | **Mandatory** on Win11 / modern titles. | **NEVER disable.** |
| **VBS & HVCI (Memory Integrity)** | **Mandatory** on Win11 (`VAN: RESTRICTION` if disabled). | **Mandatory** (rolled out Apr–Aug 2025 for 3,000+ Elo, expanding in waves; backs IOMMU). | Supported & increasingly checked; must not be tampered with. | Compatible; some competitive titles enforce VBS/HVCI. | Compatible; never disable if already enabled. | **Enforced** on Win11 baseline. | **NEVER disable VBS/HVCI automatically.** If user explicitly requests VBS info, show warning if any AC is detected. |
| **IOMMU (VT-d / AMD-Vi)** | Supported / checked against DMA cheats. | **Mandatory** (blocks DMA cards; paired with VBS). | Checked on modern builds. | Optional / anti-DMA. | Optional / anti-DMA. | Optional / anti-DMA. | **NEVER touch.** |
| **MS Vulnerable Driver Blocklist** | **Required / Enforced** (blocks BYOVD cheats). | **Aggressively enforced** (refuses launch with vulnerable drivers loaded). | **Required**. | **Required** (blocks known vulnerable drivers). | **Required**. | **Required**. | **NEVER disable** (`VulnerableDriverBlocklistEnable` must stay `1`/default). |
| **BCD `testsigning` / `nointegritychecks` / `debug`** | **Strictly Blocked** (must be `off`). | **Strictly Blocked** (must be `off`). | **Strictly Blocked** (must be `off`). | **Strictly Blocked** (must be `off`). | **Strictly Blocked** (must be `off`). | **Strictly Blocked** (must be `off`). | **NEVER enable.** Flag as warning in pre-flight audit if already `on`. |
| **BCD `hypervisorlaunchtype`** | Must remain `auto` when VBS/HVCI active. | Must remain `auto` (VBS/IOMMU dependency). | Leave at OS default. | Leave at OS default. | Leave at OS default. | Must remain `auto` when HVCI active. | **NEVER set to `off`.** |
| **OS Version Floor (2026)** | Win10 (with TPM/SB enforcement) & Win11. | **Windows 11 strictly mandatory** as of Oct 14, 2026. | Win10 22H2+ / Win11. | Win10 22H2+ / Win11. | Win10 22H2+ / Win11. | Win10 22H2+ / Win11. | Detect OS build; never spoof OS version. |

### 2.2 Anti-Cheat Service & Registry Safety Rules
1. **Never stop, disable, or alter startup types** of any anti-cheat service (`vgc`, `vgk`, `FACEIT`, `FACEITService`, `BEService`, `BEDaisy`, `EasyAntiCheat`, `EasyAntiCheat_EOS`, `atvi-randgrid_sr`, `atvi-randgrid_msstore`, `EAAntiCheatService`).
2. **Never modify `Image File Execution Options` (IFEO) `PerfOptions`** (`CpuPriorityClass` / `IoPriority`) for game executables or anti-cheat processes automatically—some anti-cheats flag unexpected debugger/IFEO keys on their protected binaries.
3. **Never inject DLLs, hook DirectX/Vulkan, or run persistent background memory-cleaner loops** while games are running.

---

## 3. Pre-Flight Hardware & Environment Detection

Before applying a single tweak, the optimizer must run a **read-only Pre-Flight Discovery Pass** that builds a strongly typed `$SystemProfile` object. Every tweak declares a predicate against `$SystemProfile` (e.g., `RequiresDesktop`, `SkipOnDualCcdX3D`, `SkipOnHdd`, `AbortIfCorporateManaged`).

### 3.1 OS Version, Edition & Build Detection
Distinguishes Windows 10 (`Build < 22000`) vs. Windows 11 (`Build >= 22000`: 22H2=`22621`, 23H2=`22631`, 24H2=`26100`, 25H2=`26200+`) and blocks Windows Server / unsupported legacy builds (`< 19044`).

```powershell
$cv  = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion'
$os  = Get-CimInstance Win32_OperatingSystem
$build = [int]$cv.CurrentBuildNumber

$OsInfo = [PSCustomObject]@{
    ProductName    = $os.Caption
    DisplayVersion = $cv.DisplayVersion          # e.g. "22H2", "23H2", "24H2"
    BuildNumber    = $build                      # 19045=Win10 22H2, 22631=Win11 23H2, 26100=Win11 24H2
    UBR            = [int]$cv.UBR                # Update Build Revision
    IsWindows11    = ($build -ge 22000)
    IsWin11_24H2Up = ($build -ge 26100)
    IsServer       = ($os.ProductType -ne 1)     # 1 = Workstation, 2 = DC, 3 = Server -> ABORT if true
    EditionID      = $cv.EditionID               # Core, Professional, Enterprise, EnterpriseS (LTSC)
}
```

### 3.2 Chassis, Battery & Power Model (Laptop vs. Desktop)
Prevents applying desktop-only tweaks (e.g., disabling PCIe Link State Power Management, disabling USB selective suspend, forcing High Performance on battery, or disabling Modern Standby) to laptops or handhelds.

```powershell
$enclosure = Get-CimInstance Win32_SystemEnclosure
$cs        = Get-CimInstance Win32_ComputerSystem
$battery   = Get-CimInstance Win32_Battery -ErrorAction SilentlyContinue

# SMBIOS ChassisTypes: 8=Portable, 9=Laptop, 10=Notebook, 11=Hand Held, 14=Sub Notebook,
# 30=Tablet, 31=Convertible, 32=Detachable
$mobileChassis = @(8, 9, 10, 11, 14, 30, 31, 32)
$hasMobileChassis = ($enclosure.ChassisTypes | Where-Object { $_ -in $mobileChassis }).Count -gt 0
$isLaptop = ($null -ne $battery) -or $hasMobileChassis -or ($cs.PCSystemType -eq 2)

# Detect Modern Standby (S0 Low Power Idle) vs Legacy S3
$powerAvail = (powercfg /a 2>$null) -join "`n"
$isModernStandby = $powerAvail -match 'Standby \(S0 Low Power Idle\)'

$FormFactor = [PSCustomObject]@{
    IsLaptop        = $isLaptop
    HasBattery      = ($null -ne $battery)
    PCSystemType    = $cs.PCSystemType
    ChassisTypes    = $enclosure.ChassisTypes
    IsModernStandby = $isModernStandby
}
```
*Gating rule:* When `IsLaptop -eq $true`, **never** disable PCIe ASPM, USB selective suspend, or Hibernation/Fast Startup blindly, and **only** apply high-performance power tweaks to the **AC (Plugged In)** subgroup values (`powercfg /setacvalueindex`), leaving DC (Battery) untouched. When `IsModernStandby -eq $true`, avoid adding legacy Ultimate Performance plans that conflict with S0ix power states.

### 3.3 CPU Vendor & Topology (AMD X3D & Intel Hybrid P/E-Core)
Critical for power-plan and scheduler safety:
- **AMD Dual-CCD X3D (`7900X3D`, `7950X3D`, `9900X3D`, `9950X3D`)**: Must keep the **Balanced** power plan (High Performance breaks core parking on the non-V-Cache CCD!), must keep `amd3dvcacheSvc` running, and must **NOT** remove Xbox Game Bar (`Microsoft.XboxGamingOverlay`).
- **Intel Hybrid (12th–14th Gen & Core Ultra)**: Uses Intel Thread Director; must preserve heterogeneous scheduling policies and avoid legacy core-parking overrides that force background threads onto P-cores.

```powershell
$cpu = Get-CimInstance Win32_Processor | Select-Object -First 1
$cpuName = $cpu.Name.Trim()
$vendor  = if ($cpu.Manufacturer -match 'AMD') { 'AMD' } elseif ($cpu.Manufacturer -match 'Intel') { 'Intel' } else { 'Other' }

$isAmdX3D        = ($vendor -eq 'AMD') -and ($cpuName -match 'X3D')
$isDualCcdX3D    = ($vendor -eq 'AMD') -and ($cpuName -match '(7900|7950|9900|9950)X3D')
$has3dVCacheSvc  = $null -ne (Get-Service -Name 'amd3dvcacheSvc' -ErrorAction SilentlyContinue)

# Exact Hybrid CPU detection: Intel 12th+ Gen / Core Ultra, or P/E core ratio heuristic
# (Logical < 2 * Physical when SMT is enabled, or EfficiencyClass > 0 via GetLogicalProcessorInformationEx)
$isIntelHybrid = ($vendor -eq 'Intel') -and (
    ($cpuName -match '1[2-9]th Gen|Core\(TM\) Ultra|Core Ultra') -or
    ($cpu.NumberOfLogicalProcessors -gt $cpu.NumberOfCores -and $cpu.NumberOfLogicalProcessors -lt ($cpu.NumberOfCores * 2))
)

$CpuInfo = [PSCustomObject]@{
    Name               = $cpuName
    Vendor             = $vendor
    PhysicalCores      = [int]$cpu.NumberOfCores
    LogicalProcessors  = [int]$cpu.NumberOfLogicalProcessors
    L3CacheKB          = [int]$cpu.L3CacheSize
    IsAmdX3D           = $isAmdX3D
    IsDualCcdX3D       = $isDualCcdX3D
    Has3dVCacheService = $has3dVCacheSvc
    IsIntelHybrid      = $isIntelHybrid
}
```

### 3.4 GPU Vendor, Multi-GPU & HAGS Status
Uses PCI Vendor IDs (`VEN_10DE`=NVIDIA, `VEN_1002`=AMD, `VEN_8086`=Intel) instead of fragile name matching, and detects hybrid iGPU + dGPU setups.

```powershell
$gpus = Get-CimInstance Win32_VideoController | Where-Object { $_.PNPDeviceID -match 'PCI\\VEN_' }
$gpuList = foreach ($g in $gpus) {
    $v = switch -Regex ($g.PNPDeviceID) {
        'VEN_10DE' { 'NVIDIA' }
        'VEN_1002' { 'AMD' }
        'VEN_8086' { 'Intel' }
        default    { 'Other' }
    }
    [PSCustomObject]@{ Name = $g.Name; Vendor = $v; DriverVersion = $g.DriverVersion; PNPDeviceID = $g.PNPDeviceID }
}

$hagsVal = (Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\GraphicsDrivers' -Name 'HwSchMode' -ErrorAction SilentlyContinue).HwSchMode
$GpuInfo = [PSCustomObject]@{
    Adapters   = $gpuList
    HasNvidia  = ($gpuList.Vendor -contains 'NVIDIA')
    HasAmd     = ($gpuList.Vendor -contains 'AMD')
    HasIntel   = ($gpuList.Vendor -contains 'Intel')
    IsMultiGpu = ($gpuList.Count -gt 1)
    HagsMode   = $hagsVal   # 2 = Enabled, 1 = Disabled, $null = OS default
}
```

### 3.5 RAM Size & Storage Type (NVMe / SSD / HDD)
Determines whether `SysMain` (Superfetch) should be left alone (HDD boot drive) or safely tuned, whether `SvcHostSplitThresholdInKB` is applicable, and whether TRIM/NTFS tweaks apply.

```powershell
$ramBytes = (Get-CimInstance Win32_ComputerSystem).TotalPhysicalMemory
$ramGB    = [math]::Round($ramBytes / 1GB)

$disks = Get-CimInstance -Namespace Root\Microsoft\Windows\Storage -ClassName MSFT_PhysicalDisk
$osPart = Get-Partition -DriveLetter ($env:SystemDrive.TrimEnd(':')) -ErrorAction SilentlyContinue
$osDiskNum = if ($osPart) { $osPart.DiskNumber } else { 0 }

$busMap   = @{ 3='ATA'; 7='USB'; 8='RAID'; 10='SAS'; 11='SATA'; 16='StorageSpaces'; 17='NVMe' }
$mediaMap = @{ 0='Unspecified'; 3='HDD'; 4='SSD'; 5='SCM' }

$storageList = foreach ($d in $disks) {
    [PSCustomObject]@{
        DeviceId  = [int]$d.DeviceId
        Name      = $d.FriendlyName
        BusType   = if ($busMap[[int]$d.BusType]) { $busMap[[int]$d.BusType] } else { "Other($($d.BusType))" }
        MediaType = if ($mediaMap[[int]$d.MediaType]) { $mediaMap[[int]$d.MediaType] } else { "Other($($d.MediaType))" }
        SizeGB    = [math]::Round($d.Size / 1GB, 1)
        IsOsDisk  = ([int]$d.DeviceId -eq $osDiskNum)
    }
}
$osDisk = $storageList | Where-Object IsOsDisk | Select-Object -First 1
$StorageInfo = [PSCustomObject]@{
    TotalRamGB  = $ramGB
    OsDriveType = if ($osDisk) { "$($osDisk.BusType)/$($osDisk.MediaType)" } else { 'Unknown' }
    OsIsHdd     = ($osDisk.MediaType -eq 'HDD')
    OsIsNvme    = ($osDisk.BusType -eq 'NVMe')
    AllDisks    = $storageList
}
```

### 3.6 BitLocker, TPM 2.0, Secure Boot & VBS/HVCI Status
Uses `Get-BitLockerVolume` (with `Win32_EncryptableVolume` fallback for Windows Home editions where the BitLocker PowerShell module may be absent, since Windows 11 Home uses **Device Encryption**!).

```powershell
# BitLocker / Device Encryption check (works on both Home and Pro/Enterprise)
$blProtected = $false
try {
    $blVol = Get-BitLockerVolume -MountPoint $env:SystemDrive -ErrorAction Stop
    $blProtected = ($blVol.ProtectionStatus -eq 'On') -or ($blVol.VolumeStatus -match 'Encrypted|EncryptionInProgress')
} catch {
    $enc = Get-CimInstance -Namespace Root\CIMV2\Security\MicrosoftVolumeEncryption -ClassName Win32_EncryptableVolume -Filter "DriveLetter='$env:SystemDrive'" -ErrorAction SilentlyContinue
    if ($enc) { $blProtected = ($enc.ProtectionStatus -eq 1) -or ($enc.ConversionStatus -in @(1, 2)) }
}

# Secure Boot & TPM
$secureBoot = try { Confirm-SecureBootUEFI -ErrorAction Stop } catch { $false }
$tpm = Get-CimInstance -Namespace Root\CIMV2\Security\MicrosoftTpm -ClassName Win32_Tpm -ErrorAction SilentlyContinue

# VBS / HVCI via Win32_DeviceGuard
$dg = Get-CimInstance -Namespace Root\Microsoft\Windows\DeviceGuard -ClassName Win32_DeviceGuard -ErrorAction SilentlyContinue

$SecurityState = [PSCustomObject]@{
    BitLockerActive = $blProtected
    SecureBootOn    = [bool]$secureBoot
    TpmPresent      = [bool]$tpm.IsEnabled_InitialValue
    TpmSpecVersion  = $tpm.SpecVersion
    VbsStatus       = [int]$dg.VirtualizationBasedSecurityStatus          # 0=Off, 1=Enabled, 2=Running
    HvciRunning     = ($dg.SecurityServicesRunning -contains 2)
    CredGuardActive = ($dg.SecurityServicesRunning -contains 1)
}
```

### 3.7 Active & Installed Anti-Cheat Detection
Checks both kernel driver services (`HKLM:\SYSTEM\CurrentControlSet\Services`) and user-mode services, because on-demand anti-cheats (EAC, BattlEye, Ricochet, EA Javelin) only load their drivers while a game is running.

```powershell
$acSignatures = @{
    'Riot Vanguard'    = @('vgk', 'vgc')
    'FACEIT AC'        = @('FACEIT', 'FACEITService')
    'Easy Anti-Cheat'  = @('EasyAntiCheat', 'EasyAntiCheat_EOS')
    'BattlEye'         = @('BEService', 'BEDaisy')
    'Ricochet (CoD)'   = @('atvi-randgrid_sr', 'atvi-randgrid_msstore', 'atvi-randgrid_bn')
    'EA Javelin'       = @('EAAntiCheatService', 'EAAntiCheat')
}

$detectedAntiCheats = [System.Collections.Generic.List[string]]::new()
foreach ($ac in $acSignatures.GetEnumerator()) {
    foreach ($svc in $ac.Value) {
        if (Test-Path "HKLM:\SYSTEM\CurrentControlSet\Services\$svc") {
            $detectedAntiCheats.Add($ac.Key)
            break
        }
    }
}
```

### 3.8 Corporate / Domain / Entra ID / Intune Managed PC Guard
Running a consumer PC optimizer on a work laptop managed by Active Directory GPO or Microsoft Intune can violate corporate security policy, trigger compliance lockouts (Conditional Access blocks), or have changes silently overwritten every 90 minutes.

```powershell
$cs = Get-CimInstance Win32_ComputerSystem
$isDomainJoined = [bool]$cs.PartOfDomain

# Entra ID (Azure AD) Join check
$dsregRaw = (dsregcmd /status 2>$null) -join "`n"
$isEntraJoined = $dsregRaw -match 'AzureAdJoined\s*:\s*YES'

# Intune / MDM Enrollment check (EnrollmentState == 1 + PolicyManager provider)
$isMdmEnrolled = $false
$enrollRoot = 'HKLM:\SOFTWARE\Microsoft\Enrollments'
if (Test-Path $enrollRoot) {
    foreach ($k in Get-ChildItem $enrollRoot -ErrorAction SilentlyContinue) {
        $props = Get-ItemProperty $k.PSPath -ErrorAction SilentlyContinue
        if ($props.EnrollmentState -eq 1 -and ($props.ProviderID -like '*MS DM Server*' -or $props.UPN)) {
            if (Test-Path "HKLM:\SOFTWARE\Microsoft\PolicyManager\Providers\$($k.PSChildName)") {
                $isMdmEnrolled = $true
                break
            }
        }
    }
}

$IsManagedDevice = $isDomainJoined -or $isEntraJoined -or $isMdmEnrolled
```
*Enforcement rule:* If `$IsManagedDevice -eq $true`, **hard-stop in one-click mode** with a clear warning explaining that the device is corporate/MDM-managed. Only allow proceeding if the user passes an explicit `-AllowManagedDevice` override flag (and still never touch policy-locked keys).

---

## 4. Transactional Safety & One-Click Revert Architecture

A "100% reversible" optimizer cannot rely on Windows System Restore alone—especially after **Windows 11 24H2 (KB5060842)** introduced a **hard 60-day expiration ceiling** on restore points, and because System Restore can be disabled by GPO or pruned under low disk space. Instead, the optimizer must implement a **dual-layer rollback architecture**:
1. **Primary Layer (Deterministic, Instant, Forever):** Structured JSON Transaction Journal + Native `.reg` & `.pow` Pre-Flight Snapshot Bundle.
2. **Secondary Safety Net (OS-Level):** Pre-flight Windows System Restore Point.

### 4.1 Layer 1: Pre-Flight System Restore Point (Throttle Bypass + Verification)
By default, Windows enforces a 24-hour (1,440-minute) throttle on `Checkpoint-Computer`. The optimizer must safely bypass this throttle *only* for the duration of checkpoint creation and restore the original registry value immediately afterward:

```powershell
function New-SafeRestorePoint {
    param([string]$Description = "PC-Optimizer Pre-Flight Snapshot")

    # 1. Check Group Policy block
    $srPolicy = Get-ItemProperty 'HKLM:\SOFTWARE\Policies\Microsoft\Windows NT\SystemRestore' -ErrorAction SilentlyContinue
    if ($srPolicy.DisableSR -eq 1) {
        return [PSCustomObject]@{ Success = $false; Reason = 'DisabledByPolicy' }
    }

    # 2. Ensure System Restore is enabled on OS drive
    $sysDrive = "$env:SystemDrive\"
    Enable-ComputerRestore -Drive $sysDrive -ErrorAction SilentlyContinue

    # 3. Temporarily bypass 24h throttle
    $srKey = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\SystemRestore'
    $freqName = 'SystemRestorePointCreationFrequency'
    $origFreq = (Get-ItemProperty $srKey -Name $freqName -ErrorAction SilentlyContinue).$freqName
    $hadOrig  = $null -ne $origFreq

    try {
        New-ItemProperty -Path $srKey -Name $freqName -Value 0 -PropertyType DWord -Force | Out-Null
        # Prefer CIM method directly (avoids Checkpoint-Computer cmdlet quirks on PS 7 / Win11 24H2)
        $res = Invoke-CimMethod -Namespace 'root\default' -ClassName 'SystemRestore' `
            -MethodName 'CreateRestorePoint' `
            -Arguments @{ Description = $Description; RestorePointType = 12; EventType = 100 } `
            -ErrorAction Stop
        $ok = ($res.ReturnValue -eq 0)
        return [PSCustomObject]@{ Success = $ok; ReturnValue = $res.ReturnValue; Reason = if ($ok) {'Created'} else {"WMI Error $($res.ReturnValue)"} }
    }
    catch {
        return [PSCustomObject]@{ Success = $false; Reason = $_.Exception.Message }
    }
    finally {
        # Always restore original throttle setting
        if ($hadOrig) {
            Set-ItemProperty -Path $srKey -Name $freqName -Value $origFreq -ErrorAction SilentlyContinue
        } else {
            Remove-ItemProperty -Path $srKey -Name $freqName -ErrorAction SilentlyContinue
        }
    }
}
```
*Note:* If System Restore creation fails (e.g., disabled by policy or VSS service issue), log a visible warning, **do not silently ignore it**, and rely on the Primary Layer snapshot (requiring user confirmation or aborting if `-RequireRestorePoint` is set).

### 4.2 Layer 2: Structured Snapshot Bundle & Golden Baseline
All backups are stored in `%ProgramData%\PCOptimizer\Backups\` (protected by Administrators-only ACLs so standard processes cannot tamper with them):

```text
%ProgramData%\PCOptimizer\
├── baseline-initial.json        # IMMUTABLE golden pre-optimizer state (created ONCE on first run)
├── state.json                   # Current applied tweak IDs & last run ID
└── Backups\
    └── 2026-12-14_010000_<GUID>\
        ├── manifest.json        # Full hardware profile + ordered Before/After records per tweak
        ├── journal.jsonl        # Append-only Write-Ahead Log (WAL) for crash recovery
        ├── registry-backup.reg  # Native `reg export` of every touched parent registry key
        ├── power-backup.pow     # Native `powercfg /export` of the original active power scheme
        ├── services-backup.json # Exact `Start` DWORD + `DelayedAutostart` per touched service
        ├── tasks-backup.json    # Exact Scheduled Task `State` (Ready/Disabled) per touched task
        └── network-backup.json  # Exact `netsh` global params + NIC advanced props by InterfaceGuid
```

#### Exact Pre-Flight Capture Rules (Eliminating Residual Artifacts)
Every atomic operation records its **exact prior existence and type**, not just a value:
- **Registry Value:** Capture `{ Path, Name, Existed: bool, Type: "DWord|String|QWord|Binary", Value: <raw> }`.
  - On Revert: If `Existed == false`, **delete the value** (`Remove-ItemProperty`) and prune the parent key if the optimizer created it. If `Existed == true`, restore exact `Type` and `Value`.
- **Windows Service:** Capture `{ Name, StartType: <Start DWORD>, DelayedAutoStart: <0|1|null>, WasRunning: bool }`.
  - On Revert: Restore `Start` DWORD (`sc.exe config` / registry) and restart the service if `WasRunning == true`.
- **Scheduled Task:** Capture `{ TaskPath, TaskName, OriginalState: "Ready|Disabled" }`.
  - On Revert: `Enable-ScheduledTask` if `OriginalState == "Ready"`.
- **Power Scheme:** Capture `{ OriginalActiveSchemeGuid, PowerBackupFile: "power-backup.pow", CreatedSchemeGuid: <guid|null> }`.
  - On Revert: `powercfg /setactive <OriginalActiveSchemeGuid>`; if the optimizer created a custom scheme, delete it (`powercfg /delete <CreatedSchemeGuid>`); if it modified an existing scheme, re-import `power-backup.pow`.
- **Network / NIC Property:** Capture `{ InterfaceGuid, RegistryKeyword, OriginalValue, NetshGlobalState }`.
  - On Revert: Restore each `Set-NetAdapterAdvancedProperty` and `netsh int tcp set global` parameter.

### 4.3 Idempotent Apply / Revert Engine & Golden Baseline Protection
1. **Declarative Tweak Contract:** Every tweak implements 5 pure/atomic methods:
   - `Test-Applicable($SystemProfile)` → returns `{ Applicable: bool, Reason: string }` (enforces all hardware/laptop/X3D/anti-cheat/OS gates).
   - `Get-CurrentState()` → reads live OS state without side effects.
   - `Test-Compliant($CurrentState)` → returns `$true` if already at desired target value.
   - `Apply()` → mutates OS state.
   - `Revert($SavedBeforeState)` → restores exact pre-flight state.
2. **Idempotency:**
   - Running **Apply** twice never corrupts backups: if `baseline-initial.json` already exists, it is **never overwritten**.
   - On a second Apply run, any tweak whose `Test-Compliant()` is `$true` is marked `AlreadyCompliant` and skipped (zero redundant writes).
   - Running **Revert** twice is safe: if a tweak is already at its `baseline-initial.json` state, it is marked `AlreadyReverted`.
3. **Reverse-Order Revert:** Revert iterates `manifest.json` (or `baseline-initial.json` for full factory restore) in **strict reverse order** of application so dependent settings unwind cleanly.

### 4.4 Dry-Run / Preview Mode (`-DryRun` / `-WhatIf`)
Before any mutation, users (and automated tests) can run in Preview/Dry-Run mode:
- Executes the full Pre-Flight Hardware, Anti-Cheat, BitLocker, and Managed-Device discovery pass.
- Evaluates `Test-Applicable($SystemProfile)` and `Get-CurrentState()` for every tweak.
- Outputs a structured diff table showing:
  - **WILL APPLY:** Tweak ID, Target Resource (Registry/Service/Task/Power), Current Value → Proposed Value.
  - **SKIPPED (ALREADY OPTIMAL):** Already matches target state.
  - **BLOCKED BY SAFETY GUARD:** Exact reason (e.g., `Skipped: Dual-CCD AMD X3D detected — preserving Balanced power plan & Xbox Game Bar`, `Skipped: Laptop battery detected`, `Skipped: Riot Vanguard detected`).
- **Guarantee:** Zero writes to Registry, Services, Tasks, PowerCfg, or System Restore during Dry-Run.

### 4.5 Crash-Safe Logging & Write-Ahead Log (WAL)
If power fails, the user force-kills the terminal, or an exception occurs mid-run, the system must remain 100% recoverable:
1. **Unbuffered WAL (`journal.jsonl`):** Opened with `[System.IO.StreamWriter]` and `AutoFlush = $true` (flushed to disk after every single line).
2. **Two-Phase Per-Tweak Write:**
   - **Phase 1 (Before mutation):** Write JSON line `{"ts":"...","tweakId":"T042","phase":"PENDING","before":{...}}` and flush.
   - **Phase 2 (Execute mutation):** Run `Apply()` inside `try/catch`.
   - **Phase 3 (After mutation):** Write JSON line `{"ts":"...","tweakId":"T042","phase":"COMMITTED","after":{...}}` (or `"phase":"FAILED","error":"..."`) and flush.
3. **Automatic Crash Detection on Next Launch:** On startup, the optimizer scans the latest `journal.jsonl`. If any entry has `PENDING` without a matching `COMMITTED`/`FAILED` record (or the run lacks a `RUN_COMPLETE` footer), it flags an interrupted session and offers **One-Click Crash Recovery** that rolls back every `COMMITTED` and `PENDING` entry in reverse order using the `before` payloads stored in the WAL.
4. **Atomic JSON State Writes:** `manifest.json`, `state.json`, and `baseline-initial.json` are always written to `<file>.tmp` first, flushed, and atomically swapped via `[System.IO.File]::Replace()` / `Move-Item -Force` so a crash can never leave a half-written, unparseable JSON file.

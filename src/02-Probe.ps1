# Pre-flight hardware, OS, topology, security, and OTS UAC interactive-user probe

function Get-WinOptEnvironment {
    Initialize-WinOptNative

    $os = Get-CimInstance -ClassName Win32_OperatingSystem
    $cs = Get-CimInstance -ClassName Win32_ComputerSystem
    $bb = Get-CimInstance -ClassName Win32_BaseBoard -ErrorAction SilentlyContinue
    $enc = Get-CimInstance -ClassName Win32_SystemEnclosure -ErrorAction SilentlyContinue | Select-Object -First 1
    $cpu = Get-CimInstance -ClassName Win32_Processor -ErrorAction SilentlyContinue | Select-Object -First 1

    $build = [int]$os.BuildNumber
    $isWin11 = $build -ge 22000
    $isServer = ([int]$os.ProductType -ne 1)
    $isHome = ($os.Caption -match 'Home')
    $isEnterprise = ($os.Caption -match 'Enterprise|Education|LTSC')
    $arch = $env:PROCESSOR_ARCHITECTURE
    $isArm64 = ($arch -eq 'ARM64')

    # Windows Insider detection
    $isInsider = $false
    try {
        $si = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\WindowsSelfHost\Applicability' -ErrorAction SilentlyContinue
        if ($si -and $si.EnablePreviewBuilds -and [int]$si.EnablePreviewBuilds -ge 1) { $isInsider = $true }
    } catch {}

    # Windows S Mode detection
    $isSMode = $false
    try {
        $ci = Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\CI\Policy' -Name 'SkuPolicyRequired' -ErrorAction SilentlyContinue
        if ($ci -and [int]$ci.SkuPolicyRequired -eq 1) { $isSMode = $true }
    } catch {}

    # Corporate Domain / Entra / Intune MDM guard
    # Exclude built-in Win11 24H2/25H2 Local/Cloud/Deploy Authority entries (EnrollmentType 28/30/31)
    $isDomainJoined = [bool]$cs.PartOfDomain
    $isMdmManaged = $false
    try {
        $enroll = Get-ChildItem 'HKLM:\SOFTWARE\Microsoft\Enrollments' -ErrorAction SilentlyContinue | ForEach-Object {
            Get-ItemProperty $_.PSPath -ErrorAction SilentlyContinue
        } | Where-Object {
            $_.PSObject.Properties['ProviderID'] -and $_.ProviderID -and
            ($_.ProviderID -notin @('Local Authority','Cloud Authority','Deploy Authority')) -and
            $_.PSObject.Properties['EnrollmentType'] -and ([int]$_.EnrollmentType -in @(0, 6, 13)) -and
            $_.PSObject.Properties['EnrollmentState'] -and ([int]$_.EnrollmentState -eq 1) -and
            (
                ($_.PSObject.Properties['UPN'] -and -not [string]::IsNullOrWhiteSpace([string]$_.UPN)) -or
                ($_.PSObject.Properties['DiscoveryServiceFullURL'] -and -not [string]::IsNullOrWhiteSpace([string]$_.DiscoveryServiceFullURL))
            )
        }
        if ($enroll) { $isMdmManaged = $true }
    } catch {}
    $isEnterpriseManaged = ($isDomainJoined -or $isMdmManaged)

    # OTS UAC interactive user SID resolution
    $currentSid = [Security.Principal.WindowsIdentity]::GetCurrent().User.Value
    $interactiveSid = $currentSid
    try {
        $exp = Get-CimInstance -ClassName Win32_Process -Filter "Name='explorer.exe'" -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($exp) {
            $owner = Invoke-CimMethod -InputObject $exp -MethodName GetOwnerSid -ErrorAction SilentlyContinue
            if ($owner -and $owner.Sid) { $interactiveSid = [string]$owner.Sid }
        }
    } catch {}
    $userHiveRoot = if ($interactiveSid -ne $currentSid -and (Test-Path "Registry::HKEY_USERS\$interactiveSid")) {
        "Registry::HKEY_USERS\$interactiveSid"
    } else {
        'HKCU:'
    }

    # Power capabilities & S0ix & AC online
    $powerCaps = [WinOptNative]::GetPowerCaps()
    $isS0ix = [bool]$powerCaps.AoAc
    $hasBattery = [bool]$powerCaps.SystemBatteriesPresent
    $chassisLaptopTypes = @(8, 9, 10, 11, 14, 30, 31, 32)
    $chassisIsLaptop = $false
    if ($enc -and $enc.ChassisTypes) {
        foreach ($ct in $enc.ChassisTypes) {
            if ($chassisLaptopTypes -contains [int]$ct) { $chassisIsLaptop = $true }
        }
    }
    $isLaptop = ($hasBattery -or $powerCaps.LidPresent -or $chassisIsLaptop)

    $pwrStatus = New-Object WinOptNative+SYSTEM_POWER_STATUS
    $acOnline = $true
    if ([WinOptNative]::GetSystemPowerStatus([ref]$pwrStatus)) {
        $acOnline = ($pwrStatus.ACLineStatus -eq 1)
    }

    $activePlanGuid = ''
    try { $activePlanGuid = ([WinOptNative]::GetActivePowerSchemeGuid()).ToString().ToLowerInvariant() } catch {}
    $isBalancedPlan = ($activePlanGuid -eq '381b4222-f694-41f0-9685-ff5bb260df2e')

    # VM detection via SMBIOS / Manufacturer / Model (never HypervisorPresent)
    $vmSignature = "$($cs.Manufacturer) $($cs.Model) $($bb.Manufacturer) $($bb.Product)"
    $isVm = ($vmSignature -match 'VMware|VirtualBox|QEMU|KVM|Virtual Machine|Xen|Parallels|Bochs|BHYVE|OpenStack|Amazon EC2|Google Compute')
    $isBareMetalX64 = (-not $isVm) -and (-not $isArm64)
    $isDesktopNonS0ix = $isBareMetalX64 -and (-not $isLaptop) -and (-not $isS0ix)

    # CPU Topology
    $cpuName = if ($cpu) { [string]$cpu.Name } else { '' }
    $physCores = if ($cpu) { [int]$cpu.NumberOfCores } else { 0 }
    $effClasses = @([WinOptNative]::GetCoreEfficiencyClasses() | Sort-Object -Unique)
    $effClassCount = $effClasses.Count
    $isHybridCpu = ($effClassCount -gt 1) -or ($cpuName -match '8500G|8300G')
    $has3dVCacheSvc = ($null -ne (Get-Service -Name 'amd3dvcacheSvc' -ErrorAction SilentlyContinue))
    $isDualCcdX3d = $has3dVCacheSvc -or ($cpuName -match '(7900X3D|7950X3D|9900X3D|9950X3D|7945HX3D|9955HX3D)')
    $isAmdCpu = ($cpuName -match 'AMD|Ryzen|EPYC|Threadripper')
    $isSingleCcdNonHybridDesktop = $isDesktopNonS0ix -and (-not $isHybridCpu) -and (-not $isDualCcdX3d) -and ($physCores -le 8)

    # GPU Inventory
    $gpus = @(Get-CimInstance -ClassName Win32_VideoController -ErrorAction SilentlyContinue)
    $discreteGpus = @()
    $hasNvidia = $false
    $hasRtx4050 = $false
    $hasDiscreteAmd = $false
    foreach ($g in $gpus) {
        $pnp = [string]$g.PNPDeviceID
        $name = [string]$g.Name
        if ($pnp -notmatch '^PCI\\VEN_') { continue }
        if ($name -match 'Microsoft Basic|VMware|VirtualBox|QXL|Hyper-V|Parsec|Citrix|IddSample') { continue }
        if ($pnp -match 'VEN_10DE') {
            $hasNvidia = $true
            $discreteGpus += $g
            if ($name -match 'RTX\s*(40|50)\d{2}') { $hasRtx4050 = $true }
        } elseif ($pnp -match 'VEN_1002') {
            # Exclude integrated AMD Radeon APUs (780M/890M/680M/660M/610M/Vega/Radeon Graphics)
            if ($name -notmatch 'Radeon(\(TM\))?\s*(Vega\s*\d+|(610|660|680|740|760|780|880|890)M|Graphics)$') {
                $hasDiscreteAmd = $true
                $discreteGpus += $g
            }
        } elseif ($pnp -match 'VEN_8086' -and $name -match 'Arc\s*(A|B)\d{3}') {
            # Discrete Intel Arc Alchemist/Battlemage only (exclude integrated Arc Graphics)
            $discreteGpus += $g
        }
    }

    # RAM & Storage
    $ramGb = [math]::Round(($cs.TotalPhysicalMemory / 1GB), 1)
    $disks = @(Get-PhysicalDisk -ErrorAction SilentlyContinue)
    $nvmeDisks = @($disks | Where-Object { $_.BusType -eq 'NVMe' })
    $hasHdd = (@($disks | Where-Object { $_.MediaType -eq 'HDD' }).Count -gt 0)
    $sysDriveLetter = ($env:SystemDrive.TrimEnd(':'))
    $sysDiskIsHdd = $false
    $sysDiskIsSsd = $true
    try {
        $part = Get-Partition -DriveLetter $sysDriveLetter -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($part) {
            $phys = Get-PhysicalDisk -ErrorAction SilentlyContinue | Where-Object { $_.DeviceId -eq [string]$part.DiskNumber } | Select-Object -First 1
            if ($phys) {
                $sysDiskIsHdd = ($phys.MediaType -eq 'HDD')
                $sysDiskIsSsd = ($phys.MediaType -eq 'SSD' -or $phys.BusType -eq 'NVMe')
            }
        }
    } catch {}

    # Active RDP / SSH session guard
    $isRdpActive = ($env:SESSIONNAME -match '^RDP-') -or ($null -ne $env:SSH_CONNECTION)

    # BitLocker / Device Encryption guard
    $bitLockerActive = $false
    try {
        $bl = Get-CimInstance -Namespace 'root\CIMV2\Security\MicrosoftVolumeEncryption' -ClassName 'Win32_EncryptableVolume' -ErrorAction SilentlyContinue |
            Where-Object { $_.DriveLetter -eq $env:SystemDrive -and $_.ProtectionStatus -eq 1 }
        if ($bl) { $bitLockerActive = $true }
    } catch {}

    # Anti-Cheat detection + Single-pass system caches (eliminates 50+ redundant WMI/CIM/AppX calls)
    $svcMap = @{}
    foreach ($sv in (Get-Service -ErrorAction SilentlyContinue)) { $svcMap[$sv.Name] = $sv }
    $antiCheats = @()
    foreach ($ac in @('vgk','vgc','FACEIT','EasyAntiCheat','EasyAntiCheat_EOS','BEService','EAAntiCheatService','randgrid')) {
        if ($svcMap.ContainsKey($ac)) { $antiCheats += $ac }
    }

    $taskMap = @{}
    foreach ($tk in (Get-ScheduledTask -ErrorAction SilentlyContinue)) {
        $taskMap["$($tk.TaskPath)$($tk.TaskName)"] = $tk
    }

    $userAppx = if ($interactiveSid -and $interactiveSid -ne $currentSid) {
        @(Get-AppxPackage -User $interactiveSid -ErrorAction SilentlyContinue | Where-Object { $null -ne $_ })
    } else {
        @(Get-AppxPackage -ErrorAction SilentlyContinue | Where-Object { $null -ne $_ })
    }
    $provAppx = if (Test-WinOptIsAdmin) {
        @(Get-AppxProvisionedPackage -Online -ErrorAction SilentlyContinue | Where-Object { $null -ne $_ })
    } else { @() }

    $upNics = @(Get-NetAdapter -Physical -ErrorAction SilentlyContinue | Where-Object { $_.Status -eq 'Up' })
    $pnpOk  = @(Get-PnpDevice -Status OK -ErrorAction SilentlyContinue)

    $cache = [PSCustomObject]@{
        Services      = $svcMap
        Tasks         = $taskMap
        UserAppx      = $userAppx
        ProvAppx      = $provAppx
        UpNics        = $upNics
        PnpOk         = $pnpOk
        PhysicalDisks = $disks
    }

    return [PSCustomObject]@{
        BuildNumber                 = $build
        Caption                     = [string]$os.Caption
        IsWin11                     = $isWin11
        IsServer                    = $isServer
        IsHome                      = $isHome
        IsEnterprise                = $isEnterprise
        IsInsider                   = $isInsider
        IsSMode                     = $isSMode
        IsDomainJoined              = $isDomainJoined
        IsMdmManaged                = $isMdmManaged
        IsEnterpriseManaged         = $isEnterpriseManaged
        Arch                        = $arch
        IsArm64                     = $isArm64
        IsVm                        = $isVm
        IsBareMetalX64              = $isBareMetalX64
        IsLaptop                    = $isLaptop
        IsS0ix                      = $isS0ix
        IsDesktopNonS0ix            = $isDesktopNonS0ix
        AcOnline                    = $acOnline
        ActivePlanGuid              = $activePlanGuid
        IsBalancedPlan              = $isBalancedPlan
        Manufacturer                = if ($cs -and $cs.Manufacturer) { ([string]$cs.Manufacturer).Trim() } else { '' }
        Model                       = if ($cs -and $cs.Model) { ([string]$cs.Model).Trim() } else { '' }
        HiberFilePresent            = [bool]$powerCaps.HiberFilePresent
        CurrentSid                  = $currentSid
        InteractiveSid              = $interactiveSid
        UserHiveRoot                = $userHiveRoot
        CpuName                     = $cpuName
        PhysicalCores               = $physCores
        EfficiencyClassCount        = $effClassCount
        IsHybridCpu                 = $isHybridCpu
        IsDualCcdX3d                = $isDualCcdX3d
        IsAmdCpu                    = $isAmdCpu
        IsSingleCcdNonHybridDesktop = $isSingleCcdNonHybridDesktop
        DiscreteGpus                = $discreteGpus
        HasNvidia                   = $hasNvidia
        HasRtx4050                  = $hasRtx4050
        HasDiscreteAmd              = $hasDiscreteAmd
        RamGb                       = $ramGb
        NvmeCount                   = $nvmeDisks.Count
        HasHdd                      = $hasHdd
        SysDiskIsHdd                = $sysDiskIsHdd
        SysDiskIsSsd                = $sysDiskIsSsd
        IsRdpActive                 = $isRdpActive
        BitLockerActive             = $bitLockerActive
        AntiCheats                  = $antiCheats
        Cache                       = $cache
    }
}

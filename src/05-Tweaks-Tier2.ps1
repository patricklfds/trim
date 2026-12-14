# Tier 2A (Hardware-Gated Auto) & Tier 2B (Explicit Opt-In) Tweaks (matches research/TWEAK-CATALOG.md)

function Get-WinOptTier2Tweaks {
    $tweaks = [System.Collections.Generic.List[hashtable]]::new()

    $desktopNonS0ix = {
        param($Env)
        if (-not $Env.IsBareMetalX64) { return @{ Eligible = $false; Reason = 'Skipped on VM or ARM64' } }
        if ($Env.IsLaptop -or $Env.IsS0ix) { return @{ Eligible = $false; Reason = 'Desktop non-S0ix only (protects laptop battery & Modern Standby)' } }
        return @{ Eligible = $true; Reason = 'OK' }
    }

    # =========================================================================
    # TIER 2A: HARDWARE-GATED AUTOMATIC (BARE-METAL X64 ONLY)
    # =========================================================================

    $tweaks.Add((New-WinOptPowerTweak -Id 'HW-01' -Name 'Disable PCIe ASPM (AC)' -Category 'Hardware Auto' -Tier 'Tier2A' `
        -SubgroupGuid '501a4d13-42af-4429-9fd1-a8218c268e20' -SettingGuid 'ee12f906-d277-404b-b6da-e5fa1a576df5' `
        -TargetValue 0 -ApplyAc $true -ApplyDc $false -Predicate $desktopNonS0ix))

    $tweaks.Add((New-WinOptPowerTweak -Id 'HW-02' -Name 'Disable USB Selective Suspend (AC+DC)' -Category 'Hardware Auto' -Tier 'Tier2A' `
        -SubgroupGuid '2a737441-1930-4402-8d77-b2bebba308a3' -SettingGuid '48e6b7a6-50f5-4782-a5d4-53bb8f07e226' `
        -TargetValue 0 -ApplyAc $true -ApplyDc $true -Predicate $desktopNonS0ix))

    $tweaks.Add((New-WinOptPowerTweak -Id 'HW-03' -Name 'Disable USB 3 Link Power Management (AC)' -Category 'Hardware Auto' -Tier 'Tier2A' `
        -SubgroupGuid '2a737441-1930-4402-8d77-b2bebba308a3' -SettingGuid 'd4e98f31-5ffe-4ce1-be31-1b38b384c009' `
        -TargetValue 0 -ApplyAc $true -ApplyDc $false -Predicate $desktopNonS0ix))

    $tweaks.Add(@{
        Id = 'HW-04'; Name = 'Disable USB Root Hub Power-Off'; Category = 'Hardware Auto'; Tier = 'Tier2A'; Kind = 'Custom'; Criticality = 'Standard'
        Predicate = $desktopNonS0ix
        Detect = {
            param($Env)
            $hubs = @(Get-CimInstance -Namespace root\wmi -ClassName MSPower_DeviceEnable -ErrorAction SilentlyContinue |
                Where-Object { $_.InstanceName -like 'USB\ROOT_HUB*' -and $_.InstanceName -notmatch 'USB4|TBT|THUNDERBOLT' -and $_.Enable -eq $true })
            return @{ AlreadyOptimal = ($hubs.Count -eq 0); Before = @($hubs.InstanceName); Reason = if ($hubs.Count -gt 0) { "Disable power-off on $($hubs.Count) USB root hub(s)" } else { 'Already disabled' } }
        }
        Apply = {
            param($Env, $Before)
            foreach ($inst in $Before) {
                $obj = Get-CimInstance -Namespace root\wmi -ClassName MSPower_DeviceEnable -ErrorAction SilentlyContinue | Where-Object { $_.InstanceName -eq $inst }
                if ($obj) { Set-CimInstance -InputObject $obj -Property @{ Enable = $false } -ErrorAction SilentlyContinue }
            }
        }
        Verify = { return $true }
        Revert = {
            param($Env, $Before)
            foreach ($inst in $Before) {
                $obj = Get-CimInstance -Namespace root\wmi -ClassName MSPower_DeviceEnable -ErrorAction SilentlyContinue | Where-Object { $_.InstanceName -eq $inst }
                if ($obj) { Set-CimInstance -InputObject $obj -Property @{ Enable = $true } -ErrorAction SilentlyContinue }
            }
        }
    })

    $tweaks.Add(@{
        Id = 'HW-05'; Name = 'Disable USB HID / Audio 2.0 / Controller Selective Suspend'; Category = 'Hardware Auto'; Tier = 'Tier2A'; Kind = 'Custom'; Criticality = 'Standard'
        Predicate = $desktopNonS0ix
        Detect = {
            param($Env)
            $devs = @(Get-PnpDevice -Status OK -ErrorAction SilentlyContinue | Where-Object {
                $_.InstanceId -like 'USB\VID_*' -and ($_.Class -in @('Mouse','Keyboard','HIDClass','MEDIA','XboxComposite') -or $_.FriendlyName -match 'Mouse|Keyboard|Audio|Headset|DAC|Controller|Xbox')
            })
            $snaps = @()
            foreach ($d in $devs) {
                $dp = "HKLM:\SYSTEM\CurrentControlSet\Enum\$($d.InstanceId)\Device Parameters"
                if (Test-Path $dp) {
                    foreach ($vn in @('EnhancedPowerManagementEnabled','SelectiveSuspendEnabled')) {
                        $s = Get-WinOptRegSnapshot -Path $dp -Name $vn
                        if ($s.Existed -and [int]$s.Value -ne 0) { $snaps += $s }
                    }
                }
            }
            return @{ AlreadyOptimal = ($snaps.Count -eq 0); Before = $snaps; Reason = if ($snaps.Count -gt 0) { "Disable selective suspend on $($snaps.Count) USB peripheral key(s)" } else { 'Already optimal' } }
        }
        Apply  = { param($Env, $Before) foreach ($s in $Before) { Set-WinOptRegValue -Path $s.Path -Name $s.Name -Type 'DWord' -Value 0 } }
        Verify = { return $true }
        Revert = { param($Env, $Before) foreach ($s in $Before) { Restore-WinOptRegSnapshot -Snap $s } }
    })

    $tweaks.Add(@{
        Id = 'HW-06'; Name = 'Disable PortCls Physical Audio Idle Timers'; Category = 'Hardware Auto'; Tier = 'Tier2A'; Kind = 'Custom'; Criticality = 'Standard'
        Predicate = $desktopNonS0ix
        Detect = {
            param($Env)
            $base = 'HKLM:\SYSTEM\CurrentControlSet\Control\Class\{4d36e96c-e325-11ce-bfc1-08002be10318}'
            $zeroB64 = [Convert]::ToBase64String([byte[]]@(0,0,0,0))
            $snaps = @()
            foreach ($sub in (Get-ChildItem $base -ErrorAction SilentlyContinue | Where-Object { $_.PSChildName -match '^\d{4}$' })) {
                $ps = Join-Path $sub.PSPath 'PowerSettings'
                if (Test-Path $ps) {
                    foreach ($vn in @('PerformanceIdleTime','ConservationIdleTime')) {
                        $s = Get-WinOptRegSnapshot -Path $ps -Name $vn
                        if ($s.Existed -and $s.Type -eq 'Binary' -and $s.Value -ne $zeroB64) { $snaps += $s }
                    }
                }
            }
            return @{ AlreadyOptimal = ($snaps.Count -eq 0); Before = $snaps; Reason = if ($snaps.Count -gt 0) { "Disable $($snaps.Count) PortCls audio idle timer(s)" } else { 'Already disabled' } }
        }
        Apply  = { param($Env, $Before) $z = [byte[]]@(0,0,0,0); foreach ($s in $Before) { Set-WinOptRegValue -Path $s.Path -Name $s.Name -Type 'Binary' -Value $z } }
        Verify = { return $true }
        Revert = { param($Env, $Before) foreach ($s in $Before) { Restore-WinOptRegSnapshot -Snap $s } }
    })

    $tweaks.Add(@{
        Id = 'HW-07'; Name = 'Disable Bluetooth Radio Power-Off'; Category = 'Hardware Auto'; Tier = 'Tier2A'; Kind = 'Custom'; Criticality = 'Standard'
        Predicate = $desktopNonS0ix
        Detect = {
            param($Env)
            $bt = @(Get-CimInstance -Namespace root\wmi -ClassName MSPower_DeviceEnable -ErrorAction SilentlyContinue |
                Where-Object { $_.InstanceName -match 'BTHUSB|BLUETOOTH' -and $_.Enable -eq $true })
            return @{ AlreadyOptimal = ($bt.Count -eq 0); Before = @($bt.InstanceName); Reason = if ($bt.Count -gt 0) { "Disable power-off on $($bt.Count) Bluetooth radio(s)" } else { 'Already disabled / no BT radio' } }
        }
        Apply = {
            param($Env, $Before)
            foreach ($inst in $Before) {
                $obj = Get-CimInstance -Namespace root\wmi -ClassName MSPower_DeviceEnable -ErrorAction SilentlyContinue | Where-Object { $_.InstanceName -eq $inst }
                if ($obj) { Set-CimInstance -InputObject $obj -Property @{ Enable = $false } -ErrorAction SilentlyContinue }
            }
        }
        Verify = { return $true }
        Revert = {
            param($Env, $Before)
            foreach ($inst in $Before) {
                $obj = Get-CimInstance -Namespace root\wmi -ClassName MSPower_DeviceEnable -ErrorAction SilentlyContinue | Where-Object { $_.InstanceName -eq $inst }
                if ($obj) { Set-CimInstance -InputObject $obj -Property @{ Enable = $true } -ErrorAction SilentlyContinue }
            }
        }
    })

    $tweaks.Add((New-WinOptPowerTweak -Id 'HW-08' -Name 'Primary NVMe Idle Timeout = 5000 ms (AC)' -Category 'Hardware Auto' -Tier 'Tier2A' `
        -SubgroupGuid '0012ee47-9041-4b5d-9b77-535fba8b1442' -SettingGuid 'd639518a-e56d-4345-8af2-b9f32fb26109' `
        -TargetValue 5000 -ApplyAc $true -ApplyDc $false -Predicate {
            param($Env, $Tweak)
            if (-not $Env.IsBareMetalX64) { return @{ Eligible = $false; Reason = 'Skipped on VM or ARM64' } }
            if ($Env.IsLaptop -or $Env.IsS0ix) { return @{ Eligible = $false; Reason = 'Desktop non-S0ix only (protects laptop battery & Modern Standby)' } }
            if ($Env.NvmeCount -lt 1) { return @{ Eligible = $false; Reason = 'No NVMe drive detected' } }
            return @{ Eligible = $true; Reason = 'OK' }
        }))

    $tweaks.Add((New-WinOptPowerTweak -Id 'HW-08B' -Name 'Secondary NVMe Idle Timeout = 5000 ms (AC)' -Category 'Hardware Auto' -Tier 'Tier2A' `
        -SubgroupGuid '0012ee47-9041-4b5d-9b77-535fba8b1442' -SettingGuid 'd3d55efd-c1ff-424e-9dc3-441be7833010' `
        -TargetValue 5000 -ApplyAc $true -ApplyDc $false -Predicate {
            param($Env, $Tweak)
            if (-not $Env.IsBareMetalX64) { return @{ Eligible = $false; Reason = 'Skipped on VM or ARM64' } }
            if ($Env.IsLaptop -or $Env.IsS0ix) { return @{ Eligible = $false; Reason = 'Desktop non-S0ix only (protects laptop battery & Modern Standby)' } }
            if ($Env.NvmeCount -lt 2) { return @{ Eligible = $false; Reason = 'Requires >=2 NVMe drives' } }
            return @{ Eligible = $true; Reason = 'OK' }
        }))

    $tweaks.Add((New-WinOptPowerTweak -Id 'HW-09' -Name 'Disable Wake Timers (AC)' -Category 'Hardware Auto' -Tier 'Tier2A' `
        -SubgroupGuid '238c9fa8-0aad-41ed-83f4-97be242c8f20' -SettingGuid 'bd3b718a-0680-4d9d-8ab2-e1d2b4ac806d' `
        -TargetValue 0 -ApplyAc $true -ApplyDc $false -Predicate $desktopNonS0ix))

    $tweaks.Add((New-WinOptPowerTweak -Id 'HW-10' -Name 'Disable Hard Disk Idle Spin-Down (AC)' -Category 'Hardware Auto' -Tier 'Tier2A' `
        -SubgroupGuid '0012ee47-9041-4b5d-9b77-535fba8b1442' -SettingGuid '6738e2c4-e8a5-4a42-b16a-e040e769756e' `
        -TargetValue 0 -ApplyAc $true -ApplyDc $false -Predicate $desktopNonS0ix))

    $tweaks.Add(@{
        Id = 'HW-11'; Name = 'Disable NIC Power-Off (AllowComputerToTurnOffDevice)'; Category = 'Hardware Auto'; Tier = 'Tier2A'; Kind = 'Custom'; Criticality = 'NetworkCritical'
        Predicate = {
            param($Env, $Tweak)
            if (-not $Env.IsBareMetalX64) { return @{ Eligible = $false; Reason = 'Skipped on VM or ARM64' } }
            if ($Env.IsLaptop -or $Env.IsS0ix) { return @{ Eligible = $false; Reason = 'Desktop non-S0ix only (protects laptop battery & Modern Standby)' } }
            if ($Env.IsRdpActive) { return @{ Eligible = $false; Reason = 'Skipped during active RDP/SSH session' } }
            return @{ Eligible = $true; Reason = 'OK' }
        }
        Detect = {
            param($Env)
            $nics = @(Get-NetAdapter -Physical -ErrorAction SilentlyContinue | Where-Object { $_.Status -eq 'Up' })
            $toFix = @()
            foreach ($n in $nics) {
                $pm = Get-NetAdapterPowerManagement -Name $n.Name -ErrorAction SilentlyContinue
                if ($pm -and $pm.AllowComputerToTurnOffDevice -eq 'Enabled') { $toFix += $n.Name }
            }
            return @{ AlreadyOptimal = ($toFix.Count -eq 0); Before = $toFix; Reason = if ($toFix.Count -gt 0) { "Disable power-off on $($toFix.Count) NIC(s)" } else { 'Already disabled' } }
        }
        Apply  = { param($Env, $Before) foreach ($n in $Before) { Set-NetAdapterPowerManagement -Name $n -AllowComputerToTurnOffDevice Disabled -ErrorAction SilentlyContinue } }
        Verify = { return $true }
        Revert = { param($Env, $Before) foreach ($n in $Before) { Set-NetAdapterPowerManagement -Name $n -AllowComputerToTurnOffDevice Enabled -ErrorAction SilentlyContinue } }
    })

    $tweaks.Add(@{
        Id = 'HW-12'; Name = 'Desktop Wi-Fi Latency Tuning (No SMPS, uAPSD Off, Low Roam)'; Category = 'Hardware Auto'; Tier = 'Tier2A'; Kind = 'Custom'; Criticality = 'NetworkCritical'
        Predicate = {
            param($Env, $Tweak)
            if (-not $Env.IsBareMetalX64) { return @{ Eligible = $false; Reason = 'Skipped on VM or ARM64' } }
            if ($Env.IsLaptop -or $Env.IsS0ix) { return @{ Eligible = $false; Reason = 'Desktop non-S0ix only (protects laptop battery & Modern Standby)' } }
            if ($Env.IsRdpActive) { return @{ Eligible = $false; Reason = 'Skipped during active RDP/SSH session' } }
            return @{ Eligible = $true; Reason = 'OK' }
        }
        Detect = {
            param($Env)
            $wifi = @(Get-NetAdapter -Physical -ErrorAction SilentlyContinue | Where-Object { $_.Status -eq 'Up' -and ($_.PhysicalMediaType -match '802\.11|Wireless' -or $_.MediaType -match '802\.11') })
            $targets = @{ 'uAPSDSupport' = '0'; 'RoamAggressiveness' = '1'; 'MIMOPowerSaveMode' = '3' }
            $changes = @()
            foreach ($w in $wifi) {
                foreach ($p in (Get-NetAdapterAdvancedProperty -Name $w.Name -ErrorAction SilentlyContinue)) {
                    if ($targets.ContainsKey($p.RegistryKeyword)) {
                        $tv = $targets[$p.RegistryKeyword]
                        $valid = @($p.ValidRegistryValues)
                        if (($valid.Count -eq 0 -or $valid -contains $tv) -and ([string]$p.RegistryValue -ne $tv)) {
                            $changes += @{ Adapter = $w.Name; Keyword = $p.RegistryKeyword; Target = $tv; BeforeVal = [string]$p.RegistryValue }
                        }
                    }
                }
            }
            return @{ AlreadyOptimal = ($changes.Count -eq 0); Before = $changes; Reason = if ($changes.Count -gt 0) { "Tune $($changes.Count) Wi-Fi latency property(s)" } else { 'Already optimal / no desktop Wi-Fi' } }
        }
        Apply = {
            param($Env, $Before)
            $touched = [System.Collections.Generic.HashSet[string]]::new()
            foreach ($c in $Before) {
                Set-NetAdapterAdvancedProperty -Name $c.Adapter -RegistryKeyword $c.Keyword -RegistryValue $c.Target -NoRestart -ErrorAction SilentlyContinue
                [void]$touched.Add($c.Adapter)
            }
            foreach ($a in $touched) { Restart-NetAdapter -Name $a -ErrorAction SilentlyContinue }
        }
        Verify = { return $true }
        Revert = {
            param($Env, $Before)
            $touched = [System.Collections.Generic.HashSet[string]]::new()
            foreach ($c in $Before) {
                Set-NetAdapterAdvancedProperty -Name $c.Adapter -RegistryKeyword $c.Keyword -RegistryValue $c.BeforeVal -NoRestart -ErrorAction SilentlyContinue
                [void]$touched.Add($c.Adapter)
            }
            foreach ($a in $touched) { Restart-NetAdapter -Name $a -ErrorAction SilentlyContinue }
        }
    })

    $tweaks.Add(@{
        Id = 'HW-13'; Name = 'Disable AMD ULPS on Discrete GPU'; Category = 'Hardware Auto'; Tier = 'Tier2A'; Kind = 'Custom'; Criticality = 'DisplayCritical'
        Predicate = {
            param($Env, $Tweak)
            if (-not $Env.IsBareMetalX64) { return @{ Eligible = $false; Reason = 'Skipped on VM or ARM64' } }
            if ($Env.IsLaptop -or $Env.IsS0ix) { return @{ Eligible = $false; Reason = 'Desktop non-S0ix only (protects laptop battery & Modern Standby)' } }
            if (-not $Env.HasDiscreteAmd) { return @{ Eligible = $false; Reason = 'No discrete AMD GPU detected' } }
            return @{ Eligible = $true; Reason = 'OK' }
        }
        Detect = {
            param($Env)
            $base = 'HKLM:\SYSTEM\CurrentControlSet\Control\Class\{4d36e968-e325-11ce-bfc1-08002be10318}'
            $snaps = @()
            foreach ($sub in (Get-ChildItem $base -ErrorAction SilentlyContinue | Where-Object { $_.PSChildName -match '^\d{4}$' })) {
                $desc = (Get-ItemProperty $sub.PSPath -Name 'DriverDesc' -ErrorAction SilentlyContinue).DriverDesc
                if ($desc -and $desc -match 'AMD|Radeon' -and $desc -notmatch 'Radeon\(TM\) Graphics$' -and $desc -notmatch 'Radeon Graphics$') {
                    $s = Get-WinOptRegSnapshot -Path $sub.PSPath -Name 'EnableUlps'
                    if ($s.Existed -and [int]$s.Value -ne 0) { $snaps += $s }
                }
            }
            return @{ AlreadyOptimal = ($snaps.Count -eq 0); Before = $snaps; Reason = if ($snaps.Count -gt 0) { "Disable ULPS on $($snaps.Count) AMD GPU(s)" } else { 'ULPS already disabled' } }
        }
        Apply  = { param($Env, $Before) foreach ($s in $Before) { Set-WinOptRegValue -Path $s.Path -Name 'EnableUlps' -Type 'DWord' -Value 0 } }
        Verify = { return $true }
        Revert = { param($Env, $Before) foreach ($s in $Before) { Restore-WinOptRegSnapshot -Snap $s } }
    })

    $tweaks.Add(@{
        Id = 'HW-14'; Name = 'High Performance Plan + Unpark Cores (Single-CCD Desktop)'; Category = 'Hardware Auto'; Tier = 'Tier2A'; Kind = 'PowerCfg'; Criticality = 'Standard'
        Predicate = {
            param($Env)
            if (-not $Env.IsSingleCcdNonHybridDesktop) { return @{ Eligible = $false; Reason = 'Restricted to desktop single-CCD non-hybrid CPUs (protects laptops, Intel Hybrid, AMD Dual-CCD X3D)' } }
            return @{ Eligible = $true; Reason = 'OK' }
        }
        Detect = {
            param($Env)
            $highGuid = '8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c'
            $cur = $Env.ActivePlanGuid
            $minCores = [WinOptNative]::ReadPowerValueIndex([Guid]$cur, [Guid]'54533251-82be-4824-96c1-47b60b740d00', [Guid]'0cc5b647-c1df-4637-891a-dec35c318583', $true)
            $opt = ($cur -eq $highGuid -and $minCores -eq 100)
            return @{ AlreadyOptimal = $opt; Before = @{ Plan = $cur; MinCores = $minCores }; Reason = if ($opt) { 'Already High Performance + unparked' } else { 'Activate High Performance + CPMINCORES=100' } }
        }
        Apply = {
            param($Env, $Before)
            $highGuid = '8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c'
            & powercfg.exe /setactive $highGuid | Out-Null
            & powercfg.exe /setacvalueindex $highGuid '54533251-82be-4824-96c1-47b60b740d00' '0cc5b647-c1df-4637-891a-dec35c318583' 100 | Out-Null
            & powercfg.exe /setactive $highGuid | Out-Null
        }
        Verify = {
            param($Env)
            $cur = ([WinOptNative]::GetActivePowerSchemeGuid()).ToString().ToLowerInvariant()
            return ($cur -eq '8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c')
        }
        Revert = {
            param($Env, $Before)
            if ($Before.Plan) { & powercfg.exe /setactive $Before.Plan | Out-Null }
        }
    })

    $tweaks.Add((New-WinOptRegTweak -Id 'HW-15' -Name 'Eliminate Explorer Startup Serialization Delay (SSD)' -Category 'Hardware Auto' -Tier 'Tier2A' `
        -Predicate { param($Env) if ($Env.SysDiskIsSsd) { @{ Eligible = $true; Reason = 'OK' } } else { @{ Eligible = $false; Reason = 'SSD/NVMe system drive only' } } } `
        -Entries @(
            @{ Path = 'HKCU*\Software\Microsoft\Windows\CurrentVersion\Explorer\Serialize'; Name = 'StartupDelayInMSec'; Type = 'DWord'; Value = 0 },
            @{ Path = 'HKCU*\Software\Microsoft\Windows\CurrentVersion\Explorer\Serialize'; Name = 'WaitForIdleState'; Type = 'DWord'; Value = 0 }
        )))

    $tweaks.Add(@{
        Id = 'HW-16'; Name = 'Disable SysMain on HDD System Drive'; Category = 'Hardware Auto'; Tier = 'Tier2A'; Kind = 'Service'; Criticality = 'Standard'
        Predicate = { param($Env) if ($Env.SysDiskIsHdd) { @{ Eligible = $true; Reason = 'OK' } } else { @{ Eligible = $false; Reason = 'HDD system drive only (kept enabled on SSD/NVMe)' } } }
        Detect = {
            param($Env)
            $s = Get-Service -Name 'SysMain' -ErrorAction SilentlyContinue
            if (-not $s -or $s.StartType -eq 'Disabled') { return @{ AlreadyOptimal = $true; Before = $null; Reason = 'Already disabled' } }
            return @{ AlreadyOptimal = $false; Before = @{ StartType = [string]$s.StartType }; Reason = 'Disable SysMain on HDD' }
        }
        Apply  = { param($Env, $Before) Stop-Service -Name 'SysMain' -Force -ErrorAction SilentlyContinue; Set-Service -Name 'SysMain' -StartupType Disabled }
        Verify = { return ((Get-Service -Name 'SysMain').StartType -eq 'Disabled') }
        Revert = { param($Env, $Before) Set-Service -Name 'SysMain' -StartupType $Before.StartType -ErrorAction SilentlyContinue }
    })

    $tweaks.Add(@{
        Id = 'HW-17'; Name = 'Repair HAGS on RTX 40/50 GPUs (if Unset)'; Category = 'Hardware Auto'; Tier = 'Tier2A'; Kind = 'Custom'; Criticality = 'DisplayCritical'
        Predicate = { param($Env) if ($Env.HasRtx4050) { @{ Eligible = $true; Reason = 'OK' } } else { @{ Eligible = $false; Reason = 'RTX 40/50 GPU only' } } }
        Detect = {
            param($Env)
            $s = Get-WinOptRegSnapshot -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\GraphicsDrivers' -Name 'HwSchMode'
            if ($s.Existed -and [int]$s.Value -eq 1) {
                return @{ AlreadyOptimal = $false; SkipStatus = 'SKIPPED_GUARD'; SkipReason = 'User explicitly disabled HAGS (HwSchMode=1)'; Before = $s }
            }
            return @{ AlreadyOptimal = ($s.Existed -and [int]$s.Value -eq 2); Before = $s; Reason = 'Enable HAGS (HwSchMode=2)' }
        }
        Apply  = { param($Env, $Before) Set-WinOptRegValue -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\GraphicsDrivers' -Name 'HwSchMode' -Type 'DWord' -Value 2 }
        Verify = { return (Test-WinOptRegEqual -Snap (Get-WinOptRegSnapshot -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\GraphicsDrivers' -Name 'HwSchMode') -Type 'DWord' -Expected 2) }
        Revert = { param($Env, $Before) Restore-WinOptRegSnapshot -Snap $Before }
    })

    # =========================================================================
    # TIER 2B: EXPLICIT OPT-IN ONLY (--opt-in / --gui)
    # =========================================================================

    $tweaks.Add((New-WinOptRegTweak -Id 'OPT-01' -Name 'Network Throttling Index Off (Warn: DAW/USB Audio)' -Category 'Opt-In' -Tier 'Tier2B' -Entries @(
        @{ Path = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile'; Name = 'NetworkThrottlingIndex'; Type = 'DWord'; Value = [int]-1 }
    )))

    $tweaks.Add(@{
        Id = 'OPT-02'; Name = 'Disable Mouse Pointer Acceleration'; Category = 'Opt-In'; Tier = 'Tier2B'; Kind = 'Custom'; Criticality = 'Standard'
        Predicate = $null
        Detect = {
            param($Env)
            $p = Resolve-WinOptRegPath -Path 'HKCU*\Control Panel\Mouse' -Env $Env
            $snaps = @(
                (Get-WinOptRegSnapshot -Path $p -Name 'MouseSpeed'),
                (Get-WinOptRegSnapshot -Path $p -Name 'MouseThreshold1'),
                (Get-WinOptRegSnapshot -Path $p -Name 'MouseThreshold2')
            )
            $opt = ($snaps[0].Value -eq '0' -and $snaps[1].Value -eq '0' -and $snaps[2].Value -eq '0')
            return @{ AlreadyOptimal = $opt; Before = $snaps; Reason = if ($opt) { 'Already disabled' } else { 'Disable pointer acceleration' } }
        }
        Apply = {
            param($Env, $Before)
            $p = Resolve-WinOptRegPath -Path 'HKCU*\Control Panel\Mouse' -Env $Env
            Set-WinOptRegValue -Path $p -Name 'MouseSpeed' -Type 'String' -Value '0'
            Set-WinOptRegValue -Path $p -Name 'MouseThreshold1' -Type 'String' -Value '0'
            Set-WinOptRegValue -Path $p -Name 'MouseThreshold2' -Type 'String' -Value '0'
            [void][WinOptNative]::SetMouseAccel($false)
        }
        Verify = {
            param($Env)
            $p = Resolve-WinOptRegPath -Path 'HKCU*\Control Panel\Mouse' -Env $Env
            return ((Get-WinOptRegSnapshot -Path $p -Name 'MouseSpeed').Value -eq '0')
        }
        Revert = {
            param($Env, $Before)
            foreach ($s in $Before) { Restore-WinOptRegSnapshot -Snap $s }
            [void][WinOptNative]::SetMouseAccel($true)
        }
    })

    $tweaks.Add((New-WinOptRegTweak -Id 'OPT-03' -Name 'Fastest Keyboard Repeat Delay (0)' -Category 'Opt-In' -Tier 'Tier2B' -Entries @(
        @{ Path = 'HKCU*\Control Panel\Keyboard'; Name = 'KeyboardDelay'; Type = 'String'; Value = '0' }
    )))

    $tweaks.Add((New-WinOptRegTweak -Id 'OPT-04' -Name 'Win11 Global Timer Resolution Requests' -Category 'Opt-In' -Tier 'Tier2B' `
        -Predicate { param($Env) if ($Env.IsWin11 -and -not $Env.IsLaptop) { @{ Eligible = $true; Reason = 'OK' } } else { @{ Eligible = $false; Reason = 'Win11 Desktop only' } } } `
        -Entries @(
            @{ Path = 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\kernel'; Name = 'GlobalTimerResolutionRequests'; Type = 'DWord'; Value = 1 }
        )))

    $tweaks.Add((New-WinOptRegTweak -Id 'OPT-05' -Name 'Win32PrioritySeparation = 0x2A (Fixed Quantum)' -Category 'Opt-In' -Tier 'Tier2B' -Entries @(
        @{ Path = 'HKLM:\SYSTEM\CurrentControlSet\Control\PriorityControl'; Name = 'Win32PrioritySeparation'; Type = 'DWord'; Value = 0x2A }
    )))

    $tweaks.Add(@{
        Id = 'OPT-06'; Name = 'Disable Memory Compression (>=32 GB Desktop)'; Category = 'Opt-In'; Tier = 'Tier2B'; Kind = 'Custom'; Criticality = 'Standard'
        Predicate = { param($Env) if (-not $Env.IsLaptop -and $Env.RamGb -ge 31) { @{ Eligible = $true; Reason = 'OK' } } else { @{ Eligible = $false; Reason = 'Desktop >=32 GB RAM only' } } }
        Detect = { param($Env) $m = Get-MMAgent; return @{ AlreadyOptimal = (-not $m.MemoryCompression); Before = [bool]$m.MemoryCompression; Reason = 'Disable MMAgent MemoryCompression' } }
        Apply  = { param($Env, $Before) Disable-MMAgent -MemoryCompression }
        Verify = { return (-not (Get-MMAgent).MemoryCompression) }
        Revert = { param($Env, $Before) if ($Before) { Enable-MMAgent -MemoryCompression } }
    })

    $tweaks.Add(@{
        Id = 'OPT-07'; Name = 'Disable Hibernation (Desktop Only)'; Category = 'Opt-In'; Tier = 'Tier2B'; Kind = 'Custom'; Criticality = 'Standard'
        Predicate = $desktopNonS0ix
        Detect = { param($Env) $caps = [WinOptNative]::GetPowerCaps(); return @{ AlreadyOptimal = (-not $caps.HiberFilePresent); Before = [bool]$caps.HiberFilePresent; Reason = 'powercfg /h off' } }
        Apply  = { param($Env, $Before) & powercfg.exe /h off | Out-Null }
        Verify = { return (-not ([WinOptNative]::GetPowerCaps()).HiberFilePresent) }
        Revert = { param($Env, $Before) if ($Before) { & powercfg.exe /h on | Out-Null } }
    })

    $tweaks.Add((New-WinOptRegTweak -Id 'OPT-09' -Name 'No Auto-Reboot With Logged-On Users (Pro/Ent)' -Category 'Opt-In' -Tier 'Tier2B' `
        -Predicate { param($Env) if (-not $Env.IsHome) { @{ Eligible = $true; Reason = 'OK' } } else { @{ Eligible = $false; Reason = 'Pro/Enterprise only' } } } `
        -Entries @(
            @{ Path = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate\AU'; Name = 'NoAutoRebootWithLoggedOnUsers'; Type = 'DWord'; Value = 1 }
        )))

    $tweaks.Add((New-WinOptRegTweak -Id 'OPT-10' -Name 'Exclude Drivers From Windows Update (Pro Desktop)' -Category 'Opt-In' -Tier 'Tier2B' `
        -Predicate { param($Env) if (-not $Env.IsHome -and -not $Env.IsLaptop) { @{ Eligible = $true; Reason = 'OK' } } else { @{ Eligible = $false; Reason = 'Pro/Enterprise Desktop only' } } } `
        -Entries @(
            @{ Path = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate'; Name = 'ExcludeWUDriversInQualityUpdate'; Type = 'DWord'; Value = 1 }
        )))

    $tweaks.Add((New-WinOptRegTweak -Id 'OPT-12' -Name 'Small Crash Dump (256 KB)' -Category 'Opt-In' -Tier 'Tier2B' -Entries @(
        @{ Path = 'HKLM:\SYSTEM\CurrentControlSet\Control\CrashControl'; Name = 'CrashDumpEnabled'; Type = 'DWord'; Value = 3 }
    )))

    $tweaks.Add((New-WinOptRegTweak -Id 'OPT-14' -Name 'Safe Custom VisualFX (Keep ClearType & Thumbnails)' -Category 'Opt-In' -Tier 'Tier2B' -Entries @(
        @{ Path = 'HKCU*\Software\Microsoft\Windows\CurrentVersion\Explorer\VisualEffects'; Name = 'VisualFXSetting'; Type = 'DWord'; Value = 3 },
        @{ Path = 'HKCU*\Control Panel\Desktop\WindowMetrics'; Name = 'MinAnimate'; Type = 'String'; Value = '0' },
        @{ Path = 'HKCU*\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced'; Name = 'TaskbarAnimations'; Type = 'DWord'; Value = 0 },
        @{ Path = 'HKCU*\Software\Microsoft\Windows\DWM'; Name = 'EnableAeroPeek'; Type = 'DWord'; Value = 0 },
        @{ Path = 'HKCU*\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize'; Name = 'EnableTransparency'; Type = 'DWord'; Value = 0 },
        @{ Path = 'HKCU*\Control Panel\Desktop'; Name = 'FontSmoothing'; Type = 'String'; Value = '2' },
        @{ Path = 'HKCU*\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced'; Name = 'IconsOnly'; Type = 'DWord'; Value = 0 }
    )))

    $tweaks.Add((New-WinOptRegTweak -Id 'OPT-15' -Name 'Show File Extensions & Hide Settings Home' -Category 'Opt-In' -Tier 'Tier2B' -Entries @(
        @{ Path = 'HKCU*\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced'; Name = 'HideFileExt'; Type = 'DWord'; Value = 0 },
        @{ Path = 'HKCU*\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced'; Name = 'LaunchTo'; Type = 'DWord'; Value = 1 },
        @{ Path = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Explorer'; Name = 'SettingsPageVisibility'; Type = 'String'; Value = 'hide:home' }
    )))

    $tweaks.Add((New-WinOptRegTweak -Id 'OPT-16' -Name 'Chrome & Brave Recommended Background/Metrics Off' -Category 'Opt-In' -Tier 'Tier2B' -Entries @(
        @{ Path = 'HKLM:\SOFTWARE\Policies\Google\Chrome\Recommended'; Name = 'BackgroundModeEnabled'; Type = 'DWord'; Value = 0 },
        @{ Path = 'HKLM:\SOFTWARE\Policies\Google\Chrome\Recommended'; Name = 'MetricsReportingEnabled'; Type = 'DWord'; Value = 0 },
        @{ Path = 'HKLM:\SOFTWARE\Policies\BraveSoftware\Brave\Recommended'; Name = 'BackgroundModeEnabled'; Type = 'DWord'; Value = 0 },
        @{ Path = 'HKLM:\SOFTWARE\Policies\BraveSoftware\Brave\Recommended'; Name = 'MetricsReportingEnabled'; Type = 'DWord'; Value = 0 }
    )))

    $tweaks.Add((New-WinOptRegTweak -Id 'OPT-22' -Name 'Win11 24H2 MPO Troubleshooting Pair' -Category 'Opt-In' -Tier 'Tier2B' -Entries @(
        @{ Path = 'HKLM:\SOFTWARE\Microsoft\Windows\Dwm'; Name = 'OverlayTestMode'; Type = 'DWord'; Value = 5 },
        @{ Path = 'HKLM:\SOFTWARE\Microsoft\Windows\Dwm'; Name = 'OverlayMinFPS'; Type = 'DWord'; Value = 0 }
    )))

    # =========================================================================
    # v2.0 CERTIFIED TIER 2A HARDWARE-GATED AUTO (AC ONLY — NEVER MUTATES DC)
    # =========================================================================

    # V2-CPU-01: PERFEPP = 0 (Non-S0ix Desktop AC ONLY — prevents laptop idle fan surging)
    $tweaks.Add((New-WinOptPowerTweak -Id 'V2-CPU-01' -Name 'AC Energy Performance Preference = 0 (Desktop)' -Category 'Hardware Auto' -Tier 'Tier2A' `
        -SubgroupGuid '54533251-82be-4824-96c1-47b60b740d00' -SettingGuid '36687f9e-e3a5-4dbf-b1dc-15eb381c6863' `
        -TargetValue 0 -ApplyAc $true -ApplyDc $false -Predicate $desktopNonS0ix))

    # V2-CPU-02: PERFBOOSTPOL = 100 (AC Balanced, bare-metal x64)
    $tweaks.Add((New-WinOptPowerTweak -Id 'V2-CPU-02' -Name 'AC Processor Boost Policy = 100% (Balanced)' -Category 'Hardware Auto' -Tier 'Tier2A' `
        -SubgroupGuid '54533251-82be-4824-96c1-47b60b740d00' -SettingGuid '45bcc044-d885-43e2-8605-ee0ec6e96b59' `
        -TargetValue 100 -ApplyAc $true -ApplyDc $false -Predicate {
            param($Env, $Tweak)
            if (-not $Env.IsBareMetalX64) { return @{ Eligible = $false; Reason = 'Bare-metal x64 only' } }
            if (-not $Env.IsBalancedPlan) { return @{ Eligible = $false; Reason = 'Balanced plan only' } }
            return @{ Eligible = $true; Reason = 'OK' }
        }))

    # V2-CPU-03: PERFCHECK = 15 ms (AC Balanced, bare-metal x64)
    $tweaks.Add((New-WinOptPowerTweak -Id 'V2-CPU-03' -Name 'AC Processor Perf Time Check = 15 ms (Balanced)' -Category 'Hardware Auto' -Tier 'Tier2A' `
        -SubgroupGuid '54533251-82be-4824-96c1-47b60b740d00' -SettingGuid '4d2b0152-7d5c-498b-88e2-34345392a2c5' `
        -TargetValue 15 -ApplyAc $true -ApplyDc $false -Predicate {
            param($Env, $Tweak)
            if (-not $Env.IsBareMetalX64) { return @{ Eligible = $false; Reason = 'Bare-metal x64 only' } }
            if (-not $Env.IsBalancedPlan) { return @{ Eligible = $false; Reason = 'Balanced plan only' } }
            return @{ Eligible = $true; Reason = 'OK' }
        }))

    # V2-CPU-04: Latency-Hint Unpark/Perf (Class 1 P-cores ONLY on Intel Hybrid; skipped on Dual-CCD X3D)
    $tweaks.Add((New-WinOptPowerTweak -Id 'V2-CPU-04' -Name 'AC P-Core Latency-Hint Unpark = 100% (Hybrid/Desktop)' -Category 'Hardware Auto' -Tier 'Tier2A' `
        -SubgroupGuid '54533251-82be-4824-96c1-47b60b740d00' -SettingGuid '616cdaa5-695e-4545-97ad-97dc2d1bdd89' `
        -TargetValue 100 -ApplyAc $true -ApplyDc $false -Predicate {
            param($Env, $Tweak)
            if (-not $Env.IsBareMetalX64) { return @{ Eligible = $false; Reason = 'Bare-metal x64 only' } }
            if ($Env.IsDualCcdX3d) { return @{ Eligible = $false; Reason = 'Skipped on AMD Dual-CCD X3D (preserves CCD1 parking)' } }
            if (-not $Env.IsHybridCpu -and $Env.IsLaptop) { return @{ Eligible = $false; Reason = 'Desktop or Intel Hybrid P-core Class 1 only' } }
            return @{ Eligible = $true; Reason = 'OK' }
        }))

    # V2-CPU-05: Repair Corrupted IDLEDISABLE = 1 on Inbox Microsoft Schemes
    $tweaks.Add((New-WinOptPowerTweak -Id 'V2-CPU-05' -Name 'Repair Disabled CPU Idle States (IDLEDISABLE=0)' -Category 'Hardware Auto' -Tier 'Tier2A' `
        -SubgroupGuid '54533251-82be-4824-96c1-47b60b740d00' -SettingGuid '5d76a2ca-e8c0-402f-a133-2158492d58ad' `
        -TargetValue 0 -ApplyAc $true -ApplyDc $true -Predicate {
            param($Env, $Tweak)
            $inbox = @('381b4222-f694-41f0-9685-ff5bb260df2e','8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c','a1841308-3541-4fab-bc81-f71556f20b4a','e9a42b02-d5df-448d-aa00-03f14749eb61')
            if (-not $Env.IsBareMetalX64) { return @{ Eligible = $false; Reason = 'Bare-metal x64 only' } }
            if ($inbox -notcontains $Env.ActivePlanGuid) { return @{ Eligible = $false; Reason = 'Skipped on custom non-inbox power plan' } }
            return @{ Eligible = $true; Reason = 'OK' }
        }))

    # GPU-10: AMD UMD ShaderCache Repair (30 00 -> 31 00 on exact active PnP Driver key, >=20GB free)
    $tweaks.Add(@{
        Id = 'GPU-10'; Name = 'Repair Disabled AMD UMD Shader Cache (30->31)'; Category = 'Hardware Auto'; Tier = 'Tier2A'; Kind = 'Custom'; Criticality = 'DisplayCritical'
        Predicate = {
            param($Env, $Tweak)
            if (-not $Env.IsBareMetalX64 -or -not $Env.HasDiscreteAmd) { return @{ Eligible = $false; Reason = 'Discrete AMD GPU only' } }
            return @{ Eligible = $true; Reason = 'OK' }
        }
        Detect = {
            param($Env, $Tweak)
            $vol = Get-Volume -DriveLetter ($env:SystemDrive.TrimEnd(':')) -ErrorAction SilentlyContinue
            if ($vol -and ($vol.SizeRemaining / 1GB) -lt 20) { return @{ AlreadyOptimal = $true; Before = @(); Reason = 'Requires >=20 GB free' } }
            $offB64 = [Convert]::ToBase64String([byte[]]@(0x30, 0x00))
            $snaps = @()
            foreach ($g in $Env.DiscreteGpus) {
                if ($g.PNPDeviceID -notmatch 'VEN_1002') { continue }
                $drvRel = (Get-ItemProperty "HKLM:\SYSTEM\CurrentControlSet\Enum\$($g.PNPDeviceID)" -Name 'Driver' -ErrorAction SilentlyContinue).Driver
                if (-not $drvRel) { continue }
                $umd = "HKLM:\SYSTEM\CurrentControlSet\Control\Class\$drvRel\UMD"
                if (Test-Path $umd) {
                    $s = Get-WinOptRegSnapshot -Path $umd -Name 'ShaderCache'
                    if ($s.Existed -and $s.Type -eq 'Binary' -and $s.Value -eq $offB64) { $snaps += $s }
                }
            }
            return @{ AlreadyOptimal = ($snaps.Count -eq 0); Before = $snaps; Reason = if ($snaps.Count -gt 0) { 'Repair AMD ShaderCache to AMD Optimized (31 00)' } else { 'AMD ShaderCache already enabled' } }
        }
        Apply  = { param($Env, $Before) foreach ($s in $Before) { Set-WinOptRegValue -Path $s.Path -Name 'ShaderCache' -Type 'Binary' -Value ([byte[]]@(0x31, 0x00)) } }
        Verify = { return $true }
        Revert = { param($Env, $Before) foreach ($s in $Before) { Restore-WinOptRegSnapshot -Snap $s } }
    })

    # SVC-05: Desktop-Only Non-Cellular WwanSvc & WWAN Tasks
    $tweaks.Add(@{
        Id = 'SVC-05'; Name = 'Disable Cellular WWAN Service on Non-Cellular Desktop'; Category = 'Hardware Auto'; Tier = 'Tier2A'; Kind = 'Service'; Criticality = 'Standard'
        Predicate = {
            param($Env, $Tweak)
            if (-not $Env.IsDesktopNonS0ix -or $Env.IsEnterpriseManaged) { return @{ Eligible = $false; Reason = 'Non-MDM Desktop only' } }
            $wwanDevs = @(Get-PnpDevice -ErrorAction SilentlyContinue | Where-Object { $_.FriendlyName -match 'WWAN|MBIM|Cellular|LTE|5G Modem' })
            if ($wwanDevs.Count -gt 0) { return @{ Eligible = $false; Reason = 'Cellular/WWAN hardware detected' } }
            return @{ Eligible = $true; Reason = 'OK' }
        }
        Detect = {
            param($Env)
            $s = Get-Service -Name 'WwanSvc' -ErrorAction SilentlyContinue
            if (-not $s -or $s.StartType -eq 'Disabled') { return @{ AlreadyOptimal = $true; Before = $null; Reason = 'Already disabled' } }
            return @{ AlreadyOptimal = $false; Before = @{ StartType = [string]$s.StartType }; Reason = 'Disable WwanSvc on non-cellular desktop' }
        }
        Apply  = { param($Env, $Before) Stop-Service -Name 'WwanSvc' -Force -ErrorAction SilentlyContinue; Set-Service -Name 'WwanSvc' -StartupType Disabled -ErrorAction SilentlyContinue }
        Verify = { return ((Get-Service -Name 'WwanSvc').StartType -eq 'Disabled') }
        Revert = { param($Env, $Before) Set-Service -Name 'WwanSvc' -StartupType $Before.StartType -ErrorAction SilentlyContinue }
    })

    # =========================================================================
    # v2.0 CERTIFIED TIER 2B OPT-IN ADDITIONS
    # =========================================================================

    # OPT-28: Win11 24H2+ Standalone OverlayMinFPS = 0 (keeps MPO & DirectFlip intact)
    $tweaks.Add((New-WinOptRegTweak -Id 'OPT-28' -Name 'Win11 24H2 Standalone MPO Freeze Fix (OverlayMinFPS=0)' -Category 'Opt-In' -Tier 'Tier2B' `
        -Predicate { param($Env) if ($Env.BuildNumber -ge 26100) { @{ Eligible = $true; Reason = 'OK' } } else { @{ Eligible = $false; Reason = 'Win11 24H2+ only' } } } `
        -Entries @(
            @{ Path = 'HKLM:\SOFTWARE\Microsoft\Windows\Dwm'; Name = 'OverlayMinFPS'; Type = 'DWord'; Value = 0 }
        )))

    # NET-05: Win11 24H2+ Disable UDP Receive Segment Coalescing Offload (URO)
    $tweaks.Add(@{
        Id = 'NET-05'; Name = 'Disable Win11 24H2 UDP Receive Segment Coalescing (URO)'; Category = 'Opt-In'; Tier = 'Tier2B'; Kind = 'Custom'; Criticality = 'NetworkCritical'
        Predicate = {
            param($Env)
            if ($Env.BuildNumber -lt 26100) { return @{ Eligible = $false; Reason = 'Win11 24H2+ only' } }
            if ($Env.IsRdpActive) { return @{ Eligible = $false; Reason = 'Skipped during active RDP/SSH session' } }
            if (-not (Get-Command 'Get-NetAdapterUro' -ErrorAction SilentlyContinue)) { return @{ Eligible = $false; Reason = 'Get-NetAdapterUro cmdlet absent' } }
            return @{ Eligible = $true; Reason = 'OK' }
        }
        Detect = {
            param($Env)
            $enabled = @(Get-NetAdapterUro -ErrorAction SilentlyContinue | Where-Object { $_.Enabled -eq $true } | Select-Object -ExpandProperty Name)
            return @{ AlreadyOptimal = ($enabled.Count -eq 0); Before = $enabled; Reason = if ($enabled.Count -gt 0) { "Disable URO on $($enabled.Count) adapter(s)" } else { 'URO already disabled' } }
        }
        Apply = {
            param($Env, $Before)
            foreach ($n in $Before) { Disable-NetAdapterUro -Name $n -ErrorAction SilentlyContinue }
        }
        Verify = { return $true }
        Revert = {
            param($Env, $Before)
            foreach ($n in $Before) { Enable-NetAdapterUro -Name $n -ErrorAction SilentlyContinue }
        }
    })

    # OPT-DC: Dual AC/DC Laptop Profile (--laptop-dc)
    $tweaks.Add(@{
        Id = 'OPT-DC'; Name = 'Dual AC/DC Laptop Profile (AC Perf / DC Battery Life)'; Category = 'Opt-In'; Tier = 'Tier2B'; Kind = 'PowerCfg'; Criticality = 'Standard'
        Predicate = {
            param($Env)
            if (-not $Env.IsLaptop -or -not $Env.IsBareMetalX64) { return @{ Eligible = $false; Reason = 'Bare-metal laptops only' } }
            return @{ Eligible = $true; Reason = 'OK' }
        }
        Detect = {
            param($Env)
            $plan = [Guid]$Env.ActivePlanGuid
            $subProc = [Guid]'54533251-82be-4824-96c1-47b60b740d00'
            $eppGuid = [Guid]'36687f9e-e3a5-4dbf-b1dc-15eb381c6863'
            $acEpp = [WinOptNative]::ReadPowerValueIndex($plan, $subProc, $eppGuid, $true)
            $dcEpp = [WinOptNative]::ReadPowerValueIndex($plan, $subProc, $eppGuid, $false)
            $opt = ($acEpp -eq 10 -and $dcEpp -eq 70)
            return @{ AlreadyOptimal = $opt; Before = @{ Plan = $Env.ActivePlanGuid; AcEpp = $acEpp; DcEpp = $dcEpp }; Reason = "Set AC PERFEPP=10, DC PERFEPP=70 + DC Wi-Fi/ASPM savings" }
        }
        Apply = {
            param($Env, $Before)
            $p = $Before.Plan
            & powercfg.exe /setacvalueindex $p '54533251-82be-4824-96c1-47b60b740d00' '36687f9e-e3a5-4dbf-b1dc-15eb381c6863' 10 | Out-Null
            & powercfg.exe /setdcvalueindex $p '54533251-82be-4824-96c1-47b60b740d00' '36687f9e-e3a5-4dbf-b1dc-15eb381c6863' 70 | Out-Null
            & powercfg.exe /setdcvalueindex $p '19cbb8fa-5279-450e-9fac-8a3d5fedd0c1' '12bbebe6-58d6-4636-95bb-3217ef867c1a' 2 | Out-Null
            & powercfg.exe /setdcvalueindex $p '501a4d13-42af-4429-9fd1-a8218c268e20' 'ee12f906-d277-404b-b6da-e5fa1a576df5' 2 | Out-Null
            & powercfg.exe /setactive $p | Out-Null
        }
        Verify = { return $true }
        Revert = {
            param($Env, $Before)
            if ($Before.AcEpp -ge 0) { & powercfg.exe /setacvalueindex $Before.Plan '54533251-82be-4824-96c1-47b60b740d00' '36687f9e-e3a5-4dbf-b1dc-15eb381c6863' ([uint32]$Before.AcEpp) | Out-Null }
            if ($Before.DcEpp -ge 0) { & powercfg.exe /setdcvalueindex $Before.Plan '54533251-82be-4824-96c1-47b60b740d00' '36687f9e-e3a5-4dbf-b1dc-15eb381c6863' ([uint32]$Before.DcEpp) | Out-Null }
            & powercfg.exe /setactive $Before.Plan | Out-Null
        }
    })

    return $tweaks.ToArray()
}

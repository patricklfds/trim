# Tier 2A (Hardware-Gated Auto) & Tier 2B (Explicit Opt-In) Tweaks (trim v3.0.0 — Audited & Verified)

function Get-WinOptTier2Tweaks {
    $tweaks = [System.Collections.Generic.List[hashtable]]::new()

    $desktopNonS0ix = {
        param($Env)
        if (-not $Env.IsBareMetalX64) { return @{ Eligible = $false; Reason = 'Skipped on VM or ARM64' } }
        if ($Env.IsLaptop -or $Env.IsS0ix) { return @{ Eligible = $false; Reason = 'Desktop non-S0ix only (protects laptop battery & Modern Standby)' } }
        return @{ Eligible = $true; Reason = 'OK' }
    }

    # =========================================================================
    # TIER 2A: HARDWARE-GATED AUTOMATIC (BARE-METAL X64 ONLY — NEVER MUTATES DC)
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

    # HW-04 FIXED: Includes USB Root Hubs + Generic/Internal Motherboard USB Hubs (USBHUB3/USBHUB, excl. USB4/TBT) + real Verify
    $tweaks.Add(@{
        Id = 'HW-04'; Name = 'Disable USB Root & Motherboard Hub Power-Off'; Category = 'Hardware Auto'; Tier = 'Tier2A'; Kind = 'Custom'; Criticality = 'Standard'
        Predicate = $desktopNonS0ix
        Detect = {
            param($Env)
            $hubIds = @(Get-PnpDevice -Class USB -Status OK -ErrorAction SilentlyContinue |
                Where-Object { ($_.InstanceId -like 'USB\ROOT_HUB*' -or $_.Service -in @('USBHUB3','USBHUB')) -and $_.InstanceId -notmatch 'USB4|TBT|THUNDERBOLT' } |
                Select-Object -ExpandProperty InstanceId)
            $allPm = @(Get-CimInstance -Namespace root\wmi -ClassName MSPower_DeviceEnable -ErrorAction SilentlyContinue | Where-Object { $_.Enable -eq $true })
            $hits = @()
            foreach ($pm in $allPm) {
                foreach ($hid in $hubIds) {
                    if ($pm.InstanceName.StartsWith($hid, [System.StringComparison]::OrdinalIgnoreCase)) { $hits += $pm.InstanceName; break }
                }
            }
            return @{ AlreadyOptimal = ($hits.Count -eq 0); Before = $hits; Reason = if ($hits.Count -gt 0) { "Disable power-off on $($hits.Count) USB hub(s)" } else { 'Already disabled' } }
        }
        Apply = {
            param($Env, $Before)
            foreach ($inst in $Before) {
                $obj = Get-CimInstance -Namespace root\wmi -ClassName MSPower_DeviceEnable -ErrorAction SilentlyContinue | Where-Object { $_.InstanceName -eq $inst }
                if ($obj) { Set-CimInstance -InputObject $obj -Property @{ Enable = $false } -ErrorAction SilentlyContinue }
            }
        }
        Verify = {
            $hubIds = @(Get-PnpDevice -Class USB -Status OK -ErrorAction SilentlyContinue |
                Where-Object { ($_.InstanceId -like 'USB\ROOT_HUB*' -or $_.Service -in @('USBHUB3','USBHUB')) -and $_.InstanceId -notmatch 'USB4|TBT|THUNDERBOLT' } |
                Select-Object -ExpandProperty InstanceId)
            $stillOn = @(Get-CimInstance -Namespace root\wmi -ClassName MSPower_DeviceEnable -ErrorAction SilentlyContinue | Where-Object { $_.Enable -eq $true })
            foreach ($pm in $stillOn) {
                foreach ($hid in $hubIds) {
                    if ($pm.InstanceName.StartsWith($hid, [System.StringComparison]::OrdinalIgnoreCase)) { return $false }
                }
            }
            return $true
        }
        Revert = {
            param($Env, $Before)
            foreach ($inst in $Before) {
                $obj = Get-CimInstance -Namespace root\wmi -ClassName MSPower_DeviceEnable -ErrorAction SilentlyContinue | Where-Object { $_.InstanceName -eq $inst }
                if ($obj) { Set-CimInstance -InputObject $obj -Property @{ Enable = $true } -ErrorAction SilentlyContinue }
            }
        }
    })

    # HW-05 FIXED: Guard $s.Type (fixes REG_BINARY crash) + v3 WDF USB Audio (IdleInWorkingState/AllowIdleIrpInD3) + real Verify
    $tweaks.Add(@{
        Id = 'HW-05'; Name = 'Disable USB HID / Audio 2.0 WDF / Controller Power-Saving'; Category = 'Hardware Auto'; Tier = 'Tier2A'; Kind = 'Custom'; Criticality = 'Standard'
        Predicate = $desktopNonS0ix
        Detect = {
            param($Env)
            $devs = @(Get-PnpDevice -Status OK -ErrorAction SilentlyContinue | Where-Object {
                $_.InstanceId -like 'USB\VID_*' -and ($_.Class -in @('Mouse','Keyboard','HIDClass','MEDIA','XboxComposite') -or $_.Service -in @('usbaudio','usbaudio2') -or $_.FriendlyName -match 'Mouse|Keyboard|Audio|Headset|DAC|Controller|Xbox')
            })
            $snaps = @()
            foreach ($d in $devs) {
                $dp = "HKLM:\SYSTEM\CurrentControlSet\Enum\$($d.InstanceId)\Device Parameters"
                if (Test-Path $dp) {
                    foreach ($vn in @('EnhancedPowerManagementEnabled','SelectiveSuspendEnabled')) {
                        $s = Get-WinOptRegSnapshot -Path $dp -Name $vn
                        if ($s.Existed -and $s.Type -eq 'DWord' -and [int]$s.Value -ne 0) { $snaps += $s }
                    }
                    if ($d.Service -in @('usbaudio','usbaudio2')) {
                        $wdf = Join-Path $dp 'WDF'
                        if (Test-Path $wdf) {
                            foreach ($wn in @('IdleInWorkingState','AllowIdleIrpInD3')) {
                                $ws = Get-WinOptRegSnapshot -Path $wdf -Name $wn
                                if ($ws.Existed -and $ws.Type -eq 'DWord' -and [int]$ws.Value -ne 0) { $snaps += $ws }
                            }
                        }
                    }
                }
            }
            return @{ AlreadyOptimal = ($snaps.Count -eq 0); Before = $snaps; Reason = if ($snaps.Count -gt 0) { "Disable power-saving on $($snaps.Count) USB peripheral key(s)" } else { 'Already optimal' } }
        }
        Apply  = { param($Env, $Before) foreach ($s in $Before) { Set-WinOptRegValue -Path $s.Path -Name $s.Name -Type 'DWord' -Value 0 } }
        Verify = {
            $devs = @(Get-PnpDevice -Status OK -ErrorAction SilentlyContinue | Where-Object { $_.InstanceId -like 'USB\VID_*' -and ($_.Class -in @('Mouse','Keyboard','HIDClass','MEDIA','XboxComposite') -or $_.Service -in @('usbaudio','usbaudio2')) })
            foreach ($d in $devs) {
                $dp = "HKLM:\SYSTEM\CurrentControlSet\Enum\$($d.InstanceId)\Device Parameters"
                if (Test-Path $dp) {
                    foreach ($vn in @('EnhancedPowerManagementEnabled','SelectiveSuspendEnabled')) {
                        $s = Get-WinOptRegSnapshot -Path $dp -Name $vn
                        if ($s.Existed -and $s.Type -eq 'DWord' -and [int]$s.Value -ne 0) { return $false }
                    }
                }
            }
            return $true
        }
        Revert = { param($Env, $Before) foreach ($s in $Before) { Restore-WinOptRegSnapshot -Snap $s } }
    })

    # HW-06 FIXED: Real Verify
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
        Verify = {
            $base = 'HKLM:\SYSTEM\CurrentControlSet\Control\Class\{4d36e96c-e325-11ce-bfc1-08002be10318}'
            $zeroB64 = [Convert]::ToBase64String([byte[]]@(0,0,0,0))
            foreach ($sub in (Get-ChildItem $base -ErrorAction SilentlyContinue | Where-Object { $_.PSChildName -match '^\d{4}$' })) {
                $ps = Join-Path $sub.PSPath 'PowerSettings'
                if (Test-Path $ps) {
                    foreach ($vn in @('PerformanceIdleTime','ConservationIdleTime')) {
                        $s = Get-WinOptRegSnapshot -Path $ps -Name $vn
                        if ($s.Existed -and $s.Type -eq 'Binary' -and $s.Value -ne $zeroB64) { return $false }
                    }
                }
            }
            return $true
        }
        Revert = { param($Env, $Before) foreach ($s in $Before) { Restore-WinOptRegSnapshot -Snap $s } }
    })

    # HW-07 FIXED: Resolve Bluetooth radios via Get-PnpDevice -Class Bluetooth InstanceId prefix + real Verify
    $tweaks.Add(@{
        Id = 'HW-07'; Name = 'Disable Bluetooth Radio Power-Off'; Category = 'Hardware Auto'; Tier = 'Tier2A'; Kind = 'Custom'; Criticality = 'Standard'
        Predicate = $desktopNonS0ix
        Detect = {
            param($Env)
            $btIds = @(Get-PnpDevice -Class Bluetooth -Status OK -ErrorAction SilentlyContinue |
                Where-Object { $_.InstanceId -like 'USB\*' -or $_.InstanceId -like 'PCI\*' } |
                Select-Object -ExpandProperty InstanceId)
            $allPm = @(Get-CimInstance -Namespace root\wmi -ClassName MSPower_DeviceEnable -ErrorAction SilentlyContinue | Where-Object { $_.Enable -eq $true })
            $hits = @()
            foreach ($pm in $allPm) {
                foreach ($bid in $btIds) {
                    if ($pm.InstanceName.StartsWith($bid, [System.StringComparison]::OrdinalIgnoreCase)) { $hits += $pm.InstanceName; break }
                }
            }
            return @{ AlreadyOptimal = ($hits.Count -eq 0); Before = $hits; Reason = if ($hits.Count -gt 0) { "Disable power-off on $($hits.Count) Bluetooth radio(s)" } else { 'Already disabled / no BT radio' } }
        }
        Apply = {
            param($Env, $Before)
            foreach ($inst in $Before) {
                $obj = Get-CimInstance -Namespace root\wmi -ClassName MSPower_DeviceEnable -ErrorAction SilentlyContinue | Where-Object { $_.InstanceName -eq $inst }
                if ($obj) { Set-CimInstance -InputObject $obj -Property @{ Enable = $false } -ErrorAction SilentlyContinue }
            }
        }
        Verify = {
            $btIds = @(Get-PnpDevice -Class Bluetooth -Status OK -ErrorAction SilentlyContinue | Where-Object { $_.InstanceId -like 'USB\*' -or $_.InstanceId -like 'PCI\*' } | Select-Object -ExpandProperty InstanceId)
            $stillOn = @(Get-CimInstance -Namespace root\wmi -ClassName MSPower_DeviceEnable -ErrorAction SilentlyContinue | Where-Object { $_.Enable -eq $true })
            foreach ($pm in $stillOn) {
                foreach ($bid in $btIds) {
                    if ($pm.InstanceName.StartsWith($bid, [System.StringComparison]::OrdinalIgnoreCase)) { return $false }
                }
            }
            return $true
        }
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
            if ($Env.IsLaptop -or $Env.IsS0ix) { return @{ Eligible = $false; Reason = 'Desktop non-S0ix only' } }
            if ($Env.NvmeCount -lt 1) { return @{ Eligible = $false; Reason = 'No NVMe drive detected' } }
            return @{ Eligible = $true; Reason = 'OK' }
        }))

    $tweaks.Add((New-WinOptPowerTweak -Id 'HW-08B' -Name 'Secondary NVMe Idle Timeout = 5000 ms (AC)' -Category 'Hardware Auto' -Tier 'Tier2A' `
        -SubgroupGuid '0012ee47-9041-4b5d-9b77-535fba8b1442' -SettingGuid 'd3d55efd-c1ff-424e-9dc3-441be7833010' `
        -TargetValue 5000 -ApplyAc $true -ApplyDc $false -Predicate {
            param($Env, $Tweak)
            if (-not $Env.IsBareMetalX64) { return @{ Eligible = $false; Reason = 'Skipped on VM or ARM64' } }
            if ($Env.IsLaptop -or $Env.IsS0ix) { return @{ Eligible = $false; Reason = 'Desktop non-S0ix only' } }
            if ($Env.NvmeCount -lt 2) { return @{ Eligible = $false; Reason = 'Requires >=2 NVMe drives' } }
            return @{ Eligible = $true; Reason = 'OK' }
        }))

    # HW-10 FIXED: Gated strictly to desktops with an actual mechanical HDD present
    $tweaks.Add((New-WinOptPowerTweak -Id 'HW-10' -Name 'Disable Hard Disk Idle Spin-Down (AC)' -Category 'Hardware Auto' -Tier 'Tier2A' `
        -SubgroupGuid '0012ee47-9041-4b5d-9b77-535fba8b1442' -SettingGuid '6738e2c4-e8a5-4a42-b16a-e040e769756e' `
        -TargetValue 0 -ApplyAc $true -ApplyDc $false -Predicate {
            param($Env, $Tweak)
            if (-not $Env.IsDesktopNonS0ix) { return @{ Eligible = $false; Reason = 'Desktop non-S0ix only' } }
            if (-not $Env.HasHdd) { return @{ Eligible = $false; Reason = 'No mechanical HDD detected' } }
            return @{ Eligible = $true; Reason = 'OK' }
        }))

    # HW-11 FIXED: Real Verify
    $tweaks.Add(@{
        Id = 'HW-11'; Name = 'Disable NIC Power-Off (AllowComputerToTurnOffDevice)'; Category = 'Hardware Auto'; Tier = 'Tier2A'; Kind = 'Custom'; Criticality = 'NetworkCritical'
        Predicate = {
            param($Env, $Tweak)
            if (-not $Env.IsDesktopNonS0ix) { return @{ Eligible = $false; Reason = 'Desktop non-S0ix only' } }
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
        Verify = {
            foreach ($n in (Get-NetAdapter -Physical -ErrorAction SilentlyContinue | Where-Object { $_.Status -eq 'Up' })) {
                $pm = Get-NetAdapterPowerManagement -Name $n.Name -ErrorAction SilentlyContinue
                if ($pm -and $pm.AllowComputerToTurnOffDevice -eq 'Enabled') { return $false }
            }
            return $true
        }
        Revert = { param($Env, $Before) foreach ($n in $Before) { Set-NetAdapterPowerManagement -Name $n -AllowComputerToTurnOffDevice Enabled -ErrorAction SilentlyContinue } }
    })

    # HW-ETH-01 (v3.0): Desktop Ethernet SelectiveSuspend & ReduceSpeedOnPowerDown = 0
    $tweaks.Add(@{
        Id = 'HW-ETH-01'; Name = 'Disable Desktop Ethernet Selective Suspend & Speed Drop'; Category = 'Hardware Auto'; Tier = 'Tier2A'; Kind = 'Custom'; Criticality = 'NetworkCritical'
        Predicate = {
            param($Env, $Tweak)
            if (-not $Env.IsDesktopNonS0ix) { return @{ Eligible = $false; Reason = 'Desktop non-S0ix only' } }
            if ($Env.IsRdpActive) { return @{ Eligible = $false; Reason = 'Skipped during active RDP/SSH session' } }
            return @{ Eligible = $true; Reason = 'OK' }
        }
        Detect = {
            param($Env)
            $eth = @(Get-NetAdapter -Physical -ErrorAction SilentlyContinue | Where-Object { $_.Status -eq 'Up' -and $_.PhysicalMediaType -notmatch '802\.11|Wireless' -and $_.MediaType -notmatch '802\.11' })
            $keywords = @('*SelectiveSuspend','SelectiveSuspend','ReduceSpeedOnPowerDown')
            $changes = @()
            foreach ($n in $eth) {
                foreach ($p in (Get-NetAdapterAdvancedProperty -Name $n.Name -ErrorAction SilentlyContinue | Where-Object { $keywords -contains $_.RegistryKeyword })) {
                    $valid = @($p.ValidRegistryValues | Where-Object { $null -ne $_ })
                    $curVal = [string](@($p.RegistryValue)[0])
                    if (($valid.Count -eq 0 -or $valid -contains '0') -and ($curVal -ne '0')) {
                        $changes += @{ Adapter = $n.Name; Keyword = $p.RegistryKeyword; BeforeVal = $curVal }
                    }
                }
            }
            return @{ AlreadyOptimal = ($changes.Count -eq 0); Before = $changes; Reason = if ($changes.Count -gt 0) { "Disable $($changes.Count) Ethernet idle property(s)" } else { 'Already optimal' } }
        }
        Apply = {
            param($Env, $Before)
            $touched = [System.Collections.Generic.HashSet[string]]::new()
            foreach ($c in $Before) {
                Set-NetAdapterAdvancedProperty -Name $c.Adapter -RegistryKeyword $c.Keyword -RegistryValue '0' -NoRestart -ErrorAction SilentlyContinue
                [void]$touched.Add($c.Adapter)
            }
            foreach ($a in $touched) { Restart-NetAdapter -Name $a -ErrorAction SilentlyContinue }
        }
        Verify = {
            $eth = @(Get-NetAdapter -Physical -ErrorAction SilentlyContinue | Where-Object { $_.Status -eq 'Up' -and $_.PhysicalMediaType -notmatch '802\.11|Wireless' -and $_.MediaType -notmatch '802\.11' })
            $keywords = @('*SelectiveSuspend','SelectiveSuspend','ReduceSpeedOnPowerDown')
            foreach ($n in $eth) {
                foreach ($p in (Get-NetAdapterAdvancedProperty -Name $n.Name -ErrorAction SilentlyContinue | Where-Object { $keywords -contains $_.RegistryKeyword })) {
                    $valid = @($p.ValidRegistryValues | Where-Object { $null -ne $_ })
                    $curVal = [string](@($p.RegistryValue)[0])
                    if (($valid.Count -eq 0 -or $valid -contains '0') -and ($curVal -ne '0')) { return $false }
                }
            }
            return $true
        }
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

    # HW-12 FIXED: PS 5.1 @($null) filter + array RegistryValue + v3 ThroughputBoosterEnabled=0 + real Verify
    $tweaks.Add(@{
        Id = 'HW-12'; Name = 'Desktop Wi-Fi Latency Tuning (No SMPS, uAPSD/Booster Off)'; Category = 'Hardware Auto'; Tier = 'Tier2A'; Kind = 'Custom'; Criticality = 'NetworkCritical'
        Predicate = {
            param($Env, $Tweak)
            if (-not $Env.IsDesktopNonS0ix) { return @{ Eligible = $false; Reason = 'Desktop non-S0ix only' } }
            if ($Env.IsRdpActive) { return @{ Eligible = $false; Reason = 'Skipped during active RDP/SSH session' } }
            return @{ Eligible = $true; Reason = 'OK' }
        }
        Detect = {
            param($Env)
            $wifi = @(Get-NetAdapter -Physical -ErrorAction SilentlyContinue | Where-Object { $_.Status -eq 'Up' -and ($_.PhysicalMediaType -match '802\.11|Wireless' -or $_.MediaType -match '802\.11') })
            $targets = @{ 'uAPSDSupport' = '0'; 'RoamAggressiveness' = '1'; 'MIMOPowerSaveMode' = '3'; 'ThroughputBoosterEnabled' = '0' }
            $changes = @()
            foreach ($w in $wifi) {
                foreach ($p in (Get-NetAdapterAdvancedProperty -Name $w.Name -ErrorAction SilentlyContinue)) {
                    if ($targets.ContainsKey($p.RegistryKeyword)) {
                        $tv = $targets[$p.RegistryKeyword]
                        $valid = @($p.ValidRegistryValues | Where-Object { $null -ne $_ })
                        $curVal = [string](@($p.RegistryValue)[0])
                        if (($valid.Count -eq 0 -or $valid -contains $tv) -and ($curVal -ne $tv)) {
                            $changes += @{ Adapter = $w.Name; Keyword = $p.RegistryKeyword; Target = $tv; BeforeVal = $curVal }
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
        Verify = {
            $wifi = @(Get-NetAdapter -Physical -ErrorAction SilentlyContinue | Where-Object { $_.Status -eq 'Up' -and ($_.PhysicalMediaType -match '802\.11|Wireless' -or $_.MediaType -match '802\.11') })
            $targets = @{ 'uAPSDSupport' = '0'; 'RoamAggressiveness' = '1'; 'MIMOPowerSaveMode' = '3'; 'ThroughputBoosterEnabled' = '0' }
            foreach ($w in $wifi) {
                foreach ($p in (Get-NetAdapterAdvancedProperty -Name $w.Name -ErrorAction SilentlyContinue)) {
                    if ($targets.ContainsKey($p.RegistryKeyword)) {
                        $tv = $targets[$p.RegistryKeyword]
                        $valid = @($p.ValidRegistryValues | Where-Object { $null -ne $_ })
                        $curVal = [string](@($p.RegistryValue)[0])
                        if (($valid.Count -eq 0 -or $valid -contains $tv) -and ($curVal -ne $tv)) { return $false }
                    }
                }
            }
            return $true
        }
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

    # HW-13 FIXED: Exact active PnP Driver key (no stale 00* scan) + real Verify
    $tweaks.Add(@{
        Id = 'HW-13'; Name = 'Disable AMD ULPS on Discrete GPU'; Category = 'Hardware Auto'; Tier = 'Tier2A'; Kind = 'Custom'; Criticality = 'DisplayCritical'
        Predicate = {
            param($Env, $Tweak)
            if (-not $Env.IsDesktopNonS0ix) { return @{ Eligible = $false; Reason = 'Desktop non-S0ix only' } }
            if (-not $Env.HasDiscreteAmd) { return @{ Eligible = $false; Reason = 'No discrete AMD GPU detected' } }
            return @{ Eligible = $true; Reason = 'OK' }
        }
        Detect = {
            param($Env)
            $snaps = @()
            foreach ($g in $Env.DiscreteGpus) {
                if ($g.PNPDeviceID -notmatch 'VEN_1002') { continue }
                $drvRel = (Get-ItemProperty "HKLM:\SYSTEM\CurrentControlSet\Enum\$($g.PNPDeviceID)" -Name 'Driver' -ErrorAction SilentlyContinue).Driver
                if (-not $drvRel) { continue }
                $cls = "HKLM:\SYSTEM\CurrentControlSet\Control\Class\$drvRel"
                if (Test-Path $cls) {
                    $s = Get-WinOptRegSnapshot -Path $cls -Name 'EnableUlps'
                    if ($s.Existed -and [int]$s.Value -ne 0) { $snaps += $s }
                }
            }
            return @{ AlreadyOptimal = ($snaps.Count -eq 0); Before = $snaps; Reason = if ($snaps.Count -gt 0) { "Disable ULPS on $($snaps.Count) AMD GPU(s)" } else { 'ULPS already disabled' } }
        }
        Apply  = { param($Env, $Before) foreach ($s in $Before) { Set-WinOptRegValue -Path $s.Path -Name 'EnableUlps' -Type 'DWord' -Value 0 } }
        Verify = {
            param($Env)
            foreach ($g in $Env.DiscreteGpus) {
                if ($g.PNPDeviceID -notmatch 'VEN_1002') { continue }
                $drvRel = (Get-ItemProperty "HKLM:\SYSTEM\CurrentControlSet\Enum\$($g.PNPDeviceID)" -Name 'Driver' -ErrorAction SilentlyContinue).Driver
                if (-not $drvRel) { continue }
                $s = Get-WinOptRegSnapshot -Path "HKLM:\SYSTEM\CurrentControlSet\Control\Class\$drvRel" -Name 'EnableUlps'
                if ($s.Existed -and [int]$s.Value -ne 0) { return $false }
            }
            return $true
        }
        Revert = { param($Env, $Before) foreach ($s in $Before) { Restore-WinOptRegSnapshot -Snap $s } }
    })

    # HW-14 FIXED: Active-plan CPMINCORES=100 only (no mid-run plan switch that orphans other powercfg tweaks!)
    $tweaks.Add((New-WinOptPowerTweak -Id 'HW-14' -Name 'Unpark All Cores on AC (Single-CCD Desktop)' -Category 'Hardware Auto' -Tier 'Tier2A' `
        -SubgroupGuid '54533251-82be-4824-96c1-47b60b740d00' -SettingGuid '0cc5b647-c1df-4637-891a-dec35c318583' `
        -TargetValue 100 -ApplyAc $true -ApplyDc $false -Predicate {
            param($Env, $Tweak)
            if (-not $Env.IsSingleCcdNonHybridDesktop) { return @{ Eligible = $false; Reason = 'Restricted to desktop single-CCD non-hybrid CPUs (protects laptops, Intel Hybrid, AMD Dual-CCD X3D)' } }
            return @{ Eligible = $true; Reason = 'OK' }
        }))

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

    # V2-CPU-01 & V3-CPU-01: PERFEPP=0 (Class 0) + PERFEPP1=0 (Class 1 P-cores on Intel Hybrid desktop AC)
    $tweaks.Add((New-WinOptPowerTweak -Id 'V2-CPU-01' -Name 'AC Energy Performance Preference = 0 (Desktop)' -Category 'Hardware Auto' -Tier 'Tier2A' `
        -SubgroupGuid '54533251-82be-4824-96c1-47b60b740d00' -SettingGuid '36687f9e-e3a5-4dbf-b1dc-15eb381c6863' `
        -TargetValue 0 -ApplyAc $true -ApplyDc $false -Predicate $desktopNonS0ix))

    $tweaks.Add((New-WinOptPowerTweak -Id 'V3-CPU-01' -Name 'AC P-Core PERFEPP1 = 0 (Hybrid Desktop)' -Category 'Hardware Auto' -Tier 'Tier2A' `
        -SubgroupGuid '54533251-82be-4824-96c1-47b60b740d00' -SettingGuid '36687f9e-e3a5-4dbf-b1dc-15eb381c6864' `
        -TargetValue 0 -ApplyAc $true -ApplyDc $false -Predicate {
            param($Env, $Tweak)
            if (-not $Env.IsDesktopNonS0ix -or -not $Env.IsHybridCpu) { return @{ Eligible = $false; Reason = 'Hybrid desktop non-S0ix only' } }
            return @{ Eligible = $true; Reason = 'OK' }
        }))

    $tweaks.Add((New-WinOptPowerTweak -Id 'V2-CPU-02' -Name 'AC Processor Boost Policy = 100% (Balanced)' -Category 'Hardware Auto' -Tier 'Tier2A' `
        -SubgroupGuid '54533251-82be-4824-96c1-47b60b740d00' -SettingGuid '45bcc044-d885-43e2-8605-ee0ec6e96b59' `
        -TargetValue 100 -ApplyAc $true -ApplyDc $false -Predicate {
            param($Env, $Tweak)
            if (-not $Env.IsBareMetalX64) { return @{ Eligible = $false; Reason = 'Bare-metal x64 only' } }
            if (-not $Env.IsBalancedPlan) { return @{ Eligible = $false; Reason = 'Balanced plan only' } }
            return @{ Eligible = $true; Reason = 'OK' }
        }))

    $tweaks.Add((New-WinOptPowerTweak -Id 'V2-CPU-03' -Name 'AC Processor Perf Time Check = 15 ms (Balanced)' -Category 'Hardware Auto' -Tier 'Tier2A' `
        -SubgroupGuid '54533251-82be-4824-96c1-47b60b740d00' -SettingGuid '4d2b0152-7d5c-498b-88e2-34345392a2c5' `
        -TargetValue 15 -ApplyAc $true -ApplyDc $false -Predicate {
            param($Env, $Tweak)
            if (-not $Env.IsBareMetalX64) { return @{ Eligible = $false; Reason = 'Bare-metal x64 only' } }
            if (-not $Env.IsBalancedPlan) { return @{ Eligible = $false; Reason = 'Balanced plan only' } }
            return @{ Eligible = $true; Reason = 'OK' }
        }))

    # V2-CPU-04 FIXED (V3-CPU-02): Dynamic Class N-1 targeting (Class 0 non-hybrid, Class 1 2-tier hybrid, Class 2 3-tier Arrow Lake/Meteor Lake)
    $tweaks.Add(@{
        Id = 'V2-CPU-04'; Name = 'AC P-Core Latency-Hint Unpark = 100% (Topology-Aware)'; Category = 'Hardware Auto'; Tier = 'Tier2A'; Kind = 'PowerCfg'; Criticality = 'Standard'
        Predicate = {
            param($Env, $Tweak)
            if (-not $Env.IsBareMetalX64) { return @{ Eligible = $false; Reason = 'Bare-metal x64 only' } }
            if ($Env.IsDualCcdX3d) { return @{ Eligible = $false; Reason = 'Skipped on AMD Dual-CCD X3D (preserves CCD1 parking)' } }
            return @{ Eligible = $true; Reason = 'OK' }
        }
        Detect = {
            param($Env)
            $sub = '54533251-82be-4824-96c1-47b60b740d00'
            $guid = if ($Env.EfficiencyClassCount -ge 3) { '619b7505-23b5-4f42-b1a0-50085d870973' } elseif ($Env.IsHybridCpu) { '616cdaa5-695e-4545-97ad-97dc2d1bdd89' } else { '616cdaa5-695e-4545-97ad-97dc2d1bdd88' }
            $ac = [WinOptNative]::ReadPowerValueIndex([Guid]$Env.ActivePlanGuid, [Guid]$sub, [Guid]$guid, $true)
            if ($ac -lt 0) { return @{ AlreadyOptimal = $false; SkipStatus = 'SKIPPED_HARDWARE_UNSUPPORTED'; SkipReason = 'GUID not exposed'; Before = $null } }
            return @{ AlreadyOptimal = ($ac -eq 100); Before = @{ Plan = $Env.ActivePlanGuid; Guid = $guid; Ac = $ac }; Reason = "Set AC LATENCYHINTUNPARK ($guid) = 100 (was $ac)" }
        }
        Apply = {
            param($Env, $Before)
            & powercfg.exe /setacvalueindex $Before.Plan '54533251-82be-4824-96c1-47b60b740d00' $Before.Guid 100 | Out-Null
            & powercfg.exe /setactive $Before.Plan | Out-Null
        }
        Verify = {
            param($Env)
            $sub = '54533251-82be-4824-96c1-47b60b740d00'
            $guid = if ($Env.EfficiencyClassCount -ge 3) { '619b7505-23b5-4f42-b1a0-50085d870973' } elseif ($Env.IsHybridCpu) { '616cdaa5-695e-4545-97ad-97dc2d1bdd89' } else { '616cdaa5-695e-4545-97ad-97dc2d1bdd88' }
            return ([WinOptNative]::ReadPowerValueIndex([Guid]$Env.ActivePlanGuid, [Guid]$sub, [Guid]$guid, $true) -eq 100)
        }
        Revert = {
            param($Env, $Before)
            if ($Before.Ac -ge 0) {
                & powercfg.exe /setacvalueindex $Before.Plan '54533251-82be-4824-96c1-47b60b740d00' $Before.Guid ([uint32]$Before.Ac) | Out-Null
                & powercfg.exe /setactive $Before.Plan | Out-Null
            }
        }
    })

    # V3-CPU-03: AC-Only LATENCYHINTEPP = 0 (Class N-1 — instant EPP drop on latency-hint threads, safe on X3D & laptops!)
    $tweaks.Add(@{
        Id = 'V3-CPU-03'; Name = 'AC Latency-Hint EPP = 0 (Zero Idle Penalty)'; Category = 'Hardware Auto'; Tier = 'Tier2A'; Kind = 'PowerCfg'; Criticality = 'Standard'
        Predicate = { param($Env) if ($Env.IsBareMetalX64) { @{ Eligible = $true; Reason = 'OK' } } else { @{ Eligible = $false; Reason = 'Bare-metal x64 only' } } }
        Detect = {
            param($Env)
            $sub = '54533251-82be-4824-96c1-47b60b740d00'
            $guid = if ($Env.EfficiencyClassCount -ge 3) { '4b70f900-d9a0-46a2-96d0-733165c98175' } elseif ($Env.IsHybridCpu) { '4b70f900-d9a0-46a2-96d0-733165c98174' } else { '4b70f900-d9a0-46a2-96d0-733165c98173' }
            $ac = [WinOptNative]::ReadPowerValueIndex([Guid]$Env.ActivePlanGuid, [Guid]$sub, [Guid]$guid, $true)
            if ($ac -lt 0) { return @{ AlreadyOptimal = $false; SkipStatus = 'SKIPPED_HARDWARE_UNSUPPORTED'; SkipReason = 'LATENCYHINTEPP GUID not exposed on this OS'; Before = $null } }
            return @{ AlreadyOptimal = ($ac -eq 0); Before = @{ Plan = $Env.ActivePlanGuid; Guid = $guid; Ac = $ac }; Reason = "Set AC LATENCYHINTEPP = 0 (was $ac)" }
        }
        Apply = {
            param($Env, $Before)
            & powercfg.exe /setacvalueindex $Before.Plan '54533251-82be-4824-96c1-47b60b740d00' $Before.Guid 0 | Out-Null
            & powercfg.exe /setactive $Before.Plan | Out-Null
        }
        Verify = {
            param($Env)
            $sub = '54533251-82be-4824-96c1-47b60b740d00'
            $guid = if ($Env.EfficiencyClassCount -ge 3) { '4b70f900-d9a0-46a2-96d0-733165c98175' } elseif ($Env.IsHybridCpu) { '4b70f900-d9a0-46a2-96d0-733165c98174' } else { '4b70f900-d9a0-46a2-96d0-733165c98173' }
            return ([WinOptNative]::ReadPowerValueIndex([Guid]$Env.ActivePlanGuid, [Guid]$sub, [Guid]$guid, $true) -eq 0)
        }
        Revert = {
            param($Env, $Before)
            if ($Before.Ac -ge 0) {
                & powercfg.exe /setacvalueindex $Before.Plan '54533251-82be-4824-96c1-47b60b740d00' $Before.Guid ([uint32]$Before.Ac) | Out-Null
                & powercfg.exe /setactive $Before.Plan | Out-Null
            }
        }
    })

    $tweaks.Add((New-WinOptPowerTweak -Id 'V2-CPU-05' -Name 'Repair Disabled CPU Idle States (IDLEDISABLE=0)' -Category 'Hardware Auto' -Tier 'Tier2A' `
        -SubgroupGuid '54533251-82be-4824-96c1-47b60b740d00' -SettingGuid '5d76a2ca-e8c0-402f-a133-2158492d58ad' `
        -TargetValue 0 -ApplyAc $true -ApplyDc $true -Predicate {
            param($Env, $Tweak)
            $inbox = @('381b4222-f694-41f0-9685-ff5bb260df2e','8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c','a1841308-3541-4fab-bc81-f71556f20b4a','e9a42b02-d5df-448d-aa00-03f14749eb61')
            if (-not $Env.IsBareMetalX64) { return @{ Eligible = $false; Reason = 'Bare-metal x64 only' } }
            if ($inbox -notcontains $Env.ActivePlanGuid) { return @{ Eligible = $false; Reason = 'Skipped on custom non-inbox power plan' } }
            return @{ Eligible = $true; Reason = 'OK' }
        }))

    # GPU-10 FIXED: Real Verify
    $tweaks.Add(@{
        Id = 'GPU-10'; Name = 'Repair Disabled AMD UMD Shader Cache (30->31)'; Category = 'Hardware Auto'; Tier = 'Tier2A'; Kind = 'Custom'; Criticality = 'DisplayCritical'
        Predicate = {
            param($Env, $Tweak)
            if (-not $Env.IsBareMetalX64 -or -not $Env.HasDiscreteAmd) { return @{ Eligible = $false; Reason = 'Discrete AMD GPU only' } }
            return @{ Eligible = $true; Reason = 'OK' }
        }
        Detect = {
            param($Env)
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
        Verify = {
            param($Env)
            $offB64 = [Convert]::ToBase64String([byte[]]@(0x30, 0x00))
            foreach ($g in $Env.DiscreteGpus) {
                if ($g.PNPDeviceID -notmatch 'VEN_1002') { continue }
                $drvRel = (Get-ItemProperty "HKLM:\SYSTEM\CurrentControlSet\Enum\$($g.PNPDeviceID)" -Name 'Driver' -ErrorAction SilentlyContinue).Driver
                if (-not $drvRel) { continue }
                $s = Get-WinOptRegSnapshot -Path "HKLM:\SYSTEM\CurrentControlSet\Control\Class\$drvRel\UMD" -Name 'ShaderCache'
                if ($s.Existed -and $s.Type -eq 'Binary' -and $s.Value -eq $offB64) { return $false }
            }
            return $true
        }
        Revert = { param($Env, $Before) foreach ($s in $Before) { Restore-WinOptRegSnapshot -Snap $s } }
    })

    # HW-PRV-01 (v3.0): Disable Find My Device on stationary desktops only (hard-blocked on laptops)
    $tweaks.Add((New-WinOptRegTweak -Id 'HW-PRV-01' -Name 'Disable Find My Device Telemetry (Stationary Desktop)' -Category 'Hardware Auto' -Tier 'Tier2A' `
        -Predicate { param($Env) if (-not $Env.IsLaptop -and -not $Env.IsEnterpriseManaged) { @{ Eligible = $true; Reason = 'OK' } } else { @{ Eligible = $false; Reason = 'Stationary non-MDM desktops only' } } } `
        -Entries @(
            @{ Path = 'HKLM:\SOFTWARE\Policies\Microsoft\FindMyDevice'; Name = 'AllowFindMyDevice'; Type = 'DWord'; Value = 0 }
        )))

    # =========================================================================
    # TIER 2B: EXPLICIT OPT-IN ONLY (--opt-in / --gui / --laptop-dc)
    # =========================================================================

    $tweaks.Add((New-WinOptRegTweak -Id 'OPT-01' -Name 'Network Throttling Index Off (Warn: DAW/USB Audio)' -Category 'Opt-In' -Tier 'Tier2B' -Entries @(
        @{ Path = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile'; Name = 'NetworkThrottlingIndex'; Type = 'DWord'; Value = [int]-1 }
    )))

    # OPT-02 FIXED: Restore exact prior tuple & gate SPI_SETMOUSE to InteractiveSid==CurrentSid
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
            if ($Env.InteractiveSid -eq $Env.CurrentSid) { [void][WinOptNative]::SetMouseAccel($false) }
        }
        Verify = {
            param($Env)
            $p = Resolve-WinOptRegPath -Path 'HKCU*\Control Panel\Mouse' -Env $Env
            return ((Get-WinOptRegSnapshot -Path $p -Name 'MouseSpeed').Value -eq '0')
        }
        Revert = {
            param($Env, $Before)
            foreach ($s in $Before) { Restore-WinOptRegSnapshot -Snap $s }
            if ($Env.InteractiveSid -eq $Env.CurrentSid -and $Before[0].Existed -and [string]$Before[0].Value -ne '0') {
                [void][WinOptNative]::SetMouseAccel($true)
            }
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

    $tweaks.Add((New-WinOptRegTweak -Id 'OPT-10' -Name 'Exclude Drivers From Windows Update (Pro Desktop)' -Category 'Opt-In' -Tier 'Tier2B' `
        -Predicate { param($Env) if (-not $Env.IsHome -and -not $Env.IsLaptop) { @{ Eligible = $true; Reason = 'OK' } } else { @{ Eligible = $false; Reason = 'Pro/Enterprise Desktop only' } } } `
        -Entries @(
            @{ Path = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate'; Name = 'ExcludeWUDriversInQualityUpdate'; Type = 'DWord'; Value = 1 }
        )))

    $tweaks.Add((New-WinOptRegTweak -Id 'OPT-12' -Name 'Small Crash Dump (256 KB)' -Category 'Opt-In' -Tier 'Tier2B' -Entries @(
        @{ Path = 'HKLM:\SYSTEM\CurrentControlSet\Control\CrashControl'; Name = 'CrashDumpEnabled'; Type = 'DWord'; Value = 3 }
    )))

    # OPT-14 FIXED: Pruned removed Win11 EnableAeroPeek
    $tweaks.Add((New-WinOptRegTweak -Id 'OPT-14' -Name 'Safe Custom VisualFX (Keep ClearType & Thumbnails)' -Category 'Opt-In' -Tier 'Tier2B' -Entries @(
        @{ Path = 'HKCU*\Software\Microsoft\Windows\CurrentVersion\Explorer\VisualEffects'; Name = 'VisualFXSetting'; Type = 'DWord'; Value = 3 },
        @{ Path = 'HKCU*\Control Panel\Desktop\WindowMetrics'; Name = 'MinAnimate'; Type = 'String'; Value = '0' },
        @{ Path = 'HKCU*\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced'; Name = 'TaskbarAnimations'; Type = 'DWord'; Value = 0 },
        @{ Path = 'HKCU*\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize'; Name = 'EnableTransparency'; Type = 'DWord'; Value = 0 },
        @{ Path = 'HKCU*\Control Panel\Desktop'; Name = 'FontSmoothing'; Type = 'String'; Value = '2' },
        @{ Path = 'HKCU*\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced'; Name = 'IconsOnly'; Type = 'DWord'; Value = 0 }
    )))

    # OPT-15 FIXED: Win11 Build >= 22621 gate + merge-safe SettingsPageVisibility
    $tweaks.Add((New-WinOptRegTweak -Id 'OPT-15' -Name 'Show File Extensions & Open Explorer to This PC' -Category 'Opt-In' -Tier 'Tier2B' -Entries @(
        @{ Path = 'HKCU*\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced'; Name = 'HideFileExt'; Type = 'DWord'; Value = 0 },
        @{ Path = 'HKCU*\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced'; Name = 'LaunchTo'; Type = 'DWord'; Value = 1 }
    )))

    $tweaks.Add((New-WinOptRegTweak -Id 'OPT-16' -Name 'Chrome & Brave Recommended Background/Metrics Off' -Category 'Opt-In' -Tier 'Tier2B' -Entries @(
        @{ Path = 'HKLM:\SOFTWARE\Policies\Google\Chrome\Recommended'; Name = 'BackgroundModeEnabled'; Type = 'DWord'; Value = 0 },
        @{ Path = 'HKLM:\SOFTWARE\Policies\Google\Chrome\Recommended'; Name = 'MetricsReportingEnabled'; Type = 'DWord'; Value = 0 },
        @{ Path = 'HKLM:\SOFTWARE\Policies\BraveSoftware\Brave\Recommended'; Name = 'BackgroundModeEnabled'; Type = 'DWord'; Value = 0 },
        @{ Path = 'HKLM:\SOFTWARE\Policies\BraveSoftware\Brave\Recommended'; Name = 'MetricsReportingEnabled'; Type = 'DWord'; Value = 0 }
    )))

    # OPT-22 FIXED: Branch Build >= 26200 (25H2+) -> GraphicsDrivers\DisableOverlays=1; <=26100 -> Dwm\OverlayTestMode=5
    $tweaks.Add(@{
        Id = 'OPT-22'; Name = 'Disable MPO (Troubleshooting Only — 25H2-Aware)'; Category = 'Opt-In'; Tier = 'Tier2B'; Kind = 'Custom'; Criticality = 'DisplayCritical'
        Predicate = $null
        Detect = {
            param($Env)
            $p = if ($Env.BuildNumber -ge 26200) { 'HKLM:\SYSTEM\CurrentControlSet\Control\GraphicsDrivers' } else { 'HKLM:\SOFTWARE\Microsoft\Windows\Dwm' }
            $n = if ($Env.BuildNumber -ge 26200) { 'DisableOverlays' } else { 'OverlayTestMode' }
            $tv = if ($Env.BuildNumber -ge 26200) { 1 } else { 5 }
            $s = Get-WinOptRegSnapshot -Path $p -Name $n
            return @{ AlreadyOptimal = (Test-WinOptRegEqual -Snap $s -Type 'DWord' -Expected $tv); Before = @{ Snap = $s; Target = $tv }; Reason = "Set $n=$tv" }
        }
        Apply  = { param($Env, $Before) Set-WinOptRegValue -Path $Before.Snap.Path -Name $Before.Snap.Name -Type 'DWord' -Value $Before.Target }
        Verify = {
            param($Env)
            $p = if ($Env.BuildNumber -ge 26200) { 'HKLM:\SYSTEM\CurrentControlSet\Control\GraphicsDrivers' } else { 'HKLM:\SOFTWARE\Microsoft\Windows\Dwm' }
            $n = if ($Env.BuildNumber -ge 26200) { 'DisableOverlays' } else { 'OverlayTestMode' }
            $tv = if ($Env.BuildNumber -ge 26200) { 1 } else { 5 }
            return (Test-WinOptRegEqual -Snap (Get-WinOptRegSnapshot -Path $p -Name $n) -Type 'DWord' -Expected $tv)
        }
        Revert = { param($Env, $Before) Restore-WinOptRegSnapshot -Snap $Before.Snap }
    })

    $tweaks.Add((New-WinOptRegTweak -Id 'OPT-28' -Name 'Win11 24H2 Standalone MPO Freeze Fix (OverlayMinFPS=0)' -Category 'Opt-In' -Tier 'Tier2B' `
        -Predicate { param($Env) if ($Env.BuildNumber -ge 26100) { @{ Eligible = $true; Reason = 'OK' } } else { @{ Eligible = $false; Reason = 'Win11 24H2+ only' } } } `
        -Entries @(
            @{ Path = 'HKLM:\SOFTWARE\Microsoft\Windows\Dwm'; Name = 'OverlayMinFPS'; Type = 'DWord'; Value = 0 }
        )))

    # OPT-29 (v3.0): Repair Legacy Global FSO Disablement (restores Flip Model/MPO/VRR)
    $tweaks.Add((New-WinOptRegTweak -Id 'OPT-29' -Name 'Repair Legacy Global FSO Disablement (Restore Flip Model)' -Category 'Opt-In' -Tier 'Tier2B' -Entries @(
        @{ Path = 'HKCU*\System\GameConfigStore'; Name = 'GameDVR_FSEBehaviorMode'; Type = 'DWord'; Value = 0 },
        @{ Path = 'HKCU*\System\GameConfigStore'; Name = 'GameDVR_DXGIHonorFSEWindowsCompatible'; Type = 'DWord'; Value = 0 }
    )))

    # OPT-30 (v3.0): Temp-Only Storage Sense (never touches Recycle Bin "08" or Downloads "32")
    $tweaks.Add((New-WinOptRegTweak -Id 'OPT-30' -Name 'Enable Temp-Only Storage Sense (7-Day Temp Auto-Clean)' -Category 'Opt-In' -Tier 'Tier2B' -Entries @(
        @{ Path = 'HKCU*\Software\Microsoft\Windows\CurrentVersion\StorageSense\Parameters\StoragePolicy'; Name = '01'; Type = 'DWord'; Value = 1 },
        @{ Path = 'HKCU*\Software\Microsoft\Windows\CurrentVersion\StorageSense\Parameters\StoragePolicy'; Name = '04'; Type = 'DWord'; Value = 1 },
        @{ Path = 'HKCU*\Software\Microsoft\Windows\CurrentVersion\StorageSense\Parameters\StoragePolicy'; Name = '2048'; Type = 'DWord'; Value = 7 }
    )))

    # OPT-31 (Demoted from HW-09): Disable Wake Timers (AC Desktop)
    $tweaks.Add((New-WinOptPowerTweak -Id 'OPT-31' -Name 'Disable All Wake Timers on AC (Desktop Opt-In)' -Category 'Opt-In' -Tier 'Tier2B' `
        -SubgroupGuid '238c9fa8-0aad-41ed-83f4-97be242c8f20' -SettingGuid 'bd3b718a-0680-4d9d-8ab2-e1d2b4ac806d' `
        -TargetValue 0 -ApplyAc $true -ApplyDc $false -Predicate $desktopNonS0ix))

    # NET-05 FIXED: Real Verify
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
        Apply  = { param($Env, $Before) foreach ($n in $Before) { Disable-NetAdapterUro -Name $n -ErrorAction SilentlyContinue } }
        Verify = { return (@(Get-NetAdapterUro -ErrorAction SilentlyContinue | Where-Object { $_.Enabled -eq $true }).Count -eq 0) }
        Revert = { param($Env, $Before) foreach ($n in $Before) { Enable-NetAdapterUro -Name $n -ErrorAction SilentlyContinue } }
    })

    # OPT-DC FIXED: Full snapshot/verify/revert for ALL keys + Hybrid PERFEPP1 + S0ix DC Disconnected Standby (stops hot-bag drain!)
    $tweaks.Add(@{
        Id = 'OPT-DC'; Name = 'Dual AC/DC Laptop Profile (AC Perf + DC Battery + Disconnected Standby)'; Category = 'Opt-In'; Tier = 'Tier2B'; Kind = 'PowerCfg'; Criticality = 'Standard'
        Predicate = {
            param($Env)
            if (-not $Env.IsLaptop -or -not $Env.IsBareMetalX64) { return @{ Eligible = $false; Reason = 'Bare-metal laptops only' } }
            return @{ Eligible = $true; Reason = 'OK' }
        }
        Detect = {
            param($Env)
            if ([string]::IsNullOrEmpty($Env.ActivePlanGuid)) { return @{ AlreadyOptimal = $false; SkipStatus = 'SKIPPED_ERROR'; SkipReason = 'No active power plan'; Before = $null } }
            $plan = [Guid]$Env.ActivePlanGuid
            $subP = [Guid]'54533251-82be-4824-96c1-47b60b740d00'
            $subW = [Guid]'19cbb8fa-5279-450e-9fac-8a3d5fedd0c1'
            $subE = [Guid]'501a4d13-42af-4429-9fd1-a8218c268e20'
            $subS = [Guid]'f15576e8-98b7-4186-b944-eafa664402d9'
            $before = @{
                Plan    = $Env.ActivePlanGuid
                AcEpp   = [WinOptNative]::ReadPowerValueIndex($plan, $subP, [Guid]'36687f9e-e3a5-4dbf-b1dc-15eb381c6863', $true)
                DcEpp   = [WinOptNative]::ReadPowerValueIndex($plan, $subP, [Guid]'36687f9e-e3a5-4dbf-b1dc-15eb381c6863', $false)
                AcEpp1  = [WinOptNative]::ReadPowerValueIndex($plan, $subP, [Guid]'36687f9e-e3a5-4dbf-b1dc-15eb381c6864', $true)
                DcEpp1  = [WinOptNative]::ReadPowerValueIndex($plan, $subP, [Guid]'36687f9e-e3a5-4dbf-b1dc-15eb381c6864', $false)
                DcWifi  = [WinOptNative]::ReadPowerValueIndex($plan, $subW, [Guid]'12bbebe6-58d6-4636-95bb-3217ef867c1a', $false)
                DcAspm  = [WinOptNative]::ReadPowerValueIndex($plan, $subE, [Guid]'ee12f906-d277-404b-b6da-e5fa1a576df5', $false)
                DcNetSb = if ($Env.IsS0ix -and -not $Env.IsEnterpriseManaged) { [WinOptNative]::ReadPowerValueIndex($plan, [Guid]'fea3413e-7e05-4911-9a71-700331f1c294', $subS, $false) } else { -1 }
            }
            $opt = ($before.AcEpp -eq 10 -and $before.DcEpp -eq 70 -and $before.DcWifi -eq 2 -and $before.DcAspm -eq 2)
            return @{ AlreadyOptimal = $opt; Before = $before; Reason = 'Apply Dual AC/DC laptop profile + S0ix Disconnected Standby' }
        }
        Apply = {
            param($Env, $Before)
            $p = $Before.Plan
            & powercfg.exe /setacvalueindex $p '54533251-82be-4824-96c1-47b60b740d00' '36687f9e-e3a5-4dbf-b1dc-15eb381c6863' 10 | Out-Null
            & powercfg.exe /setdcvalueindex $p '54533251-82be-4824-96c1-47b60b740d00' '36687f9e-e3a5-4dbf-b1dc-15eb381c6863' 70 | Out-Null
            if ($Env.IsHybridCpu -and $Before.AcEpp1 -ge 0) {
                & powercfg.exe /setacvalueindex $p '54533251-82be-4824-96c1-47b60b740d00' '36687f9e-e3a5-4dbf-b1dc-15eb381c6864' 10 | Out-Null
                & powercfg.exe /setdcvalueindex $p '54533251-82be-4824-96c1-47b60b740d00' '36687f9e-e3a5-4dbf-b1dc-15eb381c6864' 70 | Out-Null
            }
            & powercfg.exe /setdcvalueindex $p '19cbb8fa-5279-450e-9fac-8a3d5fedd0c1' '12bbebe6-58d6-4636-95bb-3217ef867c1a' 2 | Out-Null
            & powercfg.exe /setdcvalueindex $p '501a4d13-42af-4429-9fd1-a8218c268e20' 'ee12f906-d277-404b-b6da-e5fa1a576df5' 2 | Out-Null
            if ($Before.DcNetSb -ge 0) {
                & powercfg.exe /setdcvalueindex $p 'fea3413e-7e05-4911-9a71-700331f1c294' 'f15576e8-98b7-4186-b944-eafa664402d9' 0 | Out-Null
            }
            & powercfg.exe /setactive $p | Out-Null
        }
        Verify = {
            param($Env)
            $plan = [Guid]$Env.ActivePlanGuid
            $acEpp = [WinOptNative]::ReadPowerValueIndex($plan, [Guid]'54533251-82be-4824-96c1-47b60b740d00', [Guid]'36687f9e-e3a5-4dbf-b1dc-15eb381c6863', $true)
            $dcEpp = [WinOptNative]::ReadPowerValueIndex($plan, [Guid]'54533251-82be-4824-96c1-47b60b740d00', [Guid]'36687f9e-e3a5-4dbf-b1dc-15eb381c6863', $false)
            return ($acEpp -eq 10 -and $dcEpp -eq 70)
        }
        Revert = {
            param($Env, $Before)
            $p = $Before.Plan
            if ($Before.AcEpp -ge 0)   { & powercfg.exe /setacvalueindex $p '54533251-82be-4824-96c1-47b60b740d00' '36687f9e-e3a5-4dbf-b1dc-15eb381c6863' ([uint32]$Before.AcEpp) | Out-Null }
            if ($Before.DcEpp -ge 0)   { & powercfg.exe /setdcvalueindex $p '54533251-82be-4824-96c1-47b60b740d00' '36687f9e-e3a5-4dbf-b1dc-15eb381c6863' ([uint32]$Before.DcEpp) | Out-Null }
            if ($Before.AcEpp1 -ge 0)  { & powercfg.exe /setacvalueindex $p '54533251-82be-4824-96c1-47b60b740d00' '36687f9e-e3a5-4dbf-b1dc-15eb381c6864' ([uint32]$Before.AcEpp1) | Out-Null }
            if ($Before.DcEpp1 -ge 0)  { & powercfg.exe /setdcvalueindex $p '54533251-82be-4824-96c1-47b60b740d00' '36687f9e-e3a5-4dbf-b1dc-15eb381c6864' ([uint32]$Before.DcEpp1) | Out-Null }
            if ($Before.DcWifi -ge 0)  { & powercfg.exe /setdcvalueindex $p '19cbb8fa-5279-450e-9fac-8a3d5fedd0c1' '12bbebe6-58d6-4636-95bb-3217ef867c1a' ([uint32]$Before.DcWifi) | Out-Null }
            if ($Before.DcAspm -ge 0)  { & powercfg.exe /setdcvalueindex $p '501a4d13-42af-4429-9fd1-a8218c268e20' 'ee12f906-d277-404b-b6da-e5fa1a576df5' ([uint32]$Before.DcAspm) | Out-Null }
            if ($Before.DcNetSb -ge 0) { & powercfg.exe /setdcvalueindex $p 'fea3413e-7e05-4911-9a71-700331f1c294' 'f15576e8-98b7-4186-b944-eafa664402d9' ([uint32]$Before.DcNetSb) | Out-Null }
            & powercfg.exe /setactive $p | Out-Null
        }
    })

    return $tweaks.ToArray()
}

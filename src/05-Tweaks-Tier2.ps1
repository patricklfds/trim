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
        Apply  = { param($Env, $Before) foreach ($s in @($Before)) { Set-WinOptRegValue -Path $s.Path -Name $s.Name -Type 'DWord' -Value 0 } }
        Verify = {
            $devs = @(Get-PnpDevice -Status OK -ErrorAction SilentlyContinue | Where-Object { $_.InstanceId -like 'USB\VID_*' -and ($_.Class -in @('Mouse','Keyboard','HIDClass','MEDIA','XboxComposite') -or $_.Service -in @('usbaudio','usbaudio2')) })
            foreach ($d in $devs) {
                $dp = "HKLM:\SYSTEM\CurrentControlSet\Enum\$($d.InstanceId)\Device Parameters"
                if (Test-Path $dp) {
                    foreach ($vn in @('EnhancedPowerManagementEnabled','SelectiveSuspendEnabled')) {
                        $s = Get-WinOptRegSnapshot -Path $dp -Name $vn
                        if ($s.Existed -and $s.Type -eq 'DWord' -and [int]$s.Value -ne 0) { return $false }
                    }
                    if ($d.Service -in @('usbaudio','usbaudio2')) {
                        $wdf = Join-Path $dp 'WDF'
                        if (Test-Path $wdf) {
                            foreach ($wn in @('IdleInWorkingState','AllowIdleIrpInD3')) {
                                $ws = Get-WinOptRegSnapshot -Path $wdf -Name $wn
                                if ($ws.Existed -and $ws.Type -eq 'DWord' -and [int]$ws.Value -ne 0) { return $false }
                            }
                        }
                    }
                }
            }
            return $true
        }
        Revert = { param($Env, $Before) foreach ($s in @($Before)) { Restore-WinOptRegSnapshot -Snap $s } }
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

    # OPT-30 (v3.0/v4.0): Temp-Only Storage Sense (never touches Recycle Bin "08" or Downloads "32"; respects AllowStorageSenseGlobal=0)
    $tweaks.Add((New-WinOptRegTweak -Id 'OPT-30' -Name 'Enable Temp-Only Storage Sense (7-Day Temp Auto-Clean)' -Category 'Opt-In' -Tier 'Tier2B' `
        -Predicate {
            param($Env)
            $pol = Get-WinOptRegSnapshot -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\StorageSense' -Name 'AllowStorageSenseGlobal'
            if ($pol.Existed -and $pol.Type -eq 'DWord' -and [int]$pol.Value -eq 0) {
                return @{ Eligible = $false; Reason = 'Disabled by StorageSense policy (AllowStorageSenseGlobal=0)' }
            }
            return @{ Eligible = $true; Reason = 'OK' }
        } `
        -Entries @(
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

    # =========================================================================
    # v4.0 TIER 2A: GATED PRIVACY, AUTO-DoH, LAPTOP DC-BATTERY SUITE & STORAGE
    # (Legacy OPT-DC retired here; core DC tuning is now automatic Tier 2A,
    #  extended DC battery tweaks live in OPT-EFF-01/02/04, and legacy v3.1.0
    #  OPT-DC baseline revert is preserved in 03-Rollback.ps1.)
    # =========================================================================
    $nonEnterprise2 = { param($Env) if ($Env.IsEnterpriseManaged) { @{ Eligible = $false; Reason = 'Skipped on Domain/MDM' } } else { @{ Eligible = $true; Reason = 'OK' } } }
    $laptopBareMetal = { param($Env) if ($Env.IsLaptop -and $Env.IsBareMetalX64) { @{ Eligible = $true; Reason = 'OK' } } else { @{ Eligible = $false; Reason = 'Bare-metal laptops only' } } }

    # --- v4.0 Tier 2A Vendor/App Privacy (PRV-2A-01..05) ---
    $tweaks.Add(@{
        Id = 'PRV-2A-01'; Name = 'Disable AMD User Experience Program (Preserve External Events)'; Category = 'Privacy & AI'; Tier = 'Tier2A'; Kind = 'Custom'; Criticality = 'Standard'
        Predicate = {
            param($Env)
            $hasAmd = $Env.IsAmdCpu -or $Env.HasDiscreteAmd -or (Test-Path 'HKLM:\SOFTWARE\AMD\CN')
            if ($hasAmd) { @{ Eligible = $true; Reason = 'OK' } } else { @{ Eligible = $false; Reason = 'No AMD hardware/driver detected' } }
        }
        Detect = {
            param($Env)
            $svcs = @()
            foreach ($sn in @('AUEPLauncher','AUEPDU')) {
                $s = if ($Env.PSObject.Properties['Cache'] -and $Env.Cache) { $Env.Cache.Services[$sn] } else { Get-Service -Name $sn -ErrorAction SilentlyContinue }
                if ($s -and $s.StartType -ne 'Disabled') { $svcs += @{ Name = $sn; StartType = [string]$s.StartType } }
            }
            $tasks = @()
            foreach ($tn in @('StartAUEP','AUEP')) {
                $t = if ($Env.PSObject.Properties['Cache'] -and $Env.Cache) { $Env.Cache.Tasks["\$tn"] } else { Get-ScheduledTask -TaskPath '\' -TaskName $tn -ErrorAction SilentlyContinue }
                if ($t -and $t.State -ne 'Disabled') { $tasks += @{ Path = $t.TaskPath; Name = $t.TaskName } }
            }
            $regSnap = $null
            if (Test-Path 'HKLM:\SOFTWARE\AMD\CN') {
                $rs = Get-WinOptRegSnapshot -Path 'HKLM:\SOFTWARE\AMD\CN' -Name 'AUEP'
                if ($rs.Existed -and (($rs.Type -eq 'DWord' -and [int]$rs.Value -ne 0) -or ($rs.Type -eq 'String' -and [string]$rs.Value -ne '0'))) {
                    $regSnap = $rs
                }
            }
            $opt = ($svcs.Count -eq 0 -and $tasks.Count -eq 0 -and $null -eq $regSnap)
            return @{ AlreadyOptimal = $opt; Before = @{ Svcs = $svcs; Tasks = $tasks; Reg = $regSnap }; Reason = if ($opt) { 'AMD AUEP already disabled/absent' } else { 'Disable AMD AUEP telemetry' } }
        }
        Apply = {
            param($Env, $Before)
            foreach ($s in @($Before.Svcs)) { Stop-Service -Name $s.Name -Force -ErrorAction SilentlyContinue; Set-Service -Name $s.Name -StartupType Disabled -ErrorAction SilentlyContinue }
            foreach ($t in @($Before.Tasks)) { Disable-ScheduledTask -TaskPath $t.Path -TaskName $t.Name -ErrorAction SilentlyContinue | Out-Null }
            if ($Before.Reg) {
                $v = if ($Before.Reg.Type -eq 'String') { '0' } else { 0 }
                Set-WinOptRegValue -Path $Before.Reg.Path -Name $Before.Reg.Name -Type $Before.Reg.Type -Value $v
            }
        }
        Verify = {
            param($Env)
            foreach ($sn in @('AUEPLauncher','AUEPDU')) {
                $s = Get-Service -Name $sn -ErrorAction SilentlyContinue
                if ($s -and $s.StartType -ne 'Disabled') { return $false }
            }
            return $true
        }
        Revert = {
            param($Env, $Before)
            foreach ($s in @($Before.Svcs)) { Set-Service -Name $s.Name -StartupType $s.StartType -ErrorAction SilentlyContinue }
            foreach ($t in @($Before.Tasks)) { Enable-ScheduledTask -TaskPath $t.Path -TaskName $t.Name -ErrorAction SilentlyContinue | Out-Null }
            if ($Before.Reg) { Restore-WinOptRegSnapshot -Snap $Before.Reg }
        }
    })

    $tweaks.Add(@{
        Id = 'PRV-2A-02'; Name = 'Disable Intel Telemetry & SURQC Agents (if Installed)'; Category = 'Privacy & AI'; Tier = 'Tier2A'; Kind = 'Custom'; Criticality = 'Standard'
        Predicate = $null
        Detect = {
            param($Env)
            $svcs = @()
            foreach ($sn in @('IntelSoftwareAssetManagerService','esrv_svc_queen','USER_ESRV_SVC_QUEEN','IntelTelemetryServer')) {
                $s = if ($Env.PSObject.Properties['Cache'] -and $Env.Cache) { $Env.Cache.Services[$sn] } else { Get-Service -Name $sn -ErrorAction SilentlyContinue }
                if ($s -and $s.StartType -ne 'Disabled') { $svcs += @{ Name = $sn; StartType = [string]$s.StartType } }
            }
            $tasks = @()
            $allTasks = if ($Env.PSObject.Properties['Cache'] -and $Env.Cache) { $Env.Cache.Tasks.Values } else { Get-ScheduledTask -ErrorAction SilentlyContinue }
            foreach ($t in @($allTasks)) {
                if ($t -and $t.TaskName -like 'IntelSURQC*' -and $t.State -ne 'Disabled') {
                    $tasks += @{ Path = $t.TaskPath; Name = $t.TaskName }
                }
            }
            $opt = ($svcs.Count -eq 0 -and $tasks.Count -eq 0)
            return @{ AlreadyOptimal = $opt; Before = @{ Svcs = $svcs; Tasks = $tasks }; Reason = if ($opt) { 'No active Intel telemetry agents' } else { "Disable $($svcs.Count) Intel service(s) & $($tasks.Count) SURQC task(s)" } }
        }
        Apply = {
            param($Env, $Before)
            foreach ($s in @($Before.Svcs)) { Stop-Service -Name $s.Name -Force -ErrorAction SilentlyContinue; Set-Service -Name $s.Name -StartupType Disabled -ErrorAction SilentlyContinue }
            foreach ($t in @($Before.Tasks)) { Disable-ScheduledTask -TaskPath $t.Path -TaskName $t.Name -ErrorAction SilentlyContinue | Out-Null }
        }
        Verify = {
            param($Env)
            foreach ($sn in @('IntelSoftwareAssetManagerService','esrv_svc_queen','USER_ESRV_SVC_QUEEN','IntelTelemetryServer')) {
                $s = Get-Service -Name $sn -ErrorAction SilentlyContinue
                if ($s -and $s.StartType -ne 'Disabled') { return $false }
            }
            return $true
        }
        Revert = {
            param($Env, $Before)
            foreach ($s in @($Before.Svcs)) { Set-Service -Name $s.Name -StartupType $s.StartType -ErrorAction SilentlyContinue }
            foreach ($t in @($Before.Tasks)) { Enable-ScheduledTask -TaskPath $t.Path -TaskName $t.Name -ErrorAction SilentlyContinue | Out-Null }
        }
    })

    $tweaks.Add((New-WinOptRegTweak -Id 'PRV-2A-03' -Name 'Disable NVIDIA Control Panel Telemetry Opt-In' -Category 'Privacy & AI' -Tier 'Tier2A' `
        -Predicate {
            param($Env)
            if (-not $Env.HasNvidia) { return @{ Eligible = $false; Reason = 'No NVIDIA GPU detected' } }
            $nvPath = Resolve-WinOptRegPath -Path 'HKCU*\Software\NVIDIA Corporation\NvControlPanel2\Client' -Env $Env
            if (Test-Path $nvPath) { return @{ Eligible = $true; Reason = 'OK' } }
            return @{ Eligible = $false; Reason = 'NvControlPanel2 key absent' }
        } `
        -Entries @(
            @{ Path = 'HKCU*\Software\NVIDIA Corporation\NvControlPanel2\Client'; Name = 'OptInOrOutPreference'; Type = 'DWord'; Value = 0 }
        )))

    $tweaks.Add((New-WinOptRegTweak -Id 'PRV-2A-04' -Name 'Minimize Microsoft Office / 365 Telemetry (Preserve Cloud)' -Category 'Privacy & AI' -Tier 'Tier2A' `
        -Predicate {
            param($Env)
            if ($Env.IsEnterpriseManaged) { return @{ Eligible = $false; Reason = 'Skipped on Domain/MDM' } }
            $oPath = Resolve-WinOptRegPath -Path 'HKCU*\Software\Microsoft\Office\16.0' -Env $Env
            if ((Test-Path $oPath) -or (Test-Path 'HKLM:\SOFTWARE\Microsoft\Office\16.0')) { return @{ Eligible = $true; Reason = 'OK' } }
            return @{ Eligible = $false; Reason = 'Microsoft Office 16.0 not installed' }
        } `
        -Entries @(
            @{ Path = 'HKCU*\Software\Policies\Microsoft\office\16.0\common\privacy'; Name = 'DiagnosticData'; Type = 'DWord'; Value = 1 },
            @{ Path = 'HKCU*\Software\Policies\Microsoft\office\16.0\osm'; Name = 'EnableLogging'; Type = 'DWord'; Value = 0 },
            @{ Path = 'HKCU*\Software\Policies\Microsoft\office\16.0\osm'; Name = 'EnableUpload'; Type = 'DWord'; Value = 0 },
            @{ Path = 'HKCU*\Software\Microsoft\Office\Common\ClientTelemetry'; Name = 'SendTelemetry'; Type = 'DWord'; Value = 3 },
            @{ Path = 'HKCU*\Software\Microsoft\Office\16.0\Common'; Name = 'QMEnable'; Type = 'DWord'; Value = 0 },
            @{ Path = 'HKCU*\Software\Microsoft\Office\16.0\Common'; Name = 'SendCustomerData'; Type = 'DWord'; Value = 0 }
        )))

    $tweaks.Add((New-WinOptRegTweak -Id 'PRV-2A-05' -Name 'Opt Out of .NET / PowerShell / CLI Telemetry Env Vars' -Category 'Privacy & AI' -Tier 'Tier2A' `
        -Predicate {
            param($Env)
            $hasDev = ($null -ne (Get-Command 'dotnet' -ErrorAction SilentlyContinue)) -or ($null -ne (Get-Command 'pwsh' -ErrorAction SilentlyContinue))
            if ($hasDev) { @{ Eligible = $true; Reason = 'OK' } } else { @{ Eligible = $false; Reason = 'Neither dotnet nor pwsh detected' } }
        } `
        -Entries @(
            @{ Path = 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Environment'; Name = 'DOTNET_CLI_TELEMETRY_OPTOUT'; Type = 'String'; Value = '1' },
            @{ Path = 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Environment'; Name = 'POWERSHELL_TELEMETRY_OPTOUT'; Type = 'String'; Value = '1' },
            @{ Path = 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Environment'; Name = 'DO_NOT_TRACK'; Type = 'String'; Value = '1' }
        )))

    # --- v4.0 Tier 2A Auto DNS-over-HTTPS (NET-DOH-01) ---
    $tweaks.Add(@{
        Id = 'NET-DOH-01'; Name = 'Enable Automatic DNS-over-HTTPS (Allow Fallback, DoH-Capable DNS Only)'; Category = 'Network'; Tier = 'Tier2A'; Kind = 'Custom'; Criticality = 'NetworkCritical'
        Predicate = {
            param($Env)
            if (-not $Env.IsWin11 -or $Env.IsEnterpriseManaged) { return @{ Eligible = $false; Reason = 'Win11 non-MDM only' } }
            if (-not (Get-Command 'Get-DnsClientDohServerAddress' -ErrorAction SilentlyContinue)) { return @{ Eligible = $false; Reason = 'DoH cmdlet unavailable' } }
            try {
                $dohSet = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
                foreach ($d in @(Get-DnsClientDohServerAddress -ErrorAction SilentlyContinue)) {
                    if ($d -and $d.ServerAddress) { [void]$dohSet.Add([string]$d.ServerAddress) }
                }
                $nics = if ($Env.PSObject.Properties['Cache'] -and $Env.Cache) { $Env.Cache.UpNics } else { @(Get-NetAdapter -Physical -ErrorAction SilentlyContinue | Where-Object { $_.Status -eq 'Up' }) }
                foreach ($n in @($nics)) {
                    $dnsList = @(Get-DnsClientServerAddress -InterfaceIndex $n.ifIndex -ErrorAction SilentlyContinue | ForEach-Object { $_.ServerAddresses })
                    foreach ($ip in $dnsList) {
                        if ($ip -and $dohSet.Contains([string]$ip)) { return @{ Eligible = $true; Reason = 'OK' } }
                    }
                }
            } catch {}
            return @{ Eligible = $false; Reason = 'Active DNS is not in Windows DoH template list' }
        }
        Detect = {
            param($Env)
            $p1 = 'HKLM:\SYSTEM\CurrentControlSet\Services\Dnscache\Parameters'
            $p2 = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows NT\DNSClient'
            $s1 = Get-WinOptRegSnapshot -Path $p1 -Name 'EnableAutoDoh'
            $s2 = Get-WinOptRegSnapshot -Path $p2 -Name 'DoHPolicy'
            $ok1 = ($s1.Existed -and $s1.Type -eq 'DWord' -and [int]$s1.Value -eq 2)
            # Never downgrade DoHPolicy == 3 (Require DoH)
            $ok2 = ($s2.Existed -and $s2.Type -eq 'DWord' -and [int]$s2.Value -in @(2, 3))
            $setPol = -not ($s2.Existed -and $s2.Type -eq 'DWord' -and [int]$s2.Value -eq 3)
            return @{
                AlreadyOptimal = ($ok1 -and $ok2)
                Before         = @{ AutoDoh = $s1; DoHPolicy = $s2; SetPolicy = $setPol }
                Reason         = if ($ok1 -and $ok2) { 'Auto DoH already enabled' } else { 'Enable EnableAutoDoh=2 + DoHPolicy=2 (fallback safe)' }
            }
        }
        Apply = {
            param($Env, $Before)
            Set-WinOptRegValue -Path 'HKLM:\SYSTEM\CurrentControlSet\Services\Dnscache\Parameters' -Name 'EnableAutoDoh' -Type 'DWord' -Value 2
            if ($Before.SetPolicy) {
                Set-WinOptRegValue -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows NT\DNSClient' -Name 'DoHPolicy' -Type 'DWord' -Value 2
            }
        }
        Verify = {
            param($Env)
            $s1 = Get-WinOptRegSnapshot -Path 'HKLM:\SYSTEM\CurrentControlSet\Services\Dnscache\Parameters' -Name 'EnableAutoDoh'
            $s2 = Get-WinOptRegSnapshot -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows NT\DNSClient' -Name 'DoHPolicy'
            return (($s1.Existed -and [int]$s1.Value -eq 2) -and ($s2.Existed -and [int]$s2.Value -in @(2, 3)))
        }
        Revert = {
            param($Env, $Before)
            Restore-WinOptRegSnapshot -Snap $Before.AutoDoh
            if ($Before.SetPolicy) { Restore-WinOptRegSnapshot -Snap $Before.DoHPolicy }
        }
    })

    # --- v4.0 Tier 2A Laptop DC-Battery Auto-Suite (0% AC Impact) ---
    $tweaks.Add((New-WinOptPowerTweak -Id 'EFF-DC-01' -Name 'S0ix Disconnected Standby on Battery (Stop Hot-Bag Drain)' -Category 'Efficiency & Battery' -Tier 'Tier2A' `
        -SubgroupGuid 'fea3413e-7e05-4911-9a71-700331f1c294' -SettingGuid 'f15576e8-98b7-4186-b944-eafa664402d9' `
        -TargetValue 0 -ApplyAc $false -ApplyDc $true `
        -Predicate { param($Env) if ($Env.IsLaptop -and $Env.IsBareMetalX64 -and $Env.IsS0ix -and -not $Env.IsEnterpriseManaged) { @{ Eligible = $true; Reason = 'OK' } } else { @{ Eligible = $false; Reason = 'Non-MDM S0ix laptops only' } } }))

    $tweaks.Add(@{
        Id = 'EFF-DC-02'; Name = 'DC Battery Processor Boost = Efficient Aggressive (0% AC Impact)'; Category = 'Opt-In'; Tier = 'Tier2B'; Kind = 'PowerCfg'; Criticality = 'Standard'
        Predicate = $laptopBareMetal
        Detect = {
            param($Env)
            if ([string]::IsNullOrEmpty($Env.ActivePlanGuid)) { return @{ AlreadyOptimal = $false; SkipStatus = 'SKIPPED_ERROR'; SkipReason = 'No active power plan'; Before = $null } }
            $dc = [WinOptNative]::ReadPowerValueIndex([Guid]$Env.ActivePlanGuid, [Guid]'54533251-82be-4824-96c1-47b60b740d00', [Guid]'be337238-0d82-4146-a960-4f3749d470c7', $false)
            if ($dc -lt 0) { return @{ AlreadyOptimal = $false; SkipStatus = 'SKIPPED_HARDWARE_UNSUPPORTED'; SkipReason = 'PERFBOOSTMODE not exposed'; Before = $null } }
            # Accept 0 (Disabled / OPT-EFF-01), 3 (Efficient Enabled), or 4 (Efficient Aggressive)
            $opt = ($dc -in @(0, 3, 4))
            return @{ AlreadyOptimal = $opt; Before = @{ Plan = $Env.ActivePlanGuid; Dc = $dc }; Reason = if ($opt) { "DC boost already efficient ($dc)" } else { "Set DC PERFBOOSTMODE=4 (was $dc)" } }
        }
        Apply = {
            param($Env, $Before)
            & powercfg.exe /setdcvalueindex $Before.Plan '54533251-82be-4824-96c1-47b60b740d00' 'be337238-0d82-4146-a960-4f3749d470c7' 4 | Out-Null
            & powercfg.exe /setactive $Before.Plan | Out-Null
        }
        Verify = {
            param($Env)
            $dc = [WinOptNative]::ReadPowerValueIndex([Guid]$Env.ActivePlanGuid, [Guid]'54533251-82be-4824-96c1-47b60b740d00', [Guid]'be337238-0d82-4146-a960-4f3749d470c7', $false)
            return ($dc -in @(0, 3, 4))
        }
        Revert = {
            param($Env, $Before)
            if ($Before -and $Before.Dc -ge 0) {
                & powercfg.exe /setdcvalueindex $Before.Plan '54533251-82be-4824-96c1-47b60b740d00' 'be337238-0d82-4146-a960-4f3749d470c7' ([uint32]$Before.Dc) | Out-Null
                & powercfg.exe /setactive $Before.Plan | Out-Null
            }
        }
    })

    $tweaks.Add(@{
        Id = 'EFF-DC-03'; Name = 'Topology-Aware DC Battery Energy Performance Preference (EPP=70)'; Category = 'Opt-In'; Tier = 'Tier2B'; Kind = 'PowerCfg'; Criticality = 'Standard'
        Predicate = $laptopBareMetal
        Detect = {
            param($Env)
            if ([string]::IsNullOrEmpty($Env.ActivePlanGuid)) { return @{ AlreadyOptimal = $false; SkipStatus = 'SKIPPED_ERROR'; SkipReason = 'No active power plan'; Before = $null } }
            $plan = [Guid]$Env.ActivePlanGuid
            $sub = [Guid]'54533251-82be-4824-96c1-47b60b740d00'
            $cands = @('36687f9e-e3a5-4dbf-b1dc-15eb381c6863')
            if ($Env.IsHybridCpu) { $cands += '36687f9e-e3a5-4dbf-b1dc-15eb381c6864' }
            if ($Env.EfficiencyClassCount -ge 3) { $cands += '36687f9e-e3a5-4dbf-b1dc-15eb381c6865' }
            $items = @()
            $allOk = $true
            foreach ($g in $cands) {
                $val = [WinOptNative]::ReadPowerValueIndex($plan, $sub, [Guid]$g, $false)
                if ($val -ge 0) {
                    $items += @{ Guid = $g; Dc = $val }
                    if ($val -lt 70) { $allOk = $false }
                }
            }
            if ($items.Count -eq 0) { return @{ AlreadyOptimal = $false; SkipStatus = 'SKIPPED_HARDWARE_UNSUPPORTED'; SkipReason = 'PERFEPP GUIDs not exposed'; Before = $null } }
            return @{ AlreadyOptimal = $allOk; Before = @{ Plan = $Env.ActivePlanGuid; Items = $items }; Reason = if ($allOk) { 'DC EPP already >=70' } else { "Set $($items.Count) DC EPP tier(s) to 70" } }
        }
        Apply = {
            param($Env, $Before)
            foreach ($it in @($Before.Items)) {
                if ([int]$it.Dc -lt 70) {
                    & powercfg.exe /setdcvalueindex $Before.Plan '54533251-82be-4824-96c1-47b60b740d00' $it.Guid 70 | Out-Null
                }
            }
            & powercfg.exe /setactive $Before.Plan | Out-Null
        }
        Verify = {
            param($Env)
            $plan = [Guid]$Env.ActivePlanGuid
            $sub = [Guid]'54533251-82be-4824-96c1-47b60b740d00'
            $cands = @('36687f9e-e3a5-4dbf-b1dc-15eb381c6863')
            if ($Env.IsHybridCpu) { $cands += '36687f9e-e3a5-4dbf-b1dc-15eb381c6864' }
            if ($Env.EfficiencyClassCount -ge 3) { $cands += '36687f9e-e3a5-4dbf-b1dc-15eb381c6865' }
            foreach ($g in $cands) {
                $v = [WinOptNative]::ReadPowerValueIndex($plan, $sub, [Guid]$g, $false)
                if ($v -ge 0 -and $v -lt 70) { return $false }
            }
            return $true
        }
        Revert = {
            param($Env, $Before)
            if ($Before -and $Before.Plan) {
                foreach ($it in @($Before.Items)) {
                    if ([int]$it.Dc -ge 0) {
                        & powercfg.exe /setdcvalueindex $Before.Plan '54533251-82be-4824-96c1-47b60b740d00' $it.Guid ([uint32]$it.Dc) | Out-Null
                    }
                }
                & powercfg.exe /setactive $Before.Plan | Out-Null
            }
        }
    })

    $tweaks.Add((New-WinOptPowerTweak -Id 'EFF-DC-04' -Name 'DC Battery PCIe ASPM = Maximum Power Savings' -Category 'Efficiency & Battery' -Tier 'Tier2A' `
        -SubgroupGuid '501a4d13-42af-4429-9fd1-a8218c268e20' -SettingGuid 'ee12f906-d277-404b-b6da-e5fa1a576df5' `
        -TargetValue 2 -ApplyAc $false -ApplyDc $true -Predicate $laptopBareMetal))

    $tweaks.Add(@{
        Id = 'EFF-DC-05'; Name = 'DC Battery Wi-Fi Power Saving = Medium (0% AC Impact)'; Category = 'Opt-In'; Tier = 'Tier2B'; Kind = 'PowerCfg'; Criticality = 'Standard'
        Predicate = $laptopBareMetal
        Detect = {
            param($Env)
            if ([string]::IsNullOrEmpty($Env.ActivePlanGuid)) { return @{ AlreadyOptimal = $false; SkipStatus = 'SKIPPED_ERROR'; SkipReason = 'No active power plan'; Before = $null } }
            $dc = [WinOptNative]::ReadPowerValueIndex([Guid]$Env.ActivePlanGuid, [Guid]'19cbb8fa-5279-450e-9fac-8a3d5fedd0c1', [Guid]'12bbebe6-58d6-4636-95bb-3217ef867c1a', $false)
            if ($dc -lt 0) { return @{ AlreadyOptimal = $false; SkipStatus = 'SKIPPED_HARDWARE_UNSUPPORTED'; SkipReason = 'Wi-Fi power setting not exposed'; Before = $null } }
            # Accept >= 2 so OPT-EFF-03 (3) never drifts
            return @{ AlreadyOptimal = ($dc -ge 2); Before = @{ Plan = $Env.ActivePlanGuid; Dc = $dc }; Reason = if ($dc -ge 2) { "DC Wi-Fi power saving already >=2 ($dc)" } else { "Set DC Wi-Fi power saving=2 (was $dc)" } }
        }
        Apply = {
            param($Env, $Before)
            & powercfg.exe /setdcvalueindex $Before.Plan '19cbb8fa-5279-450e-9fac-8a3d5fedd0c1' '12bbebe6-58d6-4636-95bb-3217ef867c1a' 2 | Out-Null
            & powercfg.exe /setactive $Before.Plan | Out-Null
        }
        Verify = {
            param($Env)
            $dc = [WinOptNative]::ReadPowerValueIndex([Guid]$Env.ActivePlanGuid, [Guid]'19cbb8fa-5279-450e-9fac-8a3d5fedd0c1', [Guid]'12bbebe6-58d6-4636-95bb-3217ef867c1a', $false)
            return ($dc -ge 2)
        }
        Revert = {
            param($Env, $Before)
            if ($Before -and $Before.Dc -ge 0) {
                & powercfg.exe /setdcvalueindex $Before.Plan '19cbb8fa-5279-450e-9fac-8a3d5fedd0c1' '12bbebe6-58d6-4636-95bb-3217ef867c1a' ([uint32]$Before.Dc) | Out-Null
                & powercfg.exe /setactive $Before.Plan | Out-Null
            }
        }
    })

    $tweaks.Add(@{
        Id = 'EFF-DC-07'; Name = 'DC Battery Energy Saver Auto-Threshold = 30%'; Category = 'Opt-In'; Tier = 'Tier2B'; Kind = 'PowerCfg'; Criticality = 'Standard'
        Predicate = $laptopBareMetal
        Detect = {
            param($Env)
            if ([string]::IsNullOrEmpty($Env.ActivePlanGuid)) { return @{ AlreadyOptimal = $false; SkipStatus = 'SKIPPED_ERROR'; SkipReason = 'No active power plan'; Before = $null } }
            $dc = [WinOptNative]::ReadPowerValueIndex([Guid]$Env.ActivePlanGuid, [Guid]'de830923-a562-41af-a086-e3a2c6bad2da', [Guid]'e69653ca-cf7f-4f05-aa73-cb833fa90ad4', $false)
            if ($dc -lt 0) { return @{ AlreadyOptimal = $false; SkipStatus = 'SKIPPED_HARDWARE_UNSUPPORTED'; SkipReason = 'ESBATTTHRESHOLD not exposed'; Before = $null } }
            if ($dc -eq 0) { return @{ AlreadyOptimal = $false; SkipStatus = 'SKIPPED_GUARD'; SkipReason = 'Energy Saver manually disabled (0%)'; Before = $null } }
            return @{ AlreadyOptimal = ($dc -ge 30); Before = @{ Plan = $Env.ActivePlanGuid; Dc = $dc }; Reason = if ($dc -ge 30) { "Already >=30% ($dc%)" } else { "Raise Energy Saver threshold to 30% (was $dc%)" } }
        }
        Apply = {
            param($Env, $Before)
            & powercfg.exe /setdcvalueindex $Before.Plan 'de830923-a562-41af-a086-e3a2c6bad2da' 'e69653ca-cf7f-4f05-aa73-cb833fa90ad4' 30 | Out-Null
            & powercfg.exe /setactive $Before.Plan | Out-Null
        }
        Verify = {
            param($Env)
            $dc = [WinOptNative]::ReadPowerValueIndex([Guid]$Env.ActivePlanGuid, [Guid]'de830923-a562-41af-a086-e3a2c6bad2da', [Guid]'e69653ca-cf7f-4f05-aa73-cb833fa90ad4', $false)
            return ($dc -ge 30)
        }
        Revert = {
            param($Env, $Before)
            if ($Before -and $Before.Dc -ge 0) {
                & powercfg.exe /setdcvalueindex $Before.Plan 'de830923-a562-41af-a086-e3a2c6bad2da' 'e69653ca-cf7f-4f05-aa73-cb833fa90ad4' ([uint32]$Before.Dc) | Out-Null
                & powercfg.exe /setactive $Before.Plan | Out-Null
            }
        }
    })

    $tweaks.Add((New-WinOptPowerTweak -Id 'EFF-DC-08' -Name 'Pause Desktop Wallpaper Slideshow on Battery' -Category 'Efficiency & Battery' -Tier 'Tier2A' `
        -SubgroupGuid '0d7dbae2-4294-402a-ba8e-26777e8488cd' -SettingGuid '309dce9b-bef4-4119-9921-a851fb12f0f4' `
        -TargetValue 1 -ApplyAc $false -ApplyDc $true -Predicate $laptopBareMetal))

    $tweaks.Add(@{
        Id = 'EFF-DC-09'; Name = 'Win11 DC Battery Power Mode Overlay = Best Power Efficiency'; Category = 'Opt-In'; Tier = 'Tier2B'; Kind = 'Custom'; Criticality = 'Standard'
        Predicate = {
            param($Env)
            if (-not $Env.IsWin11 -or -not $Env.IsLaptop -or -not $Env.IsBalancedPlan) { return @{ Eligible = $false; Reason = 'Win11 Balanced laptops only' } }
            if ($Env.AcOnline) { return @{ Eligible = $false; Reason = 'Applies when running on DC battery (protects AC overlay)' } }
            return @{ Eligible = $true; Reason = 'OK' }
        }
        Detect = {
            param($Env)
            $cur = [Guid]::Empty
            $st = [WinOptNative]::PowerGetEffectiveOverlayScheme([ref]$cur)
            $target = '961cc777-2547-4f9d-8174-7d86181b8a7a'
            $curStr = $cur.ToString().ToLowerInvariant()
            if ($st -ne 0) { return @{ AlreadyOptimal = $false; SkipStatus = 'SKIPPED_HARDWARE_UNSUPPORTED'; SkipReason = "Overlay API returned $st"; Before = $null } }
            return @{ AlreadyOptimal = ($curStr -eq $target); Before = $curStr; Reason = "Set DC overlay to Best Power Efficiency (was $curStr)" }
        }
        Apply = {
            param($Env, $Before)
            $rc = [WinOptNative]::PowerSetActiveOverlayScheme([Guid]'961cc777-2547-4f9d-8174-7d86181b8a7a')
            if ($rc -ne 0) { throw "PowerSetActiveOverlayScheme failed with code $rc" }
        }
        Verify = {
            param($Env)
            $cur = [Guid]::Empty
            [void][WinOptNative]::PowerGetEffectiveOverlayScheme([ref]$cur)
            return ($cur.ToString().ToLowerInvariant() -eq '961cc777-2547-4f9d-8174-7d86181b8a7a')
        }
        Revert = {
            param($Env, $Before)
            # Never clobber the AC overlay if user runs --revert while plugged in
            if ($Before -and (-not $Env.AcOnline)) {
                [void][WinOptNative]::PowerSetActiveOverlayScheme([Guid]$Before)
            }
        }
    })

    # --- v4.0 Tier 2A Security & Storage (SEC-2A-02, HW-18) ---
    $tweaks.Add((New-WinOptRegTweak -Id 'SEC-2A-02' -Name 'Restrict Anonymous SAM & Share Enumeration (CIS L1)' -Category 'Security Hygiene' -Tier 'Tier2A' -Predicate $nonEnterprise2 -Entries @(
        @{ Path = 'HKLM:\SYSTEM\CurrentControlSet\Control\Lsa'; Name = 'RestrictAnonymousSAM'; Type = 'DWord'; Value = 1 },
        @{ Path = 'HKLM:\SYSTEM\CurrentControlSet\Control\Lsa'; Name = 'EveryoneIncludesAnonymous'; Type = 'DWord'; Value = 0 }
    )))

    $tweaks.Add(@{
        Id = 'HW-18'; Name = 'Disable HDD-Era ReadyBoot ETW Boot-Trace on SSD/NVMe'; Category = 'Memory & Storage'; Tier = 'Tier2A'; Kind = 'Custom'; Criticality = 'StorageCritical'
        Predicate = { param($Env) if ($Env.IsBareMetalX64 -and $Env.SysDiskIsSsd) { @{ Eligible = $true; Reason = 'OK' } } else { @{ Eligible = $false; Reason = 'Bare-metal SSD/NVMe system drive only' } } }
        Detect = {
            param($Env)
            $p = 'HKLM:\SYSTEM\CurrentControlSet\Control\WMI\Autologger\ReadyBoot'
            if (-not (Test-Path $p)) { return @{ AlreadyOptimal = $true; Before = $null; Reason = 'ReadyBoot key absent' } }
            $s = Get-WinOptRegSnapshot -Path $p -Name 'Start'
            $opt = ($s.Existed -and [int]$s.Value -eq 0)
            return @{ AlreadyOptimal = $opt; Before = $s; Reason = if ($opt) { 'ReadyBoot ETW already disabled' } else { 'Disable ReadyBoot circular boot-trace WAF on SSD' } }
        }
        Apply  = { param($Env, $Before) Set-WinOptRegValue -Path $Before.Path -Name 'Start' -Type 'DWord' -Value 0 }
        Verify = { param($Env) return (Test-WinOptRegEqual -Snap (Get-WinOptRegSnapshot -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\WMI\Autologger\ReadyBoot' -Name 'Start') -Type 'DWord' -Expected 0) }
        Revert = { param($Env, $Before) Restore-WinOptRegSnapshot -Snap $Before }
    })

    # =========================================================================
    # v4.0 TIER 2B: OPT-IN PRIVACY, NETWORK, STABILITY, EFFICIENCY & SECURITY
    # =========================================================================
    $tweaks.Add((New-WinOptRegTweak -Id 'OPT-PRV-01' -Name 'Disable Cross-Device Cloud Clipboard Sync (Keep Local Win+V)' -Category 'Opt-In' -Tier 'Tier2B' -Entries @(
        @{ Path = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\System'; Name = 'AllowCrossDeviceClipboard'; Type = 'DWord'; Value = 0 }
    )))

    $tweaks.Add((New-WinOptRegTweak -Id 'OPT-PRV-02' -Name 'Disable Full Windows Spotlight (Including Lock Screen Rotation)' -Category 'Opt-In' -Tier 'Tier2B' -Entries @(
        @{ Path = 'HKCU*\Software\Policies\Microsoft\Windows\CloudContent'; Name = 'DisableWindowsSpotlightFeatures'; Type = 'DWord'; Value = 1 },
        @{ Path = 'HKCU*\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager'; Name = 'RotatingLockScreenEnabled'; Type = 'DWord'; Value = 0 }
    )))

    $tweaks.Add((New-WinOptRegTweak -Id 'OPT-PRV-03' -Name 'Disable Windows Settings Cloud Sync' -Category 'Opt-In' -Tier 'Tier2B' -Predicate $nonEnterprise2 -Entries @(
        @{ Path = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\SettingSync'; Name = 'DisableSettingSync'; Type = 'DWord'; Value = 2 },
        @{ Path = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\SettingSync'; Name = 'DisableSettingSyncUserOverride'; Type = 'DWord'; Value = 1 }
    )))

    $tweaks.Add((New-WinOptRegTweak -Id 'OPT-PRV-04' -Name 'Disable System-Wide Windows Location Services' -Category 'Opt-In' -Tier 'Tier2B' -Predicate $nonEnterprise2 -Entries @(
        @{ Path = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\LocationAndSensors'; Name = 'DisableLocation'; Type = 'DWord'; Value = 1 }
    )))

    $tweaks.Add((New-WinOptRegTweak -Id 'OPT-PRV-05' -Name 'Strict Offline Office Connected Experiences (No Cloud Features)' -Category 'Opt-In' -Tier 'Tier2B' `
        -Predicate {
            param($Env)
            if ($Env.IsEnterpriseManaged) { return @{ Eligible = $false; Reason = 'Skipped on Domain/MDM' } }
            $oPath = Resolve-WinOptRegPath -Path 'HKCU*\Software\Microsoft\Office\16.0' -Env $Env
            if ((Test-Path $oPath) -or (Test-Path 'HKLM:\SOFTWARE\Microsoft\Office\16.0')) { return @{ Eligible = $true; Reason = 'OK' } }
            return @{ Eligible = $false; Reason = 'Microsoft Office 16.0 not installed' }
        } `
        -Entries @(
            @{ Path = 'HKCU*\Software\Policies\Microsoft\office\16.0\common\privacy'; Name = 'usercontentdisabled'; Type = 'DWord'; Value = 2 },
            @{ Path = 'HKCU*\Software\Policies\Microsoft\office\16.0\common\privacy'; Name = 'downloadcontentdisabled'; Type = 'DWord'; Value = 2 },
            @{ Path = 'HKCU*\Software\Policies\Microsoft\office\16.0\common\privacy'; Name = 'controllerconnectedservicesenabled'; Type = 'DWord'; Value = 2 }
        )))

    $tweaks.Add((New-WinOptAppxTweak -Id 'OPT-PRV-06A' -Name 'Remove Standalone Microsoft Copilot App' -PackagePattern 'Microsoft.Copilot' -Tier 'Tier2B'))
    $tweaks.Add((New-WinOptAppxTweak -Id 'OPT-PRV-06B' -Name 'Remove Clipchamp Video Editor App' -PackagePattern 'Clipchamp.Clipchamp' -Tier 'Tier2B'))

    $tweaks.Add((New-WinOptRegTweak -Id 'OPT-PRV-07' -Name 'Disable Online Speech Recognition & Speech Model Updates' -Category 'Opt-In' -Tier 'Tier2B' -Entries @(
        @{ Path = 'HKCU*\Software\Microsoft\Speech_OneCore\Settings\OnlineSpeechPrivacy'; Name = 'HasAccepted'; Type = 'DWord'; Value = 0 },
        @{ Path = 'HKLM:\SOFTWARE\Policies\Microsoft\Speech'; Name = 'AllowSpeechModelUpdate'; Type = 'DWord'; Value = 0 }
    )))

    $tweaks.Add((New-WinOptRegTweak -Id 'OPT-NET-01' -Name 'Disable WinHTTP WPAD Auto-Proxy Discovery' -Category 'Opt-In' -Tier 'Tier2B' -Criticality 'NetworkCritical' -Predicate $nonEnterprise2 -Entries @(
        @{ Path = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Internet Settings\WinHttp'; Name = 'DisableWpad'; Type = 'DWord'; Value = 1 }
    )))

    $tweaks.Add(@{
        Id = 'OPT-NET-02'; Name = 'Disable NetBIOS over TCP/IP on Physical Adapters'; Category = 'Opt-In'; Tier = 'Tier2B'; Kind = 'Custom'; Criticality = 'NetworkCritical'
        Predicate = {
            param($Env)
            if ($Env.IsEnterpriseManaged -or $Env.IsRdpActive) { return @{ Eligible = $false; Reason = 'Skipped on Domain/MDM or active RDP' } }
            return @{ Eligible = $true; Reason = 'OK' }
        }
        Detect = {
            param($Env)
            $nics = if ($Env.PSObject.Properties['Cache'] -and $Env.Cache) { $Env.Cache.UpNics } else { @(Get-NetAdapter -Physical -ErrorAction SilentlyContinue | Where-Object { $_.Status -eq 'Up' }) }
            $toChange = @()
            foreach ($n in @($nics)) {
                if (-not $n -or -not $n.InterfaceGuid) { continue }
                $p = "HKLM:\SYSTEM\CurrentControlSet\Services\NetBT\Parameters\Interfaces\Tcpip_$($n.InterfaceGuid)"
                if (Test-Path $p) {
                    $s = Get-WinOptRegSnapshot -Path $p -Name 'NetbiosOptions'
                    if (-not ($s.Existed -and [int]$s.Value -eq 2)) { $toChange += $s }
                }
            }
            return @{ AlreadyOptimal = ($toChange.Count -eq 0); Before = $toChange; Reason = if ($toChange.Count -gt 0) { "Disable NetBIOS on $($toChange.Count) physical adapter(s)" } else { 'NetBIOS already disabled' } }
        }
        Apply  = { param($Env, $Before) foreach ($s in @($Before)) { Set-WinOptRegValue -Path $s.Path -Name 'NetbiosOptions' -Type 'DWord' -Value 2 } }
        Verify = {
            param($Env)
            $nics = if ($Env.PSObject.Properties['Cache'] -and $Env.Cache) { $Env.Cache.UpNics } else { @(Get-NetAdapter -Physical -ErrorAction SilentlyContinue | Where-Object { $_.Status -eq 'Up' }) }
            foreach ($n in @($nics)) {
                if (-not $n -or -not $n.InterfaceGuid) { continue }
                $p = "HKLM:\SYSTEM\CurrentControlSet\Services\NetBT\Parameters\Interfaces\Tcpip_$($n.InterfaceGuid)"
                if (Test-Path $p) {
                    $s = Get-WinOptRegSnapshot -Path $p -Name 'NetbiosOptions'
                    if (-not ($s.Existed -and [int]$s.Value -eq 2)) { return $false }
                }
            }
            return $true
        }
        Revert = { param($Env, $Before) foreach ($s in @($Before)) { Restore-WinOptRegSnapshot -Snap $s } }
    })

    $tweaks.Add(@{
        Id = 'OPT-NET-03'; Name = 'Harden SMB Client (Require Signing & Block Insecure Guest Auth)'; Category = 'Opt-In'; Tier = 'Tier2B'; Kind = 'Custom'; Criticality = 'NetworkCritical'
        Predicate = $nonEnterprise2
        Detect = {
            param($Env)
            $sGuest = Get-WinOptRegSnapshot -Path 'HKLM:\SYSTEM\CurrentControlSet\Services\LanmanWorkstation\Parameters' -Name 'AllowInsecureGuestAuth'
            $guestOk = (-not $sGuest.Existed) -or ([int]$sGuest.Value -eq 0)
            $cfg = $null
            if (Get-Command 'Get-SmbClientConfiguration' -ErrorAction SilentlyContinue) {
                try { $cfg = Get-SmbClientConfiguration -ErrorAction SilentlyContinue } catch {}
            }
            $sigOk = if ($null -ne $cfg) { [bool]$cfg.RequireSecuritySignature } else { $true }
            return @{
                AlreadyOptimal = ($guestOk -and $sigOk)
                Before         = @{ GuestSnap = $sGuest; WasReqSig = if ($null -ne $cfg) { [bool]$cfg.RequireSecuritySignature } else { $null } }
                Reason         = if ($guestOk -and $sigOk) { 'SMB Client already hardened' } else { 'Require SMB client signing & block insecure guest auth' }
            }
        }
        Apply = {
            param($Env, $Before)
            Set-WinOptRegValue -Path 'HKLM:\SYSTEM\CurrentControlSet\Services\LanmanWorkstation\Parameters' -Name 'AllowInsecureGuestAuth' -Type 'DWord' -Value 0
            if ($null -ne $Before.WasReqSig -and -not $Before.WasReqSig) {
                Set-SmbClientConfiguration -RequireSecuritySignature $true -Confirm:$false -Force -ErrorAction Stop
            }
        }
        Verify = {
            param($Env)
            $sGuest = Get-WinOptRegSnapshot -Path 'HKLM:\SYSTEM\CurrentControlSet\Services\LanmanWorkstation\Parameters' -Name 'AllowInsecureGuestAuth'
            if ($sGuest.Existed -and [int]$sGuest.Value -ne 0) { return $false }
            if (Get-Command 'Get-SmbClientConfiguration' -ErrorAction SilentlyContinue) {
                try { $cfg = Get-SmbClientConfiguration -ErrorAction SilentlyContinue; if ($null -ne $cfg -and -not [bool]$cfg.RequireSecuritySignature) { return $false } } catch {}
            }
            return $true
        }
        Revert = {
            param($Env, $Before)
            if ($Before.GuestSnap) { Restore-WinOptRegSnapshot -Snap $Before.GuestSnap }
            if ($null -ne $Before.WasReqSig -and -not $Before.WasReqSig) {
                Set-SmbClientConfiguration -RequireSecuritySignature $false -Confirm:$false -Force -ErrorAction SilentlyContinue
            }
        }
    })

    $tweaks.Add((New-WinOptRegTweak -Id 'OPT-32' -Name 'Defer Windows Quality Updates by 7 Days (Pro/Edu Stability Buffer)' -Category 'Opt-In' -Tier 'Tier2B' `
        -Predicate { param($Env) if (-not $Env.IsHome -and -not $Env.IsEnterpriseManaged) { @{ Eligible = $true; Reason = 'OK' } } else { @{ Eligible = $false; Reason = 'Pro/Edu non-MDM only' } } } `
        -Entries @(
            @{ Path = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate'; Name = 'DeferQualityUpdates'; Type = 'DWord'; Value = 1 },
            @{ Path = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate'; Name = 'DeferQualityUpdatesPeriodInDays'; Type = 'DWord'; Value = 7 }
        )))

    $tweaks.Add(@{
        Id = 'OPT-34'; Name = 'Enable Bounded Local App Crash Minidumps (WER LocalDumps, Max 5)'; Category = 'Opt-In'; Tier = 'Tier2B'; Kind = 'Custom'; Criticality = 'Standard'
        Predicate = $null
        Detect = {
            param($Env)
            $kp = 'HKLM:\SOFTWARE\Microsoft\Windows\Windows Error Reporting\LocalDumps'
            $keyExisted = Test-Path $kp
            $sFolder = Get-WinOptRegSnapshot -Path $kp -Name 'DumpFolder'
            $sCount  = Get-WinOptRegSnapshot -Path $kp -Name 'DumpCount'
            $sType   = Get-WinOptRegSnapshot -Path $kp -Name 'DumpType'
            $opt = $keyExisted -and (Test-WinOptRegEqual -Snap $sCount -Type 'DWord' -Expected 5) -and (Test-WinOptRegEqual -Snap $sType -Type 'DWord' -Expected 1)
            return @{
                AlreadyOptimal = $opt
                Before         = @{ KeyExisted = $keyExisted; Folder = $sFolder; Count = $sCount; Type = $sType }
                Reason         = if ($opt) { 'LocalDumps already configured' } else { 'Configure bounded WER LocalDumps (DumpType=1, DumpCount=5)' }
            }
        }
        Apply = {
            param($Env, $Before)
            $kp = 'HKLM:\SOFTWARE\Microsoft\Windows\Windows Error Reporting\LocalDumps'
            Set-WinOptRegValue -Path $kp -Name 'DumpFolder' -Type 'ExpandString' -Value '%LOCALAPPDATA%\CrashDumps'
            Set-WinOptRegValue -Path $kp -Name 'DumpCount' -Type 'DWord' -Value 5
            Set-WinOptRegValue -Path $kp -Name 'DumpType' -Type 'DWord' -Value 1
        }
        Verify = {
            param($Env)
            $kp = 'HKLM:\SOFTWARE\Microsoft\Windows\Windows Error Reporting\LocalDumps'
            return ((Test-Path $kp) -and (Test-WinOptRegEqual -Snap (Get-WinOptRegSnapshot -Path $kp -Name 'DumpCount') -Type 'DWord' -Expected 5) -and (Test-WinOptRegEqual -Snap (Get-WinOptRegSnapshot -Path $kp -Name 'DumpType') -Type 'DWord' -Expected 1))
        }
        Revert = {
            param($Env, $Before)
            $kp = 'HKLM:\SOFTWARE\Microsoft\Windows\Windows Error Reporting\LocalDumps'
            Restore-WinOptRegSnapshot -Snap $Before.Folder
            Restore-WinOptRegSnapshot -Snap $Before.Count
            Restore-WinOptRegSnapshot -Snap $Before.Type
            if (-not $Before.KeyExisted -and (Test-Path $kp)) {
                $item = Get-Item -Path $kp -ErrorAction SilentlyContinue
                if ($item -and $item.ValueCount -eq 0 -and $item.SubKeyCount -eq 0) {
                    Remove-Item -Path $kp -Force -ErrorAction SilentlyContinue
                }
            }
        }
    })

    $tweaks.Add(@{
        Id = 'OPT-35'; Name = 'Idle-Guarded Stale Windows Update Download Cache Cleanup (>7d)'; Category = 'Opt-In'; Tier = 'Tier2B'; Kind = 'Custom'; Criticality = 'Standard'
        Predicate = {
            param($Env)
            if ((Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootPending') -or
                (Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\PackagesPending') -or
                (Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired') -or
                (Test-Path "$env:SystemRoot\WinSxS\pending.xml")) {
                return @{ Eligible = $false; Reason = 'Pending Windows Update reboot/servicing active' }
            }
            $wu = Get-Service -Name 'wuauserv' -ErrorAction SilentlyContinue
            $ti = Get-Service -Name 'TrustedInstaller' -ErrorAction SilentlyContinue
            if (($wu -and $wu.Status -eq 'Running') -or ($ti -and $ti.Status -eq 'Running')) {
                return @{ Eligible = $false; Reason = 'Windows Update / TrustedInstaller currently active' }
            }
            return @{ Eligible = $true; Reason = 'OK' }
        }
        Detect = {
            param($Env)
            $dlDir = "$env:SystemRoot\SoftwareDistribution\Download"
            if (-not (Test-Path -LiteralPath $dlDir)) { return @{ AlreadyOptimal = $true; Before = @(); Reason = 'Download cache absent' } }
            $cutoff = (Get-Date).AddDays(-7)
            $old = @(Get-ChildItem -LiteralPath $dlDir -Recurse -File -Force -ErrorAction SilentlyContinue | Where-Object { $_.LastWriteTime -lt $cutoff } | Select-Object -ExpandProperty FullName)
            return @{ AlreadyOptimal = ($old.Count -eq 0); Before = $old; Reason = if ($old.Count -gt 0) { "Remove $($old.Count) stale WU download file(s) >7d" } else { 'WU download cache clean' } }
        }
        Apply = {
            param($Env, $Before)
            $wu = Get-Service -Name 'wuauserv' -ErrorAction SilentlyContinue
            if ($wu -and $wu.Status -eq 'Running') { return }
            foreach ($f in @($Before)) {
                if ($f -and (Test-Path -LiteralPath $f)) { Remove-Item -LiteralPath $f -Force -ErrorAction SilentlyContinue }
            }
        }
        Verify = { return $true }
        Revert = $null
    })

    $tweaks.Add((New-WinOptRegTweak -Id 'OPT-36' -Name 'Isolate File Explorer Folder Windows in Separate Process (>=16 GB RAM)' -Category 'Opt-In' -Tier 'Tier2B' `
        -Predicate { param($Env) if ($Env.RamGb -ge 15) { @{ Eligible = $true; Reason = 'OK' } } else { @{ Eligible = $false; Reason = 'Requires >=16 GB RAM' } } } `
        -Entries @(
            @{ Path = 'HKCU*\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced'; Name = 'SeparateProcess'; Type = 'DWord'; Value = 1 }
        )))

    # --- v4.0 Tier 2B Extended Laptop Battery Suite (OPT-EFF-01..04) ---
    $tweaks.Add((New-WinOptPowerTweak -Id 'OPT-EFF-01' -Name 'Disable CPU Turbo Boost on DC Battery (Silent Fans / Max Battery)' -Category 'Opt-In' -Tier 'Tier2B' `
        -SubgroupGuid '54533251-82be-4824-96c1-47b60b740d00' -SettingGuid 'be337238-0d82-4146-a960-4f3749d470c7' `
        -TargetValue 0 -ApplyAc $false -ApplyDc $true -Predicate $laptopBareMetal))

    $tweaks.Add(@{
        Id = 'OPT-EFF-02'; Name = 'DC Battery Display Dim (60s) & Energy Saver Brightness (50%)'; Category = 'Opt-In'; Tier = 'Tier2B'; Kind = 'PowerCfg'; Criticality = 'Standard'
        Predicate = $laptopBareMetal
        Detect = {
            param($Env)
            if ([string]::IsNullOrEmpty($Env.ActivePlanGuid)) { return @{ AlreadyOptimal = $false; SkipStatus = 'SKIPPED_ERROR'; SkipReason = 'No active power plan'; Before = $null } }
            $plan = [Guid]$Env.ActivePlanGuid
            $specs = @(
                @{ Sub = '7516b95f-f776-4464-8c53-06167f40cc99'; Set = '17aaa29b-8b43-4b94-aafe-35f64daaf1ee'; Target = 60 },
                @{ Sub = 'de830923-a562-41af-a086-e3a2c6bad2da'; Set = '13d09884-f74e-474a-a852-b6bde8ad03a8'; Target = 50 }
            )
            $items = @()
            $allOk = $true
            foreach ($sp in $specs) {
                $v = [WinOptNative]::ReadPowerValueIndex($plan, [Guid]$sp.Sub, [Guid]$sp.Set, $false)
                if ($v -ge 0) {
                    $items += @{ Sub = $sp.Sub; Set = $sp.Set; Dc = $v; Target = $sp.Target }
                    if ($v -ne $sp.Target) { $allOk = $false }
                }
            }
            if ($items.Count -eq 0) { return @{ AlreadyOptimal = $false; SkipStatus = 'SKIPPED_HARDWARE_UNSUPPORTED'; SkipReason = 'Display dim/ES brightness GUIDs not exposed'; Before = $null } }
            return @{ AlreadyOptimal = $allOk; Before = @{ Plan = $Env.ActivePlanGuid; Items = $items }; Reason = if ($allOk) { 'Already set' } else { 'Set DC dim=60s & Energy Saver brightness=50%' } }
        }
        Apply = {
            param($Env, $Before)
            foreach ($it in @($Before.Items)) {
                & powercfg.exe /setdcvalueindex $Before.Plan $it.Sub $it.Set ([uint32]$it.Target) | Out-Null
            }
            & powercfg.exe /setactive $Before.Plan | Out-Null
        }
        Verify = {
            param($Env)
            $plan = [Guid]$Env.ActivePlanGuid
            foreach ($sp in @(
                @{ Sub = '7516b95f-f776-4464-8c53-06167f40cc99'; Set = '17aaa29b-8b43-4b94-aafe-35f64daaf1ee'; Target = 60 },
                @{ Sub = 'de830923-a562-41af-a086-e3a2c6bad2da'; Set = '13d09884-f74e-474a-a852-b6bde8ad03a8'; Target = 50 }
            )) {
                $v = [WinOptNative]::ReadPowerValueIndex($plan, [Guid]$sp.Sub, [Guid]$sp.Set, $false)
                if ($v -ge 0 -and $v -ne $sp.Target) { return $false }
            }
            return $true
        }
        Revert = {
            param($Env, $Before)
            if ($Before -and $Before.Plan) {
                foreach ($it in @($Before.Items)) {
                    if ([int]$it.Dc -ge 0) { & powercfg.exe /setdcvalueindex $Before.Plan $it.Sub $it.Set ([uint32]$it.Dc) | Out-Null }
                }
                & powercfg.exe /setactive $Before.Plan | Out-Null
            }
        }
    })

    $tweaks.Add((New-WinOptPowerTweak -Id 'OPT-EFF-03' -Name 'DC Battery Wi-Fi Maximum Power Saving Mode' -Category 'Opt-In' -Tier 'Tier2B' `
        -SubgroupGuid '19cbb8fa-5279-450e-9fac-8a3d5fedd0c1' -SettingGuid '12bbebe6-58d6-4636-95bb-3217ef867c1a' `
        -TargetValue 3 -ApplyAc $false -ApplyDc $true -Predicate $laptopBareMetal))

    $tweaks.Add(@{
        Id = 'OPT-EFF-04'; Name = 'S0ix Hibernate After 30 Min Sleep on Battery (Zero Overnight Drain)'; Category = 'Opt-In'; Tier = 'Tier2B'; Kind = 'PowerCfg'; Criticality = 'Standard'
        Predicate = {
            param($Env)
            if ($Env.IsLaptop -and $Env.IsBareMetalX64 -and $Env.IsS0ix -and $Env.HiberFilePresent) { @{ Eligible = $true; Reason = 'OK' } } else { @{ Eligible = $false; Reason = 'S0ix laptops with Hibernate enabled only' } }
        }
        Detect = {
            param($Env)
            if ([string]::IsNullOrEmpty($Env.ActivePlanGuid)) { return @{ AlreadyOptimal = $false; SkipStatus = 'SKIPPED_ERROR'; SkipReason = 'No active power plan'; Before = $null } }
            $dc = [WinOptNative]::ReadPowerValueIndex([Guid]$Env.ActivePlanGuid, [Guid]'238c9fa8-0aad-41ed-83f4-97be242c8f20', [Guid]'9d7815a6-7ee4-497e-8888-515a05f02364', $false)
            if ($dc -lt 0) { return @{ AlreadyOptimal = $false; SkipStatus = 'SKIPPED_HARDWARE_UNSUPPORTED'; SkipReason = 'HIBERNATEIDLE GUID not exposed'; Before = $null } }
            $opt = ($dc -gt 0 -and $dc -le 1800)
            return @{ AlreadyOptimal = $opt; Before = @{ Plan = $Env.ActivePlanGuid; Dc = $dc }; Reason = if ($opt) { "Hibernate timeout already <=30m (${dc}s)" } else { "Set DC Hibernate-after-sleep=1800s (was ${dc}s)" } }
        }
        Apply = {
            param($Env, $Before)
            & powercfg.exe /setdcvalueindex $Before.Plan '238c9fa8-0aad-41ed-83f4-97be242c8f20' '9d7815a6-7ee4-497e-8888-515a05f02364' 1800 | Out-Null
            & powercfg.exe /setactive $Before.Plan | Out-Null
        }
        Verify = {
            param($Env)
            $dc = [WinOptNative]::ReadPowerValueIndex([Guid]$Env.ActivePlanGuid, [Guid]'238c9fa8-0aad-41ed-83f4-97be242c8f20', [Guid]'9d7815a6-7ee4-497e-8888-515a05f02364', $false)
            return ($dc -gt 0 -and $dc -le 1800)
        }
        Revert = {
            param($Env, $Before)
            if ($Before -and $Before.Dc -ge 0) {
                & powercfg.exe /setdcvalueindex $Before.Plan '238c9fa8-0aad-41ed-83f4-97be242c8f20' '9d7815a6-7ee4-497e-8888-515a05f02364' ([uint32]$Before.Dc) | Out-Null
                & powercfg.exe /setactive $Before.Plan | Out-Null
            }
        }
    })

    # --- v4.0 Tier 2B Security Hygiene Opt-Ins (OPT-SEC-02, OPT-SEC-04, OPT-SEC-05, OPT-SEC-PS2) ---
    $csBase = 'HKCU*\Software\Microsoft\Windows\CurrentVersion\CapabilityAccessManager\ConsentStore'
    $tweaks.Add((New-WinOptRegTweak -Id 'OPT-SEC-02' -Name 'Deny Personal UWP Data Access (Contacts/Email/Calendar/Calls/Chat)' -Category 'Opt-In' -Tier 'Tier2B' -Entries @(
        @{ Path = "$csBase\contacts"; Name = 'Value'; Type = 'String'; Value = 'Deny' },
        @{ Path = "$csBase\appointments"; Name = 'Value'; Type = 'String'; Value = 'Deny' },
        @{ Path = "$csBase\email"; Name = 'Value'; Type = 'String'; Value = 'Deny' },
        @{ Path = "$csBase\phoneCallHistory"; Name = 'Value'; Type = 'String'; Value = 'Deny' },
        @{ Path = "$csBase\chat"; Name = 'Value'; Type = 'String'; Value = 'Deny' }
    )))

    $tweaks.Add((New-WinOptRegTweak -Id 'OPT-SEC-04' -Name 'Hide Lock Screen Notification Toasts (Non-Locking)' -Category 'Opt-In' -Tier 'Tier2B' -Entries @(
        @{ Path = 'HKCU*\Software\Microsoft\Windows\CurrentVersion\Notifications\Settings'; Name = 'NOC_GLOBAL_SETTING_ALLOW_TOASTS_ABOVE_LOCK'; Type = 'DWord'; Value = 0 }
    )))

    $tweaks.Add(@{
        Id = 'OPT-SEC-05'; Name = 'Enable LSA Protection Without UEFI Lock (RunAsPPL=2, Win11 22H2+)'; Category = 'Opt-In'; Tier = 'Tier2B'; Kind = 'Custom'; Criticality = 'Standard'
        Predicate = {
            param($Env)
            if ($Env.BuildNumber -ge 22621 -and -not $Env.IsEnterpriseManaged) { @{ Eligible = $true; Reason = 'OK' } } else { @{ Eligible = $false; Reason = 'Win11 22H2+ non-MDM only' } }
        }
        Detect = {
            param($Env)
            $s = Get-WinOptRegSnapshot -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\Lsa' -Name 'RunAsPPL'
            # Never downgrade existing UEFI-locked RunAsPPL=1
            $opt = ($s.Existed -and $s.Type -eq 'DWord' -and [int]$s.Value -in @(1, 2))
            return @{ AlreadyOptimal = $opt; Before = $s; Reason = if ($opt) { "RunAsPPL already enabled ($($s.Value))" } else { 'Set RunAsPPL=2 (software-reversible LSA protection)' } }
        }
        Apply  = { param($Env, $Before) Set-WinOptRegValue -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\Lsa' -Name 'RunAsPPL' -Type 'DWord' -Value 2 }
        Verify = {
            param($Env)
            $s = Get-WinOptRegSnapshot -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\Lsa' -Name 'RunAsPPL'
            return ($s.Existed -and [int]$s.Value -in @(1, 2))
        }
        Revert = { param($Env, $Before) Restore-WinOptRegSnapshot -Snap $Before }
    })

    $tweaks.Add(@{
        Id = 'OPT-SEC-PS2'; Name = 'Disable Legacy PowerShell 2.0 Engine (Slow / Reboot Recommended)'; Category = 'Opt-In'; Tier = 'Tier2B'; Kind = 'Custom'; Criticality = 'Standard'
        Predicate = {
            param($Env)
            if ($Env.BuildNumber -lt 26100 -and -not $Env.IsEnterpriseManaged) { @{ Eligible = $true; Reason = 'OK' } } else { @{ Eligible = $false; Reason = 'Win10 / Win11 <24H2 non-MDM only' } }
        }
        Detect = {
            param($Env)
            try {
                $f = Get-WindowsOptionalFeature -Online -FeatureName 'MicrosoftWindowsPowerShellV2Root' -ErrorAction SilentlyContinue
                if (-not $f -or $f.State -ne 'Enabled') { return @{ AlreadyOptimal = $true; Before = $false; Reason = 'PowerShell 2.0 already disabled/absent' } }
                return @{ AlreadyOptimal = $false; Before = $true; Reason = 'Disable legacy PowerShell 2.0 optional feature' }
            } catch {
                return @{ AlreadyOptimal = $true; Before = $false; Reason = 'DISM feature query unavailable' }
            }
        }
        Apply  = { param($Env, $Before) Disable-WindowsOptionalFeature -Online -FeatureName 'MicrosoftWindowsPowerShellV2Root' -NoRestart -ErrorAction Stop | Out-Null }
        Verify = {
            param($Env)
            $f = Get-WindowsOptionalFeature -Online -FeatureName 'MicrosoftWindowsPowerShellV2Root' -ErrorAction SilentlyContinue
            return (-not $f -or $f.State -ne 'Enabled')
        }
        Revert = { param($Env, $Before) if ($Before) { try { Enable-WindowsOptionalFeature -Online -FeatureName 'MicrosoftWindowsPowerShellV2Root' -NoRestart -ErrorAction SilentlyContinue | Out-Null } catch {} } }
    })

    # =========================================================================
    # v5.0 TIER 2A: ZERO-TRADEOFF SILICON, ETHERNET, USB, SECURITY & PRIVACY
    # =========================================================================

    # V5-CPU-01: 3-Tier Hybrid (Meteor/Arrow/Lunar Lake) AC PERFEPP2 = 0 (Desktop)
    $tweaks.Add((New-WinOptPowerTweak -Id 'V5-CPU-01' -Name 'AC 3-Tier Hybrid P-Core PERFEPP2 = 0 (Desktop)' -Category 'Hardware Auto' -Tier 'Tier2A' `
        -SubgroupGuid '54533251-82be-4824-96c1-47b60b740d00' -SettingGuid '36687f9e-e3a5-4dbf-b1dc-15eb381c6865' `
        -TargetValue 0 -ApplyAc $true -ApplyDc $false `
        -Predicate { param($Env) if ($Env.IsDesktopNonS0ix -and $Env.EfficiencyClassCount -ge 3) { @{ Eligible = $true; Reason = 'OK' } } else { @{ Eligible = $false; Reason = '3-tier Hybrid desktop CPUs only' } } }))

    # V5-CPU-02: Repair disabled amd3dvcacheSvc on Dual-CCD X3D (strict CPU model regex)
    $tweaks.Add(@{
        Id = 'V5-CPU-02'; Name = 'Repair Disabled AMD 3D V-Cache Optimizer Service (Dual-CCD X3D)'; Category = 'Hardware Auto'; Tier = 'Tier2A'; Kind = 'Service'; Criticality = 'Standard'
        Predicate = {
            param($Env)
            if ($Env.CpuName -match '(7900X3D|7950X3D|9900X3D|9950X3D|7945HX3D|9955HX3D)') { @{ Eligible = $true; Reason = 'OK' } } else { @{ Eligible = $false; Reason = 'AMD Dual-CCD X3D CPUs only' } }
        }
        Detect = {
            param($Env)
            $s = if ($Env.PSObject.Properties['Cache'] -and $Env.Cache) { $Env.Cache.Services['amd3dvcacheSvc'] } else { Get-Service -Name 'amd3dvcacheSvc' -ErrorAction SilentlyContinue }
            if (-not $s) { return @{ AlreadyOptimal = $true; Before = $null; Reason = 'amd3dvcacheSvc not installed (flagged in Advisory)' } }
            $broken = ($s.StartType -eq 'Disabled')
            return @{ AlreadyOptimal = (-not $broken); Before = @{ StartType = [string]$s.StartType }; Reason = if ($broken) { 'Restore disabled amd3dvcacheSvc to Automatic' } else { 'amd3dvcacheSvc healthy' } }
        }
        Apply  = { param($Env, $Before) Set-Service -Name 'amd3dvcacheSvc' -StartupType Automatic -ErrorAction Stop; Start-Service -Name 'amd3dvcacheSvc' -ErrorAction SilentlyContinue }
        Verify = {
            param($Env)
            $s = Get-Service -Name 'amd3dvcacheSvc' -ErrorAction SilentlyContinue
            return (-not $s -or $s.StartType -ne 'Disabled')
        }
        Revert = { param($Env, $Before) if ($Before -and $Before.StartType) { Set-Service -Name 'amd3dvcacheSvc' -StartupType $Before.StartType -ErrorAction SilentlyContinue } }
    })

    # MEM-05: Repair disabled Memory Compression strictly on <=16 GB RAM rigs
    $tweaks.Add(@{
        Id = 'MEM-05'; Name = 'Repair Disabled Memory Compression (<=16 GB RAM Protection)'; Category = 'Memory & Storage'; Tier = 'Tier2A'; Kind = 'Custom'; Criticality = 'StorageCritical'
        Predicate = { param($Env) if ($Env.RamGb -gt 0 -and $Env.RamGb -le 16.5) { @{ Eligible = $true; Reason = 'OK' } } else { @{ Eligible = $false; Reason = 'Systems with <=16 GB RAM only' } } }
        Detect = {
            param($Env)
            if (-not (Get-Command 'Get-MMAgent' -ErrorAction SilentlyContinue)) { return @{ AlreadyOptimal = $true; Before = $null; Reason = 'MMAgent unavailable' } }
            $m = Get-MMAgent -ErrorAction SilentlyContinue
            if (-not $m) { return @{ AlreadyOptimal = $true; Before = $null; Reason = 'MMAgent query failed' } }
            return @{ AlreadyOptimal = [bool]$m.MemoryCompression; Before = [bool]$m.MemoryCompression; Reason = if ($m.MemoryCompression) { 'MemoryCompression active' } else { 'Re-enable MemoryCompression on <=16 GB RAM' } }
        }
        Apply  = { param($Env, $Before) Enable-MMAgent -MemoryCompression -ErrorAction Stop }
        Verify = { param($Env) return [bool](Get-MMAgent -ErrorAction SilentlyContinue).MemoryCompression }
        Revert = { param($Env, $Before) if (-not $Before) { Disable-MMAgent -MemoryCompression -ErrorAction SilentlyContinue } }
    })

    # HW-05B: Extended Desktop USB/HID SelectiveSuspendOn & AllowIdleIrpInD3 (excludes BT/USB4/TBT)
    $tweaks.Add(@{
        Id = 'HW-05B'; Name = 'Disable Extended Desktop USB/HID SelectiveSuspendOn & IdleIrp'; Category = 'Hardware Auto'; Tier = 'Tier2A'; Kind = 'Custom'; Criticality = 'Standard'
        Predicate = $desktopNonS0ix
        Detect = {
            param($Env)
            $pnp = if ($Env.PSObject.Properties['Cache'] -and $Env.Cache) { $Env.Cache.PnpOk } else { @(Get-PnpDevice -Status OK -ErrorAction SilentlyContinue) }
            $devs = @($pnp | Where-Object {
                ($_.InstanceId -like 'USB\VID_*' -or $_.InstanceId -like 'HID\VID_*') -and
                $_.Class -notin @('Bluetooth','USB4','Thunderbolt') -and
                $_.FriendlyName -notmatch 'Bluetooth|USB4|Thunderbolt'
            })
            $snaps = @()
            foreach ($d in $devs) {
                $dp = "HKLM:\SYSTEM\CurrentControlSet\Enum\$($d.InstanceId)\Device Parameters"
                if (Test-Path $dp) {
                    foreach ($vn in @('SelectiveSuspendOn','AllowIdleIrpInD3')) {
                        $s = Get-WinOptRegSnapshot -Path $dp -Name $vn
                        if ($s.Existed -and $s.Type -eq 'DWord' -and [int]$s.Value -ne 0) { $snaps += $s }
                    }
                }
            }
            return @{ AlreadyOptimal = ($snaps.Count -eq 0); Before = $snaps; Reason = if ($snaps.Count -gt 0) { "Disable extended suspend on $($snaps.Count) USB/HID key(s)" } else { 'Extended USB/HID suspend already optimal' } }
        }
        Apply  = { param($Env, $Before) foreach ($s in @($Before)) { Set-WinOptRegValue -Path $s.Path -Name $s.Name -Type 'DWord' -Value 0 } }
        Verify = {
            param($Env)
            $devs = @(Get-PnpDevice -Status OK -ErrorAction SilentlyContinue | Where-Object { ($_.InstanceId -like 'USB\VID_*' -or $_.InstanceId -like 'HID\VID_*') -and $_.Class -notin @('Bluetooth','USB4','Thunderbolt') })
            foreach ($d in $devs) {
                $dp = "HKLM:\SYSTEM\CurrentControlSet\Enum\$($d.InstanceId)\Device Parameters"
                if (Test-Path $dp) {
                    foreach ($vn in @('SelectiveSuspendOn','AllowIdleIrpInD3')) {
                        $s = Get-WinOptRegSnapshot -Path $dp -Name $vn
                        if ($s.Existed -and $s.Type -eq 'DWord' -and [int]$s.Value -ne 0) { return $false }
                    }
                }
            }
            return $true
        }
        Revert = { param($Env, $Before) foreach ($s in @($Before)) { Restore-WinOptRegSnapshot -Snap $s } }
    })

    # HW-ETH-02: Enable PCIe Ethernet NIC MSI/MSI-X Mode (zero live link drop, takes effect on reboot)
    $tweaks.Add(@{
        Id = 'HW-ETH-02'; Name = 'Enable PCIe Ethernet NIC MSI/MSI-X Interrupt Mode'; Category = 'Hardware Auto'; Tier = 'Tier2A'; Kind = 'Custom'; Criticality = 'NetworkCritical'
        Predicate = { param($Env) if ($Env.IsBareMetalX64) { @{ Eligible = $true; Reason = 'OK' } } else { @{ Eligible = $false; Reason = 'Bare-metal x64 only' } } }
        Detect = {
            param($Env)
            $nics = if ($Env.PSObject.Properties['Cache'] -and $Env.Cache) { $Env.Cache.UpNics } else { @(Get-NetAdapter -Physical -ErrorAction SilentlyContinue | Where-Object { $_.Status -eq 'Up' }) }
            $snaps = @()
            foreach ($n in @($nics)) {
                if (-not $n -or $n.PnPDeviceID -notmatch '^PCI\\VEN_' -or $n.MediaType -match '802\.11' -or $n.Name -match 'Wi-Fi|Wireless|WLAN') { continue }
                $mp = "HKLM:\SYSTEM\CurrentControlSet\Enum\$($n.PnPDeviceID)\Device Parameters\Interrupt Management\MessageSignaledInterruptProperties"
                if (Test-Path $mp) {
                    $s = Get-WinOptRegSnapshot -Path $mp -Name 'MSISupported'
                    if (-not ($s.Existed -and $s.Type -eq 'DWord' -and [int]$s.Value -eq 1)) { $snaps += $s }
                }
            }
            return @{ AlreadyOptimal = ($snaps.Count -eq 0); Before = $snaps; Reason = if ($snaps.Count -gt 0) { "Enable MSI mode on $($snaps.Count) PCIe Ethernet NIC(s)" } else { 'PCIe Ethernet MSI mode already active' } }
        }
        Apply  = { param($Env, $Before) foreach ($s in @($Before)) { Set-WinOptRegValue -Path $s.Path -Name 'MSISupported' -Type 'DWord' -Value 1 } }
        Verify = {
            param($Env)
            $nics = @(Get-NetAdapter -Physical -ErrorAction SilentlyContinue | Where-Object { $_.Status -eq 'Up' -and $_.PnPDeviceID -match '^PCI\\VEN_' -and $_.MediaType -notmatch '802\.11' -and $_.Name -notmatch 'Wi-Fi|Wireless|WLAN' })
            foreach ($n in $nics) {
                $mp = "HKLM:\SYSTEM\CurrentControlSet\Enum\$($n.PnPDeviceID)\Device Parameters\Interrupt Management\MessageSignaledInterruptProperties"
                if (Test-Path $mp) {
                    $s = Get-WinOptRegSnapshot -Path $mp -Name 'MSISupported'
                    if (-not ($s.Existed -and [int]$s.Value -eq 1)) { return $false }
                }
            }
            return $true
        }
        Revert = { param($Env, $Before) foreach ($s in @($Before)) { Restore-WinOptRegSnapshot -Snap $s } }
    })

    # HW-ETH-03: Scale single-queue PCIe Ethernet RSS off Core 0 (skip active RDP, wait link-up)
    $tweaks.Add(@{
        Id = 'HW-ETH-03'; Name = 'Scale Single-Queue PCIe Ethernet RSS Queues Off Core 0'; Category = 'Hardware Auto'; Tier = 'Tier2A'; Kind = 'Custom'; Criticality = 'NetworkCritical'
        Predicate = {
            param($Env)
            if (-not $Env.IsBareMetalX64 -or $Env.IsRdpActive -or $Env.PhysicalCores -lt 4) { return @{ Eligible = $false; Reason = 'Bare-metal >=4C non-RDP only' } }
            return @{ Eligible = $true; Reason = 'OK' }
        }
        Detect = {
            param($Env)
            $nics = if ($Env.PSObject.Properties['Cache'] -and $Env.Cache) { $Env.Cache.UpNics } else { @(Get-NetAdapter -Physical -ErrorAction SilentlyContinue | Where-Object { $_.Status -eq 'Up' }) }
            $fixes = @()
            foreach ($n in @($nics)) {
                if (-not $n -or $n.PnPDeviceID -notmatch '^PCI\\VEN_' -or $n.MediaType -match '802\.11' -or $n.Name -match 'Wi-Fi|Wireless|WLAN') { continue }
                $rss = Get-NetAdapterRss -Name $n.Name -ErrorAction SilentlyContinue
                if ($rss -and $rss.Enabled -and [int]$rss.NumberOfReceiveQueues -eq 1) {
                    $maxQ = if ($rss.PSObject.Properties['MaxProcessors'] -and $rss.MaxProcessors -gt 1) { [int]$rss.MaxProcessors } else { 2 }
                    $target = [math]::Min(4, [math]::Min($maxQ, [int][math]::Floor($Env.PhysicalCores / 2)))
                    if ($target -ge 2) {
                        $fixes += @{ Name = $n.Name; OldQ = [int]$rss.NumberOfReceiveQueues; TargetQ = $target }
                    }
                }
            }
            return @{ AlreadyOptimal = ($fixes.Count -eq 0); Before = $fixes; Reason = if ($fixes.Count -gt 0) { "Scale RSS queues on $($fixes.Count) PCIe Ethernet NIC(s)" } else { 'Ethernet RSS queues already >=2' } }
        }
        Apply = {
            param($Env, $Before)
            foreach ($f in @($Before)) {
                Set-NetAdapterRss -Name $f.Name -NumberOfReceiveQueues ([int]$f.TargetQ) -ErrorAction Stop
                for ($w = 0; $w -lt 12; $w++) {
                    Start-Sleep -Milliseconds 500
                    $cur = Get-NetAdapter -Name $f.Name -ErrorAction SilentlyContinue
                    if ($cur -and $cur.Status -eq 'Up') { break }
                }
            }
        }
        Verify = {
            param($Env)
            $nics = @(Get-NetAdapter -Physical -ErrorAction SilentlyContinue | Where-Object { $_.Status -eq 'Up' -and $_.PnPDeviceID -match '^PCI\\VEN_' -and $_.MediaType -notmatch '802\.11' -and $_.Name -notmatch 'Wi-Fi|Wireless|WLAN' })
            foreach ($n in $nics) {
                $rss = Get-NetAdapterRss -Name $n.Name -ErrorAction SilentlyContinue
                if ($rss -and $rss.Enabled -and [int]$rss.NumberOfReceiveQueues -eq 1) { return $false }
            }
            return $true
        }
        Revert = {
            param($Env, $Before)
            foreach ($f in @($Before)) { Set-NetAdapterRss -Name $f.Name -NumberOfReceiveQueues ([int]$f.OldQ) -ErrorAction SilentlyContinue }
        }
    })

    # SEC-2A-03: Block inbound Print Spooler Remote RPC (strictly zero locally shared printers, fail-closed)
    $tweaks.Add(@{
        Id = 'SEC-2A-03'; Name = 'Block Inbound Print Spooler Remote RPC (No Shared Printers)'; Category = 'Security Hygiene'; Tier = 'Tier2A'; Kind = 'Custom'; Criticality = 'Standard'
        Predicate = {
            param($Env)
            if ($Env.IsEnterpriseManaged) { return @{ Eligible = $false; Reason = 'Skipped on Domain/MDM' } }
            try {
                foreach ($pk in @(Get-ChildItem 'HKLM:\SYSTEM\CurrentControlSet\Control\Print\Printers' -ErrorAction SilentlyContinue)) {
                    $pr = Get-ItemProperty $pk.PSPath -ErrorAction SilentlyContinue
                    if ($pr -and (($pr.PSObject.Properties['Attributes'] -and (([int]$pr.Attributes -band 8) -ne 0)) -or ($pr.PSObject.Properties['ShareName'] -and -not [string]::IsNullOrWhiteSpace([string]$pr.ShareName)))) {
                        return @{ Eligible = $false; Reason = 'Locally shared printer detected' }
                    }
                }
            } catch {
                return @{ Eligible = $false; Reason = 'Printer share check failed closed' }
            }
            return @{ Eligible = $true; Reason = 'OK' }
        }
        Detect = {
            param($Env)
            $s = Get-WinOptRegSnapshot -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows NT\Printers' -Name 'RegisterSpoolerRemoteRpcEndPoint'
            $opt = ($s.Existed -and $s.Type -eq 'DWord' -and [int]$s.Value -eq 2)
            return @{ AlreadyOptimal = $opt; Before = $s; Reason = if ($opt) { 'Spooler Remote RPC already blocked' } else { 'Block inbound Spooler Remote RPC' } }
        }
        Apply  = { param($Env, $Before) Set-WinOptRegValue -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows NT\Printers' -Name 'RegisterSpoolerRemoteRpcEndPoint' -Type 'DWord' -Value 2 }
        Verify = { param($Env) return (Test-WinOptRegEqual -Snap (Get-WinOptRegSnapshot -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows NT\Printers' -Name 'RegisterSpoolerRemoteRpcEndPoint') -Type 'DWord' -Expected 2) }
        Revert = { param($Env, $Before) Restore-WinOptRegSnapshot -Snap $Before }
    })

    # PRV-2A-06: Adobe Acrobat/Reader 32-bit & 64-bit Telemetry Off (preserves updates/licensing)
    $tweaks.Add((New-WinOptRegTweak -Id 'PRV-2A-06' -Name 'Disable Adobe Acrobat/Reader Usage Telemetry (32 & 64-bit)' -Category 'Privacy & AI' -Tier 'Tier2A' `
        -Predicate {
            param($Env)
            $hasAdobe = (Test-Path 'HKLM:\SOFTWARE\Adobe\Adobe Acrobat') -or (Test-Path 'HKLM:\SOFTWARE\Adobe\Acrobat Reader') -or (Test-Path 'HKLM:\SOFTWARE\WOW6432Node\Adobe\Acrobat Reader')
            if ($hasAdobe) { @{ Eligible = $true; Reason = 'OK' } } else { @{ Eligible = $false; Reason = 'Adobe Acrobat/Reader not installed' } }
        } `
        -Entries @(
            @{ Path = 'HKLM:\SOFTWARE\Policies\Adobe\Adobe Acrobat\DC\FeatureLockDown'; Name = 'bUsageMeasurement'; Type = 'DWord'; Value = 0 },
            @{ Path = 'HKLM:\SOFTWARE\Policies\Adobe\Acrobat Reader\DC\FeatureLockDown'; Name = 'bUsageMeasurement'; Type = 'DWord'; Value = 0 },
            @{ Path = 'HKLM:\SOFTWARE\WOW6432Node\Policies\Adobe\Adobe Acrobat\DC\FeatureLockDown'; Name = 'bUsageMeasurement'; Type = 'DWord'; Value = 0 },
            @{ Path = 'HKLM:\SOFTWARE\WOW6432Node\Policies\Adobe\Acrobat Reader\DC\FeatureLockDown'; Name = 'bUsageMeasurement'; Type = 'DWord'; Value = 0 }
        )))

    # =========================================================================
    # v5.0 TIER 2B: EXPLICIT OPT-INS (BROWSERS, UX, STARTUP, NETWORK, INPUT)
    # =========================================================================

    # OPT-BRW-01: Firefox Enterprise Privacy/Pocket/AI Policy (bottom-up empty-key prune on revert!)
    $tweaks.Add(@{
        Id = 'OPT-BRW-01'; Name = 'Firefox Privacy, Pocket & GenAI Off (Official Mozilla Policy)'; Category = 'Opt-In'; Tier = 'Tier2B'; Kind = 'Custom'; Criticality = 'Standard'
        Predicate = {
            param($Env)
            if ($Env.IsEnterpriseManaged) { return @{ Eligible = $false; Reason = 'Skipped on Domain/MDM' } }
            $hasFf = (Test-Path 'HKLM:\SOFTWARE\Mozilla\Mozilla Firefox') -or (Test-Path 'HKLM:\SOFTWARE\WOW6432Node\Mozilla\Mozilla Firefox')
            if ($hasFf) { @{ Eligible = $true; Reason = 'OK' } } else { @{ Eligible = $false; Reason = 'Mozilla Firefox not installed' } }
        }
        Detect = {
            param($Env)
            $b = 'HKLM:\SOFTWARE\Policies\Mozilla\Firefox'
            $entries = @(
                @{ Path = $b; Name = 'DisableTelemetry'; Type = 'DWord'; Value = 1 },
                @{ Path = $b; Name = 'DisableFirefoxStudies'; Type = 'DWord'; Value = 1 },
                @{ Path = $b; Name = 'DisablePocket'; Type = 'DWord'; Value = 1 },
                @{ Path = "$b\FirefoxHome"; Name = 'SponsoredTopSites'; Type = 'DWord'; Value = 0 },
                @{ Path = "$b\FirefoxHome"; Name = 'SponsoredPocket'; Type = 'DWord'; Value = 0 },
                @{ Path = "$b\GenerativeAI"; Name = 'Enabled'; Type = 'DWord'; Value = 0 },
                @{ Path = "$b\UserMessaging"; Name = 'ExtensionRecommendations'; Type = 'DWord'; Value = 0 },
                @{ Path = "$b\UserMessaging"; Name = 'FeatureRecommendations'; Type = 'DWord'; Value = 0 }
            )
            $snaps = @(); $allOk = $true
            foreach ($e in $entries) {
                $s = Get-WinOptRegSnapshot -Path $e.Path -Name $e.Name
                $snaps += $s
                if (-not (Test-WinOptRegEqual -Snap $s -Type $e.Type -Expected $e.Value)) { $allOk = $false }
            }
            return @{ AlreadyOptimal = $allOk; Before = $snaps; Reason = if ($allOk) { 'Firefox policies already set' } else { 'Apply Firefox telemetry/Pocket/GenAI policies' } }
        }
        Apply = {
            param($Env, $Before)
            $b = 'HKLM:\SOFTWARE\Policies\Mozilla\Firefox'
            Set-WinOptRegValue -Path $b -Name 'DisableTelemetry' -Type 'DWord' -Value 1
            Set-WinOptRegValue -Path $b -Name 'DisableFirefoxStudies' -Type 'DWord' -Value 1
            Set-WinOptRegValue -Path $b -Name 'DisablePocket' -Type 'DWord' -Value 1
            Set-WinOptRegValue -Path "$b\FirefoxHome" -Name 'SponsoredTopSites' -Type 'DWord' -Value 0
            Set-WinOptRegValue -Path "$b\FirefoxHome" -Name 'SponsoredPocket' -Type 'DWord' -Value 0
            Set-WinOptRegValue -Path "$b\GenerativeAI" -Name 'Enabled' -Type 'DWord' -Value 0
            Set-WinOptRegValue -Path "$b\UserMessaging" -Name 'ExtensionRecommendations' -Type 'DWord' -Value 0
            Set-WinOptRegValue -Path "$b\UserMessaging" -Name 'FeatureRecommendations' -Type 'DWord' -Value 0
        }
        Verify = {
            param($Env)
            $b = 'HKLM:\SOFTWARE\Policies\Mozilla\Firefox'
            return ((Test-WinOptRegEqual -Snap (Get-WinOptRegSnapshot -Path $b -Name 'DisableTelemetry') -Type 'DWord' -Expected 1) -and
                    (Test-WinOptRegEqual -Snap (Get-WinOptRegSnapshot -Path "$b\GenerativeAI" -Name 'Enabled') -Type 'DWord' -Expected 0))
        }
        Revert = {
            param($Env, $Before)
            foreach ($s in @($Before)) { Restore-WinOptRegSnapshot -Snap $s }
            $b = 'HKLM:\SOFTWARE\Policies\Mozilla\Firefox'
            Remove-WinOptEmptyRegKeyTree -Paths @("$b\FirefoxHome","$b\GenerativeAI","$b\UserMessaging",$b,'HKLM:\SOFTWARE\Policies\Mozilla')
        }
    })

    # OPT-BRW-02: Chrome Local Gemini Nano Block & Privacy Sandbox Off (empty-key prune on revert, OTS HKCU*)
    $tweaks.Add(@{
        Id = 'OPT-BRW-02'; Name = 'Chrome Block Local Gemini Nano (2-4 GB) & Privacy Sandbox'; Category = 'Opt-In'; Tier = 'Tier2B'; Kind = 'Custom'; Criticality = 'Standard'
        Predicate = {
            param($Env)
            if ($Env.IsEnterpriseManaged) { return @{ Eligible = $false; Reason = 'Skipped on Domain/MDM' } }
            $uChrome = Resolve-WinOptRegPath -Path 'HKCU*\Software\Google\Chrome' -Env $Env
            $hasCh = (Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\App Paths\chrome.exe') -or (Test-Path $uChrome)
            if ($hasCh) { @{ Eligible = $true; Reason = 'OK' } } else { @{ Eligible = $false; Reason = 'Google Chrome not installed' } }
        }
        Detect = {
            param($Env)
            $b = 'HKLM:\SOFTWARE\Policies\Google\Chrome'
            $entries = @(
                @{ Path = $b; Name = 'GenAILocalFoundationalModelSettings'; Type = 'DWord'; Value = 1 },
                @{ Path = $b; Name = 'PrivacySandboxPromptEnabled'; Type = 'DWord'; Value = 0 },
                @{ Path = $b; Name = 'PrivacySandboxAdTopicsEnabled'; Type = 'DWord'; Value = 0 },
                @{ Path = $b; Name = 'PrivacySandboxSiteEnabledAdsEnabled'; Type = 'DWord'; Value = 0 },
                @{ Path = $b; Name = 'PrivacySandboxAdMeasurementEnabled'; Type = 'DWord'; Value = 0 }
            )
            $snaps = @(); $allOk = $true
            foreach ($e in $entries) {
                $s = Get-WinOptRegSnapshot -Path $e.Path -Name $e.Name
                $snaps += $s
                if (-not (Test-WinOptRegEqual -Snap $s -Type $e.Type -Expected $e.Value)) { $allOk = $false }
            }
            return @{ AlreadyOptimal = $allOk; Before = $snaps; Reason = if ($allOk) { 'Chrome AI/Privacy Sandbox policies set' } else { 'Block Chrome Gemini Nano & Privacy Sandbox' } }
        }
        Apply = {
            param($Env, $Before)
            $b = 'HKLM:\SOFTWARE\Policies\Google\Chrome'
            Set-WinOptRegValue -Path $b -Name 'GenAILocalFoundationalModelSettings' -Type 'DWord' -Value 1
            Set-WinOptRegValue -Path $b -Name 'PrivacySandboxPromptEnabled' -Type 'DWord' -Value 0
            Set-WinOptRegValue -Path $b -Name 'PrivacySandboxAdTopicsEnabled' -Type 'DWord' -Value 0
            Set-WinOptRegValue -Path $b -Name 'PrivacySandboxSiteEnabledAdsEnabled' -Type 'DWord' -Value 0
            Set-WinOptRegValue -Path $b -Name 'PrivacySandboxAdMeasurementEnabled' -Type 'DWord' -Value 0
        }
        Verify = {
            param($Env)
            $b = 'HKLM:\SOFTWARE\Policies\Google\Chrome'
            return (Test-WinOptRegEqual -Snap (Get-WinOptRegSnapshot -Path $b -Name 'GenAILocalFoundationalModelSettings') -Type 'DWord' -Expected 1)
        }
        Revert = {
            param($Env, $Before)
            foreach ($s in @($Before)) { Restore-WinOptRegSnapshot -Snap $s }
            Remove-WinOptEmptyRegKeyTree -Paths @('HKLM:\SOFTWARE\Policies\Google\Chrome','HKLM:\SOFTWARE\Policies\Google')
        }
    })

    # OPT-BRW-03: Brave Leo AI, Rewards, Wallet & VPN Debloat (empty-key prune on revert)
    $tweaks.Add(@{
        Id = 'OPT-BRW-03'; Name = 'Brave Disable Leo AI, Rewards, Wallet & VPN Bloat'; Category = 'Opt-In'; Tier = 'Tier2B'; Kind = 'Custom'; Criticality = 'Standard'
        Predicate = {
            param($Env)
            if ($Env.IsEnterpriseManaged) { return @{ Eligible = $false; Reason = 'Skipped on Domain/MDM' } }
            $uBrave = Resolve-WinOptRegPath -Path 'HKCU*\Software\BraveSoftware\Brave-Browser' -Env $Env
            $hasBr = (Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\App Paths\brave.exe') -or (Test-Path $uBrave)
            if ($hasBr) { @{ Eligible = $true; Reason = 'OK' } } else { @{ Eligible = $false; Reason = 'Brave Browser not installed' } }
        }
        Detect = {
            param($Env)
            $b = 'HKLM:\SOFTWARE\Policies\BraveSoftware\Brave'
            $entries = @(
                @{ Path = $b; Name = 'BraveAIChatEnabled'; Type = 'DWord'; Value = 0 },
                @{ Path = $b; Name = 'BraveRewardsDisabled'; Type = 'DWord'; Value = 1 },
                @{ Path = $b; Name = 'BraveWalletDisabled'; Type = 'DWord'; Value = 1 },
                @{ Path = $b; Name = 'BraveVPNDisabled'; Type = 'DWord'; Value = 1 }
            )
            $snaps = @(); $allOk = $true
            foreach ($e in $entries) {
                $s = Get-WinOptRegSnapshot -Path $e.Path -Name $e.Name
                $snaps += $s
                if (-not (Test-WinOptRegEqual -Snap $s -Type $e.Type -Expected $e.Value)) { $allOk = $false }
            }
            return @{ AlreadyOptimal = $allOk; Before = $snaps; Reason = if ($allOk) { 'Brave debloat policies set' } else { 'Disable Brave Leo/Rewards/Wallet/VPN' } }
        }
        Apply = {
            param($Env, $Before)
            $b = 'HKLM:\SOFTWARE\Policies\BraveSoftware\Brave'
            Set-WinOptRegValue -Path $b -Name 'BraveAIChatEnabled' -Type 'DWord' -Value 0
            Set-WinOptRegValue -Path $b -Name 'BraveRewardsDisabled' -Type 'DWord' -Value 1
            Set-WinOptRegValue -Path $b -Name 'BraveWalletDisabled' -Type 'DWord' -Value 1
            Set-WinOptRegValue -Path $b -Name 'BraveVPNDisabled' -Type 'DWord' -Value 1
        }
        Verify = {
            param($Env)
            return (Test-WinOptRegEqual -Snap (Get-WinOptRegSnapshot -Path 'HKLM:\SOFTWARE\Policies\BraveSoftware\Brave' -Name 'BraveAIChatEnabled') -Type 'DWord' -Expected 0)
        }
        Revert = {
            param($Env, $Before)
            foreach ($s in @($Before)) { Restore-WinOptRegSnapshot -Snap $s }
            Remove-WinOptEmptyRegKeyTree -Paths @('HKLM:\SOFTWARE\Policies\BraveSoftware\Brave','HKLM:\SOFTWARE\Policies\BraveSoftware')
        }
    })

    # OPT-UX-01: Win11 Classic Right-Click Context Menu (.GetValue('') verify + recursive CLSID delete on revert)
    $tweaks.Add(@{
        Id = 'OPT-UX-01'; Name = 'Restore Win11 Classic Right-Click Context Menu'; Category = 'Opt-In'; Tier = 'Tier2B'; Kind = 'Custom'; Criticality = 'Standard'
        Predicate = { param($Env) if ($Env.IsWin11) { @{ Eligible = $true; Reason = 'OK' } } else { @{ Eligible = $false; Reason = 'Windows 11 only' } } }
        Detect = {
            param($Env)
            $clsid = Resolve-WinOptRegPath -Path 'HKCU*\Software\Classes\CLSID\{86ca1aa0-34aa-4e8b-a509-50c905bae2a2}' -Env $Env
            $inproc = Join-Path $clsid 'InprocServer32'
            $existed = Test-Path $clsid
            $opt = $false
            if (Test-Path $inproc) {
                $k = Get-Item -Path $inproc -ErrorAction SilentlyContinue
                if ($k) {
                    $v = $k.GetValue('', $null)
                    if ($null -ne $v -and [string]$v -eq '') { $opt = $true }
                }
            }
            return @{ AlreadyOptimal = $opt; Before = @{ ClsidPath = $clsid; Existed = $existed }; Reason = if ($opt) { 'Classic context menu active' } else { 'Enable Win11 Classic Context Menu' } }
        }
        Apply = {
            param($Env, $Before)
            $inproc = Join-Path $Before.ClsidPath 'InprocServer32'
            if (-not (Test-Path $inproc)) { New-Item -Path $inproc -Force | Out-Null }
            Set-ItemProperty -Path $inproc -Name '(default)' -Value '' -Force | Out-Null
        }
        Verify = {
            param($Env)
            $inproc = Resolve-WinOptRegPath -Path 'HKCU*\Software\Classes\CLSID\{86ca1aa0-34aa-4e8b-a509-50c905bae2a2}\InprocServer32' -Env $Env
            if (-not (Test-Path $inproc)) { return $false }
            $k = Get-Item -Path $inproc -ErrorAction SilentlyContinue
            if (-not $k) { return $false }
            $v = $k.GetValue('', $null)
            return ($null -ne $v -and [string]$v -eq '')
        }
        Revert = {
            param($Env, $Before)
            if ($Before -and (-not $Before.Existed) -and $Before.ClsidPath -and (Test-Path $Before.ClsidPath)) {
                Remove-Item -Path $Before.ClsidPath -Recurse -Force -ErrorAction SilentlyContinue
            }
        }
    })

    # OPT-UX-02: Win11 Taskbar Declutter (SearchboxTaskbarMode=1 Icon-only, TaskView=0, Chat=0 on <26100)
    $tweaks.Add(@{
        Id = 'OPT-UX-02'; Name = 'Declutter Win11 Taskbar (Search Icon Only & Hide Task View)'; Category = 'Opt-In'; Tier = 'Tier2B'; Kind = 'Custom'; Criticality = 'Standard'
        Predicate = { param($Env) if ($Env.IsWin11) { @{ Eligible = $true; Reason = 'OK' } } else { @{ Eligible = $false; Reason = 'Windows 11 only' } } }
        Detect = {
            param($Env)
            $entries = @(
                @{ Path = (Resolve-WinOptRegPath -Path 'HKCU*\Software\Microsoft\Windows\CurrentVersion\Search' -Env $Env); Name = 'SearchboxTaskbarMode'; Type = 'DWord'; Value = 1 },
                @{ Path = (Resolve-WinOptRegPath -Path 'HKCU*\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' -Env $Env); Name = 'ShowTaskViewButton'; Type = 'DWord'; Value = 0 }
            )
            if ($Env.BuildNumber -lt 26100) {
                $entries += @{ Path = (Resolve-WinOptRegPath -Path 'HKCU*\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' -Env $Env); Name = 'TaskbarMn'; Type = 'DWord'; Value = 0 }
            }
            $snaps = @(); $allOk = $true
            foreach ($e in $entries) {
                $s = Get-WinOptRegSnapshot -Path $e.Path -Name $e.Name
                $snaps += $s
                if (-not (Test-WinOptRegEqual -Snap $s -Type $e.Type -Expected $e.Value)) { $allOk = $false }
            }
            return @{ AlreadyOptimal = $allOk; Before = $snaps; Reason = if ($allOk) { 'Taskbar already decluttered' } else { 'Declutter Win11 Taskbar' } }
        }
        Apply = {
            param($Env, $Before)
            Set-WinOptRegValue -Path (Resolve-WinOptRegPath -Path 'HKCU*\Software\Microsoft\Windows\CurrentVersion\Search' -Env $Env) -Name 'SearchboxTaskbarMode' -Type 'DWord' -Value 1
            Set-WinOptRegValue -Path (Resolve-WinOptRegPath -Path 'HKCU*\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' -Env $Env) -Name 'ShowTaskViewButton' -Type 'DWord' -Value 0
            if ($Env.BuildNumber -lt 26100) {
                Set-WinOptRegValue -Path (Resolve-WinOptRegPath -Path 'HKCU*\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' -Env $Env) -Name 'TaskbarMn' -Type 'DWord' -Value 0
            }
        }
        Verify = {
            param($Env)
            $ok1 = Test-WinOptRegEqual -Snap (Get-WinOptRegSnapshot -Path (Resolve-WinOptRegPath -Path 'HKCU*\Software\Microsoft\Windows\CurrentVersion\Search' -Env $Env) -Name 'SearchboxTaskbarMode') -Type 'DWord' -Expected 1
            $ok2 = Test-WinOptRegEqual -Snap (Get-WinOptRegSnapshot -Path (Resolve-WinOptRegPath -Path 'HKCU*\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' -Env $Env) -Name 'ShowTaskViewButton') -Type 'DWord' -Expected 0
            return ($ok1 -and $ok2)
        }
        Revert = { param($Env, $Before) foreach ($s in @($Before)) { Restore-WinOptRegSnapshot -Snap $s } }
    })

    # OPT-UX-03: Disable Remote SMB/NAS Network Folder Thumbnails
    $tweaks.Add((New-WinOptRegTweak -Id 'OPT-UX-03' -Name 'Disable Thumbnail Generation on Remote NAS/Network Shares' -Category 'Opt-In' -Tier 'Tier2B' -Entries @(
        @{ Path = 'HKCU*\Software\Policies\Microsoft\Windows\Explorer'; Name = 'DisableThumbsDBOnNetworkFolders'; Type = 'DWord'; Value = 1 }
    )))

    # OPT-BOOT-01: Non-Destructive StartupApproved Launcher Silencer (Base64 binary decode + OTS HKCU*)
    $tweaks.Add(@{
        Id = 'OPT-BOOT-01'; Name = 'Silence Game Launcher & Chat Auto-Start (Native Task Manager Toggle)'; Category = 'Opt-In'; Tier = 'Tier2B'; Kind = 'Custom'; Criticality = 'Standard'
        Predicate = $null
        Detect = {
            param($Env)
            $runPath = Resolve-WinOptRegPath -Path 'HKCU*\Software\Microsoft\Windows\CurrentVersion\Run' -Env $Env
            $appPath = Resolve-WinOptRegPath -Path 'HKCU*\Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run' -Env $Env
            $pat = '^(Steam|Discord|Spotify|EpicGamesLauncher|Battle\.net|EADesktop|Ubisoft\s*Connect|Overwolf|com\.overwolf\.)'
            $toDisable = @()
            if (Test-Path $runPath) {
                $props = (Get-Item $runPath -ErrorAction SilentlyContinue).GetValueNames()
                foreach ($vn in @($props)) {
                    if ($vn -match $pat) {
                        $s = Get-WinOptRegSnapshot -Path $appPath -Name $vn
                        $isDisabled = $false
                        if ($s.Existed -and $s.Type -eq 'Binary' -and $s.Value) {
                            $b = [Convert]::FromBase64String([string]$s.Value)
                            if ($b.Length -gt 0 -and (($b[0] -band 1) -eq 1)) { $isDisabled = $true }
                        }
                        if (-not $isDisabled) { $toDisable += $s }
                    }
                }
            }
            return @{ AlreadyOptimal = ($toDisable.Count -eq 0); Before = $toDisable; Reason = if ($toDisable.Count -gt 0) { "Silence $($toDisable.Count) launcher startup entry(ies) via StartupApproved" } else { 'Launcher auto-start entries already silenced' } }
        }
        Apply = {
            param($Env, $Before)
            $disBytes = [byte[]](3,0,0,0,0,0,0,0,0,0,0,0)
            foreach ($s in @($Before)) { Set-WinOptRegValue -Path $s.Path -Name $s.Name -Type 'Binary' -Value $disBytes }
        }
        Verify = {
            param($Env)
            $runPath = Resolve-WinOptRegPath -Path 'HKCU*\Software\Microsoft\Windows\CurrentVersion\Run' -Env $Env
            $appPath = Resolve-WinOptRegPath -Path 'HKCU*\Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run' -Env $Env
            $pat = '^(Steam|Discord|Spotify|EpicGamesLauncher|Battle\.net|EADesktop|Ubisoft\s*Connect|Overwolf|com\.overwolf\.)'
            if (Test-Path $runPath) {
                foreach ($vn in @((Get-Item $runPath -ErrorAction SilentlyContinue).GetValueNames())) {
                    if ($vn -match $pat) {
                        $s = Get-WinOptRegSnapshot -Path $appPath -Name $vn
                        if (-not ($s.Existed -and $s.Type -eq 'Binary' -and $s.Value)) { return $false }
                        $b = [Convert]::FromBase64String([string]$s.Value)
                        if ($b.Length -eq 0 -or (($b[0] -band 1) -ne 1)) { return $false }
                    }
                }
            }
            return $true
        }
        Revert = { param($Env, $Before) foreach ($s in @($Before)) { Restore-WinOptRegSnapshot -Snap $s } }
    })

    # OPT-BLOAT-01: Disable Third-Party Background Updater/Telemetry Scheduled Tasks (Adobe/Google/Opera/Overwolf)
    $tweaks.Add(@{
        Id = 'OPT-BLOAT-01'; Name = 'Disable Third-Party Updater & Telemetry Tasks (Adobe/Opera/Overwolf)'; Category = 'Opt-In'; Tier = 'Tier2B'; Kind = 'ScheduledTask'; Criticality = 'Standard'
        Predicate = $null
        Detect = {
            param($Env)
            $allT = if ($Env.PSObject.Properties['Cache'] -and $Env.Cache) { $Env.Cache.Tasks.Values } else { @(Get-ScheduledTask -ErrorAction SilentlyContinue) }
            $active = @()
            foreach ($t in @($allT)) {
                if ($t -and $t.State -ne 'Disabled' -and $t.TaskName -match '^(AdobeGCInvoker|Adobe Acrobat Update Task|Opera scheduled|Overwolf)') {
                    $active += @{ Path = $t.TaskPath; Name = $t.TaskName }
                }
            }
            return @{ AlreadyOptimal = ($active.Count -eq 0); Before = $active; Reason = if ($active.Count -gt 0) { "Disable $($active.Count) third-party updater/telemetry task(s)" } else { 'No active third-party updater tasks' } }
        }
        Apply  = { param($Env, $Before) foreach ($t in @($Before)) { Disable-ScheduledTask -TaskPath $t.Path -TaskName $t.Name -ErrorAction SilentlyContinue | Out-Null } }
        Verify = { return $true }
        Revert = { param($Env, $Before) foreach ($t in @($Before)) { Enable-ScheduledTask -TaskPath $t.Path -TaskName $t.Name -ErrorAction SilentlyContinue | Out-Null } }
    })

    # OPT-NET-05..10: Competitive Network & VPN Privacy Opt-Ins
    $tweaks.Add((New-WinOptRegTweak -Id 'OPT-NET-10' -Name 'Block Windows SMHNR Parallel DNS Leaks (VPN Users)' -Category 'Opt-In' -Tier 'Tier2B' -Criticality 'NetworkCritical' -Predicate $nonEnterprise2 -Entries @(
        @{ Path = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows NT\DNSClient'; Name = 'DisableSmartNameResolution'; Type = 'DWord'; Value = 1 }
    )))

    $tweaks.Add(@{
        Id = 'OPT-NET-05'; Name = 'Disable Ethernet Flow Control (Pause Frames, PCIe NICs)'; Category = 'Opt-In'; Tier = 'Tier2B'; Kind = 'Custom'; Criticality = 'NetworkCritical'
        Predicate = { param($Env) if ($Env.IsBareMetalX64 -and -not $Env.IsRdpActive) { @{ Eligible = $true; Reason = 'OK' } } else { @{ Eligible = $false; Reason = 'Bare-metal non-RDP only' } } }
        Detect = {
            param($Env)
            $nics = if ($Env.PSObject.Properties['Cache'] -and $Env.Cache) { $Env.Cache.UpNics } else { @(Get-NetAdapter -Physical -ErrorAction SilentlyContinue | Where-Object { $_.Status -eq 'Up' }) }
            $fixes = @()
            foreach ($n in @($nics)) {
                if (-not $n -or $n.PnPDeviceID -notmatch '^PCI\\VEN_' -or $n.MediaType -match '802\.11' -or $n.Name -match 'Wi-Fi|Wireless|WLAN') { continue }
                $p = Get-NetAdapterAdvancedProperty -Name $n.Name -RegistryKeyword '*FlowControl' -ErrorAction SilentlyContinue | Select-Object -First 1
                if ($p -and [string]$p.RegistryValue -ne '0') { $fixes += @{ Name = $n.Name; OldVal = [string]$p.RegistryValue } }
            }
            return @{ AlreadyOptimal = ($fixes.Count -eq 0); Before = $fixes; Reason = if ($fixes.Count -gt 0) { "Disable Flow Control on $($fixes.Count) PCIe Ethernet NIC(s)" } else { 'Flow Control already disabled' } }
        }
        Apply  = { param($Env, $Before) foreach ($f in @($Before)) { Set-NetAdapterAdvancedProperty -Name $f.Name -RegistryKeyword '*FlowControl' -RegistryValue '0' -ErrorAction SilentlyContinue } }
        Verify = {
            param($Env)
            foreach ($n in @(Get-NetAdapter -Physical -ErrorAction SilentlyContinue | Where-Object { $_.Status -eq 'Up' -and $_.PnPDeviceID -match '^PCI\\VEN_' -and $_.MediaType -notmatch '802\.11' -and $_.Name -notmatch 'Wi-Fi|Wireless|WLAN' })) {
                $p = Get-NetAdapterAdvancedProperty -Name $n.Name -RegistryKeyword '*FlowControl' -ErrorAction SilentlyContinue | Select-Object -First 1
                if ($p -and [string]$p.RegistryValue -ne '0') { return $false }
            }
            return $true
        }
        Revert = { param($Env, $Before) foreach ($f in @($Before)) { Set-NetAdapterAdvancedProperty -Name $f.Name -RegistryKeyword '*FlowControl' -RegistryValue $f.OldVal -ErrorAction SilentlyContinue } }
    })

    $tweaks.Add(@{
        Id = 'OPT-NET-06'; Name = 'Tune Ethernet Interrupt Moderation (Low >=2.5GbE / Off <=1GbE)'; Category = 'Opt-In'; Tier = 'Tier2B'; Kind = 'Custom'; Criticality = 'NetworkCritical'
        Predicate = { param($Env) if ($Env.IsBareMetalX64 -and -not $Env.IsRdpActive) { @{ Eligible = $true; Reason = 'OK' } } else { @{ Eligible = $false; Reason = 'Bare-metal non-RDP only' } } }
        Detect = {
            param($Env)
            $nics = if ($Env.PSObject.Properties['Cache'] -and $Env.Cache) { $Env.Cache.UpNics } else { @(Get-NetAdapter -Physical -ErrorAction SilentlyContinue | Where-Object { $_.Status -eq 'Up' }) }
            $fixes = @()
            foreach ($n in @($nics)) {
                if (-not $n -or $n.PnPDeviceID -notmatch '^PCI\\VEN_' -or $n.MediaType -match '802\.11' -or $n.Name -match 'Wi-Fi|Wireless|WLAN') { continue }
                $speedBps = [uint64]$n.ReceiveLinkSpeed
                if ($speedBps -ge ([uint64]2500000000)) {
                    $p = Get-NetAdapterAdvancedProperty -Name $n.Name -RegistryKeyword '*InterruptModerationRate' -ErrorAction SilentlyContinue | Select-Object -First 1
                    if ($p -and $p.ValidRegistryValues) {
                        $pos = @($p.ValidRegistryValues | ForEach-Object { $iv = 0; if ([int]::TryParse([string]$_, [ref]$iv) -and $iv -gt 0) { $iv } } | Sort-Object)
                        if ($pos.Count -gt 0 -and [string]$p.RegistryValue -ne [string]$pos[0]) {
                            $fixes += @{ Name = $n.Name; Keyword = '*InterruptModerationRate'; OldVal = [string]$p.RegistryValue; TargetVal = [string]$pos[0] }
                        }
                    }
                } else {
                    $p = Get-NetAdapterAdvancedProperty -Name $n.Name -RegistryKeyword '*InterruptModeration' -ErrorAction SilentlyContinue | Select-Object -First 1
                    if ($p -and [string]$p.RegistryValue -ne '0') {
                        $fixes += @{ Name = $n.Name; Keyword = '*InterruptModeration'; OldVal = [string]$p.RegistryValue; TargetVal = '0' }
                    }
                }
            }
            return @{ AlreadyOptimal = ($fixes.Count -eq 0); Before = $fixes; Reason = if ($fixes.Count -gt 0) { "Tune Interrupt Moderation on $($fixes.Count) PCIe Ethernet NIC(s)" } else { 'Interrupt Moderation already tuned' } }
        }
        Apply  = { param($Env, $Before) foreach ($f in @($Before)) { Set-NetAdapterAdvancedProperty -Name $f.Name -RegistryKeyword $f.Keyword -RegistryValue $f.TargetVal -ErrorAction SilentlyContinue } }
        Verify = { return $true }
        Revert = { param($Env, $Before) foreach ($f in @($Before)) { Set-NetAdapterAdvancedProperty -Name $f.Name -RegistryKeyword $f.Keyword -RegistryValue $f.OldVal -ErrorAction SilentlyContinue } }
    })

    $tweaks.Add((New-WinOptRegTweak -Id 'OPT-NET-07' -Name 'Disable mDNS Multicast Discovery (Breaks AirPrint/Chromecast)' -Category 'Opt-In' -Tier 'Tier2B' -Criticality 'NetworkCritical' -Predicate $nonEnterprise2 -Entries @(
        @{ Path = 'HKLM:\SYSTEM\CurrentControlSet\Services\Dnscache\Parameters'; Name = 'EnableMDNS'; Type = 'DWord'; Value = 0 }
    )))

    $tweaks.Add(@{
        Id = 'OPT-NET-08'; Name = 'Disable Ethernet LSOv2 Offload (Troubleshooting Only)'; Category = 'Opt-In'; Tier = 'Tier2B'; Kind = 'Custom'; Criticality = 'NetworkCritical'
        Predicate = { param($Env) if ($Env.IsBareMetalX64 -and -not $Env.IsRdpActive) { @{ Eligible = $true; Reason = 'OK' } } else { @{ Eligible = $false; Reason = 'Bare-metal non-RDP only' } } }
        Detect = {
            param($Env)
            $nics = if ($Env.PSObject.Properties['Cache'] -and $Env.Cache) { $Env.Cache.UpNics } else { @(Get-NetAdapter -Physical -ErrorAction SilentlyContinue | Where-Object { $_.Status -eq 'Up' }) }
            $fixes = @()
            foreach ($n in @($nics)) {
                if (-not $n -or $n.PnPDeviceID -notmatch '^PCI\\VEN_' -or $n.MediaType -match '802\.11' -or $n.Name -match 'Wi-Fi|Wireless|WLAN') { continue }
                $lso = Get-NetAdapterLso -Name $n.Name -ErrorAction SilentlyContinue
                if ($lso -and ($lso.V1IPv4Enabled -or $lso.IPv4Enabled -or $lso.IPv6Enabled)) {
                    $fixes += @{ Name = $n.Name; V4 = [bool]$lso.IPv4Enabled; V6 = [bool]$lso.IPv6Enabled }
                }
            }
            return @{ AlreadyOptimal = ($fixes.Count -eq 0); Before = $fixes; Reason = if ($fixes.Count -gt 0) { "Disable LSOv2 on $($fixes.Count) PCIe Ethernet NIC(s)" } else { 'LSOv2 already disabled' } }
        }
        Apply  = { param($Env, $Before) foreach ($f in @($Before)) { Disable-NetAdapterLso -Name $f.Name -IPv4 -IPv6 -ErrorAction SilentlyContinue | Out-Null } }
        Verify = { return $true }
        Revert = { param($Env, $Before) foreach ($f in @($Before)) { if ($f.V4) { Enable-NetAdapterLso -Name $f.Name -IPv4 -ErrorAction SilentlyContinue | Out-Null }; if ($f.V6) { Enable-NetAdapterLso -Name $f.Name -IPv6 -ErrorAction SilentlyContinue | Out-Null } } }
    })

    # OPT-NET-09 (Demoted from HW-ETH-04): Raise Undersized Ethernet RX/TX Ring Buffers to >=512
    $tweaks.Add(@{
        Id = 'OPT-NET-09'; Name = 'Raise Undersized Ethernet RX/TX Ring Buffers (<512 -> 512)'; Category = 'Opt-In'; Tier = 'Tier2B'; Kind = 'Custom'; Criticality = 'NetworkCritical'
        Predicate = { param($Env) if ($Env.IsBareMetalX64 -and -not $Env.IsRdpActive) { @{ Eligible = $true; Reason = 'OK' } } else { @{ Eligible = $false; Reason = 'Bare-metal non-RDP only' } } }
        Detect = {
            param($Env)
            $nics = if ($Env.PSObject.Properties['Cache'] -and $Env.Cache) { $Env.Cache.UpNics } else { @(Get-NetAdapter -Physical -ErrorAction SilentlyContinue | Where-Object { $_.Status -eq 'Up' }) }
            $fixes = @()
            foreach ($n in @($nics)) {
                if (-not $n -or $n.PnPDeviceID -notmatch '^PCI\\VEN_' -or $n.MediaType -match '802\.11' -or $n.Name -match 'Wi-Fi|Wireless|WLAN') { continue }
                foreach ($kw in @('*ReceiveBuffers','*TransmitBuffers')) {
                    $p = Get-NetAdapterAdvancedProperty -Name $n.Name -RegistryKeyword $kw -ErrorAction SilentlyContinue | Select-Object -First 1
                    if ($p) {
                        $cur = 0
                        if ([int]::TryParse([string]$p.RegistryValue, [ref]$cur) -and $cur -gt 0 -and $cur -lt 512) {
                            $maxV = if ($p.PSObject.Properties['NumericParameterMaxValue'] -and $p.NumericParameterMaxValue) { [int]$p.NumericParameterMaxValue } else { 512 }
                            $tgt = [math]::Min(512, $maxV)
                            if ($tgt -gt $cur) { $fixes += @{ Name = $n.Name; Keyword = $kw; OldVal = [string]$cur; TargetVal = [string]$tgt } }
                        }
                    }
                }
            }
            return @{ AlreadyOptimal = ($fixes.Count -eq 0); Before = $fixes; Reason = if ($fixes.Count -gt 0) { "Raise $($fixes.Count) undersized Ethernet ring buffer(s)" } else { 'Ethernet ring buffers already >=512' } }
        }
        Apply  = { param($Env, $Before) foreach ($f in @($Before)) { Set-NetAdapterAdvancedProperty -Name $f.Name -RegistryKeyword $f.Keyword -RegistryValue $f.TargetVal -ErrorAction SilentlyContinue } }
        Verify = { return $true }
        Revert = { param($Env, $Before) foreach ($f in @($Before)) { Set-NetAdapterAdvancedProperty -Name $f.Name -RegistryKeyword $f.Keyword -RegistryValue $f.OldVal -ErrorAction SilentlyContinue } }
    })

    # OPT-INP-01..02 & OPT-AUD-01: Keyboard Speed, Mouse Phantom Wake & BT A2DP Stereo Lock
    $tweaks.Add((New-WinOptRegTweak -Id 'OPT-INP-01' -Name 'Set Fastest Keyboard Repeat Rate (KeyboardSpeed=31)' -Category 'Opt-In' -Tier 'Tier2B' -Entries @(
        @{ Path = 'HKCU*\Control Panel\Keyboard'; Name = 'KeyboardSpeed'; Type = 'String'; Value = '31' }
    )))

    $tweaks.Add(@{
        Id = 'OPT-INP-02'; Name = 'Disable USB Mouse Phantom Sleep Wakeup (Keep Keyboard Wake)'; Category = 'Opt-In'; Tier = 'Tier2B'; Kind = 'Custom'; Criticality = 'Standard'
        Predicate = $desktopNonS0ix
        Detect = {
            param($Env)
            $mice = @(Get-PnpDevice -Class Mouse -Status OK -ErrorAction SilentlyContinue | Select-Object -ExpandProperty InstanceId)
            $wakes = @(Get-CimInstance -Namespace 'root\WMI' -ClassName 'MSPower_DeviceWakeEnable' -ErrorAction SilentlyContinue | Where-Object { $_.Enable -eq $true })
            $toDisable = @()
            foreach ($w in $wakes) {
                foreach ($m in $mice) {
                    if ($w.InstanceName -like "$m*") { $toDisable += [string]$w.InstanceName; break }
                }
            }
            return @{ AlreadyOptimal = ($toDisable.Count -eq 0); Before = $toDisable; Reason = if ($toDisable.Count -gt 0) { "Disable sleep wake on $($toDisable.Count) USB mouse(s)" } else { 'Mouse sleep wake already disabled' } }
        }
        Apply = {
            param($Env, $Before)
            foreach ($inst in @($Before)) {
                $obj = Get-CimInstance -Namespace 'root\WMI' -ClassName 'MSPower_DeviceWakeEnable' -ErrorAction SilentlyContinue | Where-Object { $_.InstanceName -eq $inst } | Select-Object -First 1
                if ($obj) { Set-CimInstance -InputObject $obj -Property @{ Enable = $false } -ErrorAction SilentlyContinue }
            }
        }
        Verify = { return $true }
        Revert = {
            param($Env, $Before)
            foreach ($inst in @($Before)) {
                $obj = Get-CimInstance -Namespace 'root\WMI' -ClassName 'MSPower_DeviceWakeEnable' -ErrorAction SilentlyContinue | Where-Object { $_.InstanceName -eq $inst } | Select-Object -First 1
                if ($obj) { Set-CimInstance -InputObject $obj -Property @{ Enable = $true } -ErrorAction SilentlyContinue }
            }
        }
    })

    $tweaks.Add(@{
        Id = 'OPT-AUD-01'; Name = 'Lock Bluetooth Headsets to A2DP Stereo (Disables BT Mic HFP)'; Category = 'Opt-In'; Tier = 'Tier2B'; Kind = 'Service'; Criticality = 'Standard'
        Predicate = $null
        Detect = {
            param($Env)
            $s = if ($Env.PSObject.Properties['Cache'] -and $Env.Cache) { $Env.Cache.Services['BTAGService'] } else { Get-Service -Name 'BTAGService' -ErrorAction SilentlyContinue }
            if (-not $s) { return @{ AlreadyOptimal = $true; Before = $null; Reason = 'BTAGService absent' } }
            $opt = ($s.StartType -eq 'Disabled')
            return @{ AlreadyOptimal = $opt; Before = @{ StartType = [string]$s.StartType }; Reason = if ($opt) { 'BTAGService already disabled' } else { 'Disable Bluetooth Audio Gateway (HFP mono mode)' } }
        }
        Apply  = { param($Env, $Before) Stop-Service -Name 'BTAGService' -Force -ErrorAction SilentlyContinue; Set-Service -Name 'BTAGService' -StartupType Disabled -ErrorAction Stop }
        Verify = { param($Env) $s = Get-Service -Name 'BTAGService' -ErrorAction SilentlyContinue; return (-not $s -or $s.StartType -eq 'Disabled') }
        Revert = { param($Env, $Before) if ($Before -and $Before.StartType) { Set-Service -Name 'BTAGService' -StartupType $Before.StartType -ErrorAction SilentlyContinue } }
    })

    # OPT-CPU-01, OPT-GPU-01, OPT-MEM-01..02, OPT-PRV-08..09
    $tweaks.Add((New-WinOptPowerTweak -Id 'OPT-CPU-01' -Name 'Unpark All Cores on AC (Hybrid/Multi-CCD Desktop Opt-In)' -Category 'Opt-In' -Tier 'Tier2B' `
        -SubgroupGuid '54533251-82be-4824-96c1-47b60b740d00' -SettingGuid '0cc5b647-c1df-4637-891a-dec35c318583' `
        -TargetValue 100 -ApplyAc $true -ApplyDc $false `
        -Predicate { param($Env) if ($Env.IsDesktopNonS0ix -and (-not $Env.IsDualCcdX3d) -and ($Env.IsHybridCpu -or $Env.PhysicalCores -gt 8)) { @{ Eligible = $true; Reason = 'OK' } } else { @{ Eligible = $false; Reason = 'Non-X3D Hybrid or >8C desktop only' } } }))

    $tweaks.Add(@{
        Id = 'OPT-GPU-01'; Name = 'Disable Win11 Automatic Color Management (ACM) Per-Monitor'; Category = 'Opt-In'; Tier = 'Tier2B'; Kind = 'Custom'; Criticality = 'DisplayCritical'
        Predicate = { param($Env) if ($Env.BuildNumber -ge 26100) { @{ Eligible = $true; Reason = 'OK' } } else { @{ Eligible = $false; Reason = 'Win11 24H2+ only' } } }
        Detect = {
            param($Env)
            $root = 'HKLM:\SYSTEM\CurrentControlSet\Control\GraphicsDrivers\MonitorDataStore'
            $snaps = @()
            if (Test-Path $root) {
                foreach ($k in @(Get-ChildItem -Path $root -ErrorAction SilentlyContinue)) {
                    $s = Get-WinOptRegSnapshot -Path $k.PSPath -Name 'AutoColorManagementEnabled'
                    if ($s.Existed -and $s.Type -eq 'DWord' -and [int]$s.Value -ne 0) { $snaps += $s }
                }
            }
            return @{ AlreadyOptimal = ($snaps.Count -eq 0); Before = $snaps; Reason = if ($snaps.Count -gt 0) { "Disable ACM on $($snaps.Count) display(s)" } else { 'ACM already disabled on all displays' } }
        }
        Apply  = { param($Env, $Before) foreach ($s in @($Before)) { Set-WinOptRegValue -Path $s.Path -Name 'AutoColorManagementEnabled' -Type 'DWord' -Value 0 } }
        Verify = {
            param($Env)
            $root = 'HKLM:\SYSTEM\CurrentControlSet\Control\GraphicsDrivers\MonitorDataStore'
            if (Test-Path $root) {
                foreach ($k in @(Get-ChildItem -Path $root -ErrorAction SilentlyContinue)) {
                    $s = Get-WinOptRegSnapshot -Path $k.PSPath -Name 'AutoColorManagementEnabled'
                    if ($s.Existed -and $s.Type -eq 'DWord' -and [int]$s.Value -ne 0) { return $false }
                }
            }
            return $true
        }
        Revert = { param($Env, $Before) foreach ($s in @($Before)) { Restore-WinOptRegSnapshot -Snap $s } }
    })

    $tweaks.Add(@{
        Id = 'OPT-MEM-01'; Name = 'Enable Chrome & Brave Recommended Memory Saver Policies'; Category = 'Opt-In'; Tier = 'Tier2B'; Kind = 'Custom'; Criticality = 'Standard'
        Predicate = $nonEnterprise2
        Detect = {
            param($Env)
            $targets = @()
            $uCh = Resolve-WinOptRegPath -Path 'HKCU*\Software\Google\Chrome' -Env $Env
            if ((Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\App Paths\chrome.exe') -or (Test-Path $uCh)) {
                $targets += 'HKLM:\SOFTWARE\Policies\Google\Chrome\Recommended'
            }
            $uBr = Resolve-WinOptRegPath -Path 'HKCU*\Software\BraveSoftware\Brave-Browser' -Env $Env
            if ((Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\App Paths\brave.exe') -or (Test-Path $uBr)) {
                $targets += 'HKLM:\SOFTWARE\Policies\BraveSoftware\Brave\Recommended'
            }
            if ($targets.Count -eq 0) { return @{ AlreadyOptimal = $true; Before = @(); Reason = 'Chrome/Brave not installed' } }
            $snaps = @(); $allOk = $true
            foreach ($p in $targets) {
                foreach ($e in @(@{ N='HighEfficiencyModeEnabled'; V=1 }, @{ N='MemorySaverModeSavings'; V=1 })) {
                    $s = Get-WinOptRegSnapshot -Path $p -Name $e.N
                    $snaps += $s
                    if (-not (Test-WinOptRegEqual -Snap $s -Type 'DWord' -Expected $e.V)) { $allOk = $false }
                }
            }
            return @{ AlreadyOptimal = $allOk; Before = $snaps; Reason = if ($allOk) { 'Browser Memory Saver already configured' } else { 'Enable Chrome/Brave Memory Saver Recommended policy' } }
        }
        Apply = {
            param($Env, $Before)
            foreach ($s in @($Before)) { Set-WinOptRegValue -Path $s.Path -Name $s.Name -Type 'DWord' -Value 1 }
        }
        Verify = {
            param($Env)
            $uCh = Resolve-WinOptRegPath -Path 'HKCU*\Software\Google\Chrome' -Env $Env
            if ((Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\App Paths\chrome.exe') -or (Test-Path $uCh)) {
                if (-not (Test-WinOptRegEqual -Snap (Get-WinOptRegSnapshot -Path 'HKLM:\SOFTWARE\Policies\Google\Chrome\Recommended' -Name 'HighEfficiencyModeEnabled') -Type 'DWord' -Expected 1)) { return $false }
            }
            $uBr = Resolve-WinOptRegPath -Path 'HKCU*\Software\BraveSoftware\Brave-Browser' -Env $Env
            if ((Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\App Paths\brave.exe') -or (Test-Path $uBr)) {
                if (-not (Test-WinOptRegEqual -Snap (Get-WinOptRegSnapshot -Path 'HKLM:\SOFTWARE\Policies\BraveSoftware\Brave\Recommended' -Name 'HighEfficiencyModeEnabled') -Type 'DWord' -Expected 1)) { return $false }
            }
            return $true
        }
        Revert = { param($Env, $Before) foreach ($s in @($Before)) { Restore-WinOptRegSnapshot -Snap $s } }
    })

    $tweaks.Add((New-WinOptRegTweak -Id 'OPT-MEM-02' -Name 'Cap Microsoft Edge Total RAM Usage (4096 MB Policy)' -Category 'Opt-In' -Tier 'Tier2B' -Predicate $nonEnterprise2 -Entries @(
        @{ Path = 'HKLM:\SOFTWARE\Policies\Microsoft\Edge'; Name = 'TotalMemoryLimitMb'; Type = 'DWord'; Value = 4096 }
    )))

    $tweaks.Add((New-WinOptRegTweak -Id 'OPT-PRV-08' -Name 'Disable Phone Link & Start Menu Mobile Companion' -Category 'Opt-In' -Tier 'Tier2B' -Predicate $nonEnterprise2 -Entries @(
        @{ Path = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\System'; Name = 'EnableMmx'; Type = 'DWord'; Value = 0 },
        @{ Path = 'HKCU*\Software\Microsoft\Windows\CurrentVersion\Start'; Name = 'ShowAllPinsList'; Type = 'DWord'; Value = 0 }
    )))

    $tweaks.Add((New-WinOptRegTweak -Id 'OPT-PRV-09' -Name 'Block OneDrive Known Folder Move (Desktop/Documents) Hijack' -Category 'Opt-In' -Tier 'Tier2B' -Predicate $nonEnterprise2 -Entries @(
        @{ Path = 'HKLM:\SOFTWARE\Policies\Microsoft\OneDrive'; Name = 'KFMBlockOptIn'; Type = 'DWord'; Value = 1 }
    )))

    return $tweaks.ToArray()
}

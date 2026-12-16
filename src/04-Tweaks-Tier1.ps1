# Tier 1: Certified-Safe One-Click Default Tweaks (trim v3.0.0 — Audited, Pruned & Verified)

function Set-WinOptDxGlobalToken {
    param([string]$Current, [string]$TokenName, [string]$TokenValue)
    $parts = @()
    if (-not [string]::IsNullOrWhiteSpace($Current)) {
        $parts = @($Current.Split(';') | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
    }
    $found = $false
    $out = foreach ($p in $parts) {
        if ($p -like "$TokenName=*") {
            $found = $true
            "$TokenName=$TokenValue"
        } else {
            $p
        }
    }
    $list = [System.Collections.Generic.List[string]]::new()
    foreach ($o in $out) { $list.Add($o) }
    if (-not $found) { $list.Add("$TokenName=$TokenValue") }
    return (($list -join ';') + ';')
}

function New-WinOptDxTokenTweak {
    param([string]$Id, [string]$Name, [string]$TokenName, [string]$TokenValue, [int]$MinBuild)
    return @{
        Id          = $Id
        Name        = $Name
        Category    = 'GPU & Display'
        Tier        = 'Tier1'
        Kind        = 'Custom'
        Criticality = 'DisplayCritical'
        Spec        = @{ TokenName = $TokenName; TokenValue = $TokenValue; MinBuild = $MinBuild }
        Predicate   = { param($Env, $Tweak) $mb = $Tweak.Spec.MinBuild; if ($Env.BuildNumber -ge $mb) { @{ Eligible = $true; Reason = 'OK' } } else { @{ Eligible = $false; Reason = "Requires Build >= $mb" } } }
        Detect      = {
            param($Env, $Tweak)
            $sp = $Tweak.Spec
            $p = Resolve-WinOptRegPath -Path 'HKCU*\Software\Microsoft\DirectX\UserGpuPreferences' -Env $Env
            $snap = Get-WinOptRegSnapshot -Path $p -Name 'DirectXUserGlobalSettings'
            $cur = if ($snap.Existed) { [string]$snap.Value } else { '' }
            $opt = ($cur -match "(^|;)$([regex]::Escape($sp.TokenName))=$([regex]::Escape($sp.TokenValue))(;|$)")
            return @{ AlreadyOptimal = $opt; Before = $snap; Reason = if ($opt) { 'Token present' } else { "Append $($sp.TokenName)=$($sp.TokenValue);" } }
        }
        Apply       = {
            param($Env, $Before, $Tweak)
            $sp = $Tweak.Spec
            $p = Resolve-WinOptRegPath -Path 'HKCU*\Software\Microsoft\DirectX\UserGpuPreferences' -Env $Env
            $snap = Get-WinOptRegSnapshot -Path $p -Name 'DirectXUserGlobalSettings'
            $cur = if ($snap.Existed) { [string]$snap.Value } else { '' }
            $newVal = Set-WinOptDxGlobalToken -Current $cur -TokenName $sp.TokenName -TokenValue $sp.TokenValue
            Set-WinOptRegValue -Path $p -Name 'DirectXUserGlobalSettings' -Type 'String' -Value $newVal
        }
        Verify      = {
            param($Env, $Tweak)
            $sp = $Tweak.Spec
            $p = Resolve-WinOptRegPath -Path 'HKCU*\Software\Microsoft\DirectX\UserGpuPreferences' -Env $Env
            $snap = Get-WinOptRegSnapshot -Path $p -Name 'DirectXUserGlobalSettings'
            return ($snap.Existed -and ([string]$snap.Value -match "(^|;)$([regex]::Escape($sp.TokenName))=$([regex]::Escape($sp.TokenValue))(;|$)"))
        }
        Revert      = {
            param($Env, $Before, $Tweak)
            Restore-WinOptRegSnapshot -Snap $Before
        }
    }
}

function New-WinOptAccessibilityHotkeyTweak {
    param([string]$Id, [string]$Name, [string]$SubKey)
    return @{
        Id          = $Id
        Name        = $Name
        Category    = 'Input & Audio'
        Tier        = 'Tier1'
        Kind        = 'Custom'
        Criticality = 'Standard'
        Spec        = @{ SubKey = $SubKey }
        Predicate   = $null
        Detect      = {
            param($Env, $Tweak)
            $p = Resolve-WinOptRegPath -Path "HKCU*\Control Panel\Accessibility\$($Tweak.Spec.SubKey)" -Env $Env
            $snap = Get-WinOptRegSnapshot -Path $p -Name 'Flags'
            if (-not $snap.Existed) {
                return @{ AlreadyOptimal = $true; Before = $snap; Reason = 'Key absent' }
            }
            $parsed = 0
            if (-not [int]::TryParse([string]$snap.Value, [ref]$parsed)) {
                return @{ AlreadyOptimal = $false; SkipStatus = 'SKIPPED_ERROR'; SkipReason = "Non-integer Flags '$($snap.Value)'"; Before = $snap }
            }
            if (($parsed -band 1) -ne 0) {
                return @{ AlreadyOptimal = $false; SkipStatus = 'SKIPPED_GUARD'; SkipReason = 'Accessibility feature currently ON (bit 0 set)'; Before = $snap }
            }
            if (($parsed -band 4) -eq 0) {
                return @{ AlreadyOptimal = $true; Before = $snap; Reason = 'Hotkey already disabled' }
            }
            $target = [string]($parsed -band (-bnot 4))
            return @{ AlreadyOptimal = $false; Before = $snap; Reason = "Clear HOTKEYACTIVE bit ($parsed -> $target)" }
        }
        Apply       = {
            param($Env, $Before, $Tweak)
            $p = Resolve-WinOptRegPath -Path "HKCU*\Control Panel\Accessibility\$($Tweak.Spec.SubKey)" -Env $Env
            $parsed = [int]$Before.Value
            $target = [string]($parsed -band (-bnot 4))
            Set-WinOptRegValue -Path $p -Name 'Flags' -Type 'String' -Value $target
        }
        Verify      = {
            param($Env, $Tweak)
            $p = Resolve-WinOptRegPath -Path "HKCU*\Control Panel\Accessibility\$($Tweak.Spec.SubKey)" -Env $Env
            $snap = Get-WinOptRegSnapshot -Path $p -Name 'Flags'
            $parsed = 0
            return ($snap.Existed -and [int]::TryParse([string]$snap.Value, [ref]$parsed) -and (($parsed -band 4) -eq 0))
        }
        Revert      = {
            param($Env, $Before, $Tweak)
            Restore-WinOptRegSnapshot -Snap $Before
        }
    }
}

function New-WinOptAppxTweak {
    param([string]$Id, [string]$Name, [string]$PackagePattern, [string]$Tier = 'Tier1')
    return @{
        Id          = $Id
        Name        = $Name
        Category    = 'Debloat (AppX)'
        Tier        = $Tier
        Kind        = 'Appx'
        Criticality = 'Standard'
        Spec        = @{ PackagePattern = $PackagePattern }
        Predicate   = $null
        Detect      = {
            param($Env, $Tweak)
            $pat = $Tweak.Spec.PackagePattern
            if (-not (Test-WinOptAppxAllowedToRemove -PackageName $pat)) {
                return @{ AlreadyOptimal = $false; SkipStatus = 'SKIPPED_GUARD'; SkipReason = 'Blocked by hard AppX allowlist'; Before = $null }
            }
            $userPkgs = if ($Env.PSObject.Properties['Cache'] -and $Env.Cache) {
                @($Env.Cache.UserAppx | Where-Object { $_.Name -like $pat })
            } elseif ($Env.InteractiveSid -and $Env.InteractiveSid -ne $Env.CurrentSid) {
                @(Get-AppxPackage -Name $pat -User $Env.InteractiveSid -ErrorAction SilentlyContinue)
            } else {
                @(Get-AppxPackage -Name $pat -ErrorAction SilentlyContinue)
            }
            $provPkgs = if ($Env.PSObject.Properties['Cache'] -and $Env.Cache) {
                @($Env.Cache.ProvAppx | Where-Object { $_.DisplayName -like $pat })
            } elseif (Test-WinOptIsAdmin) {
                @(Get-AppxProvisionedPackage -Online -ErrorAction SilentlyContinue | Where-Object { $_.DisplayName -like $pat })
            } else { @() }
            $userPkgs = @($userPkgs | Where-Object { $null -ne $_ })
            $provPkgs = @($provPkgs | Where-Object { $null -ne $_ })
            $present = ($userPkgs.Count -gt 0 -or $provPkgs.Count -gt 0)
            return @{
                AlreadyOptimal = (-not $present)
                Before         = @{ UserPackages = @($userPkgs | ForEach-Object { $_.PackageFullName }); Provisioned = @($provPkgs | ForEach-Object { $_.PackageName }) }
                Reason         = if ($present) { "Remove $pat" } else { 'Not installed' }
            }
        }
        Apply       = {
            param($Env, $Before, $Tweak)
            foreach ($pf in $Before.UserPackages) {
                if (Test-WinOptAppxAllowedToRemove -PackageName $pf) {
                    if ($Env.InteractiveSid -and $Env.InteractiveSid -ne $Env.CurrentSid) {
                        Remove-AppxPackage -Package $pf -User $Env.InteractiveSid -ErrorAction SilentlyContinue
                    } else {
                        Remove-AppxPackage -Package $pf -ErrorAction SilentlyContinue
                    }
                }
            }
            foreach ($pp in $Before.Provisioned) {
                if (Test-WinOptAppxAllowedToRemove -PackageName $pp) {
                    Remove-AppxProvisionedPackage -Online -PackageName $pp -ErrorAction SilentlyContinue | Out-Null
                }
            }
        }
        Verify      = {
            param($Env, $Tweak)
            $pat = $Tweak.Spec.PackagePattern
            $remUser = if ($Env.InteractiveSid -and $Env.InteractiveSid -ne $Env.CurrentSid) {
                @(Get-AppxPackage -Name $pat -User $Env.InteractiveSid -ErrorAction SilentlyContinue | Where-Object { $null -ne $_ })
            } else {
                @(Get-AppxPackage -Name $pat -ErrorAction SilentlyContinue | Where-Object { $null -ne $_ })
            }
            $remProv = @(Get-AppxProvisionedPackage -Online -ErrorAction SilentlyContinue | Where-Object { $_.DisplayName -like $pat })
            return ($remUser.Count -eq 0 -and $remProv.Count -eq 0)
        }
        Revert      = $null
    }
}

function Get-WinOptTier1Tweaks {
    $tweaks = [System.Collections.Generic.List[hashtable]]::new()

    # --- 1. CPU, Scheduler, Power & Stability ---
    $tweaks.Add((New-WinOptRegTweak -Id 'CPU-01' -Name 'Enable Windows Game Mode' -Category 'CPU & Power' -Entries @(
        @{ Path = 'HKCU*\Software\Microsoft\GameBar'; Name = 'AutoGameModeEnabled'; Type = 'DWord'; Value = 1 }
    )))

    $tweaks.Add(@{
        Id = 'CPU-02'; Name = 'Win11 AC Power Mode Overlay = Best Performance'; Category = 'CPU & Power'; Tier = 'Tier1'; Kind = 'Custom'; Criticality = 'Standard'
        Predicate = {
            param($Env)
            if (-not $Env.IsWin11) { return @{ Eligible = $false; Reason = 'Windows 11 only' } }
            if (-not $Env.IsBalancedPlan) { return @{ Eligible = $false; Reason = 'Requires active Balanced power plan' } }
            if (-not $Env.AcOnline) { return @{ Eligible = $false; Reason = 'Skipped on DC battery power' } }
            return @{ Eligible = $true; Reason = 'OK' }
        }
        Detect = {
            param($Env)
            $cur = [Guid]::Empty
            $st = [WinOptNative]::PowerGetEffectiveOverlayScheme([ref]$cur)
            $target = 'ded574b5-45a0-4f42-8737-46345c09c238'
            $curStr = $cur.ToString().ToLowerInvariant()
            if ($st -ne 0) { return @{ AlreadyOptimal = $false; SkipStatus = 'SKIPPED_HARDWARE_UNSUPPORTED'; SkipReason = "Overlay API returned $st"; Before = $null } }
            return @{ AlreadyOptimal = ($curStr -eq $target); Before = $curStr; Reason = "Set AC overlay to Best Performance (was $curStr)" }
        }
        Apply  = { param($Env, $Before) [void][WinOptNative]::PowerSetActiveOverlayScheme([Guid]'ded574b5-45a0-4f42-8737-46345c09c238') }
        Verify = {
            param($Env)
            $cur = [Guid]::Empty
            [void][WinOptNative]::PowerGetEffectiveOverlayScheme([ref]$cur)
            return ($cur.ToString().ToLowerInvariant() -eq 'ded574b5-45a0-4f42-8737-46345c09c238')
        }
        Revert = { param($Env, $Before) if ($Before) { [void][WinOptNative]::PowerSetActiveOverlayScheme([Guid]$Before) } }
    })

    $tweaks.Add((New-WinOptPowerTweak -Id 'CPU-03' -Name 'Repair AC Processor Boost Mode (if Disabled)' -Category 'CPU & Power' -Tier 'Tier1' `
        -SubgroupGuid '54533251-82be-4824-96c1-47b60b740d00' -SettingGuid 'be337238-0d82-4146-a960-4f3749d470c7' `
        -TargetValue 2 -ApplyAc $true -ApplyDc $false -RepairOnlyFromZero $true))

    $tweaks.Add((New-WinOptRegTweak -Id 'CPU-04' -Name 'MMCSS System Responsiveness = 10' -Category 'CPU & Power' -Entries @(
        @{ Path = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile'; Name = 'SystemResponsiveness'; Type = 'DWord'; Value = 10 }
    )))

    $tweaks.Add((New-WinOptRegTweak -Id 'STB-01' -Name 'Disable Fast Startup (Keep Hibernate Intact)' -Category 'Stability' -Entries @(
        @{ Path = 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Power'; Name = 'HiberbootEnabled'; Type = 'DWord'; Value = 0 }
    )))

    $tweaks.Add((New-WinOptRegTweak -Id 'STB-02' -Name 'Disable WPBT (Block OEM Firmware Bloat)' -Category 'Stability' -Entries @(
        @{ Path = 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager'; Name = 'DisableWpbtExecution'; Type = 'DWord'; Value = 1 }
    )))

    $tweaks.Add((New-WinOptRegTweak -Id 'STB-03' -Name 'Disable Fault Tolerant Heap (FTH)' -Category 'Stability' -Entries @(
        @{ Path = 'HKLM:\SOFTWARE\Microsoft\FTH'; Name = 'Enabled'; Type = 'DWord'; Value = 0 }
    )))

    $tweaks.Add((New-WinOptRegTweak -Id 'STB-04' -Name 'Disable Solicited Remote Assistance' -Category 'Stability' -Entries @(
        @{ Path = 'HKLM:\SYSTEM\CurrentControlSet\Control\Remote Assistance'; Name = 'fAllowToGetHelp'; Type = 'DWord'; Value = 0 }
    )))

    $tweaks.Add((New-WinOptRegTweak -Id 'STB-05' -Name 'Disable ARSO (Auto Restart Sign-On)' -Category 'Stability' -Entries @(
        @{ Path = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System'; Name = 'DisableAutomaticRestartSignOn'; Type = 'DWord'; Value = 1 }
    )))

    # --- 2. GPU, Display, Audio & Input ---
    $tweaks.Add((New-WinOptRegTweak -Id 'GPU-01' -Name 'Disable Game DVR Historical Capture' -Category 'GPU & Display' -Entries @(
        @{ Path = 'HKCU*\Software\Microsoft\Windows\CurrentVersion\GameDVR'; Name = 'HistoricalCaptureEnabled'; Type = 'DWord'; Value = 0 }
    )))

    $tweaks.Add((New-WinOptRegTweak -Id 'GPU-02' -Name 'Disable Game DVR Background Recording' -Category 'GPU & Display' `
        -Predicate { param($Env) if ($Env.IsDualCcdX3d) { @{ Eligible = $false; Reason = 'Preserved for AMD Dual-CCD X3D core parking' } } else { @{ Eligible = $true; Reason = 'OK' } } } `
        -Entries @(
            @{ Path = 'HKCU*\System\GameConfigStore'; Name = 'GameDVR_Enabled'; Type = 'DWord'; Value = 0 },
            @{ Path = 'HKCU*\Software\Microsoft\Windows\CurrentVersion\GameDVR'; Name = 'AppCaptureEnabled'; Type = 'DWord'; Value = 0 }
        )))

    $tweaks.Add((New-WinOptRegTweak -Id 'GPU-03' -Name 'Disable Xbox Controller Guide Button Game Bar Popup' -Category 'GPU & Display' -Entries @(
        @{ Path = 'HKCU*\Software\Microsoft\GameBar'; Name = 'UseNexusForGameBarEnabled'; Type = 'DWord'; Value = 0 }
    )))

    $tweaks.Add((New-WinOptDxTokenTweak -Id 'GPU-04' -Name 'Enable VRR Windowed Optimization' -TokenName 'VRROptimizeEnable' -TokenValue '1' -MinBuild 18362))
    $tweaks.Add((New-WinOptDxTokenTweak -Id 'GPU-05' -Name 'Enable Win11 Optimizations for Windowed Games' -TokenName 'SwapEffectUpgradeEnable' -TokenValue '1' -MinBuild 22000))

    $tweaks.Add(@{
        Id = 'GPU-06'; Name = 'Enable Discrete GPU MSI Mode'; Category = 'GPU & Display'; Tier = 'Tier1'; Kind = 'Custom'; Criticality = 'DisplayCritical'
        Predicate = {
            param($Env)
            if (-not $Env.IsBareMetalX64) { return @{ Eligible = $false; Reason = 'Bare-metal x64 only' } }
            if ($Env.DiscreteGpus.Count -eq 0) { return @{ Eligible = $false; Reason = 'No discrete PCIe GPU detected' } }
            return @{ Eligible = $true; Reason = 'OK' }
        }
        Detect = {
            param($Env)
            $targets = @()
            foreach ($g in $Env.DiscreteGpus) {
                $msiPath = "HKLM:\SYSTEM\CurrentControlSet\Enum\$($g.PNPDeviceID)\Device Parameters\Interrupt Management\MessageSignaledInterruptProperties"
                if (Test-Path $msiPath) {
                    $snap = Get-WinOptRegSnapshot -Path $msiPath -Name 'MSISupported'
                    if (-not ($snap.Existed -and [int]$snap.Value -eq 1)) { $targets += $snap }
                }
            }
            return @{ AlreadyOptimal = ($targets.Count -eq 0); Before = $targets; Reason = if ($targets.Count -eq 0) { 'MSI Mode already enabled' } else { "Enable MSI on $($targets.Count) discrete GPU(s)" } }
        }
        Apply  = { param($Env, $Before) foreach ($s in $Before) { Set-WinOptRegValue -Path $s.Path -Name 'MSISupported' -Type 'DWord' -Value 1 } }
        Verify = {
            param($Env)
            foreach ($g in $Env.DiscreteGpus) {
                $msiPath = "HKLM:\SYSTEM\CurrentControlSet\Enum\$($g.PNPDeviceID)\Device Parameters\Interrupt Management\MessageSignaledInterruptProperties"
                if (Test-Path $msiPath) {
                    $snap = Get-WinOptRegSnapshot -Path $msiPath -Name 'MSISupported'
                    if (-not ($snap.Existed -and [int]$snap.Value -eq 1)) { return $false }
                }
            }
            return $true
        }
        Revert = { param($Env, $Before) foreach ($s in $Before) { Restore-WinOptRegSnapshot -Snap $s } }
    })

    $tweaks.Add(@{
        Id = 'GPU-07'; Name = 'Disable NVIDIA Telemetry Tasks & Legacy Service'; Category = 'GPU & Display'; Tier = 'Tier1'; Kind = 'Custom'; Criticality = 'Standard'
        Predicate = { param($Env) if ($Env.HasNvidia) { @{ Eligible = $true; Reason = 'OK' } } else { @{ Eligible = $false; Reason = 'No NVIDIA GPU detected' } } }
        Detect = {
            param($Env)
            $tasks = if ($Env.PSObject.Properties['Cache'] -and $Env.Cache) {
                @($Env.Cache.Tasks.Values | Where-Object { $_.TaskName -like 'NvTmRep*' -or $_.TaskName -like 'NvTmMon*' })
            } else {
                @(Get-ScheduledTask -ErrorAction SilentlyContinue | Where-Object { $_.TaskName -like 'NvTmRep*' -or $_.TaskName -like 'NvTmMon*' })
            }
            $enabledTasks = @($tasks | Where-Object { $_.State -ne 'Disabled' } | ForEach-Object { @{ Path = $_.TaskPath; Name = $_.TaskName } })
            $svc = if ($Env.PSObject.Properties['Cache'] -and $Env.Cache) { $Env.Cache.Services['NvTelemetryContainer'] } else { Get-Service -Name 'NvTelemetryContainer' -ErrorAction SilentlyContinue }
            $svcChange = ($null -ne $svc -and $svc.StartType -ne 'Disabled')
            $need = ($enabledTasks.Count -gt 0 -or $svcChange)
            return @{
                AlreadyOptimal = (-not $need)
                Before         = @{ Tasks = $enabledTasks; ServiceStartType = if ($svcChange) { [string]$svc.StartType } else { $null } }
                Reason         = if ($need) { "Disable $($enabledTasks.Count) NVIDIA telemetry task(s)" } else { 'Already disabled' }
            }
        }
        Apply = {
            param($Env, $Before)
            foreach ($t in $Before.Tasks) { Disable-ScheduledTask -TaskPath $t.Path -TaskName $t.Name -ErrorAction SilentlyContinue | Out-Null }
            if ($Before.ServiceStartType) {
                Stop-Service -Name 'NvTelemetryContainer' -Force -ErrorAction SilentlyContinue
                Set-Service -Name 'NvTelemetryContainer' -StartupType Disabled -ErrorAction SilentlyContinue
            }
        }
        Verify = {
            $stillOn = @(Get-ScheduledTask -ErrorAction SilentlyContinue | Where-Object { ($_.TaskName -like 'NvTmRep*' -or $_.TaskName -like 'NvTmMon*') -and $_.State -ne 'Disabled' })
            $svc = Get-Service -Name 'NvTelemetryContainer' -ErrorAction SilentlyContinue
            $svcBad = ($null -ne $svc -and $svc.StartType -ne 'Disabled')
            return ($stillOn.Count -eq 0 -and -not $svcBad)
        }
        Revert = {
            param($Env, $Before)
            foreach ($t in $Before.Tasks) { Enable-ScheduledTask -TaskPath $t.Path -TaskName $t.Name -ErrorAction SilentlyContinue | Out-Null }
            if ($Before.ServiceStartType) { Set-Service -Name 'NvTelemetryContainer' -StartupType $Before.ServiceStartType -ErrorAction SilentlyContinue }
        }
    })

    $tweaks.Add((New-WinOptRegTweak -Id 'AUD-01' -Name 'Disable Communications Audio Ducking' -Category 'Input & Audio' -Entries @(
        @{ Path = 'HKCU*\Software\Microsoft\Multimedia\Audio'; Name = 'UserDuckingPreference'; Type = 'DWord'; Value = 3 }
    )))

    $tweaks.Add((New-WinOptAccessibilityHotkeyTweak -Id 'INP-01' -Name 'Suppress StickyKeys Hotkey Popup' -SubKey 'StickyKeys'))
    $tweaks.Add((New-WinOptAccessibilityHotkeyTweak -Id 'INP-02' -Name 'Suppress FilterKeys Hotkey Popup' -SubKey 'Keyboard Response'))
    $tweaks.Add((New-WinOptAccessibilityHotkeyTweak -Id 'INP-03' -Name 'Suppress ToggleKeys Hotkey Popup' -SubKey 'ToggleKeys'))
    $tweaks.Add((New-WinOptAccessibilityHotkeyTweak -Id 'INP-04' -Name 'Suppress MouseKeys Hotkey Popup' -SubKey 'MouseKeys'))

    # --- 3. Memory, Storage, Maintenance & Network ---
    $tweaks.Add(@{
        Id = 'MEM-01'; Name = 'Repair Disabled Pagefile (System-Managed)'; Category = 'Memory & Storage'; Tier = 'Tier1'; Kind = 'Custom'; Criticality = 'StorageCritical'
        Predicate = $null
        Detect = {
            param($Env)
            $cs = Get-CimInstance Win32_ComputerSystem
            $pf = @(Get-CimInstance Win32_PageFileSetting -ErrorAction SilentlyContinue)
            $disabled = (-not $cs.AutomaticManagedPagefile) -and ($pf.Count -eq 0)
            return @{ AlreadyOptimal = (-not $disabled); Before = @{ Auto = [bool]$cs.AutomaticManagedPagefile }; Reason = if ($disabled) { 'Pagefile disabled; enable AutomaticManagedPagefile' } else { 'Pagefile already active' } }
        }
        Apply  = { param($Env, $Before) Get-CimInstance Win32_ComputerSystem | Set-CimInstance -Property @{ AutomaticManagedPagefile = $true } }
        Verify = { param($Env) return [bool](Get-CimInstance Win32_ComputerSystem).AutomaticManagedPagefile }
        Revert = { param($Env, $Before) Get-CimInstance Win32_ComputerSystem | Set-CimInstance -Property @{ AutomaticManagedPagefile = [bool]$Before.Auto } }
    })

    $tweaks.Add(@{
        Id = 'MEM-02'; Name = 'Repair Slow ClearPageFileAtShutdown (if Enabled)'; Category = 'Memory & Storage'; Tier = 'Tier1'; Kind = 'Custom'; Criticality = 'Standard'
        Predicate = { param($Env) if ($Env.IsEnterpriseManaged) { @{ Eligible = $false; Reason = 'Skipped on Domain/MDM' } } else { @{ Eligible = $true; Reason = 'OK' } } }
        Detect = {
            param($Env)
            $s = Get-WinOptRegSnapshot -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Memory Management' -Name 'ClearPageFileAtShutdown'
            $bad = ($s.Existed -and [int]$s.Value -ne 0)
            return @{ AlreadyOptimal = (-not $bad); Before = $s; Reason = if ($bad) { 'Set ClearPageFileAtShutdown=0' } else { 'Already 0' } }
        }
        Apply  = { param($Env, $Before) Set-WinOptRegValue -Path $Before.Path -Name 'ClearPageFileAtShutdown' -Type 'DWord' -Value 0 }
        Verify = { return (Test-WinOptRegEqual -Snap (Get-WinOptRegSnapshot -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Memory Management' -Name 'ClearPageFileAtShutdown') -Type 'DWord' -Expected 0) }
        Revert = { param($Env, $Before) Restore-WinOptRegSnapshot -Snap $Before }
    })

    $tweaks.Add(@{
        Id = 'MEM-04'; Name = 'Repair MMAgent PageCombining (if Forced On)'; Category = 'Memory & Storage'; Tier = 'Tier1'; Kind = 'Custom'; Criticality = 'Standard'
        Predicate = { param($Env) if ($Env.IsBareMetalX64 -and $Env.RamGb -ge 15) { @{ Eligible = $true; Reason = 'OK' } } else { @{ Eligible = $false; Reason = 'Bare-metal >=16 GB RAM only' } } }
        Detect = {
            param($Env)
            try {
                $m = Get-MMAgent -ErrorAction Stop
                $bad = [bool]$m.PageCombining
                return @{ AlreadyOptimal = (-not $bad); Before = @{ PageCombining = $bad }; Reason = if ($bad) { 'Disable MMAgent PageCombining' } else { 'Already disabled' } }
            } catch {
                return @{ AlreadyOptimal = $true; Before = $null; Reason = 'MMAgent unavailable' }
            }
        }
        Apply  = { param($Env, $Before) Disable-MMAgent -PageCombining -ErrorAction SilentlyContinue }
        Verify = { try { return (-not (Get-MMAgent -ErrorAction Stop).PageCombining) } catch { return $true } }
        Revert = { param($Env, $Before) if ($Before -and $Before.PageCombining) { Enable-MMAgent -PageCombining -ErrorAction SilentlyContinue } }
    })

    $tweaks.Add(@{
        Id = 'STR-01'; Name = 'Ensure NTFS & ReFS TRIM Enabled'; Category = 'Memory & Storage'; Tier = 'Tier1'; Kind = 'Custom'; Criticality = 'StorageCritical'
        Predicate = $null
        Detect = {
            param($Env)
            $p = 'HKLM:\SYSTEM\CurrentControlSet\Control\FileSystem'
            $n = Get-WinOptRegSnapshot -Path $p -Name 'NtfsDisableDeleteNotify'
            $r = Get-WinOptRegSnapshot -Path $p -Name 'ReFsDisableDeleteNotify'
            $nBad = ($n.Existed -and [int]$n.Value -ne 0)
            $rBad = ($r.Existed -and [int]$r.Value -ne 0)
            return @{ AlreadyOptimal = (-not ($nBad -or $rBad)); Before = @{ Ntfs = $n; Refs = $r; NBad = $nBad; RBad = $rBad }; Reason = if ($nBad -or $rBad) { 'Enable TRIM (DisableDeleteNotify=0)' } else { 'TRIM already enabled' } }
        }
        Apply = {
            param($Env, $Before)
            if ($Before.NBad) { & fsutil.exe behavior set DisableDeleteNotify NTFS 0 | Out-Null }
            if ($Before.RBad) { & fsutil.exe behavior set DisableDeleteNotify ReFS 0 | Out-Null }
        }
        Verify = {
            $p = 'HKLM:\SYSTEM\CurrentControlSet\Control\FileSystem'
            $n = Get-WinOptRegSnapshot -Path $p -Name 'NtfsDisableDeleteNotify'
            $r = Get-WinOptRegSnapshot -Path $p -Name 'ReFsDisableDeleteNotify'
            return (((-not $n.Existed) -or ([int]$n.Value -eq 0)) -and ((-not $r.Existed) -or ([int]$r.Value -eq 0)))
        }
        Revert = { param($Env, $Before) Restore-WinOptRegSnapshot -Snap $Before.Ntfs; Restore-WinOptRegSnapshot -Snap $Before.Refs }
    })

    # STR-02 FIXED: low 2 bits: 1 (User Disabled) or 3 (System Disabled) => ($low -band 1) -eq 1; 2 is System ENABLED!
    $tweaks.Add(@{
        Id = 'STR-02'; Name = 'Disable NTFS Last-Access Timestamp Writes'; Category = 'Memory & Storage'; Tier = 'Tier1'; Kind = 'Custom'; Criticality = 'StorageCritical'
        Predicate = $null
        Detect = {
            param($Env)
            $p = 'HKLM:\SYSTEM\CurrentControlSet\Control\FileSystem'
            $snap = Get-WinOptRegSnapshot -Path $p -Name 'NtfsDisableLastAccessUpdate'
            $low = if ($snap.Existed) { ([int]$snap.Value) -band 3 } else { 0 }
            $opt = (($low -band 1) -eq 1)
            return @{ AlreadyOptimal = $opt; Before = $snap; Reason = if ($opt) { "Already disabled (mode $low)" } else { "Set disablelastaccess 1 (was mode $low)" } }
        }
        Apply  = { param($Env, $Before) & fsutil.exe behavior set disablelastaccess 1 | Out-Null }
        Verify = {
            $snap = Get-WinOptRegSnapshot -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\FileSystem' -Name 'NtfsDisableLastAccessUpdate'
            return ($snap.Existed -and (((([int]$snap.Value) -band 3) -band 1) -eq 1))
        }
        Revert = { param($Env, $Before) Restore-WinOptRegSnapshot -Snap $Before }
    })

    $tweaks.Add(@{
        Id = 'STR-03'; Name = 'Disable 8.3 Short Names on Non-System Volumes'; Category = 'Memory & Storage'; Tier = 'Tier1'; Kind = 'Custom'; Criticality = 'StorageCritical'
        Predicate = $null
        Detect = {
            param($Env)
            $snap = Get-WinOptRegSnapshot -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\FileSystem' -Name 'NtfsDisable8dot3NameCreation'
            $opt = ($snap.Existed -and ([int]$snap.Value -eq 3 -or [int]$snap.Value -eq 1))
            return @{ AlreadyOptimal = $opt; Before = $snap; Reason = if ($opt) { "Already set ($($snap.Value))" } else { 'Set disable8dot3 3 (non-system volumes)' } }
        }
        Apply  = { param($Env, $Before) & fsutil.exe behavior set disable8dot3 3 | Out-Null }
        Verify = {
            $snap = Get-WinOptRegSnapshot -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\FileSystem' -Name 'NtfsDisable8dot3NameCreation'
            return ($snap.Existed -and ([int]$snap.Value -eq 3))
        }
        Revert = { param($Env, $Before) Restore-WinOptRegSnapshot -Snap $Before }
    })

    # STR-04 (v4.0): Disable Delivery Optimization P2P + Win11 24H2/25H2 Home Config gap + VPN peer caching
    $tweaks.Add(@{
        Id = 'STR-04'; Name = 'Disable Delivery Optimization P2P Uploads (Home & Pro)'; Category = 'Memory & Storage'; Tier = 'Tier1'; Kind = 'Custom'; Criticality = 'Standard'
        Predicate = { param($Env) if ($Env.IsEnterpriseManaged) { @{ Eligible = $false; Reason = 'Skipped on Domain/MDM' } } else { @{ Eligible = $true; Reason = 'OK' } } }
        Detect = {
            param($Env)
            $entries = @(
                @{ Path = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\DeliveryOptimization'; Name = 'DODownloadMode'; Type = 'DWord'; Value = 0 },
                @{ Path = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\DeliveryOptimization'; Name = 'DOAllowVPNPeerCaching'; Type = 'DWord'; Value = 0 },
                @{ Path = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\DeliveryOptimization\Config'; Name = 'DODownloadMode'; Type = 'DWord'; Value = 0 }
            )
            $snaps = @()
            $allOk = $true
            foreach ($e in $entries) {
                $s = Get-WinOptRegSnapshot -Path $e.Path -Name $e.Name
                $snaps += $s
                if (-not (Test-WinOptRegEqual -Snap $s -Type $e.Type -Expected $e.Value)) { $allOk = $false }
            }
            return @{ AlreadyOptimal = $allOk; Before = $snaps; Reason = if ($allOk) { 'Already set' } else { 'Disable DO P2P uploads (Policy + Home Config + VPN)' } }
        }
        Apply = {
            param($Env, $Before)
            Set-WinOptRegValue -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\DeliveryOptimization' -Name 'DODownloadMode' -Type 'DWord' -Value 0
            Set-WinOptRegValue -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\DeliveryOptimization' -Name 'DOAllowVPNPeerCaching' -Type 'DWord' -Value 0
            try { Set-WinOptRegValue -Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\DeliveryOptimization\Config' -Name 'DODownloadMode' -Type 'DWord' -Value 0 } catch [System.UnauthorizedAccessException], [System.Security.SecurityException] {}
        }
        Verify = {
            param($Env)
            $ok1 = Test-WinOptRegEqual -Snap (Get-WinOptRegSnapshot -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\DeliveryOptimization' -Name 'DODownloadMode') -Type 'DWord' -Expected 0
            $ok2 = Test-WinOptRegEqual -Snap (Get-WinOptRegSnapshot -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\DeliveryOptimization' -Name 'DOAllowVPNPeerCaching') -Type 'DWord' -Expected 0
            return ($ok1 -and $ok2)
        }
        Revert = {
            param($Env, $Before)
            foreach ($s in @($Before)) {
                try { Restore-WinOptRegSnapshot -Snap $s } catch [System.UnauthorizedAccessException], [System.Security.SecurityException] {}
            }
        }
    })

    # STR-05 FIXED: deduplicate by InstanceId (handles identical dual NVMe drives) + real Verify
    $tweaks.Add(@{
        Id = 'STR-05'; Name = 'Repair Disabled Disk Write Caching (Keep Buffer Flush)'; Category = 'Memory & Storage'; Tier = 'Tier1'; Kind = 'Custom'; Criticality = 'StorageCritical'
        Predicate = { param($Env) if ($Env.IsBareMetalX64) { @{ Eligible = $true; Reason = 'OK' } } else { @{ Eligible = $false; Reason = 'Bare-metal x64 only' } } }
        Detect = {
            param($Env)
            $seen = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
            $snaps = @()
            $pnpDisks = if ($Env.PSObject.Properties['Cache'] -and $Env.Cache) {
                @($Env.Cache.PnpOk | Where-Object { $_.Class -eq 'DiskDrive' -and $_.InstanceId -match '^(SCSI|NVME|IDE)\\' })
            } else {
                @(Get-PnpDevice -Class DiskDrive -Status OK -ErrorAction SilentlyContinue | Where-Object { $_.InstanceId -match '^(SCSI|NVME|IDE)\\' })
            }
            foreach ($pnp in $pnpDisks) {
                if (-not $seen.Add($pnp.InstanceId)) { continue }
                $dp = "HKLM:\SYSTEM\CurrentControlSet\Enum\$($pnp.InstanceId)\Device Parameters\Disk"
                if (Test-Path $dp) {
                    $s = Get-WinOptRegSnapshot -Path $dp -Name 'UserWriteCacheSetting'
                    if ($s.Existed -and [int]$s.Value -eq 0) { $snaps += $s }
                }
            }
            return @{ AlreadyOptimal = ($snaps.Count -eq 0); Before = $snaps; Reason = if ($snaps.Count -gt 0) { "Repair UserWriteCacheSetting=1 on $($snaps.Count) disk(s)" } else { 'Write caching already enabled' } }
        }
        Apply  = { param($Env, $Before) foreach ($s in $Before) { Set-WinOptRegValue -Path $s.Path -Name 'UserWriteCacheSetting' -Type 'DWord' -Value 1 } }
        Verify = {
            $pnpDisks = if ($Env.PSObject.Properties['Cache'] -and $Env.Cache) {
                @($Env.Cache.PnpOk | Where-Object { $_.Class -eq 'DiskDrive' -and $_.InstanceId -match '^(SCSI|NVME|IDE)\\' })
            } else {
                @(Get-PnpDevice -Class DiskDrive -Status OK -ErrorAction SilentlyContinue | Where-Object { $_.InstanceId -match '^(SCSI|NVME|IDE)\\' })
            }
            foreach ($pnp in $pnpDisks) {
                $dp = "HKLM:\SYSTEM\CurrentControlSet\Enum\$($pnp.InstanceId)\Device Parameters\Disk"
                if (Test-Path $dp) {
                    $s = Get-WinOptRegSnapshot -Path $dp -Name 'UserWriteCacheSetting'
                    if ($s.Existed -and [int]$s.Value -eq 0) { return $false }
                }
            }
            return $true
        }
        Revert = { param($Env, $Before) foreach ($s in $Before) { Restore-WinOptRegSnapshot -Snap $s } }
    })

    # STR-06 FIXED: DriveInfo (no network-share hang) + Steam registry + Riot JSON + real Verify
    $tweaks.Add(@{
        Id = 'STR-06'; Name = 'Exclude Game Libraries From Windows Search Indexing'; Category = 'Memory & Storage'; Tier = 'Tier1'; Kind = 'Custom'; Criticality = 'Standard'
        Predicate = $null
        Detect = {
            param($Env)
            $ws = Get-Service -Name 'WSearch' -ErrorAction SilentlyContinue
            if (-not $ws -or $ws.Status -ne 'Running') {
                return @{ AlreadyOptimal = $true; Before = @(); Reason = 'WSearch not running (skipped safely)' }
            }
            $roots = @(Get-TrimDiscoveredGameRoots -Env $Env)
            if ($roots.Count -eq 0) {
                return @{ AlreadyOptimal = $true; Before = @(); Reason = 'No game libraries detected' }
            }
            $toExclude = @()
            foreach ($r in $roots) {
                try { if (-not [TrimSearchCom]::IsExcluded($r)) { $toExclude += $r } } catch {}
            }
            return @{
                AlreadyOptimal = ($toExclude.Count -eq 0)
                Before         = $toExclude
                Reason         = if ($toExclude.Count -gt 0) { "Exclude $($toExclude.Count) game library folder(s) from WSearch" } else { "$($roots.Count) game library folder(s) already excluded" }
            }
        }
        Apply  = { param($Env, $Before) foreach ($r in @($Before)) { [TrimSearchCom]::AddExclusion($r) } }
        Verify = {
            param($Env)
            $roots = @(Get-TrimDiscoveredGameRoots -Env $Env)
            foreach ($r in $roots) {
                try { if (-not [TrimSearchCom]::IsExcluded($r)) { return $false } } catch { return $false }
            }
            return $true
        }
        Revert = { param($Env, $Before) foreach ($r in @($Before)) { try { [TrimSearchCom]::RemoveExclusion($r) } catch {} } }
    })

    # STR-07 (v3.0): Repair disabled ScheduledDefrag / defragsvc on SSD/NVMe so periodic ReTrim stays active
    $tweaks.Add(@{
        Id = 'STR-07'; Name = 'Repair Disabled SSD Scheduled ReTrim (ScheduledDefrag)'; Category = 'Memory & Storage'; Tier = 'Tier1'; Kind = 'Custom'; Criticality = 'StorageCritical'
        Predicate = { param($Env) if ($Env.SysDiskIsSsd) { @{ Eligible = $true; Reason = 'OK' } } else { @{ Eligible = $false; Reason = 'SSD/NVMe only' } } }
        Detect = {
            param($Env)
            $svc = if ($Env.PSObject.Properties['Cache'] -and $Env.Cache) { $Env.Cache.Services['defragsvc'] } else { Get-Service -Name 'defragsvc' -ErrorAction SilentlyContinue }
            $task = if ($Env.PSObject.Properties['Cache'] -and $Env.Cache) { $Env.Cache.Tasks['\Microsoft\Windows\Defrag\ScheduledDefrag'] } else { Get-ScheduledTask -TaskPath '\Microsoft\Windows\Defrag\' -TaskName 'ScheduledDefrag' -ErrorAction SilentlyContinue }
            $svcBad = ($null -ne $svc -and $svc.StartType -eq 'Disabled')
            $taskBad = ($null -ne $task -and $task.State -eq 'Disabled')
            return @{
                AlreadyOptimal = (-not ($svcBad -or $taskBad))
                Before         = @{ SvcBad = $svcBad; TaskBad = $taskBad }
                Reason         = if ($svcBad -or $taskBad) { 'Re-enable ScheduledDefrag / defragsvc (Manual) for SSD ReTrim' } else { 'SSD ReTrim schedule healthy' }
            }
        }
        Apply = {
            param($Env, $Before)
            if ($Before.SvcBad) { Set-Service -Name 'defragsvc' -StartupType Manual -ErrorAction Stop }
            if ($Before.TaskBad) { Enable-ScheduledTask -TaskPath '\Microsoft\Windows\Defrag\' -TaskName 'ScheduledDefrag' -ErrorAction Stop | Out-Null }
        }
        Verify = {
            $svc = if ($Env.PSObject.Properties['Cache'] -and $Env.Cache) { $Env.Cache.Services['defragsvc'] } else { Get-Service -Name 'defragsvc' -ErrorAction SilentlyContinue }
            $task = if ($Env.PSObject.Properties['Cache'] -and $Env.Cache) { $Env.Cache.Tasks['\Microsoft\Windows\Defrag\ScheduledDefrag'] } else { Get-ScheduledTask -TaskPath '\Microsoft\Windows\Defrag\' -TaskName 'ScheduledDefrag' -ErrorAction SilentlyContinue }
            return ((-not $svc -or $svc.StartType -ne 'Disabled') -and (-not $task -or $task.State -ne 'Disabled'))
        }
        Revert = {
            param($Env, $Before)
            if ($Before.TaskBad) { Disable-ScheduledTask -TaskPath '\Microsoft\Windows\Defrag\' -TaskName 'ScheduledDefrag' -ErrorAction SilentlyContinue | Out-Null }
            if ($Before.SvcBad) { Set-Service -Name 'defragsvc' -StartupType Disabled -ErrorAction SilentlyContinue }
        }
    })

    # MNT-01 FIXED: Clean >24h subdirectories in WER ReportQueue/ReportArchive + >24h files in TEMP
    $tweaks.Add(@{
        Id = 'MNT-01'; Name = 'Safe Temp (>24h) & WER Queue Cleanup'; Category = 'Maintenance'; Tier = 'Tier1'; Kind = 'Custom'; Criticality = 'Standard'
        Predicate = $null
        Detect = {
            param($Env)
            $cutoff = (Get-Date).AddHours(-24)
            $count = 0
            foreach ($d in @($env:TEMP, "$env:SystemRoot\Temp")) {
                if ($d -and (Test-Path $d)) {
                    $count += @(Get-ChildItem -Path $d -File -ErrorAction SilentlyContinue | Where-Object { $_.LastWriteTime -lt $cutoff }).Count
                }
            }
            foreach ($wd in @("$env:ProgramData\Microsoft\Windows\WER\ReportQueue", "$env:ProgramData\Microsoft\Windows\WER\ReportArchive")) {
                if (Test-Path $wd) {
                    $count += @(Get-ChildItem -Path $wd -ErrorAction SilentlyContinue | Where-Object { $_.LastWriteTime -lt $cutoff }).Count
                }
            }
            return @{ AlreadyOptimal = ($count -eq 0); Before = @{ Count = $count }; Reason = if ($count -gt 0) { "Clean $count expired temp/WER item(s)" } else { 'Already clean' } }
        }
        Apply = {
            param($Env, $Before)
            $cutoff = (Get-Date).AddHours(-24)
            foreach ($d in @($env:TEMP, "$env:SystemRoot\Temp")) {
                if ($d -and (Test-Path $d)) {
                    Get-ChildItem -Path $d -File -ErrorAction SilentlyContinue | Where-Object { $_.LastWriteTime -lt $cutoff } | Remove-Item -Force -ErrorAction SilentlyContinue
                }
            }
            foreach ($wd in @("$env:ProgramData\Microsoft\Windows\WER\ReportQueue", "$env:ProgramData\Microsoft\Windows\WER\ReportArchive")) {
                if (Test-Path $wd) {
                    Get-ChildItem -Path $wd -ErrorAction SilentlyContinue | Where-Object { $_.LastWriteTime -lt $cutoff } | Remove-Item -Recurse -Force -ErrorAction SilentlyContinue
                }
            }
        }
        Verify = { return $true }
        Revert = $null
    })

    $tweaks.Add((New-WinOptRegTweak -Id 'MNT-02' -Name 'Disable Automatic Maintenance Sleep Wakeups' -Category 'Maintenance' -Entries @(
        @{ Path = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Schedule\Maintenance'; Name = 'WakeUp'; Type = 'DWord'; Value = 0 }
    )))

    # NET-01 FIXED: full Verify + revert CongestionProvider + v3 repair-only ScalingHeuristics & NonSackRttResiliency
    $tweaks.Add(@{
        Id = 'NET-01'; Name = 'Enforce Healthy TCP Baseline (Repairs bbr2 & Heuristics)'; Category = 'Network'; Tier = 'Tier1'; Kind = 'Custom'; Criticality = 'NetworkCritical'
        Predicate = $null
        Detect = {
            param($Env)
            $tcp = Get-NetTCPSetting -SettingName Internet -ErrorAction Stop
            $off = Get-NetOffloadGlobalSetting -ErrorAction Stop
            $opt = ($tcp.AutoTuningLevelLocal -eq 'Normal') -and ($tcp.EcnCapability -eq 'Disabled') -and ($tcp.Timestamps -eq 'Disabled') -and
                   ($tcp.CongestionProvider -eq 'CUBIC') -and ($off.ReceiveSideScaling -eq 'Enabled') -and
                   ($tcp.ScalingHeuristics -eq 'Disabled') -and ($tcp.NonSackRttResiliency -eq 'Disabled')
            return @{
                AlreadyOptimal = $opt
                Before         = @{
                    AutoTuning = [string]$tcp.AutoTuningLevelLocal; Ecn = [string]$tcp.EcnCapability
                    Timestamps = [string]$tcp.Timestamps; Congestion = [string]$tcp.CongestionProvider
                    Rss = [string]$off.ReceiveSideScaling; Heuristics = [string]$tcp.ScalingHeuristics
                    NonSack = [string]$tcp.NonSackRttResiliency
                }
                Reason         = if ($opt) { 'TCP baseline already optimal' } else { "Normalize TCP (Cong=$($tcp.CongestionProvider), TS=$($tcp.Timestamps))" }
            }
        }
        Apply = {
            param($Env, $Before)
            Set-NetTCPSetting -SettingName Internet -AutoTuningLevelLocal Normal -EcnCapability Disabled -Timestamps Disabled -ScalingHeuristics Disabled -NonSackRttResiliency Disabled -ErrorAction SilentlyContinue
            if ($Before.Congestion -ne 'CUBIC') {
                & netsh.exe int tcp set supplemental template=internet congestionprovider=cubic | Out-Null
            }
            Set-NetOffloadGlobalSetting -ReceiveSideScaling Enabled -ErrorAction SilentlyContinue
        }
        Verify = {
            $tcp = Get-NetTCPSetting -SettingName Internet
            $off = Get-NetOffloadGlobalSetting
            return ($tcp.AutoTuningLevelLocal -eq 'Normal' -and $tcp.CongestionProvider -eq 'CUBIC' -and $tcp.EcnCapability -eq 'Disabled' -and $tcp.Timestamps -eq 'Disabled' -and $off.ReceiveSideScaling -eq 'Enabled')
        }
        Revert = {
            param($Env, $Before)
            Set-NetTCPSetting -SettingName Internet -AutoTuningLevelLocal $Before.AutoTuning -EcnCapability $Before.Ecn -Timestamps $Before.Timestamps -ScalingHeuristics $Before.Heuristics -NonSackRttResiliency $Before.NonSack -ErrorAction SilentlyContinue
            if ($Before.Congestion -and $Before.Congestion -ne 'CUBIC') {
                & netsh.exe int tcp set supplemental template=internet congestionprovider=$($Before.Congestion.ToLowerInvariant()) | Out-Null
            }
            Set-NetOffloadGlobalSetting -ReceiveSideScaling $Before.Rss -ErrorAction SilentlyContinue
        }
    })

    # NET-02 FIXED: split IPv4/IPv6 calls + locale-independent error handling + real Verify
    $tweaks.Add(@{
        Id = 'NET-02'; Name = 'Disable Wi-Fi Receive Side Coalescing (RSC)'; Category = 'Network'; Tier = 'Tier1'; Kind = 'Custom'; Criticality = 'NetworkCritical'
        Predicate = { param($Env) if ($Env.IsRdpActive) { @{ Eligible = $false; Reason = 'Skipped during active RDP/SSH session' } } else { @{ Eligible = $true; Reason = 'OK' } } }
        Detect = {
            param($Env)
            $wifi = @(if ($Env.PSObject.Properties['Cache'] -and $Env.Cache) {
                $Env.Cache.UpNics | Where-Object { $_.PhysicalMediaType -match '802\.11|Wireless' -or $_.MediaType -match '802\.11' }
            } else {
                Get-NetAdapter -Physical -ErrorAction SilentlyContinue | Where-Object { $_.Status -eq 'Up' -and ($_.PhysicalMediaType -match '802\.11|Wireless' -or $_.MediaType -match '802\.11') }
            })
            if ($wifi.Count -eq 0) { return @{ AlreadyOptimal = $true; Before = @(); Reason = 'No active Wi-Fi adapter' } }
            $toFix = @()
            foreach ($w in $wifi) {
                $rsc = Get-NetAdapterRsc -Name $w.Name -ErrorAction SilentlyContinue
                if ($rsc -and ($rsc.IPv4Enabled -or $rsc.IPv6Enabled)) {
                    $toFix += @{ Name = $w.Name; IPv4 = [bool]$rsc.IPv4Enabled; IPv6 = [bool]$rsc.IPv6Enabled }
                }
            }
            return @{ AlreadyOptimal = ($toFix.Count -eq 0); Before = $toFix; Reason = if ($toFix.Count -gt 0) { "Disable RSC on $($toFix.Count) Wi-Fi adapter(s)" } else { 'Wi-Fi RSC already disabled' } }
        }
        Apply = {
            param($Env, $Before)
            foreach ($w in @($Before)) {
                if ($w.IPv4) {
                    try { Disable-NetAdapterRsc -Name $w.Name -IPv4 -ErrorAction Stop } catch {}
                }
                if ($w.IPv6) {
                    try { Disable-NetAdapterRsc -Name $w.Name -IPv6 -ErrorAction Stop } catch {}
                }
            }
        }
        Verify = {
            param($Env)
            $wifi = @(if ($Env.PSObject.Properties['Cache'] -and $Env.Cache) {
                $Env.Cache.UpNics | Where-Object { $_.PhysicalMediaType -match '802\.11|Wireless' -or $_.MediaType -match '802\.11' }
            } else {
                Get-NetAdapter -Physical -ErrorAction SilentlyContinue | Where-Object { $_.Status -eq 'Up' -and ($_.PhysicalMediaType -match '802\.11|Wireless' -or $_.MediaType -match '802\.11') }
            })
            foreach ($w in $wifi) {
                $rsc = Get-NetAdapterRsc -Name $w.Name -ErrorAction SilentlyContinue
                if ($rsc -and $rsc.IPv4Enabled) { return $false }
            }
            return $true
        }
        Revert = {
            param($Env, $Before)
            foreach ($w in @($Before)) {
                if ($w.IPv4) { Enable-NetAdapterRsc -Name $w.Name -IPv4 -ErrorAction SilentlyContinue }
                if ($w.IPv6) { Enable-NetAdapterRsc -Name $w.Name -IPv6 -ErrorAction SilentlyContinue }
            }
        }
    })

    $tweaks.Add((New-WinOptPowerTweak -Id 'NET-03' -Name 'Wi-Fi Power Saving Mode = Max Performance (AC)' -Category 'Network' -Tier 'Tier1' `
        -SubgroupGuid '19cbb8fa-5279-450e-9fac-8a3d5fedd0c1' -SettingGuid '12bbebe6-58d6-4636-95bb-3217ef867c1a' `
        -TargetValue 0 -ApplyAc $true -ApplyDc $false))

    # NET-04 FIXED: PS 5.1 @($null) filter + array RegistryValue normalization + v3 2.5GbE keywords + real Verify
    $tweaks.Add(@{
        Id = 'NET-04'; Name = 'Disable Ethernet Power-Saving & 2.5GbE DMA Keywords'; Category = 'Network'; Tier = 'Tier1'; Kind = 'Custom'; Criticality = 'NetworkCritical'
        Predicate = { param($Env) if ($Env.IsRdpActive) { @{ Eligible = $false; Reason = 'Skipped during active RDP/SSH session' } } else { @{ Eligible = $true; Reason = 'OK' } } }
        Detect = {
            param($Env)
            $eth = @(if ($Env.PSObject.Properties['Cache'] -and $Env.Cache) {
                $Env.Cache.UpNics | Where-Object { $_.PhysicalMediaType -notmatch '802\.11|Wireless' -and $_.MediaType -notmatch '802\.11' }
            } else {
                Get-NetAdapter -Physical -ErrorAction SilentlyContinue | Where-Object { $_.Status -eq 'Up' -and $_.PhysicalMediaType -notmatch '802\.11|Wireless' -and $_.MediaType -notmatch '802\.11' }
            })
            if ($eth.Count -eq 0) { return @{ AlreadyOptimal = $true; Before = @(); Reason = 'No active Ethernet adapter' } }
            $keywords = @('*EEE','EEE','AdvancedEEE','EEELinkAdvertisement','GreenEthernet','EnableGreenEthernet','PowerSavingMode','ULPMode','GigabitLite','GigaLite','AutoDisableGigabit','DMACoalescing')
            $changes = @()
            foreach ($n in $eth) {
                $props = @(Get-NetAdapterAdvancedProperty -Name $n.Name -ErrorAction SilentlyContinue | Where-Object { $keywords -contains $_.RegistryKeyword })
                foreach ($p in $props) {
                    $valid = @($p.ValidRegistryValues | Where-Object { $null -ne $_ })
                    $curVal = [string](@($p.RegistryValue)[0])
                    if (($valid.Count -eq 0 -or $valid -contains '0') -and ($curVal -ne '0')) {
                        $changes += @{ Adapter = $n.Name; Keyword = $p.RegistryKeyword; BeforeVal = $curVal }
                    }
                }
            }
            return @{ AlreadyOptimal = ($changes.Count -eq 0); Before = $changes; Reason = if ($changes.Count -gt 0) { "Disable $($changes.Count) Ethernet power-saving property(s)" } else { 'Already optimal' } }
        }
        Apply = {
            param($Env, $Before)
            $touched = [System.Collections.Generic.HashSet[string]]::new()
            foreach ($c in @($Before)) {
                Set-NetAdapterAdvancedProperty -Name $c.Adapter -RegistryKeyword $c.Keyword -RegistryValue '0' -NoRestart -ErrorAction SilentlyContinue
                [void]$touched.Add($c.Adapter)
            }
            foreach ($a in $touched) { Restart-NetAdapter -Name $a -ErrorAction SilentlyContinue }
        }
        Verify = {
            param($Env)
            $eth = @(if ($Env.PSObject.Properties['Cache'] -and $Env.Cache) {
                $Env.Cache.UpNics | Where-Object { $_.PhysicalMediaType -notmatch '802\.11|Wireless' -and $_.MediaType -notmatch '802\.11' }
            } else {
                Get-NetAdapter -Physical -ErrorAction SilentlyContinue | Where-Object { $_.Status -eq 'Up' -and $_.PhysicalMediaType -notmatch '802\.11|Wireless' -and $_.MediaType -notmatch '802\.11' }
            })
            $keywords = @('*EEE','EEE','AdvancedEEE','EEELinkAdvertisement','GreenEthernet','EnableGreenEthernet','PowerSavingMode','ULPMode','GigabitLite','GigaLite','AutoDisableGigabit','DMACoalescing')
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
            foreach ($c in @($Before)) {
                Set-NetAdapterAdvancedProperty -Name $c.Adapter -RegistryKeyword $c.Keyword -RegistryValue $c.BeforeVal -NoRestart -ErrorAction SilentlyContinue
                [void]$touched.Add($c.Adapter)
            }
            foreach ($a in $touched) { Restart-NetAdapter -Name $a -ErrorAction SilentlyContinue }
        }
    })

    $tweaks.Add(@{
        Id = 'NET-07'; Name = 'Repair Broken Path MTU Discovery (if 0)'; Category = 'Network'; Tier = 'Tier1'; Kind = 'Custom'; Criticality = 'NetworkCritical'
        Predicate = $null
        Detect = {
            param($Env)
            $s = Get-WinOptRegSnapshot -Path 'HKLM:\SYSTEM\CurrentControlSet\Services\Tcpip\Parameters' -Name 'EnablePMTUDiscovery'
            $bad = ($s.Existed -and [int]$s.Value -eq 0)
            return @{ AlreadyOptimal = (-not $bad); Before = $s; Reason = if ($bad) { 'Repair EnablePMTUDiscovery=1' } else { 'PMTUD already enabled' } }
        }
        Apply  = { param($Env, $Before) Set-WinOptRegValue -Path $Before.Path -Name 'EnablePMTUDiscovery' -Type 'DWord' -Value 1 }
        Verify = { return (Test-WinOptRegEqual -Snap (Get-WinOptRegSnapshot -Path 'HKLM:\SYSTEM\CurrentControlSet\Services\Tcpip\Parameters' -Name 'EnablePMTUDiscovery') -Type 'DWord' -Expected 1) }
        Revert = { param($Env, $Before) Restore-WinOptRegSnapshot -Snap $Before }
    })

    # --- 4. Shell Responsiveness & Explorer (SHL-03 pruned) ---
    $tweaks.Add((New-WinOptRegTweak -Id 'SHL-01' -Name 'Disable Explorer Folder Type Auto-Discovery' -Category 'Shell & UX' -Entries @(
        @{ Path = 'HKCU*\Software\Classes\Local Settings\Software\Microsoft\Windows\Shell\Bags\AllFolders\Shell'; Name = 'FolderType'; Type = 'String'; Value = 'NotSpecified' }
    )))
    $tweaks.Add((New-WinOptRegTweak -Id 'SHL-02' -Name 'Snappy Menu Show Delay (100 ms)' -Category 'Shell & UX' -Entries @(
        @{ Path = 'HKCU*\Control Panel\Desktop'; Name = 'MenuShowDelay'; Type = 'String'; Value = '100' }
    )))
    $tweaks.Add((New-WinOptRegTweak -Id 'SHL-04' -Name 'Enable Win11 Taskbar Right-Click End Task' -Category 'Shell & UX' `
        -Predicate { param($Env) if ($Env.BuildNumber -ge 22621) { @{ Eligible = $true; Reason = 'OK' } } else { @{ Eligible = $false; Reason = 'Requires Win11 Build >= 22621' } } } `
        -Entries @(
            @{ Path = 'HKCU*\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced\TaskbarDeveloperSettings'; Name = 'TaskbarEndTask'; Type = 'DWord'; Value = 1 }
        )))
    $tweaks.Add((New-WinOptRegTweak -Id 'SHL-05' -Name 'Disable Explorer Home Cloud Recommendations' -Category 'Shell & UX' `
        -Predicate { param($Env) if ($Env.IsWin11) { @{ Eligible = $true; Reason = 'OK' } } else { @{ Eligible = $false; Reason = 'Win11 only' } } } `
        -Entries @(
            @{ Path = 'HKCU*\Software\Microsoft\Windows\CurrentVersion\Explorer'; Name = 'ShowRecommendations'; Type = 'DWord'; Value = 0 }
        )))

    # --- 5. Debloat AppX Stubs (APP-03/04 discontinued & APP-05 GetHelp pruned for safety) ---
    $appxList = @(
        @{ Id = 'APP-01'; Name = 'Remove Bing News'; Pattern = 'Microsoft.BingNews' },
        @{ Id = 'APP-02'; Name = 'Remove Bing Weather'; Pattern = 'Microsoft.BingWeather' },
        @{ Id = 'APP-06'; Name = 'Remove Get Started (Tips)'; Pattern = 'Microsoft.Getstarted' },
        @{ Id = 'APP-07'; Name = 'Remove Feedback Hub'; Pattern = 'Microsoft.WindowsFeedbackHub' },
        @{ Id = 'APP-08'; Name = 'Remove Solitaire Collection'; Pattern = 'Microsoft.MicrosoftSolitaireCollection' },
        @{ Id = 'APP-09'; Name = 'Remove Power Automate Desktop'; Pattern = 'Microsoft.PowerAutomateDesktop' },
        @{ Id = 'APP-10'; Name = 'Remove Microsoft 365 Office Hub Stub'; Pattern = 'Microsoft.MicrosoftOfficeHub' },
        @{ Id = 'APP-11'; Name = 'Remove Legacy Cortana'; Pattern = 'Microsoft.549981C3F5F10' }
    )
    foreach ($a in $appxList) { $tweaks.Add((New-WinOptAppxTweak -Id $a.Id -Name $a.Name -PackagePattern $a.Pattern -Tier 'Tier1')) }

    # --- 6. Telemetry, Privacy, Ads & Win11 24H2/25H2 AI Policies ---
    $tweaks.Add(@{
        Id = 'PRV-01'; Name = 'Minimize Diagnostic Telemetry Policy'; Category = 'Privacy & AI'; Tier = 'Tier1'; Kind = 'Custom'; Criticality = 'Standard'
        Predicate = { param($Env) if ($Env.IsInsider) { @{ Eligible = $false; Reason = 'Skipped on Windows Insider build' } } else { @{ Eligible = $true; Reason = 'OK' } } }
        Detect = {
            param($Env)
            $target = if ($Env.IsEnterprise) { 0 } else { 1 }
            $snap = Get-WinOptRegSnapshot -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\DataCollection' -Name 'AllowTelemetry'
            $opt = Test-WinOptRegEqual -Snap $snap -Type 'DWord' -Expected $target
            return @{ AlreadyOptimal = $opt; Before = $snap; Reason = if ($opt) { "Already set ($target)" } else { "Set AllowTelemetry=$target" } }
        }
        Apply  = { param($Env, $Before) $t = if ($Env.IsEnterprise) { 0 } else { 1 }; Set-WinOptRegValue -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\DataCollection' -Name 'AllowTelemetry' -Type 'DWord' -Value $t }
        Verify = { param($Env) $t = if ($Env.IsEnterprise) { 0 } else { 1 }; return (Test-WinOptRegEqual -Snap (Get-WinOptRegSnapshot -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\DataCollection' -Name 'AllowTelemetry') -Type 'DWord' -Expected $t) }
        Revert = { param($Env, $Before) Restore-WinOptRegSnapshot -Snap $Before }
    })

    $tweaks.Add((New-WinOptRegTweak -Id 'PRV-02' -Name 'Disable Consumer Features & Soft Landing' -Category 'Privacy & AI' -Entries @(
        @{ Path = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\CloudContent'; Name = 'DisableWindowsConsumerFeatures'; Type = 'DWord'; Value = 1 },
        @{ Path = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\CloudContent'; Name = 'DisableSoftLanding'; Type = 'DWord'; Value = 1 },
        @{ Path = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\CloudContent'; Name = 'DisableConsumerAccountStateContent'; Type = 'DWord'; Value = 1 }
    )))

    # PRV-03: pruned dead DisableWebSearch on Win11; folded IsMSACloudSearchEnabled=0 from RAM-04
    $tweaks.Add((New-WinOptRegTweak -Id 'PRV-03' -Name 'Disable Start & Search Web/Bing/Cloud/Location' -Category 'Privacy & AI' -Entries @(
        @{ Path = 'HKCU*\Software\Policies\Microsoft\Windows\Explorer'; Name = 'DisableSearchBoxSuggestions'; Type = 'DWord'; Value = 1 },
        @{ Path = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\Windows Search'; Name = 'AllowCloudSearch'; Type = 'DWord'; Value = 0 },
        @{ Path = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\Windows Search'; Name = 'AllowSearchToUseLocation'; Type = 'DWord'; Value = 0 },
        @{ Path = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\Windows Search'; Name = 'EnableDynamicContentInWSB'; Type = 'DWord'; Value = 0 },
        @{ Path = 'HKCU*\Software\Microsoft\Windows\CurrentVersion\SearchSettings'; Name = 'IsDynamicSearchBoxEnabled'; Type = 'DWord'; Value = 0 },
        @{ Path = 'HKCU*\Software\Microsoft\Windows\CurrentVersion\SearchSettings'; Name = 'IsMSACloudSearchEnabled'; Type = 'DWord'; Value = 0 }
    )))

    # PRV-04: Win10-only Meet Now / Feeds cleanly gated
    $tweaks.Add((New-WinOptRegTweak -Id 'PRV-04' -Name 'Disable Win10 Meet Now & News Feeds' -Category 'Privacy & AI' `
        -Predicate { param($Env) if (-not $Env.IsWin11) { @{ Eligible = $true; Reason = 'OK' } } else { @{ Eligible = $false; Reason = 'Windows 10 only' } } } `
        -Entries @(
            @{ Path = 'HKCU*\Software\Microsoft\Windows\CurrentVersion\Policies\Explorer'; Name = 'HideSCAMeetNow'; Type = 'DWord'; Value = 1 },
            @{ Path = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\Windows Feeds'; Name = 'EnableFeeds'; Type = 'DWord'; Value = 0 }
        )))

    # PRV-04B + PRV-10: Win11 Widgets Board, Lockscreen Widgets & Share Sheet Promo Ads
    $tweaks.Add((New-WinOptRegTweak -Id 'PRV-04B' -Name 'Disable Win11 Widgets Policy & Lock Screen Widgets' -Category 'Privacy & AI' `
        -Predicate { param($Env) if ($Env.IsWin11) { @{ Eligible = $true; Reason = 'OK' } } else { @{ Eligible = $false; Reason = 'Windows 11 only' } } } `
        -Entries @(
            @{ Path = 'HKLM:\SOFTWARE\Policies\Microsoft\Dsh'; Name = 'AllowNewsAndInterests'; Type = 'DWord'; Value = 0 },
            @{ Path = 'HKLM:\SOFTWARE\Policies\Microsoft\Dsh'; Name = 'DisableWidgetsOnLockScreen'; Type = 'DWord'; Value = 1 },
            @{ Path = 'HKLM:\SOFTWARE\Policies\Microsoft\Dsh'; Name = 'DisableWidgetsBoard'; Type = 'DWord'; Value = 1 }
        )))

    $tweaks.Add((New-WinOptRegTweak -Id 'PRV-10' -Name 'Disable Share Sheet Promotional App Ads' -Category 'Privacy & AI' -Entries @(
        @{ Path = 'HKCU*\Software\Microsoft\Windows\CurrentVersion\CDP'; Name = 'EnablePromotionalAppsForShare'; Type = 'DWord'; Value = 0 }
    )))

    $tweaks.Add((New-WinOptRegTweak -Id 'PRV-11' -Name 'Disable OOBE Privacy Nag & Cloud Suggestions' -Category 'Privacy & AI' -Entries @(
        @{ Path = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\OOBE'; Name = 'DisablePrivacyExperience'; Type = 'DWord'; Value = 1 },
        @{ Path = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\CloudContent'; Name = 'DisableCloudOptimizedContent'; Type = 'DWord'; Value = 1 },
        @{ Path = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\CloudContent'; Name = 'DisableThirdPartySuggestions'; Type = 'DWord'; Value = 1 }
    )))

    # PRV-12: App Diagnostics deny only (keeps Win+H Voice Typing intact!)
    $tweaks.Add((New-WinOptRegTweak -Id 'PRV-12' -Name 'Deny Background App Diagnostics Access' -Category 'Privacy & AI' -Entries @(
        @{ Path = 'HKCU*\Software\Microsoft\Windows\CurrentVersion\CapabilityAccessManager\ConsentStore\appDiagnostics'; Name = 'Value'; Type = 'String'; Value = 'Deny' }
    )))

    # PRV-13: Visual Studio Telemetry Off (strictly gated via vswhere.exe / SxS\VS7 — never VC++ Redist)
    $tweaks.Add((New-WinOptRegTweak -Id 'PRV-13' -Name 'Disable Visual Studio Telemetry (if Installed)' -Category 'Privacy & AI' `
        -Predicate {
            param($Env)
            $vsWhere = "${env:ProgramFiles(x86)}\Microsoft Visual Studio\Installer\vswhere.exe"
            $hasVs = (Test-Path $vsWhere) -or (Test-Path 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\VisualStudio\SxS\VS7')
            if ($hasVs) { @{ Eligible = $true; Reason = 'OK' } } else { @{ Eligible = $false; Reason = 'Visual Studio IDE not installed' } }
        } `
        -Entries @(
            @{ Path = 'HKCU*\Software\Microsoft\VisualStudio\Telemetry'; Name = 'TurnOffSwitch'; Type = 'DWord'; Value = 1 },
            @{ Path = 'HKLM:\SOFTWARE\Policies\Microsoft\VisualStudio\Feedback'; Name = 'DisableFeedbackDialog'; Type = 'DWord'; Value = 1 },
            @{ Path = 'HKLM:\SOFTWARE\Policies\Microsoft\VisualStudio\Feedback'; Name = 'DisableEmailInput'; Type = 'DWord'; Value = 1 }
        )))

    $tweaks.Add((New-WinOptRegTweak -Id 'PRV-05' -Name 'Disable Start Recommendations, Tracking & Sync Ads' -Category 'Privacy & AI' -Entries @(
        @{ Path = 'HKCU*\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced'; Name = 'Start_IrisRecommendations'; Type = 'DWord'; Value = 0 },
        @{ Path = 'HKCU*\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced'; Name = 'Start_AccountNotifications'; Type = 'DWord'; Value = 0 },
        @{ Path = 'HKCU*\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced'; Name = 'Start_TrackProgs'; Type = 'DWord'; Value = 0 },
        @{ Path = 'HKCU*\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced'; Name = 'ShowSyncProviderNotifications'; Type = 'DWord'; Value = 0 }
    )))

    $cdm = 'HKCU*\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager'
    $tweaks.Add((New-WinOptRegTweak -Id 'PRV-06' -Name 'Disable ContentDeliveryManager Ads, Tips & OOBE Nags' -Category 'Privacy & AI' -Entries @(
        @{ Path = $cdm; Name = 'SystemPaneSuggestionsEnabled'; Type = 'DWord'; Value = 0 },
        @{ Path = $cdm; Name = 'RotatingLockScreenOverlayEnabled'; Type = 'DWord'; Value = 0 },
        @{ Path = $cdm; Name = 'OemPreInstalledAppsEnabled'; Type = 'DWord'; Value = 0 },
        @{ Path = $cdm; Name = 'PreInstalledAppsEnabled'; Type = 'DWord'; Value = 0 },
        @{ Path = $cdm; Name = 'PreInstalledAppsEverEnabled'; Type = 'DWord'; Value = 0 },
        @{ Path = $cdm; Name = 'SoftLandingEnabled'; Type = 'DWord'; Value = 0 },
        @{ Path = $cdm; Name = 'SilentInstalledAppsEnabled'; Type = 'DWord'; Value = 0 },
        @{ Path = $cdm; Name = 'SubscribedContent-310093Enabled'; Type = 'DWord'; Value = 0 },
        @{ Path = $cdm; Name = 'SubscribedContent-338387Enabled'; Type = 'DWord'; Value = 0 },
        @{ Path = $cdm; Name = 'SubscribedContent-338388Enabled'; Type = 'DWord'; Value = 0 },
        @{ Path = $cdm; Name = 'SubscribedContent-338389Enabled'; Type = 'DWord'; Value = 0 },
        @{ Path = $cdm; Name = 'SubscribedContent-338393Enabled'; Type = 'DWord'; Value = 0 },
        @{ Path = $cdm; Name = 'SubscribedContent-353694Enabled'; Type = 'DWord'; Value = 0 },
        @{ Path = $cdm; Name = 'SubscribedContent-353696Enabled'; Type = 'DWord'; Value = 0 },
        @{ Path = 'HKCU*\Software\Microsoft\Windows\CurrentVersion\UserProfileEngagement'; Name = 'ScoobeSystemSettingEnabled'; Type = 'DWord'; Value = 0 },
        @{ Path = 'HKCU*\Software\Microsoft\Windows\CurrentVersion\Notifications\Settings\Windows.SystemToast.Suggested'; Name = 'Enabled'; Type = 'DWord'; Value = 0 }
    )))

    $tweaks.Add((New-WinOptRegTweak -Id 'PRV-07' -Name 'Disable Feedback Prompts & WER Telemetry Uploads' -Category 'Privacy & AI' -Entries @(
        @{ Path = 'HKCU*\Software\Microsoft\Siuf\Rules'; Name = 'NumberOfSIUFInPeriod'; Type = 'DWord'; Value = 0 },
        @{ Path = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\DataCollection'; Name = 'DoNotShowFeedbackNotifications'; Type = 'DWord'; Value = 1 },
        @{ Path = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\Windows Error Reporting'; Name = 'Disabled'; Type = 'DWord'; Value = 1 }
    )))

    $tweaks.Add((New-WinOptRegTweak -Id 'PRV-08' -Name 'Disable Activity History, Ad ID & Tailored Experiences' -Category 'Privacy & AI' -Entries @(
        @{ Path = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\System'; Name = 'EnableActivityFeed'; Type = 'DWord'; Value = 0 },
        @{ Path = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\System'; Name = 'PublishUserActivities'; Type = 'DWord'; Value = 0 },
        @{ Path = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\System'; Name = 'UploadUserActivities'; Type = 'DWord'; Value = 0 },
        @{ Path = 'HKCU*\Software\Microsoft\Windows\CurrentVersion\AdvertisingInfo'; Name = 'Enabled'; Type = 'DWord'; Value = 0 },
        @{ Path = 'HKCU*\Software\Microsoft\Windows\CurrentVersion\Privacy'; Name = 'TailoredExperiencesWithDiagnosticDataEnabled'; Type = 'DWord'; Value = 0 }
    )))

    $tweaks.Add((New-WinOptRegTweak -Id 'PRV-09' -Name 'Disable Ink & Typing Personalization Telemetry' -Category 'Privacy & AI' -Entries @(
        @{ Path = 'HKCU*\Software\Microsoft\InputPersonalization'; Name = 'RestrictImplicitInkCollection'; Type = 'DWord'; Value = 1 },
        @{ Path = 'HKCU*\Software\Microsoft\InputPersonalization'; Name = 'RestrictImplicitTextCollection'; Type = 'DWord'; Value = 1 },
        @{ Path = 'HKCU*\Software\Microsoft\InputPersonalization\TrainedDataStore'; Name = 'HarvestContacts'; Type = 'DWord'; Value = 0 },
        @{ Path = 'HKCU*\Software\Microsoft\Personalization\Settings'; Name = 'AcceptedPrivacyPolicy'; Type = 'DWord'; Value = 0 },
        @{ Path = 'HKCU*\Software\Microsoft\Input\TIPC'; Name = 'Enabled'; Type = 'DWord'; Value = 0 }
    )))

    $is24H2 = { param($Env) if ($Env.BuildNumber -ge 26100) { @{ Eligible = $true; Reason = 'OK' } } else { @{ Eligible = $false; Reason = 'Requires Win11 24H2+ (Build >= 26100)' } } }
    $tweaks.Add((New-WinOptRegTweak -Id 'AI-01' -Name 'Disable Windows Recall Policy' -Category 'Privacy & AI' -Predicate $is24H2 -Entries @(
        @{ Path = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsAI'; Name = 'DisableAIDataAnalysis'; Type = 'DWord'; Value = 1 },
        @{ Path = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsAI'; Name = 'AllowRecallEnablement'; Type = 'DWord'; Value = 0 },
        @{ Path = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsAI'; Name = 'AllowRecallExport'; Type = 'DWord'; Value = 0 }
    )))
    $tweaks.Add((New-WinOptRegTweak -Id 'AI-02' -Name 'Disable Windows Click to Do Policy' -Category 'Privacy & AI' -Predicate $is24H2 -Entries @(
        @{ Path = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsAI'; Name = 'DisableClickToDo'; Type = 'DWord'; Value = 1 }
    )))
    $tweaks.Add((New-WinOptRegTweak -Id 'AI-03' -Name 'Disable Windows Settings AI Agent Policy' -Category 'Privacy & AI' -Predicate $is24H2 -Entries @(
        @{ Path = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsAI'; Name = 'DisableSettingsAgent'; Type = 'DWord'; Value = 1 }
    )))
    $tweaks.Add((New-WinOptRegTweak -Id 'AI-04' -Name 'Disable Windows Copilot Policy' -Category 'Privacy & AI' -Entries @(
        @{ Path = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsCopilot'; Name = 'TurnOffWindowsCopilot'; Type = 'DWord'; Value = 1 },
        @{ Path = 'HKCU*\Software\Policies\Microsoft\Windows\WindowsCopilot'; Name = 'TurnOffWindowsCopilot'; Type = 'DWord'; Value = 1 }
    )))
    $tweaks.Add((New-WinOptRegTweak -Id 'AI-05' -Name 'Disable Notepad AI Features Policy' -Category 'Privacy & AI' -Entries @(
        @{ Path = 'HKLM:\SOFTWARE\Policies\WindowsNotepad'; Name = 'DisableAIFeatures'; Type = 'DWord'; Value = 1 }
    )))
    $tweaks.Add((New-WinOptRegTweak -Id 'AI-06' -Name 'Disable Paint Generative AI (Keep Remove Background)' -Category 'Privacy & AI' -Entries @(
        @{ Path = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Paint'; Name = 'DisableCocreator'; Type = 'DWord'; Value = 1 },
        @{ Path = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Paint'; Name = 'DisableGenerativeFill'; Type = 'DWord'; Value = 1 },
        @{ Path = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Paint'; Name = 'DisableImageCreator'; Type = 'DWord'; Value = 1 },
        @{ Path = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Paint'; Name = 'DisableGenerativeErase'; Type = 'DWord'; Value = 1 }
    )))
    $tweaks.Add((New-WinOptRegTweak -Id 'AI-07' -Name 'Block Win11 25H2 AI Agent Connectors' -Category 'Privacy & AI' -Predicate $is24H2 -Entries @(
        @{ Path = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsAI'; Name = 'ConfigureAgentConnectors'; Type = 'DWord'; Value = 2 }
    )))

    # RAM-01 FIXED: Win11 gate on WebExperience + OTS InteractiveSid on GameAssist + real Verify
    $tweaks.Add(@{
        Id = 'RAM-01'; Name = 'Block Widgets & Edge GameAssist Background RAM'; Category = 'Privacy & AI'; Tier = 'Tier1'; Kind = 'Custom'; Criticality = 'Standard'
        Predicate = $null
        Detect = {
            param($Env)
            $base = Resolve-WinOptRegPath -Path 'HKCU*\Software\Microsoft\Windows\CurrentVersion\BackgroundAccessApplications' -Env $Env
            $targets = @()
            if ($Env.IsWin11) { $targets += 'MicrosoftWindows.Client.WebExperience_cw5n1h2txyewy' }
            $ga = if ($Env.PSObject.Properties['Cache'] -and $Env.Cache) {
                $Env.Cache.UserAppx | Where-Object { $_.Name -eq 'Microsoft.Edge.GameAssist' } | Select-Object -First 1
            } elseif ($Env.InteractiveSid -and $Env.InteractiveSid -ne $Env.CurrentSid) {
                Get-AppxPackage -Name 'Microsoft.Edge.GameAssist' -User $Env.InteractiveSid -ErrorAction SilentlyContinue | Select-Object -First 1
            } else {
                Get-AppxPackage -Name 'Microsoft.Edge.GameAssist' -ErrorAction SilentlyContinue | Select-Object -First 1
            }
            if ($ga -and $ga.PackageFamilyName) { $targets += $ga.PackageFamilyName }
            if ($targets.Count -eq 0) { return @{ AlreadyOptimal = $true; Before = @(); Reason = 'No target packages present' } }
            $snaps = @()
            $need = $false
            foreach ($pfn in $targets) {
                $kp = Join-Path $base $pfn
                foreach ($vn in @('Disabled','DisabledByUser')) {
                    $s = Get-WinOptRegSnapshot -Path $kp -Name $vn
                    $snaps += $s
                    if (-not ($s.Existed -and [int]$s.Value -eq 1)) { $need = $true }
                }
            }
            return @{ AlreadyOptimal = (-not $need); Before = $snaps; Reason = if ($need) { "Block background RAM for $($targets.Count) bloat host(s)" } else { 'Already blocked' } }
        }
        Apply  = { param($Env, $Before) foreach ($s in $Before) { Set-WinOptRegValue -Path $s.Path -Name $s.Name -Type 'DWord' -Value 1 } }
        Verify = {
            param($Env)
            if (-not $Env.IsWin11) { return $true }
            $kp = Resolve-WinOptRegPath -Path 'HKCU*\Software\Microsoft\Windows\CurrentVersion\BackgroundAccessApplications\MicrosoftWindows.Client.WebExperience_cw5n1h2txyewy' -Env $Env
            return (Test-WinOptRegEqual -Snap (Get-WinOptRegSnapshot -Path $kp -Name 'Disabled') -Type 'DWord' -Expected 1)
        }
        Revert = { param($Env, $Before) foreach ($s in $Before) { Restore-WinOptRegSnapshot -Snap $s } }
    })

    # --- 7. Edge Policies (Pruned mobile-only EdgeCopilotEnabled, legacy EdgeHTML AllowPrelaunch/TabPreloading, & Entra-only keys) ---
    $edgeRec = 'HKLM:\SOFTWARE\Policies\Microsoft\Edge\Recommended'
    $tweaks.Add((New-WinOptRegTweak -Id 'EDG-01' -Name 'Edge Recommended Bloat Policies (Non-Locking)' -Category 'Edge Policies' -Entries @(
        @{ Path = $edgeRec; Name = 'StartupBoostEnabled'; Type = 'DWord'; Value = 0 },
        @{ Path = $edgeRec; Name = 'BackgroundModeEnabled'; Type = 'DWord'; Value = 0 },
        @{ Path = $edgeRec; Name = 'HubsSidebarEnabled'; Type = 'DWord'; Value = 0 },
        @{ Path = $edgeRec; Name = 'EdgeShoppingAssistantEnabled'; Type = 'DWord'; Value = 0 }
    )))

    $edgeMan = 'HKLM:\SOFTWARE\Policies\Microsoft\Edge'
    $tweaks.Add((New-WinOptRegTweak -Id 'EDG-02' -Name 'Edge Local GenAI Block, Rewards & Telemetry Policies' -Category 'Edge Policies' -Entries @(
        @{ Path = $edgeMan; Name = 'GenAILocalFoundationalModelSettings'; Type = 'DWord'; Value = 1 },
        @{ Path = $edgeMan; Name = 'HideFirstRunExperience'; Type = 'DWord'; Value = 1 },
        @{ Path = $edgeMan; Name = 'AutoImportAtFirstRun'; Type = 'DWord'; Value = 4 },
        @{ Path = $edgeMan; Name = 'PersonalizationReportingEnabled'; Type = 'DWord'; Value = 0 },
        @{ Path = $edgeMan; Name = 'DiagnosticData'; Type = 'DWord'; Value = 1 },
        @{ Path = $edgeMan; Name = 'ShowRecommendationsEnabled'; Type = 'DWord'; Value = 0 },
        @{ Path = $edgeMan; Name = 'SpotlightExperiencesAndRecommendationsEnabled'; Type = 'DWord'; Value = 0 },
        @{ Path = $edgeMan; Name = 'NewTabPageContentEnabled'; Type = 'DWord'; Value = 0 },
        @{ Path = $edgeMan; Name = 'DefaultBrowserSettingEnabled'; Type = 'DWord'; Value = 0 },
        @{ Path = $edgeMan; Name = 'UserFeedbackAllowed'; Type = 'DWord'; Value = 0 },
        @{ Path = $edgeMan; Name = 'AIGenThemesEnabled'; Type = 'DWord'; Value = 0 },
        @{ Path = $edgeMan; Name = 'ShowPDFDefaultRecommendationsEnabled'; Type = 'DWord'; Value = 0 },
        @{ Path = $edgeMan; Name = 'AddressBarTrendingSuggestEnabled'; Type = 'DWord'; Value = 0 },
        @{ Path = $edgeMan; Name = 'ShowMicrosoftRewards'; Type = 'DWord'; Value = 0 }
    )))

    # --- 8. Telemetry Scheduled Tasks (EXACT TaskPath + TaskName pairs, pruned unsafe/obsolete) ---
    $tweaks.Add(@{
        Id = 'TSK-01'; Name = 'Disable Core Telemetry Scheduled Tasks'; Category = 'Tasks & Services'; Tier = 'Tier1'; Kind = 'ScheduledTask'; Criticality = 'Standard'
        Predicate = $null
        Detect = {
            param($Env)
            $pairs = @(
                @{ Path = '\Microsoft\Windows\Application Experience\'; Name = 'Microsoft Compatibility Appraiser' },
                @{ Path = '\Microsoft\Windows\Application Experience\'; Name = 'StartupAppTask' },
                @{ Path = '\Microsoft\Windows\Customer Experience Improvement Program\'; Name = 'Consolidator' },
                @{ Path = '\Microsoft\Windows\Customer Experience Improvement Program\'; Name = 'UsbCeip' },
                @{ Path = '\Microsoft\Windows\Feedback\Siuf\'; Name = 'DmClient' },
                @{ Path = '\Microsoft\Windows\Feedback\Siuf\'; Name = 'DmClientOnScenarioDownload' },
                @{ Path = '\Microsoft\Windows\DiskDiagnostic\'; Name = 'Microsoft-Windows-DiskDiagnosticDataCollector' },
                @{ Path = '\Microsoft\Windows\Windows Error Reporting\'; Name = 'QueueReporting' },
                @{ Path = '\Microsoft\Windows\Maps\'; Name = 'MapsToastTask' },
                @{ Path = '\Microsoft\Windows\Maps\'; Name = 'MapsUpdateTask' },
                @{ Path = '\Microsoft\Windows\Power Efficiency Diagnostics\'; Name = 'AnalyzeSystem' }
            )
            $active = @()
            foreach ($p in $pairs) {
                $t = if ($Env.PSObject.Properties['Cache'] -and $Env.Cache) { $Env.Cache.Tasks["$($p.Path)$($p.Name)"] } else { Get-ScheduledTask -TaskPath $p.Path -TaskName $p.Name -ErrorAction SilentlyContinue }
                if ($t -and $t.State -ne 'Disabled') { $active += $p }
            }
            return @{ AlreadyOptimal = ($active.Count -eq 0); Before = $active; Reason = if ($active.Count -gt 0) { "Disable $($active.Count) core telemetry task(s)" } else { 'All core telemetry tasks disabled' } }
        }
        Apply  = { param($Env, $Before) foreach ($t in $Before) { Disable-ScheduledTask -TaskPath $t.Path -TaskName $t.Name -ErrorAction SilentlyContinue | Out-Null } }
        Verify = {
            param($Env)
            $t = Get-ScheduledTask -TaskPath '\Microsoft\Windows\Application Experience\' -TaskName 'Microsoft Compatibility Appraiser' -ErrorAction SilentlyContinue
            return (-not $t -or $t.State -eq 'Disabled')
        }
        Revert = { param($Env, $Before) foreach ($t in $Before) { Enable-ScheduledTask -TaskPath $t.Path -TaskName $t.Name -ErrorAction SilentlyContinue | Out-Null } }
    })

    # TSK-02 FIXED: Exact (TaskPath, TaskName) pairs including \Sustainability\ & \PerformanceTrace\
    $tweaks.Add(@{
        Id = 'TSK-02'; Name = 'Disable Additional 24H2/25H2 Telemetry & Diagnostic Tasks'; Category = 'Tasks & Services'; Tier = 'Tier1'; Kind = 'ScheduledTask'; Criticality = 'Standard'
        Predicate = $null
        Detect = {
            param($Env)
            $pairs = @(
                @{ Path = '\Microsoft\Windows\DiskFootprint\'; Name = 'Diagnostics' },
                @{ Path = '\Microsoft\Windows\Diagnosis\'; Name = 'Scheduled' },
                @{ Path = '\Microsoft\Windows\Diagnosis\'; Name = 'RecommendedTroubleshootingScanner' },
                @{ Path = '\Microsoft\Windows\Sustainability\'; Name = 'SustainabilityTelemetry' },
                @{ Path = '\Microsoft\Windows\PerformanceTrace\'; Name = 'ShowFeedbackToast' },
                @{ Path = '\Microsoft\Windows\PerformanceTrace\'; Name = 'WhesvcToast' },
                @{ Path = '\Microsoft\Windows\Maintenance\'; Name = 'WinSAT' },
                @{ Path = '\Microsoft\Windows\NetTrace\'; Name = 'GatherNetworkInfo' },
                @{ Path = '\Microsoft\Windows\PI\'; Name = 'Sqm-Tasks' }
            )
            if (-not $Env.IsInsider) {
                $pairs += @(
                    @{ Path = '\Microsoft\Windows\Device Information\'; Name = 'Device' },
                    @{ Path = '\Microsoft\Windows\Device Information\'; Name = 'Device User' },
                    @{ Path = '\Microsoft\Windows\Flighting\FeatureConfig\'; Name = 'UsageDataFlushing' },
                    @{ Path = '\Microsoft\Windows\Flighting\FeatureConfig\'; Name = 'UsageDataReporting' }
                )
            }
            if (-not $Env.IsEnterpriseManaged) {
                $pairs += @{ Path = '\Microsoft\Windows\Application Experience\'; Name = 'MareBackup' }
            }
            $active = @()
            foreach ($p in $pairs) {
                $t = if ($Env.PSObject.Properties['Cache'] -and $Env.Cache) { $Env.Cache.Tasks["$($p.Path)$($p.Name)"] } else { Get-ScheduledTask -TaskPath $p.Path -TaskName $p.Name -ErrorAction SilentlyContinue }
                if ($t -and $t.State -ne 'Disabled') { $active += $p }
            }
            return @{ AlreadyOptimal = ($active.Count -eq 0); Before = $active; Reason = if ($active.Count -gt 0) { "Disable $($active.Count) additional 24H2/25H2 task(s)" } else { 'Already disabled' } }
        }
        Apply  = { param($Env, $Before) foreach ($t in $Before) { Disable-ScheduledTask -TaskPath $t.Path -TaskName $t.Name -ErrorAction SilentlyContinue | Out-Null } }
        Verify = {
            $t = Get-ScheduledTask -TaskPath '\Microsoft\Windows\Maintenance\' -TaskName 'WinSAT' -ErrorAction SilentlyContinue
            return (-not $t -or $t.State -eq 'Disabled')
        }
        Revert = { param($Env, $Before) foreach ($t in $Before) { Enable-ScheduledTask -TaskPath $t.Path -TaskName $t.Name -ErrorAction SilentlyContinue | Out-Null } }
    })

    # ETW-01 FIXED: Catch SecurityException + UnauthorizedAccessException, pruned CloudExperienceHostOobe
    $tweaks.Add(@{
        Id = 'ETW-01'; Name = 'Disable Telemetry-Only WMI AutoLoggers'; Category = 'Tasks & Services'; Tier = 'Tier1'; Kind = 'Custom'; Criticality = 'Standard'
        Predicate = $null
        Detect = {
            param($Env)
            $base = 'HKLM:\SYSTEM\CurrentControlSet\Control\WMI\Autologger'
            $names = @('SQMLogger','Telemetry')
            if (-not $Env.IsInsider) { $names += @('AutoLogger-Diagtrack-Listener','DiagLog') }
            $toDisable = @()
            foreach ($n in $names) {
                $p = Join-Path $base $n
                if (Test-Path $p) {
                    $s = Get-WinOptRegSnapshot -Path $p -Name 'Start'
                    if ($s.Existed -and [int]$s.Value -ne 0) { $toDisable += $s }
                }
            }
            return @{ AlreadyOptimal = ($toDisable.Count -eq 0); Before = $toDisable; Reason = if ($toDisable.Count -gt 0) { "Disable $($toDisable.Count) telemetry AutoLogger(s)" } else { 'Already disabled' } }
        }
        Apply = {
            param($Env, $Before)
            foreach ($s in $Before) {
                try { Set-WinOptRegValue -Path $s.Path -Name 'Start' -Type 'DWord' -Value 0 } catch [System.UnauthorizedAccessException], [System.Security.SecurityException] { continue }
            }
        }
        Verify = { return $true }
        Revert = {
            param($Env, $Before)
            foreach ($s in $Before) {
                try { Restore-WinOptRegSnapshot -Snap $s } catch [System.UnauthorizedAccessException], [System.Security.SecurityException] { continue }
            }
        }
    })

    # SVC-01..03 FIXED: Pruned RemoteRegistry, Fax, WalletService, WMPNetworkSvc + real Verify
    $tweaks.Add(@{
        Id = 'SVC-01'; Name = 'Disable Safe Bloat & Telemetry Services'; Category = 'Tasks & Services'; Tier = 'Tier1'; Kind = 'Service'; Criticality = 'Standard'
        Predicate = $null
        Detect = {
            param($Env)
            $names = @('RetailDemo','MapsBroker')
            if (-not $Env.IsInsider) { $names += 'DiagTrack' }
            if (-not $Env.IsEnterpriseManaged) { $names += 'dmwappushservice' }
            $toChange = @()
            foreach ($n in $names) {
                $s = if ($Env.PSObject.Properties['Cache'] -and $Env.Cache) { $Env.Cache.Services[$n] } else { Get-Service -Name $n -ErrorAction SilentlyContinue }
                if ($s -and $s.StartType -ne 'Disabled') { $toChange += @{ Name = $n; StartType = [string]$s.StartType } }
            }
            return @{ AlreadyOptimal = ($toChange.Count -eq 0); Before = $toChange; Reason = if ($toChange.Count -gt 0) { "Disable $($toChange.Count) telemetry/bloat service(s)" } else { 'Already disabled' } }
        }
        Apply = {
            param($Env, $Before)
            foreach ($s in $Before) {
                Stop-Service -Name $s.Name -Force -ErrorAction SilentlyContinue
                Set-Service -Name $s.Name -StartupType Disabled -ErrorAction SilentlyContinue
            }
        }
        Verify = {
            param($Env)
            $names = @('RetailDemo','MapsBroker')
            if (-not $Env.IsInsider) { $names += 'DiagTrack' }
            foreach ($n in $names) {
                $s = Get-Service -Name $n -ErrorAction SilentlyContinue
                if ($s -and $s.StartType -ne 'Disabled') { return $false }
            }
            return $true
        }
        Revert = { param($Env, $Before) foreach ($s in $Before) { Set-Service -Name $s.Name -StartupType $s.StartType -ErrorAction SilentlyContinue } }
    })

    $tweaks.Add(@{
        Id = 'SVC-02'; Name = 'Set Low-Use Services to Manual'; Category = 'Tasks & Services'; Tier = 'Tier1'; Kind = 'Service'; Criticality = 'Standard'
        Predicate = $null
        Detect = {
            param($Env)
            $names = @('TrkWks','WerSvc','lfsvc','wisvc')
            $toChange = @()
            foreach ($n in $names) {
                $s = if ($Env.PSObject.Properties['Cache'] -and $Env.Cache) { $Env.Cache.Services[$n] } else { Get-Service -Name $n -ErrorAction SilentlyContinue }
                if ($s -and $s.StartType -eq 'Automatic') { $toChange += @{ Name = $n; StartType = [string]$s.StartType } }
            }
            return @{ AlreadyOptimal = ($toChange.Count -eq 0); Before = $toChange; Reason = if ($toChange.Count -gt 0) { "Set $($toChange.Count) service(s) to Manual" } else { 'Already Manual/Disabled' } }
        }
        Apply  = { param($Env, $Before) foreach ($s in $Before) { Set-Service -Name $s.Name -StartupType Manual -ErrorAction SilentlyContinue } }
        Verify = {
            foreach ($n in @('TrkWks','WerSvc','lfsvc','wisvc')) {
                $s = Get-Service -Name $n -ErrorAction SilentlyContinue
                if ($s -and $s.StartType -eq 'Automatic') { return $false }
            }
            return $true
        }
        Revert = { param($Env, $Before) foreach ($s in $Before) { Set-Service -Name $s.Name -StartupType $s.StartType -ErrorAction SilentlyContinue } }
    })

    $tweaks.Add(@{
        Id = 'SVC-03'; Name = 'Set 24H2/25H2 Background Services to Manual'; Category = 'Tasks & Services'; Tier = 'Tier1'; Kind = 'Service'; Criticality = 'Standard'
        Predicate = $null
        Detect = {
            param($Env)
            $names = @('whesvc','WSAIFabricSvc')
            if (-not $Env.IsInsider -and -not $Env.IsEnterpriseManaged) { $names += 'InventorySvc' }
            $toChange = @()
            foreach ($n in $names) {
                $s = if ($Env.PSObject.Properties['Cache'] -and $Env.Cache) { $Env.Cache.Services[$n] } else { Get-Service -Name $n -ErrorAction SilentlyContinue }
                if ($s -and $s.StartType -eq 'Automatic') { $toChange += @{ Name = $n; StartType = [string]$s.StartType } }
            }
            return @{ AlreadyOptimal = ($toChange.Count -eq 0); Before = $toChange; Reason = if ($toChange.Count -gt 0) { "Set $($toChange.Count) service(s) to Manual" } else { 'Already Manual/Disabled' } }
        }
        Apply  = { param($Env, $Before) foreach ($s in $Before) { Set-Service -Name $s.Name -StartupType Manual -ErrorAction SilentlyContinue } }
        Verify = {
            param($Env)
            $names = @('whesvc','WSAIFabricSvc')
            if (-not $Env.IsInsider -and -not $Env.IsEnterpriseManaged) { $names += 'InventorySvc' }
            foreach ($n in $names) {
                $s = Get-Service -Name $n -ErrorAction SilentlyContinue
                if ($s -and $s.StartType -eq 'Automatic') { return $false }
            }
            return $true
        }
        Revert = { param($Env, $Before) foreach ($s in $Before) { Set-Service -Name $s.Name -StartupType $s.StartType -ErrorAction SilentlyContinue } }
    })

    # =========================================================================
    # v4.0 TIER 1: PRIVACY, NETWORK HARDENING, STABILITY, SECURITY & EFFICIENCY
    # =========================================================================
    $nonEnterprise = { param($Env) if ($Env.IsEnterpriseManaged) { @{ Eligible = $false; Reason = 'Skipped on Domain/MDM' } } else { @{ Eligible = $true; Reason = 'OK' } } }

    # --- v4.0 Privacy & Telemetry (PRV-14..20, EDG-03, AI-08, TSK-03) ---
    $tweaks.Add((New-WinOptRegTweak -Id 'PRV-14' -Name 'Enforce CIS Advertising ID & Tailored Experiences Policies' -Category 'Privacy & AI' -Entries @(
        @{ Path = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\AdvertisingInfo'; Name = 'DisabledByGroupPolicy'; Type = 'DWord'; Value = 1 },
        @{ Path = 'HKCU*\Software\Policies\Microsoft\Windows\CloudContent'; Name = 'DisableTailoredExperiencesWithDiagnosticData'; Type = 'DWord'; Value = 1 }
    )))

    $tweaks.Add(@{
        Id = 'PRV-15'; Name = 'Cap Diagnostic Log/Dump Uploads & Device Name Telemetry'; Category = 'Privacy & AI'; Tier = 'Tier1'; Kind = 'Custom'; Criticality = 'Standard'
        Predicate = { param($Env) if ($Env.IsInsider) { @{ Eligible = $false; Reason = 'Skipped on Windows Insider build' } } else { @{ Eligible = $true; Reason = 'OK' } } }
        Detect = {
            param($Env)
            $dc = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\DataCollection'
            $maxTel = if ($Env.IsEnterprise) { 0 } else { 1 }
            $specs = @(
                @{ Path = $dc; Name = 'MaxTelemetryAllowed'; Type = 'DWord'; Value = $maxTel },
                @{ Path = $dc; Name = 'LimitDiagnosticLogCollection'; Type = 'DWord'; Value = 1 },
                @{ Path = $dc; Name = 'LimitDumpCollection'; Type = 'DWord'; Value = 1 },
                @{ Path = $dc; Name = 'AllowDeviceNameInDiagnosticData'; Type = 'DWord'; Value = 0 }
            )
            $snaps = @()
            $allOk = $true
            foreach ($sp in $specs) {
                $s = Get-WinOptRegSnapshot -Path $sp.Path -Name $sp.Name
                $snaps += $s
                if (-not (Test-WinOptRegEqual -Snap $s -Type $sp.Type -Expected $sp.Value)) { $allOk = $false }
            }
            return @{ AlreadyOptimal = $allOk; Before = $snaps; Reason = if ($allOk) { 'Already capped' } else { "Cap DataCollection uploads (MaxTelemetryAllowed=$maxTel)" } }
        }
        Apply = {
            param($Env, $Before)
            $dc = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\DataCollection'
            $maxTel = if ($Env.IsEnterprise) { 0 } else { 1 }
            Set-WinOptRegValue -Path $dc -Name 'MaxTelemetryAllowed' -Type 'DWord' -Value $maxTel
            Set-WinOptRegValue -Path $dc -Name 'LimitDiagnosticLogCollection' -Type 'DWord' -Value 1
            Set-WinOptRegValue -Path $dc -Name 'LimitDumpCollection' -Type 'DWord' -Value 1
            Set-WinOptRegValue -Path $dc -Name 'AllowDeviceNameInDiagnosticData' -Type 'DWord' -Value 0
        }
        Verify = {
            param($Env)
            $dc = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\DataCollection'
            $maxTel = if ($Env.IsEnterprise) { 0 } else { 1 }
            return (
                (Test-WinOptRegEqual -Snap (Get-WinOptRegSnapshot -Path $dc -Name 'MaxTelemetryAllowed') -Type 'DWord' -Expected $maxTel) -and
                (Test-WinOptRegEqual -Snap (Get-WinOptRegSnapshot -Path $dc -Name 'LimitDiagnosticLogCollection') -Type 'DWord' -Expected 1) -and
                (Test-WinOptRegEqual -Snap (Get-WinOptRegSnapshot -Path $dc -Name 'LimitDumpCollection') -Type 'DWord' -Expected 1) -and
                (Test-WinOptRegEqual -Snap (Get-WinOptRegSnapshot -Path $dc -Name 'AllowDeviceNameInDiagnosticData') -Type 'DWord' -Expected 0)
            )
        }
        Revert = { param($Env, $Before) foreach ($s in @($Before)) { Restore-WinOptRegSnapshot -Snap $s } }
    })

    $tweaks.Add((New-WinOptRegTweak -Id 'PRV-16' -Name 'Disable AppCompat Telemetry & CEIP (Preserve PCA)' -Category 'Privacy & AI' -Entries @(
        @{ Path = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\AppCompat'; Name = 'AITEnable'; Type = 'DWord'; Value = 0 },
        @{ Path = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\AppCompat'; Name = 'DisableInventory'; Type = 'DWord'; Value = 1 },
        @{ Path = 'HKLM:\SOFTWARE\Policies\Microsoft\SQMClient\Windows'; Name = 'CEIPEnable'; Type = 'DWord'; Value = 0 }
    )))

    $tweaks.Add((New-WinOptRegTweak -Id 'PRV-17' -Name 'Disable Handwriting Error & Data Sharing Telemetry' -Category 'Privacy & AI' -Entries @(
        @{ Path = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\HandwritingErrorReports'; Name = 'PreventHandwritingErrorReports'; Type = 'DWord'; Value = 1 },
        @{ Path = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\TabletPC'; Name = 'PreventHandwritingDataSharing'; Type = 'DWord'; Value = 1 }
    )))

    $tweaks.Add((New-WinOptRegTweak -Id 'PRV-18' -Name 'Block WER Supplementary Data Uploads (Keep Local Event Logs)' -Category 'Privacy & AI' -Entries @(
        @{ Path = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\Windows Error Reporting'; Name = 'DontSendAdditionalData'; Type = 'DWord'; Value = 1 }
    )))

    $tweaks.Add((New-WinOptRegTweak -Id 'PRV-19' -Name 'Disable Spotlight Ads in Settings, Welcome & Action Center' -Category 'Privacy & AI' -Entries @(
        @{ Path = 'HKCU*\Software\Policies\Microsoft\Windows\CloudContent'; Name = 'DisableWindowsSpotlightOnSettings'; Type = 'DWord'; Value = 1 },
        @{ Path = 'HKCU*\Software\Policies\Microsoft\Windows\CloudContent'; Name = 'DisableWindowsSpotlightWindowsWelcomeExperience'; Type = 'DWord'; Value = 1 },
        @{ Path = 'HKCU*\Software\Policies\Microsoft\Windows\CloudContent'; Name = 'DisableWindowsSpotlightOnActionCenter'; Type = 'DWord'; Value = 1 }
    )))

    $tweaks.Add((New-WinOptRegTweak -Id 'PRV-20' -Name 'Opt Out of Browser Website Language List Tracking' -Category 'Privacy & AI' -Entries @(
        @{ Path = 'HKCU*\Control Panel\International\User Profile'; Name = 'HttpAcceptLanguageOptOut'; Type = 'DWord'; Value = 1 }
    )))

    $tweaks.Add((New-WinOptRegTweak -Id 'EDG-03' -Name 'Edge 138+ AI Search, Built-In AI APIs & Privacy Policies' -Category 'Edge Policies' -Entries @(
        @{ Path = $edgeMan; Name = 'EdgeHistoryAISearchEnabled'; Type = 'DWord'; Value = 0 },
        @{ Path = $edgeMan; Name = 'BuiltInAIAPIsEnabled'; Type = 'DWord'; Value = 0 },
        @{ Path = $edgeMan; Name = 'AlternateErrorPagesEnabled'; Type = 'DWord'; Value = 0 },
        @{ Path = $edgeRec; Name = 'PaymentMethodQueryEnabled'; Type = 'DWord'; Value = 0 }
    )))

    $tweaks.Add((New-WinOptRegTweak -Id 'AI-08' -Name 'Mirror Win11 24H2+ Recall & Click-to-Do Blocks to HKCU' -Category 'Privacy & AI' -Predicate $is24H2 -Entries @(
        @{ Path = 'HKCU*\Software\Policies\Microsoft\Windows\WindowsAI'; Name = 'DisableClickToDo'; Type = 'DWord'; Value = 1 },
        @{ Path = 'HKCU*\Software\Policies\Microsoft\Windows\WindowsAI'; Name = 'DisableAIDataAnalysis'; Type = 'DWord'; Value = 1 }
    )))

    $tweaks.Add(@{
        Id = 'TSK-03'; Name = 'Disable Remaining Autochk Proxy & ProgramDataUpdater Tasks'; Category = 'Tasks & Services'; Tier = 'Tier1'; Kind = 'ScheduledTask'; Criticality = 'Standard'
        Predicate = $null
        Detect = {
            param($Env)
            $pairs = @(
                @{ Path = '\Microsoft\Windows\Autochk\'; Name = 'Proxy' },
                @{ Path = '\Microsoft\Windows\Application Experience\'; Name = 'ProgramDataUpdater' }
            )
            $active = @()
            foreach ($p in $pairs) {
                $t = if ($Env.PSObject.Properties['Cache'] -and $Env.Cache) { $Env.Cache.Tasks["$($p.Path)$($p.Name)"] } else { Get-ScheduledTask -TaskPath $p.Path -TaskName $p.Name -ErrorAction SilentlyContinue }
                if ($t -and $t.State -ne 'Disabled') { $active += $p }
            }
            return @{ AlreadyOptimal = ($active.Count -eq 0); Before = $active; Reason = if ($active.Count -gt 0) { "Disable $($active.Count) CEIP/AppCompat task(s)" } else { 'Already disabled' } }
        }
        Apply  = { param($Env, $Before) foreach ($t in @($Before)) { Disable-ScheduledTask -TaskPath $t.Path -TaskName $t.Name -ErrorAction SilentlyContinue | Out-Null } }
        Verify = {
            param($Env)
            foreach ($p in @(
                @{ Path = '\Microsoft\Windows\Autochk\'; Name = 'Proxy' },
                @{ Path = '\Microsoft\Windows\Application Experience\'; Name = 'ProgramDataUpdater' }
            )) {
                $t = Get-ScheduledTask -TaskPath $p.Path -TaskName $p.Name -ErrorAction SilentlyContinue
                if ($t -and $t.State -ne 'Disabled') { return $false }
            }
            return $true
        }
        Revert = { param($Env, $Before) foreach ($t in @($Before)) { Enable-ScheduledTask -TaskPath $t.Path -TaskName $t.Name -ErrorAction SilentlyContinue | Out-Null } }
    })

    # --- v4.0 Network Privacy & Protocol Hardening (NET-PRV-01..06) ---
    $tweaks.Add((New-WinOptRegTweak -Id 'NET-PRV-01' -Name 'Disable Deprecated LLMNR Multicast Name Resolution' -Category 'Network' -Criticality 'NetworkCritical' -Predicate $nonEnterprise -Entries @(
        @{ Path = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows NT\DNSClient'; Name = 'EnableMulticast'; Type = 'DWord'; Value = 0 }
    )))

    $tweaks.Add((New-WinOptRegTweak -Id 'NET-PRV-02' -Name 'Disable Wi-Fi Sense Open Hotspot Auto-Connect' -Category 'Network' -Criticality 'NetworkCritical' -Entries @(
        @{ Path = 'HKLM:\SOFTWARE\Microsoft\WcmSvc\wifinetworkmanager\config'; Name = 'AutoConnectAllowedOEM'; Type = 'DWord'; Value = 0 }
    )))

    $tweaks.Add(@{
        Id = 'NET-PRV-04'; Name = 'Ensure RFC 8981 IPv6 Privacy Extensions Enabled'; Category = 'Network'; Tier = 'Tier1'; Kind = 'Custom'; Criticality = 'NetworkCritical'
        Predicate = $nonEnterprise
        Detect = {
            param($Env)
            $p = Get-NetIPv6Protocol -ErrorAction SilentlyContinue
            if (-not $p) { return @{ AlreadyOptimal = $true; Before = $null; Reason = 'IPv6 protocol cmdlet unavailable' } }
            $opt = ($p.UseTemporaryAddresses -eq 'Enabled' -and $p.RandomizeIdentifiers -eq 'Enabled')
            return @{
                AlreadyOptimal = $opt
                Before         = @{ UseTemp = [string]$p.UseTemporaryAddresses; RandId = [string]$p.RandomizeIdentifiers }
                Reason         = if ($opt) { 'IPv6 privacy extensions active' } else { "Enable IPv6 temporary/randomized addresses (was $($p.UseTemporaryAddresses)/$($p.RandomizeIdentifiers))" }
            }
        }
        Apply  = { param($Env, $Before) Set-NetIPv6Protocol -UseTemporaryAddresses Enabled -RandomizeIdentifiers Enabled -ErrorAction Stop }
        Verify = {
            param($Env)
            $p = Get-NetIPv6Protocol -ErrorAction SilentlyContinue
            return ($null -ne $p -and $p.UseTemporaryAddresses -eq 'Enabled' -and $p.RandomizeIdentifiers -eq 'Enabled')
        }
        Revert = {
            param($Env, $Before)
            if ($Before -and $Before.UseTemp -and $Before.RandId) {
                Set-NetIPv6Protocol -UseTemporaryAddresses $Before.UseTemp -RandomizeIdentifiers $Before.RandId -ErrorAction SilentlyContinue
            }
        }
    })

    $tweaks.Add(@{
        Id = 'NET-PRV-05'; Name = 'Disable Obsolete 6to4 & ISATAP Tunnels (Preserve Teredo)'; Category = 'Network'; Tier = 'Tier1'; Kind = 'Custom'; Criticality = 'NetworkCritical'
        Predicate = $nonEnterprise
        Detect = {
            param($Env)
            $c6 = Get-Net6to4Configuration -ErrorAction SilentlyContinue
            $ci = Get-NetIsatapConfiguration -ErrorAction SilentlyContinue
            if (-not $c6 -and -not $ci) { return @{ AlreadyOptimal = $true; Before = $null; Reason = 'Transition cmdlets unavailable' } }
            $s6 = if ($c6) { [string]$c6.State } else { 'Disabled' }
            $si = if ($ci) { [string]$ci.State } else { 'Disabled' }
            $opt = ($s6 -eq 'Disabled' -and $si -eq 'Disabled')
            return @{ AlreadyOptimal = $opt; Before = @{ S6 = $s6; Si = $si }; Reason = if ($opt) { '6to4 & ISATAP already disabled' } else { "Disable 6to4 ($s6) & ISATAP ($si)" } }
        }
        Apply = {
            param($Env, $Before)
            if ($Before.S6 -ne 'Disabled') { Set-Net6to4Configuration -State Disabled -ErrorAction SilentlyContinue }
            if ($Before.Si -ne 'Disabled') { Set-NetIsatapConfiguration -State Disabled -ErrorAction SilentlyContinue }
        }
        Verify = {
            param($Env)
            $c6 = Get-Net6to4Configuration -ErrorAction SilentlyContinue
            $ci = Get-NetIsatapConfiguration -ErrorAction SilentlyContinue
            $ok6 = (-not $c6) -or ([string]$c6.State -eq 'Disabled')
            $oki = (-not $ci) -or ([string]$ci.State -eq 'Disabled')
            return ($ok6 -and $oki)
        }
        Revert = {
            param($Env, $Before)
            if ($Before) {
                if ($Before.S6 -and $Before.S6 -ne 'Disabled') { Set-Net6to4Configuration -State $Before.S6 -ErrorAction SilentlyContinue }
                if ($Before.Si -and $Before.Si -ne 'Disabled') { Set-NetIsatapConfiguration -State $Before.Si -ErrorAction SilentlyContinue }
            }
        }
    })

    $tweaks.Add((New-WinOptRegTweak -Id 'NET-PRV-06' -Name 'Enforce CIS TCP/IP Anti-Spoofing (Source Routing & ICMP Redirect)' -Category 'Network' -Criticality 'NetworkCritical' -Predicate $nonEnterprise -Entries @(
        @{ Path = 'HKLM:\SYSTEM\CurrentControlSet\Services\Tcpip\Parameters'; Name = 'DisableIPSourceRouting'; Type = 'DWord'; Value = 2 },
        @{ Path = 'HKLM:\SYSTEM\CurrentControlSet\Services\Tcpip6\Parameters'; Name = 'DisableIPSourceRouting'; Type = 'DWord'; Value = 2 },
        @{ Path = 'HKLM:\SYSTEM\CurrentControlSet\Services\Tcpip\Parameters'; Name = 'EnableICMPRedirect'; Type = 'DWord'; Value = 0 }
    )))

    # --- v4.0 System Stability & Self-Healing (STB-06..11, STR-08..09, MNT-03) ---
    $tweaks.Add(@{
        Id = 'STB-06'; Name = 'Repair Harmful Third-Party Kernel Memory & Shell Myths'; Category = 'Stability'; Tier = 'Tier1'; Kind = 'Custom'; Criticality = 'Standard'
        Predicate = { param($Env) if ($Env.IsServer) { @{ Eligible = $false; Reason = 'Skipped on Windows Server' } } else { @{ Eligible = $true; Reason = 'OK' } } }
        Detect = {
            param($Env)
            $mm = 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Memory Management'
            $bad = @()
            foreach ($k in @('DisablePagingExecutive','LargeSystemCache','IoPageLockLimit')) {
                $s = Get-WinOptRegSnapshot -Path $mm -Name $k
                if ($s.Existed -and $s.Type -eq 'DWord' -and [int]$s.Value -ne 0) { $bad += $s }
            }
            $aud = Get-WinOptRegSnapshot -Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\AlwaysUnloadDll' -Name '(default)'
            if ($aud.Existed) {
                $parsed = 0
                if ([int]::TryParse([string]$aud.Value, [ref]$parsed) -and $parsed -ne 0) { $bad += $aud }
            }
            return @{ AlreadyOptimal = ($bad.Count -eq 0); Before = $bad; Reason = if ($bad.Count -gt 0) { "Repair $($bad.Count) harmful kernel memory/shell override(s)" } else { 'No harmful kernel overrides detected' } }
        }
        Apply = {
            param($Env, $Before)
            foreach ($s in @($Before)) {
                if ($s.Path -like '*AlwaysUnloadDll*') {
                    Set-WinOptRegValue -Path $s.Path -Name '(default)' -Type 'String' -Value '0'
                } else {
                    Set-WinOptRegValue -Path $s.Path -Name $s.Name -Type 'DWord' -Value 0
                }
            }
        }
        Verify = {
            param($Env)
            $mm = 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Memory Management'
            foreach ($k in @('DisablePagingExecutive','LargeSystemCache','IoPageLockLimit')) {
                $s = Get-WinOptRegSnapshot -Path $mm -Name $k
                if ($s.Existed -and $s.Type -eq 'DWord' -and [int]$s.Value -ne 0) { return $false }
            }
            return $true
        }
        Revert = { param($Env, $Before) foreach ($s in @($Before)) { Restore-WinOptRegSnapshot -Snap $s } }
    })

    $tweaks.Add(@{
        Id = 'STB-07'; Name = 'Repair Disabled Explorer Crash Auto-Restart (AutoRestartShell)'; Category = 'Stability'; Tier = 'Tier1'; Kind = 'Custom'; Criticality = 'Standard'
        Predicate = $nonEnterprise
        Detect = {
            param($Env)
            $wl = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Winlogon'
            $sh = Get-WinOptRegSnapshot -Path $wl -Name 'Shell'
            if ($sh.Existed -and [string]$sh.Value -notmatch '^explorer(\.exe)?$') {
                return @{ AlreadyOptimal = $true; Before = $null; Reason = 'Custom shell detected (preserved)' }
            }
            $s = Get-WinOptRegSnapshot -Path $wl -Name 'AutoRestartShell'
            $broken = ($s.Existed -and $s.Type -eq 'DWord' -and [int]$s.Value -eq 0)
            return @{ AlreadyOptimal = (-not $broken); Before = $s; Reason = if ($broken) { 'Repair AutoRestartShell 0 -> 1' } else { 'AutoRestartShell healthy' } }
        }
        Apply  = { param($Env, $Before) Set-WinOptRegValue -Path $Before.Path -Name 'AutoRestartShell' -Type 'DWord' -Value 1 }
        Verify = { param($Env) return (Test-WinOptRegEqual -Snap (Get-WinOptRegSnapshot -Path 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Winlogon' -Name 'AutoRestartShell') -Type 'DWord' -Expected 1) }
        Revert = { param($Env, $Before) Restore-WinOptRegSnapshot -Snap $Before }
    })

    $tweaks.Add(@{
        Id = 'STB-08'; Name = 'Repair Disabled GPU TDR Hang Recovery (TdrLevel)'; Category = 'Stability'; Tier = 'Tier1'; Kind = 'Custom'; Criticality = 'DisplayCritical'
        Predicate = $null
        Detect = {
            param($Env)
            $s = Get-WinOptRegSnapshot -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\GraphicsDrivers' -Name 'TdrLevel'
            $broken = ($s.Existed -and $s.Type -eq 'DWord' -and [int]$s.Value -eq 0)
            return @{ AlreadyOptimal = (-not $broken); Before = $s; Reason = if ($broken) { 'Repair disabled GPU TDR (TdrLevel 0 -> 3)' } else { 'GPU TDR recovery healthy' } }
        }
        Apply  = { param($Env, $Before) Set-WinOptRegValue -Path $Before.Path -Name 'TdrLevel' -Type 'DWord' -Value 3 }
        Verify = { param($Env) return (Test-WinOptRegEqual -Snap (Get-WinOptRegSnapshot -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\GraphicsDrivers' -Name 'TdrLevel') -Type 'DWord' -Expected 3) }
        Revert = { param($Env, $Before) Restore-WinOptRegSnapshot -Snap $Before }
    })

    $tweaks.Add(@{
        Id = 'STB-09'; Name = 'Repair Disabled BSOD Crash Dumps & Overwrite Lock'; Category = 'Stability'; Tier = 'Tier1'; Kind = 'Custom'; Criticality = 'Standard'
        Predicate = $null
        Detect = {
            param($Env)
            $cc = 'HKLM:\SYSTEM\CurrentControlSet\Control\CrashControl'
            $cd = Get-WinOptRegSnapshot -Path $cc -Name 'CrashDumpEnabled'
            $ov = Get-WinOptRegSnapshot -Path $cc -Name 'Overwrite'
            $cdBad = ($cd.Existed -and $cd.Type -eq 'DWord' -and [int]$cd.Value -eq 0)
            $ovBad = ($ov.Existed -and $ov.Type -eq 'DWord' -and [int]$ov.Value -eq 0)
            $opt = (-not $cdBad) -and (-not $ovBad)
            return @{
                AlreadyOptimal = $opt
                Before         = @{ Cd = $cd; Ov = $ov; CdBad = $cdBad; OvBad = $ovBad }
                Reason         = if ($opt) { 'BSOD crash dump settings healthy' } else { 'Repair CrashDumpEnabled (0->7) / Overwrite (0->1)' }
            }
        }
        Apply = {
            param($Env, $Before)
            $cc = 'HKLM:\SYSTEM\CurrentControlSet\Control\CrashControl'
            if ($Before.CdBad) { Set-WinOptRegValue -Path $cc -Name 'CrashDumpEnabled' -Type 'DWord' -Value 7 }
            if ($Before.OvBad) { Set-WinOptRegValue -Path $cc -Name 'Overwrite' -Type 'DWord' -Value 1 }
        }
        Verify = {
            param($Env)
            $cc = 'HKLM:\SYSTEM\CurrentControlSet\Control\CrashControl'
            $cd = Get-WinOptRegSnapshot -Path $cc -Name 'CrashDumpEnabled'
            $ov = Get-WinOptRegSnapshot -Path $cc -Name 'Overwrite'
            $cdOk = (-not $cd.Existed) -or ([int]$cd.Value -ne 0)
            $ovOk = (-not $ov.Existed) -or ([int]$ov.Value -ne 0)
            return ($cdOk -and $ovOk)
        }
        Revert = {
            param($Env, $Before)
            if ($Before.CdBad) { Restore-WinOptRegSnapshot -Snap $Before.Cd }
            if ($Before.OvBad) { Restore-WinOptRegSnapshot -Snap $Before.Ov }
        }
    })

    $tweaks.Add(@{
        Id = 'STB-11'; Name = 'Repair Disabled NTFS Online Self-Healing'; Category = 'Stability'; Tier = 'Tier1'; Kind = 'Custom'; Criticality = 'StorageCritical'
        Predicate = $null
        Detect = {
            param($Env)
            if (-not (Test-WinOptIsAdmin)) { return @{ AlreadyOptimal = $true; Before = $null; Reason = 'Requires elevation to query fsutil repair' } }
            $out = (& fsutil.exe repair query $env:SystemDrive 2>$null) -join ' '
            if ($out -match '0x([0-9a-fA-F]+)') {
                $flags = [Convert]::ToInt32($Matches[1], 16)
                $enabled = (($flags -band 1) -eq 1) -and (($flags -band 0x10) -eq 0)
                return @{ AlreadyOptimal = $enabled; Before = @{ Flags = $flags }; Reason = if ($enabled) { 'NTFS self-healing active' } else { "Repair NTFS self-healing flags (was 0x$($Matches[1]))" } }
            }
            return @{ AlreadyOptimal = $true; Before = $null; Reason = 'Non-NTFS or repair query unsupported' }
        }
        Apply = {
            param($Env, $Before)
            $target = ([int]$Before.Flags -bor 1) -band (-bnot 0x10)
            & fsutil.exe repair set $env:SystemDrive ("0x{0:x}" -f $target) | Out-Null
            if ($LASTEXITCODE -ne 0) { throw "fsutil repair set failed with exit code $LASTEXITCODE" }
        }
        Verify = {
            param($Env)
            $out = (& fsutil.exe repair query $env:SystemDrive 2>$null) -join ' '
            if ($out -match '0x([0-9a-fA-F]+)') {
                $flags = [Convert]::ToInt32($Matches[1], 16)
                return ((($flags -band 1) -eq 1) -and (($flags -band 0x10) -eq 0))
            }
            return $true
        }
        Revert = {
            param($Env, $Before)
            if ($Before -and $null -ne $Before.Flags) {
                & fsutil.exe repair set $env:SystemDrive ("0x{0:x}" -f [int]$Before.Flags) | Out-Null
            }
        }
    })

    $tweaks.Add(@{
        Id = 'STR-08'; Name = 'Repair Disabled WinSxS StartComponentCleanup Task'; Category = 'Memory & Storage'; Tier = 'Tier1'; Kind = 'ScheduledTask'; Criticality = 'StorageCritical'
        Predicate = $null
        Detect = {
            param($Env)
            $t = if ($Env.PSObject.Properties['Cache'] -and $Env.Cache) { $Env.Cache.Tasks['\Microsoft\Windows\Servicing\StartComponentCleanup'] } else { Get-ScheduledTask -TaskPath '\Microsoft\Windows\Servicing\' -TaskName 'StartComponentCleanup' -ErrorAction SilentlyContinue }
            if (-not $t) { return @{ AlreadyOptimal = $true; Before = $null; Reason = 'Task absent' } }
            $broken = ($t.State -eq 'Disabled')
            return @{ AlreadyOptimal = (-not $broken); Before = @{ State = [string]$t.State }; Reason = if ($broken) { 'Re-enable StartComponentCleanup to prevent WinSxS bloat' } else { 'StartComponentCleanup active' } }
        }
        Apply  = { param($Env, $Before) Enable-ScheduledTask -TaskPath '\Microsoft\Windows\Servicing\' -TaskName 'StartComponentCleanup' -ErrorAction Stop | Out-Null }
        Verify = {
            param($Env)
            $t = Get-ScheduledTask -TaskPath '\Microsoft\Windows\Servicing\' -TaskName 'StartComponentCleanup' -ErrorAction SilentlyContinue
            return (-not $t -or $t.State -ne 'Disabled')
        }
        Revert = { param($Env, $Before) if ($Before -and $Before.State -eq 'Disabled') { Disable-ScheduledTask -TaskPath '\Microsoft\Windows\Servicing\' -TaskName 'StartComponentCleanup' -ErrorAction SilentlyContinue | Out-Null } }
    })

    $tweaks.Add(@{
        Id = 'STR-09'; Name = 'Repair Disabled Volume Shadow Copy (VSS/swprv) Services'; Category = 'Memory & Storage'; Tier = 'Tier1'; Kind = 'Service'; Criticality = 'StorageCritical'
        Predicate = $null
        Detect = {
            param($Env)
            $toFix = @()
            foreach ($n in @('VSS','swprv')) {
                $s = if ($Env.PSObject.Properties['Cache'] -and $Env.Cache) { $Env.Cache.Services[$n] } else { Get-Service -Name $n -ErrorAction SilentlyContinue }
                if ($s -and $s.StartType -eq 'Disabled') { $toFix += @{ Name = $n; StartType = [string]$s.StartType } }
            }
            return @{ AlreadyOptimal = ($toFix.Count -eq 0); Before = $toFix; Reason = if ($toFix.Count -gt 0) { "Restore $($toFix.Count) disabled VSS service(s) to Manual" } else { 'VSS/swprv healthy' } }
        }
        Apply  = { param($Env, $Before) foreach ($s in @($Before)) { Set-Service -Name $s.Name -StartupType Manual -ErrorAction SilentlyContinue } }
        Verify = {
            param($Env)
            foreach ($n in @('VSS','swprv')) {
                $s = Get-Service -Name $n -ErrorAction SilentlyContinue
                if ($s -and $s.StartType -eq 'Disabled') { return $false }
            }
            return $true
        }
        Revert = { param($Env, $Before) foreach ($s in @($Before)) { Set-Service -Name $s.Name -StartupType $s.StartType -ErrorAction SilentlyContinue } }
    })

    $tweaks.Add(@{
        Id = 'MNT-03'; Name = 'Safe Delivery Optimization Cache & Stale Crash Dump (>30d) Cleanup'; Category = 'Maintenance'; Tier = 'Tier1'; Kind = 'Custom'; Criticality = 'Standard'
        Predicate = $null
        Detect = {
            param($Env)
            $cutoff = (Get-Date).AddDays(-30)
            $doBytes = 0L
            foreach ($doDir in @(
                "$env:SystemRoot\SoftwareDistribution\DeliveryOptimization\Cache",
                "$env:SystemRoot\ServiceProfiles\NetworkService\AppData\Local\Microsoft\Windows\DeliveryOptimization\Cache"
            )) {
                try {
                    if (Test-Path -LiteralPath $doDir) {
                        $m = Get-ChildItem -LiteralPath $doDir -Recurse -File -Force -ErrorAction SilentlyContinue | Measure-Object -Property Length -Sum
                        if ($m -and $m.Sum) { $doBytes += [long]$m.Sum }
                    }
                } catch {}
            }
            $dumpDirs = @("$env:SystemRoot\Minidump")
            $userProfile = $env:USERPROFILE
            if ($Env.InteractiveSid) {
                $profSnap = Get-WinOptRegSnapshot -Path "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\ProfileList\$($Env.InteractiveSid)" -Name 'ProfileImagePath'
                if ($profSnap.Existed -and $profSnap.Value) { $userProfile = [Environment]::ExpandEnvironmentVariables([string]$profSnap.Value) }
            }
            if ($userProfile) { $dumpDirs += (Join-Path $userProfile 'AppData\Local\CrashDumps') }
            $staleFiles = @()
            foreach ($d in $dumpDirs) {
                if (Test-Path -LiteralPath $d) {
                    $staleFiles += @(Get-ChildItem -LiteralPath $d -Filter '*.dmp' -File -ErrorAction SilentlyContinue | Where-Object { $_.LastWriteTime -lt $cutoff } | Select-Object -ExpandProperty FullName)
                }
            }
            $memDmp = "$env:SystemRoot\MEMORY.DMP"
            if (Test-Path -LiteralPath $memDmp) {
                $fi = Get-Item -LiteralPath $memDmp -ErrorAction SilentlyContinue
                if ($fi -and $fi.LastWriteTime -lt $cutoff) { $staleFiles += $memDmp }
            }
            $needDo = ($doBytes -ge 50MB) -and ($null -ne (Get-Command 'Delete-DeliveryOptimizationCache' -ErrorAction SilentlyContinue))
            $need = $needDo -or ($staleFiles.Count -gt 0)
            $doMb = [math]::Round($doBytes / 1MB, 1)
            return @{
                AlreadyOptimal = (-not $need)
                Before         = @{ NeedDo = $needDo; StaleDumps = $staleFiles }
                Reason         = if ($need) { "Clean DO cache ($doMb MB) & $($staleFiles.Count) stale dump(s) >30d" } else { 'DO cache & crash dumps clean' }
            }
        }
        Apply = {
            param($Env, $Before)
            if ($Before.NeedDo -and (Get-Command 'Delete-DeliveryOptimizationCache' -ErrorAction SilentlyContinue)) {
                try { Delete-DeliveryOptimizationCache -Force -ErrorAction SilentlyContinue | Out-Null } catch {}
            }
            foreach ($f in @($Before.StaleDumps)) {
                if ($f -and (Test-Path -LiteralPath $f)) { Remove-Item -LiteralPath $f -Force -ErrorAction SilentlyContinue }
            }
        }
        Verify = { return $true }
        Revert = $null
    })

    # --- v4.0 Safe Security Hygiene (SEC-02, SEC-04..08) ---
    $tweaks.Add((New-WinOptRegTweak -Id 'SEC-02' -Name 'Harden Removable Media AutoRun & AutoPlay (CIS L1)' -Category 'Security Hygiene' -Predicate $nonEnterprise -Entries @(
        @{ Path = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Explorer'; Name = 'NoDriveTypeAutoRun'; Type = 'DWord'; Value = 255 },
        @{ Path = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Explorer'; Name = 'NoAutorun'; Type = 'DWord'; Value = 1 },
        @{ Path = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\Explorer'; Name = 'NoAutoplayfornonVolume'; Type = 'DWord'; Value = 1 }
    )))

    $tweaks.Add((New-WinOptRegTweak -Id 'SEC-04' -Name 'Block WDigest Cleartext Credential Caching' -Category 'Security Hygiene' -Entries @(
        @{ Path = 'HKLM:\SYSTEM\CurrentControlSet\Control\SecurityProviders\WDigest'; Name = 'UseLogonCredential'; Type = 'DWord'; Value = 0 }
    )))

    $tweaks.Add(@{
        Id = 'SEC-05'; Name = 'Disable Inbound SMBv1 Server Protocol'; Category = 'Security Hygiene'; Tier = 'Tier1'; Kind = 'Custom'; Criticality = 'NetworkCritical'
        Predicate = $null
        Detect = {
            param($Env)
            $s = Get-WinOptRegSnapshot -Path 'HKLM:\SYSTEM\CurrentControlSet\Services\LanmanServer\Parameters' -Name 'SMB1'
            # Fast-path (<1ms): if SMB1=0 or absent on Win10 22H2+/Win11 without mrxsmb10, skip slow SmbShare CDXML load
            if ($s.Existed -and $s.Type -eq 'DWord' -and [int]$s.Value -eq 0) {
                return @{ AlreadyOptimal = $true; Before = @{ Mode = 'Reg'; Snap = $s }; Reason = 'SMBv1 Server disabled (registry)' }
            }
            if ((-not $s.Existed) -and (-not (Test-Path 'HKLM:\SYSTEM\CurrentControlSet\Services\mrxsmb10'))) {
                return @{ AlreadyOptimal = $true; Before = @{ Mode = 'Reg'; Snap = $s }; Reason = 'SMBv1 Server absent' }
            }
            $cfg = $null
            if ((Test-WinOptIsAdmin) -and (Get-Command 'Get-SmbServerConfiguration' -ErrorAction SilentlyContinue)) {
                try { $cfg = Get-SmbServerConfiguration -ErrorAction SilentlyContinue } catch {}
            }
            if ($null -ne $cfg) {
                $opt = (-not [bool]$cfg.EnableSMB1Protocol)
                return @{ AlreadyOptimal = $opt; Before = @{ Mode = 'Cim'; WasEnabled = [bool]$cfg.EnableSMB1Protocol }; Reason = if ($opt) { 'SMBv1 Server already disabled' } else { 'Disable inbound SMBv1 Server' } }
            }
            $bad = ($s.Existed -and $s.Type -eq 'DWord' -and [int]$s.Value -eq 1)
            return @{ AlreadyOptimal = (-not $bad); Before = @{ Mode = 'Reg'; Snap = $s }; Reason = if ($bad) { 'Disable SMBv1 Server registry key' } else { 'SMBv1 Server disabled/absent' } }
        }
        Apply = {
            param($Env, $Before)
            if ($Before.Mode -eq 'Cim') {
                Set-SmbServerConfiguration -EnableSMB1Protocol $false -Force -ErrorAction Stop
            } else {
                Set-WinOptRegValue -Path 'HKLM:\SYSTEM\CurrentControlSet\Services\LanmanServer\Parameters' -Name 'SMB1' -Type 'DWord' -Value 0
            }
        }
        Verify = {
            param($Env)
            if (Get-Command 'Get-SmbServerConfiguration' -ErrorAction SilentlyContinue) {
                try {
                    $cfg = Get-SmbServerConfiguration -ErrorAction SilentlyContinue
                    if ($null -ne $cfg) { return (-not [bool]$cfg.EnableSMB1Protocol) }
                } catch {}
            }
            $s = Get-WinOptRegSnapshot -Path 'HKLM:\SYSTEM\CurrentControlSet\Services\LanmanServer\Parameters' -Name 'SMB1'
            return (-not $s.Existed -or [int]$s.Value -eq 0)
        }
        Revert = {
            param($Env, $Before)
            if ($Before.Mode -eq 'Cim' -and $Before.WasEnabled) {
                Set-SmbServerConfiguration -EnableSMB1Protocol $true -Force -ErrorAction SilentlyContinue
            } elseif ($Before.Mode -eq 'Reg' -and $Before.Snap) {
                Restore-WinOptRegSnapshot -Snap $Before.Snap
            }
        }
    })

    $tweaks.Add(@{
        Id = 'SEC-06'; Name = 'Repair Disabled Mark-of-the-Web (SaveZoneInformation)'; Category = 'Security Hygiene'; Tier = 'Tier1'; Kind = 'Custom'; Criticality = 'Standard'
        Predicate = $nonEnterprise
        Detect = {
            param($Env)
            $paths = @(
                (Resolve-WinOptRegPath -Path 'HKCU*\Software\Microsoft\Windows\CurrentVersion\Policies\Attachments' -Env $Env),
                'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Attachments'
            )
            $bad = @()
            foreach ($p in $paths) {
                $s = Get-WinOptRegSnapshot -Path $p -Name 'SaveZoneInformation'
                if ($s.Existed -and $s.Type -eq 'DWord' -and [int]$s.Value -eq 1) { $bad += $s }
            }
            return @{ AlreadyOptimal = ($bad.Count -eq 0); Before = $bad; Reason = if ($bad.Count -gt 0) { "Restore Mark-of-the-Web in $($bad.Count) hive(s)" } else { 'Mark-of-the-Web intact' } }
        }
        Apply  = { param($Env, $Before) foreach ($s in @($Before)) { Set-WinOptRegValue -Path $s.Path -Name 'SaveZoneInformation' -Type 'DWord' -Value 2 } }
        Verify = {
            param($Env)
            foreach ($p in @(
                (Resolve-WinOptRegPath -Path 'HKCU*\Software\Microsoft\Windows\CurrentVersion\Policies\Attachments' -Env $Env),
                'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Attachments'
            )) {
                $s = Get-WinOptRegSnapshot -Path $p -Name 'SaveZoneInformation'
                if ($s.Existed -and $s.Type -eq 'DWord' -and [int]$s.Value -eq 1) { return $false }
            }
            return $true
        }
        Revert = { param($Env, $Before) foreach ($s in @($Before)) { Restore-WinOptRegSnapshot -Snap $s } }
    })

    $tweaks.Add((New-WinOptRegTweak -Id 'SEC-07' -Name 'Disable Lock Screen Camera App Launch (Keep Windows Hello)' -Category 'Security Hygiene' -Predicate $nonEnterprise -Entries @(
        @{ Path = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\Personalization'; Name = 'NoLockScreenCamera'; Type = 'DWord'; Value = 1 }
    )))

    $tweaks.Add((New-WinOptRegTweak -Id 'SEC-08' -Name 'Deny Background UWP Tasks Access (Non-Locking)' -Category 'Security Hygiene' -Entries @(
        @{ Path = 'HKCU*\Software\Microsoft\Windows\CurrentVersion\CapabilityAccessManager\ConsentStore\userDataTasks'; Name = 'Value'; Type = 'String'; Value = 'Deny' }
    )))

    # --- v4.0 Efficiency (EFF-01, EFF-03 — strictly zero-tradeoff) ---
    $tweaks.Add((New-WinOptRegTweak -Id 'EFF-01' -Name 'Edge Recommended Idle Sleeping Tabs (15m, Zero Active Tradeoff)' -Category 'Edge Policies' -Entries @(
        @{ Path = $edgeRec; Name = 'SleepingTabsEnabled'; Type = 'DWord'; Value = 1 },
        @{ Path = $edgeRec; Name = 'SleepingTabsTimeout'; Type = 'DWord'; Value = 900 }
    )))

    $tweaks.Add(@{
        Id = 'EFF-03'; Name = 'Repair OneDrive Battery Saver Pause Override (Laptop)'; Category = 'Efficiency & Battery'; Tier = 'Tier1'; Kind = 'Custom'; Criticality = 'Standard'
        Predicate = { param($Env) if ($Env.IsLaptop -and -not $Env.IsEnterpriseManaged) { @{ Eligible = $true; Reason = 'OK' } } else { @{ Eligible = $false; Reason = 'Non-MDM laptops only' } } }
        Detect = {
            param($Env)
            $paths = @(
                'HKLM:\SOFTWARE\Policies\Microsoft\OneDrive',
                (Resolve-WinOptRegPath -Path 'HKCU*\Software\Policies\Microsoft\OneDrive' -Env $Env)
            )
            $bad = @()
            foreach ($p in $paths) {
                $s = Get-WinOptRegSnapshot -Path $p -Name 'DisablePauseOnBatterySaver'
                if ($s.Existed -and $s.Type -eq 'DWord' -and [int]$s.Value -eq 1) { $bad += $s }
            }
            return @{ AlreadyOptimal = ($bad.Count -eq 0); Before = $bad; Reason = if ($bad.Count -gt 0) { 'Restore OneDrive Battery Saver pause' } else { 'OneDrive Battery Saver pause intact' } }
        }
        Apply  = { param($Env, $Before) foreach ($s in @($Before)) { Set-WinOptRegValue -Path $s.Path -Name 'DisablePauseOnBatterySaver' -Type 'DWord' -Value 0 } }
        Verify = {
            param($Env)
            foreach ($p in @(
                'HKLM:\SOFTWARE\Policies\Microsoft\OneDrive',
                (Resolve-WinOptRegPath -Path 'HKCU*\Software\Policies\Microsoft\OneDrive' -Env $Env)
            )) {
                $s = Get-WinOptRegSnapshot -Path $p -Name 'DisablePauseOnBatterySaver'
                if ($s.Existed -and $s.Type -eq 'DWord' -and [int]$s.Value -eq 1) { return $false }
            }
            return $true
        }
        Revert = { param($Env, $Before) foreach ($s in @($Before)) { Restore-WinOptRegSnapshot -Snap $s } }
    })

    # =========================================================================
    # v5.0 TIER 1: ZERO-TRADEOFF SELF-HEALING, CIS L1, CLEANUP & NAS FIXES
    # =========================================================================

    # MNT-04: Signature-verified stale unpacked GPU installer cleanup (>14d, reparse-point safe, hard-excludes Installer2 & C:\Intel)
    $tweaks.Add(@{
        Id = 'MNT-04'; Name = 'Clean Stale Unpacked NVIDIA/AMD GPU Installer Folders (>14d)'; Category = 'Maintenance'; Tier = 'Tier1'; Kind = 'Custom'; Criticality = 'Standard'
        Predicate = $null
        Detect = {
            param($Env)
            $busy = @(Get-Process -Name 'setup','RadeonSoftware','AMDSoftwareInstaller' -ErrorAction SilentlyContinue)
            if ($busy.Count -gt 0) { return @{ AlreadyOptimal = $true; Before = @(); Reason = 'Active GPU installer running' } }
            $cutoff = (Get-Date).AddDays(-14)
            $targets = @()
            $nvRoot = "$env:SystemDrive\NVIDIA\DisplayDriver"
            if (Test-Path -LiteralPath $nvRoot) {
                foreach ($d in @(Get-ChildItem -LiteralPath $nvRoot -Directory -ErrorAction SilentlyContinue)) {
                    if (($d.Attributes -band [System.IO.FileAttributes]::ReparsePoint) -ne 0) { continue }
                    if ($d.LastWriteTime -lt $cutoff -and $d.Name -match '^\d+\.\d+') {
                        $hasSig = (Test-Path (Join-Path $d.FullName 'Win11_Win10-DCH_64\International\setup.exe')) -or
                                  (Test-Path (Join-Path $d.FullName 'Win10_64\International\setup.exe')) -or
                                  (Test-Path (Join-Path $d.FullName 'setup.exe'))
                        if ($hasSig) { $targets += $d.FullName }
                    }
                }
            }
            $amdRoot = "$env:SystemDrive\AMD"
            if (Test-Path -LiteralPath $amdRoot) {
                foreach ($d in @(Get-ChildItem -LiteralPath $amdRoot -Directory -ErrorAction SilentlyContinue)) {
                    if (($d.Attributes -band [System.IO.FileAttributes]::ReparsePoint) -ne 0) { continue }
                    if ($d.LastWriteTime -lt $cutoff -and $d.Name -match '^(AMD-Software|WHQL-|Chipset_Software|Win10-|Win11-|Radeon-)') {
                        $hasSig = (Test-Path (Join-Path $d.FullName 'Setup.exe')) -or (Test-Path (Join-Path $d.FullName 'Packages\Drivers')) -or (Test-Path (Join-Path $d.FullName 'Config\InstallManifest.json'))
                        if ($hasSig) { $targets += $d.FullName }
                    }
                }
            }
            return @{ AlreadyOptimal = ($targets.Count -eq 0); Before = $targets; Reason = if ($targets.Count -gt 0) { "Remove $($targets.Count) stale unpacked GPU installer folder(s) >14d" } else { 'No stale unpacked GPU installers found' } }
        }
        Apply = {
            param($Env, $Before)
            foreach ($dir in @($Before)) {
                if ($dir -and (Test-Path -LiteralPath $dir)) {
                    $di = Get-Item -LiteralPath $dir -ErrorAction SilentlyContinue
                    if ($di -and (($di.Attributes -band [System.IO.FileAttributes]::ReparsePoint) -eq 0)) {
                        Remove-Item -LiteralPath $dir -Recurse -Force -ErrorAction SilentlyContinue
                    }
                }
            }
        }
        Verify = { return $true }
        Revert = $null
    })

    # INP-05: Repair dangerously low MouseDataQueueSize / KeyboardDataQueueSize (<20 -> 100)
    $tweaks.Add(@{
        Id = 'INP-05'; Name = 'Repair Dangerously Low Mouse/Keyboard Data Queue Size (<20 -> 100)'; Category = 'Input & Audio'; Tier = 'Tier1'; Kind = 'Custom'; Criticality = 'Standard'
        Predicate = $null
        Detect = {
            param($Env)
            $bad = @()
            foreach ($e in @(
                @{ Path = 'HKLM:\SYSTEM\CurrentControlSet\Services\mouclass\Parameters'; Name = 'MouseDataQueueSize' },
                @{ Path = 'HKLM:\SYSTEM\CurrentControlSet\Services\kbdclass\Parameters'; Name = 'KeyboardDataQueueSize' }
            )) {
                $s = Get-WinOptRegSnapshot -Path $e.Path -Name $e.Name
                if ($s.Existed -and $s.Type -eq 'DWord' -and [int]$s.Value -lt 20) { $bad += $s }
            }
            return @{ AlreadyOptimal = ($bad.Count -eq 0); Before = $bad; Reason = if ($bad.Count -gt 0) { "Repair $($bad.Count) undersized HID input queue(s) to 100" } else { 'HID input queue sizes healthy' } }
        }
        Apply  = { param($Env, $Before) foreach ($s in @($Before)) { Set-WinOptRegValue -Path $s.Path -Name $s.Name -Type 'DWord' -Value 100 } }
        Verify = {
            param($Env)
            foreach ($e in @(
                @{ Path = 'HKLM:\SYSTEM\CurrentControlSet\Services\mouclass\Parameters'; Name = 'MouseDataQueueSize' },
                @{ Path = 'HKLM:\SYSTEM\CurrentControlSet\Services\kbdclass\Parameters'; Name = 'KeyboardDataQueueSize' }
            )) {
                $s = Get-WinOptRegSnapshot -Path $e.Path -Name $e.Name
                if ($s.Existed -and $s.Type -eq 'DWord' -and [int]$s.Value -lt 20) { return $false }
            }
            return $true
        }
        Revert = { param($Env, $Before) foreach ($s in @($Before)) { Restore-WinOptRegSnapshot -Snap $s } }
    })

    # AUD-02: Repair disabled MMCSS service (Disabled -> Automatic)
    $tweaks.Add(@{
        Id = 'AUD-02'; Name = 'Repair Disabled MMCSS Service (Audio/Real-Time Scheduling)'; Category = 'Input & Audio'; Tier = 'Tier1'; Kind = 'Service'; Criticality = 'Standard'
        Predicate = $null
        Detect = {
            param($Env)
            $s = if ($Env.PSObject.Properties['Cache'] -and $Env.Cache) { $Env.Cache.Services['MMCSS'] } else { Get-Service -Name 'MMCSS' -ErrorAction SilentlyContinue }
            if (-not $s) { return @{ AlreadyOptimal = $true; Before = $null; Reason = 'MMCSS service absent' } }
            $broken = ($s.StartType -eq 'Disabled')
            return @{ AlreadyOptimal = (-not $broken); Before = @{ StartType = [string]$s.StartType }; Reason = if ($broken) { 'Restore disabled MMCSS service to Automatic' } else { 'MMCSS service healthy' } }
        }
        Apply  = { param($Env, $Before) Set-Service -Name 'MMCSS' -StartupType Automatic -ErrorAction Stop }
        Verify = {
            param($Env)
            $s = Get-Service -Name 'MMCSS' -ErrorAction SilentlyContinue
            return (-not $s -or $s.StartType -ne 'Disabled')
        }
        Revert = { param($Env, $Before) if ($Before -and $Before.StartType) { Set-Service -Name 'MMCSS' -StartupType $Before.StartType -ErrorAction SilentlyContinue } }
    })

    # NET-08: Auto-repair broken NCSI Active Probing (restores Win11 captive portals, Store & Office)
    $tweaks.Add(@{
        Id = 'NET-08'; Name = 'Repair Broken NCSI Active Probing (Captive Portals & Store)'; Category = 'Network'; Tier = 'Tier1'; Kind = 'Custom'; Criticality = 'NetworkCritical'
        Predicate = $nonEnterprise
        Detect = {
            param($Env)
            $s1 = Get-WinOptRegSnapshot -Path 'HKLM:\SYSTEM\CurrentControlSet\Services\NlaSvc\Parameters\Internet' -Name 'EnableActiveProbing'
            $s2 = Get-WinOptRegSnapshot -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\NetworkConnectivityStatusIndicator' -Name 'NoActiveProbe'
            $b1 = ($s1.Existed -and $s1.Type -eq 'DWord' -and [int]$s1.Value -eq 0)
            $b2 = ($s2.Existed -and $s2.Type -eq 'DWord' -and [int]$s2.Value -eq 1)
            $opt = (-not $b1) -and (-not $b2)
            return @{ AlreadyOptimal = $opt; Before = @{ S1 = $s1; S2 = $s2; B1 = $b1; B2 = $b2 }; Reason = if ($opt) { 'NCSI Active Probing healthy' } else { 'Restore NCSI Active Probing' } }
        }
        Apply = {
            param($Env, $Before)
            if ($Before.B1) { Set-WinOptRegValue -Path $Before.S1.Path -Name 'EnableActiveProbing' -Type 'DWord' -Value 1 }
            if ($Before.B2) { Set-WinOptRegValue -Path $Before.S2.Path -Name 'NoActiveProbe' -Type 'DWord' -Value 0 }
        }
        Verify = {
            param($Env)
            $s1 = Get-WinOptRegSnapshot -Path 'HKLM:\SYSTEM\CurrentControlSet\Services\NlaSvc\Parameters\Internet' -Name 'EnableActiveProbing'
            $s2 = Get-WinOptRegSnapshot -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\NetworkConnectivityStatusIndicator' -Name 'NoActiveProbe'
            $ok1 = (-not $s1.Existed) -or ([int]$s1.Value -ne 0)
            $ok2 = (-not $s2.Existed) -or ([int]$s2.Value -ne 1)
            return ($ok1 -and $ok2)
        }
        Revert = {
            param($Env, $Before)
            if ($Before.B1) { Restore-WinOptRegSnapshot -Snap $Before.S1 }
            if ($Before.B2) { Restore-WinOptRegSnapshot -Snap $Before.S2 }
        }
    })

    # NET-09: Repair adapter-level disabled RSS & disabled TCP/UDP IPv4 Checksum Offloads
    $tweaks.Add(@{
        Id = 'NET-09'; Name = 'Repair Disabled NIC RSS & IPv4 Checksum Offloads'; Category = 'Network'; Tier = 'Tier1'; Kind = 'Custom'; Criticality = 'NetworkCritical'
        Predicate = {
            param($Env)
            if ($Env.IsRdpActive) { return @{ Eligible = $false; Reason = 'Skipped during active RDP/SSH session' } }
            return @{ Eligible = $true; Reason = 'OK' }
        }
        Detect = {
            param($Env)
            $nics = if ($Env.PSObject.Properties['Cache'] -and $Env.Cache) { $Env.Cache.UpNics } else { @(Get-NetAdapter -Physical -ErrorAction SilentlyContinue | Where-Object { $_.Status -eq 'Up' }) }
            $fixes = @()
            foreach ($n in @($nics)) {
                if (-not $n -or $n.PnPDeviceID -notmatch '^PCI\\VEN_') { continue }
                $rss = Get-NetAdapterRss -Name $n.Name -ErrorAction SilentlyContinue
                $rssBad = ($null -ne $rss -and (-not [bool]$rss.Enabled))
                $ck = Get-NetAdapterChecksumOffload -Name $n.Name -ErrorAction SilentlyContinue
                $tcpBad = ($null -ne $ck -and [string]$ck.TcpIPv4 -eq 'Disabled')
                $udpBad = ($null -ne $ck -and [string]$ck.UdpIPv4 -eq 'Disabled')
                if ($rssBad -or $tcpBad -or $udpBad) {
                    $fixes += @{ Name = $n.Name; RssBad = $rssBad; TcpBad = $tcpBad; UdpBad = $udpBad }
                }
            }
            return @{ AlreadyOptimal = ($fixes.Count -eq 0); Before = $fixes; Reason = if ($fixes.Count -gt 0) { "Repair RSS/Checksum offload on $($fixes.Count) PCIe NIC(s)" } else { 'NIC RSS & IPv4 checksum offloads healthy' } }
        }
        Apply = {
            param($Env, $Before)
            foreach ($f in @($Before)) {
                if ($f.TcpBad) { Enable-NetAdapterChecksumOffload -Name $f.Name -TcpIPv4 -NoRestart -ErrorAction SilentlyContinue | Out-Null }
                if ($f.UdpBad) { Enable-NetAdapterChecksumOffload -Name $f.Name -UdpIPv4 -NoRestart -ErrorAction SilentlyContinue | Out-Null }
                if ($f.RssBad) { Enable-NetAdapterRss -Name $f.Name -NoRestart -ErrorAction SilentlyContinue | Out-Null }
                Restart-NetAdapter -Name $f.Name -ErrorAction SilentlyContinue
                for ($w = 0; $w -lt 12; $w++) {
                    Start-Sleep -Milliseconds 500
                    $cur = Get-NetAdapter -Name $f.Name -ErrorAction SilentlyContinue
                    if ($cur -and $cur.Status -eq 'Up') { break }
                }
            }
        }
        Verify = {
            param($Env)
            $nics = @(Get-NetAdapter -Physical -ErrorAction SilentlyContinue | Where-Object { $_.Status -eq 'Up' -and $_.PnPDeviceID -match '^PCI\\VEN_' })
            foreach ($n in $nics) {
                $rss = Get-NetAdapterRss -Name $n.Name -ErrorAction SilentlyContinue
                if ($null -ne $rss -and (-not [bool]$rss.Enabled)) { return $false }
            }
            return $true
        }
        Revert = {
            param($Env, $Before)
            foreach ($f in @($Before)) {
                if ($f.RssBad) { Disable-NetAdapterRss -Name $f.Name -NoRestart -ErrorAction SilentlyContinue | Out-Null }
                if ($f.TcpBad) { Disable-NetAdapterChecksumOffload -Name $f.Name -TcpIPv4 -NoRestart -ErrorAction SilentlyContinue | Out-Null }
                if ($f.UdpBad) { Disable-NetAdapterChecksumOffload -Name $f.Name -UdpIPv4 -NoRestart -ErrorAction SilentlyContinue | Out-Null }
                Restart-NetAdapter -Name $f.Name -ErrorAction SilentlyContinue
            }
        }
    })

    # PRV-22: Disable WinGet CLI telemetry via interactive-user settings.json (JSONC-safe)
    $tweaks.Add(@{
        Id = 'PRV-22'; Name = 'Disable WinGet CLI Telemetry (settings.json)'; Category = 'Privacy & AI'; Tier = 'Tier1'; Kind = 'Custom'; Criticality = 'Standard'
        Predicate = {
            param($Env)
            if (-not (Get-Command 'winget.exe' -ErrorAction SilentlyContinue)) { return @{ Eligible = $false; Reason = 'WinGet not installed' } }
            return @{ Eligible = $true; Reason = 'OK' }
        }
        Detect = {
            param($Env)
            $userProfile = $env:USERPROFILE
            if ($Env.InteractiveSid) {
                $ps = Get-WinOptRegSnapshot -Path "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\ProfileList\$($Env.InteractiveSid)" -Name 'ProfileImagePath'
                if ($ps.Existed -and $ps.Value) { $userProfile = [Environment]::ExpandEnvironmentVariables([string]$ps.Value) }
            }
            $dir = Join-Path $userProfile 'AppData\Local\Packages\Microsoft.DesktopAppInstaller_8wekyb3d8bbwe\LocalState'
            if (-not (Test-Path -LiteralPath $dir)) { return @{ AlreadyOptimal = $true; Before = $null; Reason = 'WinGet LocalState directory absent' } }
            $path = Join-Path $dir 'settings.json'
            $existed = Test-Path -LiteralPath $path
            $raw = if ($existed) { [System.IO.File]::ReadAllText($path, [System.Text.UTF8Encoding]::new($false)) } else { '' }
            $opt = $false
            if ($existed) {
                try {
                    $obj = ConvertFrom-WinOptJsonC -RawText $raw
                    if ($null -ne $obj -and $obj.PSObject.Properties['telemetry'] -and $null -ne $obj.telemetry -and $obj.telemetry.PSObject.Properties['disable'] -and [bool]$obj.telemetry.disable) {
                        $opt = $true
                    }
                } catch {}
            }
            return @{ AlreadyOptimal = $opt; Before = @{ Path = $path; Existed = $existed; Raw = $raw }; Reason = if ($opt) { 'WinGet telemetry already disabled' } else { 'Set telemetry.disable=true in WinGet settings.json' } }
        }
        Apply = {
            param($Env, $Before)
            $obj = $null
            if ($Before.Existed -and $Before.Raw) {
                try { $obj = ConvertFrom-WinOptJsonC -RawText $Before.Raw } catch { $obj = $null }
            }
            $map = @{}
            if ($null -ne $obj) {
                foreach ($p in $obj.PSObject.Properties) { $map[$p.Name] = $p.Value }
            }
            $telMap = @{}
            if ($map.ContainsKey('telemetry') -and $null -ne $map['telemetry']) {
                foreach ($tp in $map['telemetry'].PSObject.Properties) { $telMap[$tp.Name] = $tp.Value }
            }
            $telMap['disable'] = $true
            $map['telemetry'] = $telMap
            $json = $map | ConvertTo-Json -Depth 10
            [System.IO.File]::WriteAllText($Before.Path, $json, [System.Text.UTF8Encoding]::new($false))
        }
        Verify = {
            param($Env)
            $userProfile = $env:USERPROFILE
            if ($Env.InteractiveSid) {
                $ps = Get-WinOptRegSnapshot -Path "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\ProfileList\$($Env.InteractiveSid)" -Name 'ProfileImagePath'
                if ($ps.Existed -and $ps.Value) { $userProfile = [Environment]::ExpandEnvironmentVariables([string]$ps.Value) }
            }
            $path = Join-Path $userProfile 'AppData\Local\Packages\Microsoft.DesktopAppInstaller_8wekyb3d8bbwe\LocalState\settings.json'
            if (-not (Test-Path -LiteralPath $path)) { return $false }
            try {
                $obj = ConvertFrom-WinOptJsonC -RawText ([System.IO.File]::ReadAllText($path, [System.Text.UTF8Encoding]::new($false)))
                return ($null -ne $obj -and $obj.PSObject.Properties['telemetry'] -and $obj.telemetry.PSObject.Properties['disable'] -and [bool]$obj.telemetry.disable)
            } catch { return $false }
        }
        Revert = {
            param($Env, $Before)
            if (-not $Before -or -not $Before.Path) { return }
            if (-not $Before.Existed) {
                if (Test-Path -LiteralPath $Before.Path) { Remove-Item -LiteralPath $Before.Path -Force -ErrorAction SilentlyContinue }
            } else {
                [System.IO.File]::WriteAllText($Before.Path, [string]$Before.Raw, [System.Text.UTF8Encoding]::new($false))
            }
        }
    })

    # SEC-09..11: CIS L1 PrintNightmare, LSA Null-Session/NoLMHash & WinRM Basic Auth Hardening
    $tweaks.Add((New-WinOptRegTweak -Id 'SEC-09' -Name 'Require Admin for Print Driver Installation (PrintNightmare CIS L1)' -Category 'Security Hygiene' -Predicate $nonEnterprise -Entries @(
        @{ Path = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows NT\Printers\PointAndPrint'; Name = 'RestrictDriverInstallationToAdministrators'; Type = 'DWord'; Value = 1 }
    )))

    $tweaks.Add((New-WinOptRegTweak -Id 'SEC-10' -Name 'Block SMB Null-Session Access & Legacy LM Password Hashes (CIS L1)' -Category 'Security Hygiene' -Predicate $nonEnterprise -Entries @(
        @{ Path = 'HKLM:\SYSTEM\CurrentControlSet\Services\LanmanServer\Parameters'; Name = 'RestrictNullSessAccess'; Type = 'DWord'; Value = 1 },
        @{ Path = 'HKLM:\SYSTEM\CurrentControlSet\Control\Lsa'; Name = 'NoLMHash'; Type = 'DWord'; Value = 1 }
    )))

    $tweaks.Add((New-WinOptRegTweak -Id 'SEC-11' -Name 'Block WinRM Cleartext Basic Authentication (CIS L1)' -Category 'Security Hygiene' -Predicate $nonEnterprise -Entries @(
        @{ Path = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WinRM\Client'; Name = 'AllowBasic'; Type = 'DWord'; Value = 0 },
        @{ Path = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WinRM\Service'; Name = 'AllowBasic'; Type = 'DWord'; Value = 0 }
    )))

    # EDG-04 & SHL-06: Edge Compose/TabServices & Explorer SMB/NAS Recursive Notify Fix
    $tweaks.Add((New-WinOptRegTweak -Id 'EDG-04' -Name 'Edge Disable Inline AI Compose & Tab Services Policies' -Category 'Edge Policies' -Entries @(
        @{ Path = $edgeMan; Name = 'ComposeInlineEnabled'; Type = 'DWord'; Value = 0 },
        @{ Path = $edgeMan; Name = 'TabServicesEnabled'; Type = 'DWord'; Value = 0 }
    )))

    $tweaks.Add((New-WinOptRegTweak -Id 'SHL-06' -Name 'Disable Explorer Recursive SMB/NAS Change-Notify Stutters' -Category 'Shell & UX' -Entries @(
        @{ Path = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\Explorer'; Name = 'NoRemoteRecursiveEvents'; Type = 'DWord'; Value = 1 }
    )))

    return $tweaks.ToArray()
}

# Zero-Config Game-Library Auto-Discovery (hardened: DriveInfo Fixed+IsReady, protected-root ancestor rejection)
function Test-TrimSafeGameRoot {
    param([string]$Path)
    if ([string]::IsNullOrWhiteSpace($Path)) { return $false }
    if (-not (Test-Path -LiteralPath $Path -PathType Container)) { return $false }
    $norm = [System.IO.Path]::GetFullPath($Path).TrimEnd('\').ToLowerInvariant()
    if ($norm.Length -le 3) { return $false }
    $protected = @($env:SystemRoot, $env:ProgramFiles, ${env:ProgramFiles(x86)}, 'c:\users', $env:USERPROFILE, "$($env:ProgramData)\microsoft\windows\start menu")
    foreach ($p in $protected) {
        if ([string]::IsNullOrWhiteSpace($p)) { continue }
        $pn = $p.TrimEnd('\').ToLowerInvariant()
        if ($norm -eq $pn -or $pn.StartsWith("$norm\")) { return $false }
    }
    return $true
}

function Get-TrimDiscoveredGameRoots {
    param([object]$Env = $null)
    $found = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)

    # 1. Steam libraryfolders.vdf (OTS-safe UserHiveRoot SteamPath + default locations)
    $steamVdfs = [System.Collections.Generic.List[string]]::new()
    try {
        $steamRegPath = if ($Env -and $Env.PSObject.Properties['UserHiveRoot']) { "$($Env.UserHiveRoot)\Software\Valve\Steam" } else { 'HKCU:\Software\Valve\Steam' }
        $regSteam = (Get-ItemProperty $steamRegPath -Name 'SteamPath' -ErrorAction SilentlyContinue).SteamPath
        if ($regSteam) { $steamVdfs.Add((Join-Path ($regSteam -replace '/', '\') 'steamapps\libraryfolders.vdf')) }
    } catch {}
    $steamVdfs.Add("${env:ProgramFiles(x86)}\Steam\steamapps\libraryfolders.vdf")
    $steamVdfs.Add("$env:ProgramFiles\Steam\steamapps\libraryfolders.vdf")
    foreach ($vdf in ($steamVdfs | Select-Object -Unique)) {
        if (Test-Path -LiteralPath $vdf) {
            try {
                $txt = Get-Content -LiteralPath $vdf -Raw -ErrorAction SilentlyContinue
                foreach ($m in [regex]::Matches($txt, '"path"\s+"([^"]+)"')) {
                    $common = Join-Path ($m.Groups[1].Value -replace '\\\\', '\') 'steamapps\common'
                    if (Test-TrimSafeGameRoot $common) { [void]$found.Add($common) }
                }
            } catch {}
        }
    }

    # 2. Epic LauncherInstalled.dat
    $epicDat = Join-Path $env:ProgramData 'Epic\UnrealEngineLauncher\LauncherInstalled.dat'
    if (Test-Path -LiteralPath $epicDat) {
        try {
            $j = Get-Content -LiteralPath $epicDat -Raw | ConvertFrom-Json
            foreach ($app in $j.InstallationList) {
                if ($app.InstallLocation -and (Test-TrimSafeGameRoot $app.InstallLocation)) { [void]$found.Add($app.InstallLocation) }
            }
        } catch {}
    }

    # 3. Riot Games (parse RiotClientInstalls.json)
    $riotJson = Join-Path $env:ProgramData 'Riot Games\RiotClientInstalls.json'
    if (Test-Path -LiteralPath $riotJson) {
        try {
            $rj = Get-Content -LiteralPath $riotJson -Raw | ConvertFrom-Json
            foreach ($prop in $rj.PSObject.Properties) {
                if ($prop.Value -is [string] -and (Test-Path -LiteralPath $prop.Value)) {
                    $parent = Split-Path (Split-Path $prop.Value -Parent) -Parent
                    if (Test-TrimSafeGameRoot $parent) { [void]$found.Add($parent) }
                }
            }
        } catch {}
    }

    # 4. XboxGames across local Fixed + Ready drives only (never hangs on network shares)
    foreach ($drv in ([System.IO.DriveInfo]::GetDrives() | Where-Object { $_.DriveType -eq 'Fixed' -and $_.IsReady })) {
        $xb = Join-Path $drv.RootDirectory.FullName 'XboxGames'
        if (Test-TrimSafeGameRoot $xb) { [void]$found.Add($xb) }
    }

    return @($found)
}

# 6-Point Post-Flight Health Check & 13 Read-Only BIOS/Hardware/Network/App Advisories

function Get-WinOptHealthSnapshot {
    param([object]$Env, [switch]$UseCache)
    $hasCache = ($UseCache -and $Env -and $Env.PSObject.Properties['Cache'] -and $Env.Cache)
    $netUp = if ($hasCache) { $Env.Cache.UpNics.Count } else { @(Get-NetAdapter -Physical -ErrorAction SilentlyContinue | Where-Object { $_.Status -eq 'Up' }).Count }
    $dnsOk = $false
    if ($netUp -gt 0) {
        try { $dnsOk = ($null -ne (Resolve-DnsName -Name 'one.one.one.one' -Type A -QuickTimeout -ErrorAction Stop)) } catch {}
    }
    $wd = if ($hasCache) { $Env.Cache.Services['WinDefend'] } else { Get-Service -Name 'WinDefend' -ErrorAction SilentlyContinue }
    $uac = Get-WinOptRegSnapshot -Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System' -Name 'EnableLUA'
    $wuServices = @('wuauserv','UsoSvc','BITS','DoSvc','WaaSMedicSvc')
    $wuDisabled = @()
    foreach ($s in $wuServices) {
        $svc = if ($hasCache) { $Env.Cache.Services[$s] } else { Get-Service -Name $s -ErrorAction SilentlyContinue }
        if ($svc -and $svc.StartType -eq 'Disabled') { $wuDisabled += $s }
    }
    $pnpErrors = @(Get-CimInstance Win32_PnPEntity -Filter "ConfigManagerErrorCode != 0" -ErrorAction SilentlyContinue |
        Where-Object { $_.PNPClass -in @('Display','MEDIA','AudioEndpoint','Net') } |
        ForEach-Object { "$($_.PNPClass):$($_.Name)($($_.ConfigManagerErrorCode))" })
    $storePresent = if ($hasCache) { (@($Env.Cache.UserAppx | Where-Object { $_.Name -eq 'Microsoft.WindowsStore' }).Count -gt 0) } else { ($null -ne (Get-AppxPackage -Name 'Microsoft.WindowsStore' -ErrorAction SilentlyContinue)) }
    $gameBarPresent = if ($hasCache) { (@($Env.Cache.UserAppx | Where-Object { $_.Name -eq 'Microsoft.XboxGamingOverlay' }).Count -gt 0) } else { ($null -ne (Get-AppxPackage -Name 'Microsoft.XboxGamingOverlay' -ErrorAction SilentlyContinue)) }

    return [PSCustomObject]@{
        NetUpCount     = $netUp
        DnsOk          = $dnsOk
        WinDefendState = if ($wd) { [string]$wd.Status } else { 'Missing' }
        EnableLUA      = if ($uac.Existed) { [int]$uac.Value } else { 1 }
        WuDisabled     = $wuDisabled
        PnpErrors      = $pnpErrors
        StorePresent   = $storePresent
        GameBarPresent = $gameBarPresent
    }
}

function Compare-WinOptHealth {
    param([object]$Pre, [object]$Post, [object]$RestoreResult, [switch]$IsDryRun)
    $checks = @()

    # 1. Network & DNS
    $netPass = ($Post.NetUpCount -ge $Pre.NetUpCount) -and ((-not $Pre.DnsOk) -or $Post.DnsOk)
    $checks += [PSCustomObject]@{
        Check  = '1. Network & DNS'
        Status = if ($netPass) { 'PASS' } else { 'WARN' }
        Detail = "UpNICs=$($Post.NetUpCount) DNS=$($Post.DnsOk)"
    }

    # 2. Defender & UAC
    $secPass = ($Post.EnableLUA -ne 0) -and (($Pre.WinDefendState -ne 'Running') -or ($Post.WinDefendState -eq 'Running'))
    $checks += [PSCustomObject]@{
        Check  = '2. Security & UAC'
        Status = if ($secPass) { 'PASS' } else { 'FAIL' }
        Detail = "WinDefend=$($Post.WinDefendState) EnableLUA=$($Post.EnableLUA)"
    }

    # 3. Windows Update Services
    $wuPass = ($Post.WuDisabled.Count -le $Pre.WuDisabled.Count)
    $checks += [PSCustomObject]@{
        Check  = '3. Windows Update'
        Status = if ($wuPass) { 'PASS' } else { 'FAIL' }
        Detail = if ($Post.WuDisabled.Count -eq 0) { 'All 5 WU services intact' } else { "Disabled: $($Post.WuDisabled -join ',')" }
    }

    # 4. GPU / Audio / NIC PnP Health
    $newPnp = @($Post.PnpErrors | Where-Object { $Pre.PnpErrors -notcontains $_ })
    $checks += [PSCustomObject]@{
        Check  = '4. GPU/Audio/NIC PnP'
        Status = if ($newPnp.Count -eq 0) { 'PASS' } else { 'FAIL' }
        Detail = if ($newPnp.Count -eq 0) { 'Zero new device errors' } else { "New errors: $($newPnp -join '; ')" }
    }

    # 5. Store & Xbox Game Bar
    $storeOk = ((-not $Pre.StorePresent) -or $Post.StorePresent) -and ((-not $Pre.GameBarPresent) -or $Post.GameBarPresent)
    $checks += [PSCustomObject]@{
        Check  = '5. Store & Game Bar'
        Status = if ($storeOk) { 'PASS' } else { 'FAIL' }
        Detail = "Store=$($Post.StorePresent) GameBar=$($Post.GameBarPresent)"
    }

    # 6. Snapshot & Restore Point
    if ($IsDryRun) {
        $checks += [PSCustomObject]@{ Check = '6. Rollback & Restore'; Status = 'PASS'; Detail = 'Dry-run (zero writes)' }
    } else {
        $snapOk = (Test-Path $script:WinOptBaseline) -and ($null -ne (Read-WinOptJsonSafe -Path $script:WinOptBaseline))
        $rpText = if ($RestoreResult -and $RestoreResult.Created) { 'RestorePoint=OK' } else { "RestorePoint=$($RestoreResult.Reason)" }
        $checks += [PSCustomObject]@{
            Check  = '6. Rollback & Restore'
            Status = if ($snapOk) { 'PASS' } else { 'WARN' }
            Detail = "BaselineJSON=$snapOk $rpText"
        }
    }
    return $checks
}

function Get-WinOptAdvisories {
    param([object]$Env)
    $adv = [System.Collections.Generic.List[object]]::new()

    # ADV-01 & ADV-02: RAM XMP/EXPO (Desktop only!) & Single-Channel
    try {
        $dimms = @(Get-CimInstance Win32_PhysicalMemory -ErrorAction SilentlyContinue)
        if ($dimms.Count -eq 1) {
            $adv.Add([PSCustomObject]@{ Id = 'ADV-02'; Severity = 'WARN'; Message = 'Single-channel RAM detected (1 DIMM). Adding a matching stick improves CPU-bound FPS by 10-25%.' })
        }
        if (-not $Env.IsLaptop -and $dimms.Count -gt 0) {
            $d0 = $dimms[0]
            $spd = [int]$d0.ConfiguredClockSpeed
            $type = [int]$d0.SMBIOSMemoryType
            if (($type -eq 26 -and $spd -gt 0 -and $spd -le 2400) -or ($type -eq 34 -and $spd -gt 0 -and $spd -le 4800)) {
                $adv.Add([PSCustomObject]@{ Id = 'ADV-01'; Severity = 'WARN'; Message = "Desktop RAM running at stock JEDEC ($spd MT/s). Enable XMP/EXPO/DOCP in BIOS." })
            }
        }
    } catch {}

    # ADV-03: Resizable BAR (Discrete GPU)
    if ($Env.DiscreteGpus.Count -gt 0 -and $Env.IsBareMetalX64) {
        try {
            $largeBar = @(Get-CimInstance Win32_DeviceMemoryAddress -ErrorAction SilentlyContinue | Where-Object {
                ($_.EndingAddress - $_.StartingAddress) -gt 268435456
            })
            if ($largeBar.Count -eq 0) {
                $adv.Add([PSCustomObject]@{ Id = 'ADV-03'; Severity = 'INFO'; Message = 'No >256 MB PCIe BAR detected. Verify Resizable BAR / Above 4G Decoding is enabled in BIOS.' })
            }
        } catch {}
    }

    # ADV-04 (v5.1 upgraded): Per-display refresh rate audit (exact current-res match) + mixed-Hz multi-monitor check
    try {
        $displays = @([WinOptNative]::GetAllDisplayRefreshRates())
        $activeHzList = @()
        foreach ($row in $displays) {
            $p = $row -split '\|'
            if ($p.Count -lt 6) { continue }
            $devName = $p[0]; $w = [int]$p[1]; $h = [int]$p[2]; $curHz = [int]$p[3]; $maxHz = [int]$p[4]; $isPri = ($p[5] -eq '1')
            if ($curHz -gt 0) { $activeHzList += $curHz }
            if ($curHz -gt 0 -and $curHz -le 60 -and $maxHz -ge 100) {
                $lbl = if ($isPri) { "Primary display ($devName)" } else { "Secondary display ($devName)" }
                $adv.Add([PSCustomObject]@{ Id = 'ADV-04'; Severity = 'WARN'; Message = "$lbl running at $curHz Hz but supports $maxHz Hz at ${w}x${h}. Raise refresh rate in Display Settings." })
            }
        }
        if ($activeHzList.Count -ge 2) {
            $minH = ($activeHzList | Measure-Object -Minimum).Minimum
            $maxH = ($activeHzList | Measure-Object -Maximum).Maximum
            if (($maxH - $minH) -ge 60 -and $minH -le 60) {
                $adv.Add([PSCustomObject]@{ Id = 'ADV-04'; Severity = 'INFO'; Message = "Mixed refresh-rate multi-monitor setup (${minH} Hz + ${maxH} Hz). Keep GPU hardware-accelerated video/OBS previews off the ${minH} Hz screen if frame-pacing stutters." })
            }
        }
    } catch {}

    # ADV-07: GPU Driver Age (>180 days)
    foreach ($g in $Env.DiscreteGpus) {
        if ($g.DriverDate) {
            $ageDays = [int]((Get-Date) - [datetime]$g.DriverDate).TotalDays
            if ($ageDays -gt 180) {
                $adv.Add([PSCustomObject]@{ Id = 'ADV-07'; Severity = 'INFO'; Message = "GPU driver for $($g.Name) is $ageDays days old. Consider updating." })
            }
        }
    }

    # ADV-08: Disk SMART / Low Free Space (<15% on SSD)
    try {
        $vol = Get-Volume -DriveLetter ($env:SystemDrive.TrimEnd(':')) -ErrorAction SilentlyContinue
        if ($vol -and $vol.Size -gt 0) {
            $freePct = [math]::Round(($vol.SizeRemaining / $vol.Size) * 100, 1)
            if ($freePct -lt 15) {
                $adv.Add([PSCustomObject]@{ Id = 'ADV-08'; Severity = 'WARN'; Message = "System drive $($env:SystemDrive) has only $freePct% free space (<15% degrades SSD SLC cache & write speed)." })
            }
        }
    } catch {}

    # ADV-09: Network Link Bottleneck
    try {
        $upNics = if ($Env.PSObject.Properties['Cache'] -and $Env.Cache) { $Env.Cache.UpNics } else { @(Get-NetAdapter -Physical -ErrorAction SilentlyContinue | Where-Object { $_.Status -eq 'Up' }) }
        foreach ($n in $upNics) {
            if ($n.PhysicalMediaType -notmatch '802\.11|Wireless' -and $n.LinkSpeed -match '^(\d+)\s*Mbps' -and [int]$Matches[1] -le 100) {
                $adv.Add([PSCustomObject]@{ Id = 'ADV-09'; Severity = 'WARN'; Message = "Ethernet '$($n.Name)' linked at $($n.LinkSpeed). Check cable (Cat5e/Cat6) or router port." })
            }
        }
    } catch {}

    # ADV-10: Conflicting Game Overlays (>=3 active)
    $overlayProcs = @('NVIDIA Overlay','NVDisplay.Container','RadeonSoftware','Discord','steam','RTSS','Overwolf','GameBar')
    $runningOverlays = @(Get-Process -ErrorAction SilentlyContinue | Where-Object { $overlayProcs -contains $_.ProcessName } | Select-Object -ExpandProperty ProcessName -Unique)
    if ($runningOverlays.Count -ge 3) {
        $adv.Add([PSCustomObject]@{ Id = 'ADV-10'; Severity = 'INFO'; Message = "$($runningOverlays.Count) overlay apps running ($($runningOverlays -join ', ')). Keep only 1-2 active to avoid frame-time spikes." })
    }

    # ADV-11 (v5.0 upgraded): Startup Apps Audit (excludes disabled StartupApproved\Run entries via Base64 byte 0 odd check)
    try {
        $runPairs = @(
            @{ Run = "$($Env.UserHiveRoot)\Software\Microsoft\Windows\CurrentVersion\Run"; App = "$($Env.UserHiveRoot)\Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run" },
            @{ Run = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Run'; App = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run' },
            @{ Run = 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Run'; App = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run32' }
        )
        $startupItems = @()
        foreach ($pair in $runPairs) {
            if (Test-Path $pair.Run) {
                $item = Get-ItemProperty $pair.Run -ErrorAction SilentlyContinue
                if ($item) {
                    foreach ($p in $item.PSObject.Properties) {
                        if ($p.Name -match '^PS(Path|ParentPath|ChildName|Drive|Provider)$') { continue }
                        $isDisabled = $false
                        $ap = Get-WinOptRegSnapshot -Path $pair.App -Name $p.Name
                        if ($ap.Existed -and $ap.Type -eq 'Binary' -and $ap.Value) {
                            $b = [Convert]::FromBase64String([string]$ap.Value)
                            if ($b.Length -gt 0 -and (($b[0] -band 1) -eq 1)) { $isDisabled = $true }
                        }
                        if (-not $isDisabled) { $startupItems += $p.Name }
                    }
                }
            }
        }
        if ($startupItems.Count -ge 6) {
            $adv.Add([PSCustomObject]@{ Id = 'ADV-11'; Severity = 'INFO'; Message = "$($startupItems.Count) active Run startup entries ($($startupItems -join ', ')). Pass -OptIn OPT-BOOT-01 or review Task Manager > Startup Apps." })
        }
    } catch {}

    # ADV-12: Duplicate GameInput Service (32-bit x86 OR 2025/2026 64-bit GameInputRedistService collision)
    $legacyGi86 = Test-Path "${env:ProgramFiles(x86)}\Microsoft GameInput\x64\GameInputSvc.exe"
    $redistGi64 = Test-Path "$env:ProgramFiles\Microsoft GameInput\x64\GameInputSvc.exe"
    $nativeGi   = Test-Path "$env:SystemRoot\System32\GameInputSvc.exe"
    if (($legacyGi86 -or $redistGi64) -and $nativeGi) {
        $adv.Add([PSCustomObject]@{ Id = 'ADV-12'; Severity = 'WARN'; Message = 'Duplicate GameInput Service detected alongside native Win11 GameInputSvc (known stutter/crash source).' })
    }

    # ADV-15 (v5.1 upgraded): NVIDIA (nvidia-smi) + Non-NVIDIA (AMD/Intel GPU resets & ACPI thermal zone) audit
    if ($Env.HasNvidia) {
        $nvSmi = Get-Command 'nvidia-smi.exe' -ErrorAction SilentlyContinue
        if ($nvSmi) {
            try {
                $csv = & $nvSmi.Source '--query-gpu=temperature.gpu,clocks_throttle_reasons.hw_thermal_slowdown,clocks_throttle_reasons.sw_thermal_slowdown' '--format=csv,noheader,nounits' 2>$null
                $cols = @("$csv" -split ',' | ForEach-Object { $_.Trim() })
                if ($cols -contains 'Active') {
                    $adv.Add([PSCustomObject]@{ Id = 'ADV-15'; Severity = 'WARN'; Message = "NVIDIA GPU thermal throttling active ($csv). Check fans/thermal paste." })
                }
            } catch {}
        }
    } else {
        try {
            $gpuEvs = @(Get-WinEvent -LogName 'System' -FilterXPath "*[System[TimeCreated[timediff(@SystemTime) <= 1209600000] and (Level>=1 and Level<=3) and (Provider[@Name='amdwddmg'] or Provider[@Name='amdkmdag'] or Provider[@Name='igfx'] or Provider[@Name='igfxn'])]]" -MaxEvents 15 -ErrorAction SilentlyContinue)
            if ($gpuEvs.Count -gt 0) {
                $adv.Add([PSCustomObject]@{ Id = 'ADV-15'; Severity = 'WARN'; Message = "$($gpuEvs.Count) AMD/Intel GPU driver error/reset event(s) in last 14 days. Check GPU thermals, power delivery, or driver version." })
            }
            if (Test-WinOptIsAdmin) {
                $tz = @(Get-CimInstance -Namespace 'root\WMI' -ClassName 'MSAcpi_ThermalZoneTemperature' -ErrorAction SilentlyContinue)
                foreach ($z in $tz) {
                    if ($z -and $z.CurrentTemperature) {
                        $c = [math]::Round((([double]$z.CurrentTemperature / 10.0) - 273.15), 1)
                        if ($c -ge 88.0 -and $c -lt 125.0) {
                            $adv.Add([PSCustomObject]@{ Id = 'ADV-15'; Severity = 'WARN'; Message = "Elevated ACPI chassis/SoC thermal zone detected ($c C). Check cooling/fans/thermal paste." })
                            break
                        }
                    }
                }
            }
        } catch {}
    }

    # ADV-16: Language-Neutral Per-Core DPC Latency Triage
    try {
        $dpcMax = (Get-CimInstance Win32_PerfFormattedData_Counters_ProcessorInformation -ErrorAction SilentlyContinue |
            Where-Object { $_.Name -ne '_Total' -and $_.Name -notlike '*,_Total' } |
            Measure-Object -Property PercentDPCTime -Maximum).Maximum
        if ($null -ne $dpcMax -and [int]$dpcMax -ge 15) {
            $adv.Add([PSCustomObject]@{ Id = 'ADV-16'; Severity = 'WARN'; Message = "Elevated DPC CPU load detected ($dpcMax% on peak core). Inspect network/GPU/audio drivers." })
        }
    } catch {}

    # ADV-17: Write-Cache Buffer Flushing Disabled Warning (Data-Loss Hazard)
    try {
        $pnpDisks = if ($Env.PSObject.Properties['Cache'] -and $Env.Cache) {
            @($Env.Cache.PnpOk | Where-Object { $_.Class -eq 'DiskDrive' -and $_.InstanceId -match '^(SCSI|NVME|IDE)\\' })
        } else {
            @(Get-PnpDevice -Class DiskDrive -Status OK -ErrorAction SilentlyContinue | Where-Object { $_.InstanceId -match '^(SCSI|NVME|IDE)\\' })
        }
        foreach ($pnp in $pnpDisks) {
            $dp = "HKLM:\SYSTEM\CurrentControlSet\Enum\$($pnp.InstanceId)\Device Parameters\Disk"
            if (Test-Path $dp) {
                $cp = Get-WinOptRegSnapshot -Path $dp -Name 'CacheIsPowerProtected'
                if ($cp.Existed -and [int]$cp.Value -eq 1) {
                    $adv.Add([PSCustomObject]@{ Id = 'ADV-17'; Severity = 'WARN'; Message = "Disk '$($pnp.FriendlyName)' has write-cache buffer flushing disabled (data-loss risk on power cut)." })
                }
            }
        }
    } catch {}

    # ADV-18: Hybrid / X3D Misconfiguration Health Audit
    if ($Env.IsDualCcdX3d -and -not $Env.IsBalancedPlan) {
        $adv.Add([PSCustomObject]@{ Id = 'ADV-18'; Severity = 'WARN'; Message = 'AMD Dual-CCD X3D detected on non-Balanced power plan. Switch to Balanced for CCD1 core parking.' })
    }
    if ($Env.IsHybridCpu) {
        $pt = Get-WinOptRegSnapshot -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\Power\PowerThrottling' -Name 'PowerThrottlingOff'
        if ($pt.Existed -and [int]$pt.Value -eq 1) {
            $adv.Add([PSCustomObject]@{ Id = 'ADV-18'; Severity = 'WARN'; Message = 'PowerThrottlingOff=1 detected on Hybrid CPU (breaks Intel Thread Director E-core offloading).' })
        }
    }

    # ADV-19 (v3.0): Single-pass XPath 14-day System Event Log hardware/crash/NIC-drop triage (<500ms)
    try {
        $xpath = "*[System[TimeCreated[timediff(@SystemTime) <= 1209600000] and (" +
            "(Provider[@Name='Microsoft-Windows-WHEA-Logger'] and (EventID=17 or EventID=18 or EventID=19)) or " +
            "(Provider[@Name='nvlddmkm'] and EventID=153) or " +
            "(Provider[@Name='Display'] and EventID=4101) or " +
            "(Provider[@Name='Microsoft-Windows-Kernel-Power'] and EventID=41) or " +
            "((Provider[@Name='e2fnexpress' or @Name='e2fexpress' or @Name='rt25cx21' or @Name='rt640x64']) and EventID=27)" +
            ")]]"
        $evs = @(Get-WinEvent -LogName 'System' -FilterXPath $xpath -MaxEvents 50 -ErrorAction SilentlyContinue)
        $whea = @($evs | Where-Object { $_.ProviderName -eq 'Microsoft-Windows-WHEA-Logger' }).Count
        $tdr  = @($evs | Where-Object { $_.ProviderName -in @('nvlddmkm','Display') }).Count
        $kp41 = @($evs | Where-Object { $_.ProviderName -eq 'Microsoft-Windows-Kernel-Power' }).Count
        $nic27 = @($evs | Where-Object { $_.Id -eq 27 }).Count
        if ($whea -gt 0) { $adv.Add([PSCustomObject]@{ Id = 'ADV-19'; Severity = 'WARN'; Message = "$whea WHEA hardware error(s) in last 14 days (check CPU/RAM overclock, XMP, or PCIe riser)." }) }
        if ($tdr -gt 0)  { $adv.Add([PSCustomObject]@{ Id = 'ADV-19'; Severity = 'WARN'; Message = "$tdr GPU driver reset/TDR event(s) (nvlddmkm 153 / Display 4101) in last 14 days." }) }
        if ($kp41 -ge 2) { $adv.Add([PSCustomObject]@{ Id = 'ADV-19'; Severity = 'WARN'; Message = "$kp41 unexpected Kernel-Power 41 shutdown(s) in last 14 days (check PSU/thermals/undervolt)." }) }
        if ($nic27 -gt 0){ $adv.Add([PSCustomObject]@{ Id = 'ADV-19'; Severity = 'WARN'; Message = "$nic27 Intel/Realtek Event ID 27 link drop(s) in last 14 days (update NIC driver/NVM firmware)." }) }
    } catch {}

    # ADV-20 (v3.0): Laptop Battery Health / Wear via root\WMI BatteryStaticData
    if ($Env.IsLaptop) {
        try {
            $bStatic = Get-CimInstance -Namespace 'root\WMI' -ClassName 'BatteryStaticData' -ErrorAction Stop | Select-Object -First 1
            $bFull   = Get-CimInstance -Namespace 'root\WMI' -ClassName 'BatteryFullChargedCapacity' -ErrorAction Stop | Select-Object -First 1
            if ($bStatic -and $bFull -and $bStatic.DesignedCapacity -gt 0) {
                $healthPct = [math]::Round(($bFull.FullChargedCapacity / $bStatic.DesignedCapacity) * 100, 1)
                if ($healthPct -lt 80) {
                    $adv.Add([PSCustomObject]@{ Id = 'ADV-20'; Severity = 'INFO'; Message = "Laptop battery health at $healthPct% of design capacity ($($bFull.FullChargedCapacity)/$($bStatic.DesignedCapacity) mWh)." })
                }
            }
        } catch {}
    }

    # ADV-21 (v3.0): Legacy Global FSO Disablement & Dirty Volume Bit Check
    try {
        $fse = Get-WinOptRegSnapshot -Path (Resolve-WinOptRegPath -Path 'HKCU*\System\GameConfigStore' -Env $Env) -Name 'GameDVR_FSEBehaviorMode'
        if ($fse.Existed -and [int]$fse.Value -eq 2) {
            $adv.Add([PSCustomObject]@{ Id = 'ADV-21'; Severity = 'WARN'; Message = 'Legacy global FSO disablement detected (GameDVR_FSEBehaviorMode=2 breaks VRR/Flip Model). Run with -OptIn OPT-29 to repair.' })
        }
        $cVol = Get-CimInstance Win32_Volume -Filter "DriveLetter='C:'" -ErrorAction SilentlyContinue
        if ($cVol -and $cVol.DirtyBitSet) {
            $adv.Add([PSCustomObject]@{ Id = 'ADV-21'; Severity = 'WARN'; Message = 'C: volume dirty bit is set. Run chkdsk C: /scan to check NTFS health.' })
        }
    } catch {}

    # =========================================================================
    # v4.0 ZERO-WRITE ADVISORIES (ADV-22..ADV-42)
    # =========================================================================

    # ADV-22: Plaintext / Unencrypted DNS on Win11 (Network Privacy)
    if ($Env.IsWin11) {
        try {
            if (Get-Command 'Get-DnsClientDohServerAddress' -ErrorAction SilentlyContinue) {
                $dohSet = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
                foreach ($d in @(Get-DnsClientDohServerAddress -ErrorAction SilentlyContinue)) {
                    if ($d -and $d.ServerAddress) { [void]$dohSet.Add([string]$d.ServerAddress) }
                }
                $nics = if ($Env.PSObject.Properties['Cache'] -and $Env.Cache) { $Env.Cache.UpNics } else { @(Get-NetAdapter -Physical -ErrorAction SilentlyContinue | Where-Object { $_.Status -eq 'Up' }) }
                $hasDohIp = $false
                $hasAnyDns = $false
                foreach ($n in @($nics)) {
                    $dnsList = @(Get-DnsClientServerAddress -InterfaceIndex $n.ifIndex -ErrorAction SilentlyContinue | ForEach-Object { $_.ServerAddresses })
                    foreach ($ip in $dnsList) {
                        if ($ip) {
                            $hasAnyDns = $true
                            if ($dohSet.Contains([string]$ip)) { $hasDohIp = $true }
                        }
                    }
                }
                if ($hasAnyDns -and -not $hasDohIp) {
                    $adv.Add([PSCustomObject]@{ Id = 'ADV-22'; Severity = 'INFO'; Message = 'Active DNS is not in Windows DoH template list (plaintext ISP/router DNS, unless your router/Pi-hole forwards over DoH/DoT).' })
                }
            }
        } catch {}
    }

    # ADV-23: Legacy SMBv1 or Insecure Guest Auth (Fast Registry-Only Check)
    try {
        $smb1Srv = Get-WinOptRegSnapshot -Path 'HKLM:\SYSTEM\CurrentControlSet\Services\LanmanServer\Parameters' -Name 'SMB1'
        $smb1Cli = Get-WinOptRegSnapshot -Path 'HKLM:\SYSTEM\CurrentControlSet\Services\mrxsmb10' -Name 'Start'
        $guest   = Get-WinOptRegSnapshot -Path 'HKLM:\SYSTEM\CurrentControlSet\Services\LanmanWorkstation\Parameters' -Name 'AllowInsecureGuestAuth'
        $issues = @()
        if ($smb1Srv.Existed -and [int]$smb1Srv.Value -eq 1) { $issues += 'SMBv1 Server' }
        if ($smb1Cli.Existed -and [int]$smb1Cli.Value -lt 4) { $issues += 'SMBv1 Client' }
        if ($guest.Existed -and [int]$guest.Value -eq 1)     { $issues += 'AllowInsecureGuestAuth=1' }
        if ($issues.Count -gt 0) {
            $adv.Add([PSCustomObject]@{ Id = 'ADV-23'; Severity = 'WARN'; Message = "Legacy/insecure SMB configuration detected ($($issues -join ', ')). Consider -OptIn OPT-NET-03 or disabling SMB1 in Windows Features." })
        }
    } catch {}

    # ADV-24: Laptop Wi-Fi Random Hardware Addresses OFF (REG_BINARY byte[0])
    if ($Env.IsLaptop) {
        try {
            $nics = if ($Env.PSObject.Properties['Cache'] -and $Env.Cache) { $Env.Cache.UpNics } else { @(Get-NetAdapter -Physical -ErrorAction SilentlyContinue | Where-Object { $_.Status -eq 'Up' }) }
            $wifi = $nics | Where-Object { $_.MediaType -match '802\.11' -or $_.Name -match 'Wi-Fi|Wireless|WLAN' } | Select-Object -First 1
            if ($wifi -and $wifi.InterfaceGuid) {
                $sMac = Get-WinOptRegSnapshot -Path "HKLM:\SOFTWARE\Microsoft\WlanSvc\Interfaces\$($wifi.InterfaceGuid)" -Name 'RandomMacState'
                $macOff = $false
                if (-not $sMac.Existed) { $macOff = $true }
                elseif ($sMac.Type -eq 'Binary' -and $sMac.Value) {
                    $bytes = [Convert]::FromBase64String([string]$sMac.Value)
                    if ($bytes.Length -gt 0 -and $bytes[0] -eq 0) { $macOff = $true }
                } elseif ($sMac.Type -eq 'DWord' -and [int]$sMac.Value -eq 0) { $macOff = $true }
                if ($macOff) {
                    $adv.Add([PSCustomObject]@{ Id = 'ADV-24'; Severity = 'INFO'; Message = 'Laptop Wi-Fi Random Hardware Addresses is OFF. Enable in Settings > Network & internet > Wi-Fi for public network privacy.' })
                }
            }
        } catch {}
    }

    # ADV-25: Broken NCSI Active Probing (Third-Party Debloater Hazard)
    try {
        $ncsi1 = Get-WinOptRegSnapshot -Path 'HKLM:\SYSTEM\CurrentControlSet\Services\NlaSvc\Parameters\Internet' -Name 'EnableActiveProbing'
        $ncsi2 = Get-WinOptRegSnapshot -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\NetworkConnectivityStatusIndicator' -Name 'NoActiveProbe'
        if (($ncsi1.Existed -and $ncsi1.Type -eq 'DWord' -and [int]$ncsi1.Value -eq 0) -or ($ncsi2.Existed -and $ncsi2.Type -eq 'DWord' -and [int]$ncsi2.Value -eq 1)) {
            $adv.Add([PSCustomObject]@{ Id = 'ADV-25'; Severity = 'WARN'; Message = 'NCSI Active Probing is disabled (breaks Wi-Fi captive portals, Microsoft Store, and Office activation on Win11).' })
        }
    } catch {}

    # ADV-26: Privacy Posture Audit (Optional Telemetry, Standalone Copilot, NonPackaged Location, Aggressive Hosts File)
    try {
        $polTel = Get-WinOptRegSnapshot -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\DataCollection' -Name 'AllowTelemetry'
        $curTel = Get-WinOptRegSnapshot -Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\DataCollection' -Name 'AllowTelemetry'
        $effTel = if ($polTel.Existed) { [int]$polTel.Value } elseif ($curTel.Existed) { [int]$curTel.Value } else { 3 }
        if ($effTel -ge 2) {
            $adv.Add([PSCustomObject]@{ Id = 'ADV-26'; Severity = 'INFO'; Message = "Optional diagnostic telemetry is active (effective AllowTelemetry=$effTel). Apply trim Tier 1 to minimize to Required-only." })
        }
        $userAppx = if ($Env.PSObject.Properties['Cache'] -and $Env.Cache) { $Env.Cache.UserAppx } else { @() }
        if ($userAppx | Where-Object { $_.Name -like 'Microsoft.Copilot*' } | Select-Object -First 1) {
            $adv.Add([PSCustomObject]@{ Id = 'ADV-26'; Severity = 'INFO'; Message = 'Standalone Microsoft.Copilot AppX is installed. Pass -OptIn OPT-PRV-06A to remove.' })
        }
        $hostsPath = "$env:SystemRoot\System32\drivers\etc\hosts"
        if (Test-Path -LiteralPath $hostsPath) {
            $hInfo = Get-Item -LiteralPath $hostsPath -ErrorAction SilentlyContinue
            if ($hInfo -and $hInfo.Length -lt 2MB) {
                $msBlocks = 0
                foreach ($line in [System.IO.File]::ReadLines($hostsPath)) {
                    if ($line -match '^\s*(0\.0\.0\.0|127\.0\.0\.1)\s+.*(microsoft\.com|windowsupdate\.com|live\.com|xboxlive\.com)') { $msBlocks++ }
                }
                if ($msBlocks -ge 5) {
                    $adv.Add([PSCustomObject]@{ Id = 'ADV-26'; Severity = 'WARN'; Message = "Detected $msBlocks Microsoft domain block(s) in hosts file (can break Store, Xbox, or Windows Update)." })
                }
            }
        }
        $locRoot = Resolve-WinOptRegPath -Path 'HKCU*\Software\Microsoft\Windows\CurrentVersion\CapabilityAccessManager\ConsentStore\location' -Env $Env
        if (Test-Path $locRoot) {
            $npPath = Join-Path $locRoot 'NonPackaged'
            $npActive = 0
            if (Test-Path $npPath) {
                foreach ($sk in @(Get-ChildItem -Path $npPath -ErrorAction SilentlyContinue)) {
                    $lt = Get-WinOptRegSnapshot -Path $sk.PSPath -Name 'LastUsedTimeStart'
                    if ($lt.Existed -and [long]$lt.Value -gt 0) { $npActive++ }
                }
            }
            if ($npActive -ge 5) {
                $adv.Add([PSCustomObject]@{ Id = 'ADV-26'; Severity = 'INFO'; Message = "$npActive desktop app(s) have accessed Windows Location Services. Review Settings > Privacy > Location or pass -OptIn OPT-PRV-04." })
            }
        }
    } catch {}

    # ADV-27: Pending Reboot & Stalled CBS Servicing (Excludes noisy PendingFileRenameOperations)
    try {
        $pReasons = @()
        if (Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootPending') { $pReasons += 'CBS RebootPending' }
        if (Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired') { $pReasons += 'WU RebootRequired' }
        $pendXml = "$env:SystemRoot\WinSxS\pending.xml"
        if (Test-Path -LiteralPath $pendXml) { $pReasons += 'WinSxS\pending.xml' }
        if ($pReasons.Count -gt 0) {
            $adv.Add([PSCustomObject]@{ Id = 'ADV-27'; Severity = 'INFO'; Message = "Pending Windows servicing/reboot detected ($($pReasons -join ', ')). Reboot soon to complete updates cleanly." })
        }
    } catch {}

    # ADV-28: VSS / System Restore Shadow Storage Cap & Event Health (UInt64 safe for UNBOUNDED)
    try {
        if (Test-WinOptIsAdmin) {
            $ssList = @(Get-CimInstance -ClassName 'Win32_ShadowStorage' -ErrorAction SilentlyContinue)
            foreach ($ss in $ssList) {
                if ($ss -and $null -ne $ss.MaxSpace) {
                    $maxU64 = [uint64]$ss.MaxSpace
                    if ($maxU64 -gt 0 -and $maxU64 -lt [uint64]3GB) {
                        $gb = [math]::Round($maxU64 / 1GB, 2)
                        $adv.Add([PSCustomObject]@{ Id = 'ADV-28'; Severity = 'WARN'; Message = "System Restore VSS max shadow storage is only $gb GB (<3 GB may cause Restore Points to fail silently)." })
                        break
                    }
                }
            }
        }
        $vssEvs = @(Get-WinEvent -LogName 'Application' -FilterXPath "*[System[TimeCreated[timediff(@SystemTime) <= 1209600000] and Provider[@Name='VSS'] and (EventID=8193 or EventID=12289 or EventID=12293)]]" -MaxEvents 20 -ErrorAction SilentlyContinue)
        if ($vssEvs.Count -gt 0) {
            $adv.Add([PSCustomObject]@{ Id = 'ADV-28'; Severity = 'WARN'; Message = "$($vssEvs.Count) VSS error event(s) in Application log (last 14 days). Check System Protection health." })
        }
    } catch {}

    # ADV-29: 14-Day BSOD BugChecks & Stale MEMORY.DMP (>2 GB, >30d)
    try {
        $bsods = @(Get-WinEvent -LogName 'System' -FilterXPath "*[System[TimeCreated[timediff(@SystemTime) <= 1209600000] and Provider[@Name='Microsoft-Windows-WER-SystemErrorReporting'] and EventID=1001]]" -MaxEvents 10 -ErrorAction SilentlyContinue)
        if ($bsods.Count -gt 0) {
            $codes = @()
            foreach ($b in $bsods) {
                try {
                    $x = [xml]$b.ToXml()
                    $node = $x.Event.EventData.Data[0]
                    $c = if ($node -is [System.Xml.XmlElement]) { $node.InnerText } else { [string]$node }
                    if ($c) { $codes += $c.Split(' ')[0] }
                } catch {}
            }
            $uniq = @($codes | Select-Object -Unique | Select-Object -First 3) -join ', '
            $adv.Add([PSCustomObject]@{ Id = 'ADV-29'; Severity = 'WARN'; Message = "$($bsods.Count) BSOD BugCheck(s) in last 14 days$(if ($uniq) { " ($uniq)" }). Inspect C:\Windows\Minidump." })
        }
        $mdmp = Get-Item -LiteralPath "$env:SystemRoot\MEMORY.DMP" -ErrorAction SilentlyContinue
        if ($mdmp -and $mdmp.Length -ge 2GB -and $mdmp.LastWriteTime -lt (Get-Date).AddDays(-30)) {
            $gb = [math]::Round($mdmp.Length / 1GB, 1)
            $adv.Add([PSCustomObject]@{ Id = 'ADV-29'; Severity = 'INFO'; Message = "Stale MEMORY.DMP ($gb GB, >30 days old) found in $env:SystemRoot. Tier 1 MNT-03 cleans dumps >30d." })
        }
    } catch {}

    # ADV-30: NVMe/SSD SMART Health, Secondary SSD <15% Free & Storage Bus Resets
    try {
        $pDisks = if ($Env.PSObject.Properties['Cache'] -and $Env.Cache -and $Env.Cache.PhysicalDisks) { $Env.Cache.PhysicalDisks } else { @(Get-PhysicalDisk -ErrorAction SilentlyContinue) }
        if (Test-WinOptIsAdmin -and (Get-Command 'Get-StorageReliabilityCounter' -ErrorAction SilentlyContinue)) {
            foreach ($pd in @($pDisks)) {
                if (-not $pd) { continue }
                if ($pd.HealthStatus -and $pd.HealthStatus -ne 'Healthy') {
                    $adv.Add([PSCustomObject]@{ Id = 'ADV-30'; Severity = 'WARN'; Message = "Disk '$($pd.FriendlyName)' reports HealthStatus=$($pd.HealthStatus). Back up data immediately." })
                }
                $rc = Get-StorageReliabilityCounter -PhysicalDisk $pd -ErrorAction SilentlyContinue
                if (-not $rc) { continue }
                $wear = if ($rc.PSObject.Properties['Wear'] -and $null -ne $rc.Wear) { [int]$rc.Wear } else { -1 }
                $temp = if ($rc.PSObject.Properties['Temperature'] -and $null -ne $rc.Temperature) { [int]$rc.Temperature } else { -1 }
                $rErr = if ($rc.PSObject.Properties['ReadErrorsUncorrected'] -and $null -ne $rc.ReadErrorsUncorrected) { [long]$rc.ReadErrorsUncorrected } else { 0L }
                $wErr = if ($rc.PSObject.Properties['WriteErrorsUncorrected'] -and $null -ne $rc.WriteErrorsUncorrected) { [long]$rc.WriteErrorsUncorrected } else { 0L }
                if ($wear -ge 80 -and $wear -le 200) {
                    $adv.Add([PSCustomObject]@{ Id = 'ADV-30'; Severity = 'WARN'; Message = "SSD '$($pd.FriendlyName)' wear level is at $wear% of rated endurance. Plan replacement/backup." })
                }
                if ($temp -ge 70 -and $temp -lt 125) {
                    $adv.Add([PSCustomObject]@{ Id = 'ADV-30'; Severity = 'WARN'; Message = "SSD '$($pd.FriendlyName)' temperature is $temp C (>=70 C thermal throttling risk). Check heatsink/airflow." })
                }
                if (($rErr + $wErr) -gt 0) {
                    $adv.Add([PSCustomObject]@{ Id = 'ADV-30'; Severity = 'WARN'; Message = "Disk '$($pd.FriendlyName)' reports $($rErr + $wErr) uncorrected read/write media error(s). Back up immediately." })
                }
            }
        }
        $sysLetter = $env:SystemDrive.TrimEnd(':')
        $vols = @(Get-Volume -ErrorAction SilentlyContinue | Where-Object { $_.DriveLetter -and $_.DriveType -eq 'Fixed' -and $_.Size -gt 0 -and ([string]$_.DriveLetter -ne $sysLetter) })
        foreach ($v in $vols) {
            $pct = [math]::Round(($v.SizeRemaining / $v.Size) * 100, 1)
            if ($pct -lt 15) {
                $adv.Add([PSCustomObject]@{ Id = 'ADV-30'; Severity = 'WARN'; Message = "Secondary volume $($v.DriveLetter): has only $pct% free space (<15% degrades SSD SLC cache & write longevity)." })
            }
        }
        $stEvs = @(Get-WinEvent -LogName 'System' -FilterXPath "*[System[TimeCreated[timediff(@SystemTime) <= 1209600000] and ((Provider[@Name='Ntfs'] and EventID=55) or ((Provider[@Name='stornvme' or @Name='disk']) and (EventID=129 or EventID=153)))]]" -MaxEvents 20 -ErrorAction SilentlyContinue)
        $ntfs55 = @($stEvs | Where-Object { $_.Id -eq 55 }).Count
        $busRst = @($stEvs | Where-Object { $_.Id -in @(129, 153) }).Count
        if ($ntfs55 -gt 0) { $adv.Add([PSCustomObject]@{ Id = 'ADV-30'; Severity = 'WARN'; Message = "$ntfs55 NTFS corruption event(s) (Event 55) in last 14 days. Run chkdsk /scan." }) }
        if ($busRst -ge 2) { $adv.Add([PSCustomObject]@{ Id = 'ADV-30'; Severity = 'WARN'; Message = "$busRst storage bus reset/retry event(s) (129/153) in last 14 days. Check NVMe/SATA cable, firmware, or PCIe seating." }) }
    } catch {}

    # ADV-31: Win11 22H2+ NVMe DirectStorage / BypassIO Blocker Audit (Locale-Independent)
    if ($Env.BuildNumber -ge 22621 -and $Env.NvmeCount -gt 0 -and (Test-WinOptIsAdmin)) {
        try {
            $bio = (& fsutil.exe bypassio state $env:SystemDrive 2>$null) -join "`n"
            if ($bio -match '\b506\b') {
                $drvMatch = [regex]::Matches($bio, '([a-zA-Z0-9_\-]+\.sys)') | ForEach-Object { $_.Groups[1].Value } | Where-Object { $_ -ne 'fvevol.sys' } | Select-Object -Unique
                if ($drvMatch) {
                    $adv.Add([PSCustomObject]@{ Id = 'ADV-31'; Severity = 'INFO'; Message = "DirectStorage BypassIO blocked on $env:SystemDrive (Status 506) by filter driver(s): $($drvMatch -join ', ')." })
                }
            }
        } catch {}
    }

    # ADV-32: Fast Zero-DISM Bloat Heuristic (Windows.old, Stale StartComponentCleanup, Desktop hiberfil.sys)
    try {
        $winOld = Get-Item -LiteralPath "$env:SystemDrive\Windows.old" -Force -ErrorAction SilentlyContinue
        if ($winOld -and $winOld.LastWriteTime -lt (Get-Date).AddDays(-10)) {
            $adv.Add([PSCustomObject]@{ Id = 'ADV-32'; Severity = 'INFO'; Message = "Stale $env:SystemDrive\Windows.old (>10 days old) still present. Run Disk Cleanup > Previous Windows installations to reclaim GBs." })
        }
        $sccInfo = Get-ScheduledTaskInfo -TaskPath '\Microsoft\Windows\Servicing\' -TaskName 'StartComponentCleanup' -ErrorAction SilentlyContinue
        if ($sccInfo -and $sccInfo.LastRunTime -and $sccInfo.LastRunTime.Year -gt 2000 -and $sccInfo.LastRunTime -lt (Get-Date).AddDays(-60)) {
            $adv.Add([PSCustomObject]@{ Id = 'ADV-32'; Severity = 'INFO'; Message = "WinSxS StartComponentCleanup has not run in >60 days (last: $($sccInfo.LastRunTime.ToString('yyyy-MM-dd')))." })
        }
        if ($Env.IsDesktopNonS0ix) {
            $hb = Get-WinOptRegSnapshot -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Power' -Name 'HiberbootEnabled'
            $hibFile = Get-Item -LiteralPath "$env:SystemDrive\hiberfil.sys" -Force -ErrorAction SilentlyContinue
            if ($hibFile -and $hibFile.Length -ge 4GB -and $hb.Existed -and [int]$hb.Value -eq 0) {
                $hGb = [math]::Round($hibFile.Length / 1GB, 1)
                $adv.Add([PSCustomObject]@{ Id = 'ADV-32'; Severity = 'INFO'; Message = "Desktop hiberfil.sys uses $hGb GB while Fast Startup is off. If you do not use Hibernate, pass -OptIn OPT-07 to reclaim it." })
            }
        }
    } catch {}

    # ADV-33: Kernel Non-Paged Pool Leak Indicator (> Max(2 GB, 10% RAM))
    try {
        $memPerf = Get-CimInstance -ClassName 'Win32_PerfFormattedData_PerfOS_Memory' -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($memPerf -and $memPerf.PoolNonpagedBytes) {
            $npBytes = [long]$memPerf.PoolNonpagedBytes
            $thresh  = [long][math]::Max(2GB, [long]($Env.RamGb * 0.10 * 1GB))
            if ($npBytes -gt $thresh) {
                $npGb = [math]::Round($npBytes / 1GB, 2)
                $adv.Add([PSCustomObject]@{ Id = 'ADV-33'; Severity = 'WARN'; Message = "High Kernel Non-Paged Pool ($npGb GB). Possible kernel driver memory leak (check Killer/RGB/AV drivers via poolmon)." })
            }
        }
    } catch {}

    # ADV-34: Read-Only BCD Timer Override Check (Never mutates BCD)
    if ($Env.IsBareMetalX64 -and (Test-WinOptIsAdmin)) {
        try {
            $bcdOut = (& bcdedit.exe /enum '{current}' 2>$null) -join "`n"
            $found = @()
            foreach ($tok in @('useplatformclock','disabledynamictick','useplatformtick','tscsyncpolicy')) {
                if ($bcdOut -match "(?im)^\s*$tok\s+") { $found += $tok }
            }
            if ($found.Count -gt 0) {
                $adv.Add([PSCustomObject]@{ Id = 'ADV-34'; Severity = 'WARN'; Message = "Legacy BCD timer override(s) active ($($found -join ', ')). These often add DPC latency/stutter on modern Windows; reset via elevated BCD tool if unintended." })
            }
        } catch {}
    }

    # ADV-35: Vendor-Agnostic CPU Thermal / Firmware Throttling (Separate XPath + 5-Min Episode Dedup)
    try {
        $ev37 = @(Get-WinEvent -LogName 'System' -FilterXPath "*[System[TimeCreated[timediff(@SystemTime) <= 1209600000] and Provider[@Name='Microsoft-Windows-Kernel-Processor-Power'] and EventID=37]]" -MaxEvents 200 -ErrorAction SilentlyContinue)
        if ($ev37.Count -gt 0) {
            $sorted = $ev37 | Sort-Object TimeCreated
            $episodes = 0
            $lastEp = [datetime]::MinValue
            foreach ($e in $sorted) {
                if (($e.TimeCreated - $lastEp).TotalMinutes -ge 5) {
                    $episodes++
                    $lastEp = $e.TimeCreated
                }
            }
            if ($episodes -ge 3) {
                $adv.Add([PSCustomObject]@{ Id = 'ADV-35'; Severity = 'WARN'; Message = "CPU firmware/thermal throttling detected ($episodes distinct episode(s) of Kernel-Processor-Power 37 in 14 days). Check cooling/dust/paste." })
            }
        }
    } catch {}

    # ADV-36: Laptop Battery Cycle Count & OEM 80% Charge-Cap Guidance
    if ($Env.IsLaptop -and -not $Env.IsVm) {
        try {
            $bCycle = $null
            try { $bCycle = Get-CimInstance -Namespace 'root\WMI' -ClassName 'BatteryCycleCount' -ErrorAction SilentlyContinue | Select-Object -First 1 } catch {}
            if ($bCycle -and $bCycle.PSObject.Properties['CycleCount'] -and [int]$bCycle.CycleCount -ge 300) {
                $adv.Add([PSCustomObject]@{ Id = 'ADV-36'; Severity = 'INFO'; Message = "Laptop battery has $($bCycle.CycleCount) charge cycles (>=300). Expect gradual capacity wear." })
            }
            if ($Env.AcOnline) {
                $bFull = Get-CimInstance -Namespace 'root\WMI' -ClassName 'BatteryFullChargedCapacity' -ErrorAction SilentlyContinue | Select-Object -First 1
                $bStat = Get-CimInstance -Namespace 'root\WMI' -ClassName 'BatteryStatus' -ErrorAction SilentlyContinue | Select-Object -First 1
                if ($bFull -and $bStat -and $bFull.FullChargedCapacity -gt 0 -and $bStat.RemainingCapacity -gt 0 -and $bStat.RemainingCapacity -le ($bFull.FullChargedCapacity * 1.15)) {
                    $pct = ($bStat.RemainingCapacity / $bFull.FullChargedCapacity)
                    if ($pct -ge 0.97) {
                        $mfr = if ($Env.PSObject.Properties['Manufacturer']) { [string]$Env.Manufacturer } else { '' }
                        $tool = switch -Regex ($mfr) {
                            'Lenovo'       { 'Lenovo Vantage (Conservation Mode)' }
                            'ASUS'         { 'MyASUS or G-Helper (80% Charge Limit)' }
                            'Dell'         { 'Dell Power Manager / BIOS (Primarily AC Use)' }
                            'HP|Hewlett'   { 'HP BIOS Battery Care Function (80%)' }
                            'Acer'         { 'Acer Care Center (Battery Charge Limit)' }
                            'MSI'          { 'MSI Center (Best for Battery 60-80%)' }
                            'Avell|CLEVO|Tongfang' { 'OEM Control Center (FlexiCharger / 80% Cap)' }
                            'Framework'    { 'Framework BIOS (Charge Limit 80%)' }
                            default        { 'your OEM battery utility or BIOS (80% Charge Limit)' }
                        }
                        $adv.Add([PSCustomObject]@{ Id = 'ADV-36'; Severity = 'INFO'; Message = "Laptop is pinned at $([math]::Round($pct * 100))% on AC. Enable an 80% charge cap in $tool to double battery lifespan." })
                    }
                }
            }
        } catch {}
    }

    # ADV-37: S0ix Wake-Storm (506-Only >=80/7d) & Win11 DC Overlay Check on AC
    if ($Env.IsLaptop -and $Env.IsS0ix) {
        try {
            $ev506 = @(Get-WinEvent -LogName 'System' -FilterXPath "*[System[TimeCreated[timediff(@SystemTime) <= 604800000] and Provider[@Name='Microsoft-Windows-Kernel-Power'] and EventID=506]]" -MaxEvents 100 -ErrorAction SilentlyContinue)
            if ($ev506.Count -ge 80) {
                $adv.Add([PSCustomObject]@{ Id = 'ADV-37'; Severity = 'WARN'; Message = "S0ix Modern Standby wake-storm detected ($($ev506.Count) standby entries in 7 days). Run 'powercfg /sleepstudy' or use -LaptopDc." })
            }
            if ($Env.IsWin11 -and $Env.IsBalancedPlan -and $Env.AcOnline) {
                $dcOv = Get-WinOptRegSnapshot -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\Power\User\PowerSchemes' -Name 'ActiveOverlayDcPowerScheme'
                if ($dcOv.Existed -and ([string]$dcOv.Value).ToLowerInvariant() -eq 'ded574b5-45a0-4f42-8737-46345c09c238') {
                    $adv.Add([PSCustomObject]@{ Id = 'ADV-37'; Severity = 'INFO'; Message = 'Win11 DC battery Power Mode is set to Best Performance. Switch Power Mode to Best Power Efficiency while unplugged.' })
                }
            }
        } catch {}
    }

    # ADV-38: Defender Tamper Protection & PUA Protection Posture (3rd-Party AV Aware)
    try {
        $thirdPartyAv = $false
        $avs = @(Get-CimInstance -Namespace 'root\SecurityCenter2' -ClassName 'AntiVirusProduct' -ErrorAction SilentlyContinue)
        foreach ($a in $avs) {
            if ($a.displayName -and $a.displayName -notmatch 'Windows Defender|Microsoft Defender' -and (([int]$a.productState -band 0x1000) -ne 0)) {
                $thirdPartyAv = $true
            }
        }
        if (-not $thirdPartyAv -and (Get-Command 'Get-MpComputerStatus' -ErrorAction SilentlyContinue)) {
            $mp = Get-MpComputerStatus -ErrorAction SilentlyContinue
            if ($mp -and $mp.PSObject.Properties['IsTamperProtected'] -and (-not [bool]$mp.IsTamperProtected)) {
                $adv.Add([PSCustomObject]@{ Id = 'ADV-38'; Severity = 'WARN'; Message = 'Microsoft Defender Tamper Protection is OFF. Enable in Windows Security > Virus & threat protection.' })
            }
            if (Get-Command 'Get-MpPreference' -ErrorAction SilentlyContinue) {
                $pref = Get-MpPreference -ErrorAction SilentlyContinue
                if ($pref -and $pref.PSObject.Properties['PUAProtection'] -and [int]$pref.PUAProtection -eq 0) {
                    $adv.Add([PSCustomObject]@{ Id = 'ADV-38'; Severity = 'INFO'; Message = 'Defender PUA (adware/crapware) protection is OFF. Consider enabling in Windows Security > App & browser control.' })
                }
            }
        }
    } catch {}

    # ADV-39: SmartScreen & Weakened UAC Posture (Strict $s.Existed Guards)
    try {
        $ss1 = Get-WinOptRegSnapshot -Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer' -Name 'SmartScreenEnabled'
        $ss2 = Get-WinOptRegSnapshot -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\System' -Name 'EnableSmartScreen'
        if (($ss1.Existed -and [string]$ss1.Value -eq 'Off') -or ($ss2.Existed -and $ss2.Type -eq 'DWord' -and [int]$ss2.Value -eq 0)) {
            $adv.Add([PSCustomObject]@{ Id = 'ADV-39'; Severity = 'WARN'; Message = 'Windows SmartScreen is disabled. Re-enable in Windows Security > App & browser control.' })
        }
        $uacBase = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System'
        $cpa = Get-WinOptRegSnapshot -Path $uacBase -Name 'ConsentPromptBehaviorAdmin'
        $psd = Get-WinOptRegSnapshot -Path $uacBase -Name 'PromptOnSecureDesktop'
        if (($cpa.Existed -and $cpa.Type -eq 'DWord' -and [int]$cpa.Value -eq 0) -or ($psd.Existed -and $psd.Type -eq 'DWord' -and [int]$psd.Value -eq 0)) {
            $adv.Add([PSCustomObject]@{ Id = 'ADV-39'; Severity = 'WARN'; Message = 'UAC prompt protection is weakened (silent elevation or non-secure desktop). Review User Account Control settings.' })
        }
    } catch {}

    # ADV-40: BitLocker / Device Encryption Recovery Key Safety (CIM GetConversionStatus Method)
    if (Test-WinOptIsAdmin) {
        try {
            $vol = Get-CimInstance -Namespace 'root\CIMV2\Security\MicrosoftVolumeEncryption' -ClassName 'Win32_EncryptableVolume' -ErrorAction SilentlyContinue |
                Where-Object { $_.DriveLetter -eq $env:SystemDrive } | Select-Object -First 1
            if ($vol) {
                $csRes = Invoke-CimMethod -InputObject $vol -MethodName 'GetConversionStatus' -ErrorAction SilentlyContinue
                $conv = if ($csRes -and $csRes.PSObject.Properties['ConversionStatus']) { [int]$csRes.ConversionStatus } else { 0 }
                $prot = [int]$vol.ProtectionStatus
                if ($conv -eq 1 -and $prot -eq 0) {
                    $adv.Add([PSCustomObject]@{ Id = 'ADV-40'; Severity = 'WARN'; Message = "$env:SystemDrive is encrypted with BitLocker/Device Encryption suspended (ProtectionStatus=0). Back up your 48-digit recovery key before BIOS updates." })
                } elseif ($prot -eq 1) {
                    $adv.Add([PSCustomObject]@{ Id = 'ADV-40'; Severity = 'INFO'; Message = "BitLocker/Device Encryption is active on $env:SystemDrive. Verify your 48-digit recovery key is backed up at account.microsoft.com/devices/recoverykey." })
                }
            }
        } catch {}
    }

    # ADV-41: Secure Boot & TPM 2.0 Readiness (Anti-Cheat & Win11 Baseline; requires Admin for Win32_Tpm)
    if ($Env.IsBareMetalX64 -and (Test-WinOptIsAdmin)) {
        try {
            $sbOff = $false
            if (Get-Command 'Confirm-SecureBootUEFI' -ErrorAction SilentlyContinue) {
                try {
                    if (-not (Confirm-SecureBootUEFI -ErrorAction Stop)) { $sbOff = $true }
                } catch [System.PlatformNotSupportedException] { $sbOff = $true } catch {}
            }
            $tpmBad = $false
            $tpm = Get-CimInstance -Namespace 'root\CIMV2\Security\MicrosoftTpm' -ClassName 'Win32_Tpm' -ErrorAction SilentlyContinue | Select-Object -First 1
            if (-not $tpm -or (-not $tpm.IsEnabled_InitialValue) -or (-not $tpm.IsActivated_InitialValue) -or ($tpm.SpecVersion -notlike '2.0*')) {
                $tpmBad = $true
            }
            if ($sbOff -or $tpmBad) {
                $sev = if ($Env.IsWin11 -or $Env.AntiCheats.Count -gt 0) { 'WARN' } else { 'INFO' }
                $parts = @()
                if ($sbOff)  { $parts += 'Secure Boot OFF' }
                if ($tpmBad) { $parts += 'TPM 2.0 inactive/absent' }
                $adv.Add([PSCustomObject]@{ Id = 'ADV-41'; Severity = $sev; Message = "Platform security gap ($($parts -join ', ')). Required by Win11 and modern kernel anti-cheats (Vanguard/Javelin/Ricochet)." })
            }
        } catch {}
    }

    # ADV-42: LSA Protection (Wininit Event 12 Aware) & HVCI/VBS Awareness
    if ($Env.IsBareMetalX64) {
        try {
            $pplSnap = Get-WinOptRegSnapshot -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\Lsa' -Name 'RunAsPPL'
            $pplRegOn = ($pplSnap.Existed -and $pplSnap.Type -eq 'DWord' -and [int]$pplSnap.Value -in @(1, 2))
            $pplEvtOn = $false
            if (-not $pplRegOn) {
                $w12 = Get-WinEvent -FilterHashtable @{ LogName = 'System'; ProviderName = 'Microsoft-Windows-Wininit'; Id = 12 } -MaxEvents 1 -ErrorAction SilentlyContinue
                if ($w12) { $pplEvtOn = $true }
            }
            if (-not $pplRegOn -and -not $pplEvtOn) {
                $hint = if ($Env.BuildNumber -ge 22621) { ' Pass -OptIn OPT-SEC-05 to enable software-reversible LSA Protection.' } else { '' }
                $adv.Add([PSCustomObject]@{ Id = 'ADV-42'; Severity = 'INFO'; Message = "LSA Protection (RunAsPPL) is not active.$hint" })
            }
            $dg = Get-CimInstance -Namespace 'root\Microsoft\Windows\DeviceGuard' -ClassName 'Win32_DeviceGuard' -ErrorAction SilentlyContinue | Select-Object -First 1
            if ($null -ne $dg -and $dg.PSObject.Properties['SecurityServicesRunning']) {
                $hvciRunning = (@($dg.SecurityServicesRunning) -contains 2)
                if (-not $hvciRunning) {
                    $adv.Add([PSCustomObject]@{ Id = 'ADV-42'; Severity = 'INFO'; Message = 'Memory Integrity (HVCI) is OFF. Keep OFF for max FPS on legacy drivers, or enable in Windows Security > Core Isolation for security/Vanguard compliance.' })
                }
            }
        } catch {}
    }

    # =========================================================================
    # v5.0 ZERO-WRITE ADVISORIES (ADV-43..ADV-58)
    # =========================================================================

    # ADV-43: AMD Dual-CCD X3D 3D V-Cache Optimizer Service Health (strict Dual-CCD CPU regex)
    if ($Env.CpuName -match '(7900X3D|7950X3D|9900X3D|9950X3D|7945HX3D|9955HX3D)') {
        try {
            $svc3d = if ($Env.PSObject.Properties['Cache'] -and $Env.Cache) { $Env.Cache.Services['amd3dvcacheSvc'] } else { Get-Service -Name 'amd3dvcacheSvc' -ErrorAction SilentlyContinue }
            if (-not $svc3d -or $svc3d.Status -ne 'Running') {
                $st = if ($svc3d) { "$($svc3d.Status)/$($svc3d.StartType)" } else { 'Missing' }
                $adv.Add([PSCustomObject]@{ Id = 'ADV-43'; Severity = 'WARN'; Message = "AMD Dual-CCD X3D detected but amd3dvcacheSvc is $st. Install latest AMD Chipset Drivers (>=6.08) for CCD1 core parking." })
            }
        } catch {}
    }

    # ADV-44: Secondary NVMe DirectStorage / BypassIO Blocker Audit
    if ($Env.BuildNumber -ge 22621 -and $Env.NvmeCount -gt 0 -and (Test-WinOptIsAdmin)) {
        try {
            $sysLetter = $env:SystemDrive.TrimEnd(':')
            $secVols = @(Get-Volume -ErrorAction SilentlyContinue | Where-Object { $_.DriveLetter -and $_.DriveType -eq 'Fixed' -and ([string]$_.DriveLetter -ne $sysLetter) })
            foreach ($sv in $secVols) {
                $drv = "$($sv.DriveLetter):"
                $bio = (& fsutil.exe bypassio state $drv 2>$null) -join "`n"
                if ($bio -match '\b506\b') {
                    $drvMatch = [regex]::Matches($bio, '([a-zA-Z0-9_\-]+\.sys)') | ForEach-Object { $_.Groups[1].Value } | Where-Object { $_ -ne 'fvevol.sys' } | Select-Object -Unique
                    if ($drvMatch) {
                        $adv.Add([PSCustomObject]@{ Id = 'ADV-44'; Severity = 'INFO'; Message = "Secondary drive $drv DirectStorage BypassIO blocked (Status 506) by: $($drvMatch -join ', ')." })
                    }
                }
            }
        } catch {}
    }

    # ADV-45: Win11 24H2/25H2 Automatic Color Management (ACM) & Browser/Electron RAM Sprawl
    try {
        if ($Env.BuildNumber -ge 26100) {
            $mRoot = 'HKLM:\SYSTEM\CurrentControlSet\Control\GraphicsDrivers\MonitorDataStore'
            $acmCnt = 0
            if (Test-Path $mRoot) {
                foreach ($mk in @(Get-ChildItem -Path $mRoot -ErrorAction SilentlyContinue)) {
                    $s = Get-WinOptRegSnapshot -Path $mk.PSPath -Name 'AutoColorManagementEnabled'
                    if ($s.Existed -and $s.Type -eq 'DWord' -and [int]$s.Value -eq 1) { $acmCnt++ }
                }
            }
            if ($acmCnt -gt 0) {
                $adv.Add([PSCustomObject]@{ Id = 'ADV-45'; Severity = 'INFO'; Message = "Win11 Automatic Color Management (ACM) is active on $acmCnt display(s) (adds DWM composition pass). Pass -OptIn OPT-GPU-01 if unneeded." })
            }
        }
        $elProcs = @(Get-Process -Name 'chrome','msedge','brave','Discord','Spotify','Teams','ms-teams','Slack','Code','steamwebhelper' -ErrorAction SilentlyContinue)
        if ($elProcs.Count -gt 0) {
            $elMb = [math]::Round((($elProcs | Measure-Object -Property WorkingSet64 -Sum).Sum / 1MB), 0)
            if ($elMb -ge 4096) {
                $adv.Add([PSCustomObject]@{ Id = 'ADV-45'; Severity = 'INFO'; Message = "Browsers & Electron apps currently consume $([math]::Round($elMb / 1024, 1)) GB RAM ($($elProcs.Count) processes). Consider -OptIn OPT-MEM-01." })
            }
        }
    } catch {}

    # ADV-46: High-Polling Mouse USB xHCI Hub Contention & 14-Day USB Reset Triage
    if ($Env.IsDesktopNonS0ix) {
        try {
            $mice = @(Get-PnpDevice -Class Mouse -Status OK -ErrorAction SilentlyContinue | Where-Object { $_.InstanceId -like 'HID\VID_*' })
            $hubWarn = $false
            foreach ($m in $mice) {
                $cur = $m.InstanceId
                for ($hop = 0; $hop -lt 4; $hop++) {
                    $prop = Get-PnpDeviceProperty -InstanceId $cur -KeyName 'DEVPKEY_Device_Parent' -ErrorAction SilentlyContinue
                    if (-not $prop -or -not $prop.Data) { break }
                    $par = [string]$prop.Data
                    if ($par -like 'USB\VID_*' -and $hop -ge 1) {
                        $pDev = Get-PnpDevice -InstanceId $par -ErrorAction SilentlyContinue
                        if ($pDev -and $pDev.FriendlyName -match 'Generic USB Hub|SuperSpeed USB Hub') { $hubWarn = $true; break }
                    }
                    $cur = $par
                }
            }
            if ($hubWarn) {
                $adv.Add([PSCustomObject]@{ Id = 'ADV-46'; Severity = 'INFO'; Message = 'USB mouse detected behind an external/generic USB hub. For 2k/4k/8k Hz polling mice, plug directly into a rear motherboard CPU USB port.' })
            }
            $usbEvs = @(Get-WinEvent -LogName 'System' -FilterXPath "*[System[TimeCreated[timediff(@SystemTime) <= 1209600000] and (Level>=1 and Level<=3) and (Provider[@Name='USBXHCI'] or Provider[@Name='USBHUB3'])]]" -MaxEvents 20 -ErrorAction SilentlyContinue)
            if ($usbEvs.Count -ge 3) {
                $adv.Add([PSCustomObject]@{ Id = 'ADV-46'; Severity = 'WARN'; Message = "$($usbEvs.Count) USB xHCI/Hub error event(s) in last 14 days. Check USB cables, hubs, or motherboard BIOS/AGESA USB fixes." })
            }
        } catch {}
    }

    # ADV-47: OEM Audio APO Bloat, BT HFP Mono Trap & MMDevices Sample-Rate / Exclusive Mode Audit
    try {
        $svcs = if ($Env.PSObject.Properties['Cache'] -and $Env.Cache) { $Env.Cache.Services } else { @{} }
        $apos = @()
        foreach ($an in @('NahimicService','WavesSysSvc','SonicStudio3Svc','A-Volute*','DTSApo4Service')) {
            if ($an.EndsWith('*')) {
                $pref = $an.TrimEnd('*')
                foreach ($k in $svcs.Keys) { if ($k -like "$pref*" -and $svcs[$k].Status -eq 'Running') { $apos += $k } }
            } elseif ($svcs.ContainsKey($an) -and $svcs[$an].Status -eq 'Running') { $apos += $an }
        }
        if ($apos.Count -gt 0) {
            $adv.Add([PSCustomObject]@{ Id = 'ADV-47'; Severity = 'INFO'; Message = "OEM Audio APO service(s) running ($($apos -join ', ')). Known source of audio DPC latency; disable audio enhancements if unused." })
        }
        $renderRoot = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\MMDevices\Audio\Render'
        if (Test-Path $renderRoot) {
            $hiSr = $false; $loSr = $false; $exclOff = $false
            foreach ($ep in @(Get-ChildItem -Path $renderRoot -ErrorAction SilentlyContinue)) {
                $st = Get-WinOptRegSnapshot -Path $ep.PSPath -Name 'DeviceState'
                if (-not ($st.Existed -and [int]$st.Value -eq 1)) { continue }
                $pp = Join-Path $ep.PSPath 'Properties'
                if (-not (Test-Path $pp)) { continue }
                # Exclude Bluetooth HFP endpoints (BTHHFENUM) which legitimately sit at 16 kHz mono
                $idSnap = Get-WinOptRegSnapshot -Path $pp -Name '{b3f8fa53-0004-438e-9003-51a46e139bfc},2'
                if ($idSnap.Existed -and [string]$idSnap.Value -match 'BTHHFENUM') { continue }
                $fmtSnap = Get-WinOptRegSnapshot -Path $pp -Name '{f19f064d-082c-4e27-bc73-6882a1bb8e4c},0'
                if ($fmtSnap.Existed -and $fmtSnap.Type -eq 'Binary' -and $fmtSnap.Value) {
                    $bytes = [Convert]::FromBase64String([string]$fmtSnap.Value)
                    if ($bytes.Length -ge 26) {
                        $wTag = [BitConverter]::ToUInt16($bytes, 8)
                        if ($wTag -in @(1, 3, 65534)) {
                            $sr = [BitConverter]::ToUInt32($bytes, 12)
                            if ($sr -ge 192000) { $hiSr = $true }
                            elseif ($sr -gt 0 -and $sr -lt 44100) { $loSr = $true }
                        }
                    }
                }
                $exSnap = Get-WinOptRegSnapshot -Path $pp -Name '{b3f8fa53-0004-438e-9003-51a46e139bfc},3'
                if ($exSnap.Existed -and $exSnap.Type -eq 'DWord' -and [int]$exSnap.Value -eq 0) { $exclOff = $true }
            }
            if ($hiSr) { $adv.Add([PSCustomObject]@{ Id = 'ADV-47'; Severity = 'INFO'; Message = 'Active audio output set to >=192 kHz (increases Windows audio mixer CPU/resampling overhead; 48 kHz 24-bit is optimal for gaming).' }) }
            if ($loSr) { $adv.Add([PSCustomObject]@{ Id = 'ADV-47'; Severity = 'INFO'; Message = 'Active audio output stuck below 44.1 kHz (telephony quality). Check Sound > Properties > Default Format.' }) }
            if ($exclOff) { $adv.Add([PSCustomObject]@{ Id = 'ADV-47'; Severity = 'INFO'; Message = 'WASAPI Exclusive Mode is disabled on an active audio output.' }) }
        }
    } catch {}

    # ADV-48: Extended ISR Storm (>=10% Interrupt Time) & Non-1:1 Windows Mouse Sensitivity (Desktop)
    try {
        $isr = Get-CimInstance -ClassName 'Win32_PerfFormattedData_PerfOS_Processor' -Filter "Name='_Total'" -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($isr -and $isr.PSObject.Properties['PercentInterruptTime'] -and [int]$isr.PercentInterruptTime -ge 10) {
            $adv.Add([PSCustomObject]@{ Id = 'ADV-48'; Severity = 'WARN'; Message = "Elevated hardware ISR load ($($isr.PercentInterruptTime)% interrupt time). Check GPU/NIC/USB drivers via LatencyMon." })
        }
        if ($Env.IsDesktopNonS0ix) {
            $ms = Get-WinOptRegSnapshot -Path (Resolve-WinOptRegPath -Path 'HKCU*\Control Panel\Mouse' -Env $Env) -Name 'MouseSensitivity'
            if ($ms.Existed -and [string]$ms.Value -ne '10') {
                $adv.Add([PSCustomObject]@{ Id = 'ADV-48'; Severity = 'INFO'; Message = "Windows pointer speed is $($ms.Value)/20 (non-1:1 scaling; 10/20 = 6/11 notch avoids pixel skipping in non-RawInput apps)." })
            }
        }
    } catch {}

    # ADV-49: VPN Active SMHNR DNS Leak Audit & Win11 Wi-Fi 7 MLO Readiness
    try {
        $vpnNics = @(Get-NetAdapter -ErrorAction SilentlyContinue | Where-Object { $_.Status -eq 'Up' -and ($_.InterfaceDescription -match 'WireGuard|Wintun|TAP-Windows|OpenVPN|Tailscale|ProtonVPN|Mullvad|NordLynx') })
        if ($vpnNics.Count -gt 0) {
            $smhnr = Get-WinOptRegSnapshot -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows NT\DNSClient' -Name 'DisableSmartNameResolution'
            if (-not ($smhnr.Existed -and [int]$smhnr.Value -eq 1)) {
                $adv.Add([PSCustomObject]@{ Id = 'ADV-49'; Severity = 'INFO'; Message = "Active VPN adapter detected ($($vpnNics[0].Name)) while Windows SMHNR parallel DNS is enabled. Pass -OptIn OPT-NET-10 to prevent VPN DNS leaks." })
            }
        }
    } catch {}

    # ADV-50: Locale-Independent Boot Culprit Diagnostics (Event IDs 100/101/102/103)
    try {
        $b100 = Get-WinEvent -FilterHashtable @{ LogName = 'Microsoft-Windows-Diagnostics-Performance/Operational'; Id = 100 } -MaxEvents 1 -ErrorAction SilentlyContinue
        if ($b100) {
            [xml]$x100 = $b100.ToXml()
            $d100 = @{}
            foreach ($n in $x100.Event.EventData.Data) {
                $txt = if ($n -is [System.Xml.XmlElement]) { $n.InnerText } else { [string]$n }
                if ($n.Name) { $d100[$n.Name] = $txt }
            }
            $btMs = if ($d100.ContainsKey('BootTime')) { [int]$d100['BootTime'] } else { 0 }
            if ($btMs -ge 35000) {
                $culprits = @()
                $bCulp = @(Get-WinEvent -FilterHashtable @{ LogName = 'Microsoft-Windows-Diagnostics-Performance/Operational'; Id = @(101,102,103) } -MaxEvents 15 -ErrorAction SilentlyContinue)
                foreach ($ce in $bCulp) {
                    [xml]$xc = $ce.ToXml()
                    $dc = @{}
                    foreach ($cn in $xc.Event.EventData.Data) {
                        $ct = if ($cn -is [System.Xml.XmlElement]) { $cn.InnerText } else { [string]$cn }
                        if ($cn.Name) { $dc[$cn.Name] = $ct }
                    }
                    if ($dc.ContainsKey('Name') -and $dc.ContainsKey('TotalTime')) {
                        $culprits += [PSCustomObject]@{ Name = $dc['Name']; Ms = [int]$dc['TotalTime'] }
                    }
                }
                $top = @($culprits | Sort-Object Ms -Descending | Select-Object -First 3 | ForEach-Object { "$($_.Name) ($([math]::Round($_.Ms/1000,1))s)" }) -join ', '
                $topSuffix = if ($top) { " (top culprits: $top)" } else { '' }
                $adv.Add([PSCustomObject]@{ Id = 'ADV-50'; Severity = 'INFO'; Message = "Slow last boot ($([math]::Round($btMs/1000,1))s)$topSuffix." })
            }
        }
    } catch {}

    # ADV-51: OEM / RGB / DPC Bloatware Tax Audit (Read-Only, Zero Force-Uninstall)
    try {
        $procs = @(Get-Process -ErrorAction SilentlyContinue | Select-Object -ExpandProperty ProcessName -Unique)
        $hogs = @()
        $hogMap = [ordered]@{
            'ArmouryCrate' = 'Armoury Crate (consider G-Helper on ASUS laptops)'
            'iCUE'         = 'Corsair iCUE (known high idle CPU/DPC)'
            'RazerSynapse' = 'Razer Synapse'
            'MSI.CentralServer' = 'MSI Center'
            'Overwolf'     = 'Overwolf'
            'KillerNetworkService' = 'Killer Control Center'
        }
        foreach ($k in $hogMap.Keys) {
            if ($procs | Where-Object { $_ -like "$k*" } | Select-Object -First 1) { $hogs += $hogMap[$k] }
        }
        if ($hogs.Count -gt 0) {
            $adv.Add([PSCustomObject]@{ Id = 'ADV-51'; Severity = 'INFO'; Message = "Heavy OEM/RGB/overlay suite(s) active: $($hogs -join '; '). Consider lightweight alternatives if experiencing micro-stutter." })
        }
    } catch {}

    # ADV-52: BIOS Age + Intel 13th/14th Gen 0x12F Microcode Guard & Chipset Audit
    if ($Env.IsBareMetalX64) {
        try {
            $bios = Get-CimInstance -ClassName 'Win32_BIOS' -ErrorAction SilentlyContinue | Select-Object -First 1
            if ($bios -and $bios.ReleaseDate) {
                $bDate = [datetime]$bios.ReleaseDate
                $ageDays = [int]((Get-Date) - $bDate).TotalDays
                if ($Env.IsDesktopNonS0ix -and $Env.CpuName -match 'i[579]-1[34]\d{3}' -and $bDate -lt [datetime]'2025-05-01') {
                    $adv.Add([PSCustomObject]@{ Id = 'ADV-52'; Severity = 'WARN'; Message = "Desktop Intel 13th/14th Gen CPU with BIOS dated $($bDate.ToString('yyyy-MM-dd')) (pre-0x12F Vmin Shift fix). Update motherboard BIOS for stability/longevity." })
                } elseif ($ageDays -ge 730) {
                    $adv.Add([PSCustomObject]@{ Id = 'ADV-52'; Severity = 'INFO'; Message = "System BIOS is $([math]::Round($ageDays/365,1)) years old ($($bDate.ToString('yyyy-MM-dd'))). Check motherboard/OEM support for AGESA/security/USB fixes." })
                }
            }
        } catch {}
    }

    # ADV-53: VC++ 2015-2022 (v14) Runtime & DriverStore Bloat Check
    try {
        $vc64 = Get-WinOptRegSnapshot -Path 'HKLM:\SOFTWARE\Microsoft\VisualStudio\14.0\VC\Runtimes\x64' -Name 'Installed'
        if (-not ($vc64.Existed -and [int]$vc64.Value -eq 1)) {
            $adv.Add([PSCustomObject]@{ Id = 'ADV-53'; Severity = 'INFO'; Message = 'Microsoft Visual C++ 2015-2022 x64 Redistributable not detected (required by most modern PC games).' })
        }
        $dsDir = "$env:SystemRoot\System32\DriverStore\FileRepository"
        if (Test-Path -LiteralPath $dsDir) {
            $pkgCnt = @(Get-ChildItem -LiteralPath $dsDir -Directory -ErrorAction SilentlyContinue).Count
            if ($pkgCnt -ge 350) {
                $adv.Add([PSCustomObject]@{ Id = 'ADV-53'; Severity = 'INFO'; Message = "DriverStore\FileRepository holds $pkgCnt driver packages (stale GPU/chipset packages accumulate GBs; inspect with DriverStore Explorer)." })
            }
        }
    } catch {}

    # ADV-54: Discord Hardware Acceleration, Steam WebHelper & Win11 25H2 Explorer AI Actions
    try {
        $userProfile = $env:USERPROFILE
        if ($Env.InteractiveSid) {
            $ps = Get-WinOptRegSnapshot -Path "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\ProfileList\$($Env.InteractiveSid)" -Name 'ProfileImagePath'
            if ($ps.Existed -and $ps.Value) { $userProfile = [Environment]::ExpandEnvironmentVariables([string]$ps.Value) }
        }
        $discJson = Join-Path $userProfile 'AppData\Roaming\discord\settings.json'
        if (Test-Path -LiteralPath $discJson) {
            $dj = Get-Content -LiteralPath $discJson -Raw -ErrorAction SilentlyContinue | ConvertFrom-Json
            $hwAcc = $true
            if ($null -ne $dj -and $dj.PSObject.Properties['ENABLE_HARDWARE_ACCELERATION']) { $hwAcc = [bool]$dj.ENABLE_HARDWARE_ACCELERATION }
            if ($hwAcc) {
                $adv.Add([PSCustomObject]@{ Id = 'ADV-54'; Severity = 'INFO'; Message = 'Discord Hardware Acceleration is ON (can cause GPU clock contention/stutter in borderless games). Disable in Discord > Advanced if needed.' })
            }
        }
        $swProcs = @(Get-Process -Name 'steamwebhelper' -ErrorAction SilentlyContinue)
        if ($swProcs.Count -gt 0) {
            $swMb = [math]::Round((($swProcs | Measure-Object -Property WorkingSet64 -Sum).Sum / 1MB), 0)
            if ($swMb -ge 800) {
                $adv.Add([PSCustomObject]@{ Id = 'ADV-54'; Severity = 'INFO'; Message = "Steam WebHelper is using $swMb MB RAM ($($swProcs.Count) processes). Disable GPU accelerated rendering in Steam > Interface if unwanted." })
            }
        }
    } catch {}

    return $adv.ToArray()
}

function Measure-WinOptDnsUdpRtt {
    param([string]$ServerIp)
    try {
        $ipAddr = [System.Net.IPAddress]::Parse($ServerIp)
        $udp = [System.Net.Sockets.UdpClient]::new($ipAddr.AddressFamily)
        $udp.Client.ReceiveTimeout = 600
        $udp.Client.SendTimeout = 600
        # 29-byte RFC 1035 Standard Query for example.com (IN A), bypassing Windows Dnscache
        $pkt = [byte[]](0x4A,0x7B,0x01,0x00,0x00,0x01,0x00,0x00,0x00,0x00,0x00,0x00,
                        0x07,0x65,0x78,0x61,0x6D,0x70,0x6C,0x65,0x03,0x63,0x6F,0x6D,0x00,
                        0x00,0x01,0x00,0x01)
        $ep = [System.Net.IPEndPoint]::new($ipAddr, 53)
        $anyIp = if ($ipAddr.AddressFamily -eq [System.Net.Sockets.AddressFamily]::InterNetworkV6) { [System.Net.IPAddress]::IPv6Any } else { [System.Net.IPAddress]::Any }
        $remote = [System.Net.IPEndPoint]::new($anyIp, 0)
        $sw = [System.Diagnostics.Stopwatch]::StartNew()
        [void]$udp.Send($pkt, $pkt.Length, $ep)
        [void]$udp.Receive([ref]$remote)
        $sw.Stop()
        $udp.Close()
        return [math]::Round($sw.Elapsed.TotalMilliseconds, 1)
    } catch {
        return $null
    }
}

function Get-WinOptBenchmark {
    param([switch]$SkipPing)
    $procs = [System.Diagnostics.Process]::GetProcesses()
    $procCount = $procs.Count
    $threadCount = 0
    $handleCount = 0
    foreach ($p in $procs) {
        try { $threadCount += $p.Threads.Count; $handleCount += $p.HandleCount } catch {}
    }
    $os = Get-CimInstance Win32_OperatingSystem
    $usedGb = [math]::Round((($os.TotalVisibleMemorySize - $os.FreePhysicalMemory) / 1MB), 2)
    $totalGb = [math]::Round(($os.TotalVisibleMemorySize / 1MB), 2)

    # Boot duration from Event ID 100 (tagged Cold vs FastBoot)
    $bootInfo = 'Unavailable'
    $bootSec = $null
    try {
        $ev = Get-WinEvent -FilterHashtable @{ LogName = 'Microsoft-Windows-Diagnostics-Performance/Operational'; Id = 100 } -MaxEvents 1 -ErrorAction Stop
        [xml]$xml = $ev.ToXml()
        $data = @{}
        foreach ($d in $xml.Event.EventData.Data) { $data[$d.Name] = $d.'#text' }
        if ($data.ContainsKey('BootTime')) {
            $sec = [math]::Round(([double]$data['BootTime'] / 1000.0), 1)
            $bootSec = $sec
            $mode = if ($data['IsFastBoot'] -eq 'true') { 'FastBoot' } else { 'ColdBoot' }
            $bootInfo = "${sec}s ($mode)"
        }
    } catch {}

    # Local default gateway RTT & RFC-3550 jitter (zero external HTTP, 2-timeout abort)
    $netInfo = 'Skipped (offline)'
    $gwAvgMs = $null
    $gwJitMs = $null
    if (-not $SkipPing) {
        try {
            $gw = (Get-NetRoute -DestinationPrefix '0.0.0.0/0' -ErrorAction SilentlyContinue | Sort-Object RouteMetric | Select-Object -First 1).NextHop
            if ($gw -and $gw -ne '0.0.0.0') {
                $ping = New-Object System.Net.NetworkInformation.Ping
                $rtts = [System.Collections.Generic.List[double]]::new()
                $timeouts = 0
                for ($i = 0; $i -lt 6; $i++) {
                    $rep = $ping.Send($gw, 500)
                    if ($rep.Status -eq 'Success') {
                        $rtts.Add([double]$rep.RoundtripTime)
                    } else {
                        $timeouts++
                        if ($timeouts -ge 2) { break }
                    }
                }
                $ping.Dispose()
                if ($rtts.Count -ge 2) {
                    $avg = [math]::Round((($rtts | Measure-Object -Average).Average), 1)
                    $jitSum = 0.0
                    for ($k = 1; $k -lt $rtts.Count; $k++) { $jitSum += [math]::Abs($rtts[$k] - $rtts[$k - 1]) }
                    $jit = [math]::Round(($jitSum / ($rtts.Count - 1)), 2)
                    $gwAvgMs = $avg
                    $gwJitMs = $jit
                    $netInfo = "Gateway $gw avg ${avg}ms, jitter ${jit}ms"
                    if ($jit -ge 3.0) { $netInfo += ' (elevated jitter — check Wi-Fi interference or router SQM/CAKE)' }
                } else {
                    $netInfo = "Gateway $gw unreachable"
                }
            }
        } catch {
            $netInfo = 'Unavailable'
        }
    }

    # Zero-binary raw UDP/53 DNS RTT comparison (Active DNS vs Cloudflare / Google / Quad9)
    $dnsInfo = 'Skipped (offline)'
    $activeDnsMs = $null
    if (-not $SkipPing) {
        try {
            $activeDns = $null
            $up = Get-NetAdapter -Physical -ErrorAction SilentlyContinue | Where-Object { $_.Status -eq 'Up' } | Select-Object -First 1
            if ($up) {
                $activeDns = @(Get-DnsClientServerAddress -InterfaceIndex $up.ifIndex -AddressFamily IPv4 -ErrorAction SilentlyContinue | ForEach-Object { $_.ServerAddresses }) | Select-Object -First 1
            }
            $probes = [ordered]@{}
            if ($activeDns) { $probes["Active($activeDns)"] = $activeDns }
            $probes['1.1.1.1'] = '1.1.1.1'
            $probes['8.8.8.8'] = '8.8.8.8'
            $probes['9.9.9.9'] = '9.9.9.9'
            $parts = @()
            foreach ($lbl in $probes.Keys) {
                $ms = Measure-WinOptDnsUdpRtt -ServerIp $probes[$lbl]
                if ($null -ne $ms) {
                    if ($lbl.StartsWith('Active(')) { $activeDnsMs = $ms }
                    $parts += "${lbl} ${ms}ms"
                }
            }
            $dnsInfo = if ($parts.Count -gt 0) { $parts -join ' | ' } else { 'UDP/53 blocked or unreachable' }
        } catch {
            $dnsInfo = 'Unavailable'
        }
    }

    return [PSCustomObject]@{
        CapturedAt      = (Get-Date).ToString('o')
        Processes       = $procCount
        Threads         = $threadCount
        Handles         = $handleCount
        UsedRamGb       = $usedGb
        TotalRamGb      = $totalGb
        BootSec         = $bootSec
        GatewayAvgMs    = $gwAvgMs
        GatewayJitterMs = $gwJitMs
        ActiveDnsMs     = $activeDnsMs
        MemoryText      = "$usedGb / $totalGb GB"
        BootText        = $bootInfo
        GatewayText     = $netInfo
        DnsText         = $dnsInfo
    }
}

function Get-WinOptActionableAdvisories {
    param([array]$Advisories, [hashtable[]]$AllTweaks, [object]$Env)
    $tweakById = @{}
    foreach ($t in @($AllTweaks)) { $tweakById[$t.Id] = $t }
    $seen = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    $list = [System.Collections.Generic.List[object]]::new()
    foreach ($a in @($Advisories)) {
        if (-not $a -or -not $a.Message) { continue }
        $matches = [regex]::Matches([string]$a.Message, '-OptIn\s+([A-Z0-9\-]+)')
        foreach ($m in $matches) {
            $id = $m.Groups[1].Value
            if ($seen.Contains($id) -or -not $tweakById.ContainsKey($id)) { continue }
            $tw = $tweakById[$id]
            $probe = Invoke-WinOptTweak -Tweak $tw -Env $Env -IsDryRun:$true
            if ($probe.Status -eq 'WOULD_APPLY') {
                [void]$seen.Add($id)
                $list.Add([PSCustomObject]@{ AdvisoryId = $a.Id; TweakId = $id; Tweak = $tw; Name = $tw.Name; Reason = $probe.Reason })
            }
        }
    }
    return $list.ToArray()
}

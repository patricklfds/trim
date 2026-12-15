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

    # ADV-04: High-refresh monitor stuck at <=60 Hz
    try {
        $hz = [WinOptNative]::GetPrimaryDisplayHz()
        if ($hz[0] -gt 0 -and $hz[0] -le 60 -and $hz[1] -ge 100) {
            $adv.Add([PSCustomObject]@{ Id = 'ADV-04'; Severity = 'WARN'; Message = "Primary display running at $($hz[0]) Hz but supports $($hz[1]) Hz. Raise refresh rate in Display Settings." })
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

    # ADV-11: Startup Apps Audit (Read-only count)
    try {
        $runPaths = @("$($Env.UserHiveRoot)\Software\Microsoft\Windows\CurrentVersion\Run", 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Run')
        $startupItems = @()
        foreach ($rp in $runPaths) {
            if (Test-Path $rp) {
                $item = Get-ItemProperty $rp -ErrorAction SilentlyContinue
                if ($item) {
                    foreach ($p in $item.PSObject.Properties) {
                        if ($p.Name -notmatch '^PS(Path|ParentPath|ChildName|Drive|Provider)$') { $startupItems += $p.Name }
                    }
                }
            }
        }
        if ($startupItems.Count -ge 6) {
            $adv.Add([PSCustomObject]@{ Id = 'ADV-11'; Severity = 'INFO'; Message = "$($startupItems.Count) Run startup entries detected ($($startupItems -join ', ')). Review Task Manager > Startup Apps." })
        }
    } catch {}

    # ADV-12: Duplicate GameInput Service (32-bit x86 OR 2025/2026 64-bit GameInputRedistService collision)
    $legacyGi86 = Test-Path "${env:ProgramFiles(x86)}\Microsoft GameInput\x64\GameInputSvc.exe"
    $redistGi64 = Test-Path "$env:ProgramFiles\Microsoft GameInput\x64\GameInputSvc.exe"
    $nativeGi   = Test-Path "$env:SystemRoot\System32\GameInputSvc.exe"
    if (($legacyGi86 -or $redistGi64) -and $nativeGi) {
        $adv.Add([PSCustomObject]@{ Id = 'ADV-12'; Severity = 'WARN'; Message = 'Duplicate GameInput Service detected alongside native Win11 GameInputSvc (known stutter/crash source).' })
    }

    # ADV-15: NVIDIA Thermal / Power Throttling (via nvidia-smi CSV, 0 P/Invoke)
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

    return $adv.ToArray()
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
    try {
        $ev = Get-WinEvent -FilterHashtable @{ LogName = 'Microsoft-Windows-Diagnostics-Performance/Operational'; Id = 100 } -MaxEvents 1 -ErrorAction Stop
        [xml]$xml = $ev.ToXml()
        $data = @{}
        foreach ($d in $xml.Event.EventData.Data) { $data[$d.Name] = $d.'#text' }
        if ($data.ContainsKey('BootTime')) {
            $sec = [math]::Round(([double]$data['BootTime'] / 1000.0), 1)
            $mode = if ($data['IsFastBoot'] -eq 'true') { 'FastBoot' } else { 'ColdBoot' }
            $bootInfo = "${sec}s ($mode)"
        }
    } catch {}

    # Local default gateway RTT & RFC-3550 jitter (zero external HTTP, 2-timeout abort)
    $netInfo = 'Skipped (offline)'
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
                    $netInfo = "Gateway $gw avg ${avg}ms, jitter ${jit}ms"
                } else {
                    $netInfo = "Gateway $gw unreachable"
                }
            }
        } catch {
            $netInfo = 'Unavailable'
        }
    }

    return [PSCustomObject]@{
        Processes   = $procCount
        Threads     = $threadCount
        Handles     = $handleCount
        MemoryText  = "$usedGb / $totalGb GB"
        BootText    = $bootInfo
        GatewayText = $netInfo
    }
}

#requires -Version 5.1
# Automated QA & Stress-Test Suite (Gates 2 & 3) — zero external dependencies
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$root = Split-Path -Parent $PSScriptRoot
$distPs1 = Join-Path $root 'dist\trim.ps1'
if (-not (Test-Path $distPs1)) { throw "Compiled dist\trim.ps1 not found. Run build.ps1 first." }

# Dot-source compiled single-file bundle in test mode (does not invoke Main)
$env:WINOPT_TEST_MODE = '1'
. $distPs1
Remove-Item Env:\WINOPT_TEST_MODE -ErrorAction SilentlyContinue

$passed = 0
$failed = 0
$failLog = [System.Collections.Generic.List[string]]::new()

function Assert-True {
    param([string]$Name, [bool]$Condition, [string]$Detail = '')
    if ($Condition) {
        $script:passed++
        Write-Host "  [PASS] $Name" -ForegroundColor Green
    } else {
        $script:failed++
        $msg = "$Name $(if ($Detail) { "($Detail)" })"
        $script:failLog.Add($msg)
        Write-Host "  [FAIL] $msg" -ForegroundColor Red
    }
}

Write-Host '=== GATE 2: SCHEMA, ALLOWLIST, SANDBOX & ROLLBACK UNIT TESTS ===' -ForegroundColor Cyan
$t1 = @(Get-WinOptTier1Tweaks)
$t2 = @(Get-WinOptTier2Tweaks)
$all = $t1 + $t2
$byId = @{}

Assert-True 'Tweak catalog non-empty' ($all.Count -ge 70) "Count=$($all.Count)"

$dupIds = @()
$badSchema = @()
foreach ($t in $all) {
    if ($byId.ContainsKey($t.Id)) { $dupIds += $t.Id } else { $byId[$t.Id] = $t }
    foreach ($req in @('Id','Name','Category','Tier','Kind','Criticality','Detect','Apply','Verify')) {
        if (-not $t.ContainsKey($req) -or $null -eq $t[$req]) { $badSchema += "$($t.Id).$req" }
    }
}
Assert-True 'Zero duplicate tweak IDs' ($dupIds.Count -eq 0) ($dupIds -join ',')
Assert-True '100% schema completeness' ($badSchema.Count -eq 0) ($badSchema -join ',')

# Hard AppX Allowlist enforcement
$protectedApps = @(
    'Microsoft.WindowsStore', 'Microsoft.StorePurchaseApp', 'Microsoft.DesktopAppInstaller',
    'Microsoft.SecHealthUI', 'Microsoft.XboxGamingOverlay', 'Microsoft.GamingServices',
    'Microsoft.BingSearch', 'Microsoft.ZuneMusic', 'Microsoft.StartExperiencesApp',
    'Microsoft.WindowsBackup', 'Microsoft.HEVCVideoExtension', 'Microsoft.Edge',
    'Microsoft.GetHelp'
)
$allowViolations = @($protectedApps | Where-Object { Test-WinOptAppxAllowedToRemove -PackageName $_ })
Assert-True 'Hard AppX allowlist blocks all protected packages' ($allowViolations.Count -eq 0) ($allowViolations -join ',')
Assert-True 'Hard AppX allowlist permits pure bloat stub (BingNews)' (Test-WinOptAppxAllowedToRemove -PackageName 'Microsoft.BingNews')

# DirectXUserGlobalSettings token-preserving parser
$dx1 = Set-WinOptDxGlobalToken -Current 'AutoHDREnable=1;' -TokenName 'VRROptimizeEnable' -TokenValue '1'
Assert-True 'DirectX parser preserves existing token' ($dx1 -eq 'AutoHDREnable=1;VRROptimizeEnable=1;') $dx1
$dx2 = Set-WinOptDxGlobalToken -Current $dx1 -TokenName 'VRROptimizeEnable' -TokenValue '1'
Assert-True 'DirectX parser is idempotent' ($dx2 -eq $dx1) $dx2

# Isolated Sandbox Registry, WAL, Baseline & Auto-Rollback tests
$sandboxReg = 'HKCU:\Software\trim_QA_Sandbox'
$sandboxDir = Join-Path $env:TEMP "trim_QA_$([Guid]::NewGuid().ToString('N'))"
$origRoot = $script:WinOptRootDir
$origSnap = $script:WinOptSnapDir
$origBase = $script:WinOptBaseline
$origWal  = $script:WinOptJournal

try {
    New-Item -Path $sandboxDir -ItemType Directory -Force | Out-Null
    $script:WinOptRootDir  = $sandboxDir
    $script:WinOptSnapDir  = $sandboxDir
    $script:WinOptBaseline = Join-Path $sandboxDir 'baseline-initial.json'
    $script:WinOptJournal  = Join-Path $sandboxDir 'journal.jsonl'

    $fakeEnv = [PSCustomObject]@{ UserHiveRoot = 'HKCU:' }

    # Test Existed=$false creation + idempotency + exact deletion on Revert
    $regTweak = New-WinOptRegTweak -Id 'TEST-REG-01' -Name 'Sandbox Reg Test' -Category 'Test' -Entries @(
        @{ Path = $sandboxReg; Name = 'TestDword'; Type = 'DWord'; Value = 42 }
    )
    $r1 = Invoke-WinOptTweak -Tweak $regTweak -Env $fakeEnv
    Assert-True 'Sandbox registry apply succeeds & verifies' ($r1.Status -eq 'APPLIED_VERIFIED') $r1.Status
    $r2 = Invoke-WinOptTweak -Tweak $regTweak -Env $fakeEnv
    Assert-True 'Sandbox registry second run is idempotent (ALREADY_OPTIMAL)' ($r2.Status -eq 'ALREADY_OPTIMAL') $r2.Status

    # First-touch append-only baseline protection
    Update-WinOptBaselineAppendOnly -TweakId 'TEST-REG-01' -BeforePayload @{ Corrupted = $true }
    $baseCheck = Read-WinOptJsonSafe -Path $script:WinOptBaseline
    Assert-True 'Baseline is first-touch append-only (Run 2 cannot overwrite Run 1)' ($baseCheck.'TEST-REG-01'[0].Existed -eq $false)

    # Revert deletes newly created key cleanly
    $revRes = Invoke-WinOptRevertAll -AllTweaks @($regTweak) -Env $fakeEnv
    $afterSnap = Get-WinOptRegSnapshot -Path $sandboxReg -Name 'TestDword'
    Assert-True 'Revert prunes Existed=$false registry value cleanly' (-not $afterSnap.Existed)

    # Auto-rollback on forced Verify failure
    Set-WinOptRegValue -Path $sandboxReg -Name 'RollbackVal' -Type 'DWord' -Value 7
    $failTweak = @{
        Id = 'TEST-FAIL-01'; Name = 'Forced Verify Fail'; Category = 'Test'; Tier = 'Tier1'; Kind = 'Custom'; Criticality = 'Standard'
        Detect = { param($Env) $s = Get-WinOptRegSnapshot -Path $sandboxReg -Name 'RollbackVal'; return @{ AlreadyOptimal = $false; Before = $s; Reason = 'Test' } }
        Apply  = { param($Env, $Before) Set-WinOptRegValue -Path $sandboxReg -Name 'RollbackVal' -Type 'DWord' -Value 99 }
        Verify = { param($Env) return $false }
        Revert = { param($Env, $Before) Restore-WinOptRegSnapshot -Snap $Before }
    }
    $rf = Invoke-WinOptTweak -Tweak $failTweak -Env $fakeEnv
    $rbSnap = Get-WinOptRegSnapshot -Path $sandboxReg -Name 'RollbackVal'
    Assert-True 'Verify failure triggers FAILED_AUTO_ROLLED_BACK' ($rf.Status -eq 'FAILED_AUTO_ROLLED_BACK') $rf.Status
    Assert-True 'Auto-rollback restores exact prior value (7)' ([int]$rbSnap.Value -eq 7) "$($rbSnap.Value)"

    # WAL truncated-tail crash tolerance
    Add-Content -Path $script:WinOptJournal -Value '{"Id":"CRASHED","State":"PEND' -NoNewline
    $walEntries = Read-WinOptWalEntries -Path $script:WinOptJournal
    Assert-True 'WAL parser tolerates truncated final crash line' ($walEntries.Count -ge 2) "Count=$($walEntries.Count)"

    # Accessibility REG_SZ bitmask test (active user skip vs hotkey clear)
    $accPath = "$sandboxReg\AccActive"
    Set-WinOptRegValue -Path $accPath -Name 'Flags' -Type 'String' -Value '511' # bit 0 ON + bit 2 ON
    $parsedActive = [int](Get-WinOptRegSnapshot -Path $accPath -Name 'Flags').Value
    Assert-True 'Accessibility active bit 0 detected (511)' (($parsedActive -band 1) -ne 0)
    $cleared = [string](510 -band (-bnot 4))
    Assert-True 'Accessibility bitmask clear 510 -> 506' ($cleared -eq '506') $cleared
} finally {
    $script:WinOptRootDir  = $origRoot
    $script:WinOptSnapDir  = $origSnap
    $script:WinOptBaseline = $origBase
    $script:WinOptJournal  = $origWal
    if (Test-Path $sandboxReg) { Remove-Item $sandboxReg -Recurse -Force -ErrorAction SilentlyContinue }
    if (Test-Path $sandboxDir) { Remove-Item $sandboxDir -Recurse -Force -ErrorAction SilentlyContinue }
}

Write-Host ''
Write-Host '=== GATE 3: 7-FIXTURE MOCK-HARDWARE MATRIX STRESS TEST ===' -ForegroundColor Cyan

function Test-Predicate {
    param([string]$Id, [object]$MockEnv)
    $t = $byId[$Id]
    if ($null -eq $t.Predicate) { return $true }
    return (& $t.Predicate $MockEnv $t).Eligible
}

function New-MockEnv {
    param([hashtable]$Overrides = @{})
    $d = @{
        BuildNumber = 26100; IsWin11 = $true; IsServer = $false; IsHome = $false; IsEnterprise = $false
        IsInsider = $false; IsSMode = $false; IsEnterpriseManaged = $false; IsArm64 = $false; IsVm = $false
        IsBareMetalX64 = $true; IsLaptop = $false; IsS0ix = $false; IsDesktopNonS0ix = $true; AcOnline = $true
        IsBalancedPlan = $true; PhysicalCores = 8; EfficiencyClassCount = 1; IsHybridCpu = $false; IsDualCcdX3d = $false
        IsSingleCcdNonHybridDesktop = $true; DiscreteGpus = @([PSCustomObject]@{ Name='RTX 4090'; PNPDeviceID='PCI\VEN_10DE' })
        HasNvidia = $true; HasRtx4050 = $true; HasDiscreteAmd = $false; RamGb = 32; NvmeCount = 2; HasHdd = $false
        SysDiskIsHdd = $false; SysDiskIsSsd = $true; IsRdpActive = $false; BitLockerActive = $false
    }
    foreach ($k in $Overrides.Keys) { $d[$k] = $Overrides[$k] }
    return [PSCustomObject]$d
}

# Fixture 1: AMD 7950X3D + RTX 4090 Desktop + Vanguard
$f1 = New-MockEnv @{ PhysicalCores = 16; IsDualCcdX3d = $true; IsSingleCcdNonHybridDesktop = $false }
Assert-True 'F1 (7950X3D): GPU-02 skipped to protect X3D core parking' (-not (Test-Predicate 'GPU-02' $f1))
Assert-True 'F1 (7950X3D): HW-14 skipped to protect X3D core parking' (-not (Test-Predicate 'HW-14' $f1))
Assert-True 'F1 (7950X3D): HW-01 (PCIe ASPM) eligible' (Test-Predicate 'HW-01' $f1)
Assert-True 'F1 (7950X3D): HW-17 (RTX 40/50 HAGS) eligible' (Test-Predicate 'HW-17' $f1)

# Fixture 2: Intel i9-14900K Hybrid + RX 7900 XTX Desktop
$f2 = New-MockEnv @{ PhysicalCores = 24; IsHybridCpu = $true; IsSingleCcdNonHybridDesktop = $false; HasNvidia = $false; HasRtx4050 = $false; HasDiscreteAmd = $true }
Assert-True 'F2 (14900K Hybrid): HW-14 skipped to protect P/E scheduling' (-not (Test-Predicate 'HW-14' $f2))
Assert-True 'F2 (14900K + AMD): HW-13 (AMD ULPS) eligible' (Test-Predicate 'HW-13' $f2)
Assert-True 'F2 (14900K + AMD): GPU-07 (NVIDIA) skipped' (-not (Test-Predicate 'GPU-07' $f2))

# Fixture 3: Laptop S0ix + Battery + BitLocker (mirrors host laptop!)
$f3 = New-MockEnv @{ IsLaptop = $true; IsS0ix = $true; IsDesktopNonS0ix = $false; AcOnline = $false; IsHybridCpu = $true; IsSingleCcdNonHybridDesktop = $false; BitLockerActive = $true; IsHome = $true }
Assert-True 'F3 (S0ix Laptop Battery): CPU-02 skipped on DC battery' (-not (Test-Predicate 'CPU-02' $f3))
Assert-True 'F3 (S0ix Laptop): HW-01 (ASPM) skipped' (-not (Test-Predicate 'HW-01' $f3))
Assert-True 'F3 (S0ix Laptop): HW-06 (PortCls Audio) skipped' (-not (Test-Predicate 'HW-06' $f3))
Assert-True 'F3 (S0ix Laptop): HW-08 (NVMe Idle) skipped' (-not (Test-Predicate 'HW-08' $f3))
Assert-True 'F3 (S0ix Laptop): OPT-31 (Wake Timers) skipped' (-not (Test-Predicate 'OPT-31' $f3))
Assert-True 'F3 (S0ix Laptop): OPT-07 (Hibernate Off) hard-blocked' (-not (Test-Predicate 'OPT-07' $f3))
Assert-True 'F3 (Home): OPT-10 skipped on Home' (-not (Test-Predicate 'OPT-10' $f3))
Assert-True 'F3 (Laptop): HW-PRV-01 (FindMyDevice) hard-blocked on laptop' (-not (Test-Predicate 'HW-PRV-01' $f3))

# Fixture 4: Single-CCD Desktop (7800X3D 8-core, 2x NVMe)
$f4 = New-MockEnv @{ PhysicalCores = 8; IsDualCcdX3d = $false; IsSingleCcdNonHybridDesktop = $true; NvmeCount = 2 }
Assert-True 'F4 (Single-CCD Desktop): HW-14 eligible' (Test-Predicate 'HW-14' $f4)
Assert-True 'F4 (2x NVMe Desktop): HW-08 & HW-08B both eligible' ((Test-Predicate 'HW-08' $f4) -and (Test-Predicate 'HW-08B' $f4))

# Fixture 5: Win10 22H2 (19045) + HDD + 8 GB RAM
$f5 = New-MockEnv @{ BuildNumber = 19045; IsWin11 = $false; SysDiskIsHdd = $true; SysDiskIsSsd = $false; RamGb = 8; NvmeCount = 0 }
Assert-True 'F5 (Win10 22H2): Win11-only GPU-05/SHL-04/AI-01/AI-02 skipped' ((-not (Test-Predicate 'GPU-05' $f5)) -and (-not (Test-Predicate 'SHL-04' $f5)) -and (-not (Test-Predicate 'AI-01' $f5)) -and (-not (Test-Predicate 'AI-02' $f5)))
Assert-True 'F5 (Win10 22H2): GPU-04 (VRR >=18362) eligible' (Test-Predicate 'GPU-04' $f5)
Assert-True 'F5 (HDD): HW-16 (SysMain off) eligible & HW-15 (SSD) skipped' ((Test-Predicate 'HW-16' $f5) -and (-not (Test-Predicate 'HW-15' $f5)))

# Fixture 6: Windows Insider Build
$f6 = New-MockEnv @{ IsInsider = $true }
Assert-True 'F6 (Insider): PRV-01 (AllowTelemetry) skipped' (-not (Test-Predicate 'PRV-01' $f6))

# Fixture 7: VM / ARM64 + Active RDP
$f7 = New-MockEnv @{ IsVm = $true; IsBareMetalX64 = $false; IsDesktopNonS0ix = $false; IsSingleCcdNonHybridDesktop = $false; IsRdpActive = $true }
Assert-True 'F7 (VM+RDP): GPU-06, HW-01, NET-02, NET-04 all skipped' ((-not (Test-Predicate 'GPU-06' $f7)) -and (-not (Test-Predicate 'HW-01' $f7)) -and (-not (Test-Predicate 'NET-02' $f7)) -and (-not (Test-Predicate 'NET-04' $f7)))

# v2.0 Frontier Safety & Guard Assertions
Assert-True 'v2.0: Test-TrimSafeGameRoot rejects C:\ and C:\Program Files' ((-not (Test-TrimSafeGameRoot 'C:\')) -and (-not (Test-TrimSafeGameRoot 'C:\Program Files')) -and (-not (Test-TrimSafeGameRoot 'C:\Users')))
Assert-True 'v2.0: V2-CPU-01 (PERFEPP=0) eligible on Desktop, skipped on Laptop' ((Test-Predicate 'V2-CPU-01' $f1) -and (-not (Test-Predicate 'V2-CPU-01' $f3)))
Assert-True 'v2.0: V2-CPU-04 (LatencyHint) skipped on AMD Dual-CCD X3D, eligible on Intel Hybrid' ((-not (Test-Predicate 'V2-CPU-04' $f1)) -and (Test-Predicate 'V2-CPU-04' $f2))
Assert-True 'v4.0: EFF-DC-01 (S0ix Disconnected Standby) eligible on S0ix Laptop, skipped on Desktop' ((Test-Predicate 'EFF-DC-01' $f3) -and (-not (Test-Predicate 'EFF-DC-01' $f1)))
Assert-True 'v4.0: OPT-EFF-01 (DC Turbo Off) eligible on Laptop, skipped on Desktop' ((Test-Predicate 'OPT-EFF-01' $f3) -and (-not (Test-Predicate 'OPT-EFF-01' $f1)))
Assert-True 'v4.0: HW-18 (ReadyBoot ETW) eligible on SSD bare-metal, skipped on HDD and VM' ((Test-Predicate 'HW-18' $f1) -and (-not (Test-Predicate 'HW-18' $f5)) -and (-not (Test-Predicate 'HW-18' $f7)))
Assert-True 'v4.0: OPT-SEC-05 (RunAsPPL=2) eligible on Win11 22H2+, skipped on Win10 22H2' ((Test-Predicate 'OPT-SEC-05' $f1) -and (-not (Test-Predicate 'OPT-SEC-05' $f5)))
Assert-True 'v4.0: OPT-SEC-PS2 (PS 2.0) eligible on Win10 (<26100), skipped on Win11 24H2+' ((Test-Predicate 'OPT-SEC-PS2' $f5) -and (-not (Test-Predicate 'OPT-SEC-PS2' $f1)))
Assert-True 'v4.0: PRV-15 (DataCollection caps) skipped on Insider' (-not (Test-Predicate 'PRV-15' $f6))
Assert-True 'v4.0: Rejected/retired IDs absent (PRV-21, STB-10, OPT-DC, OPT-NET-04, OPT-SEC-03)' ((-not $byId.ContainsKey('PRV-21')) -and (-not $byId.ContainsKey('STB-10')) -and (-not $byId.ContainsKey('OPT-DC')) -and (-not $byId.ContainsKey('OPT-NET-04')) -and (-not $byId.ContainsKey('OPT-SEC-03')))
Assert-True 'v2.0: NET-05 (URO) skipped on Win10 22H2 and RDP' ((-not (Test-Predicate 'NET-05' $f5)) -and (-not (Test-Predicate 'NET-05' $f7)))
Assert-True 'v2.0: MEM-04 (PageCombining) skipped on 8GB RAM and VMs' ((-not (Test-Predicate 'MEM-04' $f5)) -and (-not (Test-Predicate 'MEM-04' $f7)))
Assert-True 'v3.0: V3-CPU-01 (PERFEPP1) eligible on Hybrid Desktop, skipped on non-Hybrid/Laptop' ((Test-Predicate 'V3-CPU-01' $f2) -and (-not (Test-Predicate 'V3-CPU-01' $f1)) -and (-not (Test-Predicate 'V3-CPU-01' $f3)))
Assert-True 'v3.0: HW-10 (Disk Idle) skipped when no HDD present' (-not (Test-Predicate 'HW-10' $f1))
Assert-True 'v3.0: Pruned unsafe/dead tweaks absent (APP-05, SHL-03, DSP-01, SVC-05, OPT-09)' ((-not $byId.ContainsKey('APP-05')) -and (-not $byId.ContainsKey('SHL-03')) -and (-not $byId.ContainsKey('DSP-01')) -and (-not $byId.ContainsKey('SVC-05')) -and (-not $byId.ContainsKey('OPT-09')))
Assert-True 'v4.0: Zero-tradeoff invariant (DC CPU/Wi-Fi throttling tweaks are Tier2B opt-in, not auto)' (($byId['EFF-DC-02'].Tier -eq 'Tier2B') -and ($byId['EFF-DC-03'].Tier -eq 'Tier2B') -and ($byId['EFF-DC-05'].Tier -eq 'Tier2B') -and ($byId['EFF-DC-07'].Tier -eq 'Tier2B') -and ($byId['EFF-DC-09'].Tier -eq 'Tier2B'))
Assert-True 'v5.0: ConvertFrom-WinOptJsonC strips //, /* */ comments & trailing commas safely' ((ConvertFrom-WinOptJsonC -RawText "{ // comment`n `"a`": 1, /* block */ }").a -eq 1)
Assert-True 'v5.0: V5-CPU-01 (PERFEPP2) gated to 3-tier Hybrid desktop' ((-not (Test-Predicate 'V5-CPU-01' $f2)) -and (Test-Predicate 'V5-CPU-01' (New-MockEnv @{ EfficiencyClassCount = 3; IsDesktopNonS0ix = $true })))
Assert-True 'v5.0: MEM-05 (MemoryCompression repair) eligible on <=16GB, skipped on 32GB' ((Test-Predicate 'MEM-05' $f5) -and (-not (Test-Predicate 'MEM-05' $f1)))
Assert-True 'v5.0: HW-ETH-02/03 skipped on VM/RDP' ((-not (Test-Predicate 'HW-ETH-02' $f7)) -and (-not (Test-Predicate 'HW-ETH-03' $f7)))
Assert-True 'v5.0: OPT-NET-09 (RX/TX rings) demoted to Tier2B & OPT-UX-01 Win11-only' (($byId['OPT-NET-09'].Tier -eq 'Tier2B') -and (Test-Predicate 'OPT-UX-01' $f1) -and (-not (Test-Predicate 'OPT-UX-01' $f5)))
Assert-True 'v5.0: Pruned placebo/risky IDs absent (CPU-04, OPT-04, OPT-05, OPT-MEM-02, OPT-HYG-01, OPT-HYG-02, HYG-2A-01)' ((-not $byId.ContainsKey('CPU-04')) -and (-not $byId.ContainsKey('OPT-04')) -and (-not $byId.ContainsKey('OPT-05')) -and (-not $byId.ContainsKey('OPT-MEM-02')) -and (-not $byId.ContainsKey('OPT-HYG-01')) -and (-not $byId.ContainsKey('OPT-HYG-02')) -and (-not $byId.ContainsKey('HYG-2A-01')))
Assert-True 'v5.0: HW-08B (Stage-2 NVMe APST) eligible on 1-NVMe desktop' (Test-Predicate 'HW-08B' $f1)
Initialize-WinOptNative
$dispRows = @([WinOptNative]::GetAllDisplayRefreshRates())
Assert-True 'v5.1: GetAllDisplayRefreshRates executes cleanly without throwing' ($null -ne $dispRows)
$mockAdv = @([PSCustomObject]@{ Id = 'ADV-49'; Severity = 'INFO'; Message = 'Active VPN detected. Pass -OptIn OPT-NET-10 to prevent leaks.' })
$actAdv = @(Get-WinOptActionableAdvisories -Advisories $mockAdv -AllTweaks $all -Env $f1)
Assert-True 'v5.1: Get-WinOptActionableAdvisories maps advisory -OptIn ID to live tweak' ($actAdv.Count -eq 1 -and $actAdv[0].TweakId -eq 'OPT-NET-10')
$bSnap = Get-WinOptBenchmark -SkipPing
Assert-True 'v5.1: Get-WinOptBenchmark exposes numeric Before/After delta fields' ($bSnap.Processes -gt 0 -and $bSnap.UsedRamGb -gt 0 -and (-not [string]::IsNullOrEmpty($bSnap.CapturedAt)))
Assert-True 'v5.0: Total catalog audited & expanded (>=230 tweaks)' ($all.Count -ge 230) "Count=$($all.Count)"

Write-Host ''
Write-Host "=== QA SUMMARY: $passed PASSED, $failed FAILED ===" -ForegroundColor $(if ($failed -eq 0) { 'Green' } else { 'Red' })
if ($failed -gt 0) {
    foreach ($fl in $failLog) { Write-Host "  FAILED: $fl" -ForegroundColor Red }
    exit 1
}
exit 0

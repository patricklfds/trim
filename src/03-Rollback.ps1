# Transactional persistence, WAL journal, Restore Point sentinel, generic handlers, and auto-rollback engine

function Initialize-WinOptStorage {
    foreach ($d in @($script:WinOptRootDir, $script:WinOptSnapDir, $script:WinOptReportDir)) {
        if (-not (Test-Path $d)) { New-Item -Path $d -ItemType Directory -Force | Out-Null }
    }
}

function Save-WinOptJsonAtomic {
    param([string]$Path, [object]$Data)
    $tmp = "$Path.tmp"
    $json = $Data | ConvertTo-Json -Depth 10
    [System.IO.File]::WriteAllText($tmp, $json, [System.Text.UTF8Encoding]::new($false))
    if (Test-Path $Path) { Remove-Item $Path -Force }
    Move-Item -Path $tmp -Destination $Path -Force
}

function Read-WinOptJsonSafe {
    param([string]$Path)
    if (-not (Test-Path $Path)) { return $null }
    $raw = [System.IO.File]::ReadAllText($Path, [System.Text.UTF8Encoding]::new($false))
    if ([string]::IsNullOrWhiteSpace($raw)) { return $null }
    return ($raw | ConvertFrom-Json)
}

function Write-WinOptWalEntry {
    param([hashtable]$Entry)
    if ($DryRun) { return }
    $Entry['Timestamp'] = (Get-Date).ToString('o')
    $line = ($Entry | ConvertTo-Json -Depth 10 -Compress) + [Environment]::NewLine
    $fs = [System.IO.FileStream]::new($script:WinOptJournal, [System.IO.FileMode]::Append, [System.IO.FileAccess]::Write, [System.IO.FileShare]::Read)
    try {
        $bytes = [System.Text.UTF8Encoding]::new($false).GetBytes($line)
        $fs.Write($bytes, 0, $bytes.Length)
        $fs.Flush($true)
    } finally {
        $fs.Dispose()
    }
}

function Read-WinOptWalEntries {
    param([string]$Path = $script:WinOptJournal)
    if (-not (Test-Path $Path)) { return @() }
    $lines = [System.IO.File]::ReadAllLines($Path, [System.Text.UTF8Encoding]::new($false))
    $out = @()
    foreach ($ln in $lines) {
        if ([string]::IsNullOrWhiteSpace($ln)) { continue }
        try { $out += ($ln | ConvertFrom-Json) } catch { continue } # tolerate truncated final line
    }
    return $out
}

function Recover-WinOptRestorePointSentinel {
    if (-not (Test-Path $script:WinOptSrSentinel)) { return }
    try {
        $s = Read-WinOptJsonSafe -Path $script:WinOptSrSentinel
        $srPath = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\SystemRestore'
        if ($s -and $s.Existed) {
            Set-ItemProperty -Path $srPath -Name 'SystemRestorePointCreationFrequency' -Value ([int]$s.Value) -Type DWord -Force
        } else {
            Remove-ItemProperty -Path $srPath -Name 'SystemRestorePointCreationFrequency' -ErrorAction SilentlyContinue
        }
        Remove-Item $script:WinOptSrSentinel -Force -ErrorAction SilentlyContinue
    } catch {}
}

function New-WinOptRestorePoint {
    param([switch]$Skip)
    if ($DryRun -or $Skip) { return [PSCustomObject]@{ Created = $false; Reason = 'Skipped' } }
    Recover-WinOptRestorePointSentinel
    $srPath = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\SystemRestore'
    $priorExisted = $false
    $priorVal = $null
    try {
        if (Test-Path $srPath) {
            $item = Get-ItemProperty -Path $srPath -Name 'SystemRestorePointCreationFrequency' -ErrorAction SilentlyContinue
            if ($null -ne $item -and $null -ne $item.SystemRestorePointCreationFrequency) {
                $priorExisted = $true
                $priorVal = [int]$item.SystemRestorePointCreationFrequency
            }
        }
        Save-WinOptJsonAtomic -Path $script:WinOptSrSentinel -Data @{ Existed = $priorExisted; Value = $priorVal }
        if (-not (Test-Path $srPath)) { New-Item -Path $srPath -Force | Out-Null }
        Set-ItemProperty -Path $srPath -Name 'SystemRestorePointCreationFrequency' -Value 0 -Type DWord -Force
        $res = Invoke-CimMethod -Namespace 'root\default' -ClassName 'SystemRestore' -MethodName 'CreateRestorePoint' -Arguments @{
            Description      = "trim Pre-Flight $(Get-Date -Format 'yyyy-MM-dd HH:mm')"
            EventType        = [uint32]100
            RestorePointType = [uint32]12
        } -ErrorAction Stop
        $ok = ($res.ReturnValue -eq 0)
        return [PSCustomObject]@{ Created = $ok; ReturnValue = $res.ReturnValue; Reason = if ($ok) { 'OK' } else { "WMI ReturnValue $($res.ReturnValue)" } }
    } catch {
        return [PSCustomObject]@{ Created = $false; Reason = $_.Exception.Message }
    } finally {
        Recover-WinOptRestorePointSentinel
    }
}

# Resolve HKCU* placeholder to interactive user hive
function Resolve-WinOptRegPath {
    param([string]$Path, [object]$Env)
    if ($Path.StartsWith('HKCU*\')) {
        return ($Env.UserHiveRoot + '\' + $Path.Substring(6))
    }
    return $Path
}

function Get-WinOptRegSnapshot {
    param([string]$Path, [string]$Name)
    if (-not (Test-Path $Path)) {
        return @{ Path = $Path; Name = $Name; Existed = $false; Type = $null; Value = $null }
    }
    $key = Get-Item -Path $Path -ErrorAction SilentlyContinue
    if ($null -eq $key) {
        return @{ Path = $Path; Name = $Name; Existed = $false; Type = $null; Value = $null }
    }
    $val = $key.GetValue($Name, $null, [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames)
    if ($null -eq $val) {
        return @{ Path = $Path; Name = $Name; Existed = $false; Type = $null; Value = $null }
    }
    $kind = $key.GetValueKind($Name).ToString()
    if ($kind -eq 'Binary') {
        $val = [Convert]::ToBase64String([byte[]]$val)
    }
    return @{ Path = $Path; Name = $Name; Existed = $true; Type = $kind; Value = $val }
}

function Set-WinOptRegValue {
    param([string]$Path, [string]$Name, [string]$Type, [object]$Value)
    if (-not (Test-Path $Path)) { New-Item -Path $Path -Force | Out-Null }
    $psType = switch ($Type) {
        'DWord'        { 'DWord' }
        'QWord'        { 'QWord' }
        'String'       { 'String' }
        'ExpandString' { 'ExpandString' }
        'Binary'       { 'Binary' }
        'MultiString'  { 'MultiString' }
        default        { 'DWord' }
    }
    $writeVal = $Value
    if ($psType -eq 'Binary' -and $Value -is [string]) {
        $writeVal = [Convert]::FromBase64String($Value)
    }
    New-ItemProperty -Path $Path -Name $Name -Value $writeVal -PropertyType $psType -Force | Out-Null
}

function Restore-WinOptRegSnapshot {
    param([object]$Snap)
    $p = [string]$Snap.Path
    $n = [string]$Snap.Name
    if (-not $Snap.Existed) {
        if (Test-Path $p) { Remove-ItemProperty -Path $p -Name $n -ErrorAction SilentlyContinue }
        return
    }
    Set-WinOptRegValue -Path $p -Name $n -Type ([string]$Snap.Type) -Value $Snap.Value
}

function Remove-WinOptEmptyRegKeyTree {
    param([string[]]$Paths)
    foreach ($p in @($Paths)) {
        if ($p -and (Test-Path $p)) {
            $item = Get-Item -Path $p -ErrorAction SilentlyContinue
            if ($item -and $item.ValueCount -eq 0 -and $item.SubKeyCount -eq 0) {
                Remove-Item -Path $p -Force -ErrorAction SilentlyContinue
            }
        }
    }
}

function ConvertFrom-WinOptJsonC {
    param([string]$RawText)
    if ([string]::IsNullOrWhiteSpace($RawText)) { return $null }
    # String-aware JSONC comment & trailing-comma stripper for PS 5.1 ConvertFrom-Json
    $sb = [System.Text.StringBuilder]::new($RawText.Length)
    $inStr = $false; $esc = $false; $i = 0; $len = $RawText.Length
    while ($i -lt $len) {
        $ch = $RawText[$i]
        if ($inStr) {
            [void]$sb.Append($ch)
            if ($esc) { $esc = $false }
            elseif ($ch -eq '\') { $esc = $true }
            elseif ($ch -eq '"') { $inStr = $false }
            $i++; continue
        }
        if ($ch -eq '"') { $inStr = $true; [void]$sb.Append($ch); $i++; continue }
        if ($ch -eq '/' -and ($i + 1) -lt $len) {
            $nx = $RawText[$i + 1]
            if ($nx -eq '/') {
                $i += 2
                while ($i -lt $len -and $RawText[$i] -ne "`n") { $i++ }
                continue
            } elseif ($nx -eq '*') {
                $i += 2
                while (($i + 1) -lt $len -and -not ($RawText[$i] -eq '*' -and $RawText[$i + 1] -eq '/')) { $i++ }
                $i += 2; continue
            }
        }
        [void]$sb.Append($ch); $i++
    }
    $clean = [regex]::Replace($sb.ToString(), ',\s*([}\]])', '$1')
    if ([string]::IsNullOrWhiteSpace($clean)) { return $null }
    return ($clean | ConvertFrom-Json)
}

function Test-WinOptRegEqual {
    param([object]$Snap, [string]$Type, [object]$Expected)
    if (-not $Snap.Existed) { return $false }
    if ($Type -eq 'Binary') {
        $expB64 = if ($Expected -is [string]) { $Expected } else { [Convert]::ToBase64String([byte[]]$Expected) }
        return ([string]$Snap.Value -eq $expB64)
    }
    if ($Type -eq 'DWord' -or $Type -eq 'QWord') {
        return ([long]$Snap.Value -eq [long]$Expected)
    }
    return ([string]$Snap.Value -eq [string]$Expected)
}

function Test-WinOptAppxAllowedToRemove {
    param([string]$PackageName)
    foreach ($pat in $script:AppxHardAllowlist) {
        if ($PackageName -like $pat) { return $false }
    }
    return $true
}

function Update-WinOptBaselineAppendOnly {
    param([string]$TweakId, [object]$BeforePayload)
    if ($DryRun) { return }
    $base = Read-WinOptJsonSafe -Path $script:WinOptBaseline
    $map = @{}
    if ($null -ne $base) {
        foreach ($p in $base.PSObject.Properties) { $map[$p.Name] = $p.Value }
    }
    if (-not $map.ContainsKey($TweakId)) {
        $map[$TweakId] = $BeforePayload
        Save-WinOptJsonAtomic -Path $script:WinOptBaseline -Data $map
    }
}

function Invoke-WinOptTweak {
    param(
        [hashtable]$Tweak,
        [object]$Env,
        [switch]$IsDryRun
    )
    $id = $Tweak.Id

    # 1. Predicate check
    if ($Tweak.ContainsKey('Predicate') -and $null -ne $Tweak.Predicate) {
        $pred = & $Tweak.Predicate $Env $Tweak
        if (-not $pred.Eligible) {
            return [PSCustomObject]@{ Id = $id; Name = $Tweak.Name; Category = $Tweak.Category; Tier = $Tweak.Tier; Status = 'SKIPPED_GUARD'; Reason = $pred.Reason }
        }
    }

    # 2. Detect current state
    $det = $null
    try {
        $det = & $Tweak.Detect $Env $Tweak
    } catch {
        return [PSCustomObject]@{ Id = $id; Name = $Tweak.Name; Category = $Tweak.Category; Tier = $Tweak.Tier; Status = 'SKIPPED_ERROR'; Reason = $_.Exception.Message }
    }

    if ($det.AlreadyOptimal) {
        return [PSCustomObject]@{ Id = $id; Name = $Tweak.Name; Category = $Tweak.Category; Tier = $Tweak.Tier; Status = 'ALREADY_OPTIMAL'; Reason = $det.Reason }
    }
    if ($det.ContainsKey('SkipReason') -and $det.SkipReason) {
        return [PSCustomObject]@{ Id = $id; Name = $Tweak.Name; Category = $Tweak.Category; Tier = $Tweak.Tier; Status = $det.SkipStatus; Reason = $det.SkipReason }
    }

    if ($IsDryRun) {
        return [PSCustomObject]@{ Id = $id; Name = $Tweak.Name; Category = $Tweak.Category; Tier = $Tweak.Tier; Status = 'WOULD_APPLY'; Reason = $det.Reason }
    }

    # 3. Record first-touch baseline + WAL PENDING
    Update-WinOptBaselineAppendOnly -TweakId $id -BeforePayload $det.Before
    Write-WinOptWalEntry -Entry @{ Id = $id; State = 'PENDING'; Before = $det.Before }

    # 4. Apply + Verify + Auto-Rollback on failure
    try {
        & $Tweak.Apply $Env $det.Before $Tweak
        Write-WinOptWalEntry -Entry @{ Id = $id; State = 'COMMITTED' }

        $ver = & $Tweak.Verify $Env $Tweak
        if (-not $ver) {
            throw 'Post-apply verification check returned false'
        }
        Write-WinOptWalEntry -Entry @{ Id = $id; State = 'VERIFIED' }
        return [PSCustomObject]@{ Id = $id; Name = $Tweak.Name; Category = $Tweak.Category; Tier = $Tweak.Tier; Status = 'APPLIED_VERIFIED'; Reason = 'Verified'; Before = $det.Before }
    } catch [System.UnauthorizedAccessException], [System.Security.SecurityException] {
        Write-WinOptWalEntry -Entry @{ Id = $id; State = 'SKIPPED_PROTECTED_BY_OS'; Error = $_.Exception.Message }
        return [PSCustomObject]@{ Id = $id; Name = $Tweak.Name; Category = $Tweak.Category; Tier = $Tweak.Tier; Status = 'SKIPPED_PROTECTED_BY_OS'; Reason = 'Protected by OS/TrustedInstaller' }
    } catch {
        $errMsg = $_.Exception.Message
        if ($Tweak.ContainsKey('Revert') -and $null -ne $Tweak.Revert) {
            try { & $Tweak.Revert $Env $det.Before $Tweak } catch {}
        }
        Write-WinOptWalEntry -Entry @{ Id = $id; State = 'FAILED_AUTO_ROLLED_BACK'; Error = $errMsg }
        return [PSCustomObject]@{ Id = $id; Name = $Tweak.Name; Category = $Tweak.Category; Tier = $Tweak.Tier; Status = 'FAILED_AUTO_ROLLED_BACK'; Reason = $errMsg }
    }
}

function Invoke-WinOptRevertAll {
    param([hashtable[]]$AllTweaks, [object]$Env)
    $base = Read-WinOptJsonSafe -Path $script:WinOptBaseline
    if ($null -eq $base) {
        $legacyBase = Join-Path $env:ProgramData 'WinOptimize\snapshots\baseline-initial.json'
        $base = Read-WinOptJsonSafe -Path $legacyBase
    }
    if ($null -eq $base) {
        Write-WinOptColor "No baseline snapshot found at $($script:WinOptBaseline). Nothing to revert." -Color Yellow
        return @()
    }
    $tweakById = @{}
    foreach ($t in $AllTweaks) { $tweakById[$t.Id] = $t }

    # Revert in reverse order of application
    $wal = Read-WinOptWalEntries
    $appliedIds = [System.Collections.Generic.List[string]]::new()
    foreach ($entry in $wal) {
        if ($entry.State -eq 'VERIFIED' -or $entry.State -eq 'COMMITTED') {
            if (-not $appliedIds.Contains($entry.Id)) { $appliedIds.Add($entry.Id) }
        }
    }
    # Include any baseline keys not in WAL
    foreach ($p in $base.PSObject.Properties) {
        if (-not $appliedIds.Contains($p.Name)) { $appliedIds.Add($p.Name) }
    }
    $appliedIds.Reverse()

    $results = @()
    foreach ($id in $appliedIds) {
        $beforeProp = $base.PSObject.Properties[$id]
        if ($null -eq $beforeProp) { continue }
        if (-not $tweakById.ContainsKey($id)) {
            # Legacy v3.1.0 OPT-DC revert shim (retired in v4.0.0 in favor of EFF-DC-* + OPT-EFF-01/02/04)
            if ($id -eq 'OPT-DC' -and $null -ne $beforeProp.Value) {
                try {
                    $b = $beforeProp.Value
                    $p = [string]$b.Plan
                    if ($p) {
                        if ($b.PSObject.Properties['AcEpp'] -and [int]$b.AcEpp -ge 0)   { & powercfg.exe /setacvalueindex $p '54533251-82be-4824-96c1-47b60b740d00' '36687f9e-e3a5-4dbf-b1dc-15eb381c6863' ([uint32]$b.AcEpp) | Out-Null }
                        if ($b.PSObject.Properties['DcEpp'] -and [int]$b.DcEpp -ge 0)   { & powercfg.exe /setdcvalueindex $p '54533251-82be-4824-96c1-47b60b740d00' '36687f9e-e3a5-4dbf-b1dc-15eb381c6863' ([uint32]$b.DcEpp) | Out-Null }
                        if ($b.PSObject.Properties['AcEpp1'] -and [int]$b.AcEpp1 -ge 0) { & powercfg.exe /setacvalueindex $p '54533251-82be-4824-96c1-47b60b740d00' '36687f9e-e3a5-4dbf-b1dc-15eb381c6864' ([uint32]$b.AcEpp1) | Out-Null }
                        if ($b.PSObject.Properties['DcEpp1'] -and [int]$b.DcEpp1 -ge 0) { & powercfg.exe /setdcvalueindex $p '54533251-82be-4824-96c1-47b60b740d00' '36687f9e-e3a5-4dbf-b1dc-15eb381c6864' ([uint32]$b.DcEpp1) | Out-Null }
                        if ($b.PSObject.Properties['DcWifi'] -and [int]$b.DcWifi -ge 0) { & powercfg.exe /setdcvalueindex $p '19cbb8fa-5279-450e-9fac-8a3d5fedd0c1' '12bbebe6-58d6-4636-95bb-3217ef867c1a' ([uint32]$b.DcWifi) | Out-Null }
                        if ($b.PSObject.Properties['DcAspm'] -and [int]$b.DcAspm -ge 0) { & powercfg.exe /setdcvalueindex $p '501a4d13-42af-4429-9fd1-a8218c268e20' 'ee12f906-d277-404b-b6da-e5fa1a576df5' ([uint32]$b.DcAspm) | Out-Null }
                        if ($b.PSObject.Properties['DcNetSb'] -and [int]$b.DcNetSb -ge 0) { & powercfg.exe /setdcvalueindex $p 'fea3413e-7e05-4911-9a71-700331f1c294' 'f15576e8-98b7-4186-b944-eafa664402d9' ([uint32]$b.DcNetSb) | Out-Null }
                        & powercfg.exe /setactive $p | Out-Null
                    }
                    $results += [PSCustomObject]@{ Id = $id; Name = 'Legacy OPT-DC Profile'; Status = 'REVERTED'; Reason = 'Restored legacy baseline' }
                } catch {
                    $results += [PSCustomObject]@{ Id = $id; Name = 'Legacy OPT-DC Profile'; Status = 'REVERT_WARN'; Reason = $_.Exception.Message }
                }
            }
            continue
        }
        $t = $tweakById[$id]
        if (-not $t.ContainsKey('Revert') -or $null -eq $t.Revert) {
            $results += [PSCustomObject]@{ Id = $id; Name = $t.Name; Status = 'SKIPPED_NON_REVERSIBLE'; Reason = 'Store/Temp cleanup' }
            continue
        }
        try {
            & $t.Revert $Env $beforeProp.Value $t
            $results += [PSCustomObject]@{ Id = $id; Name = $t.Name; Status = 'REVERTED'; Reason = 'Restored to baseline' }
        } catch {
            $results += [PSCustomObject]@{ Id = $id; Name = $t.Name; Status = 'REVERT_WARN'; Reason = $_.Exception.Message }
        }
    }
    # Clear manifest.json & bench-baseline.json on revert so --check / --bench start fresh
    if (Test-Path $script:WinOptManifest) {
        Remove-Item -Path $script:WinOptManifest -Force -ErrorAction SilentlyContinue
    }
    if (Test-Path $script:WinOptBenchBase) {
        Remove-Item -Path $script:WinOptBenchBase -Force -ErrorAction SilentlyContinue
    }
    return $results
}

function Save-WinOptManifest {
    param([object]$Env, [array]$Results)
    if ($DryRun) { return }
    $existing = Read-WinOptJsonSafe -Path $script:WinOptManifest
    $appliedSet = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    if ($existing -and $existing.AppliedTweaks) {
        foreach ($id in $existing.AppliedTweaks) { [void]$appliedSet.Add([string]$id) }
    }
    foreach ($r in $Results) {
        if ($r.Status -eq 'APPLIED_VERIFIED' -or $r.Status -eq 'ALREADY_OPTIMAL') {
            [void]$appliedSet.Add([string]$r.Id)
        }
    }
    $manifest = @{
        Version        = $script:WinOptVersion
        OSBuildAtApply = $Env.BuildNumber
        UpdatedAt      = (Get-Date).ToString('o')
        AppliedTweaks  = @($appliedSet | Sort-Object)
        IgnoredTweaks  = if ($existing -and $existing.IgnoredTweaks) { @($existing.IgnoredTweaks) } else { @() }
    }
    Save-WinOptJsonAtomic -Path $script:WinOptManifest -Data $manifest
}

function Invoke-WinOptDriftCheck {
    param([hashtable[]]$AllTweaks, [object]$Env)
    $manifest = Read-WinOptJsonSafe -Path $script:WinOptManifest
    if ($null -eq $manifest -or -not $manifest.AppliedTweaks) {
        return [PSCustomObject]@{ HasManifest = $false; OsBuildChanged = $false; Drifted = @(); IntactCount = 0 }
    }
    $tweakById = @{}
    foreach ($t in $AllTweaks) { $tweakById[$t.Id] = $t }
    $ignored = @()
    if ($manifest.IgnoredTweaks) { $ignored = @($manifest.IgnoredTweaks) }
    $drifted = [System.Collections.Generic.List[object]]::new()
    $intact = 0
    foreach ($id in $manifest.AppliedTweaks) {
        if ($ignored -contains $id) { continue }
        if (-not $tweakById.ContainsKey($id)) { continue }
        $t = $tweakById[$id]
        if ($t.Id -in @('MNT-01','MNT-03','MNT-04','OPT-35')) { $intact++; continue } # transient cleanups
        $r = Invoke-WinOptTweak -Tweak $t -Env $Env -IsDryRun:$true
        if ($r.Status -eq 'WOULD_APPLY') {
            $drifted.Add($r)
        } else {
            $intact++
        }
    }
    return [PSCustomObject]@{
        HasManifest    = $true
        ManifestBuild  = [int]$manifest.OSBuildAtApply
        CurrentBuild   = [int]$Env.BuildNumber
        OsBuildChanged = ([int]$manifest.OSBuildAtApply -ne [int]$Env.BuildNumber)
        Drifted        = $drifted.ToArray()
        IntactCount    = $intact
    }
}

# Factory for declarative multi-value Registry tweaks (data-driven Spec, zero GetNewClosure)
function New-WinOptRegTweak {
    param(
        [string]$Id,
        [string]$Name,
        [string]$Category,
        [ValidateSet('Tier1','Tier2A','Tier2B')]
        [string]$Tier = 'Tier1',
        [ValidateSet('Standard','NetworkCritical','DisplayCritical','StorageCritical')]
        [string]$Criticality = 'Standard',
        [array]$Entries,
        [scriptblock]$Predicate = $null
    )
    return @{
        Id          = $Id
        Name        = $Name
        Category    = $Category
        Tier        = $Tier
        Kind        = 'Registry'
        Criticality = $Criticality
        Predicate   = $Predicate
        Spec        = @{ Entries = $Entries }
        Detect      = {
            param($Env, $Tweak)
            $snaps = @()
            $allMatch = $true
            foreach ($e in $Tweak.Spec.Entries) {
                $rp = Resolve-WinOptRegPath -Path $e.Path -Env $Env
                $s = Get-WinOptRegSnapshot -Path $rp -Name $e.Name
                $snaps += $s
                if (-not (Test-WinOptRegEqual -Snap $s -Type $e.Type -Expected $e.Value)) { $allMatch = $false }
            }
            return @{ AlreadyOptimal = $allMatch; Before = $snaps; Reason = if ($allMatch) { 'Already set' } else { "Set $($Tweak.Spec.Entries.Count) registry value(s)" } }
        }
        Apply       = {
            param($Env, $Before, $Tweak)
            foreach ($e in $Tweak.Spec.Entries) {
                $rp = Resolve-WinOptRegPath -Path $e.Path -Env $Env
                Set-WinOptRegValue -Path $rp -Name $e.Name -Type $e.Type -Value $e.Value
            }
        }
        Verify      = {
            param($Env, $Tweak)
            foreach ($e in $Tweak.Spec.Entries) {
                $rp = Resolve-WinOptRegPath -Path $e.Path -Env $Env
                $s = Get-WinOptRegSnapshot -Path $rp -Name $e.Name
                if (-not (Test-WinOptRegEqual -Snap $s -Type $e.Type -Expected $e.Value)) { return $false }
            }
            return $true
        }
        Revert      = {
            param($Env, $Before, $Tweak)
            foreach ($s in $Before) { Restore-WinOptRegSnapshot -Snap $s }
        }
    }
}

# Factory for locale-independent PowerCfg tweaks (data-driven Spec, zero GetNewClosure)
function New-WinOptPowerTweak {
    param(
        [string]$Id,
        [string]$Name,
        [string]$Category,
        [string]$Tier = 'Tier2A',
        [string]$SubgroupGuid,
        [string]$SettingGuid,
        [uint32]$TargetValue,
        [bool]$ApplyAc = $true,
        [bool]$ApplyDc = $false,
        [bool]$RepairOnlyFromZero = $false,
        [scriptblock]$Predicate = $null
    )
    return @{
        Id          = $Id
        Name        = $Name
        Category    = $Category
        Tier        = $Tier
        Kind        = 'PowerCfg'
        Criticality = 'Standard'
        Predicate   = $Predicate
        Spec        = @{
            SubgroupGuid       = $SubgroupGuid
            SettingGuid        = $SettingGuid
            TargetValue        = $TargetValue
            ApplyAc            = $ApplyAc
            ApplyDc            = $ApplyDc
            RepairOnlyFromZero = $RepairOnlyFromZero
        }
        Detect      = {
            param($Env, $Tweak)
            $sp = $Tweak.Spec
            if ([string]::IsNullOrEmpty($Env.ActivePlanGuid)) {
                return @{ AlreadyOptimal = $false; SkipStatus = 'SKIPPED_ERROR'; SkipReason = 'No active power plan GUID'; Before = $null }
            }
            $plan = [Guid]$Env.ActivePlanGuid
            $sub  = [Guid]$sp.SubgroupGuid
            $set  = [Guid]$sp.SettingGuid
            $ac   = [WinOptNative]::ReadPowerValueIndex($plan, $sub, $set, $true)
            $dc   = [WinOptNative]::ReadPowerValueIndex($plan, $sub, $set, $false)
            if ($ac -lt 0 -and $dc -lt 0) {
                return @{ AlreadyOptimal = $false; SkipStatus = 'SKIPPED_HARDWARE_UNSUPPORTED'; SkipReason = 'Power GUID not exposed on this OS/hardware'; Before = $null }
            }
            if ($sp.RepairOnlyFromZero -and $ac -ne 0) {
                return @{ AlreadyOptimal = $true; Before = @{ Plan = $Env.ActivePlanGuid; Ac = $ac; Dc = $dc }; Reason = "Already enabled ($ac)" }
            }
            $acOk = (-not $sp.ApplyAc) -or ($ac -eq $sp.TargetValue)
            $dcOk = (-not $sp.ApplyDc) -or ($dc -eq $sp.TargetValue)
            return @{
                AlreadyOptimal = ($acOk -and $dcOk)
                Before         = @{ Plan = $Env.ActivePlanGuid; Ac = $ac; Dc = $dc }
                Reason         = "Set AC=$($sp.ApplyAc) DC=$($sp.ApplyDc) to $($sp.TargetValue) (was AC=$ac DC=$dc)"
            }
        }
        Apply       = {
            param($Env, $Before, $Tweak)
            $sp = $Tweak.Spec
            if ($sp.ApplyAc) { & powercfg.exe /setacvalueindex $Before.Plan $sp.SubgroupGuid $sp.SettingGuid $sp.TargetValue | Out-Null }
            if ($sp.ApplyDc) { & powercfg.exe /setdcvalueindex $Before.Plan $sp.SubgroupGuid $sp.SettingGuid $sp.TargetValue | Out-Null }
            & powercfg.exe /setactive $Before.Plan | Out-Null
        }
        Verify      = {
            param($Env, $Tweak)
            $sp = $Tweak.Spec
            $plan = [Guid]$Env.ActivePlanGuid
            $sub  = [Guid]$sp.SubgroupGuid
            $set  = [Guid]$sp.SettingGuid
            if ($sp.ApplyAc -and ([WinOptNative]::ReadPowerValueIndex($plan, $sub, $set, $true) -ne $sp.TargetValue)) { return $false }
            if ($sp.ApplyDc -and ([WinOptNative]::ReadPowerValueIndex($plan, $sub, $set, $false) -ne $sp.TargetValue)) { return $false }
            return $true
        }
        Revert      = {
            param($Env, $Before, $Tweak)
            $sp = $Tweak.Spec
            if ($sp.ApplyAc -and $Before.Ac -ge 0) { & powercfg.exe /setacvalueindex $Before.Plan $sp.SubgroupGuid $sp.SettingGuid ([uint32]$Before.Ac) | Out-Null }
            if ($sp.ApplyDc -and $Before.Dc -ge 0) { & powercfg.exe /setdcvalueindex $Before.Plan $sp.SubgroupGuid $sp.SettingGuid ([uint32]$Before.Dc) | Out-Null }
            & powercfg.exe /setactive $Before.Plan | Out-Null
        }
    }
}

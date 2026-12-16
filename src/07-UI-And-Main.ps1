# Craftsman 24-bit ANSI Terminal UI, Live Progress Engine, Executive Receipt, and Embedded WPF GUI

$script:UiVtEnabled   = $false
$script:UiInteractive = $false
$script:UiEsc         = [char]27
$script:UiWidth       = 74

function Initialize-WinOptUi {
    try { [Console]::OutputEncoding = [System.Text.UTF8Encoding]::new($false) } catch {}
    $script:UiInteractive = $false
    try { $script:UiInteractive = (-not [Console]::IsOutputRedirected) } catch {}
    try {
        Initialize-WinOptNative
        $script:UiVtEnabled = [WinOptNative]::EnableVirtualTerminal()
    } catch {
        $script:UiVtEnabled = $false
    }
    if ($script:UiVtEnabled -and $script:UiInteractive) {
        try { [Console]::Write("$($script:UiEsc)[?25l") } catch {} # hide cursor during run
    }
}

function Restore-WinOptCursor {
    if ($script:UiVtEnabled -and $script:UiInteractive) {
        try { [Console]::Write("$($script:UiEsc)[?25h$($script:UiEsc)[0m") } catch {}
    }
}

function Get-UiStyle {
    param([string]$Token)
    if (-not $script:UiVtEnabled) { return '' }
    $e = $script:UiEsc
    switch ($Token) {
        'Reset'  { return "$e[0m" }
        'Bold'   { return "$e[1m" }
        'White'  { return "$e[38;2;240;244;248m" }
        'Text'   { return "$e[38;2;201;209;217m" }
        'Muted'  { return "$e[38;2;139;148;158m" }
        'Dim'    { return "$e[38;2;72;79;88m" }
        'Accent' { return "$e[38;2;88;166;255m" }
        'Green'  { return "$e[38;2;63;185;80m" }
        'Amber'  { return "$e[38;2;210;153;34m" }
        'Red'    { return "$e[38;2;248;81;73m" }
        'PillBg' { return "$e[48;2;31;37;46m" }
        default  { return '' }
    }
}

function Write-UiLine {
    param([string]$Text = '')
    [Console]::WriteLine($Text)
}

function Write-UiRule {
    $dim = Get-UiStyle 'Dim'
    $rst = Get-UiStyle 'Reset'
    $ch = if ($script:UiVtEnabled) { [string][char]0x2500 } else { '-' }
    Write-UiLine ("  $dim" + ($ch * $script:UiWidth) + $rst)
}

function Show-WinOptHeader {
    param([string]$ModeLabel = 'LIVE')
    $b   = Get-UiStyle 'Bold'
    $w   = Get-UiStyle 'White'
    $m   = Get-UiStyle 'Muted'
    $acc = Get-UiStyle 'Accent'
    $amb = Get-UiStyle 'Amber'
    $grn = Get-UiStyle 'Green'
    $rst = Get-UiStyle 'Reset'

    if ($script:UiInteractive -and $script:UiVtEnabled) {
        try { Clear-Host } catch {}
    }

    $modeColor = switch ($ModeLabel) {
        'DRY-RUN' { $amb }
        'REVERT'  { $acc }
        default   { $grn }
    }
    $leftPlain  = "trim  v$($script:WinOptVersion)"
    $rightPlain = "[ $ModeLabel ]"
    $pad = [math]::Max(2, $script:UiWidth - $leftPlain.Length - $rightPlain.Length)

    Write-UiLine ''
    Write-UiLine ("  $b$w" + 'trim' + "$rst  $m" + "v$($script:WinOptVersion)" + $rst + (' ' * $pad) + "$b$modeColor$rightPlain$rst")
    Write-UiRule
}

function Show-WinOptTelemetry {
    param([object]$Env)
    $m   = Get-UiStyle 'Muted'
    $t   = Get-UiStyle 'Text'
    $dim = Get-UiStyle 'Dim'
    $grn = Get-UiStyle 'Green'
    $rst = Get-UiStyle 'Reset'
    $dot = if ($script:UiVtEnabled) { " $dim$([char]0x00B7)$rst " } else { ' / ' }

    $osShort = ($Env.Caption -replace '^Microsoft\s+', '')
    $cpuShort = ($Env.CpuName -replace '\(R\)|\(TM\)|CPU\s*@.*$|\s+Processor', '' -replace '\s+', ' ').Trim()
    if ($cpuShort.Length -gt 34) { $cpuShort = $cpuShort.Substring(0, 31) + '...' }
    $topo = if ($Env.IsDualCcdX3d) { 'Dual-CCD X3D' } elseif ($Env.IsHybridCpu) { "$($Env.PhysicalCores)C Hybrid" } else { "$($Env.PhysicalCores)C" }

    $form = if ($Env.IsVm) { 'Virtual Machine' } elseif ($Env.IsLaptop -and $Env.IsS0ix) { 'S0ix Laptop' } elseif ($Env.IsLaptop) { 'Laptop' } else { 'Desktop' }
    $pwr  = if ($Env.AcOnline) { 'AC' } else { 'Battery' }
    $acText = if ($Env.AntiCheats.Count -gt 0) { "$grn$($Env.AntiCheats -join ', ') protected$rst" } else { "${m}none detected$rst" }

    Write-UiLine ("  ${m}system     $rst$t$osShort ($($Env.BuildNumber))$dot$cpuShort ($topo)$rst")
    Write-UiLine ("  ${m}hardware   $rst$t$($Env.RamGb) GB RAM$dot$form ($pwr)$dot$acText")
    Write-UiRule
    Write-UiLine ''
}

function Write-UiPhaseStart {
    param([string]$Label)
    $acc = Get-UiStyle 'Accent'
    $t   = Get-UiStyle 'Text'
    $rst = Get-UiStyle 'Reset'
    $ptr = if ($script:UiVtEnabled) { [char]0x25B8 } else { '>' }
    if ($script:UiInteractive -and $script:UiVtEnabled) {
        [Console]::Write("  $acc$ptr$rst  $t$Label$rst")
    }
}

function Write-UiPhaseDone {
    param([string]$Label, [long]$ElapsedMs, [string]$Status = 'OK')
    $grn = Get-UiStyle 'Green'
    $amb = Get-UiStyle 'Amber'
    $m   = Get-UiStyle 'Muted'
    $t   = Get-UiStyle 'Text'
    $rst = Get-UiStyle 'Reset'
    $clr = if ($script:UiVtEnabled -and $script:UiInteractive) { "`r$($script:UiEsc)[K" } else { '' }
    $icon = if ($Status -eq 'WARN') {
        $ic = if ($script:UiVtEnabled) { [char]0x25CB } else { '!' }
        "$amb$ic$rst"
    } else {
        $ic = if ($script:UiVtEnabled) { [char]0x2713 } else { '+' }
        "$grn$ic$rst"
    }
    $timeStr = if ($ElapsedMs -ge 1000) { "{0:N1}s" -f ($ElapsedMs / 1000.0) } else { "$ElapsedMs ms" }
    $pad = [math]::Max(2, ($script:UiWidth - 3) - $Label.Length - $timeStr.Length)
    Write-UiLine ("${clr}  $icon  $t$Label$rst" + (' ' * $pad) + "$m$timeStr$rst")
}

function Write-UiProgressBar {
    param([int]$Current, [int]$Total, [string]$Category)
    if (-not ($script:UiInteractive -and $script:UiVtEnabled)) { return }
    $acc = Get-UiStyle 'Accent'
    $dim = Get-UiStyle 'Dim'
    $m   = Get-UiStyle 'Muted'
    $t   = Get-UiStyle 'Text'
    $rst = Get-UiStyle 'Reset'
    $barW = 24
    $filled = if ($Total -gt 0) { [math]::Floor(($Current / $Total) * $barW) } else { 0 }
    $empty  = $barW - $filled
    $fillCh = [string][char]0x2588
    $emptCh = [string][char]0x2591
    $bar    = "$acc" + ($fillCh * $filled) + "$dim" + ($emptCh * $empty) + $rst
    $cat    = if ($Category.Length -gt 22) { $Category.Substring(0, 19) + '...' } else { $Category }
    $ptr    = [char]0x25B8
    [Console]::Write("`r$($script:UiEsc)[K  $acc$ptr$rst  $bar  $t$Current/$Total$rst  $m$cat$rst")
}

function Show-WinOptExecutiveSummary {
    param(
        [object]$Env,
        [array]$Results,
        [array]$HealthChecks,
        [array]$Advisories,
        [long]$TotalMs,
        [object]$Delta = $null,
        [switch]$IsDryRun
    )
    $b   = Get-UiStyle 'Bold'
    $w   = Get-UiStyle 'White'
    $t   = Get-UiStyle 'Text'
    $m   = Get-UiStyle 'Muted'
    $dim = Get-UiStyle 'Dim'
    $acc = Get-UiStyle 'Accent'
    $grn = Get-UiStyle 'Green'
    $amb = Get-UiStyle 'Amber'
    $red = Get-UiStyle 'Red'
    $rst = Get-UiStyle 'Reset'

    $applied = @($Results | Where-Object { $_.Status -eq 'APPLIED_VERIFIED' -or $_.Status -eq 'WOULD_APPLY' })
    $optimal = @($Results | Where-Object { $_.Status -eq 'ALREADY_OPTIMAL' })
    $skipped = @($Results | Where-Object { $_.Status -like 'SKIPPED_*' })
    $failed  = @($Results | Where-Object { $_.Status -eq 'FAILED_AUTO_ROLLED_BACK' })

    $lbl1 = if ($IsDryRun) { 'WOULD APPLY' } else { 'APPLIED' }
    $c1 = $grn; $c2 = $acc; $c3 = $amb; $c4 = if ($failed.Count -gt 0) { $red } else { $m }

    $tl = if ($script:UiVtEnabled) { [char]0x256D } else { '+' }
    $tr = if ($script:UiVtEnabled) { [char]0x256E } else { '+' }
    $bl = if ($script:UiVtEnabled) { [char]0x2570 } else { '+' }
    $br = if ($script:UiVtEnabled) { [char]0x256F } else { '+' }
    $hz = if ($script:UiVtEnabled) { [string][char]0x2500 } else { '-' }
    $vt = if ($script:UiVtEnabled) { [char]0x2502 } else { '|' }
    $inner = $script:UiWidth - 2

    Write-UiLine ''
    Write-UiLine ("  $dim$tl" + ($hz * $inner) + "$tr$rst")
    $hdrRow = ("   {0,-17}{1,-17}{2,-17}{3,-17} " -f $lbl1, 'OPTIMAL', 'GUARDED', 'ROLLED BACK')
    Write-UiLine ("  $dim$vt$rst$m$hdrRow$rst$dim$vt$rst")
    $v1 = "{0,-17}" -f $applied.Count
    $v2 = "{0,-17}" -f $optimal.Count
    $v3 = "{0,-17}" -f $skipped.Count
    $v4 = "{0,-17}" -f $failed.Count
    Write-UiLine ("  $dim$vt$rst   $b$c1$v1$c2$v2$c3$v3$c4$v4$rst $dim$vt$rst")
    Write-UiLine ("  $dim$bl" + ($hz * $inner) + "$br$rst")
    Write-UiLine ''

    # Compact category breakdown
    Write-UiLine ("  $m$b" + 'CATEGORIES' + $rst)
    $catOrder = @('CPU & Power','Stability','GPU & Display','Input & Audio','Memory & Storage','Maintenance','Network','Shell & UX','Privacy & AI','Security Hygiene','Efficiency & Battery','Edge Policies','Debloat (AppX)','Tasks & Services','Hardware Auto','Opt-In')
    $chk = if ($script:UiVtEnabled) { [char]0x2713 } else { '+' }
    $dot = if ($script:UiVtEnabled) { [char]0x00B7 } else { '/' }
    foreach ($cat in $catOrder) {
        $items = @($Results | Where-Object { $_.Category -eq $cat })
        if ($items.Count -eq 0) { continue }
        $aCnt = @($items | Where-Object { $_.Status -eq 'APPLIED_VERIFIED' -or $_.Status -eq 'WOULD_APPLY' }).Count
        $oCnt = @($items | Where-Object { $_.Status -eq 'ALREADY_OPTIMAL' }).Count
        $sCnt = @($items | Where-Object { $_.Status -like 'SKIPPED_*' }).Count
        $fCnt = @($items | Where-Object { $_.Status -eq 'FAILED_AUTO_ROLLED_BACK' }).Count

        $segs = @()
        if ($aCnt -gt 0) { $verb = if ($IsDryRun) { 'queued' } else { 'applied' }; $segs += "$grn$aCnt $verb$rst" }
        if ($oCnt -gt 0) { $segs += "$m$oCnt optimal$rst" }
        if ($sCnt -gt 0) { $segs += "$amb$sCnt guarded$rst" }
        if ($fCnt -gt 0) { $segs += "$red$fCnt rolled back$rst" }

        $icon = if ($fCnt -gt 0) { "$red!$rst" } elseif ($aCnt -gt 0) { "$grn$chk$rst" } elseif ($oCnt -gt 0) { "$acc$chk$rst" } else { "$dim-$rst" }
        $catPad = "{0,-19}" -f $cat
        Write-UiLine ("    $icon  $t$catPad$rst " + ($segs -join " $dim$dot$rst "))
    }
    Write-UiLine ''

    # 2x3 Compact Health Check Matrix
    Write-UiLine ("  $m$b" + 'POST-FLIGHT HEALTH' + $rst)
    for ($i = 0; $i -lt $HealthChecks.Count; $i += 3) {
        $row = '    '
        for ($j = $i; $j -lt [math]::Min($i + 3, $HealthChecks.Count); $j++) {
            $h = $HealthChecks[$j]
            $label = ($h.Check -replace '^\d+\.\s*', '')
            $ic = switch ($h.Status) {
                'PASS' { "$grn$chk$rst" }
                'WARN' { "$amb!$rst" }
                default { "$red" + 'x' + "$rst" }
            }
            $row += "$ic $t$("{0,-20}" -f $label)$rst"
        }
        Write-UiLine $row
    }

    # Actionable Advisories
    if ($Advisories.Count -gt 0) {
        Write-UiLine ''
        Write-UiLine ("  $m$b" + 'HARDWARE & SYSTEM ADVISORIES (READ-ONLY)' + $rst)
        $ptr = if ($script:UiVtEnabled) { [char]0x25B8 } else { '>' }
        foreach ($a in $Advisories) {
            $ac = if ($a.Severity -eq 'WARN') { $amb } else { $acc }
            $msg = $a.Message
            if ($msg.Length -gt 64) { $msg = $msg.Substring(0, 61) + '...' }
            Write-UiLine ("    $ac$ptr $($a.Id)$rst  $t$msg$rst")
        }
    }

    Write-UiLine ''
    Write-UiRule
    $secStr = "{0:N1}s" -f ($TotalMs / 1000.0)
    Write-UiLine ("  ${m}completed in $w$secStr$rst   ${dim}$dot$rst   ${m}undo anytime:$rst ${t}re-run trim and press [R]$rst")
    if ($Delta -and (-not $IsDryRun)) {
        $ramDiff = [math]::Round(($Delta.PostRamGb - $Delta.PreRamGb), 2)
        $ramSign = if ($ramDiff -gt 0) { "+$ramDiff" } else { "$ramDiff" }
        Write-UiLine ("  ${m}session delta:$rst ${t}RAM $($Delta.PreRamGb) -> $($Delta.PostRamGb) GB ($ramSign GB)$rst  ${dim}$dot$rst  ${t}procs $($Delta.PreProcs) -> $($Delta.PostProcs)$rst")
    }
    if (-not $IsDryRun) {
        Write-UiLine ("  ${m}receipt:$rst ${t}$($script:WinOptLatestRpt)$rst")
    }
}

function Format-WinOptReceipt {
    param(
        [object]$Env,
        [array]$Results,
        [array]$HealthChecks,
        [array]$Advisories,
        [switch]$IsDryRun
    )
    $sb = [System.Text.StringBuilder]::new()
    $sep = '-' * 76
    [void]$sb.AppendLine("trim v$($script:WinOptVersion) Coverage & Safety Receipt  ($(Get-Date -Format 'yyyy-MM-dd HH:mm:ss'))")
    [void]$sb.AppendLine("Mode: $(if ($IsDryRun) { 'DRY-RUN (ZERO WRITES)' } else { 'APPLIED' })")
    [void]$sb.AppendLine($sep)
    [void]$sb.AppendLine("OS       : $($Env.Caption) (Build $($Env.BuildNumber), $($Env.Arch))")
    [void]$sb.AppendLine("Hardware : $($Env.CpuName) | $($Env.RamGb) GB RAM | Laptop=$($Env.IsLaptop) S0ix=$($Env.IsS0ix) VM=$($Env.IsVm)")
    [void]$sb.AppendLine("Guards   : HybridCPU=$($Env.IsHybridCpu) DualCCDX3D=$($Env.IsDualCcdX3d) BitLocker=$($Env.BitLockerActive) RDP=$($Env.IsRdpActive)")
    if ($Env.AntiCheats.Count -gt 0) {
        [void]$sb.AppendLine("AntiCheat: $($Env.AntiCheats -join ', ') (100% preserved)")
    }
    [void]$sb.AppendLine('')

    $applied = @($Results | Where-Object { $_.Status -eq 'APPLIED_VERIFIED' -or $_.Status -eq 'WOULD_APPLY' })
    $optimal = @($Results | Where-Object { $_.Status -eq 'ALREADY_OPTIMAL' })
    $skipped = @($Results | Where-Object { $_.Status -like 'SKIPPED_*' })
    $failed  = @($Results | Where-Object { $_.Status -eq 'FAILED_AUTO_ROLLED_BACK' })

    $verb = if ($IsDryRun) { 'Would Apply' } else { 'Applied & Verified' }
    [void]$sb.AppendLine("SUMMARY ($($Results.Count) evaluated): $verb=$($applied.Count) | Optimal=$($optimal.Count) | Guarded=$($skipped.Count) | RolledBack=$($failed.Count)")
    [void]$sb.AppendLine('')

    if ($applied.Count -gt 0) {
        [void]$sb.AppendLine("$($verb.ToUpper()):")
        foreach ($r in $applied) { [void]$sb.AppendLine("  [$($r.Id)] $($r.Name) -> $($r.Reason)") }
        [void]$sb.AppendLine('')
    }
    if ($skipped.Count -gt 0) {
        [void]$sb.AppendLine('GUARDED / SKIPPED:')
        foreach ($r in $skipped) { [void]$sb.AppendLine("  [$($r.Id)] $($r.Name) -> $($r.Reason)") }
        [void]$sb.AppendLine('')
    }
    if ($failed.Count -gt 0) {
        [void]$sb.AppendLine('AUTO-ROLLED BACK (ZERO DAMAGE):')
        foreach ($r in $failed) { [void]$sb.AppendLine("  [$($r.Id)] $($r.Name) -> $($r.Reason)") }
        [void]$sb.AppendLine('')
    }

    [void]$sb.AppendLine('POST-FLIGHT HEALTH:')
    foreach ($h in $HealthChecks) {
        [void]$sb.AppendLine(("  [{0,-4}] {1,-22} {2}" -f $h.Status, $h.Check, $h.Detail))
    }
    [void]$sb.AppendLine('')

    if ($Advisories.Count -gt 0) {
        [void]$sb.AppendLine('READ-ONLY ADVISORIES:')
        foreach ($a in $Advisories) { [void]$sb.AppendLine("  [$($a.Id)/$($a.Severity)] $($a.Message)") }
        [void]$sb.AppendLine('')
    }

    [void]$sb.AppendLine('Excluded by design: Defender/WU/VBS/HVCI/Store/GameBar removal, bcdedit, HPET/C-state hacks, bbr2, Pagefile off, MouseDataQueueSize.')
    [void]$sb.AppendLine('Revert: Re-run trim in Admin PowerShell and press [R] (or pass -Revert)')
    return $sb.ToString()
}

function Invoke-WinOptPreFlightPrompt {
    param([int]$TweakCount)
    if ($Yes -or $DryRun -or $Revert -or $Check -or $Repair -or $Bench -or $Gui -or (-not $script:UiInteractive)) { return 'Apply' }
    $b   = Get-UiStyle 'Bold'
    $w   = Get-UiStyle 'White'
    $m   = Get-UiStyle 'Muted'
    $grn = Get-UiStyle 'Green'
    $rst = Get-UiStyle 'Reset'

    Restore-WinOptCursor
    Write-UiLine ''
    Write-UiLine ("  ${m}Ready to evaluate $w$TweakCount$m safe optimizations (100% reversible, zero security/update/anti-cheat changes).$rst")
    Write-UiLine ("  $b$grn[Enter]$rst ${w}Optimize$rst  $b$w[D]$rst ${m}Dry-Run$rst  $b$w[C]$rst ${m}Drift$rst  $b$w[B]$rst ${m}Bench$rst  $b$w[G]$rst ${m}GUI$rst  $b$w[R]$rst ${m}Revert$rst  $b$w[Q]$rst ${m}Cancel$rst")

    while ($true) {
        $key = [Console]::ReadKey($true)
        switch ($key.Key) {
            'Enter'  { Write-UiLine ''; if ($script:UiVtEnabled) { [Console]::Write("$($script:UiEsc)[?25l") }; return 'Apply' }
            'Y'      { Write-UiLine ''; if ($script:UiVtEnabled) { [Console]::Write("$($script:UiEsc)[?25l") }; return 'Apply' }
            'D'      { Write-UiLine ''; if ($script:UiVtEnabled) { [Console]::Write("$($script:UiEsc)[?25l") }; return 'DryRun' }
            'C'      { Write-UiLine ''; if ($script:UiVtEnabled) { [Console]::Write("$($script:UiEsc)[?25l") }; return 'Check' }
            'B'      { Write-UiLine ''; if ($script:UiVtEnabled) { [Console]::Write("$($script:UiEsc)[?25l") }; return 'Bench' }
            'G'      { Write-UiLine ''; return 'Gui' }
            'R'      { Write-UiLine ''; if ($script:UiVtEnabled) { [Console]::Write("$($script:UiEsc)[?25l") }; return 'Revert' }
            'Q'      { Write-UiLine ("`n  ${m}Cancelled. No changes were made.$rst"); return 'Cancel' }
            'N'      { Write-UiLine ("`n  ${m}Cancelled. No changes were made.$rst"); return 'Cancel' }
            'Escape' { Write-UiLine ("`n  ${m}Cancelled. No changes were made.$rst"); return 'Cancel' }
        }
    }
}

function Invoke-WinOptInteractiveFooter {
    param([string]$ReceiptText, [array]$Advisories = @(), [hashtable[]]$AllTweaks = @(), [object]$Env = $null, [switch]$IsDryRun)
    if ($Yes -or (-not $script:UiInteractive)) { return }
    $b   = Get-UiStyle 'Bold'
    $w   = Get-UiStyle 'White'
    $t   = Get-UiStyle 'Text'
    $m   = Get-UiStyle 'Muted'
    $grn = Get-UiStyle 'Green'
    $acc = Get-UiStyle 'Accent'
    $amb = Get-UiStyle 'Amber'
    $rst = Get-UiStyle 'Reset'

    $actionable = @()
    if (-not $IsDryRun -and $Advisories.Count -gt 0 -and $AllTweaks.Count -gt 0 -and $null -ne $Env) {
        try { $actionable = @(Get-WinOptActionableAdvisories -Advisories $Advisories -AllTweaks $AllTweaks -Env $Env) } catch { $actionable = @() }
    }

    Write-UiLine ''
    $advHint  = if ($Advisories.Count -gt 0) { "   $b$w[A]$rst ${m}Advisories$rst" } else { '' }
    $fixHint  = if ($actionable.Count -gt 0) { "   $b$grn[F]$rst ${m}Fix $($actionable.Count) advisory opt-in(s)$rst" } else { '' }
    $openHint = if (-not $IsDryRun) { "   $b$w[O]$rst ${m}Open report$rst" } else { '' }
    $rebHint  = if (-not $IsDryRun) { "   $b$w[R]$rst ${m}Reboot now$rst" } else { '' }
    Write-UiLine ("  $b$w[L]$rst ${m}Full log$rst$advHint$fixHint$openHint$rebHint   $b$w[Q]$rst ${m}Exit$rst")

    while ($true) {
        $key = [Console]::ReadKey($true)
        switch ($key.Key) {
            'A' {
                if ($Advisories.Count -gt 0) {
                    Write-UiLine ''
                    Write-UiLine ("  $m$b" + 'FULL ADVISORY DETAILS' + $rst)
                    foreach ($a in $Advisories) {
                        $ac = if ($a.Severity -eq 'WARN') { $amb } else { $acc }
                        Write-UiLine ("  $ac[$($a.Id)/$($a.Severity)]$rst $t$($a.Message)$rst")
                    }
                    Write-UiLine ("`n  $b$w[L]$rst ${m}Full log$rst$fixHint$openHint$rebHint   $b$w[Q]$rst ${m}Exit$rst")
                }
            }
            'F' {
                if ($actionable.Count -gt 0 -and -not $IsDryRun) {
                    Write-UiLine ''
                    Write-UiLine ("  $m$b" + 'ACTIONABLE ADVISORY OPT-INS (100% REVERSIBLE)' + $rst)
                    foreach ($item in $actionable) {
                        Write-UiLine ("    $acc[$($item.AdvisoryId) -> $($item.TweakId)]$rst $t$($item.Name)$rst")
                    }
                    Write-UiLine ("`n  $grn" + "Apply these $($actionable.Count) recommended opt-in(s) now? [Y/N]" + $rst)
                    $c = [Console]::ReadKey($true)
                    if ($c.Key -eq 'Y') {
                        $fixRes = @()
                        foreach ($item in $actionable) {
                            $r = Invoke-WinOptTweak -Tweak $item.Tweak -Env $Env -IsDryRun:$false
                            $fixRes += $r
                            $stCol = if ($r.Status -eq 'APPLIED_VERIFIED') { $grn } else { $amb }
                            Write-UiLine ("    $stCol[$($r.Id)] $($r.Status)$rst ${m}($($r.Reason))$rst")
                        }
                        Save-WinOptManifest -Env $Env -Results $fixRes
                        $actionable = @()
                        $fixHint = ''
                        Write-UiLine ("  ${grn}Applied advisory opt-ins cleanly.$rst")
                    } else {
                        Write-UiLine ("  ${m}Cancelled.$rst")
                    }
                    Write-UiLine ("`n  $b$w[L]$rst ${m}Full log$rst$advHint$openHint$rebHint   $b$w[Q]$rst ${m}Exit$rst")
                }
            }
            'L' {
                Write-UiLine ''
                Write-UiLine $ReceiptText
                Write-UiLine ("  $b$w[O]$rst ${m}Open report$rst   $b$w[R]$rst ${m}Reboot now$rst   $b$w[Q]$rst ${m}Exit$rst")
            }
            'O' {
                if (-not $IsDryRun -and (Test-Path $script:WinOptLatestRpt)) {
                    Start-Process notepad.exe -ArgumentList "`"$($script:WinOptLatestRpt)`""
                }
            }
            'R' {
                if (-not $IsDryRun) {
                    Write-UiLine ("`n  $amb" + 'Restart this PC now? [Y/N]' + $rst)
                    $c = [Console]::ReadKey($true)
                    if ($c.Key -eq 'Y') {
                        Restart-Computer -Force
                        return
                    }
                    Write-UiLine ("  ${m}Reboot cancelled.$rst")
                }
            }
            'Q'      { return }
            'Enter'  { return }
            'Escape' { return }
        }
    }
}

function Show-WinOptGui {
    param([hashtable[]]$AllTweaks, [object]$Env)
    Add-Type -AssemblyName PresentationFramework -ErrorAction Stop
    [xml]$xaml = @"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="trim v$($script:WinOptVersion)" Height="600" Width="800"
        WindowStartupLocation="CenterScreen" Background="#0D1117" Foreground="#E6EDF3"
        FontFamily="Segoe UI">
  <Window.Resources>
    <Style TargetType="Button">
      <Setter Property="Background" Value="#21262D"/>
      <Setter Property="Foreground" Value="#E6EDF3"/>
      <Setter Property="BorderBrush" Value="#30363D"/>
      <Setter Property="BorderThickness" Value="1"/>
      <Setter Property="Padding" Value="14,7"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border Background="{TemplateBinding Background}" BorderBrush="{TemplateBinding BorderBrush}" BorderThickness="{TemplateBinding BorderThickness}" CornerRadius="6" Padding="{TemplateBinding Padding}">
              <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
            </Border>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
  </Window.Resources>
  <Grid Margin="20">
    <Grid.RowDefinitions>
      <RowDefinition Height="Auto"/>
      <RowDefinition Height="*"/>
      <RowDefinition Height="Auto"/>
    </Grid.RowDefinitions>
    <StackPanel Grid.Row="0" Margin="0,0,0,14">
      <StackPanel Orientation="Horizontal">
        <TextBlock Text="trim" FontSize="22" FontWeight="SemiBold" Foreground="#F0F6FC"/>
        <TextBlock Text="  v$($script:WinOptVersion)" FontSize="14" Foreground="#8B949E" VerticalAlignment="Bottom" Margin="0,0,0,2"/>
      </StackPanel>
      <TextBlock Name="EnvSummary" FontSize="12" Foreground="#8B949E" Margin="0,6,0,0"/>
    </StackPanel>
    <Border Grid.Row="1" Background="#161B22" BorderBrush="#30363D" BorderThickness="1" CornerRadius="8" Padding="6">
      <ListBox Name="OptList" Background="Transparent" Foreground="#E6EDF3" BorderThickness="0"/>
    </Border>
    <StackPanel Grid.Row="2" Orientation="Horizontal" HorizontalAlignment="Right" Margin="0,14,0,0">
      <Button Name="BtnDryRun" Content="Dry-Run Preview" Width="136" Height="36" Margin="0,0,8,0"/>
      <Button Name="BtnRevert" Content="Revert All" Width="108" Height="36" Margin="0,0,8,0"/>
      <Button Name="BtnApply"  Content="Optimize Now" Width="136" Height="36" Background="#238636" BorderBrush="#2EA043" Foreground="#FFFFFF" FontWeight="SemiBold"/>
    </StackPanel>
  </Grid>
</Window>
"@
    $reader = New-Object System.Xml.XmlNodeReader $xaml
    $win = [Windows.Markup.XamlReader]::Load($reader)
    $win.FindName('EnvSummary').Text = "$($Env.Caption) (Build $($Env.BuildNumber))  |  $($Env.CpuName)  |  $($Env.RamGb) GB RAM  |  Laptop=$($Env.IsLaptop)"
    $list = $win.FindName('OptList')
    $cbMap = @{}
    foreach ($t in $AllTweaks) {
        $cb = New-Object System.Windows.Controls.CheckBox
        $cb.Content = "[$($t.Tier)]  $($t.Id)  $($t.Name)"
        $cb.IsChecked = ($t.Tier -ne 'Tier2B')
        $cb.Foreground = [Windows.Media.Brushes]::Gainsboro
        $cb.Margin = '6,4,6,4'
        [void]$list.Items.Add($cb)
        $cbMap[$t.Id] = $cb
    }
    $script:GuiAction = $null
    $win.FindName('BtnDryRun').Add_Click({ $script:GuiAction = 'DryRun'; $win.Close() })
    $win.FindName('BtnRevert').Add_Click({ $script:GuiAction = 'Revert'; $win.Close() })
    $win.FindName('BtnApply').Add_Click({ $script:GuiAction = 'Apply'; $win.Close() })
    [void]$win.ShowDialog()
    $selectedIds = @($cbMap.Keys | Where-Object { $cbMap[$_].IsChecked })
    return [PSCustomObject]@{ Action = $script:GuiAction; SelectedIds = $selectedIds }
}

function Invoke-WinOptMain {
    Initialize-WinOptUi
    $totalSw = [System.Diagnostics.Stopwatch]::StartNew()

    try {
        if ($Help) {
            Show-WinOptHeader -ModeLabel 'HELP'
            Write-UiLine '  Run in Administrator PowerShell:'
            Write-UiLine '    irm https://raw.githubusercontent.com/patricklfds/trim/main/dist/trim.ps1 | iex'
            Write-UiLine '  Flags (via scriptblock): -DryRun -Check -Repair -Bench -LaptopDc -Gui -Revert -OptIn ID1,ID2 -Yes'
            Write-UiLine ''
            return 0
        }

        $modeLabel = if ($Revert) { 'REVERT' } elseif ($Check) { 'CHECK' } elseif ($Bench) { 'BENCH' } elseif ($DryRun) { 'DRY-RUN' } else { 'LIVE' }
        Show-WinOptHeader -ModeLabel $modeLabel

        if (-not $DryRun -and -not $Check -and -not $Bench -and -not (Test-WinOptIsAdmin)) {
            Write-UiLine ("  $(Get-UiStyle 'Red')Administrator privileges required.$(Get-UiStyle 'Reset')")
            Write-UiLine ("  $(Get-UiStyle 'Muted')Right-click Start -> Terminal (Admin) or PowerShell (Admin), then run:$(Get-UiStyle 'Reset')")
            Write-UiLine ("  $(Get-UiStyle 'Text')irm https://raw.githubusercontent.com/patricklfds/trim/main/dist/trim.ps1 | iex$(Get-UiStyle 'Reset')")
            Write-UiLine ''
            return 2
        }

        if (-not (Enter-WinOptMutex)) {
            Write-UiLine ("  $(Get-UiStyle 'Red')Another instance of trim is already running.$(Get-UiStyle 'Reset')")
            return 3
        }

        # Phase 1: Hardware & OS probe
        $sw = [System.Diagnostics.Stopwatch]::StartNew()
        Write-UiPhaseStart 'Probing hardware, OS, and safety guards...'
        $envInfo = Get-WinOptEnvironment
        $sw.Stop()
        Show-WinOptTelemetry -Env $envInfo
        Write-UiPhaseDone -Label 'Hardware & safety probe' -ElapsedMs $sw.ElapsedMilliseconds

        if ($envInfo.IsServer) {
            Write-UiLine ("  $(Get-UiStyle 'Red')Abort: Windows Server is not supported.$(Get-UiStyle 'Reset')")
            return 4
        }
        if ($envInfo.IsSMode) {
            Write-UiLine ("  $(Get-UiStyle 'Red')Abort: Windows S Mode is not supported.$(Get-UiStyle 'Reset')")
            return 4
        }
        if ($envInfo.IsEnterpriseManaged -and -not $ForceEnterprise -and -not $DryRun) {
            Write-UiLine ("  $(Get-UiStyle 'Red')Abort: Corporate Domain/Entra/Intune MDM device detected. Pass -ForceEnterprise to override.$(Get-UiStyle 'Reset')")
            return 4
        }

        $allTweaks = @(Get-WinOptTier1Tweaks) + @(Get-WinOptTier2Tweaks)
        $defaultCount = @($allTweaks | Where-Object { $_.Tier -eq 'Tier1' -or $_.Tier -eq 'Tier2A' }).Count

        $choice = Invoke-WinOptPreFlightPrompt -TweakCount $defaultCount
        if ($choice -eq 'Cancel') { return 0 }
        if ($choice -eq 'DryRun') { $DryRun = $true }
        elseif ($choice -eq 'Check') { $Check = $true }
        elseif ($choice -eq 'Bench') { $Bench = $true }
        elseif ($choice -eq 'Revert') { $Revert = $true }
        elseif ($choice -eq 'Gui') { $Gui = $true }

        if ($Bench) {
            $sw.Restart()
            Write-UiPhaseStart 'Collecting local system telemetry & DNS RTT...'
            $b = Get-WinOptBenchmark -SkipPing:$Offline
            $sw.Stop()
            Write-UiPhaseDone -Label 'Local benchmark complete' -ElapsedMs $sw.ElapsedMilliseconds
            $m = Get-UiStyle 'Muted'; $t = Get-UiStyle 'Text'; $grn = Get-UiStyle 'Green'; $bSt = Get-UiStyle 'Bold'; $rst = Get-UiStyle 'Reset'
            Write-UiLine ''
            Write-UiLine ("  ${m}processes  $rst$t$($b.Processes) procs / $($b.Threads) threads / $($b.Handles) handles$rst")
            Write-UiLine ("  ${m}memory     $rst$t$($b.MemoryText)$rst")
            Write-UiLine ("  ${m}last boot  $rst$t$($b.BootText)$rst")
            Write-UiLine ("  ${m}network    $rst$t$($b.GatewayText)$rst")
            if ($b.PSObject.Properties['DnsText'] -and $b.DnsText) {
                Write-UiLine ("  ${m}dns rtt    $rst$t$($b.DnsText)$rst")
            }
            $prevBench = Read-WinOptJsonSafe -Path $script:WinOptBenchBase
            if ($null -ne $prevBench) {
                Write-UiLine ''
                $ts = if ($prevBench.PSObject.Properties['CapturedAt'] -and $prevBench.CapturedAt) { ([datetime]$prevBench.CapturedAt).ToString('yyyy-MM-dd HH:mm') } else { 'baseline' }
                Write-UiLine ("  $m$bSt" + "BEFORE vs. NOW  (baseline: $ts)" + $rst)
                $rows = @(
                    @{ L='Processes';      Old=$prevBench.Processes;       New=$b.Processes;       U='';   Dec=0 },
                    @{ L='Threads';        Old=$prevBench.Threads;         New=$b.Threads;         U='';   Dec=0 },
                    @{ L='Used RAM';       Old=$prevBench.UsedRamGb;       New=$b.UsedRamGb;       U=' GB'; Dec=2 },
                    @{ L='Last Boot';      Old=$prevBench.BootSec;         New=$b.BootSec;         U=' s';  Dec=1 },
                    @{ L='Gateway Jitter'; Old=$prevBench.GatewayJitterMs; New=$b.GatewayJitterMs; U=' ms'; Dec=2 },
                    @{ L='Active DNS RTT'; Old=$prevBench.ActiveDnsMs;     New=$b.ActiveDnsMs;     U=' ms'; Dec=1 }
                )
                foreach ($row in $rows) {
                    if ($null -eq $row.Old -or $null -eq $row.New) { continue }
                    $d = [math]::Round(([double]$row.New - [double]$row.Old), $row.Dec)
                    $sign = if ($d -gt 0) { '+' } else { '' }
                    $col = if ($d -lt 0) { $grn } else { $m }
                    Write-UiLine ("    {0,-16} {1,-12} -> {2,-12} {3}{4}{5}{6}" -f $row.L, "$($row.Old)$($row.U)", "$($row.New)$($row.U)", $col, "$sign$d$($row.U)", $rst, '')
                }
            } elseif (Test-WinOptIsAdmin) {
                try {
                    Initialize-WinOptStorage
                    Save-WinOptJsonAtomic -Path $script:WinOptBenchBase -Data $b
                    Write-UiLine ("`n  ${m}Saved pre-trim benchmark baseline. Re-run trim -Bench after optimizing & rebooting to see Before/After deltas.$rst")
                } catch {}
            }
            Write-UiLine ''
            return 0
        }

        if ($Check -or $Repair) {
            $sw.Restart()
            Write-UiPhaseStart 'Checking Windows Update drift against manifest...'
            $drift = Invoke-WinOptDriftCheck -AllTweaks $allTweaks -Env $envInfo
            $sw.Stop()
            if (-not $drift.HasManifest) {
                Write-UiPhaseDone -Label 'No previous trim manifest found (run trim first)' -ElapsedMs $sw.ElapsedMilliseconds -Status 'WARN'
                return 0
            }
            $dCnt = $drift.Drifted.Count
            Write-UiPhaseDone -Label "Drift check complete ($($drift.IntactCount) intact, $dCnt drifted)" -ElapsedMs $sw.ElapsedMilliseconds -Status $(if ($dCnt -gt 0) { 'WARN' } else { 'OK' })
            if ($drift.OsBuildChanged) {
                Write-UiLine ("  $(Get-UiStyle 'Amber')OS build changed since last apply ($($drift.ManifestBuild) -> $($drift.CurrentBuild)).$(Get-UiStyle 'Reset')")
            }
            foreach ($d in $drift.Drifted) {
                Write-UiLine ("    $(Get-UiStyle 'Amber')[$($d.Id)] $($d.Name) -> $($d.Reason)$(Get-UiStyle 'Reset')")
            }
            if ($Repair -and $dCnt -gt 0) {
                $driftedIds = @($drift.Drifted | Select-Object -ExpandProperty Id)
                $repTweaks = @($allTweaks | Where-Object { $driftedIds -contains $_.Id })
                $repRes = @()
                foreach ($rt in $repTweaks) { $repRes += Invoke-WinOptTweak -Tweak $rt -Env $envInfo }
                Save-WinOptManifest -Env $envInfo -Results $repRes
                Write-UiLine ("  $(Get-UiStyle 'Green')Re-trimmed $($repRes.Count) drifted item(s).$(Get-UiStyle 'Reset')")
            }
            Write-UiLine ''
            return 0
        }

        if ($Gui) {
            Restore-WinOptCursor
            $guiRes = Show-WinOptGui -AllTweaks $allTweaks -Env $envInfo
            if ($null -eq $guiRes.Action) { return 0 }
            if ($guiRes.Action -eq 'Revert') { $Revert = $true }
            elseif ($guiRes.Action -eq 'DryRun') { $DryRun = $true }
            $allTweaks = @($allTweaks | Where-Object { $guiRes.SelectedIds -contains $_.Id })
        }

        if ($Revert) {
            $sw.Restart()
            Write-UiPhaseStart 'Restoring system to pre-trim baseline...'
            $rev = Invoke-WinOptRevertAll -AllTweaks $allTweaks -Env $envInfo
            $sw.Stop()
            Write-UiPhaseDone -Label "Reverted $($rev.Count) baseline item(s)" -ElapsedMs $sw.ElapsedMilliseconds
            Write-UiLine ''
            Write-UiLine ("  $(Get-UiStyle 'Green')System restored cleanly. Restart recommended.$(Get-UiStyle 'Reset')")
            Invoke-WinOptInteractiveFooter -ReceiptText ($rev | Format-Table -AutoSize | Out-String) -IsDryRun:$false
            return 0
        }

        $optSet = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
        foreach ($o in $OptIn) {
            foreach ($tok in ($o -split ',')) {
                if (-not [string]::IsNullOrWhiteSpace($tok)) { [void]$optSet.Add($tok.Trim()) }
            }
        }
        if ($LaptopDc) {
            foreach ($dcId in @('EFF-DC-02','EFF-DC-03','EFF-DC-05','EFF-DC-07','EFF-DC-09','OPT-EFF-01','OPT-EFF-02','OPT-EFF-04')) { [void]$optSet.Add($dcId) }
        }
        $runTweaks = @($allTweaks | Where-Object {
            ($_.Tier -eq 'Tier1') -or ($_.Tier -eq 'Tier2A') -or ($AllOptIn) -or ($optSet.Contains($_.Id))
        })

        # Phase 2: Pre-flight health baseline (reuses Probe cache for speed) + lightweight RAM/proc snapshot
        $sw.Restart()
        Write-UiPhaseStart 'Capturing pre-flight health baseline...'
        $preHealth = Get-WinOptHealthSnapshot -Env $envInfo -UseCache
        $preProcs = ([System.Diagnostics.Process]::GetProcesses()).Count
        $preOsMem = Get-CimInstance Win32_OperatingSystem
        $preRamGb = [math]::Round((($preOsMem.TotalVisibleMemorySize - $preOsMem.FreePhysicalMemory) / 1MB), 2)
        $sw.Stop()
        Write-UiPhaseDone -Label 'Pre-flight health baseline' -ElapsedMs $sw.ElapsedMilliseconds

        # Phase 3: Restore Point + First-Touch Before/After Benchmark Baseline
        $rpRes = [PSCustomObject]@{ Created = $false; Reason = 'Dry-run' }
        $sw.Restart()
        if (-not $DryRun) {
            Initialize-WinOptStorage
            if (-not (Test-Path $script:WinOptBenchBase)) {
                try { Save-WinOptJsonAtomic -Path $script:WinOptBenchBase -Data (Get-WinOptBenchmark -SkipPing:$Offline) } catch {}
            }
            Write-UiPhaseStart 'Creating pre-flight System Restore Point...'
            $rpRes = New-WinOptRestorePoint -Skip:$SkipRestorePoint
            $sw.Stop()
            $rpStat = if ($rpRes.Created) { 'OK' } else { 'WARN' }
            $rpLbl  = if ($rpRes.Created) { 'System Restore Point created' } else { 'System Restore skipped (JSON rollback active)' }
            Write-UiPhaseDone -Label $rpLbl -ElapsedMs $sw.ElapsedMilliseconds -Status $rpStat
        } else {
            $sw.Stop()
            Write-UiPhaseDone -Label 'Dry-run mode (zero system writes)' -ElapsedMs $sw.ElapsedMilliseconds
        }

        # Phase 4: Evaluate & apply tweaks with live in-place progress bar
        $sw.Restart()
        $results = [System.Collections.Generic.List[object]]::new()
        $idx = 0
        foreach ($t in $runTweaks) {
            $idx++
            Write-UiProgressBar -Current $idx -Total $runTweaks.Count -Category $t.Category
            $res = Invoke-WinOptTweak -Tweak $t -Env $envInfo -IsDryRun:$DryRun
            $results.Add($res)
        }
        $sw.Stop()
        $aCnt = @($results | Where-Object { $_.Status -eq 'APPLIED_VERIFIED' -or $_.Status -eq 'WOULD_APPLY' }).Count
        $oCnt = @($results | Where-Object { $_.Status -eq 'ALREADY_OPTIMAL' }).Count
        $sCnt = @($results | Where-Object { $_.Status -like 'SKIPPED_*' }).Count
        $verb = if ($DryRun) { 'Evaluated' } else { 'Verified' }
        Write-UiPhaseDone -Label "$verb $($runTweaks.Count) tweaks ($aCnt active, $oCnt optimal, $sCnt guarded)" -ElapsedMs $sw.ElapsedMilliseconds

        # Phase 5: Post-flight health & advisories
        $sw.Restart()
        Write-UiPhaseStart 'Running 6-point health verification & advisories...'
        $postHealth = Get-WinOptHealthSnapshot -Env $envInfo -UseCache:$DryRun
        $healthDelta = Compare-WinOptHealth -Pre $preHealth -Post $postHealth -RestoreResult $rpRes -IsDryRun:$DryRun
        $advisories = Get-WinOptAdvisories -Env $envInfo
        $postProcs = ([System.Diagnostics.Process]::GetProcesses()).Count
        $postOsMem = Get-CimInstance Win32_OperatingSystem
        $postRamGb = [math]::Round((($postOsMem.TotalVisibleMemorySize - $postOsMem.FreePhysicalMemory) / 1MB), 2)
        $deltaObj = [PSCustomObject]@{ PreProcs = $preProcs; PostProcs = $postProcs; PreRamGb = $preRamGb; PostRamGb = $postRamGb }
        $sw.Stop()
        Write-UiPhaseDone -Label '6-point health verification & advisories' -ElapsedMs $sw.ElapsedMilliseconds

        $totalSw.Stop()
        $receipt = Format-WinOptReceipt -Env $envInfo -Results $results.ToArray() -HealthChecks $healthDelta -Advisories $advisories -IsDryRun:$DryRun

        if (-not $DryRun) {
            Save-WinOptManifest -Env $envInfo -Results $results.ToArray()
            [System.IO.File]::WriteAllText($script:WinOptLatestRpt, $receipt, [System.Text.UTF8Encoding]::new($false))
        }

        Show-WinOptExecutiveSummary -Env $envInfo -Results $results.ToArray() -HealthChecks $healthDelta -Advisories $advisories -TotalMs $totalSw.ElapsedMilliseconds -Delta $deltaObj -IsDryRun:$DryRun
        Invoke-WinOptInteractiveFooter -ReceiptText $receipt -Advisories $advisories -AllTweaks $allTweaks -Env $envInfo -IsDryRun:$DryRun
        return 0
    } catch {
        Restore-WinOptCursor
        Write-UiLine ''
        Write-UiLine ("  $(Get-UiStyle 'Red')Unexpected error: $($_.Exception.Message)$(Get-UiStyle 'Reset')")
        if ($script:UiInteractive -and -not $Yes) {
            Write-UiLine ("  $(Get-UiStyle 'Muted')Press any key to exit...$(Get-UiStyle 'Reset')")
            try { [void][Console]::ReadKey($true) } catch {}
        }
        return 1
    } finally {
        Restore-WinOptCursor
        Exit-WinOptMutex
    }
}

# Entrypoint guard so tests can dot-source and irm|iex never kills the caller's PowerShell window
if (-not $env:WINOPT_TEST_MODE) {
    $exitCode = Invoke-WinOptMain
    if ($PSCommandPath) {
        exit $exitCode
    }
}

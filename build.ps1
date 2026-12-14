#requires -Version 5.1
# Bundles modular src/00..07*.ps1 into dist/trim.ps1 and dist/trim.cmd
# and executes Gate 1 Static Verification (AST parse, encoding/CRLF, safety-boundary lint, AMSI hygiene).

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$root = $PSScriptRoot
$srcDir = Join-Path $root 'src'
$distDir = Join-Path $root 'dist'
if (-not (Test-Path $distDir)) { New-Item -Path $distDir -ItemType Directory -Force | Out-Null }

$psFiles = @(Get-ChildItem -Path $srcDir -Filter '*.ps1' | Sort-Object Name)
if ($psFiles.Count -eq 0) { throw "No source .ps1 files found in $srcDir" }

$sb = [System.Text.StringBuilder]::new()
foreach ($f in $psFiles) {
    $content = [System.IO.File]::ReadAllText($f.FullName, [System.Text.UTF8Encoding]::new($false))
    # Normalize to CRLF
    $content = $content -replace "`r?`n", "`r`n"
    if ($f.Name -ne '00-Header.ps1') {
        [void]$sb.AppendLine('')
        [void]$sb.AppendLine("# ===========================================================================")
        [void]$sb.AppendLine("# MODULE: $($f.Name)")
        [void]$sb.AppendLine("# ===========================================================================")
    }
    [void]$sb.Append($content.TrimEnd())
    [void]$sb.Append("`r`n")
}

$psPayload = $sb.ToString()
$psOutPath = Join-Path $distDir 'trim.ps1'
$utf8NoBom = [System.Text.UTF8Encoding]::new($false)
[System.IO.File]::WriteAllText($psOutPath, $psPayload, $utf8NoBom)

$headerPath = Join-Path $srcDir 'PolyglotHeader.cmd'
$headerText = [System.IO.File]::ReadAllText($headerPath, $utf8NoBom) -replace "`r?`n", "`r`n"
$cmdOutPath = Join-Path $distDir 'trim.cmd'
[System.IO.File]::WriteAllText($cmdOutPath, ($headerText + $psPayload), $utf8NoBom)

Write-Host "[BUILD] Emitted $psOutPath ($([math]::Round((Get-Item $psOutPath).Length / 1KB, 1)) KB)" -ForegroundColor Cyan
Write-Host "[BUILD] Emitted $cmdOutPath ($([math]::Round((Get-Item $cmdOutPath).Length / 1KB, 1)) KB)" -ForegroundColor Cyan

# ===========================================================================
# GATE 1: STATIC VERIFICATION & HARD SAFETY-BOUNDARY LINT
# ===========================================================================
$failures = [System.Collections.Generic.List[string]]::new()

# 1.1 PowerShell 5.1 AST Parse
$tokens = $null
$parseErrors = $null
[void][System.Management.Automation.Language.Parser]::ParseFile($psOutPath, [ref]$tokens, [ref]$parseErrors)
if ($parseErrors -and $parseErrors.Count -gt 0) {
    foreach ($e in $parseErrors) { $failures.Add("AST Parse Error line $($e.Extent.StartLineNumber): $($e.Message)") }
}

# 1.2 UTF-8 No-BOM + CRLF verification on both dist artifacts
foreach ($artifact in @($psOutPath, $cmdOutPath)) {
    $bytes = [System.IO.File]::ReadAllBytes($artifact)
    if ($bytes.Length -ge 3 -and $bytes[0] -eq 0xEF -and $bytes[1] -eq 0xBB -and $bytes[2] -eq 0xBF) {
        $failures.Add("Encoding Error: $artifact has UTF-8 BOM (must be UTF-8 without BOM)")
    }
    $txt = [System.IO.File]::ReadAllText($artifact, $utf8NoBom)
    if ($txt -match '(?<!\r)\n') {
        $failures.Add("Line-ending Error: $artifact contains bare LF (must be CRLF)")
    }
}

# 1.3 Hard Safety-Boundary & AMSI Hygiene Forbidden-Pattern Lint
$forbidden = @(
    @{ Name = 'Invalid powercfg SUB_PCIE';          Pattern = '\bSUB_PCIE\b' },
    @{ Name = 'Unsafe memoryusage 2';               Pattern = 'fsutil.*memoryusage\s+2' },
    @{ Name = 'Unsafe bbr2 enable';                 Pattern = 'congestionprovider\s*=\s*bbr2' },
    @{ Name = 'Unsafe EnableLUA=0';                 Pattern = 'EnableLUA\s*=\s*0' },
    @{ Name = 'Unsafe GlobalUserDisabled';          Pattern = 'GlobalUserDisabled' },
    @{ Name = 'Unsafe bcdedit write';               Pattern = '\bbcdedit(\.exe)?\s+/(set|deletevalue)' },
    @{ Name = 'Unsafe EncodedCommand (AMSI)';       Pattern = '-EncodedCommand\b' },
    @{ Name = 'Deprecated VBScript UAC';            Pattern = 'getadmin\.vbs' },
    @{ Name = 'Unsafe WMI Win32_PowerSettingDataIndex'; Pattern = 'Win32_PowerSettingDataIndex' },
    @{ Name = 'Unsafe WaitToKillServiceTimeout=3000'; Pattern = 'WaitToKillServiceTimeout.*3000' },
    @{ Name = 'Dynamic module scope trap (.GetNewClosure)'; Pattern = '\.GetNewClosure\s*\(' },
    @{ Name = 'AMSI-risky DeviceIoControl P/Invoke'; Pattern = '\bDeviceIoControl\b' },
    @{ Name = 'AMSI-risky nvapi_QueryInterface'; Pattern = '\bnvapi_QueryInterface\b' },
    @{ Name = 'AMSI-risky ntdll P/Invoke'; Pattern = 'DllImport\s*\(\s*"ntdll' },
    @{ Name = 'Unsafe BingSearch background block'; Pattern = 'Microsoft\.BingSearch_8wekyb3d8bbwe' }
)

foreach ($rule in $forbidden) {
    if ($psPayload -match $rule.Pattern) {
        $failures.Add("Safety/AMSI Lint Failed [$($rule.Name)]: matched /$($rule.Pattern)/ in trim.ps1")
    }
}

# 1.4 Verify Polyglot marker exists in trim.cmd
$cmdRaw = [System.IO.File]::ReadAllText($cmdOutPath, $utf8NoBom)
if ($cmdRaw.IndexOf('# <<<TRIM_PS1_START>>>') -lt 0) {
    $failures.Add('Polyglot marker # <<<TRIM_PS1_START>>> missing from trim.cmd')
}

if ($failures.Count -gt 0) {
    Write-Host '[GATE 1] FAILED:' -ForegroundColor Red
    foreach ($f in $failures) { Write-Host "  - $f" -ForegroundColor Red }
    exit 1
}

Write-Host '[GATE 1] PASS: AST parse (0 errors), UTF-8 no-BOM + CRLF, Safety-Boundary Lint (0 violations), AMSI hygiene OK.' -ForegroundColor Green
exit 0

#requires -Version 5.1
[CmdletBinding()]
param(
    [switch]$DryRun,
    [switch]$Revert,
    [switch]$Check,
    [switch]$Repair,
    [switch]$Bench,
    [switch]$LaptopDc,
    [switch]$Offline,
    [switch]$Gui,
    [string[]]$OptIn = @(),
    [switch]$AllOptIn,
    [switch]$Cleanup,
    [switch]$SkipRestorePoint,
    [switch]$ForceEnterprise,
    [switch]$Yes,
    [switch]$Help
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'

$script:WinOptVersion     = '5.1.0'
$script:WinOptRootDir     = Join-Path $env:ProgramData 'trim'
$script:WinOptSnapDir     = Join-Path $script:WinOptRootDir 'snapshots'
$script:WinOptReportDir   = Join-Path $script:WinOptRootDir 'reports'
$script:WinOptBaseline    = Join-Path $script:WinOptSnapDir 'baseline-initial.json'
$script:WinOptManifest    = Join-Path $script:WinOptSnapDir 'manifest.json'
$script:WinOptBenchBase   = Join-Path $script:WinOptSnapDir 'bench-baseline.json'
$script:WinOptJournal     = Join-Path $script:WinOptSnapDir 'journal.jsonl'
$script:WinOptSrSentinel  = Join-Path $script:WinOptSnapDir 'pending-sr-throttle.json'
$script:WinOptLatestRpt   = Join-Path $script:WinOptReportDir 'latest.txt'
$script:WinOptMutexName   = 'Global\trim_SingleInstance_Mutex'
$script:WinOptMutex       = $null
$script:WinOptHasAnsi     = ($null -ne $env:WT_SESSION) -or ($env:TERM_PROGRAM -eq 'vscode') -or ([Environment]::OSVersion.Version.Build -ge 19041)

# Hard-coded AppX allowlist — NEVER allow removal of any matching package
$script:AppxHardAllowlist = @(
    'Microsoft.WindowsStore*',
    'Microsoft.StorePurchaseApp*',
    'Microsoft.DesktopAppInstaller*',
    'Microsoft.SecHealthUI*',
    'Microsoft.XboxGamingOverlay*',
    'Microsoft.GamingServices*',
    'Microsoft.XboxIdentityProvider*',
    'Microsoft.XboxSpeechToTextOverlay*',
    'Microsoft.Xbox.TCUI*',
    'Microsoft.BingSearch*',
    'Microsoft.ZuneMusic*',
    'Microsoft.StartExperiencesApp*',
    'MicrosoftWindows.Client*',
    'Microsoft.WindowsBackup*',
    'Microsoft.WebMediaExtensions*',
    'Microsoft.HEVCVideoExtension*',
    'Microsoft.HEIFImageExtension*',
    'Microsoft.VP9VideoExtensions*',
    'Microsoft.AV1VideoExtension*',
    'Microsoft.WebpImageExtension*',
    'Microsoft.RawImageExtension*',
    'Microsoft.VCLibs*',
    'Microsoft.UI.Xaml*',
    'Microsoft.NET.Native*',
    'Microsoft.WindowsAppRuntime*',
    'Microsoft.WindowsCalculator*',
    'Microsoft.ScreenSketch*',
    'Microsoft.WindowsNotepad*',
    'Microsoft.Paint*',
    'Microsoft.WindowsTerminal*',
    'Microsoft.Edge*',
    'Microsoft.GetHelp*'
)

function Enter-WinOptMutex {
    if ($DryRun) { return $true }
    $createdNew = $false
    try {
        $script:WinOptMutex = New-Object System.Threading.Mutex($true, $script:WinOptMutexName, [ref]$createdNew)
        if (-not $createdNew) {
            return $false
        }
        return $true
    } catch {
        return $false
    }
}

function Exit-WinOptMutex {
    if ($null -ne $script:WinOptMutex) {
        try { $script:WinOptMutex.ReleaseMutex() } catch {}
        try { $script:WinOptMutex.Dispose() } catch {}
        $script:WinOptMutex = $null
    }
}

function Test-WinOptIsAdmin {
    $id = [Security.Principal.WindowsIdentity]::GetCurrent()
    $p  = New-Object Security.Principal.WindowsPrincipal($id)
    return $p.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Write-WinOptColor {
    param(
        [string]$Text,
        [ValidateSet('Default','Cyan','Green','Yellow','Red','Gray','White')]
        [string]$Color = 'Default',
        [switch]$NoNewLine
    )
    $fgMap = @{
        Default = [ConsoleColor]::Gray
        Cyan    = [ConsoleColor]::Cyan
        Green   = [ConsoleColor]::Green
        Yellow  = [ConsoleColor]::Yellow
        Red     = [ConsoleColor]::Red
        Gray    = [ConsoleColor]::DarkGray
        White   = [ConsoleColor]::White
    }
    if ($NoNewLine) {
        Write-Host $Text -ForegroundColor $fgMap[$Color] -NoNewline
    } else {
        Write-Host $Text -ForegroundColor $fgMap[$Color]
    }
}

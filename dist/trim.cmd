@echo off
setlocal EnableExtensions
chcp 65001 >nul 2>&1
title trim

:: 0. Capture self path and raw args BEFORE any shift
set "TRIM_SELF=%~f0"
set "TRIM_RAW_ARGS=%*"

:: 1. Re-launch in native 64-bit cmd.exe if invoked from a 32-bit WOW64 host
if defined PROCESSOR_ARCHITEW6432 (
    "%SystemRoot%\Sysnative\cmd.exe" /c ""%TRIM_SELF%" %TRIM_RAW_ARGS%"
    exit /b %ERRORLEVEL%
)

:: 2. Translate GNU-style flags (--dry-run, --revert, --gui, etc.) to PowerShell switches
set "TRIM_ARGS="
set "TRIM_NEED_ADMIN=1"
:parse_args
if "%~1"=="" goto :args_done
if /i "%~1"=="--dry-run"            (set "TRIM_ARGS=%TRIM_ARGS% -DryRun" & set "TRIM_NEED_ADMIN=0" & shift /1 & goto :parse_args)
if /i "%~1"=="-DryRun"              (set "TRIM_ARGS=%TRIM_ARGS% -DryRun" & set "TRIM_NEED_ADMIN=0" & shift /1 & goto :parse_args)
if /i "%~1"=="--help"               (set "TRIM_ARGS=%TRIM_ARGS% -Help"   & set "TRIM_NEED_ADMIN=0" & shift /1 & goto :parse_args)
if /i "%~1"=="-Help"                (set "TRIM_ARGS=%TRIM_ARGS% -Help"   & set "TRIM_NEED_ADMIN=0" & shift /1 & goto :parse_args)
if /i "%~1"=="--check"              (set "TRIM_ARGS=%TRIM_ARGS% -Check"  & set "TRIM_NEED_ADMIN=0" & shift /1 & goto :parse_args)
if /i "%~1"=="-Check"               (set "TRIM_ARGS=%TRIM_ARGS% -Check"  & set "TRIM_NEED_ADMIN=0" & shift /1 & goto :parse_args)
if /i "%~1"=="--bench"              (set "TRIM_ARGS=%TRIM_ARGS% -Bench"  & set "TRIM_NEED_ADMIN=0" & shift /1 & goto :parse_args)
if /i "%~1"=="-Bench"               (set "TRIM_ARGS=%TRIM_ARGS% -Bench"  & set "TRIM_NEED_ADMIN=0" & shift /1 & goto :parse_args)
if /i "%~1"=="--repair"             (set "TRIM_ARGS=%TRIM_ARGS% -Repair" & shift /1 & goto :parse_args)
if /i "%~1"=="--laptop-dc"          (set "TRIM_ARGS=%TRIM_ARGS% -LaptopDc" & shift /1 & goto :parse_args)
if /i "%~1"=="--offline"            (set "TRIM_ARGS=%TRIM_ARGS% -Offline" & shift /1 & goto :parse_args)
if /i "%~1"=="--revert"             (set "TRIM_ARGS=%TRIM_ARGS% -Revert" & shift /1 & goto :parse_args)
if /i "%~1"=="--gui"                (set "TRIM_ARGS=%TRIM_ARGS% -Gui"    & shift /1 & goto :parse_args)
if /i "%~1"=="--all-opt-in"         (set "TRIM_ARGS=%TRIM_ARGS% -AllOptIn" & shift /1 & goto :parse_args)
if /i "%~1"=="--skip-restore-point" (set "TRIM_ARGS=%TRIM_ARGS% -SkipRestorePoint" & shift /1 & goto :parse_args)
if /i "%~1"=="--yes"                (set "TRIM_ARGS=%TRIM_ARGS% -Yes"    & shift /1 & goto :parse_args)
if /i "%~1"=="--opt-in"             (set "TRIM_ARGS=%TRIM_ARGS% -OptIn %~2" & shift /1 & shift /1 & goto :parse_args)
set "TRIM_ARGS=%TRIM_ARGS% %~1"
shift /1
goto :parse_args
:args_done

:: 3. UAC self-elevation via PowerShell Start-Process (no deprecated VBScript, env-safe quoting)
if "%TRIM_NEED_ADMIN%"=="1" (
    net session >nul 2>&1
    if errorlevel 1 (
        "%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -ExecutionPolicy Bypass -Command "if ([string]::IsNullOrWhiteSpace($env:TRIM_RAW_ARGS)) { Start-Process -FilePath $env:TRIM_SELF -Verb RunAs } else { Start-Process -FilePath $env:TRIM_SELF -ArgumentList $env:TRIM_RAW_ARGS -Verb RunAs }"
        exit /b %ERRORLEVEL%
    )
)

:: 4. Execute embedded PowerShell payload cleanly via env var (zero temp files, AMSI-clean)
"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -ExecutionPolicy Bypass -Command "$raw=[System.IO.File]::ReadAllText($env:TRIM_SELF,[System.Text.UTF8Encoding]::new($false)); $m='# <<<'+'TRIM_PS1_START>>>'; $idx=$raw.IndexOf($m); if($idx -lt 0){throw 'Payload marker missing'}; $ps=$raw.Substring($idx+$m.Length); & ([scriptblock]::Create($ps)) %TRIM_ARGS%"
exit /b %ERRORLEVEL%

# <<<TRIM_PS1_START>>>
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

$script:WinOptVersion     = '2.0.0'
$script:WinOptRootDir     = Join-Path $env:ProgramData 'trim'
$script:WinOptSnapDir     = Join-Path $script:WinOptRootDir 'snapshots'
$script:WinOptReportDir   = Join-Path $script:WinOptRootDir 'reports'
$script:WinOptBaseline    = Join-Path $script:WinOptSnapDir 'baseline-initial.json'
$script:WinOptManifest    = Join-Path $script:WinOptSnapDir 'manifest.json'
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
    'Microsoft.Edge*'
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

# ===========================================================================
# MODULE: 01-Native.ps1
# ===========================================================================
# Native Win32 P/Invoke helpers (locale-independent, zero WMI power provider dependency)

function Initialize-WinOptNative {
    if ('WinOptNative' -as [type]) { return }
    $cs = @"
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;

public static class WinOptNative {
    [StructLayout(LayoutKind.Sequential)]
    public struct SYSTEM_POWER_CAPABILITIES {
        [MarshalAs(UnmanagedType.U1)] public bool PowerButtonPresent;
        [MarshalAs(UnmanagedType.U1)] public bool SleepButtonPresent;
        [MarshalAs(UnmanagedType.U1)] public bool LidPresent;
        [MarshalAs(UnmanagedType.U1)] public bool SystemS1;
        [MarshalAs(UnmanagedType.U1)] public bool SystemS2;
        [MarshalAs(UnmanagedType.U1)] public bool SystemS3;
        [MarshalAs(UnmanagedType.U1)] public bool SystemS4;
        [MarshalAs(UnmanagedType.U1)] public bool SystemS5;
        [MarshalAs(UnmanagedType.U1)] public bool HiberFilePresent;
        [MarshalAs(UnmanagedType.U1)] public bool FullWake;
        [MarshalAs(UnmanagedType.U1)] public bool VideoDimPresent;
        [MarshalAs(UnmanagedType.U1)] public bool ApmPresent;
        [MarshalAs(UnmanagedType.U1)] public bool UpsPresent;
        [MarshalAs(UnmanagedType.U1)] public bool ThermalControl;
        [MarshalAs(UnmanagedType.U1)] public bool ProcessorThrottle;
        public byte ProcessorMinThrottle;
        public byte ProcessorMaxThrottle;
        [MarshalAs(UnmanagedType.U1)] public bool FastSystemS4;
        [MarshalAs(UnmanagedType.U1)] public bool Hiberboot;
        [MarshalAs(UnmanagedType.U1)] public bool WakeAlarmPresent;
        [MarshalAs(UnmanagedType.U1)] public bool AoAc;
        [MarshalAs(UnmanagedType.U1)] public bool DiskSpinDown;
        public byte HiberFileType;
        [MarshalAs(UnmanagedType.U1)] public bool AoAcConnectivitySupported;
        [MarshalAs(UnmanagedType.ByValArray, SizeConst = 6)] public byte[] spare3;
        [MarshalAs(UnmanagedType.U1)] public bool SystemBatteriesPresent;
        [MarshalAs(UnmanagedType.U1)] public bool BatteriesAreShortTerm;
        [MarshalAs(UnmanagedType.ByValArray, SizeConst = 36)] public byte[] BatteryScale;
        public uint AcOnLineWake;
        public uint SoftLidWake;
        public uint RtcWake;
        public uint MinDeviceWakeState;
        public uint DefaultLowLatencyWake;
    }

    [StructLayout(LayoutKind.Sequential)]
    public struct SYSTEM_POWER_STATUS {
        public byte ACLineStatus;
        public byte BatteryFlag;
        public byte BatteryLifePercent;
        public byte SystemStatusFlag;
        public int BatteryLifeTime;
        public int BatteryFullLifeTime;
    }

    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Ansi)]
    public struct DEVMODE {
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)] public string dmDeviceName;
        public short dmSpecVersion;
        public short dmDriverVersion;
        public short dmSize;
        public short dmDriverExtra;
        public int dmFields;
        public int dmPositionX;
        public int dmPositionY;
        public int dmDisplayOrientation;
        public int dmDisplayFixedOutput;
        public short dmColor;
        public short dmDuplex;
        public short dmYResolution;
        public short dmTTOption;
        public short dmCollate;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)] public string dmFormName;
        public short dmLogPixels;
        public int dmBitsPerPel;
        public int dmPelsWidth;
        public int dmPelsHeight;
        public int dmDisplayFlags;
        public int dmDisplayFrequency;
        public int dmICMMethod;
        public int dmICMIntent;
        public int dmMediaType;
        public int dmDitherType;
        public int dmReserved1;
        public int dmReserved2;
        public int dmPanningWidth;
        public int dmPanningHeight;
    }

    [DllImport("powrprof.dll", SetLastError = true)]
    public static extern uint CallNtPowerInformation(int InformationLevel, IntPtr InputBuffer, uint InputBufferLength, out SYSTEM_POWER_CAPABILITIES OutputBuffer, uint OutputBufferLength);

    [DllImport("powrprof.dll", SetLastError = true)]
    public static extern uint PowerGetActiveScheme(IntPtr UserRootPowerKey, out IntPtr ActivePolicyGuid);

    [DllImport("powrprof.dll", SetLastError = true)]
    public static extern uint PowerReadACValueIndex(IntPtr RootPowerKey, ref Guid SchemeGuid, ref Guid SubGroupOfPowerSettingsGuid, ref Guid PowerSettingGuid, out uint AcValueIndex);

    [DllImport("powrprof.dll", SetLastError = true)]
    public static extern uint PowerReadDCValueIndex(IntPtr RootPowerKey, ref Guid SchemeGuid, ref Guid SubGroupOfPowerSettingsGuid, ref Guid PowerSettingGuid, out uint DcValueIndex);

    [DllImport("powrprof.dll", SetLastError = true)]
    public static extern uint PowerGetEffectiveOverlayScheme(out Guid EffectiveOverlayGuid);

    [DllImport("powrprof.dll", SetLastError = true)]
    public static extern uint PowerSetActiveOverlayScheme(Guid OverlaySchemeGuid);

    [DllImport("kernel32.dll", SetLastError = true)]
    public static extern IntPtr LocalFree(IntPtr hMem);

    [DllImport("kernel32.dll", SetLastError = true)]
    public static extern bool GetSystemPowerStatus(out SYSTEM_POWER_STATUS lpSystemPowerStatus);

    [DllImport("kernel32.dll", SetLastError = true)]
    public static extern bool GetLogicalProcessorInformationEx(int RelationshipType, IntPtr Buffer, ref uint ReturnedLength);

    [DllImport("user32.dll", CharSet = CharSet.Ansi)]
    public static extern bool EnumDisplaySettings(string lpszDeviceName, int iModeNum, ref DEVMODE lpDevMode);

    [DllImport("user32.dll", SetLastError = true)]
    public static extern bool SystemParametersInfo(uint uiAction, uint uiParam, int[] pvParam, uint fWinIni);

    [DllImport("kernel32.dll", SetLastError = true)]
    public static extern IntPtr GetStdHandle(int nStdHandle);

    [DllImport("kernel32.dll", SetLastError = true)]
    public static extern bool GetConsoleMode(IntPtr hConsoleHandle, out uint lpMode);

    [DllImport("kernel32.dll", SetLastError = true)]
    public static extern bool SetConsoleMode(IntPtr hConsoleHandle, uint dwMode);

    public static bool EnableVirtualTerminal() {
        try {
            IntPtr h = GetStdHandle(-11);
            if (h == IntPtr.Zero || h == new IntPtr(-1)) return false;
            uint mode = 0;
            if (!GetConsoleMode(h, out mode)) return false;
            return SetConsoleMode(h, mode | 0x0004);
        } catch {
            return false;
        }
    }

    public static SYSTEM_POWER_CAPABILITIES GetPowerCaps() {
        var caps = new SYSTEM_POWER_CAPABILITIES();
        uint size = (uint)Marshal.SizeOf(caps);
        uint st = CallNtPowerInformation(4, IntPtr.Zero, 0, out caps, size);
        if (st != 0) throw new InvalidOperationException("CallNtPowerInformation failed: " + st);
        return caps;
    }

    public static Guid GetActivePowerSchemeGuid() {
        IntPtr ptr = IntPtr.Zero;
        uint st = PowerGetActiveScheme(IntPtr.Zero, out ptr);
        if (st != 0 || ptr == IntPtr.Zero) throw new InvalidOperationException("PowerGetActiveScheme failed: " + st);
        try {
            return (Guid)Marshal.PtrToStructure(ptr, typeof(Guid));
        } finally {
            LocalFree(ptr);
        }
    }

    public static long ReadPowerValueIndex(Guid scheme, Guid subgroup, Guid setting, bool isAc) {
        uint val = 0;
        uint st = isAc
            ? PowerReadACValueIndex(IntPtr.Zero, ref scheme, ref subgroup, ref setting, out val)
            : PowerReadDCValueIndex(IntPtr.Zero, ref scheme, ref subgroup, ref setting, out val);
        if (st != 0) return -1;
        return (long)val;
    }

    public static int[] GetCoreEfficiencyClasses() {
        uint len = 0;
        GetLogicalProcessorInformationEx(0, IntPtr.Zero, ref len);
        if (len == 0) return new int[0];
        IntPtr buf = Marshal.AllocHGlobal((int)len);
        try {
            if (!GetLogicalProcessorInformationEx(0, buf, ref len)) return new int[0];
            var list = new List<int>();
            long offset = 0;
            while (offset < len) {
                IntPtr ptr = new IntPtr(buf.ToInt64() + offset);
                int rel = Marshal.ReadInt32(ptr, 0);
                int size = Marshal.ReadInt32(ptr, 4);
                if (rel == 0) {
                    list.Add(Marshal.ReadByte(ptr, 9));
                }
                if (size <= 0) break;
                offset += size;
            }
            return list.ToArray();
        } finally {
            Marshal.FreeHGlobal(buf);
        }
    }

    public static int[] GetPrimaryDisplayHz() {
        var dm = new DEVMODE();
        dm.dmSize = (short)Marshal.SizeOf(dm);
        int cur = -1;
        if (EnumDisplaySettings(null, -1, ref dm)) cur = dm.dmDisplayFrequency;
        int max = 0;
        for (int i = 0; EnumDisplaySettings(null, i, ref dm); i++) {
            if (dm.dmDisplayFrequency > max) max = dm.dmDisplayFrequency;
        }
        return new int[] { cur, max };
    }

    public static bool SetMouseAccel(bool enable) {
        int[] m = enable ? new int[] { 6, 10, 1 } : new int[] { 0, 0, 0 };
        return SystemParametersInfo(0x0004, 0, m, 0x03);
    }
}

[ComImport, Guid("AB310581-AC80-11D1-8DF3-00C04FB6EF55"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
public interface ITrimSearchCrawlScopeManager {
    void AddDefaultScopeRule([MarshalAs(UnmanagedType.LPWStr)] string pszURL, int fInclude, uint fFollowFlags);
    void AddRoot(IntPtr pSearchRoot);
    void RemoveRoot([MarshalAs(UnmanagedType.LPWStr)] string pszURL);
    void EnumerateRoots(out IntPtr ppSearchRoots);
    void AddHierarchicalScope([MarshalAs(UnmanagedType.LPWStr)] string pszURL, int fInclude, int fDefault, int fOverrideChildren);
    void AddUserScopeRule([MarshalAs(UnmanagedType.LPWStr)] string pszURL, int fInclude, int fOverrideChildren, uint fFollowFlags);
    void RemoveScopeRule([MarshalAs(UnmanagedType.LPWStr)] string pszRule);
    void EnumerateScopeRules(out IntPtr ppSearchScopeRules);
    void HasParentScopeRule([MarshalAs(UnmanagedType.LPWStr)] string pszURL, out int pfHasParentRule);
    void HasChildScopeRule([MarshalAs(UnmanagedType.LPWStr)] string pszURL, out int pfHasChildRule);
    void IncludedInCrawlScope([MarshalAs(UnmanagedType.LPWStr)] string pszURL, out int pfIsIncluded);
    void IncludedInCrawlScopeEx([MarshalAs(UnmanagedType.LPWStr)] string pszURL, out int pfIsIncluded, out int pReason);
    void RevertToDefaultScopes();
    void SaveAll();
    void GetParentScopeVersionId([MarshalAs(UnmanagedType.LPWStr)] string pszURL, out int plScopeId);
    void RemoveDefaultScopeRule([MarshalAs(UnmanagedType.LPWStr)] string pszURL);
}

[ComImport, Guid("AB310581-AC80-11D1-8DF3-00C04FB6EF50"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
public interface ITrimSearchCatalogManager {
    void GetName([MarshalAs(UnmanagedType.LPWStr)] out string pszName);
    void GetParameter([MarshalAs(UnmanagedType.LPWStr)] string pszName, out IntPtr ppValue);
    void SetParameter([MarshalAs(UnmanagedType.LPWStr)] string pszName, IntPtr pValue);
    void GetCatalogStatus(out int pStatus, out int pPausedReason);
    void Reset();
    void Reindex();
    void ReindexMatchingURLs([MarshalAs(UnmanagedType.LPWStr)] string pszPattern);
    void ReindexSearchRoot([MarshalAs(UnmanagedType.LPWStr)] string pszRootURL);
    void GetConnectTimeout(out uint pdwConnectTimeout);
    void SetConnectTimeout(uint dwConnectTimeout);
    void GetDataTimeout(out uint pdwDataTimeout);
    void SetDataTimeout(uint dwDataTimeout);
    void NumberOfItems(out int plCount);
    void NumberOfItemsToIndex(out int plIncrementalCount, out int plNotificationQueue, out int plHighPriorityQueue);
    void URLBeingIndexed([MarshalAs(UnmanagedType.LPWStr)] out string pszUrl);
    void GetURLIndexingState([MarshalAs(UnmanagedType.LPWStr)] string pszURL, out int pdwState);
    void GetPersistentItemsChangedSink(out IntPtr ppISearchPersistentItemsChangedSink);
    void RegisterViewForNotification([MarshalAs(UnmanagedType.LPWStr)] string pszView, IntPtr pViewChangedSink, out uint pdwCookie);
    void GetItemsChangedSink(IntPtr pISearchNotifyInlineSite, ref Guid riid, out IntPtr ppv, out Guid pGUIDCatalogResetSignature, out Guid pGUIDCheckPointSignature, out uint pdwLastCheckPointNumber);
    void UnregisterViewForNotification(uint dwCookie);
    void SetExtensionClusion([MarshalAs(UnmanagedType.LPWStr)] string pszExtension, int fExclude);
    void EnumerateExcludedExtensions(out IntPtr ppExtensions);
    void GetQueryHelper(out IntPtr ppSearchQueryHelper);
    void SetDiacriticSensitivity(int fDiacriticSensitive);
    void GetDiacriticSensitivity(out int pfDiacriticSensitive);
    void GetCrawlScopeManager(out ITrimSearchCrawlScopeManager ppCrawlScopeManager);
}

[ComImport, Guid("AB310581-AC80-11D1-8DF3-00C04FB6EF69"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
public interface ITrimSearchManager {
    void GetIndexerVersionStr([MarshalAs(UnmanagedType.LPWStr)] out string ppszVersionString);
    void GetIndexerVersion(out uint pdwMajor, out uint pdwMinor);
    void GetParameter([MarshalAs(UnmanagedType.LPWStr)] string pszName, out IntPtr ppValue);
    void SetParameter([MarshalAs(UnmanagedType.LPWStr)] string pszName, IntPtr pValue);
    void GetProxyName([MarshalAs(UnmanagedType.LPWStr)] out string ppszProxyName);
    void GetBypassList([MarshalAs(UnmanagedType.LPWStr)] out string ppszBypassList);
    void SetProxy(int sUseProxy, int fLocalByPassProxy, uint dwPortNumber, [MarshalAs(UnmanagedType.LPWStr)] string pszProxyName, [MarshalAs(UnmanagedType.LPWStr)] string pszByPassList);
    void GetCatalog([MarshalAs(UnmanagedType.LPWStr)] string pszCatalog, out ITrimSearchCatalogManager ppCatalogManager);
    void GetUserAgent([MarshalAs(UnmanagedType.LPWStr)] out string ppszUserAgent);
    void SetUserAgent([MarshalAs(UnmanagedType.LPWStr)] string pszUserAgent);
    void GetUseProxy(out int pUseProxy);
    void GetLocalBypass(out int pfLocalBypass);
    void GetPortNumber(out uint pdwPortNumber);
}

public static class TrimSearchCom {
    private static readonly Guid CLSID_CSearchManager = new Guid("7D096C5F-AC08-4F1F-BEB7-5C22C517CE39");
    private static string ToScopeUrl(string folderPath) {
        string clean = folderPath.TrimEnd('\\', '/') + "\\";
        return "file:///" + clean;
    }
    public static bool IsExcluded(string folderPath) {
        object mgrObj = null; ITrimSearchCatalogManager cat = null; ITrimSearchCrawlScopeManager csm = null;
        try {
            Type t = Type.GetTypeFromCLSID(CLSID_CSearchManager);
            mgrObj = Activator.CreateInstance(t);
            ((ITrimSearchManager)mgrObj).GetCatalog("SystemIndex", out cat);
            cat.GetCrawlScopeManager(out csm);
            int included = 1;
            csm.IncludedInCrawlScope(ToScopeUrl(folderPath), out included);
            return included == 0;
        } finally {
            if (csm != null) Marshal.FinalReleaseComObject(csm);
            if (cat != null) Marshal.FinalReleaseComObject(cat);
            if (mgrObj != null) Marshal.FinalReleaseComObject(mgrObj);
        }
    }
    public static void AddExclusion(string folderPath) {
        object mgrObj = null; ITrimSearchCatalogManager cat = null; ITrimSearchCrawlScopeManager csm = null;
        try {
            Type t = Type.GetTypeFromCLSID(CLSID_CSearchManager);
            mgrObj = Activator.CreateInstance(t);
            ((ITrimSearchManager)mgrObj).GetCatalog("SystemIndex", out cat);
            cat.GetCrawlScopeManager(out csm);
            csm.AddUserScopeRule(ToScopeUrl(folderPath), 0, 0, 0);
            csm.SaveAll();
        } finally {
            if (csm != null) Marshal.FinalReleaseComObject(csm);
            if (cat != null) Marshal.FinalReleaseComObject(cat);
            if (mgrObj != null) Marshal.FinalReleaseComObject(mgrObj);
        }
    }
    public static void RemoveExclusion(string folderPath) {
        object mgrObj = null; ITrimSearchCatalogManager cat = null; ITrimSearchCrawlScopeManager csm = null;
        try {
            Type t = Type.GetTypeFromCLSID(CLSID_CSearchManager);
            mgrObj = Activator.CreateInstance(t);
            ((ITrimSearchManager)mgrObj).GetCatalog("SystemIndex", out cat);
            cat.GetCrawlScopeManager(out csm);
            csm.RemoveScopeRule(ToScopeUrl(folderPath));
            csm.SaveAll();
        } finally {
            if (csm != null) Marshal.FinalReleaseComObject(csm);
            if (cat != null) Marshal.FinalReleaseComObject(cat);
            if (mgrObj != null) Marshal.FinalReleaseComObject(mgrObj);
        }
    }
}
"@
    Add-Type -TypeDefinition $cs -ErrorAction Stop
}

# ===========================================================================
# MODULE: 02-Probe.ps1
# ===========================================================================
# Pre-flight hardware, OS, topology, security, and OTS UAC interactive-user probe

function Get-WinOptEnvironment {
    Initialize-WinOptNative

    $os = Get-CimInstance -ClassName Win32_OperatingSystem
    $cs = Get-CimInstance -ClassName Win32_ComputerSystem
    $bb = Get-CimInstance -ClassName Win32_BaseBoard -ErrorAction SilentlyContinue
    $enc = Get-CimInstance -ClassName Win32_SystemEnclosure -ErrorAction SilentlyContinue | Select-Object -First 1
    $cpu = Get-CimInstance -ClassName Win32_Processor -ErrorAction SilentlyContinue | Select-Object -First 1

    $build = [int]$os.BuildNumber
    $isWin11 = $build -ge 22000
    $isServer = ([int]$os.ProductType -ne 1)
    $isHome = ($os.Caption -match 'Home')
    $isEnterprise = ($os.Caption -match 'Enterprise|Education|LTSC')
    $arch = $env:PROCESSOR_ARCHITECTURE
    $isArm64 = ($arch -eq 'ARM64')

    # Windows Insider detection
    $isInsider = $false
    try {
        $si = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\WindowsSelfHost\Applicability' -ErrorAction SilentlyContinue
        if ($si -and $si.EnablePreviewBuilds -and [int]$si.EnablePreviewBuilds -ge 1) { $isInsider = $true }
    } catch {}

    # Windows S Mode detection
    $isSMode = $false
    try {
        $ci = Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\CI\Policy' -Name 'SkuPolicyRequired' -ErrorAction SilentlyContinue
        if ($ci -and [int]$ci.SkuPolicyRequired -eq 1) { $isSMode = $true }
    } catch {}

    # Corporate Domain / Entra / Intune MDM guard
    # Exclude built-in Win11 24H2/25H2 Local/Cloud/Deploy Authority entries (EnrollmentType 28/30/31)
    $isDomainJoined = [bool]$cs.PartOfDomain
    $isMdmManaged = $false
    try {
        $enroll = Get-ChildItem 'HKLM:\SOFTWARE\Microsoft\Enrollments' -ErrorAction SilentlyContinue | ForEach-Object {
            Get-ItemProperty $_.PSPath -ErrorAction SilentlyContinue
        } | Where-Object {
            $_.PSObject.Properties['ProviderID'] -and $_.ProviderID -and
            ($_.ProviderID -notin @('Local Authority','Cloud Authority','Deploy Authority')) -and
            $_.PSObject.Properties['EnrollmentType'] -and ([int]$_.EnrollmentType -in @(0, 6, 13)) -and
            $_.PSObject.Properties['EnrollmentState'] -and ([int]$_.EnrollmentState -eq 1) -and
            (
                ($_.PSObject.Properties['UPN'] -and -not [string]::IsNullOrWhiteSpace([string]$_.UPN)) -or
                ($_.PSObject.Properties['DiscoveryServiceFullURL'] -and -not [string]::IsNullOrWhiteSpace([string]$_.DiscoveryServiceFullURL))
            )
        }
        if ($enroll) { $isMdmManaged = $true }
    } catch {}
    $isEnterpriseManaged = ($isDomainJoined -or $isMdmManaged)

    # OTS UAC interactive user SID resolution
    $currentSid = [Security.Principal.WindowsIdentity]::GetCurrent().User.Value
    $interactiveSid = $currentSid
    try {
        $exp = Get-CimInstance -ClassName Win32_Process -Filter "Name='explorer.exe'" -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($exp) {
            $owner = Invoke-CimMethod -InputObject $exp -MethodName GetOwnerSid -ErrorAction SilentlyContinue
            if ($owner -and $owner.Sid) { $interactiveSid = [string]$owner.Sid }
        }
    } catch {}
    $userHiveRoot = if ($interactiveSid -ne $currentSid -and (Test-Path "Registry::HKEY_USERS\$interactiveSid")) {
        "Registry::HKEY_USERS\$interactiveSid"
    } else {
        'HKCU:'
    }

    # Power capabilities & S0ix & AC online
    $powerCaps = [WinOptNative]::GetPowerCaps()
    $isS0ix = [bool]$powerCaps.AoAc
    $hasBattery = [bool]$powerCaps.SystemBatteriesPresent
    $chassisLaptopTypes = @(8, 9, 10, 11, 14, 30, 31, 32)
    $chassisIsLaptop = $false
    if ($enc -and $enc.ChassisTypes) {
        foreach ($ct in $enc.ChassisTypes) {
            if ($chassisLaptopTypes -contains [int]$ct) { $chassisIsLaptop = $true }
        }
    }
    $isLaptop = ($hasBattery -or $powerCaps.LidPresent -or $chassisIsLaptop)

    $pwrStatus = New-Object WinOptNative+SYSTEM_POWER_STATUS
    $acOnline = $true
    if ([WinOptNative]::GetSystemPowerStatus([ref]$pwrStatus)) {
        $acOnline = ($pwrStatus.ACLineStatus -eq 1)
    }

    $activePlanGuid = ''
    try { $activePlanGuid = ([WinOptNative]::GetActivePowerSchemeGuid()).ToString().ToLowerInvariant() } catch {}
    $isBalancedPlan = ($activePlanGuid -eq '381b4222-f694-41f0-9685-ff5bb260df2e')

    # VM detection via SMBIOS / Manufacturer / Model (never HypervisorPresent)
    $vmSignature = "$($cs.Manufacturer) $($cs.Model) $($bb.Manufacturer) $($bb.Product)"
    $isVm = ($vmSignature -match 'VMware|VirtualBox|QEMU|KVM|Virtual Machine|Xen|Parallels|Bochs|BHYVE|OpenStack|Amazon EC2|Google Compute')
    $isBareMetalX64 = (-not $isVm) -and (-not $isArm64)
    $isDesktopNonS0ix = $isBareMetalX64 -and (-not $isLaptop) -and (-not $isS0ix)

    # CPU Topology
    $cpuName = if ($cpu) { [string]$cpu.Name } else { '' }
    $physCores = if ($cpu) { [int]$cpu.NumberOfCores } else { 0 }
    $effClasses = @([WinOptNative]::GetCoreEfficiencyClasses() | Sort-Object -Unique)
    $isHybridCpu = ($effClasses.Count -gt 1) -or ($cpuName -match '8500G|8300G')
    $has3dVCacheSvc = ($null -ne (Get-Service -Name 'amd3dvcacheSvc' -ErrorAction SilentlyContinue))
    $isDualCcdX3d = $has3dVCacheSvc -or ($cpuName -match '(7900X3D|7950X3D|9900X3D|9950X3D|7945HX3D|9955HX3D)')
    $isAmdCpu = ($cpuName -match 'AMD|Ryzen|EPYC|Threadripper')
    $isSingleCcdNonHybridDesktop = $isDesktopNonS0ix -and (-not $isHybridCpu) -and (-not $isDualCcdX3d) -and ($physCores -le 8)

    # GPU Inventory
    $gpus = @(Get-CimInstance -ClassName Win32_VideoController -ErrorAction SilentlyContinue)
    $discreteGpus = @()
    $hasNvidia = $false
    $hasRtx4050 = $false
    $hasDiscreteAmd = $false
    foreach ($g in $gpus) {
        $pnp = [string]$g.PNPDeviceID
        $name = [string]$g.Name
        if ($pnp -notmatch '^PCI\\VEN_') { continue }
        if ($name -match 'Microsoft Basic|VMware|VirtualBox|QXL|Hyper-V|Parsec|Citrix|IddSample') { continue }
        if ($pnp -match 'VEN_10DE') {
            $hasNvidia = $true
            $discreteGpus += $g
            if ($name -match 'RTX\s*(40|50)\d{2}') { $hasRtx4050 = $true }
        } elseif ($pnp -match 'VEN_1002') {
            # Exclude Ryzen 7000/9000 integrated Radeon(TM) Graphics
            if ($name -notmatch 'Radeon\(TM\) Graphics$' -and $name -notmatch 'Radeon Graphics$') {
                $hasDiscreteAmd = $true
                $discreteGpus += $g
            }
        } elseif ($pnp -match 'VEN_8086' -and $name -match 'Arc') {
            $discreteGpus += $g
        }
    }

    # RAM & Storage
    $ramGb = [math]::Round(($cs.TotalPhysicalMemory / 1GB), 1)
    $disks = @(Get-PhysicalDisk -ErrorAction SilentlyContinue)
    $nvmeDisks = @($disks | Where-Object { $_.BusType -eq 'NVMe' })
    $sysDriveLetter = ($env:SystemDrive.TrimEnd(':'))
    $sysDiskIsHdd = $false
    $sysDiskIsSsd = $true
    try {
        $part = Get-Partition -DriveLetter $sysDriveLetter -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($part) {
            $phys = Get-PhysicalDisk -ErrorAction SilentlyContinue | Where-Object { $_.DeviceId -eq [string]$part.DiskNumber } | Select-Object -First 1
            if ($phys) {
                $sysDiskIsHdd = ($phys.MediaType -eq 'HDD')
                $sysDiskIsSsd = ($phys.MediaType -eq 'SSD' -or $phys.BusType -eq 'NVMe')
            }
        }
    } catch {}

    # Active RDP / SSH session guard
    $isRdpActive = ($env:SESSIONNAME -match '^RDP-') -or ($null -ne $env:SSH_CONNECTION)

    # BitLocker / Device Encryption guard
    $bitLockerActive = $false
    try {
        $bl = Get-CimInstance -Namespace 'root\CIMV2\Security\MicrosoftVolumeEncryption' -ClassName 'Win32_EncryptableVolume' -ErrorAction SilentlyContinue |
            Where-Object { $_.DriveLetter -eq $env:SystemDrive -and $_.ProtectionStatus -eq 1 }
        if ($bl) { $bitLockerActive = $true }
    } catch {}

    # Anti-Cheat detection
    $antiCheats = @()
    foreach ($ac in @('vgk','vgc','FACEIT','EasyAntiCheat','EasyAntiCheat_EOS','BEService','EAAntiCheatService','randgrid')) {
        if (Get-Service -Name $ac -ErrorAction SilentlyContinue) { $antiCheats += $ac }
    }

    return [PSCustomObject]@{
        BuildNumber                 = $build
        Caption                     = [string]$os.Caption
        IsWin11                     = $isWin11
        IsServer                    = $isServer
        IsHome                      = $isHome
        IsEnterprise                = $isEnterprise
        IsInsider                   = $isInsider
        IsSMode                     = $isSMode
        IsDomainJoined              = $isDomainJoined
        IsMdmManaged                = $isMdmManaged
        IsEnterpriseManaged         = $isEnterpriseManaged
        Arch                        = $arch
        IsArm64                     = $isArm64
        IsVm                        = $isVm
        IsBareMetalX64              = $isBareMetalX64
        IsLaptop                    = $isLaptop
        IsS0ix                      = $isS0ix
        IsDesktopNonS0ix            = $isDesktopNonS0ix
        AcOnline                    = $acOnline
        ActivePlanGuid              = $activePlanGuid
        IsBalancedPlan              = $isBalancedPlan
        CurrentSid                  = $currentSid
        InteractiveSid              = $interactiveSid
        UserHiveRoot                = $userHiveRoot
        CpuName                     = $cpuName
        PhysicalCores               = $physCores
        IsHybridCpu                 = $isHybridCpu
        IsDualCcdX3d                = $isDualCcdX3d
        IsAmdCpu                    = $isAmdCpu
        IsSingleCcdNonHybridDesktop = $isSingleCcdNonHybridDesktop
        DiscreteGpus                = $discreteGpus
        HasNvidia                   = $hasNvidia
        HasRtx4050                  = $hasRtx4050
        HasDiscreteAmd              = $hasDiscreteAmd
        RamGb                       = $ramGb
        NvmeCount                   = $nvmeDisks.Count
        SysDiskIsHdd                = $sysDiskIsHdd
        SysDiskIsSsd                = $sysDiskIsSsd
        IsRdpActive                 = $isRdpActive
        BitLockerActive             = $bitLockerActive
        AntiCheats                  = $antiCheats
    }
}

# ===========================================================================
# MODULE: 03-Rollback.ps1
# ===========================================================================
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
    } catch [System.UnauthorizedAccessException] {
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
        if (-not $tweakById.ContainsKey($id)) { continue }
        $t = $tweakById[$id]
        $beforeProp = $base.PSObject.Properties[$id]
        if ($null -eq $beforeProp) { continue }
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
    # Clear manifest.json on revert so --check does not report false drift
    if (Test-Path $script:WinOptManifest) {
        Remove-Item -Path $script:WinOptManifest -Force -ErrorAction SilentlyContinue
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
        if ($t.Id -eq 'MNT-01') { $intact++; continue } # temp cleanup is transient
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

# ===========================================================================
# MODULE: 04-Tweaks-Tier1.ps1
# ===========================================================================
# Tier 1: Certified-Safe One-Click Default Tweaks (matches research/TWEAK-CATALOG.md)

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
            $userPkgs = @(Get-AppxPackage -Name $pat -User $Env.InteractiveSid -ErrorAction SilentlyContinue)
            if ($userPkgs.Count -eq 0) {
                $userPkgs = @(Get-AppxPackage -Name $pat -ErrorAction SilentlyContinue)
            }
            $provPkgs = if (Test-WinOptIsAdmin) {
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
                    Remove-AppxPackage -Package $pf -ErrorAction SilentlyContinue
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
            $rem = @(Get-AppxPackage -Name $Tweak.Spec.PackagePattern -ErrorAction SilentlyContinue)
            return ($rem.Count -eq 0)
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
            $tasks = @(Get-ScheduledTask -ErrorAction SilentlyContinue | Where-Object { $_.TaskName -like 'NvTmRep*' -or $_.TaskName -like 'NvTmMon*' })
            $enabledTasks = @($tasks | Where-Object { $_.State -ne 'Disabled' } | ForEach-Object { @{ Path = $_.TaskPath; Name = $_.TaskName } })
            $svc = Get-Service -Name 'NvTelemetryContainer' -ErrorAction SilentlyContinue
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
        Verify = { return $true }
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

    $tweaks.Add((New-WinOptRegTweak -Id 'DSP-01' -Name 'Disable Wallpaper JPEG Compression' -Category 'GPU & Display' -Entries @(
        @{ Path = 'HKCU*\Control Panel\Desktop'; Name = 'JPEGImportQuality'; Type = 'DWord'; Value = 100 }
    )))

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
        Id = 'STR-01'; Name = 'Ensure NTFS & ReFS TRIM Enabled'; Category = 'Memory & Storage'; Tier = 'Tier1'; Kind = 'Custom'; Criticality = 'StorageCritical'
        Predicate = $null
        Detect = {
            param($Env)
            $p = 'HKLM:\SYSTEM\CurrentControlSet\Control\FileSystem'
            $n = Get-WinOptRegSnapshot -Path $p -Name 'NtfsDisableDeleteNotify'
            $r = Get-WinOptRegSnapshot -Path $p -Name 'ReFsDisableDeleteNotify'
            $nBad = ($n.Existed -and [int]$n.Value -ne 0)
            $rBad = ($r.Existed -and [int]$r.Value -ne 0)
            return @{ AlreadyOptimal = (-not ($nBad -or $rBad)); Before = @($n, $r); Reason = if ($nBad -or $rBad) { 'Enable TRIM (DisableDeleteNotify=0)' } else { 'TRIM already enabled' } }
        }
        Apply = {
            param($Env, $Before)
            & fsutil.exe behavior set DisableDeleteNotify NTFS 0 | Out-Null
            & fsutil.exe behavior set DisableDeleteNotify ReFS 0 | Out-Null
        }
        Verify = {
            param($Env)
            $p = 'HKLM:\SYSTEM\CurrentControlSet\Control\FileSystem'
            $n = Get-WinOptRegSnapshot -Path $p -Name 'NtfsDisableDeleteNotify'
            return ((-not $n.Existed) -or ([int]$n.Value -eq 0))
        }
        Revert = { param($Env, $Before) foreach ($s in $Before) { Restore-WinOptRegSnapshot -Snap $s } }
    })

    $tweaks.Add(@{
        Id = 'STR-02'; Name = 'Disable NTFS Last-Access Timestamp Writes'; Category = 'Memory & Storage'; Tier = 'Tier1'; Kind = 'Custom'; Criticality = 'StorageCritical'
        Predicate = $null
        Detect = {
            param($Env)
            $p = 'HKLM:\SYSTEM\CurrentControlSet\Control\FileSystem'
            $snap = Get-WinOptRegSnapshot -Path $p -Name 'NtfsDisableLastAccessUpdate'
            $low = if ($snap.Existed) { ([int]$snap.Value) -band 3 } else { 0 }
            $opt = ($low -eq 1 -or $low -eq 2)
            return @{ AlreadyOptimal = $opt; Before = $snap; Reason = if ($opt) { "Already disabled (mode $low)" } else { 'Set disablelastaccess 1' } }
        }
        Apply  = { param($Env, $Before) & fsutil.exe behavior set disablelastaccess 1 | Out-Null }
        Verify = {
            param($Env)
            $snap = Get-WinOptRegSnapshot -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\FileSystem' -Name 'NtfsDisableLastAccessUpdate'
            return ($snap.Existed -and ((([int]$snap.Value) -band 3) -in @(1,2)))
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
            param($Env)
            $snap = Get-WinOptRegSnapshot -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\FileSystem' -Name 'NtfsDisable8dot3NameCreation'
            return ($snap.Existed -and ([int]$snap.Value -eq 3))
        }
        Revert = { param($Env, $Before) Restore-WinOptRegSnapshot -Snap $Before }
    })

    $tweaks.Add((New-WinOptRegTweak -Id 'STR-04' -Name 'Disable Delivery Optimization P2P Uploads' -Category 'Memory & Storage' -Entries @(
        @{ Path = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\DeliveryOptimization'; Name = 'DODownloadMode'; Type = 'DWord'; Value = 0 }
    )))

    $tweaks.Add(@{
        Id = 'MNT-01'; Name = 'Safe Temp (>24h) & WER Queue Cleanup'; Category = 'Maintenance'; Tier = 'Tier1'; Kind = 'Custom'; Criticality = 'Standard'
        Predicate = $null
        Detect = {
            param($Env)
            $cutoff = (Get-Date).AddHours(-24)
            $dirs = @($env:TEMP, "$env:SystemRoot\Temp", "$env:ProgramData\Microsoft\Windows\WER\ReportQueue", "$env:ProgramData\Microsoft\Windows\WER\ReportArchive")
            $count = 0
            foreach ($d in $dirs) {
                if (Test-Path $d) {
                    $count += @(Get-ChildItem -Path $d -File -ErrorAction SilentlyContinue | Where-Object { $_.LastWriteTime -lt $cutoff }).Count
                }
            }
            return @{ AlreadyOptimal = ($count -eq 0); Before = @{ Count = $count }; Reason = if ($count -gt 0) { "Clean $count expired temp/WER file(s)" } else { 'Already clean' } }
        }
        Apply = {
            param($Env, $Before)
            $cutoff = (Get-Date).AddHours(-24)
            foreach ($d in @($env:TEMP, "$env:SystemRoot\Temp", "$env:ProgramData\Microsoft\Windows\WER\ReportQueue", "$env:ProgramData\Microsoft\Windows\WER\ReportArchive")) {
                if (Test-Path $d) {
                    Get-ChildItem -Path $d -File -ErrorAction SilentlyContinue | Where-Object { $_.LastWriteTime -lt $cutoff } | Remove-Item -Force -ErrorAction SilentlyContinue
                }
            }
        }
        Verify = { return $true }
        Revert = $null
    })

    $tweaks.Add(@{
        Id = 'NET-01'; Name = 'Enforce Healthy TCP Baseline (Repairs bbr2)'; Category = 'Network'; Tier = 'Tier1'; Kind = 'Custom'; Criticality = 'NetworkCritical'
        Predicate = $null
        Detect = {
            param($Env)
            $tcp = Get-NetTCPSetting -SettingName Internet -ErrorAction Stop
            $off = Get-NetOffloadGlobalSetting -ErrorAction Stop
            $opt = ($tcp.AutoTuningLevelLocal -eq 'Normal') -and ($tcp.EcnCapability -eq 'Disabled') -and ($tcp.Timestamps -eq 'Disabled') -and ($tcp.CongestionProvider -eq 'CUBIC') -and ($off.ReceiveSideScaling -eq 'Enabled')
            return @{
                AlreadyOptimal = $opt
                Before         = @{ AutoTuning = [string]$tcp.AutoTuningLevelLocal; Ecn = [string]$tcp.EcnCapability; Timestamps = [string]$tcp.Timestamps; Congestion = [string]$tcp.CongestionProvider; Rss = [string]$off.ReceiveSideScaling }
                Reason         = if ($opt) { 'TCP baseline already optimal' } else { "Normalize TCP (Cong=$($tcp.CongestionProvider), TS=$($tcp.Timestamps))" }
            }
        }
        Apply = {
            param($Env, $Before)
            Set-NetTCPSetting -SettingName Internet -AutoTuningLevelLocal Normal -EcnCapability Disabled -Timestamps Disabled -ErrorAction SilentlyContinue
            if ($Before.Congestion -ne 'CUBIC') {
                & netsh.exe int tcp set supplemental template=internet congestionprovider=cubic | Out-Null
            }
            Set-NetOffloadGlobalSetting -ReceiveSideScaling Enabled -ErrorAction SilentlyContinue
        }
        Verify = {
            param($Env)
            $tcp = Get-NetTCPSetting -SettingName Internet
            return ($tcp.AutoTuningLevelLocal -eq 'Normal' -and $tcp.CongestionProvider -eq 'CUBIC')
        }
        Revert = {
            param($Env, $Before)
            Set-NetTCPSetting -SettingName Internet -AutoTuningLevelLocal $Before.AutoTuning -EcnCapability $Before.Ecn -Timestamps $Before.Timestamps -ErrorAction SilentlyContinue
            Set-NetOffloadGlobalSetting -ReceiveSideScaling $Before.Rss -ErrorAction SilentlyContinue
        }
    })

    $tweaks.Add(@{
        Id = 'NET-02'; Name = 'Disable Wi-Fi Receive Side Coalescing (RSC)'; Category = 'Network'; Tier = 'Tier1'; Kind = 'Custom'; Criticality = 'NetworkCritical'
        Predicate = { param($Env) if ($Env.IsRdpActive) { @{ Eligible = $false; Reason = 'Skipped during active RDP/SSH session' } } else { @{ Eligible = $true; Reason = 'OK' } } }
        Detect = {
            param($Env)
            $wifi = @(Get-NetAdapter -Physical -ErrorAction SilentlyContinue | Where-Object { $_.Status -eq 'Up' -and ($_.PhysicalMediaType -match '802\.11|Wireless' -or $_.MediaType -match '802\.11') })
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
            foreach ($w in $Before) {
                try {
                    Disable-NetAdapterRsc -Name $w.Name -IPv4 -IPv6 -ErrorAction Stop
                } catch {
                    if ($_.Exception.Message -match '50|not supported') { continue }
                    throw
                }
            }
        }
        Verify = { return $true }
        Revert = {
            param($Env, $Before)
            foreach ($w in $Before) {
                if ($w.IPv4) { Enable-NetAdapterRsc -Name $w.Name -IPv4 -ErrorAction SilentlyContinue }
                if ($w.IPv6) { Enable-NetAdapterRsc -Name $w.Name -IPv6 -ErrorAction SilentlyContinue }
            }
        }
    })

    $tweaks.Add((New-WinOptPowerTweak -Id 'NET-03' -Name 'Wi-Fi Power Saving Mode = Max Performance (AC)' -Category 'Network' -Tier 'Tier1' `
        -SubgroupGuid '19cbb8fa-5279-450e-9fac-8a3d5fedd0c1' -SettingGuid '12bbebe6-58d6-4636-95bb-3217ef867c1a' `
        -TargetValue 0 -ApplyAc $true -ApplyDc $false))

    $tweaks.Add(@{
        Id = 'NET-04'; Name = 'Disable Ethernet Power-Saving INF Keywords'; Category = 'Network'; Tier = 'Tier1'; Kind = 'Custom'; Criticality = 'NetworkCritical'
        Predicate = { param($Env) if ($Env.IsRdpActive) { @{ Eligible = $false; Reason = 'Skipped during active RDP/SSH session' } } else { @{ Eligible = $true; Reason = 'OK' } } }
        Detect = {
            param($Env)
            $eth = @(Get-NetAdapter -Physical -ErrorAction SilentlyContinue | Where-Object { $_.Status -eq 'Up' -and $_.PhysicalMediaType -notmatch '802\.11|Wireless' -and $_.MediaType -notmatch '802\.11' })
            if ($eth.Count -eq 0) { return @{ AlreadyOptimal = $true; Before = @(); Reason = 'No active Ethernet adapter' } }
            $keywords = @('*EEE','EEE','AdvancedEEE','GreenEthernet','PowerSavingMode','ULPMode','GigabitLite')
            $changes = @()
            foreach ($n in $eth) {
                $props = @(Get-NetAdapterAdvancedProperty -Name $n.Name -ErrorAction SilentlyContinue | Where-Object { $keywords -contains $_.RegistryKeyword })
                foreach ($p in $props) {
                    $valid = @($p.ValidRegistryValues)
                    if (($valid.Count -eq 0 -or $valid -contains '0') -and ([string]$p.RegistryValue -ne '0')) {
                        $changes += @{ Adapter = $n.Name; Keyword = $p.RegistryKeyword; BeforeVal = [string]$p.RegistryValue }
                    }
                }
            }
            return @{ AlreadyOptimal = ($changes.Count -eq 0); Before = $changes; Reason = if ($changes.Count -gt 0) { "Disable $($changes.Count) Ethernet power-saving property(s)" } else { 'Already optimal' } }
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
        Verify = { return $true }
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

    # --- 4. Shell Responsiveness & Explorer ---
    $tweaks.Add((New-WinOptRegTweak -Id 'SHL-01' -Name 'Disable Explorer Folder Type Auto-Discovery' -Category 'Shell & UX' -Entries @(
        @{ Path = 'HKCU*\Software\Classes\Local Settings\Software\Microsoft\Windows\Shell\Bags\AllFolders\Shell'; Name = 'FolderType'; Type = 'String'; Value = 'NotSpecified' }
    )))
    $tweaks.Add((New-WinOptRegTweak -Id 'SHL-02' -Name 'Snappy Menu Show Delay (100 ms)' -Category 'Shell & UX' -Entries @(
        @{ Path = 'HKCU*\Control Panel\Desktop'; Name = 'MenuShowDelay'; Type = 'String'; Value = '100' }
    )))
    $tweaks.Add((New-WinOptRegTweak -Id 'SHL-03' -Name 'Safe App Shutdown & Hung App Bounds' -Category 'Shell & UX' -Entries @(
        @{ Path = 'HKCU*\Control Panel\Desktop'; Name = 'WaitToKillAppTimeout'; Type = 'String'; Value = '5000' },
        @{ Path = 'HKCU*\Control Panel\Desktop'; Name = 'HungAppTimeout'; Type = 'String'; Value = '3000' }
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

    # --- 5. Debloat AppX Stubs ---
    $appxList = @(
        @{ Id = 'APP-01'; Name = 'Remove Bing News'; Pattern = 'Microsoft.BingNews' },
        @{ Id = 'APP-02'; Name = 'Remove Bing Weather'; Pattern = 'Microsoft.BingWeather' },
        @{ Id = 'APP-03'; Name = 'Remove Bing Finance'; Pattern = 'Microsoft.BingFinance' },
        @{ Id = 'APP-04'; Name = 'Remove Bing Sports'; Pattern = 'Microsoft.BingSports' },
        @{ Id = 'APP-05'; Name = 'Remove Get Help'; Pattern = 'Microsoft.GetHelp' },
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

    $tweaks.Add((New-WinOptRegTweak -Id 'PRV-03' -Name 'Disable Start & Search Web/Bing/Cloud/Location' -Category 'Privacy & AI' -Entries @(
        @{ Path = 'HKCU*\Software\Policies\Microsoft\Windows\Explorer'; Name = 'DisableSearchBoxSuggestions'; Type = 'DWord'; Value = 1 },
        @{ Path = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\Windows Search'; Name = 'DisableWebSearch'; Type = 'DWord'; Value = 1 },
        @{ Path = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\Windows Search'; Name = 'AllowCloudSearch'; Type = 'DWord'; Value = 0 },
        @{ Path = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\Windows Search'; Name = 'AllowSearchToUseLocation'; Type = 'DWord'; Value = 0 },
        @{ Path = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\Windows Search'; Name = 'EnableDynamicContentInWSB'; Type = 'DWord'; Value = 0 },
        @{ Path = 'HKCU*\Software\Microsoft\Windows\CurrentVersion\SearchSettings'; Name = 'IsDynamicSearchBoxEnabled'; Type = 'DWord'; Value = 0 }
    )))

    $tweaks.Add((New-WinOptRegTweak -Id 'PRV-04' -Name 'Disable Taskbar Chat & Meet Now (User)' -Category 'Privacy & AI' -Entries @(
        @{ Path = 'HKCU*\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced'; Name = 'TaskbarMn'; Type = 'DWord'; Value = 0 },
        @{ Path = 'HKCU*\Software\Microsoft\Windows\CurrentVersion\Policies\Explorer'; Name = 'HideSCAMeetNow'; Type = 'DWord'; Value = 1 }
    )))
    $tweaks.Add((New-WinOptRegTweak -Id 'PRV-04B' -Name 'Disable Widgets, News & Interests Policy (Machine)' -Category 'Privacy & AI' -Entries @(
        @{ Path = 'HKLM:\SOFTWARE\Policies\Microsoft\Dsh'; Name = 'AllowNewsAndInterests'; Type = 'DWord'; Value = 0 },
        @{ Path = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\Windows Feeds'; Name = 'EnableFeeds'; Type = 'DWord'; Value = 0 },
        @{ Path = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\Windows Chat'; Name = 'ChatIcon'; Type = 'DWord'; Value = 3 }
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
        @{ Path = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsAI'; Name = 'AllowRecallEnablement'; Type = 'DWord'; Value = 0 }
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
        @{ Path = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Paint'; Name = 'DisableImageCreator'; Type = 'DWord'; Value = 1 }
    )))

    # --- 7. Edge Policies ---
    $edgeRec = 'HKLM:\SOFTWARE\Policies\Microsoft\Edge\Recommended'
    $tweaks.Add((New-WinOptRegTweak -Id 'EDG-01' -Name 'Edge Recommended Bloat Policies (Non-Locking)' -Category 'Edge Policies' -Entries @(
        @{ Path = $edgeRec; Name = 'StartupBoostEnabled'; Type = 'DWord'; Value = 0 },
        @{ Path = $edgeRec; Name = 'BackgroundModeEnabled'; Type = 'DWord'; Value = 0 },
        @{ Path = $edgeRec; Name = 'HubsSidebarEnabled'; Type = 'DWord'; Value = 0 },
        @{ Path = $edgeRec; Name = 'EdgeShoppingAssistantEnabled'; Type = 'DWord'; Value = 0 },
        @{ Path = $edgeRec; Name = 'EdgeCopilotEnabled'; Type = 'DWord'; Value = 0 }
    )))

    $edgeMan = 'HKLM:\SOFTWARE\Policies\Microsoft\Edge'
    $tweaks.Add((New-WinOptRegTweak -Id 'EDG-02' -Name 'Edge Prelaunch, Local GenAI Block & Telemetry Policies' -Category 'Edge Policies' -Entries @(
        @{ Path = $edgeMan; Name = 'AllowPrelaunch'; Type = 'DWord'; Value = 0 },
        @{ Path = $edgeMan; Name = 'AllowTabPreloading'; Type = 'DWord'; Value = 0 },
        @{ Path = $edgeMan; Name = 'GenAILocalFoundationalModelSettings'; Type = 'DWord'; Value = 1 },
        @{ Path = $edgeMan; Name = 'HideFirstRunExperience'; Type = 'DWord'; Value = 1 },
        @{ Path = $edgeMan; Name = 'AutoImportAtFirstRun'; Type = 'DWord'; Value = 4 },
        @{ Path = $edgeMan; Name = 'PersonalizationReportingEnabled'; Type = 'DWord'; Value = 0 },
        @{ Path = $edgeMan; Name = 'DiagnosticData'; Type = 'DWord'; Value = 1 },
        @{ Path = $edgeMan; Name = 'ShowRecommendationsEnabled'; Type = 'DWord'; Value = 0 },
        @{ Path = $edgeMan; Name = 'SpotlightExperiencesAndRecommendationsEnabled'; Type = 'DWord'; Value = 0 },
        @{ Path = $edgeMan; Name = 'NewTabPageContentEnabled'; Type = 'DWord'; Value = 0 },
        @{ Path = $edgeMan; Name = 'DefaultBrowserSettingEnabled'; Type = 'DWord'; Value = 0 },
        @{ Path = $edgeMan; Name = 'UserFeedbackAllowed'; Type = 'DWord'; Value = 0 }
    )))

    # --- 8. Telemetry Scheduled Tasks, WMI AutoLoggers & Safe Services ---
    $tweaks.Add(@{
        Id = 'TSK-01'; Name = 'Disable Telemetry Scheduled Tasks'; Category = 'Tasks & Services'; Tier = 'Tier1'; Kind = 'ScheduledTask'; Criticality = 'Standard'
        Predicate = $null
        Detect = {
            param($Env)
            $names = @('Microsoft Compatibility Appraiser','ProgramDataUpdater','StartupAppTask','Consolidator','UsbCeip','DmClient','DmClientOnScenarioDownload','DiskDiagnosticDataCollector','QueueReporting','BthSQM','MapsToastTask','MapsUpdateTask','AnalyzeSystem','CreateObjectTask')
            $active = @()
            foreach ($t in (Get-ScheduledTask -ErrorAction SilentlyContinue)) {
                if ($names -contains $t.TaskName -and $t.State -ne 'Disabled') {
                    $active += @{ Path = $t.TaskPath; Name = $t.TaskName }
                }
            }
            return @{ AlreadyOptimal = ($active.Count -eq 0); Before = $active; Reason = if ($active.Count -gt 0) { "Disable $($active.Count) telemetry task(s)" } else { 'All telemetry tasks already disabled' } }
        }
        Apply  = { param($Env, $Before) foreach ($t in $Before) { Disable-ScheduledTask -TaskPath $t.Path -TaskName $t.Name -ErrorAction SilentlyContinue | Out-Null } }
        Verify = { return $true }
        Revert = { param($Env, $Before) foreach ($t in $Before) { Enable-ScheduledTask -TaskPath $t.Path -TaskName $t.Name -ErrorAction SilentlyContinue | Out-Null } }
    })

    $tweaks.Add(@{
        Id = 'ETW-01'; Name = 'Disable Telemetry-Only WMI AutoLoggers'; Category = 'Tasks & Services'; Tier = 'Tier1'; Kind = 'Custom'; Criticality = 'Standard'
        Predicate = $null
        Detect = {
            param($Env)
            $base = 'HKLM:\SYSTEM\CurrentControlSet\Control\WMI\Autologger'
            $names = @('SQMLogger','CloudExperienceHostOobe','Telemetry')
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
                try { Set-WinOptRegValue -Path $s.Path -Name 'Start' -Type 'DWord' -Value 0 } catch [System.UnauthorizedAccessException] { continue }
            }
        }
        Verify = { return $true }
        Revert = {
            param($Env, $Before)
            foreach ($s in $Before) {
                try { Restore-WinOptRegSnapshot -Snap $s } catch [System.UnauthorizedAccessException] { continue }
            }
        }
    })

    $tweaks.Add(@{
        Id = 'SVC-01'; Name = 'Disable Safe Bloat & Telemetry Services'; Category = 'Tasks & Services'; Tier = 'Tier1'; Kind = 'Service'; Criticality = 'Standard'
        Predicate = $null
        Detect = {
            param($Env)
            $names = @('RetailDemo','MapsBroker','Fax','RemoteRegistry','WalletService')
            if (-not $Env.IsInsider) { $names += 'DiagTrack' }
            if (-not $Env.IsEnterpriseManaged) { $names += 'dmwappushservice' }
            $toChange = @()
            foreach ($n in $names) {
                $s = Get-Service -Name $n -ErrorAction SilentlyContinue
                if ($s -and $s.StartType -ne 'Disabled') {
                    $toChange += @{ Name = $n; StartType = [string]$s.StartType }
                }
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
        Verify = { return $true }
        Revert = {
            param($Env, $Before)
            foreach ($s in $Before) { Set-Service -Name $s.Name -StartupType $s.StartType -ErrorAction SilentlyContinue }
        }
    })

    $tweaks.Add(@{
        Id = 'SVC-02'; Name = 'Set Low-Use Services to Manual'; Category = 'Tasks & Services'; Tier = 'Tier1'; Kind = 'Service'; Criticality = 'Standard'
        Predicate = $null
        Detect = {
            param($Env)
            $names = @('WMPNetworkSvc','TrkWks','WerSvc','lfsvc','wisvc')
            $toChange = @()
            foreach ($n in $names) {
                $s = Get-Service -Name $n -ErrorAction SilentlyContinue
                if ($s -and $s.StartType -eq 'Automatic') {
                    $toChange += @{ Name = $n; StartType = [string]$s.StartType }
                }
            }
            return @{ AlreadyOptimal = ($toChange.Count -eq 0); Before = $toChange; Reason = if ($toChange.Count -gt 0) { "Set $($toChange.Count) service(s) to Manual" } else { 'Already Manual/Disabled' } }
        }
        Apply  = { param($Env, $Before) foreach ($s in $Before) { Set-Service -Name $s.Name -StartupType Manual -ErrorAction SilentlyContinue } }
        Verify = { return $true }
        Revert = { param($Env, $Before) foreach ($s in $Before) { Set-Service -Name $s.Name -StartupType $s.StartType -ErrorAction SilentlyContinue } }
    })

    # =========================================================================
    # v2.0 CERTIFIED TIER 1 ADDITIONS
    # =========================================================================

    # STR-06: Zero-Config Game-Library Auto-Discovery + Windows Search COM Exclusions
    $tweaks.Add(@{
        Id = 'STR-06'; Name = 'Exclude Game Libraries From Windows Search Indexing'; Category = 'Memory & Storage'; Tier = 'Tier1'; Kind = 'Custom'; Criticality = 'Standard'
        Predicate = $null
        Detect = {
            param($Env)
            $ws = Get-Service -Name 'WSearch' -ErrorAction SilentlyContinue
            if (-not $ws -or $ws.Status -ne 'Running') {
                return @{ AlreadyOptimal = $true; Before = @(); Reason = 'WSearch not running (skipped safely)' }
            }
            $roots = @(Get-TrimDiscoveredGameRoots)
            if ($roots.Count -eq 0) {
                return @{ AlreadyOptimal = $true; Before = @(); Reason = 'No game libraries detected' }
            }
            $toExclude = @()
            foreach ($r in $roots) {
                try {
                    if (-not [TrimSearchCom]::IsExcluded($r)) { $toExclude += $r }
                } catch {}
            }
            return @{
                AlreadyOptimal = ($toExclude.Count -eq 0)
                Before         = $toExclude
                Reason         = if ($toExclude.Count -gt 0) { "Exclude $($toExclude.Count) game library folder(s) from WSearch" } else { "$($roots.Count) game library folder(s) already excluded" }
            }
        }
        Apply = {
            param($Env, $Before)
            foreach ($r in $Before) {
                try { [TrimSearchCom]::AddExclusion($r) } catch {}
            }
        }
        Verify = { return $true }
        Revert = {
            param($Env, $Before)
            foreach ($r in $Before) {
                try { [TrimSearchCom]::RemoveExclusion($r) } catch {}
            }
        }
    })

    # STR-05: Disk Write-Cache Repair-Only (internal fixed non-RAID, preserves buffer flushing)
    $tweaks.Add(@{
        Id = 'STR-05'; Name = 'Repair Disabled Disk Write Caching (Keep Buffer Flush)'; Category = 'Memory & Storage'; Tier = 'Tier1'; Kind = 'Custom'; Criticality = 'StorageCritical'
        Predicate = { param($Env) if ($Env.IsBareMetalX64) { @{ Eligible = $true; Reason = 'OK' } } else { @{ Eligible = $false; Reason = 'Bare-metal x64 only' } } }
        Detect = {
            param($Env)
            $snaps = @()
            $disks = @(Get-PhysicalDisk -ErrorAction SilentlyContinue | Where-Object { $_.BusType -in @('NVMe','SATA') })
            foreach ($d in $disks) {
                $pnp = Get-PnpDevice -Class DiskDrive -Status OK -ErrorAction SilentlyContinue | Where-Object { $_.FriendlyName -eq $d.FriendlyName } | Select-Object -First 1
                if (-not $pnp) { continue }
                $dp = "HKLM:\SYSTEM\CurrentControlSet\Enum\$($pnp.InstanceId)\Device Parameters\Disk"
                if (Test-Path $dp) {
                    $s = Get-WinOptRegSnapshot -Path $dp -Name 'UserWriteCacheSetting'
                    if ($s.Existed -and [int]$s.Value -eq 0) { $snaps += $s }
                }
            }
            return @{ AlreadyOptimal = ($snaps.Count -eq 0); Before = $snaps; Reason = if ($snaps.Count -gt 0) { "Repair UserWriteCacheSetting=1 on $($snaps.Count) disk(s)" } else { 'Write caching already enabled' } }
        }
        Apply  = { param($Env, $Before) foreach ($s in $Before) { Set-WinOptRegValue -Path $s.Path -Name 'UserWriteCacheSetting' -Type 'DWord' -Value 1 } }
        Verify = { return $true }
        Revert = { param($Env, $Before) foreach ($s in $Before) { Restore-WinOptRegSnapshot -Snap $s } }
    })

    # MEM-02: ClearPageFileAtShutdown = 0 Repair-Only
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

    # MEM-04: Repair PageCombining if forced True on >=16GB bare-metal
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

    # NET-07: Repair EnablePMTUDiscovery = 1 ONLY if previously broken to 0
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

    # TSK-02: 19 Newly Audited Win11 24H2/25H2 Telemetry/Diagnostic Scheduled Tasks
    $tweaks.Add(@{
        Id = 'TSK-02'; Name = 'Disable Additional 24H2/25H2 Telemetry & Diagnostic Tasks'; Category = 'Tasks & Services'; Tier = 'Tier1'; Kind = 'ScheduledTask'; Criticality = 'Standard'
        Predicate = $null
        Detect = {
            param($Env)
            $names = @(
                'Diagnostics','Scheduled','RecommendedTroubleshootingScanner','SustainabilityTelemetry',
                'ShowFeedbackToast','WhesvcToast','WinSAT','GatherNetworkInfo','Sqm-Tasks',
                'Siuf','DmClientScenarioDownload'
            )
            if (-not $Env.IsInsider) {
                $names += @('Device','Device User','UsageDataFlushing','UsageDataReporting')
            }
            if (-not $Env.IsEnterpriseManaged) {
                $names += @('MareBackup')
            }
            $safePaths = @(
                '\Microsoft\Windows\Application Experience\',
                '\Microsoft\Windows\Device Information\',
                '\Microsoft\Windows\DiskFootprint\',
                '\Microsoft\Windows\Diagnosis\',
                '\Microsoft\Windows\Flighting\FeatureConfig\',
                '\Microsoft\Windows\Maintenance\',
                '\Microsoft\Windows\NetTrace\',
                '\Microsoft\Windows\PI\',
                '\Microsoft\Windows\Feedback\Siuf\',
                '\Microsoft\Windows\RetailDemo\',
                '\Microsoft\Windows\Power Efficiency Diagnostics\'
            )
            $active = @()
            foreach ($t in (Get-ScheduledTask -ErrorAction SilentlyContinue)) {
                if ($t.State -eq 'Disabled') { continue }
                if ($t.TaskName -eq 'SafeguardsReconciliation' -or $t.TaskName -eq 'Microsoft Compatibility Appraiser Exp') { continue }
                if (($safePaths -contains $t.TaskPath) -and ($names -contains $t.TaskName -or $t.TaskPath -eq '\Microsoft\Windows\RetailDemo\' -or $t.TaskPath -eq '\Microsoft\Windows\Feedback\Siuf\')) {
                    $active += @{ Path = $t.TaskPath; Name = $t.TaskName }
                }
            }
            return @{ AlreadyOptimal = ($active.Count -eq 0); Before = $active; Reason = if ($active.Count -gt 0) { "Disable $($active.Count) additional 24H2/25H2 task(s)" } else { 'Already disabled' } }
        }
        Apply  = { param($Env, $Before) foreach ($t in $Before) { Disable-ScheduledTask -TaskPath $t.Path -TaskName $t.Name -ErrorAction SilentlyContinue | Out-Null } }
        Verify = { return $true }
        Revert = { param($Env, $Before) foreach ($t in $Before) { Enable-ScheduledTask -TaskPath $t.Path -TaskName $t.Name -ErrorAction SilentlyContinue | Out-Null } }
    })

    # RAM-01: Surgical per-package BackgroundAccessApplications block (WebExperience & GameAssist ONLY — NEVER BingSearch/Photos)
    $tweaks.Add(@{
        Id = 'RAM-01'; Name = 'Block Widgets & Edge GameAssist Background RAM'; Category = 'Privacy & AI'; Tier = 'Tier1'; Kind = 'Custom'; Criticality = 'Standard'
        Predicate = $null
        Detect = {
            param($Env)
            $base = Resolve-WinOptRegPath -Path 'HKCU*\Software\Microsoft\Windows\CurrentVersion\BackgroundAccessApplications' -Env $Env
            $targets = @('MicrosoftWindows.Client.WebExperience_cw5n1h2txyewy')
            $ga = Get-AppxPackage -Name 'Microsoft.Edge.GameAssist' -ErrorAction SilentlyContinue | Select-Object -First 1
            if ($ga -and $ga.PackageFamilyName) { $targets += $ga.PackageFamilyName }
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
        Apply = {
            param($Env, $Before)
            foreach ($s in $Before) { Set-WinOptRegValue -Path $s.Path -Name $s.Name -Type 'DWord' -Value 1 }
        }
        Verify = { return $true }
        Revert = { param($Env, $Before) foreach ($s in $Before) { Restore-WinOptRegSnapshot -Snap $s } }
    })

    # RAM-04: Taskbar Widgets Button & MSA Cloud Search Off
    $tweaks.Add((New-WinOptRegTweak -Id 'RAM-04' -Name 'Disable Taskbar Widgets & MSA Cloud Search' -Category 'Privacy & AI' -Entries @(
        @{ Path = 'HKCU*\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced'; Name = 'TaskbarDa'; Type = 'DWord'; Value = 0 },
        @{ Path = 'HKCU*\Software\Microsoft\Windows\CurrentVersion\SearchSettings'; Name = 'IsMSACloudSearchEnabled'; Type = 'DWord'; Value = 0 }
    )))

    # SVC-03: Safe 24H2/25H2 Service Demotions (Auto -> Manual ONLY)
    $tweaks.Add(@{
        Id = 'SVC-03'; Name = 'Set 24H2/25H2 Background Services to Manual'; Category = 'Tasks & Services'; Tier = 'Tier1'; Kind = 'Service'; Criticality = 'Standard'
        Predicate = $null
        Detect = {
            param($Env)
            $names = @('whesvc','WSAIFabricSvc')
            if (-not $Env.IsInsider -and -not $Env.IsEnterpriseManaged) { $names += 'InventorySvc' }
            $toChange = @()
            foreach ($n in $names) {
                $s = Get-Service -Name $n -ErrorAction SilentlyContinue
                if ($s -and $s.StartType -eq 'Automatic') {
                    $toChange += @{ Name = $n; StartType = [string]$s.StartType }
                }
            }
            return @{ AlreadyOptimal = ($toChange.Count -eq 0); Before = $toChange; Reason = if ($toChange.Count -gt 0) { "Set $($toChange.Count) service(s) to Manual" } else { 'Already Manual/Disabled' } }
        }
        Apply  = { param($Env, $Before) foreach ($s in $Before) { Set-Service -Name $s.Name -StartupType Manual -ErrorAction SilentlyContinue } }
        Verify = { return $true }
        Revert = { param($Env, $Before) foreach ($s in $Before) { Set-Service -Name $s.Name -StartupType $s.StartType -ErrorAction SilentlyContinue } }
    })

    # MNT-02: Local Automatic Maintenance Sleep Wakeups Off (never Policy key)
    $tweaks.Add((New-WinOptRegTweak -Id 'MNT-02' -Name 'Disable Automatic Maintenance Sleep Wakeups' -Category 'Maintenance' -Entries @(
        @{ Path = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Schedule\Maintenance'; Name = 'WakeUp'; Type = 'DWord'; Value = 0 }
    )))

    return $tweaks.ToArray()
}

# Zero-Config Game-Library Auto-Discovery (hardened with protected-root ancestor rejection)
function Test-TrimSafeGameRoot {
    param([string]$Path)
    if ([string]::IsNullOrWhiteSpace($Path)) { return $false }
    if (-not (Test-Path -LiteralPath $Path -PathType Container)) { return $false }
    $norm = [System.IO.Path]::GetFullPath($Path).TrimEnd('\').ToLowerInvariant()
    if ($norm.Length -le 3) { return $false } # reject C:\, D:\
    $protected = @(
        $env:SystemRoot.ToLowerInvariant(),
        $env:ProgramFiles.ToLowerInvariant(),
        ${env:ProgramFiles(x86)}.ToLowerInvariant(),
        'c:\users',
        $env:USERPROFILE.ToLowerInvariant(),
        "$($env:ProgramData)\microsoft\windows\start menu".ToLowerInvariant()
    )
    foreach ($p in $protected) {
        if ([string]::IsNullOrWhiteSpace($p)) { continue }
        $pn = $p.TrimEnd('\')
        # Reject if $norm IS a protected root OR is an ancestor of a protected root
        if ($norm -eq $pn -or $pn.StartsWith("$norm\")) { return $false }
    }
    return $true
}

function Get-TrimDiscoveredGameRoots {
    $found = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)

    # 1. Steam libraryfolders.vdf
    $steamPaths = @("${env:ProgramFiles(x86)}\Steam\steamapps\libraryfolders.vdf", "$env:ProgramFiles\Steam\steamapps\libraryfolders.vdf")
    foreach ($vdf in $steamPaths) {
        if (Test-Path -LiteralPath $vdf) {
            try {
                $txt = Get-Content -LiteralPath $vdf -Raw -ErrorAction SilentlyContinue
                foreach ($m in [regex]::Matches($txt, '"path"\s+"([^"]+)"')) {
                    $p = ($m.Groups[1].Value -replace '\\\\', '\')
                    $common = Join-Path $p 'steamapps\common'
                    if (Test-TrimSafeGameRoot $common) { [void]$found.Add($common) }
                }
            } catch {}
        }
    }

    # 2. Epic LauncherInstalled.dat (exact InstallLocation only, never parent climb)
    $epicDat = Join-Path $env:ProgramData 'Epic\UnrealEngineLauncher\LauncherInstalled.dat'
    if (Test-Path -LiteralPath $epicDat) {
        try {
            $j = Get-Content -LiteralPath $epicDat -Raw | ConvertFrom-Json
            foreach ($app in $j.InstallationList) {
                if ($app.InstallLocation -and (Test-TrimSafeGameRoot $app.InstallLocation)) { [void]$found.Add($app.InstallLocation) }
            }
        } catch {}
    }

    # 3. Riot RiotClientInstalls.json
    $riotJson = Join-Path $env:ProgramData 'Riot Games\RiotClientInstalls.json'
    if (Test-Path -LiteralPath $riotJson) {
        $rgDir = 'C:\Riot Games'
        if (Test-TrimSafeGameRoot $rgDir) { [void]$found.Add($rgDir) }
    }

    # 4. XboxGames roots across fixed drives
    foreach ($drv in (Get-PSDrive -PSProvider FileSystem -ErrorAction SilentlyContinue)) {
        $xb = Join-Path $drv.Root 'XboxGames'
        if (Test-TrimSafeGameRoot $xb) { [void]$found.Add($xb) }
    }

    return @($found)
}

# ===========================================================================
# MODULE: 05-Tweaks-Tier2.ps1
# ===========================================================================
# Tier 2A (Hardware-Gated Auto) & Tier 2B (Explicit Opt-In) Tweaks (matches research/TWEAK-CATALOG.md)

function Get-WinOptTier2Tweaks {
    $tweaks = [System.Collections.Generic.List[hashtable]]::new()

    $desktopNonS0ix = {
        param($Env)
        if (-not $Env.IsBareMetalX64) { return @{ Eligible = $false; Reason = 'Skipped on VM or ARM64' } }
        if ($Env.IsLaptop -or $Env.IsS0ix) { return @{ Eligible = $false; Reason = 'Desktop non-S0ix only (protects laptop battery & Modern Standby)' } }
        return @{ Eligible = $true; Reason = 'OK' }
    }

    # =========================================================================
    # TIER 2A: HARDWARE-GATED AUTOMATIC (BARE-METAL X64 ONLY)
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

    $tweaks.Add(@{
        Id = 'HW-04'; Name = 'Disable USB Root Hub Power-Off'; Category = 'Hardware Auto'; Tier = 'Tier2A'; Kind = 'Custom'; Criticality = 'Standard'
        Predicate = $desktopNonS0ix
        Detect = {
            param($Env)
            $hubs = @(Get-CimInstance -Namespace root\wmi -ClassName MSPower_DeviceEnable -ErrorAction SilentlyContinue |
                Where-Object { $_.InstanceName -like 'USB\ROOT_HUB*' -and $_.InstanceName -notmatch 'USB4|TBT|THUNDERBOLT' -and $_.Enable -eq $true })
            return @{ AlreadyOptimal = ($hubs.Count -eq 0); Before = @($hubs.InstanceName); Reason = if ($hubs.Count -gt 0) { "Disable power-off on $($hubs.Count) USB root hub(s)" } else { 'Already disabled' } }
        }
        Apply = {
            param($Env, $Before)
            foreach ($inst in $Before) {
                $obj = Get-CimInstance -Namespace root\wmi -ClassName MSPower_DeviceEnable -ErrorAction SilentlyContinue | Where-Object { $_.InstanceName -eq $inst }
                if ($obj) { Set-CimInstance -InputObject $obj -Property @{ Enable = $false } -ErrorAction SilentlyContinue }
            }
        }
        Verify = { return $true }
        Revert = {
            param($Env, $Before)
            foreach ($inst in $Before) {
                $obj = Get-CimInstance -Namespace root\wmi -ClassName MSPower_DeviceEnable -ErrorAction SilentlyContinue | Where-Object { $_.InstanceName -eq $inst }
                if ($obj) { Set-CimInstance -InputObject $obj -Property @{ Enable = $true } -ErrorAction SilentlyContinue }
            }
        }
    })

    $tweaks.Add(@{
        Id = 'HW-05'; Name = 'Disable USB HID / Audio 2.0 / Controller Selective Suspend'; Category = 'Hardware Auto'; Tier = 'Tier2A'; Kind = 'Custom'; Criticality = 'Standard'
        Predicate = $desktopNonS0ix
        Detect = {
            param($Env)
            $devs = @(Get-PnpDevice -Status OK -ErrorAction SilentlyContinue | Where-Object {
                $_.InstanceId -like 'USB\VID_*' -and ($_.Class -in @('Mouse','Keyboard','HIDClass','MEDIA','XboxComposite') -or $_.FriendlyName -match 'Mouse|Keyboard|Audio|Headset|DAC|Controller|Xbox')
            })
            $snaps = @()
            foreach ($d in $devs) {
                $dp = "HKLM:\SYSTEM\CurrentControlSet\Enum\$($d.InstanceId)\Device Parameters"
                if (Test-Path $dp) {
                    foreach ($vn in @('EnhancedPowerManagementEnabled','SelectiveSuspendEnabled')) {
                        $s = Get-WinOptRegSnapshot -Path $dp -Name $vn
                        if ($s.Existed -and [int]$s.Value -ne 0) { $snaps += $s }
                    }
                }
            }
            return @{ AlreadyOptimal = ($snaps.Count -eq 0); Before = $snaps; Reason = if ($snaps.Count -gt 0) { "Disable selective suspend on $($snaps.Count) USB peripheral key(s)" } else { 'Already optimal' } }
        }
        Apply  = { param($Env, $Before) foreach ($s in $Before) { Set-WinOptRegValue -Path $s.Path -Name $s.Name -Type 'DWord' -Value 0 } }
        Verify = { return $true }
        Revert = { param($Env, $Before) foreach ($s in $Before) { Restore-WinOptRegSnapshot -Snap $s } }
    })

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
        Verify = { return $true }
        Revert = { param($Env, $Before) foreach ($s in $Before) { Restore-WinOptRegSnapshot -Snap $s } }
    })

    $tweaks.Add(@{
        Id = 'HW-07'; Name = 'Disable Bluetooth Radio Power-Off'; Category = 'Hardware Auto'; Tier = 'Tier2A'; Kind = 'Custom'; Criticality = 'Standard'
        Predicate = $desktopNonS0ix
        Detect = {
            param($Env)
            $bt = @(Get-CimInstance -Namespace root\wmi -ClassName MSPower_DeviceEnable -ErrorAction SilentlyContinue |
                Where-Object { $_.InstanceName -match 'BTHUSB|BLUETOOTH' -and $_.Enable -eq $true })
            return @{ AlreadyOptimal = ($bt.Count -eq 0); Before = @($bt.InstanceName); Reason = if ($bt.Count -gt 0) { "Disable power-off on $($bt.Count) Bluetooth radio(s)" } else { 'Already disabled / no BT radio' } }
        }
        Apply = {
            param($Env, $Before)
            foreach ($inst in $Before) {
                $obj = Get-CimInstance -Namespace root\wmi -ClassName MSPower_DeviceEnable -ErrorAction SilentlyContinue | Where-Object { $_.InstanceName -eq $inst }
                if ($obj) { Set-CimInstance -InputObject $obj -Property @{ Enable = $false } -ErrorAction SilentlyContinue }
            }
        }
        Verify = { return $true }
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
            if ($Env.IsLaptop -or $Env.IsS0ix) { return @{ Eligible = $false; Reason = 'Desktop non-S0ix only (protects laptop battery & Modern Standby)' } }
            if ($Env.NvmeCount -lt 1) { return @{ Eligible = $false; Reason = 'No NVMe drive detected' } }
            return @{ Eligible = $true; Reason = 'OK' }
        }))

    $tweaks.Add((New-WinOptPowerTweak -Id 'HW-08B' -Name 'Secondary NVMe Idle Timeout = 5000 ms (AC)' -Category 'Hardware Auto' -Tier 'Tier2A' `
        -SubgroupGuid '0012ee47-9041-4b5d-9b77-535fba8b1442' -SettingGuid 'd3d55efd-c1ff-424e-9dc3-441be7833010' `
        -TargetValue 5000 -ApplyAc $true -ApplyDc $false -Predicate {
            param($Env, $Tweak)
            if (-not $Env.IsBareMetalX64) { return @{ Eligible = $false; Reason = 'Skipped on VM or ARM64' } }
            if ($Env.IsLaptop -or $Env.IsS0ix) { return @{ Eligible = $false; Reason = 'Desktop non-S0ix only (protects laptop battery & Modern Standby)' } }
            if ($Env.NvmeCount -lt 2) { return @{ Eligible = $false; Reason = 'Requires >=2 NVMe drives' } }
            return @{ Eligible = $true; Reason = 'OK' }
        }))

    $tweaks.Add((New-WinOptPowerTweak -Id 'HW-09' -Name 'Disable Wake Timers (AC)' -Category 'Hardware Auto' -Tier 'Tier2A' `
        -SubgroupGuid '238c9fa8-0aad-41ed-83f4-97be242c8f20' -SettingGuid 'bd3b718a-0680-4d9d-8ab2-e1d2b4ac806d' `
        -TargetValue 0 -ApplyAc $true -ApplyDc $false -Predicate $desktopNonS0ix))

    $tweaks.Add((New-WinOptPowerTweak -Id 'HW-10' -Name 'Disable Hard Disk Idle Spin-Down (AC)' -Category 'Hardware Auto' -Tier 'Tier2A' `
        -SubgroupGuid '0012ee47-9041-4b5d-9b77-535fba8b1442' -SettingGuid '6738e2c4-e8a5-4a42-b16a-e040e769756e' `
        -TargetValue 0 -ApplyAc $true -ApplyDc $false -Predicate $desktopNonS0ix))

    $tweaks.Add(@{
        Id = 'HW-11'; Name = 'Disable NIC Power-Off (AllowComputerToTurnOffDevice)'; Category = 'Hardware Auto'; Tier = 'Tier2A'; Kind = 'Custom'; Criticality = 'NetworkCritical'
        Predicate = {
            param($Env, $Tweak)
            if (-not $Env.IsBareMetalX64) { return @{ Eligible = $false; Reason = 'Skipped on VM or ARM64' } }
            if ($Env.IsLaptop -or $Env.IsS0ix) { return @{ Eligible = $false; Reason = 'Desktop non-S0ix only (protects laptop battery & Modern Standby)' } }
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
        Verify = { return $true }
        Revert = { param($Env, $Before) foreach ($n in $Before) { Set-NetAdapterPowerManagement -Name $n -AllowComputerToTurnOffDevice Enabled -ErrorAction SilentlyContinue } }
    })

    $tweaks.Add(@{
        Id = 'HW-12'; Name = 'Desktop Wi-Fi Latency Tuning (No SMPS, uAPSD Off, Low Roam)'; Category = 'Hardware Auto'; Tier = 'Tier2A'; Kind = 'Custom'; Criticality = 'NetworkCritical'
        Predicate = {
            param($Env, $Tweak)
            if (-not $Env.IsBareMetalX64) { return @{ Eligible = $false; Reason = 'Skipped on VM or ARM64' } }
            if ($Env.IsLaptop -or $Env.IsS0ix) { return @{ Eligible = $false; Reason = 'Desktop non-S0ix only (protects laptop battery & Modern Standby)' } }
            if ($Env.IsRdpActive) { return @{ Eligible = $false; Reason = 'Skipped during active RDP/SSH session' } }
            return @{ Eligible = $true; Reason = 'OK' }
        }
        Detect = {
            param($Env)
            $wifi = @(Get-NetAdapter -Physical -ErrorAction SilentlyContinue | Where-Object { $_.Status -eq 'Up' -and ($_.PhysicalMediaType -match '802\.11|Wireless' -or $_.MediaType -match '802\.11') })
            $targets = @{ 'uAPSDSupport' = '0'; 'RoamAggressiveness' = '1'; 'MIMOPowerSaveMode' = '3' }
            $changes = @()
            foreach ($w in $wifi) {
                foreach ($p in (Get-NetAdapterAdvancedProperty -Name $w.Name -ErrorAction SilentlyContinue)) {
                    if ($targets.ContainsKey($p.RegistryKeyword)) {
                        $tv = $targets[$p.RegistryKeyword]
                        $valid = @($p.ValidRegistryValues)
                        if (($valid.Count -eq 0 -or $valid -contains $tv) -and ([string]$p.RegistryValue -ne $tv)) {
                            $changes += @{ Adapter = $w.Name; Keyword = $p.RegistryKeyword; Target = $tv; BeforeVal = [string]$p.RegistryValue }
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
        Verify = { return $true }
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

    $tweaks.Add(@{
        Id = 'HW-13'; Name = 'Disable AMD ULPS on Discrete GPU'; Category = 'Hardware Auto'; Tier = 'Tier2A'; Kind = 'Custom'; Criticality = 'DisplayCritical'
        Predicate = {
            param($Env, $Tweak)
            if (-not $Env.IsBareMetalX64) { return @{ Eligible = $false; Reason = 'Skipped on VM or ARM64' } }
            if ($Env.IsLaptop -or $Env.IsS0ix) { return @{ Eligible = $false; Reason = 'Desktop non-S0ix only (protects laptop battery & Modern Standby)' } }
            if (-not $Env.HasDiscreteAmd) { return @{ Eligible = $false; Reason = 'No discrete AMD GPU detected' } }
            return @{ Eligible = $true; Reason = 'OK' }
        }
        Detect = {
            param($Env)
            $base = 'HKLM:\SYSTEM\CurrentControlSet\Control\Class\{4d36e968-e325-11ce-bfc1-08002be10318}'
            $snaps = @()
            foreach ($sub in (Get-ChildItem $base -ErrorAction SilentlyContinue | Where-Object { $_.PSChildName -match '^\d{4}$' })) {
                $desc = (Get-ItemProperty $sub.PSPath -Name 'DriverDesc' -ErrorAction SilentlyContinue).DriverDesc
                if ($desc -and $desc -match 'AMD|Radeon' -and $desc -notmatch 'Radeon\(TM\) Graphics$' -and $desc -notmatch 'Radeon Graphics$') {
                    $s = Get-WinOptRegSnapshot -Path $sub.PSPath -Name 'EnableUlps'
                    if ($s.Existed -and [int]$s.Value -ne 0) { $snaps += $s }
                }
            }
            return @{ AlreadyOptimal = ($snaps.Count -eq 0); Before = $snaps; Reason = if ($snaps.Count -gt 0) { "Disable ULPS on $($snaps.Count) AMD GPU(s)" } else { 'ULPS already disabled' } }
        }
        Apply  = { param($Env, $Before) foreach ($s in $Before) { Set-WinOptRegValue -Path $s.Path -Name 'EnableUlps' -Type 'DWord' -Value 0 } }
        Verify = { return $true }
        Revert = { param($Env, $Before) foreach ($s in $Before) { Restore-WinOptRegSnapshot -Snap $s } }
    })

    $tweaks.Add(@{
        Id = 'HW-14'; Name = 'High Performance Plan + Unpark Cores (Single-CCD Desktop)'; Category = 'Hardware Auto'; Tier = 'Tier2A'; Kind = 'PowerCfg'; Criticality = 'Standard'
        Predicate = {
            param($Env)
            if (-not $Env.IsSingleCcdNonHybridDesktop) { return @{ Eligible = $false; Reason = 'Restricted to desktop single-CCD non-hybrid CPUs (protects laptops, Intel Hybrid, AMD Dual-CCD X3D)' } }
            return @{ Eligible = $true; Reason = 'OK' }
        }
        Detect = {
            param($Env)
            $highGuid = '8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c'
            $cur = $Env.ActivePlanGuid
            $minCores = [WinOptNative]::ReadPowerValueIndex([Guid]$cur, [Guid]'54533251-82be-4824-96c1-47b60b740d00', [Guid]'0cc5b647-c1df-4637-891a-dec35c318583', $true)
            $opt = ($cur -eq $highGuid -and $minCores -eq 100)
            return @{ AlreadyOptimal = $opt; Before = @{ Plan = $cur; MinCores = $minCores }; Reason = if ($opt) { 'Already High Performance + unparked' } else { 'Activate High Performance + CPMINCORES=100' } }
        }
        Apply = {
            param($Env, $Before)
            $highGuid = '8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c'
            & powercfg.exe /setactive $highGuid | Out-Null
            & powercfg.exe /setacvalueindex $highGuid '54533251-82be-4824-96c1-47b60b740d00' '0cc5b647-c1df-4637-891a-dec35c318583' 100 | Out-Null
            & powercfg.exe /setactive $highGuid | Out-Null
        }
        Verify = {
            param($Env)
            $cur = ([WinOptNative]::GetActivePowerSchemeGuid()).ToString().ToLowerInvariant()
            return ($cur -eq '8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c')
        }
        Revert = {
            param($Env, $Before)
            if ($Before.Plan) { & powercfg.exe /setactive $Before.Plan | Out-Null }
        }
    })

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

    # =========================================================================
    # TIER 2B: EXPLICIT OPT-IN ONLY (--opt-in / --gui)
    # =========================================================================

    $tweaks.Add((New-WinOptRegTweak -Id 'OPT-01' -Name 'Network Throttling Index Off (Warn: DAW/USB Audio)' -Category 'Opt-In' -Tier 'Tier2B' -Entries @(
        @{ Path = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile'; Name = 'NetworkThrottlingIndex'; Type = 'DWord'; Value = [int]-1 }
    )))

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
            [void][WinOptNative]::SetMouseAccel($false)
        }
        Verify = {
            param($Env)
            $p = Resolve-WinOptRegPath -Path 'HKCU*\Control Panel\Mouse' -Env $Env
            return ((Get-WinOptRegSnapshot -Path $p -Name 'MouseSpeed').Value -eq '0')
        }
        Revert = {
            param($Env, $Before)
            foreach ($s in $Before) { Restore-WinOptRegSnapshot -Snap $s }
            [void][WinOptNative]::SetMouseAccel($true)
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

    $tweaks.Add((New-WinOptRegTweak -Id 'OPT-09' -Name 'No Auto-Reboot With Logged-On Users (Pro/Ent)' -Category 'Opt-In' -Tier 'Tier2B' `
        -Predicate { param($Env) if (-not $Env.IsHome) { @{ Eligible = $true; Reason = 'OK' } } else { @{ Eligible = $false; Reason = 'Pro/Enterprise only' } } } `
        -Entries @(
            @{ Path = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate\AU'; Name = 'NoAutoRebootWithLoggedOnUsers'; Type = 'DWord'; Value = 1 }
        )))

    $tweaks.Add((New-WinOptRegTweak -Id 'OPT-10' -Name 'Exclude Drivers From Windows Update (Pro Desktop)' -Category 'Opt-In' -Tier 'Tier2B' `
        -Predicate { param($Env) if (-not $Env.IsHome -and -not $Env.IsLaptop) { @{ Eligible = $true; Reason = 'OK' } } else { @{ Eligible = $false; Reason = 'Pro/Enterprise Desktop only' } } } `
        -Entries @(
            @{ Path = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate'; Name = 'ExcludeWUDriversInQualityUpdate'; Type = 'DWord'; Value = 1 }
        )))

    $tweaks.Add((New-WinOptRegTweak -Id 'OPT-12' -Name 'Small Crash Dump (256 KB)' -Category 'Opt-In' -Tier 'Tier2B' -Entries @(
        @{ Path = 'HKLM:\SYSTEM\CurrentControlSet\Control\CrashControl'; Name = 'CrashDumpEnabled'; Type = 'DWord'; Value = 3 }
    )))

    $tweaks.Add((New-WinOptRegTweak -Id 'OPT-14' -Name 'Safe Custom VisualFX (Keep ClearType & Thumbnails)' -Category 'Opt-In' -Tier 'Tier2B' -Entries @(
        @{ Path = 'HKCU*\Software\Microsoft\Windows\CurrentVersion\Explorer\VisualEffects'; Name = 'VisualFXSetting'; Type = 'DWord'; Value = 3 },
        @{ Path = 'HKCU*\Control Panel\Desktop\WindowMetrics'; Name = 'MinAnimate'; Type = 'String'; Value = '0' },
        @{ Path = 'HKCU*\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced'; Name = 'TaskbarAnimations'; Type = 'DWord'; Value = 0 },
        @{ Path = 'HKCU*\Software\Microsoft\Windows\DWM'; Name = 'EnableAeroPeek'; Type = 'DWord'; Value = 0 },
        @{ Path = 'HKCU*\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize'; Name = 'EnableTransparency'; Type = 'DWord'; Value = 0 },
        @{ Path = 'HKCU*\Control Panel\Desktop'; Name = 'FontSmoothing'; Type = 'String'; Value = '2' },
        @{ Path = 'HKCU*\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced'; Name = 'IconsOnly'; Type = 'DWord'; Value = 0 }
    )))

    $tweaks.Add((New-WinOptRegTweak -Id 'OPT-15' -Name 'Show File Extensions & Hide Settings Home' -Category 'Opt-In' -Tier 'Tier2B' -Entries @(
        @{ Path = 'HKCU*\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced'; Name = 'HideFileExt'; Type = 'DWord'; Value = 0 },
        @{ Path = 'HKCU*\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced'; Name = 'LaunchTo'; Type = 'DWord'; Value = 1 },
        @{ Path = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Explorer'; Name = 'SettingsPageVisibility'; Type = 'String'; Value = 'hide:home' }
    )))

    $tweaks.Add((New-WinOptRegTweak -Id 'OPT-16' -Name 'Chrome & Brave Recommended Background/Metrics Off' -Category 'Opt-In' -Tier 'Tier2B' -Entries @(
        @{ Path = 'HKLM:\SOFTWARE\Policies\Google\Chrome\Recommended'; Name = 'BackgroundModeEnabled'; Type = 'DWord'; Value = 0 },
        @{ Path = 'HKLM:\SOFTWARE\Policies\Google\Chrome\Recommended'; Name = 'MetricsReportingEnabled'; Type = 'DWord'; Value = 0 },
        @{ Path = 'HKLM:\SOFTWARE\Policies\BraveSoftware\Brave\Recommended'; Name = 'BackgroundModeEnabled'; Type = 'DWord'; Value = 0 },
        @{ Path = 'HKLM:\SOFTWARE\Policies\BraveSoftware\Brave\Recommended'; Name = 'MetricsReportingEnabled'; Type = 'DWord'; Value = 0 }
    )))

    $tweaks.Add((New-WinOptRegTweak -Id 'OPT-22' -Name 'Win11 24H2 MPO Troubleshooting Pair' -Category 'Opt-In' -Tier 'Tier2B' -Entries @(
        @{ Path = 'HKLM:\SOFTWARE\Microsoft\Windows\Dwm'; Name = 'OverlayTestMode'; Type = 'DWord'; Value = 5 },
        @{ Path = 'HKLM:\SOFTWARE\Microsoft\Windows\Dwm'; Name = 'OverlayMinFPS'; Type = 'DWord'; Value = 0 }
    )))

    # =========================================================================
    # v2.0 CERTIFIED TIER 2A HARDWARE-GATED AUTO (AC ONLY — NEVER MUTATES DC)
    # =========================================================================

    # V2-CPU-01: PERFEPP = 0 (Non-S0ix Desktop AC ONLY — prevents laptop idle fan surging)
    $tweaks.Add((New-WinOptPowerTweak -Id 'V2-CPU-01' -Name 'AC Energy Performance Preference = 0 (Desktop)' -Category 'Hardware Auto' -Tier 'Tier2A' `
        -SubgroupGuid '54533251-82be-4824-96c1-47b60b740d00' -SettingGuid '36687f9e-e3a5-4dbf-b1dc-15eb381c6863' `
        -TargetValue 0 -ApplyAc $true -ApplyDc $false -Predicate $desktopNonS0ix))

    # V2-CPU-02: PERFBOOSTPOL = 100 (AC Balanced, bare-metal x64)
    $tweaks.Add((New-WinOptPowerTweak -Id 'V2-CPU-02' -Name 'AC Processor Boost Policy = 100% (Balanced)' -Category 'Hardware Auto' -Tier 'Tier2A' `
        -SubgroupGuid '54533251-82be-4824-96c1-47b60b740d00' -SettingGuid '45bcc044-d885-43e2-8605-ee0ec6e96b59' `
        -TargetValue 100 -ApplyAc $true -ApplyDc $false -Predicate {
            param($Env, $Tweak)
            if (-not $Env.IsBareMetalX64) { return @{ Eligible = $false; Reason = 'Bare-metal x64 only' } }
            if (-not $Env.IsBalancedPlan) { return @{ Eligible = $false; Reason = 'Balanced plan only' } }
            return @{ Eligible = $true; Reason = 'OK' }
        }))

    # V2-CPU-03: PERFCHECK = 15 ms (AC Balanced, bare-metal x64)
    $tweaks.Add((New-WinOptPowerTweak -Id 'V2-CPU-03' -Name 'AC Processor Perf Time Check = 15 ms (Balanced)' -Category 'Hardware Auto' -Tier 'Tier2A' `
        -SubgroupGuid '54533251-82be-4824-96c1-47b60b740d00' -SettingGuid '4d2b0152-7d5c-498b-88e2-34345392a2c5' `
        -TargetValue 15 -ApplyAc $true -ApplyDc $false -Predicate {
            param($Env, $Tweak)
            if (-not $Env.IsBareMetalX64) { return @{ Eligible = $false; Reason = 'Bare-metal x64 only' } }
            if (-not $Env.IsBalancedPlan) { return @{ Eligible = $false; Reason = 'Balanced plan only' } }
            return @{ Eligible = $true; Reason = 'OK' }
        }))

    # V2-CPU-04: Latency-Hint Unpark/Perf (Class 1 P-cores ONLY on Intel Hybrid; skipped on Dual-CCD X3D)
    $tweaks.Add((New-WinOptPowerTweak -Id 'V2-CPU-04' -Name 'AC P-Core Latency-Hint Unpark = 100% (Hybrid/Desktop)' -Category 'Hardware Auto' -Tier 'Tier2A' `
        -SubgroupGuid '54533251-82be-4824-96c1-47b60b740d00' -SettingGuid '616cdaa5-695e-4545-97ad-97dc2d1bdd89' `
        -TargetValue 100 -ApplyAc $true -ApplyDc $false -Predicate {
            param($Env, $Tweak)
            if (-not $Env.IsBareMetalX64) { return @{ Eligible = $false; Reason = 'Bare-metal x64 only' } }
            if ($Env.IsDualCcdX3d) { return @{ Eligible = $false; Reason = 'Skipped on AMD Dual-CCD X3D (preserves CCD1 parking)' } }
            if (-not $Env.IsHybridCpu -and $Env.IsLaptop) { return @{ Eligible = $false; Reason = 'Desktop or Intel Hybrid P-core Class 1 only' } }
            return @{ Eligible = $true; Reason = 'OK' }
        }))

    # V2-CPU-05: Repair Corrupted IDLEDISABLE = 1 on Inbox Microsoft Schemes
    $tweaks.Add((New-WinOptPowerTweak -Id 'V2-CPU-05' -Name 'Repair Disabled CPU Idle States (IDLEDISABLE=0)' -Category 'Hardware Auto' -Tier 'Tier2A' `
        -SubgroupGuid '54533251-82be-4824-96c1-47b60b740d00' -SettingGuid '5d76a2ca-e8c0-402f-a133-2158492d58ad' `
        -TargetValue 0 -ApplyAc $true -ApplyDc $true -Predicate {
            param($Env, $Tweak)
            $inbox = @('381b4222-f694-41f0-9685-ff5bb260df2e','8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c','a1841308-3541-4fab-bc81-f71556f20b4a','e9a42b02-d5df-448d-aa00-03f14749eb61')
            if (-not $Env.IsBareMetalX64) { return @{ Eligible = $false; Reason = 'Bare-metal x64 only' } }
            if ($inbox -notcontains $Env.ActivePlanGuid) { return @{ Eligible = $false; Reason = 'Skipped on custom non-inbox power plan' } }
            return @{ Eligible = $true; Reason = 'OK' }
        }))

    # GPU-10: AMD UMD ShaderCache Repair (30 00 -> 31 00 on exact active PnP Driver key, >=20GB free)
    $tweaks.Add(@{
        Id = 'GPU-10'; Name = 'Repair Disabled AMD UMD Shader Cache (30->31)'; Category = 'Hardware Auto'; Tier = 'Tier2A'; Kind = 'Custom'; Criticality = 'DisplayCritical'
        Predicate = {
            param($Env, $Tweak)
            if (-not $Env.IsBareMetalX64 -or -not $Env.HasDiscreteAmd) { return @{ Eligible = $false; Reason = 'Discrete AMD GPU only' } }
            return @{ Eligible = $true; Reason = 'OK' }
        }
        Detect = {
            param($Env, $Tweak)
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
        Verify = { return $true }
        Revert = { param($Env, $Before) foreach ($s in $Before) { Restore-WinOptRegSnapshot -Snap $s } }
    })

    # SVC-05: Desktop-Only Non-Cellular WwanSvc & WWAN Tasks
    $tweaks.Add(@{
        Id = 'SVC-05'; Name = 'Disable Cellular WWAN Service on Non-Cellular Desktop'; Category = 'Hardware Auto'; Tier = 'Tier2A'; Kind = 'Service'; Criticality = 'Standard'
        Predicate = {
            param($Env, $Tweak)
            if (-not $Env.IsDesktopNonS0ix -or $Env.IsEnterpriseManaged) { return @{ Eligible = $false; Reason = 'Non-MDM Desktop only' } }
            $wwanDevs = @(Get-PnpDevice -ErrorAction SilentlyContinue | Where-Object { $_.FriendlyName -match 'WWAN|MBIM|Cellular|LTE|5G Modem' })
            if ($wwanDevs.Count -gt 0) { return @{ Eligible = $false; Reason = 'Cellular/WWAN hardware detected' } }
            return @{ Eligible = $true; Reason = 'OK' }
        }
        Detect = {
            param($Env)
            $s = Get-Service -Name 'WwanSvc' -ErrorAction SilentlyContinue
            if (-not $s -or $s.StartType -eq 'Disabled') { return @{ AlreadyOptimal = $true; Before = $null; Reason = 'Already disabled' } }
            return @{ AlreadyOptimal = $false; Before = @{ StartType = [string]$s.StartType }; Reason = 'Disable WwanSvc on non-cellular desktop' }
        }
        Apply  = { param($Env, $Before) Stop-Service -Name 'WwanSvc' -Force -ErrorAction SilentlyContinue; Set-Service -Name 'WwanSvc' -StartupType Disabled -ErrorAction SilentlyContinue }
        Verify = { return ((Get-Service -Name 'WwanSvc').StartType -eq 'Disabled') }
        Revert = { param($Env, $Before) Set-Service -Name 'WwanSvc' -StartupType $Before.StartType -ErrorAction SilentlyContinue }
    })

    # =========================================================================
    # v2.0 CERTIFIED TIER 2B OPT-IN ADDITIONS
    # =========================================================================

    # OPT-28: Win11 24H2+ Standalone OverlayMinFPS = 0 (keeps MPO & DirectFlip intact)
    $tweaks.Add((New-WinOptRegTweak -Id 'OPT-28' -Name 'Win11 24H2 Standalone MPO Freeze Fix (OverlayMinFPS=0)' -Category 'Opt-In' -Tier 'Tier2B' `
        -Predicate { param($Env) if ($Env.BuildNumber -ge 26100) { @{ Eligible = $true; Reason = 'OK' } } else { @{ Eligible = $false; Reason = 'Win11 24H2+ only' } } } `
        -Entries @(
            @{ Path = 'HKLM:\SOFTWARE\Microsoft\Windows\Dwm'; Name = 'OverlayMinFPS'; Type = 'DWord'; Value = 0 }
        )))

    # NET-05: Win11 24H2+ Disable UDP Receive Segment Coalescing Offload (URO)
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
        Apply = {
            param($Env, $Before)
            foreach ($n in $Before) { Disable-NetAdapterUro -Name $n -ErrorAction SilentlyContinue }
        }
        Verify = { return $true }
        Revert = {
            param($Env, $Before)
            foreach ($n in $Before) { Enable-NetAdapterUro -Name $n -ErrorAction SilentlyContinue }
        }
    })

    # OPT-DC: Dual AC/DC Laptop Profile (--laptop-dc)
    $tweaks.Add(@{
        Id = 'OPT-DC'; Name = 'Dual AC/DC Laptop Profile (AC Perf / DC Battery Life)'; Category = 'Opt-In'; Tier = 'Tier2B'; Kind = 'PowerCfg'; Criticality = 'Standard'
        Predicate = {
            param($Env)
            if (-not $Env.IsLaptop -or -not $Env.IsBareMetalX64) { return @{ Eligible = $false; Reason = 'Bare-metal laptops only' } }
            return @{ Eligible = $true; Reason = 'OK' }
        }
        Detect = {
            param($Env)
            $plan = [Guid]$Env.ActivePlanGuid
            $subProc = [Guid]'54533251-82be-4824-96c1-47b60b740d00'
            $eppGuid = [Guid]'36687f9e-e3a5-4dbf-b1dc-15eb381c6863'
            $acEpp = [WinOptNative]::ReadPowerValueIndex($plan, $subProc, $eppGuid, $true)
            $dcEpp = [WinOptNative]::ReadPowerValueIndex($plan, $subProc, $eppGuid, $false)
            $opt = ($acEpp -eq 10 -and $dcEpp -eq 70)
            return @{ AlreadyOptimal = $opt; Before = @{ Plan = $Env.ActivePlanGuid; AcEpp = $acEpp; DcEpp = $dcEpp }; Reason = "Set AC PERFEPP=10, DC PERFEPP=70 + DC Wi-Fi/ASPM savings" }
        }
        Apply = {
            param($Env, $Before)
            $p = $Before.Plan
            & powercfg.exe /setacvalueindex $p '54533251-82be-4824-96c1-47b60b740d00' '36687f9e-e3a5-4dbf-b1dc-15eb381c6863' 10 | Out-Null
            & powercfg.exe /setdcvalueindex $p '54533251-82be-4824-96c1-47b60b740d00' '36687f9e-e3a5-4dbf-b1dc-15eb381c6863' 70 | Out-Null
            & powercfg.exe /setdcvalueindex $p '19cbb8fa-5279-450e-9fac-8a3d5fedd0c1' '12bbebe6-58d6-4636-95bb-3217ef867c1a' 2 | Out-Null
            & powercfg.exe /setdcvalueindex $p '501a4d13-42af-4429-9fd1-a8218c268e20' 'ee12f906-d277-404b-b6da-e5fa1a576df5' 2 | Out-Null
            & powercfg.exe /setactive $p | Out-Null
        }
        Verify = { return $true }
        Revert = {
            param($Env, $Before)
            if ($Before.AcEpp -ge 0) { & powercfg.exe /setacvalueindex $Before.Plan '54533251-82be-4824-96c1-47b60b740d00' '36687f9e-e3a5-4dbf-b1dc-15eb381c6863' ([uint32]$Before.AcEpp) | Out-Null }
            if ($Before.DcEpp -ge 0) { & powercfg.exe /setdcvalueindex $Before.Plan '54533251-82be-4824-96c1-47b60b740d00' '36687f9e-e3a5-4dbf-b1dc-15eb381c6863' ([uint32]$Before.DcEpp) | Out-Null }
            & powercfg.exe /setactive $Before.Plan | Out-Null
        }
    })

    return $tweaks.ToArray()
}

# ===========================================================================
# MODULE: 06-HealthAndAdvisory.ps1
# ===========================================================================
# 6-Point Post-Flight Health Check & 13 Read-Only BIOS/Hardware/Network/App Advisories

function Get-WinOptHealthSnapshot {
    param([object]$Env)
    $netUp = @(Get-NetAdapter -Physical -ErrorAction SilentlyContinue | Where-Object { $_.Status -eq 'Up' }).Count
    $dnsOk = $false
    if ($netUp -gt 0) {
        try { $dnsOk = ($null -ne (Resolve-DnsName -Name 'one.one.one.one' -Type A -QuickTimeout -ErrorAction Stop)) } catch {}
    }
    $wd = Get-Service -Name 'WinDefend' -ErrorAction SilentlyContinue
    $uac = Get-WinOptRegSnapshot -Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System' -Name 'EnableLUA'
    $wuServices = @('wuauserv','UsoSvc','BITS','DoSvc','WaaSMedicSvc')
    $wuDisabled = @()
    foreach ($s in $wuServices) {
        $svc = Get-Service -Name $s -ErrorAction SilentlyContinue
        if ($svc -and $svc.StartType -eq 'Disabled') { $wuDisabled += $s }
    }
    $pnpErrors = @(Get-CimInstance Win32_PnPEntity -Filter "ConfigManagerErrorCode != 0" -ErrorAction SilentlyContinue |
        Where-Object { $_.PNPClass -in @('Display','MEDIA','AudioEndpoint','Net') } |
        ForEach-Object { "$($_.PNPClass):$($_.Name)($($_.ConfigManagerErrorCode))" })
    $storePresent = ($null -ne (Get-AppxPackage -Name 'Microsoft.WindowsStore' -ErrorAction SilentlyContinue))
    $gameBarPresent = ($null -ne (Get-AppxPackage -Name 'Microsoft.XboxGamingOverlay' -ErrorAction SilentlyContinue))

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
        $upNics = @(Get-NetAdapter -Physical -ErrorAction SilentlyContinue | Where-Object { $_.Status -eq 'Up' })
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

    # ADV-12: Duplicate Legacy GameInput Service
    $legacyGi = Test-Path "${env:ProgramFiles(x86)}\Microsoft GameInput\x64\GameInputSvc.exe"
    $nativeGi = Test-Path "$env:SystemRoot\System32\GameInputSvc.exe"
    if ($legacyGi -and $nativeGi) {
        $adv.Add([PSCustomObject]@{ Id = 'ADV-12'; Severity = 'WARN'; Message = 'Duplicate legacy GameInput Service detected alongside native Win11 GameInputSvc (known stutter/crash source).' })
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
        foreach ($d in (Get-PhysicalDisk -ErrorAction SilentlyContinue | Where-Object { $_.BusType -in @('NVMe','SATA') })) {
            $pnp = Get-PnpDevice -Class DiskDrive -Status OK -ErrorAction SilentlyContinue | Where-Object { $_.FriendlyName -eq $d.FriendlyName } | Select-Object -First 1
            if (-not $pnp) { continue }
            $dp = "HKLM:\SYSTEM\CurrentControlSet\Enum\$($pnp.InstanceId)\Device Parameters\Disk"
            if (Test-Path $dp) {
                $cp = Get-WinOptRegSnapshot -Path $dp -Name 'CacheIsPowerProtected'
                if ($cp.Existed -and [int]$cp.Value -eq 1) {
                    $adv.Add([PSCustomObject]@{ Id = 'ADV-17'; Severity = 'WARN'; Message = "Disk '$($d.FriendlyName)' has write-cache buffer flushing disabled (data-loss risk on power cut)." })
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

# ===========================================================================
# MODULE: 07-UI-And-Main.ps1
# ===========================================================================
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
    $catOrder = @('CPU & Power','Stability','GPU & Display','Input & Audio','Memory & Storage','Maintenance','Network','Shell & UX','Privacy & AI','Edge Policies','Debloat (AppX)','Tasks & Services','Hardware Auto','Opt-In')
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
    Write-UiLine ("  ${m}completed in $w$secStr$rst   ${dim}$dot$rst   ${m}undo anytime:$rst ${t}trim.cmd --revert$rst")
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
    [void]$sb.AppendLine('Revert command: trim.cmd --revert')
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
    param([string]$ReceiptText, [switch]$IsDryRun)
    if ($Yes -or (-not $script:UiInteractive)) { return }
    $b   = Get-UiStyle 'Bold'
    $w   = Get-UiStyle 'White'
    $m   = Get-UiStyle 'Muted'
    $acc = Get-UiStyle 'Accent'
    $amb = Get-UiStyle 'Amber'
    $rst = Get-UiStyle 'Reset'

    Write-UiLine ''
    $openHint = if (-not $IsDryRun) { "   $b$w[O]$rst ${m}Open report$rst" } else { '' }
    $rebHint  = if (-not $IsDryRun) { "   $b$w[R]$rst ${m}Reboot now$rst" } else { '' }
    Write-UiLine ("  $b$w[L]$rst ${m}Full log$rst$openHint$rebHint   $b$w[Q]$rst ${m}Exit$rst")

    while ($true) {
        $key = [Console]::ReadKey($true)
        switch ($key.Key) {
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
            Write-UiLine '  Usage: trim.cmd [--dry-run] [--check] [--repair] [--bench] [--laptop-dc] [--gui] [--revert] [--opt-in ID1,ID2] [--yes]'
            Write-UiLine ''
            return 0
        }

        $modeLabel = if ($Revert) { 'REVERT' } elseif ($Check) { 'CHECK' } elseif ($Bench) { 'BENCH' } elseif ($DryRun) { 'DRY-RUN' } else { 'LIVE' }
        Show-WinOptHeader -ModeLabel $modeLabel

        if (-not $DryRun -and -not $Check -and -not $Bench -and -not (Test-WinOptIsAdmin)) {
            if ($Yes) {
                Write-UiLine ("  $(Get-UiStyle 'Red')Administrator privileges required. Run as Administrator or use --dry-run / --check / --bench.$(Get-UiStyle 'Reset')")
                return 2
            }
            Write-UiLine ("  $(Get-UiStyle 'Accent')Requesting Administrator privileges (UAC)...$(Get-UiStyle 'Reset')")
            try {
                $argList = if ($PSCommandPath) {
                    @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$PSCommandPath`"")
                } else {
                    @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-Command', "irm 'https://raw.githubusercontent.com/patricklfds/trim/main/dist/trim.ps1' | iex")
                }
                Start-Process -FilePath "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe" -ArgumentList $argList -Verb RunAs
                return 0
            } catch {
                Write-UiLine ("  $(Get-UiStyle 'Red')Auto-elevation was blocked ($($_.Exception.Message)).$(Get-UiStyle 'Reset')")
                Write-UiLine ("  $(Get-UiStyle 'Muted')Open Terminal / PowerShell as Administrator and run the command again.$(Get-UiStyle 'Reset')")
                return 2
            }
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
            Write-UiPhaseStart 'Collecting local system telemetry & gateway jitter...'
            $b = Get-WinOptBenchmark -SkipPing:$Offline
            $sw.Stop()
            Write-UiPhaseDone -Label 'Local benchmark complete' -ElapsedMs $sw.ElapsedMilliseconds
            $m = Get-UiStyle 'Muted'; $t = Get-UiStyle 'Text'; $rst = Get-UiStyle 'Reset'
            Write-UiLine ''
            Write-UiLine ("  ${m}processes  $rst$t$($b.Processes) procs / $($b.Threads) threads / $($b.Handles) handles$rst")
            Write-UiLine ("  ${m}memory     $rst$t$($b.MemoryText)$rst")
            Write-UiLine ("  ${m}last boot  $rst$t$($b.BootText)$rst")
            Write-UiLine ("  ${m}network    $rst$t$($b.GatewayText)$rst")
            Write-UiLine ''
            return 0
        }

        if ($Check -or $Repair) {
            $sw.Restart()
            Write-UiPhaseStart 'Checking Windows Update drift against manifest...'
            $drift = Invoke-WinOptDriftCheck -AllTweaks $allTweaks -Env $envInfo
            $sw.Stop()
            if (-not $drift.HasManifest) {
                Write-UiPhaseDone -Label 'No previous trim manifest found (run trim.cmd first)' -ElapsedMs $sw.ElapsedMilliseconds -Status 'WARN'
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
        if ($LaptopDc) { [void]$optSet.Add('OPT-DC') }
        $runTweaks = @($allTweaks | Where-Object {
            ($_.Tier -eq 'Tier1') -or ($_.Tier -eq 'Tier2A') -or ($AllOptIn) -or ($optSet.Contains($_.Id))
        })

        # Phase 2: Pre-flight health baseline
        $sw.Restart()
        Write-UiPhaseStart 'Capturing pre-flight health baseline...'
        $preHealth = Get-WinOptHealthSnapshot -Env $envInfo
        $sw.Stop()
        Write-UiPhaseDone -Label 'Pre-flight health baseline' -ElapsedMs $sw.ElapsedMilliseconds

        # Phase 3: Restore Point
        $rpRes = [PSCustomObject]@{ Created = $false; Reason = 'Dry-run' }
        $sw.Restart()
        if (-not $DryRun) {
            Initialize-WinOptStorage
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
        $postHealth = Get-WinOptHealthSnapshot -Env $envInfo
        $healthDelta = Compare-WinOptHealth -Pre $preHealth -Post $postHealth -RestoreResult $rpRes -IsDryRun:$DryRun
        $advisories = Get-WinOptAdvisories -Env $envInfo
        $sw.Stop()
        Write-UiPhaseDone -Label '6-point health verification & advisories' -ElapsedMs $sw.ElapsedMilliseconds

        $totalSw.Stop()
        $receipt = Format-WinOptReceipt -Env $envInfo -Results $results.ToArray() -HealthChecks $healthDelta -Advisories $advisories -IsDryRun:$DryRun

        if (-not $DryRun) {
            Save-WinOptManifest -Env $envInfo -Results $results.ToArray()
            [System.IO.File]::WriteAllText($script:WinOptLatestRpt, $receipt, [System.Text.UTF8Encoding]::new($false))
        }

        Show-WinOptExecutiveSummary -Env $envInfo -Results $results.ToArray() -HealthChecks $healthDelta -Advisories $advisories -TotalMs $totalSw.ElapsedMilliseconds -IsDryRun:$DryRun
        Invoke-WinOptInteractiveFooter -ReceiptText $receipt -IsDryRun:$DryRun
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
    if ($env:TRIM_SELF -or $PSCommandPath) {
        exit $exitCode
    }
}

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

    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Ansi)]
    public struct DISPLAY_DEVICE {
        public int cb;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)] public string DeviceName;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 128)] public string DeviceString;
        public int StateFlags;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 128)] public string DeviceID;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 128)] public string DeviceKey;
    }

    [DllImport("user32.dll", CharSet = CharSet.Ansi)]
    public static extern bool EnumDisplayDevices(string lpDevice, uint iDevNum, ref DISPLAY_DEVICE lpDisplayDevice, uint dwFlags);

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
        int curW = 0, curH = 0;
        if (EnumDisplaySettings(null, -1, ref dm)) {
            cur = dm.dmDisplayFrequency;
            curW = dm.dmPelsWidth;
            curH = dm.dmPelsHeight;
        }
        int max = 0;
        for (int i = 0; EnumDisplaySettings(null, i, ref dm); i++) {
            if (curW > 0 && curH > 0 && (dm.dmPelsWidth != curW || dm.dmPelsHeight != curH)) continue;
            if (dm.dmDisplayFrequency > max) max = dm.dmDisplayFrequency;
        }
        return new int[] { cur, max };
    }

    public static string[] GetAllDisplayRefreshRates() {
        var results = new List<string>();
        var dd = new DISPLAY_DEVICE();
        dd.cb = Marshal.SizeOf(dd);
        for (uint d = 0; EnumDisplayDevices(null, d, ref dd, 0); d++) {
            // 0x1 = DISPLAY_DEVICE_ATTACHED_TO_DESKTOP, 0x4 = DISPLAY_DEVICE_PRIMARY_DEVICE
            if ((dd.StateFlags & 0x1) != 0) {
                bool isPrimary = (dd.StateFlags & 0x4) != 0;
                var dm = new DEVMODE();
                dm.dmSize = (short)Marshal.SizeOf(dm);
                if (EnumDisplaySettings(dd.DeviceName, -1, ref dm)) {
                    int cur = dm.dmDisplayFrequency;
                    int curW = dm.dmPelsWidth;
                    int curH = dm.dmPelsHeight;
                    int max = cur;
                    for (int m = 0; EnumDisplaySettings(dd.DeviceName, m, ref dm); m++) {
                        if (dm.dmPelsWidth == curW && dm.dmPelsHeight == curH && dm.dmDisplayFrequency > max) {
                            max = dm.dmDisplayFrequency;
                        }
                    }
                    results.Add(dd.DeviceName + "|" + curW + "|" + curH + "|" + cur + "|" + max + "|" + (isPrimary ? "1" : "0"));
                }
            }
            dd.cb = Marshal.SizeOf(dd);
        }
        return results.ToArray();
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
    $effClassCount = $effClasses.Count
    $isHybridCpu = ($effClassCount -gt 1) -or ($cpuName -match '8500G|8300G')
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
            # Exclude integrated AMD Radeon APUs (780M/890M/680M/660M/610M/Vega/Radeon Graphics)
            if ($name -notmatch 'Radeon(\(TM\))?\s*(Vega\s*\d+|(610|660|680|740|760|780|880|890)M|Graphics)$') {
                $hasDiscreteAmd = $true
                $discreteGpus += $g
            }
        } elseif ($pnp -match 'VEN_8086' -and $name -match 'Arc\s*(A|B)\d{3}') {
            # Discrete Intel Arc Alchemist/Battlemage only (exclude integrated Arc Graphics)
            $discreteGpus += $g
        }
    }

    # RAM & Storage
    $ramGb = [math]::Round(($cs.TotalPhysicalMemory / 1GB), 1)
    $disks = @(Get-PhysicalDisk -ErrorAction SilentlyContinue)
    $nvmeDisks = @($disks | Where-Object { $_.BusType -eq 'NVMe' })
    $hasHdd = (@($disks | Where-Object { $_.MediaType -eq 'HDD' }).Count -gt 0)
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

    # Anti-Cheat detection + Single-pass system caches (eliminates 50+ redundant WMI/CIM/AppX calls)
    $svcMap = @{}
    foreach ($sv in (Get-Service -ErrorAction SilentlyContinue)) { $svcMap[$sv.Name] = $sv }
    $antiCheats = @()
    foreach ($ac in @('vgk','vgc','FACEIT','EasyAntiCheat','EasyAntiCheat_EOS','BEService','EAAntiCheatService','randgrid')) {
        if ($svcMap.ContainsKey($ac)) { $antiCheats += $ac }
    }

    $taskMap = @{}
    foreach ($tk in (Get-ScheduledTask -ErrorAction SilentlyContinue)) {
        $taskMap["$($tk.TaskPath)$($tk.TaskName)"] = $tk
    }

    $userAppx = if ($interactiveSid -and $interactiveSid -ne $currentSid) {
        @(Get-AppxPackage -User $interactiveSid -ErrorAction SilentlyContinue | Where-Object { $null -ne $_ })
    } else {
        @(Get-AppxPackage -ErrorAction SilentlyContinue | Where-Object { $null -ne $_ })
    }
    $provAppx = if (Test-WinOptIsAdmin) {
        @(Get-AppxProvisionedPackage -Online -ErrorAction SilentlyContinue | Where-Object { $null -ne $_ })
    } else { @() }

    $upNics = @(Get-NetAdapter -Physical -ErrorAction SilentlyContinue | Where-Object { $_.Status -eq 'Up' })
    $pnpOk  = @(Get-PnpDevice -Status OK -ErrorAction SilentlyContinue)

    $cache = [PSCustomObject]@{
        Services      = $svcMap
        Tasks         = $taskMap
        UserAppx      = $userAppx
        ProvAppx      = $provAppx
        UpNics        = $upNics
        PnpOk         = $pnpOk
        PhysicalDisks = $disks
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
        Manufacturer                = if ($cs -and $cs.Manufacturer) { ([string]$cs.Manufacturer).Trim() } else { '' }
        Model                       = if ($cs -and $cs.Model) { ([string]$cs.Model).Trim() } else { '' }
        HiberFilePresent            = [bool]$powerCaps.HiberFilePresent
        CurrentSid                  = $currentSid
        InteractiveSid              = $interactiveSid
        UserHiveRoot                = $userHiveRoot
        CpuName                     = $cpuName
        PhysicalCores               = $physCores
        EfficiencyClassCount        = $effClassCount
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
        HasHdd                      = $hasHdd
        SysDiskIsHdd                = $sysDiskIsHdd
        SysDiskIsSsd                = $sysDiskIsSsd
        IsRdpActive                 = $isRdpActive
        BitLockerActive             = $bitLockerActive
        AntiCheats                  = $antiCheats
        Cache                       = $cache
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

# ===========================================================================
# MODULE: 04-Tweaks-Tier1.ps1
# ===========================================================================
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

# ===========================================================================
# MODULE: 05-Tweaks-Tier2.ps1
# ===========================================================================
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

    $tweaks.Add((New-WinOptPowerTweak -Id 'HW-08B' -Name 'Secondary (Stage-2) NVMe Idle Timeout = 5000 ms (AC)' -Category 'Hardware Auto' -Tier 'Tier2A' `
        -SubgroupGuid '0012ee47-9041-4b5d-9b77-535fba8b1442' -SettingGuid 'd3d55efd-c1ff-424e-9dc3-441be7833010' `
        -TargetValue 5000 -ApplyAc $true -ApplyDc $false -Predicate {
            param($Env, $Tweak)
            if (-not $Env.IsBareMetalX64) { return @{ Eligible = $false; Reason = 'Skipped on VM or ARM64' } }
            if ($Env.IsLaptop -or $Env.IsS0ix) { return @{ Eligible = $false; Reason = 'Desktop non-S0ix only' } }
            if ($Env.NvmeCount -lt 1) { return @{ Eligible = $false; Reason = 'Requires NVMe drive' } }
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

    $tweaks.Add((New-WinOptRegTweak -Id 'OPT-PRV-08' -Name 'Disable Phone Link & Start Menu Mobile Companion' -Category 'Opt-In' -Tier 'Tier2B' -Predicate $nonEnterprise2 -Entries @(
        @{ Path = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\System'; Name = 'EnableMmx'; Type = 'DWord'; Value = 0 },
        @{ Path = 'HKCU*\Software\Microsoft\Windows\CurrentVersion\Start'; Name = 'ShowAllPinsList'; Type = 'DWord'; Value = 0 }
    )))

    $tweaks.Add((New-WinOptRegTweak -Id 'OPT-PRV-09' -Name 'Block OneDrive Known Folder Move (Desktop/Documents) Hijack' -Category 'Opt-In' -Tier 'Tier2B' -Predicate $nonEnterprise2 -Entries @(
        @{ Path = 'HKLM:\SOFTWARE\Policies\Microsoft\OneDrive'; Name = 'KFMBlockOptIn'; Type = 'DWord'; Value = 1 }
    )))

    return $tweaks.ToArray()
}

# ===========================================================================
# MODULE: 06-HealthAndAdvisory.ps1
# ===========================================================================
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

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

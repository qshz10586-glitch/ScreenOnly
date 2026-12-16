Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;

public static class ModernStandbyHold
{
    [StructLayout(LayoutKind.Sequential)]
    public struct REASON_CONTEXT
    {
        public uint   Version;
        public uint   Flags;
        public IntPtr Reason;
    }

    [StructLayout(LayoutKind.Sequential)]
    public struct SYSTEM_POWER_STATUS
    {
        public byte ACLineStatus;
        public byte BatteryFlag;
        public byte BatteryLifePercent;
        public byte SystemStatusFlag;
        public uint BatteryLifeTime;
        public uint BatteryFullLifeTime;
    }

    public enum POWER_REQUEST_TYPE
    {
        PowerRequestDisplayRequired   = 0,
        PowerRequestSystemRequired    = 1,
        PowerRequestAwayModeRequired  = 2,
        PowerRequestExecutionRequired = 3
    }

    // These are exported by kernel32.dll (verified on this machine:
    // powrprof.dll does NOT export them, despite what PowrProf.lib suggests).
    [DllImport("kernel32.dll", SetLastError = true)]
    private static extern IntPtr PowerCreateRequest(ref REASON_CONTEXT Context);
    [DllImport("kernel32.dll", SetLastError = true)]
    private static extern bool PowerSetRequest(IntPtr PowerRequest, POWER_REQUEST_TYPE RequestType);
    [DllImport("kernel32.dll", SetLastError = true)]
    private static extern bool PowerClearRequest(IntPtr PowerRequest, POWER_REQUEST_TYPE RequestType);
    [DllImport("kernel32.dll", SetLastError = true)]
    private static extern bool CloseHandle(IntPtr hObject);
    [DllImport("kernel32.dll", SetLastError = true)]
    private static extern uint SetThreadExecutionState(uint esFlags);
    [DllImport("kernel32.dll", SetLastError = true)]
    private static extern bool GetSystemPowerStatus(out SYSTEM_POWER_STATUS status);

    private const uint POWER_REQUEST_CONTEXT_VERSION       = 0;
    private const uint POWER_REQUEST_CONTEXT_SIMPLE_STRING = 0x1;
    private const uint ES_CONTINUOUS      = 0x80000000;
    private const uint ES_SYSTEM_REQUIRED = 0x00000001;

    private static IntPtr _h      = IntPtr.Zero;
    private static IntPtr _reason = IntPtr.Zero;

    public static bool IsHolding { get { return _h != IntPtr.Zero; } }

    public static string Acquire(string reason)
    {
        if (_h != IntPtr.Zero) return null;

        _reason = Marshal.StringToHGlobalUni(reason);
        REASON_CONTEXT ctx = new REASON_CONTEXT();
        ctx.Version = POWER_REQUEST_CONTEXT_VERSION;
        ctx.Flags   = POWER_REQUEST_CONTEXT_SIMPLE_STRING;
        ctx.Reason  = _reason;

        IntPtr h = PowerCreateRequest(ref ctx);
        if (h == IntPtr.Zero || h == new IntPtr(-1))
        {
            int e = Marshal.GetLastWin32Error();
            Marshal.FreeHGlobal(_reason); _reason = IntPtr.Zero;
            return "PowerCreateRequest failed (Win32 error " + e + ")";
        }

        string err = "";
        if (!PowerSetRequest(h, POWER_REQUEST_TYPE.PowerRequestSystemRequired))
            err += "PowerSetRequest(SystemRequired) failed (Win32 error " + Marshal.GetLastWin32Error() + "); ";
        if (!PowerSetRequest(h, POWER_REQUEST_TYPE.PowerRequestExecutionRequired))
            err += "PowerSetRequest(ExecutionRequired) failed (Win32 error " + Marshal.GetLastWin32Error() + "); ";

        if (err.Length > 0) {
            CloseHandle(h);
            Marshal.FreeHGlobal(_reason);
            _reason = IntPtr.Zero;
            return err;
        }
        _h = h;
        SetThreadExecutionState(ES_CONTINUOUS | ES_SYSTEM_REQUIRED);
        return (err.Length == 0) ? null : err.TrimEnd(' ', ';');
    }


    public static void Release()
    {
        if (_h != IntPtr.Zero)
        {
            PowerClearRequest(_h, POWER_REQUEST_TYPE.PowerRequestSystemRequired);
            PowerClearRequest(_h, POWER_REQUEST_TYPE.PowerRequestExecutionRequired);
            CloseHandle(_h);
            _h = IntPtr.Zero;
        }
        if (_reason != IntPtr.Zero) { Marshal.FreeHGlobal(_reason); _reason = IntPtr.Zero; }
        SetThreadExecutionState(ES_CONTINUOUS);
    }

    // 1 = AC online, 0 = on battery, 255 = unknown
    public static int AcLineStatus()
    {
        SYSTEM_POWER_STATUS s;
        if (!GetSystemPowerStatus(out s)) return 255;
        return s.ACLineStatus;
    }
}
'@

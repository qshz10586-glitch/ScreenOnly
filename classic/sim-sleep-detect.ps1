Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;

namespace SimSleepDetect
{
    [StructLayout(LayoutKind.Sequential)]
    public struct LASTINPUTINFO { public uint cbSize; public uint dwTime; }

    [StructLayout(LayoutKind.Sequential)]
    public struct RECT { public int Left; public int Top; public int Right; public int Bottom; }

    [StructLayout(LayoutKind.Sequential)]
    public struct MONITORINFO { public int cbSize; public RECT rcMonitor; public RECT rcWork; public uint dwFlags; }

    [ComImport, Guid("BCDE0395-E52F-467C-8E3D-C4579291692E")]
    internal class MMDeviceEnumeratorComObject { }

    // Only GetDefaultAudioEndpoint is used; the leading stub keeps the vtable
    // slot for EnumAudioEndpoints so the order still matches the real COM
    // interface. The stub is never called.
    [Guid("A95664D2-9614-4F35-A746-DE8DB63617E6"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    internal interface IMMDeviceEnumerator
    {
        int StubEnumAudioEndpoints();
        int GetDefaultAudioEndpoint(int dataFlow, int role, out IMMDevice ppDevice);
    }

    [Guid("D666063F-1587-4E43-81F1-B948E807363F"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    internal interface IMMDevice
    {
        int Activate(ref Guid iid, int dwClsCtx, IntPtr pActivationParams,
                     [MarshalAs(UnmanagedType.IUnknown)] out object ppInterface);
    }

    [Guid("C02216F6-8C67-4B5B-9D00-D008E73E0064"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    internal interface IAudioMeterInformation
    {
        int GetPeakValue(out float pfPeak);
    }

    public static class Native
    {
        [DllImport("user32.dll")]
        private static extern bool GetLastInputInfo(ref LASTINPUTINFO plii);
        [DllImport("kernel32.dll")]
        private static extern uint GetTickCount();
        [DllImport("kernel32.dll", SetLastError = true)]
        private static extern bool GetSystemTimes(out long idle, out long kernel, out long user);
        [DllImport("user32.dll")]
        private static extern IntPtr GetForegroundWindow();
        [DllImport("user32.dll")]
        private static extern bool IsZoomed(IntPtr hWnd);
        [DllImport("user32.dll")]
        private static extern bool IsIconic(IntPtr hWnd);
        [DllImport("dwmapi.dll")]
        private static extern int DwmGetWindowAttribute(IntPtr hwnd, int attr, out RECT pvAttribute, int cbAttribute);
        [DllImport("user32.dll")]
        private static extern IntPtr MonitorFromWindow(IntPtr hwnd, uint dwFlags);
        [DllImport("user32.dll", CharSet = CharSet.Auto)]
        private static extern bool GetMonitorInfo(IntPtr hMonitor, ref MONITORINFO lpmi);
        [DllImport("user32.dll", CharSet = CharSet.Auto)]
        private static extern int GetClassName(IntPtr hWnd, System.Text.StringBuilder lpClassName, int nMaxCount);

        // ms since the last keyboard/mouse input. Unsigned wraparound of
        // GetTickCount (every ~49.7 days) is harmless: the subtraction is
        // modulo 2^32 and still yields the right delta.
        public static uint IdleMs()
        {
            LASTINPUTINFO li = new LASTINPUTINFO();
            li.cbSize = (uint)Marshal.SizeOf(typeof(LASTINPUTINFO));
            if (!GetLastInputInfo(ref li)) return 0;
            return GetTickCount() - li.dwTime;
        }

        private static long _prevIdle, _prevKernel, _prevUser;
        private static bool _primed;

        // CPU usage since the previous call. Call once to prime, then every
        // poll; the first call returns 0.
        public static double CpuPercent()
        {
            long i, k, u;
            if (!GetSystemTimes(out i, out k, out u)) return 0.0;
            if (!_primed)
            {
                _prevIdle = i; _prevKernel = k; _prevUser = u; _primed = true;
                return 0.0;
            }
            long di = i - _prevIdle, dk = k - _prevKernel, du = u - _prevUser;
            _prevIdle = i; _prevKernel = k; _prevUser = u;
            long total = dk + du;              // kernel time already includes idle
            if (total <= 0) return 0.0;
            double pct = 100.0 * (1.0 - ((double)di / (double)total));
            if (pct < 0.0) pct = 0.0;
            if (pct > 100.0) pct = 100.0;
            return pct;
        }

        // True when the foreground window really covers its whole monitor,
        // the way a game or a fullscreen video does.
        //
        // Two traps this has to avoid, both measured on this machine:
        //
        //  1. GetWindowRect() on a MAXIMIZED window returns the monitor rect
        //     inflated by the invisible resize border, so a maximized browser
        //     looks "bigger than the screen" and would read as fullscreen -
        //     which would block simulated sleep forever. So the comparison
        //     uses DWMWA_EXTENDED_FRAME_BOUNDS (the *visible* frame) instead.
        //  2. With a maximized window on a taskbar-auto-hide setup the visible
        //     frame also equals the monitor rect. IsZoomed() tells the two
        //     apart: a maximized window carries WS_MAXIMIZE, a real
        //     borderless-fullscreen window (WS_POPUP) does not.
        //
        // The shell's own desktop/taskbar windows are excluded too, otherwise
        // clicking the desktop would read as fullscreen.
        public static bool IsForegroundFullscreen()
        {
            IntPtr h = GetForegroundWindow();
            if (h == IntPtr.Zero) return false;
            if (IsIconic(h)) return false;
            if (IsZoomed(h)) return false;

            System.Text.StringBuilder sb = new System.Text.StringBuilder(256);
            GetClassName(h, sb, sb.Capacity);
            string cls = sb.ToString();
            if (cls == "Progman" || cls == "WorkerW" || cls == "Shell_TrayWnd" || cls == "Shell_SecondaryTrayWnd")
                return false;

            RECT wr;
            // 9 = DWMWA_EXTENDED_FRAME_BOUNDS
            if (DwmGetWindowAttribute(h, 9, out wr, Marshal.SizeOf(typeof(RECT))) != 0)
                return false;

            IntPtr mon = MonitorFromWindow(h, 2 /* MONITOR_DEFAULTTONEAREST */);
            MONITORINFO mi = new MONITORINFO();
            mi.cbSize = Marshal.SizeOf(typeof(MONITORINFO));
            if (!GetMonitorInfo(mon, ref mi)) return false;

            const int tol = 2;
            return wr.Left   <= mi.rcMonitor.Left   + tol
                && wr.Top    <= mi.rcMonitor.Top    + tol
                && wr.Right  >= mi.rcMonitor.Right  - tol
                && wr.Bottom >= mi.rcMonitor.Bottom - tol;
        }

        // WASAPI peak meter on the default playback device. 0.0 means silence.
        // This is what catches a muted-by-nobody windowed video, which no
        // amount of CPU/window inspection would notice.
        private static IAudioMeterInformation _meter;

        public static float AudioPeak()
        {
            try
            {
                if (_meter == null)
                {
                    IMMDeviceEnumerator en = (IMMDeviceEnumerator)(new MMDeviceEnumeratorComObject());
                    IMMDevice dev;
                    if (en.GetDefaultAudioEndpoint(0 /* eRender */, 1 /* eMultimedia */, out dev) != 0)
                        return 0f;
                    Guid iid = typeof(IAudioMeterInformation).GUID;
                    object o;
                    if (dev.Activate(ref iid, 1 /* CLSCTX_INPROC_SERVER */, IntPtr.Zero, out o) != 0)
                        return 0f;
                    _meter = (IAudioMeterInformation)o;
                }
                float peak;
                if (_meter.GetPeakValue(out peak) != 0) { _meter = null; return 0f; }
                if (peak < 0f) peak = 0f;
                return peak;
            }
            catch
            {
                // Device change / unplug: drop the cached pointer and report
                // silence rather than throwing inside the watchdog loop.
                _meter = null;
                return 0f;
            }
        }
    }
}
'@

function Get-SimIdleMs {
    return [SimSleepDetect.Native]::IdleMs()
}

# Prime the CPU delta so the first real sample is meaningful.
function Initialize-SimCpuSampler {
    [SimSleepDetect.Native]::CpuPercent() | Out-Null
}

function Get-SimDiskIdlePercent {
    try {
        $d = Get-CimInstance -ClassName Win32_PerfFormattedData_PerfDisk_PhysicalDisk -Filter "Name='_Total'" -ErrorAction Stop
        if ($null -eq $d) { return 100 }
        return [int]$d.PercentIdleTime
    } catch {
        return 100   # cannot read it -> do not block sleep on it
    }
}

function Get-SimNetBytesPerSec {
    try {
        $n = Get-CimInstance -ClassName Win32_PerfFormattedData_Tcpip_NetworkInterface -ErrorAction Stop
        if ($null -eq $n) { return 0 }
        $sum = ($n | Measure-Object -Property BytesTotalPersec -Sum).Sum
        if ($null -eq $sum) { return 0 }
        return [double]$sum
    } catch {
        return 0
    }
}

# Returns @{ Quiet = $true/$false; Reasons = @('...') }.
# -Deep adds the two expensive CIM probes (disk + network); it is only worth
# running once the cheap signals have already said "idle".
function Test-SimSleepQuiet {
    param(
        [int]$CpuMaxPercent = 15,
        [double]$AudioPeakMax = 0.005,
        [int]$DiskIdleMinPercent = 80,
        [double]$NetMaxBytesPerSec = 2097152,
        [switch]$Deep
    )
    $reasons = New-Object System.Collections.Generic.List[string]

    $cpu = [SimSleepDetect.Native]::CpuPercent()
    if ($cpu -gt $CpuMaxPercent) { $reasons.Add(('cpu {0:N0}%' -f $cpu)) }

    $peak = [SimSleepDetect.Native]::AudioPeak()
    if ($peak -gt $AudioPeakMax) { $reasons.Add(('audio {0:N3}' -f $peak)) }

    if ([SimSleepDetect.Native]::IsForegroundFullscreen()) { $reasons.Add('fullscreen') }

    if ($Deep) {
        $disk = Get-SimDiskIdlePercent
        if ($disk -lt $DiskIdleMinPercent) { $reasons.Add(('disk idle {0}%' -f $disk)) }
        $net = Get-SimNetBytesPerSec
        if ($net -gt $NetMaxBytesPerSec) { $reasons.Add(('net {0:N0} B/s' -f $net)) }
    }

    return @{ Quiet = ($reasons.Count -eq 0); Reasons = $reasons; Cpu = $cpu; Audio = $peak }
}

using System;
using System.Drawing;
using System.Runtime.InteropServices;
using System.Text;
using System.Windows.Forms;

namespace DeskQuiet
{
    internal sealed class IdleGate
    {
        uint? lastOff;
        internal bool Allow(uint input, uint now, bool ac, bool protectedNow, bool busy)
        {
            uint elapsed = unchecked(now - input);
            // Some injected input timestamps lie ahead of GetTickCount().
            return ac && protectedNow && !busy && elapsed >= 15000 && elapsed < 0x80000000
                && input != lastOff;
        }
        internal void Sent(uint input) { lastOff = input; }
    }

    internal static class Activity
    {
        [StructLayout(LayoutKind.Sequential)]
        struct Input { public uint Size, Tick; }
        [DllImport("user32.dll")] static extern bool GetLastInputInfo(ref Input info);
        [DllImport("user32.dll")] static extern IntPtr GetForegroundWindow();
        [DllImport("user32.dll")] static extern bool IsZoomed(IntPtr window);
        [DllImport("user32.dll", CharSet=CharSet.Unicode)]
        static extern int GetClassName(IntPtr window, StringBuilder name, int size);
        [DllImport("dwmapi.dll")]
        static extern int DwmGetWindowAttribute(IntPtr window, int attribute, out Rectangle bounds, int size);
        [DllImport("shell32.dll")] static extern int SHQueryUserNotificationState(out int state);
        internal static uint Tick { get { return unchecked((uint)Environment.TickCount); } }
        internal static bool LastInput(out uint tick)
        {
            Input i = new Input { Size = 8 };
            bool ok = GetLastInputInfo(ref i);
            tick = i.Tick;
            return ok;
        }

        internal static bool FullScreen()
        {
            int state;
            if (SHQueryUserNotificationState(out state) == 0 && (state == 3 || state == 4 || state == 7)) return true;
            IntPtr h = GetForegroundWindow();
            if (h == IntPtr.Zero || IsZoomed(h)) return false;
            var name = new StringBuilder(128);
            GetClassName(h, name, name.Capacity);
            if (name.ToString() == "Progman" || name.ToString() == "WorkerW") return false;
            Rectangle raw;
            if (DwmGetWindowAttribute(h, 9, out raw, 16) != 0) return false;
            // Native RECT fields 3 and 4 are right and bottom coordinates.
            var b = Screen.FromHandle(h).Bounds;
            return raw.X <= b.Left + 2 && raw.Y <= b.Top + 2 &&
                raw.Width >= b.Right - 2 && raw.Height >= b.Bottom - 2;
        }

        [ComImport, Guid("BCDE0395-E52F-467C-8E3D-C4579291692E")] class DeviceList { }
        [ComImport, Guid("A95664D2-9614-4F35-A746-DE8DB63617E6"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
        interface IDevices
        {
            void EnumAudioEndpoints();
            void GetDefaultAudioEndpoint(int flow, int role, out IDevice device);
        }
        [ComImport, Guid("D666063F-1587-4E43-81F1-B948E807363F"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
        interface IDevice
        {
            void Activate(ref Guid id, int context, IntPtr parameters,
                [MarshalAs(UnmanagedType.IUnknown)] out object meter);
        }
        [ComImport, Guid("C02216F6-8C67-4B5B-9D00-D008E73E0064"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
        interface IMeter { void GetPeakValue(out float value); }

        // Read only the output level. Release on each sample to follow device switches.
        internal static bool HasSound()
        {
            IDevices devices = null;
            IDevice device = null;
            object meter = null;
            try
            {
                devices = (IDevices)new DeviceList();
                devices.GetDefaultAudioEndpoint(0, 1, out device);
                Guid iid = typeof(IMeter).GUID;
                device.Activate(ref iid, 23, IntPtr.Zero, out meter);
                float peak;
                ((IMeter)meter).GetPeakValue(out peak);
                return peak > 0.005f;
            }
            catch (COMException) { return false; }
            finally
            {
                if (meter != null) Marshal.ReleaseComObject(meter);
                if (device != null) Marshal.ReleaseComObject(device);
                if (devices != null) Marshal.ReleaseComObject(devices);
            }
        }
    }
}

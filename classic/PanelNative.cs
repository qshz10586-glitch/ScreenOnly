using System;
using System.Runtime.InteropServices;

namespace FanFix
{
    public static class Win
    {
        [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr hWnd, int nCmdShow);
        [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr hWnd);
        [DllImport("powrprof.dll")] static extern uint PowerGetActiveScheme(IntPtr key, out IntPtr plan);
        [DllImport("powrprof.dll")] static extern uint PowerReadACValueIndex(IntPtr key, ref Guid plan,
            ref Guid group, ref Guid setting, out uint value);
        [DllImport("kernel32.dll")] static extern IntPtr LocalFree(IntPtr value);

        // Read the same current AC processor indices as powercfg /q. No plan writes.
        public static int ReadAc(string alias)
        {
            if (alias != "PROCTHROTTLEMIN" && alias != "PROCTHROTTLEMAX") return -1;
            Guid group = new Guid("54533251-82be-4824-96c1-47b60b740d00");
            Guid index = new Guid(alias == "PROCTHROTTLEMIN"
                ? "893dee8e-2bef-41e0-89c6-b55d0929964c" : "bc5038f7-23e0-4960-96da-33abaf5935ec");
            IntPtr ptr;
            if (PowerGetActiveScheme(IntPtr.Zero, out ptr) != 0 || ptr == IntPtr.Zero) return -1;
            try
            {
                Guid plan = (Guid)Marshal.PtrToStructure(ptr, typeof(Guid));
                uint value;
                return PowerReadACValueIndex(IntPtr.Zero, ref plan, ref group, ref index, out value) == 0
                    && value <= 100 ? (int)value : -1;
            }
            finally { LocalFree(ptr); }
        }
    }
}

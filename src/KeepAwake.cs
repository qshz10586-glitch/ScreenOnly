using System;
using System.ComponentModel;
using System.Runtime.InteropServices;
using Microsoft.Win32.SafeHandles;

namespace DeskQuiet
{
    // All calls, including disposal, run on the same message-loop thread.
    internal sealed class KeepAwake : IDisposable
    {
        [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
        struct Reason
        {
            public uint Version, Flags;
            [MarshalAs(UnmanagedType.LPWStr)] public string Text;
        }

        const uint Continuous = 0x80000000, SystemRequired = 1, ExecutionRequired = 3;
        [DllImport("kernel32.dll", SetLastError = true)]
        static extern SafeFileHandle PowerCreateRequest(ref Reason reason);
        [DllImport("kernel32.dll", SetLastError = true)]
        static extern bool PowerSetRequest(SafeFileHandle handle, uint type);
        [DllImport("kernel32.dll")]
        static extern bool PowerClearRequest(SafeFileHandle handle, uint type);
        [DllImport("kernel32.dll")]
        static extern uint SetThreadExecutionState(uint flags);

        SafeFileHandle handle;
        bool system, execution, thread;

        public KeepAwake()
        {
            var reason = new Reason { Flags = 1, Text = "ScreenOnly · 仅关闭显示器，保持后台任务运行" };
            handle = PowerCreateRequest(ref reason);
            try
            {
                if (handle.IsInvalid ||
                    !(system = PowerSetRequest(handle, SystemRequired)) ||
                    !(execution = PowerSetRequest(handle, ExecutionRequired)))
                    throw new Win32Exception(Marshal.GetLastWin32Error());
                thread = SetThreadExecutionState(Continuous | SystemRequired) != 0;
                if (!thread) throw new InvalidOperationException("无法申请防睡眠保护");
            }
            catch { Dispose(); throw; }
        }

        public void Dispose()
        {
            if (handle == null) return;
            if (thread) SetThreadExecutionState(Continuous);
            if (execution) PowerClearRequest(handle, ExecutionRequired);
            if (system) PowerClearRequest(handle, SystemRequired);
            handle.Dispose();
            handle = null;
        }
    }
}

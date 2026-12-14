using System;
using System.Diagnostics;
using System.IO;
using System.Runtime.InteropServices;
using System.Threading;
using System.Windows.Forms;
using Microsoft.Win32;

namespace DeskQuiet
{
    internal static class ScreenOnly
    {
        const string RunKey = @"Software\Microsoft\Windows\CurrentVersion\Run";
        const string Name = "ScreenOnly";
        internal const string Ready = @"Local\ScreenOnly.Power.v1";
        internal const string Instance = @"Local\ScreenOnly.Watch.v1";
        internal static readonly string Folder = Path.Combine(
            Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "ScreenOnly");
        static string Worker
        {
            get
            {
#if PAIRED
                return Path.Combine(AppDomain.CurrentDomain.BaseDirectory, "ScreenOnly.exe");
#else
                return Application.ExecutablePath;
#endif
            }
        }
        static string Command { get { return "\"" + Worker + "\" --watch"; } }
        static string Startup
        {
            get { return (string)Registry.GetValue(@"HKEY_CURRENT_USER\" + RunKey, Name, ""); }
        }
        internal static bool Enabled { get { return String.Equals(Startup, Command, StringComparison.OrdinalIgnoreCase); } }
        internal static bool Online { get { return SystemInformation.PowerStatus.PowerLineStatus == PowerLineStatus.Online; } }
        internal static bool Holding
        {
            get
            {
                EventWaitHandle e;
                if (!EventWaitHandle.TryOpenExisting(Ready, out e)) return false;
                using (e) return e.WaitOne(0);
            }
        }

        internal static string Status()
        {
            if (!Enabled) return "未开启  ·  使用 Windows 显示设置";
            if (!Online) return "未接通电源  ·  暂停自动息屏";
            return Holding ? "已开启  ·  正在防止空闲睡眠" : "保护未就绪  ·  暂停自动息屏";
        }

        internal static void Log(string line)
        {
            try
            {
                Directory.CreateDirectory(Folder);
                string path = Path.Combine(Folder, "events.log");
                if (File.Exists(path) && new FileInfo(path).Length >= 65536)
                {
                    File.Copy(path, Path.ChangeExtension(path, "prev"), true);
                    File.WriteAllText(path, "");
                }
                File.AppendAllText(path, DateTime.Now.ToString("yyyy-MM-dd HH:mm:ss") + " " + line + Environment.NewLine);
            }
            catch (IOException) { }
            catch (UnauthorizedAccessException) { }
        }
        internal static string Switch(bool on)
        {
            if (!String.IsNullOrEmpty(Startup) && !Enabled)
                throw new InvalidOperationException("已有另一个位置的启动项，请先在原版中关闭。");
            if (on)
            {
                if (!File.Exists(Worker)) throw new FileNotFoundException("缺少 ScreenOnly.exe。");
                bool wasOn = Enabled;
                using (var key = Registry.CurrentUser.CreateSubKey(RunKey)) key.SetValue(Name, Command);
                try
                {
                    if (!Holding)
                    {
                        using (Process p = Process.Start(new ProcessStartInfo(Worker, "--start") { UseShellExecute = false }))
                        {
                            for (int i = 0; i < 60 && !Holding; i++) Thread.Sleep(75);
                            if (!Holding) throw new InvalidOperationException("防睡眠请求未就绪，未执行息屏。");
                        }
                    }
                }
                catch
                {
                    if (!wasOn) Disable();
                    throw;
                }
            }
            else
            {
                Disable();
                for (int i = 0; i < 40 && Holding; ++i) Thread.Sleep(75);
                if (Holding) throw new InvalidOperationException("已取消登录启动，等待后台退出。");
            }
            string warning = Lighting.OnSwitch(on);
            return warning.Length == 0 ? Status() : warning;
        }
        static void Disable()
        {
            using (var key = Registry.CurrentUser.OpenSubKey(RunKey, true))
                if (key != null && Enabled) key.DeleteValue(Name, false);
        }

        internal static int Watch(bool atLogin)
        {
            if (!Enabled) return 1;
            bool first;
            using (var mutex = new Mutex(true, Instance, out first))
            {
                if (!first) return 0;
                try
                {
                    using (var watcher = new WatchWindow())
                    {
                        watcher.Start(atLogin);
                        Application.Run();
                    }
                    return 0;
                }
                finally { mutex.ReleaseMutex(); }
            }
        }
    }

    // This window never becomes visible. It receives power and display notifications.
    internal sealed class WatchWindow : Form
    {
        [DllImport("user32.dll", CharSet = CharSet.Unicode)]
        static extern IntPtr DefWindowProc(IntPtr hwnd, int msg, IntPtr wp, IntPtr lp);
        [DllImport("user32.dll")]
        static extern IntPtr RegisterPowerSettingNotification(IntPtr hwnd, ref Guid setting, int flags);
        [DllImport("user32.dll")]
        static extern bool UnregisterPowerSettingNotification(IntPtr registration);

        readonly EventWaitHandle ready = new EventWaitHandle(false, EventResetMode.ManualReset, ScreenOnly.Ready);
        readonly System.Windows.Forms.Timer timer = new System.Windows.Forms.Timer { Interval = 1000 };
        readonly IdleGate gate = new IdleGate();
        readonly Stopwatch uptime = Stopwatch.StartNew();
        static readonly Guid Display = new Guid("6FE69556-704A-47A0-8F24-C28D936FDA47");
        KeepAwake hold;
        IntPtr notification;
        bool online, dark;
        int silent, retry, heartbeat, darkSeconds;
        bool renew;
        bool initLights;
        public void Start(bool atLogin)
        {
            initLights = atLogin;
            Guid id = Display;
            notification = RegisterPowerSettingNotification(Handle, ref id, 0);
            Acquire();
            timer.Tick += Tick;
            timer.Start();
        }
        void Acquire()
        {
            Release();
            online = ScreenOnly.Online;
            renew = false;
            silent = 0;
            hold = new KeepAwake();
            ready.Set();
            ScreenOnly.Log("power requests active: SystemRequired + ExecutionRequired; AC=" + online);
        }
        void Release()
        {
            ready.Reset();
            if (hold != null) hold.Dispose();
            hold = null;
        }
        void Tick(object sender, EventArgs args)
        {
            try
            {
                if (!ScreenOnly.Enabled) { Application.ExitThread(); return; }
                if (retry > 0) { retry--; return; }
                if (renew || hold == null || online != ScreenOnly.Online) Acquire();
                if (initLights && uptime.ElapsedMilliseconds > 45000)
                {
                    initLights = false;
                    string warning = Lighting.OnSwitch(true);
                    if (warning != "") ScreenOnly.Log(warning);
                }
                if (++heartbeat >= 300)
                {
                    heartbeat = 0;
                    ScreenOnly.Log("worker alive; AC=" + online + "; displayOff=" + dark);
                }
                if (dark && ++darkSeconds == 12)
                    ScreenOnly.Log("worker alive while display off; power requests held; AC=" + online);
                uint input;
                if (dark || !online || uptime.ElapsedMilliseconds < 12000 || !Activity.LastInput(out input) ||
                    !gate.Allow(input, Activity.Tick, online, hold != null, false) ||
                    Activity.FullScreen() || Activity.HasSound()) { silent = 0; return; }
                // Require three quiet samples to avoid blanking during a speech pause.
                if (++silent < 3) return;
                uint check;
                if (!Activity.LastInput(out check) || input != check || !ScreenOnly.Enabled ||
                    !gate.Allow(check, Activity.Tick, ScreenOnly.Online, hold != null && !renew, false)) return;
                gate.Sent(input);
                silent = 0;
                ScreenOnly.Log("display off requested");
                // One SC_MONITORPOWER per idle period. Never broadcast to third-party windows.
                DefWindowProc(Handle, 0x0112, new IntPtr(0xF170), new IntPtr(2));
            }
            catch (Exception ex)
            {
                ScreenOnly.Log("paused: " + ex.Message);
                Release();
                retry = 15;
            }
        }

        protected override void WndProc(ref Message m)
        {
            if (m.Msg == 0x218) // WM_POWERBROADCAST
            {
                int evt = m.WParam.ToInt32();
                if (evt == 4 || evt == 7 || evt == 18) renew = true;
                if (evt == 0x8013 && m.LParam != IntPtr.Zero &&
                    (Guid)Marshal.PtrToStructure(m.LParam, typeof(Guid)) == Display &&
                    Marshal.ReadInt32(m.LParam, 16) >= 4)
                {
                    int state = Marshal.ReadInt32(m.LParam, 20);
                    dark = state == 0;
                    darkSeconds = 0;
                    ScreenOnly.Log("display state=" + state);
                    if (state == 1) renew = true;
                }
            }
            base.WndProc(ref m);
        }
        protected override void Dispose(bool disposing)
        {
            if (disposing && !IsDisposed)
            {
                timer.Dispose();
                if (notification != IntPtr.Zero) UnregisterPowerSettingNotification(notification);
                Release();
                ready.Dispose();
                ScreenOnly.Log("worker stopped");
            }
            base.Dispose(disposing);
        }
    }
}

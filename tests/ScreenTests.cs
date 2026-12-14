using System;

namespace DeskQuiet
{
    internal static class ScreenTests
    {
        static void Check(bool ok, string name)
        {
            if (!ok) throw new InvalidOperationException(name);
        }

        [STAThread]
        public static int Main()
        {
            var gate = new IdleGate();
            Check(!gate.Allow(50,15049,true,true,false), "too early");
            Check(!gate.Allow(50,15050,false,true,false), "battery");
            Check(!gate.Allow(50,15050,true,false,false), "no active guard");
            Check(!gate.Allow(50,15050,true,true,true), "media");
            Check(gate.Allow(50,15050,true,true,false), "threshold");
            gate.Sent(50);
            Check(!gate.Allow(50,300000,true,true,false), "no repeated off while idle");
            Check(gate.Allow(51,300000,true,true,false), "new input");
            Check(!gate.Allow(99,80,true,true,false), "future time");
            Check(gate.Allow(UInt32.MaxValue-10000,5000,true,true,false), "tick wrap");
            for (int i=0; i<3; ++i) using (new KeepAwake()) { }
            uint tick;
            Check(Activity.LastInput(out tick), "input read");
            Console.WriteLine("AC={0} fullscreen={1} audio={2}", ScreenOnly.Online, Activity.FullScreen(), Activity.HasSound());
            Console.WriteLine("Screen tests passed. No display commands sent.");
            return 0;
        }
    }
}

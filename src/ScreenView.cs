using System;
using System.Collections.Generic;

namespace DeskQuiet
{
    internal static partial class Program
    {
        static partial void AddScreen(List<Tool> tools)
        {
            tools.Add(new Tool {
                Title = "仅息屏", Code = "ScreenOnly   /   显示器",
                Headline = "只关屏幕，电脑继续运行",
                Detail = "接电时，键鼠空闲 15 秒后自动息屏。检测到全屏或声音会暂缓。移动鼠标或按键即可亮屏。开启后随登录启动。",
                Enable = "开启自动息屏", Disable = "停止自动息屏",
                Status = ScreenOnly.Status, Apply = ScreenOnly.Switch, CanRestore = () => ScreenOnly.Enabled,
                Command = ScreenCommand
            });
        }

        static int ScreenCommand(string arg)
        {
            switch (arg)
            {
                case "--watch":
                case "--start":
                    try { return ScreenOnly.Watch(arg == "--watch"); }
                    catch (Exception ex) { ScreenOnly.Log(ex.Message); return 1; }
                case "--status":
                    Console.WriteLine("enabled={0} holding={1} ac={2}", ScreenOnly.Enabled, ScreenOnly.Holding, ScreenOnly.Online);
                    return 0;
                case "--enable": Console.WriteLine(ScreenOnly.Switch(true)); return 0;
                case "--disable": Console.WriteLine(ScreenOnly.Switch(false)); return 0;
                default: return 2;
            }
        }
    }
}

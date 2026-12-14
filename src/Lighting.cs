using System;
using System.Diagnostics;
using System.IO;
using System.Net;
using System.Net.Sockets;
using System.Text;

namespace DeskQuiet
{
    // Optional compatibility with an existing local keyboard-light installation.
    // No USB enumeration, driver installation, or remote endpoints.
    internal static class Lighting
    {
        internal static string OnSwitch(bool enabled)
        {
            if (!File.Exists(Path.Combine(ScreenOnly.Folder, "lighting.opt-in"))) return "";
            bool usb = false, keyboard = false;
            try
            {
                string name = enabled ? "DisplayOffUsbLightSuspend" : "DisplayOffUsbLightRestore";
                using (var p = Process.Start(new ProcessStartInfo(
                    Path.Combine(Environment.SystemDirectory, "schtasks.exe"), "/run /tn " + name)
                    { UseShellExecute = false, CreateNoWindow = true }))
                    usb = p.WaitForExit(2500) && p.ExitCode == 0;
            }
            catch (Exception e) { ScreenOnly.Log("USB task: " + e.Message); }
            try
            {
                using (var client = new TcpClient())
                {
                    client.SendTimeout = client.ReceiveTimeout = 1200;
                    if (!client.ConnectAsync(IPAddress.Loopback, 13688).Wait(1500)) throw new TimeoutException();
                    using (var stream = client.GetStream())
                    {
                        // MQTT 3.1.1 clean session, local OEM broker. Require CONNACK.
                        string id = "screen-" + Guid.NewGuid().ToString("N").Substring(0, 8);
                        byte[] hello = Encoding.ASCII.GetBytes("\x10" + (char)(12 + id.Length) +
                            "\0\u0004MQTT\u0004\u0002\0\u003C\0" + (char)id.Length + id);
                        stream.Write(hello, 0, hello.Length);
                        if (stream.ReadByte() != 32 || stream.ReadByte() != 2 ||
                            stream.ReadByte() != 0 || stream.ReadByte() != 0) throw new IOException("CONNACK");
                        const string topic = "Keyboard/Ctrl";
                        byte[] message = Encoding.ASCII.GetBytes("0" + (char)(3 + topic.Length) +
                            "\0" + (char)topic.Length + topic + (enabled ? "0" : "1"));
                        stream.Write(message, 0, message.Length);
                        keyboard = true;
                    }
                }
            }
            catch (Exception e) { ScreenOnly.Log("keyboard: " + e.Message); }
            return usb && keyboard ? "" : "息屏设置已更新，部分灯光指令未发送。";
        }
    }
}

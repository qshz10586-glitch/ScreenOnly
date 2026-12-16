# ScreenOnly · Windows 只息屏，电脑不睡眠

**想关掉显示器，让远程桌面、下载和编译继续运行？** 接通电源后，ScreenOnly 会持续向 Windows 申请防止空闲睡眠。键鼠空闲约 15 秒后，只向显示器发出关闭请求。动鼠标或按键就能亮屏，原来的电源计划保持不变。

**Windows 10 / 11 · .NET Framework 4.8 · 简体中文界面 · MIT**

[下载最新版](https://github.com/qshz10586-glitch/ScreenOnly/releases/latest) · [English guide](#english-guide) · [给自动化工具的说明](AGENTS.md)

![ScreenOnly 自动息屏开关和当前保护状态](docs/preview.png)

**[Classic 原版脚本与使用说明](classic/README.md)** · 登录启动、空闲负载判断、临时显示超时与可选双栏面板。下载带有 `Classic` 的压缩包即可查看完整脚本。下面介绍通用版 `ScreenOnly.exe`，两种版本任选其一。

## 上手只需两步

1. 把 `ScreenOnly.exe` 放在打算长期保留的目录，双击打开，点 **开启自动息屏**。它会登记当前用户的登录启动项。关闭窗口后，守护进程仍会运行。
2. 确认界面显示“正在防止空闲睡眠”。接电并停止输入，屏幕熄灭后按键或移动鼠标唤亮。想停用或移动文件时，先点 **停止自动息屏**，它会退出守护进程并取消这条启动项。

适合远程挂机、夜间下载、长时间编译或渲染。息屏不会锁定会话，公共场所离开前仍需自行锁屏。

## 为什么有时不会立即息屏

- 守护进程先取得系统和执行请求。申请失败、未接电或无法读取键鼠空闲时间时，它不会主动关屏。
- 空闲达到 15 秒后，每秒检测一次。连续三次未检测到全屏或默认输出设备的明显声音才发出请求。因此常见等待时间约为 17–18 秒。静音视频、部分独占应用和切换声卡可能影响识别。
- 下载、磁盘复制或 CPU 高负载本身不阻拦息屏。每段空闲最多请求一次，避免和要求亮屏的应用反复争抢。Windows 自身的显示超时仍然有效。

## 现代待机、合盖和电池供电

本工具先申请 `PowerRequestSystemRequired` 和 `PowerRequestExecutionRequired`，再通过 `SC_MONITORPOWER` 请求关闭显示器。它不会调用睡眠或休眠操作，也不会修改系统的睡眠计时器、显示超时和合盖策略。

支持 **Modern Standby (S0)** 的设备在熄屏时可能记录待机事件。接电时，活动的电源请求可阻止系统继续进入暂停桌面应用的阶段。在电池供电时，Windows 会限制请求的有效时间，所以本工具暂停主动息屏。手动睡眠、合盖、低电量保护和管理员策略仍可能使系统睡眠。网络和远程软件也有各自的断线条件。详见微软的 [Modern Standby 阶段](https://learn.microsoft.com/windows-hardware/design/device-experiences/prepare-software-for-modern-standby) 和 [PowerSetRequest 说明](https://learn.microsoft.com/windows/win32/api/winbase/nf-winbase-powersetrequest)。

首次远程使用前建议做一次本机验证。查看 `%LOCALAPPDATA%\ScreenOnly\events.log`，区分 `display off requested`（发出请求）、`display state=0`（Windows 报告关屏）和 `worker alive while display off`（关屏约 12 秒后，守护线程仍在运行）。日志约 64 KiB 时轮换，只保留一份旧日志。显示状态通知取决于驱动支持。

## PowerShell

| 命令 | 效果 |
| --- | --- |
| `.\ScreenOnly.exe --status \| Out-String` | 只读。返回登录启动项匹配情况、守护是否持有请求、是否接电 |
| `.\ScreenOnly.exe --enable \| Out-String` | 启用自动息屏、创建登录启动项并启动守护 |
| `.\ScreenOnly.exe --disable \| Out-String` | 停用并移除本程序的登录启动项 |

`holding=True` 表示本进程已取得电源请求，不代表远程链路已经过验证。`ac=False` 时不会主动息屏。普通安装不对键盘、鼠标或灯光做任何操作。已有兼容硬件环境的用户可查看 [自选灯光适配器](src/Lighting.cs)。只有在本地显式创建 `lighting.opt-in` 后，才会调用既有的 USB 灯光任务和本机键盘控制服务。无需设置此文件即可完成息屏。

## 编译与测试

在仓库根目录运行以下命令。测试会短暂申请并释放电源请求，读取本机状态并模拟空闲条件，不关屏、不写入启动项。

```powershell
.\build.ps1 -Test
.\bin\ScreenOnly.exe --status | Out-String
```

如果同时使用 [QuietCPU](https://github.com/qshz10586-glitch/QuietCPU)，可以把两个源码目录并排放置，执行 `.\build.ps1 -QuietSource ..\QuietCPU`。会额外生成 `bin\DeskPanel.exe`，保留同目录下的 `ScreenOnly.exe` 即可用一个面板独立控制两项功能。无需其他仓库即可单独构建 ScreenOnly。

## English guide

[Classic Windows PowerShell edition](classic/README.md) · Run `panel.ps1 -Test` and `sim-sleep-watchdog.ps1 -DryRun` for read-only inspection. Classic uses an AC power guard and can temporarily change the display timeout. Never enable it during a smoke test.

**Turn off the monitor without putting a Windows PC to sleep.** ScreenOnly is a small Windows 10/11 utility for unattended downloads, remote desktop access and long builds. It holds system and execution power requests while the worker runs. On AC power it asks Windows to switch off the display after 15 seconds of inactivity plus three quiet samples. Detected full-screen activity or audio defers the request. Keyboard or mouse input wakes the display.

[Download ScreenOnly.exe](https://github.com/qshz10586-glitch/ScreenOnly/releases/latest), keep it in a stable folder and select **开启自动息屏** to enable it. The worker starts at user sign-in. Select **停止自动息屏** before moving or removing it. The interface is in Simplified Chinese. Run `.\ScreenOnly.exe --status | Out-String` in PowerShell for read-only status. Use `--enable` or `--disable` to change the setting.

Automatic monitor-off pauses on battery. Windows power plan settings remain unchanged. Manual sleep, lid actions and power policies still apply. On Modern Standby systems, test connectivity on your own hardware before leaving the machine unattended. A screen-off event alone cannot establish whether remote software kept working.

[MIT License](LICENSE)

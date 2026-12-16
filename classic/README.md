# ScreenOnly Classic · 仅息屏与防待机

Windows PowerShell 5.1 版。适合远程挂机、编译、下载时需要电脑继续运行、屏幕按空闲时间关闭的场景。它使用 Windows 显示超时，保留键鼠、音频、全屏、CPU、磁盘与网络检测。

## 使用

下载并解压 Classic 压缩包，从解压目录的 `classic` 文件夹运行。先检查源码和本机的 PowerShell 执行策略。请只启动一个版本的守护程序。

```powershell
.\panel.ps1 -Test
.\sim-sleep-watchdog.ps1 -DryRun
.\panel.ps1
```

前两条供检查，无需管理员权限。最后一条打开面板。点 **开启自动息屏** 会创建当前用户的 `ScreenOnlyClassic` 登录启动项并启动守护。选择 **停止自动息屏** 后，该启动项撤销，守护会退出。先停用再移动目录。

想用原来的双栏面板，可以把两个 Classic 压缩包解到同一父目录。放置为 `ScreenOnly\classic\panel.ps1` 和 `QuietCPU\classic\launch.vbs`，再打开前者。静音功能另有[硬件限制与设置说明](https://github.com/qshz10586-glitch/QuietCPU/tree/main/classic)。

## 行为与限制

- 接电后请求系统继续执行。启动后的前 60 秒留给登录程序，在此期间不主动息屏。常规空闲门槛为 15 秒，默认每两秒检查一次。空闲满 30 秒时放宽负载限制，因此无人操作的视频也有可能触发显示超时。
- 满足条件时会产生一次零位移鼠标事件，并将当前计划的交流显示超时临时调为 5 秒，约 8 秒后按原计划标识恢复。Windows 或播放程序可能要求屏幕保持点亮。不会设置睡眠、休眠或合盖策略。
- 异常中断时，`pending-display.json` 保存原来的显示超时。下次启动守护时只尝试恢复仍与临时值一致的项目。若要手动恢复，可在 Windows 设置中核对当前计划的显示超时。
- 在电池供电时暂停主动操作。请先在自己的硬件上验证远程连接。合盖、主动睡眠和系统策略仍会生效。
- 对已有兼容 USB 灯光任务的设备，手动创建空文件 `lighting.opt-in` 可联动 `DisplayOffUsbLightSuspend` 和 `DisplayOffUsbLightRestore`。默认不操作外设，仓库不包含任何个人设备标识或驱动。
- 从源码运行可用 `.\build-fast.ps1` 编译小型辅助库，再打开 `fast\panel.ps1`。辅助库只负责窗口激活和读取 CPU 设置。校验失败时回退到原来的 PowerShell 实现。

## English

This is the classic Windows PowerShell 5.1 panel. Run `.\panel.ps1 -Test` or `.\sim-sleep-watchdog.ps1 -DryRun` for read-only checks. Run `.\panel.ps1` to open it. Enabling automatic display-off registers a per-user sign-in entry and starts the worker. It holds system and execution requests on AC and temporarily changes the AC **display** idle timeout. It leaves system sleep settings alone. Disable it before moving the folder. The optional adjacent QuietCPU Classic installation enables the second column.

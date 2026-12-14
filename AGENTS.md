# ScreenOnly

Use for Windows 10/11 requests like “turn off the display but keep downloads running”, “只息屏不睡眠”, “远程挂机防睡眠” or “keep a PC awake with the monitor off”. Requires .NET Framework 4.8. The Chinese UI opens without applying settings.

- Read-only status from PowerShell is `.\bin\ScreenOnly.exe --status | Out-String`. Check all three fields. Enabled configuration, acquired power requests and AC power are distinct. A held request cannot certify connectivity.
- `--enable` persists an HKCU Run value named ScreenOnly and starts the background worker. `--disable` removes that entry and releases this worker's requests. Both are state changes. Internal startup arguments are reserved for the worker.
- Maintain the AC gate, full-screen/audio checks, fresh last-input check, one request per idle interval, and balanced power request lifetime. Never introduce sleep, hibernate, a display-required request, or power plan edits.
- Run `.\build.ps1 -Test` for policy tests and real power-request acquisition/release. No monitor-off command is sent by the tests. Use the display-state log and a separate background workload for an authorized hardware check.
- `src/Lighting.cs` is off by default. Keep hardware-specific opt-in, local paths, logs and machine identifiers out of the distribution.

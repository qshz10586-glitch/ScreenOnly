function Get-ClassicCommand {
    return '"' + (Join-Path $PSHOME 'powershell.exe') + '" -NoProfile -WindowStyle Hidden -File "' + (Join-Path $simRoot 'sim-sleep-watchdog.ps1') + '"'
}
function Get-SimEnabled {
    return [Microsoft.Win32.Registry]::GetValue('HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\Run','ScreenOnlyClassic','') -eq (Get-ClassicCommand)
}
function Set-ClassicState([bool]$enabled) {
    $key=[Microsoft.Win32.Registry]::CurrentUser.CreateSubKey('Software\Microsoft\Windows\CurrentVersion\Run')
    try {
        $current=$key.GetValue('ScreenOnlyClassic','')
        $wanted=Get-ClassicCommand
        if ($current -and $current -ne $wanted) {throw '请从旧目录停用原有的 ScreenOnlyClassic 启动项。'}
        if ($enabled) {
            $key.SetValue('ScreenOnlyClassic',$wanted)
            try {
                Start-Process -WindowStyle Hidden -FilePath (Join-Path $PSHOME 'powershell.exe') -ArgumentList @('-NoProfile','-WindowStyle','Hidden','-File',('"'+(Join-Path $simRoot 'sim-sleep-watchdog.ps1')+'"'))
            } catch { if (!$current) { $key.DeleteValue('ScreenOnlyClassic',$false) };throw }
        } elseif ($current -eq $wanted) { $key.DeleteValue('ScreenOnlyClassic',$false) }
    } finally { $key.Dispose() }
    if (Test-Path (Join-Path $simRoot 'lighting.opt-in')) {
        $action=if ($enabled) {'DisplayOffUsbLightSuspend'} else {'DisplayOffUsbLightRestore'}
        & "$env:windir\System32\schtasks.exe" /run /tn $action | Out-Null
    }
}

Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
namespace DisplayOffSystem {
    public static class Native {
        [DllImport("user32.dll")]
        static extern void mouse_event(uint flags, int dx, int dy, uint data, IntPtr extra);
        public static void Nudge()
        {
            mouse_event(0x0001 /* MOUSEEVENTF_MOVE */, 0, 0, 0, IntPtr.Zero);
        }
    }
}
'@
# This code runs in the watcher that owns the system power requests.
# Temporarily shorten VIDEOIDLE for the active power plan and restore only
# settings that still match our temporary value on that same plan.
function Get-PlanId {
    $m = [regex]::Match((& powercfg.exe /getactivescheme | Out-String),'(?i)[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}')
    if (!$m.Success) {throw 'Unable to read the active plan'}
    return $m.Value
}
function Get-Timeouts([string]$plan) {
    $m=[regex]::Matches((& powercfg.exe /q $plan SUB_VIDEO VIDEOIDLE | Out-String),'0x[0-9a-fA-F]+')
    if ($m.Count -lt 2) {throw 'Cannot read display settings'}
    return @([convert]::ToUInt32($m[$m.Count-2].Value.Substring(2),16),[convert]::ToUInt32($m[$m.Count-1].Value.Substring(2),16))
}
function Set-TimeoutValue([string]$plan,[int]$index,[uint32]$value) {
    $switch=if ($index -eq 0) {'/setacvalueindex'} else {'/setdcvalueindex'}
    & powercfg.exe $switch $plan SUB_VIDEO VIDEOIDLE $value | Out-Null
    if ($LASTEXITCODE -ne 0){throw 'Could not write VIDEOIDLE'}
}
function Restore-DisplaySettings {
    $record=Join-Path $PSScriptRoot 'pending-display.json'
    if (!(Test-Path -LiteralPath $record)){return}
    $saved=Get-Content -LiteralPath $record -Raw | ConvertFrom-Json
    $plan=([guid]$saved.Plan).ToString('D')
    $cur=Get-Timeouts $plan
    $changed=$false
    foreach ($i in @(0)) {
        if ($cur[$i] -eq [uint32]$saved.Seconds -and $cur[$i] -ne [uint32]$saved.Values[$i]) {
            Set-TimeoutValue $plan $i $saved.Values[$i]
            $changed=$true
        }
    }
    if ($changed -and (Get-PlanId) -eq $plan) {
        & powercfg.exe /setactive $plan | Out-Null
        if ($LASTEXITCODE) {throw 'Could not reactivate the current plan'}
    }
    [IO.File]::Delete($record)
}
function Invoke-DisplayTimeout([int]$seconds,[int]$wait) {
    if (![ModernStandbyHold]::IsHolding -or [ModernStandbyHold]::AcLineStatus() -ne 1){return}
    Restore-DisplaySettings
    $plan=Get-PlanId
    $original=Get-Timeouts $plan
    $record=Join-Path $PSScriptRoot 'pending-display.json'
    $data=@{Plan=$plan;Values=$original;Seconds=$seconds} | ConvertTo-Json -Compress
    $temp=$record+'.'+[guid]::NewGuid().ToString('N')+'.tmp'
    [IO.File]::WriteAllText($temp,$data,[Text.Encoding]::ASCII)
    [IO.File]::Move($temp,$record)
    try {
        if ((Get-SimIdleMs) -lt 1000 -or !(Get-SimEnabled)) {return}
        # Restart the display idle countdown without moving the pointer.
        [DisplayOffSystem.Native]::Nudge()
        Set-TimeoutValue $plan 0 $seconds
        if ((Get-PlanId) -ne $plan -or [ModernStandbyHold]::AcLineStatus() -ne 1){return}
        & powercfg.exe /setactive $plan | Out-Null
        if ($LASTEXITCODE) {throw 'Cannot apply display timeout'}
        $watch=[Diagnostics.Stopwatch]::StartNew()
        $last=Get-SimIdleMs
        while ($watch.Elapsed.TotalSeconds -lt $wait) {
            Start-Sleep -Milliseconds 350
            $current=Get-SimIdleMs
            if ($current -lt $last -or !(Get-SimEnabled) -or [ModernStandbyHold]::AcLineStatus() -ne 1){return}
            $last=$current
        }
    } finally { Restore-DisplaySettings }
    $last=Get-SimIdleMs
    while ((Get-SimEnabled) -and [ModernStandbyHold]::AcLineStatus() -eq 1) {
        Start-Sleep -Milliseconds 500
        $idle=Get-SimIdleMs
        if ($idle -lt $last) {break}
        $last=$idle
    }
}

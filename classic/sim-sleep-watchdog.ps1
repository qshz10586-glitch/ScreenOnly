#Requires -Version 5.1
# Classic automatic display-off worker. Start from panel.ps1, not a scheduled SYSTEM session.
param(
    [int]$IdleSeconds = 15,
    [int]$PollMs = 2000,
    [int]$CpuMaxPercent = 45,
    [double]$AudioPeakMax = 0.005,
    [int]$DiskIdleMinPercent = 80,
    [double]$NetMaxBytesPerSec = 2097152,
    [int]$DeepBackoffMs = 5000,
    [int]$StartupGraceSec = 60,
    [int]$EngineIdleSeconds = 5,
    [int]$EngineWaitSeconds = 8,
    [switch]$DryRun,
    [int]$NetWaiveAfterIdleSec = 180,
    [int]$ForceAfterIdleSec = 30
)

$ErrorActionPreference = 'Stop'
$root   = $PSScriptRoot
$logPath = Join-Path $root 'sim-sleep.log'
$simRoot = $PSScriptRoot
. (Join-Path $simRoot 'control.ps1')
. (Join-Path $simRoot 'power-request.ps1')
. (Join-Path $simRoot 'display.ps1')
$detect  = Join-Path $root 'sim-sleep-detect.ps1'

function Write-Log([string]$m) {
    $line = '{0} {1}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $m
    try { Add-Content -LiteralPath $logPath -Value $line -Encoding utf8 } catch { }
}


$createdNew = $false
$mutex = New-Object System.Threading.Mutex($true, 'Local\ScreenOnly.Classic', [ref]$createdNew)
if (-not $createdNew) {
    if (!$DryRun) { Write-Log '[SKIP] another watchdog is already running' }
    $mutex.Dispose()
    exit 0
}

try {

    . $detect
    Initialize-SimCpuSampler

    $idleThresholdMs = $IdleSeconds * 1000
    $graceUntil = (Get-Date).AddSeconds($StartupGraceSec)
    $lastDeep = [datetime]::MinValue
    $lastReasonLog = [datetime]::MinValue
    if ($DryRun) {
        Test-SimSleepQuiet -CpuMaxPercent $CpuMaxPercent -AudioPeakMax $AudioPeakMax
        return
    }
    if (!(Get-SimEnabled)) {return}
    Restore-DisplaySettings
    while (Get-SimEnabled) {
        Start-Sleep -Milliseconds $PollMs
        if ([ModernStandbyHold]::AcLineStatus() -ne 1) {
            if ([ModernStandbyHold]::IsHolding) { [ModernStandbyHold]::Release() }
            continue
        }
        if (![ModernStandbyHold]::IsHolding) {
            $err=[ModernStandbyHold]::Acquire('ScreenOnly Classic: keep the computer running while the display is off')
            if ($err) { throw $err }
            Write-Log 'SystemRequired and ExecutionRequired acquired.'
        }

        # Cheap signals every poll. This also keeps the CPU delta window at
        # exactly one poll interval, so CpuPercent() means "the last 2s", not
        # "since the last time we happened to check".
        $cheap = Test-SimSleepQuiet -CpuMaxPercent $CpuMaxPercent -AudioPeakMax $AudioPeakMax


        if ((Get-Date) -lt $graceUntil) { continue }

        $idleMs = Get-SimIdleMs
        if ($idleMs -lt $idleThresholdMs) { continue }

        $forceNow = $idleMs -ge ($ForceAfterIdleSec * 1000)
        if ($forceNow) {
            # Idle long enough: ignore every busy gate and trigger now.
            $deep = [pscustomobject]@{ Quiet = $true; Cpu = 0; Audio = 0.0 }
            if (((Get-Date) - $lastReasonLog).TotalSeconds -ge 60) {
                $lastReasonLog = Get-Date
                Write-Log ('[FORCE] idle {0:N0}s - ignoring busy gates' -f ($idleMs / 1000.0))
            }
        }
        else {
        if (-not $cheap.Quiet) {
            if (((Get-Date) - $lastReasonLog).TotalSeconds -ge 60) {
                $lastReasonLog = Get-Date
                Write-Log ('[WAIT] idle {0:N0}s but busy: {1}' -f ($idleMs / 1000.0), ($cheap.Reasons -join ', '))
            }
            continue
        }

        if (((Get-Date) - $lastDeep).TotalMilliseconds -lt $DeepBackoffMs) { continue }
        $lastDeep = Get-Date

        if ($idleMs -ge ($NetWaiveAfterIdleSec * 1000)) {
            # Long-idle: only CPU and audio still gate. The net/disk numbers
            # then describe background traffic (Steam, cloud sync), not a
            # person, and must not keep the display awake.
            $deep = Test-SimSleepQuiet -CpuMaxPercent $CpuMaxPercent -AudioPeakMax $AudioPeakMax
            if (-not $deep.Quiet) {
                if (((Get-Date) - $lastReasonLog).TotalSeconds -ge 60) {
                    $lastReasonLog = Get-Date
                    Write-Log ('[WAIT] idle {0:N0}s but busy: {1}' -f ($idleMs / 1000.0), ($deep.Reasons -join ', '))
                }
                continue
            }
        }
        else {
            $deep = Test-SimSleepQuiet -CpuMaxPercent $CpuMaxPercent -AudioPeakMax $AudioPeakMax `
                                       -DiskIdleMinPercent $DiskIdleMinPercent -NetMaxBytesPerSec $NetMaxBytesPerSec -Deep
            if (-not $deep.Quiet) {
                if (((Get-Date) - $lastReasonLog).TotalSeconds -ge 60) {
                    $lastReasonLog = Get-Date
                    Write-Log ('[WAIT] idle {0:N0}s but busy: {1}' -f ($idleMs / 1000.0), ($deep.Reasons -join ', '))
                }
                continue
            }
        }
        }

        if (!(Get-SimEnabled) -or (Get-SimIdleMs) -lt $idleThresholdMs) {continue}
        Write-Log 'Requesting temporary display timeout'
        Invoke-DisplayTimeout $EngineIdleSeconds $EngineWaitSeconds

        Start-Sleep -Seconds 3
        $lastDeep = [datetime]::MinValue
    }
}
catch {
    if (!$DryRun) { Write-Log ('[ERR] ' + $_.Exception.Message) }
    throw
}
finally {
    [ModernStandbyHold]::Release()
    if (!$DryRun) { Write-Log '--- stop ---' }
    try { $mutex.ReleaseMutex() } catch { }
    $mutex.Dispose()
}

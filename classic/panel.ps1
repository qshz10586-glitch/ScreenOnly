#Requires -Version 5.1
# Classic Windows PowerShell panel. -Test builds the UI without running actions.
param(
    [switch]$Test,
    [int]$SimulateClick = -1,
    [string]$AutoAction = ''
)

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing

$simRoot = $PSScriptRoot
$classicRoot=if ((Split-Path $simRoot -Leaf) -eq 'fast') {Split-Path $simRoot -Parent} else {$simRoot}
$fanRoot = [IO.Path]::GetFullPath((Join-Path $classicRoot '..\..\QuietCPU\classic'))
$fanLaunch = Join-Path $fanRoot 'launch.vbs'
$lastF = Join-Path $fanRoot 'last_mode.json'
$paired = (Test-Path -LiteralPath $fanLaunch) -and (Test-Path -LiteralPath (Join-Path $fanRoot 'mode_switch.ps1'))
. (Join-Path $simRoot 'control.ps1')

# launch.vbs 用 SW_HIDE 启动，Windows 把 SW_HIDE 用在本进程第一次 ShowWindow 上，
# 而那就是这个窗体 —— 结果 ShowDialog 了却看不见。消息循环里再显式 Show 一次。
# Load the exact prebuilt helper when present. Otherwise compile the original code.
$useNativeCache = $false
try {
    $helperPath = [IO.Path]::Combine($PSScriptRoot, 'PanelNative.dll')
    if ([IO.File]::Exists($helperPath)) {
        $bytes = [IO.File]::ReadAllBytes($helperPath)
        $sha = [Security.Cryptography.SHA256]::Create()
        try { $hash = [BitConverter]::ToString($sha.ComputeHash($bytes)).Replace('-', '') }
        finally { $sha.Dispose() }
        if ($hash -eq '0000000000000000000000000000000000000000000000000000000000000000') {
            $dll = [Reflection.Assembly]::Load($bytes)
            $useNativeCache = $null -ne $dll.GetType('FanFix.Win')
        }
    }
} catch { $useNativeCache = $false }
if (-not $useNativeCache) {
Add-Type -Namespace FanFix -Name Win -MemberDefinition @'
[DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr hWnd, int nCmdShow);
[DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr hWnd);
'@
}

$script:fixTarget = $null
$script:fixTimer = New-Object System.Windows.Forms.Timer
$script:fixTimer.Interval = 120
$script:fixTimer.Add_Tick({
    $script:fixTimer.Stop()
    try {
        [void][FanFix.Win]::ShowWindow($script:fixTarget.Handle, 5)
        [void][FanFix.Win]::SetForegroundWindow($script:fixTarget.Handle)
    } catch { }
})

# ---------------- 状态读取 ----------------

function Get-PcfgNow([string]$name) {
    if ($useNativeCache) {
        try {
            $value = [FanFix.Win]::ReadAc($name)
            if ($value -ge 0) { return $value }
        } catch { }
    }
    try {
        $m = (powercfg /q SCHEME_CURRENT SUB_PROCESSOR $name) |
             Select-String '当前交流电源设置索引|Current AC Power Setting Index'
        if ($m) { return [int](($m -join '') -replace '.*0x', '0x') }
    } catch { }
    return -1
}

function Get-CcRoot {
    try {
        $oem = (Get-ChildItem 'C:\Program Files\OEM' -Directory -ErrorAction Stop | Select-Object -First 1).FullName
        return (Join-Path $oem 'UniwillService\MyControlCenter')
    } catch { return $null }
}

function Get-OpMode {
    $cc = Get-CcRoot
    if (-not $cc) { return -1 }
    $up = Join-Path $cc 'UserPofiles'
    for ($i = 1; $i -le 4; $i++) {
        $f = Join-Path $up ("Mode{0}_Profile1.json" -f $i)
        if (-not (Test-Path -LiteralPath $f)) { continue }
        try { if ((Get-Content -LiteralPath $f -Raw | ConvertFrom-Json).Activated) { return ($i - 1) } } catch { }
    }
    return -1
}

function Get-OpModeName([int]$op) {
    $map = @{ 0 = '均衡模式'; 1 = '办公模式'; 2 = '狂暴模式'; 3 = '自定义模式' }
    if ($map.ContainsKey($op)) { return $map[$op] }
    return '未知'
}

$simOn = Get-SimEnabled
$simStateText = if ($simOn) { '已启用登录启动（接电时自动息屏）' } else { '未开启' }

$curMin = Get-PcfgNow 'PROCTHROTTLEMIN'
$curMax = Get-PcfgNow 'PROCTHROTTLEMAX'
$curCC = Get-OpMode
$lastMode = $null
try { if (Test-Path -LiteralPath $lastF) { $lastMode = (Get-Content -LiteralPath $lastF -Raw | ConvertFrom-Json).mode } } catch { }
$lastName = switch ($lastMode) {
    'quiet'   { '超级静音模式' }
    'restore' { '恢复正常' }
    default   { '还没选过' }
}
$fanStatusText = '当前：CPU {0}% ~ {1}% · 控制台 {2} · 上次选择：{3}' -f $curMin, $curMax, (Get-OpModeName $curCC), $lastName

# ---------------- 窗体 ----------------
$form = New-Object System.Windows.Forms.Form
$form.Text = '快捷面板'
$form.ClientSize = New-Object System.Drawing.Size(900, 430)
$form.StartPosition = 'CenterScreen'
$form.TopMost = $true
$form.FormBorderStyle = 'FixedDialog'
$form.MaximizeBox = $false
$form.MinimizeBox = $false
$form.BackColor = [System.Drawing.Color]::FromArgb(250, 250, 250)

$fontBold = New-Object System.Drawing.Font('Microsoft YaHei UI', 11, [System.Drawing.FontStyle]::Bold)
$fontBtn  = New-Object System.Drawing.Font('Microsoft YaHei UI', 10)
$fontDesc = New-Object System.Drawing.Font('Microsoft YaHei UI', 8.5)
$fontHint = New-Object System.Drawing.Font('Microsoft YaHei UI', 8)

# ---- 左栏：仅息屏 ----
$gSim = New-Object System.Windows.Forms.GroupBox
$gSim.Text = '仅息屏'
$gSim.Font = $fontBold
$gSim.SetBounds(16, 12, 426, 402)
$form.Controls.Add($gSim)

$lSimState = New-Object System.Windows.Forms.Label
$lSimState.Text = '状态：' + $simStateText
$lSimState.Font = $fontDesc
$lSimState.ForeColor = [System.Drawing.Color]::SteelBlue
$lSimState.SetBounds(16, 30, 394, 40)
$gSim.Controls.Add($lSimState)

$bSimOn = New-Object System.Windows.Forms.Button
$bSimOn.Text = '开启自动息屏'
$bSimOn.Font = $fontBtn
$bSimOn.SetBounds(16, 78, 394, 46)
$bSimOn.FlatStyle = 'System'
$bSimOn.Tag = 'simon'
$gSim.Controls.Add($bSimOn)

$dSimOn = New-Object System.Windows.Forms.Label
$dSimOn.Text = '接电并空闲 15 秒后检测负载；空闲 30 秒后放宽限制。仅临时缩短显示超时。'
$dSimOn.Font = $fontDesc
$dSimOn.ForeColor = [System.Drawing.Color]::DimGray
$dSimOn.SetBounds(20, 128, 386, 34)
$gSim.Controls.Add($dSimOn)

$bSimOff = New-Object System.Windows.Forms.Button
$bSimOff.Text = '停止自动息屏'
$bSimOff.Font = $fontBtn
$bSimOff.SetBounds(16, 170, 394, 46)
$bSimOff.FlatStyle = 'System'
$bSimOff.Tag = 'simoff'
$gSim.Controls.Add($bSimOff)

$dSimOff = New-Object System.Windows.Forms.Label
$dSimOff.Text = '取消登录启动并停止自动息屏。Windows 原有的显示超时仍然有效。'
$dSimOff.Font = $fontDesc
$dSimOff.ForeColor = [System.Drawing.Color]::DimGray
$dSimOff.SetBounds(20, 220, 386, 34)
$gSim.Controls.Add($dSimOff)

$hSim = New-Object System.Windows.Forms.Label
$hSim.Text = '此模式不会主动调用睡眠或休眠。合盖、手动睡眠和低电量保护仍由系统决定。'
$hSim.Font = $fontHint
$hSim.ForeColor = [System.Drawing.Color]::Silver
$hSim.SetBounds(20, 300, 386, 80)
$gSim.Controls.Add($hSim)

# ---- 右栏：超级静音模式 ----
$gFan = New-Object System.Windows.Forms.GroupBox
$gFan.Text = '超级静音模式'
$gFan.Font = $fontBold
$gFan.SetBounds(458, 12, 426, 402)
$form.Controls.Add($gFan)

$lFanState = New-Object System.Windows.Forms.Label
$lFanState.Text = $fanStatusText
$lFanState.Font = $fontDesc
$lFanState.ForeColor = [System.Drawing.Color]::SteelBlue
$lFanState.SetBounds(16, 30, 394, 40)
$gFan.Controls.Add($lFanState)

$bQuiet = New-Object System.Windows.Forms.Button
$bQuiet.Text = '超级静音模式'
$bQuiet.Font = $fontBtn
$bQuiet.SetBounds(16, 78, 394, 46)
$bQuiet.FlatStyle = 'System'
$bQuiet.Tag = 'quiet'
$gFan.Controls.Add($bQuiet)

$dQuiet = New-Object System.Windows.Forms.Label
$dQuiet.Text = '靠“少发热”换安静：CPU 最低状态 5% · 最高 70%，控制台切到均衡模式。NVIDIA 覆盖层保留。'
$dQuiet.Font = $fontDesc
$dQuiet.ForeColor = [System.Drawing.Color]::DimGray
$dQuiet.SetBounds(20, 128, 386, 34)
$gFan.Controls.Add($dQuiet)

$bRestore = New-Object System.Windows.Forms.Button
$bRestore.Text = '恢复正常'
$bRestore.Font = $fontBtn
$bRestore.SetBounds(16, 170, 394, 46)
$bRestore.FlatStyle = 'System'
$bRestore.Tag = 'restore'
$gFan.Controls.Add($bRestore)

$dRestore = New-Object System.Windows.Forms.Label
$dRestore.Text = '接电恢复 80%–100%，电池恢复 5%–100%，控制台恢复记录的模式。'
$dRestore.Font = $fontDesc
$dRestore.ForeColor = [System.Drawing.Color]::DimGray
$dRestore.SetBounds(20, 220, 386, 34)
$gFan.Controls.Add($dRestore)

$hFan = New-Object System.Windows.Forms.Label
$hFan.Text = '仅适用于已按说明配置的 Uniwill 控制台。切换可能重启厂商服务，温控任务需另行安装。'
$hFan.Font = $fontHint
$hFan.ForeColor = [System.Drawing.Color]::Silver
$hFan.SetBounds(20, 300, 386, 80)
$gFan.Controls.Add($hFan)

$buttons = @($bSimOn, $bSimOff, $bQuiet, $bRestore)
if (!$paired) {
    $form.Controls.Remove($gFan)
    $form.ClientSize = [Drawing.Size]::new(458,430)
    $buttons = @($bSimOn,$bSimOff)
}
$state = [pscustomobject]@{ Action = $null; SimTarget = $null }
foreach ($b in $buttons) {
    $b.Add_Click({
        $state.Action = $this.Tag
        $form.Close()
    }.GetNewClosure())
}

# ---------------- 自测模式（不显示窗口，避免弹窗打断） ----------------
if ($Test -or $SimulateClick -ge 0) {
    if ($SimulateClick -ge 0 -and $SimulateClick -lt $buttons.Count) { $state.Action = $buttons[$SimulateClick].Tag }
    Write-Output ('PANEL_OK buttons=' + $buttons.Count)
    foreach ($b in $buttons) { Write-Output ('  ' + $b.Tag + '  ' + $b.Text) }
    Write-Output ('action=' + $state.Action)
    Write-Output ('simState=' + $(if (Get-SimEnabled) { 'on' } else { 'off' }))
    Write-Output ('fanStatus=' + $fanStatusText)
    # 版式自检：每个控件都在父容器范围内（不弹窗）
    $bad = 0
    foreach ($g in $form.Controls) {
        foreach ($c in $g.Controls) {
            $r = $c.Bounds
            if (($r.X + $r.Width) -gt $g.ClientSize.Width -or ($r.Y + $r.Height) -gt $g.ClientSize.Height -or $r.X -lt 0 -or $r.Y -lt 0) {
                Write-Output ('  OVERFLOW ' + $c.GetType().Name + ' in ' + $g.Text)
                $bad++
            }
        }
    }
    foreach ($g in $form.Controls) {
        $r = $g.Bounds
        if (($r.X + $r.Width) -gt $form.ClientSize.Width -or ($r.Y + $r.Height) -gt $form.ClientSize.Height) {
            Write-Output ('  OVERFLOW ' + $g.Text + ' in form')
            $bad++
        }
    }
    Write-Output ('layout_bad=' + $bad)
    exit 0
}

$script:fixTarget = $form
$script:fixTimer.Start()
if ($AutoAction) {
    $state.Action = $AutoAction
} else {
    $form.ShowDialog() | Out-Null
}

if (-not $state.Action) { exit 0 }

# ---------------- 执行 ----------------
if (!$paired -and $state.Action -in 'quiet','restore') { throw 'QuietCPU classic is unavailable' }
if ($state.Action -in 'quiet','restore' -and !(Test-Path -LiteralPath (Join-Path $fanRoot 'oem.opt-in'))) {
    [void][Windows.Forms.MessageBox]::Show('请先查看 QuietCPU Classic 的设备兼容性说明。','QuietCPU')
    exit 1
}
switch ($state.Action) {
    'simon'  { Set-ClassicState $true }
    'simoff' { Set-ClassicState $false }
    'quiet'   { Start-Process wscript.exe -Verb RunAs -ArgumentList ('"' + $fanLaunch + '" -Apply -Mode quiet') -Wait }
    'restore' { Start-Process wscript.exe -Verb RunAs -ArgumentList ('"' + $fanLaunch + '" -Apply -Mode restore') -Wait }
}

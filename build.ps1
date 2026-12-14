[CmdletBinding()]
param([switch]$Test, [string]$QuietSource)
$ErrorActionPreference = 'Stop'
$name = 'ScreenOnly'
$compiler = Join-Path $env:windir 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
if (-not (Test-Path -LiteralPath $compiler)) { $compiler = Join-Path $env:windir 'Microsoft.NET\Framework\v4.0.30319\csc.exe' }
$bin = Join-Path $PSScriptRoot 'bin'
New-Item -ItemType Directory -Path $bin -Force | Out-Null
$src = @(Get-ChildItem -Path "$PSScriptRoot\src\*.cs" -File | Sort-Object Name | ForEach-Object { $_.FullName })
$flags = @('/nologo','/optimize+','/codepage:65001','/warnaserror+','/r:System.Windows.Forms.dll','/r:System.Drawing.dll','/r:System.Management.dll')
$gui = @('/target:winexe',"/win32icon:$PSScriptRoot\app.ico","/win32manifest:$PSScriptRoot\app.manifest")
& $compiler @flags @gui "/out:$bin\$name.exe" @src
if ($LASTEXITCODE) { throw 'Build failed' }
if ($Test) {
    $testFiles = @(Get-ChildItem -Path "$PSScriptRoot\tests\*.cs" -File | ForEach-Object { $_.FullName })
    & $compiler @flags /target:exe /main:DeskQuiet.ScreenTests "/out:$bin\Tests.exe" @src @testFiles
    if ($LASTEXITCODE) { throw 'Test build failed' }
    & "$bin\Tests.exe"
    if ($LASTEXITCODE) { throw 'Tests failed' }
}
Write-Host "Built $bin\$name.exe"

if ($QuietSource) {
    $quiet = @(Get-ChildItem -Path "$QuietSource\src\*.cs" -File | Where-Object Name -ne 'App.cs' | ForEach-Object { $_.FullName })
    if (!$quiet.Count) { throw 'Expected the QuietCPU source directory.' }
    & $compiler @flags @gui /define:PAIRED "/out:$bin\DeskPanel.exe" @src @quiet
    if ($LASTEXITCODE) { throw 'Panel build failed' }
    Write-Host "Built $bin\DeskPanel.exe (keep ScreenOnly.exe beside this file)"
}

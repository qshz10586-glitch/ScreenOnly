[CmdletBinding()]
param()
# Optional build step. Windows PowerShell can use the inline fallback on its own.
$ErrorActionPreference='Stop'
$helper='PanelNative'
$compiler=Join-Path $env:windir 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
if (!(Test-Path -LiteralPath $compiler)) { $compiler=Join-Path $env:windir 'Microsoft.NET\Framework\v4.0.30319\csc.exe' }
$dir=Join-Path $PSScriptRoot 'fast'
[void][IO.Directory]::CreateDirectory($dir)
Get-ChildItem -LiteralPath $PSScriptRoot -File | Where-Object { $_.Extension -in '.ps1','.vbs','.cs','.md' -and $_.Name -ne 'build-fast.ps1' } |
    ForEach-Object { Copy-Item -LiteralPath $_.FullName -Destination $dir -Force }
& $compiler /nologo /target:library /warnaserror+ /optimize+ "/out:$dir\$helper.dll" "$PSScriptRoot\$helper.cs"
if ($LASTEXITCODE) { throw 'Could not compile native helper' }
$digest=(Get-FileHash -LiteralPath "$dir\$helper.dll").Hash
foreach ($file in (Get-ChildItem -LiteralPath $dir -Filter '*.ps1' -File)) {
    $code=[IO.File]::ReadAllText($file.FullName)
    $pattern="(?<=\`$hash -eq ')[0-9A-F]{64}(?=')"
    if ($code -match $pattern) {
        [IO.File]::WriteAllText($file.FullName,[regex]::Replace($code,$pattern,$digest),[Text.UTF8Encoding]::new($true))
    }
}
Write-Host "Ready: $dir"

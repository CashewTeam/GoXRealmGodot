param(
    [string]$ServerRoot = "$PSScriptRoot\..\..\VRMLanServer",
    [string]$JavaHome,
    [switch]$TestBridge
)

$ErrorActionPreference = 'Stop'
$builder = Join-Path $ServerRoot 'scripts\build-android.ps1'
if (-not (Test-Path -LiteralPath $builder -PathType Leaf) -or
    -not (Get-Command $builder).Parameters.ContainsKey('Quest')) {
    throw 'Use -ServerRoot to select a VRMLanServer checkout with Quest support.'
}

$aar = [IO.Path]::GetFullPath("$PSScriptRoot\..\.godot\quest\questbridge.aar")
& $builder -Quest -TestBridge:$TestBridge -JavaHome $JavaHome -CopyTo $aar

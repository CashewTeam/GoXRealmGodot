param(
    [string]$Godot = $env:GODOT,
    [string]$ServerRoot = "$PSScriptRoot\..\..\VRMLanServer"
)

$ErrorActionPreference = 'Stop'
if (!$Godot) { $Godot = 'godot.exe' }
$root = (Resolve-Path "$PSScriptRoot/..").Path
$out = "$root/dist/GoXRealm-Debug"
New-Item -ItemType Directory -Force "$out/bin" | Out-Null
go -C $ServerRoot build -trimpath -tags headless_bridge -o "$out/bin/vrm-bridge.exe" ./src/client/cmd/bridge
if ($LASTEXITCODE) { throw 'Bridge build failed' }
Copy-Item "$root/quest/android/public_servers.debug.json" -Destination $out -Force
& $Godot --headless --path $root --import
if ($LASTEXITCODE) { throw 'Godot import failed' }
& $Godot --headless --path $root --export-debug 'Windows Desktop' "$out/GoXRealm-Debug.exe"
if ($LASTEXITCODE) { throw 'Godot Debug export failed' }
Write-Host "Built $out/GoXRealm-Debug.exe"

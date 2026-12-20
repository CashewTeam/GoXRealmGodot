param(
    [string]$Godot = $env:GODOT,
    [string]$ServerRoot = "$PSScriptRoot\..\..\VRMLanServer"
)

$ErrorActionPreference = 'Stop'
if (!$Godot) { $Godot = 'godot.exe' }
$root = (Resolve-Path "$PSScriptRoot/..").Path
$out = "$root/dist/GoXRealm-Debug"
New-Item -ItemType Directory -Force -Path "$out/bin", "$root/.godot" | Out-Null
$legacyConfig = "$out/public_servers.debug.json"
if (Test-Path -LiteralPath $legacyConfig) {
    # Preserve any local edits outside the package during the first upgrade.
    $backup = "$root/.godot/public_servers.debug.$([guid]::NewGuid()).bak"
    Move-Item -LiteralPath $legacyConfig -Destination $backup
    Write-Host "Previous debug configuration backed up to $backup"
}
$overlay = "$root/.godot/debug-servers-overlay.json"
& "$PSScriptRoot/write-public-servers.ps1" -Destination $overlay -ServerRoot $ServerRoot -DebugServers
go -C $ServerRoot build -overlay $overlay -trimpath -tags headless_bridge -o "$out/bin/vrm-bridge.exe" ./src/client/cmd/bridge
if ($LASTEXITCODE) { throw 'Bridge build failed' }
& $Godot --headless --path $root --import
if ($LASTEXITCODE) { throw 'Godot import failed' }
& $Godot --headless --path $root --export-debug 'Windows Desktop' "$out/GoXRealm-Debug.exe"
if ($LASTEXITCODE) { throw 'Godot Debug export failed' }
Write-Host "Built $out/GoXRealm-Debug.exe"

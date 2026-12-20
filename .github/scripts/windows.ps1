param([string]$ServerRoot = '../server')

$ErrorActionPreference = 'Stop'
$package = Join-Path $env:RUNNER_TEMP 'VRMLanGodot'
New-Item -ItemType Directory -Path "$package/bin" -Force | Out-Null
$overlay = Join-Path $env:RUNNER_TEMP 'servers-overlay.json'
& "$PSScriptRoot/../../scripts/write-public-servers.ps1" -Destination $overlay -ServerRoot $ServerRoot
$env:CGO_ENABLED = '0'
go -C $ServerRoot build -overlay $overlay -trimpath -tags headless_bridge -o "$package/bin/vrm-bridge.exe" ./src/client/cmd/bridge
if ($LASTEXITCODE) { throw 'Bridge build failed' }
& $env:GODOT --headless --path . --import
if ($LASTEXITCODE) { throw 'Godot import failed' }
& $env:GODOT --headless --path . --script res://tests/test_builtin_demo_world.gd
if ($LASTEXITCODE) { throw 'World import test failed' }
& $env:GODOT --headless --path . --export-release 'Windows Desktop' "$package/VRMLanGodot.exe"
if ($LASTEXITCODE) { throw 'Godot export failed' }
if (Get-ChildItem $package -Recurse -Filter 'public_servers*.json') { throw 'Remove stale plaintext server lists before packaging.' }
foreach ($file in 'VRMLanGodot.exe', 'bin/vrm-bridge.exe', 'WebView2Loader.dll', 'goxrealm_webview.windows.release.x86_64.dll') {
    if (!(Test-Path "$package/$file" -PathType Leaf)) { throw "Missing $file" }
}
Compress-Archive -Path $package -DestinationPath "$env:OUTPUT/GoXRealm-Godot-$env:TAG-windows-amd64.zip"

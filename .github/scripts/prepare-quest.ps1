$ErrorActionPreference = 'Stop'
if (!$env:ANDROID_HOME) { $env:ANDROID_HOME = $env:ANDROID_SDK_ROOT }
$sdkmanager = "$env:ANDROID_HOME/cmdline-tools/latest/bin/sdkmanager.bat"
& $sdkmanager 'platforms;android-36' 'build-tools;36.1.0' 'ndk;28.2.13676358' 'ndk;29.0.14206865'
if ($LASTEXITCODE) { throw 'Android SDK setup failed' }
$env:ANDROID_NDK_HOME = "$env:ANDROID_HOME/ndk/28.2.13676358"

$mobile = go -C ../server list -m -f '{{.Version}}' golang.org/x/mobile
if ($LASTEXITCODE -or !$mobile) { throw 'Cannot resolve x/mobile version' }
go install "golang.org/x/mobile/cmd/gomobile@$mobile" "golang.org/x/mobile/cmd/gobind@$mobile"
if ($LASTEXITCODE) { throw 'Go mobile tools installation failed' }
& ./scripts/build-quest-bridge.ps1 -ServerRoot ../server -JavaHome $env:JAVA_HOME

# Change only the release preset in this disposable checkout.
$code = if ($env:VERSION_CODE) { $env:VERSION_CODE } else { [long]$env:GITHUB_RUN_NUMBER + 4 }
if ("$code" -notmatch '^[1-9][0-9]{0,9}$' -or [long]$code -gt 2100000000) { throw 'Invalid Quest version code' }
$preset = Get-Content export_presets.cfg -Raw
$version = $env:TAG -replace '^v', ''
$pattern = [regex]'(?m)^version/code=\d+\r?\nversion/name="[^"]*"'
if (!$pattern.IsMatch($preset)) { throw 'Missing Android version fields' }
$preset = $pattern.Replace($preset, "version/code=$code`nversion/name=`"$version`"", 1)
Set-Content export_presets.cfg -Value $preset -Encoding utf8NoBOM
Write-Output "Quest version $version ($code)"
& $env:GODOT --headless --path . --import
if ($LASTEXITCODE) { throw 'Godot import failed' }

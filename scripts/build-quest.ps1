param(
    [string]$Godot = $env:GODOT,
    [string]$ServerRoot = "$PSScriptRoot\..\..\VRMLanServer",
    [string]$JavaHome,
    [switch]$TestBridge,
    [switch]$SkipBridge,
    [switch]$Release
)

$ErrorActionPreference = 'Stop'
$root = (Resolve-Path "$PSScriptRoot\..").Path
$build = "$root\android\build"
$out = "$root\.godot\quest"
$buildType = if ($Release) { 'release' } else { 'debug' }
$presetName = if ($Release) { 'Meta Quest' } else { 'Meta Quest Debug' }
$expectedPackage = if ($Release) { 'com.cashewteam.goxrealm.quest' } else { 'com.cashewteam.goxrealm.quest.debug' }
$apk = if ($Release) { "$root\dist\GoXRealm-Quest-release.apk" } else { "$root\dist\GoXRealm-Quest.apk" }
$version = '4.8.stable'
if ($TestBridge -and $SkipBridge) { throw 'Choose either -TestBridge or -SkipBridge.' }
if (-not $Godot) { $Godot = 'godot.exe' }
if (Test-Path -LiteralPath $Godot -PathType Container) {
    $Godot = Join-Path $Godot 'Godot_v4.8-stable_win64_console.exe'
}
$editor = Get-Command $Godot -CommandType Application -ErrorAction SilentlyContinue
if (-not $editor) { throw 'Pass -Godot with the Godot 4.8 folder or console executable path.' }
$editorVersion = & $editor.Source --version | Select-Object -First 1
if (-not $editorVersion -or -not $editorVersion.StartsWith($version)) {
    throw "Expected Godot $version, got $editorVersion."
}

# Use the JDK configured for Android exports when the system Java is newer.
$settings = "$env:APPDATA\Godot\editor_settings-4.8.tres"
if (-not $JavaHome -and (Test-Path $settings)) {
    $javaPath = Select-String -Path $settings -Pattern '^export/android/java_sdk_path = "(.+)"'
    if ($javaPath) { $JavaHome = $javaPath.Matches[0].Groups[1].Value.Replace('\\', '\') }
}
if (-not $JavaHome) { $JavaHome = $env:JAVA_HOME }
if (-not (Test-Path "$JavaHome\bin\javac.exe")) { throw 'Set -JavaHome to an Android-compatible JDK 17.' }
if (-not $env:ANDROID_HOME) { $env:ANDROID_HOME = $env:ANDROID_SDK_ROOT }
if (-not $env:ANDROID_HOME) { throw 'Set ANDROID_HOME to the Android SDK directory.' }
$aapt = Get-ChildItem "$env:ANDROID_HOME\build-tools\*\aapt2.exe" -File |
    Sort-Object DirectoryName -Descending | Select-Object -First 1
if (-not $aapt) { throw 'Install Android SDK Build-Tools to check the Quest APK manifest.' }

Add-Type -AssemblyName System.IO.Compression.FileSystem
New-Item -ItemType Directory -Force -Path $out, "$root\dist" | Out-Null
# The Meta AAR registers its GDExtension before OpenXR initializes. Keep it
# in the Android build so the desktop editor and PCVR exports don't load it.
$vendorsZip = "$out\godotopenxrvendorsaddon-5.2.1.zip"
$vendorsHash = 'feeac18cae3274b007607ddd032bdf4aaf3f1f60cba13619b7d7e02019dee2f8'
if (-not (Test-Path $vendorsZip) -or (Get-FileHash $vendorsZip).Hash -ne $vendorsHash) {
    $url = 'https://github.com/GodotVR/godot_openxr_vendors/releases/download/5.2.1-stable/godotopenxrvendorsaddon.zip'
    & curl.exe --fail --silent --show-error --location --retry 2 $url --output $vendorsZip
    if ($LASTEXITCODE -ne 0 -or (Get-FileHash $vendorsZip).Hash -ne $vendorsHash) {
        throw 'Could not download or verify Godot OpenXR Vendors 5.2.1.'
    }
}
if (-not (Test-Path "$build\build.gradle")) {
    $template = "$env:APPDATA\Godot\export_templates\$version\android_source.zip"
    if (-not (Test-Path $template)) { throw "Install Godot export templates for $version." }
    New-Item -ItemType Directory -Force -Path $build | Out-Null
    [IO.Compression.ZipFile]::ExtractToDirectory($template, $build)
    [IO.File]::WriteAllText("$build\.gdignore", '')
    [IO.File]::WriteAllText("$root\android\.build_version", $version)
} elseif (-not (Test-Path "$root\android\.build_version") -or
          (Get-Content "$root\android\.build_version" -Raw).Trim() -ne $version) {
    throw "Reinstall the Android build template for Godot $version before exporting."
}

$oldJava = $env:JAVA_HOME
$oldPath = $env:PATH
$oldGradleOpts = $env:GRADLE_OPTS
try {
    $env:JAVA_HOME = $JavaHome
    $env:PATH = "$JavaHome\bin;$oldPath"
    if (-not $SkipBridge) {
        & "$PSScriptRoot\build-quest-bridge.ps1" -ServerRoot $ServerRoot -JavaHome $JavaHome -TestBridge:$TestBridge
    }
    if (-not (Test-Path "$out\questbridge.aar")) { throw 'Run without -SkipBridge to build questbridge.aar first.' }

    $plugin = "$build\src\standard\java\com\cashewteam\goxrealm"
    # The variant manifest has priority over Godot's generated manifest
    # and puts launcher and VR categories on the rendering activity.
    $variant = if ($Release) { "$build\src\standardRelease" } else { "$build\src\standardDebug" }
    $libs = "$build\libs\$buildType"
    New-Item -ItemType Directory -Force -Path $plugin, $variant, $libs | Out-Null
    $vendors = [IO.Compression.ZipFile]::OpenRead($vendorsZip)
    try {
        $meta = $vendors.GetEntry("asset/addons/godotopenxrvendors/.bin/android/$buildType/godotopenxr-meta-$buildType.aar")
        [IO.Compression.ZipFileExtensions]::ExtractToFile($meta, "$libs\godotopenxr-meta-$buildType.aar", $true)
    } finally {
        $vendors.Dispose()
    }
    Copy-Item "$out\questbridge.aar" -Destination $libs
    Copy-Item "$root\quest\android\QuestBridge.kt" -Destination $plugin
    Copy-Item "$root\quest\android\AndroidManifest.xml" -Destination "$build\src\standard"
    Copy-Item "$root\quest\android\QuestLauncher.xml" -Destination "$variant\AndroidManifest.xml"
    New-Item -ItemType Directory -Force -Path "$variant\assets" | Out-Null
    Copy-Item "$root\quest\android\GodotOpenXRVendors-LICENSE.txt" -Destination "$variant\assets"

    # Only the selected Android variant receives the packaged defaults.
    $serversPath = "$variant/assets/public_servers.json"
    $serversText = if ($Release) {
        if ($env:PUBLIC_SERVERS_JSON) { $env:PUBLIC_SERVERS_JSON } else { '[]' }
    } else {
        [IO.File]::ReadAllText("$root/quest/android/public_servers.debug.json")
    }
    Remove-Item Env:PUBLIC_SERVERS_JSON -ErrorAction SilentlyContinue
    try {
        if (!$serversText.TrimStart().StartsWith('[')) { throw 'Expected an array' }
        foreach ($entry in (ConvertFrom-Json -InputObject $serversText -ErrorAction Stop)) {
            $ip = $null
            if ($entry.ip -isnot [string]) { throw 'Invalid host' }
            $serverHost = $entry.ip.Trim().ToLowerInvariant()
            # Match the Go public server parser without performing DNS lookups.
            $isDomain = $serverHost.Length -le 253 -and
                $serverHost -cmatch '^(?:[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?[.])+[a-z](?:[a-z0-9-]{0,61}[a-z0-9])?$'
            $isIp = [Net.IPAddress]::TryParse($serverHost, [ref]$ip) -and
                ($serverHost -ceq $ip.ToString() -or $serverHost -cmatch '^[0-9a-f:.]*:[0-9a-f:.]*$')
            if ((!$isIp -and !$isDomain) -or
                $entry.port -isnot [long] -or $entry.port -lt 1 -or $entry.port -gt 65535 -or
                $entry.password -isnot [string] -or ($null -ne $entry.name -and $entry.name -isnot [string])) {
                throw 'Invalid entry'
            }
        }
    } catch {
        throw 'Invalid public server configuration. Expected an array with ip, numeric port and string password.'
    }
    [IO.File]::WriteAllText($serversPath, $serversText, [Text.UTF8Encoding]::new($false))

    # Ensure androidx.webkit is present for QuestBridge WebView desktop Client Hints & document-start JS.
    $gradleFile = "$build\build.gradle"
    $gradleContent = [IO.File]::ReadAllText($gradleFile)
    if ($gradleContent -notmatch 'androidx\.webkit:webkit:') {
        $needle = 'implementation "androidx.documentfile:documentfile:$versions.documentfileVersion"'
        $replacement = "$needle`n    implementation `"androidx.webkit:webkit:1.12.1`""
        if ($gradleContent.Contains($needle)) {
            [IO.File]::WriteAllText($gradleFile, $gradleContent.Replace($needle, $replacement))
        }
    }

    $candidate = "$out\GoXRealm-$([guid]::NewGuid().ToString('N')).apk"
    if ($Release) {
        # A persistent daemon can keep the Godot console pipe open on Windows.
        $env:GRADLE_OPTS = "$oldGradleOpts -Dorg.gradle.daemon=false"
        $exportRelease = {
            if (-not $env:GODOT_ANDROID_KEYSTORE_RELEASE_PATH -or
                -not $env:GODOT_ANDROID_KEYSTORE_RELEASE_USER -or
                -not $env:GODOT_ANDROID_KEYSTORE_RELEASE_PASSWORD) {
                throw 'Set the Godot Android release signing variables or configure Invoke-AndroidReleaseBuild.'
            }
            # Filter Gradle diagnostics before they reach the build log.
            & $editor.Source --headless --path $root --export-release $presetName $candidate 2>&1 |
                ForEach-Object { ([string]$_).Replace($env:GODOT_ANDROID_KEYSTORE_RELEASE_PASSWORD, '[redacted]') }
            if ($LASTEXITCODE -ne 0) { throw 'Godot Android release export failed.' }
        }
        if (-not $env:GODOT_ANDROID_KEYSTORE_RELEASE_PASSWORD -and (Get-Command Invoke-AndroidReleaseBuild -ErrorAction SilentlyContinue)) {
            Invoke-AndroidReleaseBuild $exportRelease
        } else {
            & $exportRelease
        }
        & "$($aapt.DirectoryName)\apksigner.bat" verify --print-certs $candidate
        if ($LASTEXITCODE -ne 0) { throw 'Release APK signature verification failed.' }
    } else {
        # Debug exports don't use the release keystore; partial release env vars make Godot reject the preset.
        $oldReleaseKeystorePath = $env:GODOT_ANDROID_KEYSTORE_RELEASE_PATH
        $oldReleaseKeystoreUser = $env:GODOT_ANDROID_KEYSTORE_RELEASE_USER
        $oldReleaseKeystorePass = $env:GODOT_ANDROID_KEYSTORE_RELEASE_PASSWORD
        try {
            Remove-Item Env:GODOT_ANDROID_KEYSTORE_RELEASE_PATH -ErrorAction SilentlyContinue
            Remove-Item Env:GODOT_ANDROID_KEYSTORE_RELEASE_USER -ErrorAction SilentlyContinue
            Remove-Item Env:GODOT_ANDROID_KEYSTORE_RELEASE_PASSWORD -ErrorAction SilentlyContinue
            & $editor.Source --headless --path $root --export-debug $presetName $candidate
            if ($LASTEXITCODE -ne 0) { throw 'Godot Android debug export failed.' }
        } finally {
            if ($null -ne $oldReleaseKeystorePath) { $env:GODOT_ANDROID_KEYSTORE_RELEASE_PATH = $oldReleaseKeystorePath }
            if ($null -ne $oldReleaseKeystoreUser) { $env:GODOT_ANDROID_KEYSTORE_RELEASE_USER = $oldReleaseKeystoreUser }
            if ($null -ne $oldReleaseKeystorePass) { $env:GODOT_ANDROID_KEYSTORE_RELEASE_PASSWORD = $oldReleaseKeystorePass }
        }
    }
    # Explicit adb launches can succeed even when the launcher entry is missing.
    $badging = & $aapt.FullName dump badging $candidate
    if ($LASTEXITCODE -ne 0) {
        throw 'Failed to inspect Quest APK manifest with aapt2.'
    }
    if ($Release -and $badging -match '^application-debuggable') {
        throw 'Release APK must not be debuggable.'
    }
    if (-not ($badging -match "^package: name='$([regex]::Escape($expectedPackage))'")) {
        throw "Unexpected Quest APK package name. Expected $expectedPackage."
    }
    if (-not ($badging -match "^launchable-activity: name='com\.godot\.game\.GodotApp'")) {
        throw 'Quest APK must launch the GodotApp activity directly. Check the merged Android manifest.'
    }
    if (-not ($badging -match 'com\.oculus\.feature\.PASSTHROUGH')) {
        throw 'Quest passthrough feature missing from Android manifest.'
    }
    $zip = [IO.Compression.ZipFile]::OpenRead($candidate)
    try {
        foreach ($file in @('assets/public_servers.json', 'lib/arm64-v8a/libgojni.so', 'lib/arm64-v8a/libgodot_android.so',
                           'lib/arm64-v8a/libgodotopenxrvendors.so', 'assets/addons/godotopenxrvendors/plugin.gdextension',
                           'lib/arm64-v8a/libopenxr_loader.so', 'assets/src/net/AndroidAarTransport.gdc',
                           'assets/openxr_action_map.tres.remap', 'assets/assets/vrm/AvatarSample_A.vrm',
                           'assets/assets/vrm/AvatarSample_C.vrm')) {
            if (-not $zip.GetEntry($file)) { throw "Missing Quest APK entry: $file" }
        }
    } finally {
        $zip.Dispose()
    }
    Move-Item -LiteralPath $candidate -Destination $apk -Force
    Write-Host "Built $apk"
} finally {
    if ($serversPath) { Remove-Item -LiteralPath $serversPath -Force -ErrorAction SilentlyContinue }
    $env:GRADLE_OPTS = $oldGradleOpts
    $env:JAVA_HOME = $oldJava
    $env:PATH = $oldPath
}

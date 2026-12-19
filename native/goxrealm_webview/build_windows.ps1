param(
    [ValidateSet("Release", "Debug", "Both")]
    [string]$Config = "Both",
    [string]$CmakeExe = "",
    [string]$NinjaExe = "",
    [string]$MingwBin = "C:\msys64\ucrt64\bin"
)

$ErrorActionPreference = "Stop"

$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$addonBinDir = [IO.Path]::GetFullPath((Join-Path $scriptDir "..\..\addons\goxrealm_webview\bin"))
New-Item -ItemType Directory -Force -Path $addonBinDir | Out-Null

# Locate CMake
if (-not $CmakeExe) {
    $cmd = Get-Command cmake -ErrorAction SilentlyContinue
    if ($cmd) {
        $CmakeExe = $cmd.Source
    } else {
        $candidates = @(
            "E:\AndroidSDK\cmake\3.31.6\bin\cmake.exe",
            "E:\AndroidSDK\cmake\4.1.2\bin\cmake.exe",
            "C:\Program Files\CMake\bin\cmake.exe"
        )
        foreach ($c in $candidates) {
            if (Test-Path $c) { $CmakeExe = $c; break }
        }
    }
}
if (-not $CmakeExe -or -not (Test-Path $CmakeExe)) {
    throw "CMake not found. Pass -CmakeExe <path-to-cmake.exe>."
}

# Locate Ninja (optional, used with MinGW UCRT64)
if (-not $NinjaExe) {
    $ninjaCand = Join-Path (Split-Path -Parent $CmakeExe) "ninja.exe"
    if (Test-Path $ninjaCand) { $NinjaExe = $ninjaCand }
}

$useMsvc = $false
$gxx = Join-Path $MingwBin "g++.exe"
if (-not (Test-Path $gxx)) {
    $useMsvc = $true
}

$configs = if ($Config -eq "Both") { @("Release", "Debug") } else { @($Config) }

foreach ($cfg in $configs) {
    $cfgLower = $cfg.ToLowerInvariant()
    $buildDir = Join-Path $scriptDir "build\win64-$cfgLower"
    New-Item -ItemType Directory -Force -Path $buildDir | Out-Null

    if (-not $useMsvc) {
        $oldPath = $env:PATH
        $env:PATH = "$MingwBin;$env:PATH"
        try {
            $genArgs = @("-S", $scriptDir, "-B", $buildDir, "-DCMAKE_BUILD_TYPE=$cfg", "-DCMAKE_CXX_COMPILER=$gxx")
            if ($NinjaExe -and (Test-Path $NinjaExe)) {
                $genArgs += @("-G", "Ninja", "-DCMAKE_MAKE_PROGRAM=$NinjaExe")
            } else {
                $genArgs += @("-G", "MinGW Makefiles")
            }
            & $CmakeExe @genArgs
            if ($LASTEXITCODE -ne 0) { throw "CMake configure failed for $cfg" }
            & $CmakeExe --build $buildDir --parallel
            if ($LASTEXITCODE -ne 0) { throw "CMake build failed for $cfg" }
        } finally {
            $env:PATH = $oldPath
        }
        $builtDll = Join-Path $buildDir "goxrealm_webview.dll"
    } else {
        & $CmakeExe -S $scriptDir -B $buildDir -A x64
        if ($LASTEXITCODE -ne 0) { throw "CMake configure (MSVC) failed for $cfg" }
        & $CmakeExe --build $buildDir --config $cfg --parallel
        if ($LASTEXITCODE -ne 0) { throw "CMake build (MSVC) failed for $cfg" }
        $builtDll = Join-Path $buildDir "$cfg\goxrealm_webview.dll"
    }

    if (-not (Test-Path $builtDll)) {
        throw "Expected built DLL not found: $builtDll"
    }

    $destDll = Join-Path $addonBinDir "goxrealm_webview.windows.$cfgLower.x86_64.dll"
    Copy-Item $builtDll $destDll -Force
    Write-Host "Deployed: $destDll"
}

$loaderSrc = Join-Path $scriptDir "third_party\webview2\x64\WebView2Loader.dll"
if (Test-Path $loaderSrc) {
    $loaderDst = Join-Path $addonBinDir "WebView2Loader.dll"
    Copy-Item $loaderSrc $loaderDst -Force
    Write-Host "Deployed: $loaderDst"
}

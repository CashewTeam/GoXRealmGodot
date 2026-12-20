$ErrorActionPreference = 'Stop'
$tempDir = New-Item -ItemType Directory -Path (Join-Path $env:RUNNER_TEMP ([guid]::NewGuid().ToString()))
$source = Join-Path $tempDir 'source.jks'
$env:GODOT_ANDROID_KEYSTORE_RELEASE_PATH = Join-Path $tempDir 'release.jks'
try {
    [IO.File]::WriteAllBytes($source, [Convert]::FromBase64String($env:SIGN_KEYSTORE_BASE64))
    Remove-Item Env:SIGN_KEYSTORE_BASE64

    # Godot accepts one password. Copy only the selected entry into a temporary
    # JKS with matching passwords, preserving the original key and certificate.
    & "$env:JAVA_HOME/bin/keytool.exe" -importkeystore -noprompt `
        -srckeystore $source -srcalias $env:KEY_ALIAS `
        -srcstorepass:env KEYSTORE_PASSWORD -srckeypass:env KEY_PASSWORD `
        -destkeystore $env:GODOT_ANDROID_KEYSTORE_RELEASE_PATH -deststoretype JKS `
        -deststorepass:env KEYSTORE_PASSWORD -destkeypass:env KEYSTORE_PASSWORD
    if ($LASTEXITCODE) { throw 'Unable to import the Quest signing key' }
    Remove-Item -LiteralPath $source
    $env:GODOT_ANDROID_KEYSTORE_RELEASE_USER = $env:KEY_ALIAS
    $env:GODOT_ANDROID_KEYSTORE_RELEASE_PASSWORD = $env:KEYSTORE_PASSWORD
    Remove-Item Env:KEY_PASSWORD, Env:KEYSTORE_PASSWORD, Env:KEY_ALIAS

    ./scripts/build-quest.ps1 -Godot $env:GODOT -JavaHome $env:JAVA_HOME -SkipBridge -Release
    Copy-Item dist/GoXRealm-Quest-release.apk "$env:OUTPUT/GoXRealm-$env:TAG-quest-arm64.apk"
} finally {
    Remove-Item Env:GODOT_ANDROID_KEYSTORE_RELEASE_PASSWORD -ErrorAction SilentlyContinue
    Remove-Item -LiteralPath $tempDir.FullName -Recurse -Force
}

[CmdletBinding()]
param(
    [ValidateSet('Both', 'Windows', 'Android')]
    [string]$Target = 'Both',
    [switch]$Install,
    [string]$Device
)

# Reuses the Flutter, Android SDK and Gradle caches already in W:\Form365\.tooling.
$ErrorActionPreference = 'Stop'
$tooling = 'W:\Form365\.tooling'
$flutter = Join-Path $tooling 'flutter\bin\flutter.bat'
$adb = Join-Path $tooling 'android-sdk\platform-tools\adb.exe'
$env:PUB_CACHE = Join-Path $tooling 'pub-cache'
$env:GRADLE_USER_HOME = Join-Path $tooling 'gradle'
$adbTarget = @()
if ($Device) { $adbTarget = @('-s', $Device) }

Push-Location $PSScriptRoot
try {
    if ($Target -ne 'Android') {
        if (Get-Process rig_monitor -ErrorAction SilentlyContinue) {
            throw 'Close Rig Monitor on Windows before rebuilding it.'
        }
        & $flutter --suppress-analytics build windows --release --no-pub
        if ($LASTEXITCODE -ne 0) { throw 'Windows build failed.' }
    }
    if ($Target -ne 'Windows') {
        & $flutter --suppress-analytics build apk --release --no-pub
        if ($LASTEXITCODE -ne 0) { throw 'Android build failed.' }
        if ($Install) {
            & $adb @adbTarget install -r 'build\app\outputs\flutter-apk\app-release.apk'
            if ($LASTEXITCODE -ne 0) { throw 'Install failed.' }
        }
    }
} finally {
    Pop-Location
}

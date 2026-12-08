# Builds a release Android APK for PESO JobKonek that talks to the same backend
# as the web app.
#
# Output: build\app\outputs\flutter-apk\app-release.apk
#
# Examples:
#   # Deployed backend (default, recommended)
#   .\scripts\build_peso_mobile_apk.ps1
#
#   # Custom/production API origin (must be HTTPS for release)
#   .\scripts\build_peso_mobile_apk.ps1 -BackendUrl https://your-api.example.com
#
# NOTE: android\app\build.gradle.kts currently signs release builds with the
# debug key so installs work for testing. Create a real keystore before
# publishing to the Play Store.
param(
    [string]$BackendUrl = 'https://peso-jobkonek.vercel.app',
    [string]$WorkspaceUrl = ''
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

$scriptRoot = [System.IO.Path]::GetFullPath($PSScriptRoot)
$projectRoot = [System.IO.Path]::GetFullPath((Split-Path -Parent $scriptRoot))

if (-not (Get-Command flutter -ErrorAction SilentlyContinue)) {
    throw 'Flutter was not found on PATH. Install Flutter and ensure it is available in the user PATH.'
}

$BackendUrl = $BackendUrl.Trim().TrimEnd('/')
if ([string]::IsNullOrWhiteSpace($WorkspaceUrl)) {
    $WorkspaceUrl = "$BackendUrl/nsrp/"
}
$WorkspaceUrl = $WorkspaceUrl.Trim()

$api = [uri]$BackendUrl
$workspace = [uri]$WorkspaceUrl
if ($api.Scheme -notin @('http', 'https') -or [string]::IsNullOrWhiteSpace($api.Host)) {
    throw "Invalid -BackendUrl '$BackendUrl'."
}
if ($workspace.Scheme -notin @('http', 'https') -or [string]::IsNullOrWhiteSpace($workspace.Host)) {
    throw "Invalid -WorkspaceUrl '$WorkspaceUrl'."
}
if ($api.Scheme -ne 'https') {
    throw "Release builds must use an HTTPS backend (Android blocks cleartext). Got '$BackendUrl'."
}

$flutterArgs = @(
    'build', 'apk', '--release',
    "--dart-define=PESO_API_BASE_URL=$BackendUrl",
    "--dart-define=PESO_NSRP_WORKSPACE_URL=$WorkspaceUrl"
)

Write-Host "PESO API backend : $BackendUrl"
Write-Host "NSRP workspace   : $WorkspaceUrl"
Write-Host ''
Write-Host ("flutter " + ($flutterArgs -join ' '))
Write-Host ''

Push-Location $projectRoot
try {
    & flutter @flutterArgs
    if ($LASTEXITCODE -ne 0) {
        throw "flutter build apk failed with exit code $LASTEXITCODE."
    }
    $apk = Join-Path $projectRoot 'build\app\outputs\flutter-apk\app-release.apk'
    if (Test-Path -LiteralPath $apk -PathType Leaf) {
        $sizeMb = [math]::Round((Get-Item -LiteralPath $apk).Length / 1MB, 1)
        Write-Host ''
        Write-Host "Built APK: $apk ($sizeMb MB)"
        # The landing-page QR downloads JobKonek.apk from the newest GitHub
        # release of athaliakrys-hub/peso-app, so upload this copy there.
        $named = Join-Path $projectRoot 'build\app\outputs\flutter-apk\JobKonek.apk'
        Copy-Item -LiteralPath $apk -Destination $named -Force
        Write-Host "Upload to the GitHub release (keep this exact name): $named"
    }
} finally {
    Pop-Location
}

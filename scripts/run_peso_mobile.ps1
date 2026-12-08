# Runs the PESO JobKonek Flutter app on an Android phone or emulator while
# pointing at the same backend the web app uses.
#
# The mobile app is the same Flutter codebase as the website, so there is no
# separate backend to run. Two build-time values tell the app where that shared
# backend lives:
#   PESO_API_BASE_URL          - the REST API (jobs, profile, auth)
#   PESO_NSRP_WORKSPACE_URL    - the React resume/NSRP workspace in the WebView
#
# Examples:
#   # Deployed backend (default, recommended - uses HTTPS so no cleartext issue)
#   .\scripts\run_peso_mobile.ps1
#   .\scripts\run_peso_mobile.ps1 -Device emulator-5554
#
#   # Android emulator with a local backend + local Vite workspace
#   .\scripts\run_peso_mobile.ps1 -Target emulator
#
#   # Physical phone on the same Wi-Fi as your PC (replace with your LAN IP)
#   .\scripts\run_peso_mobile.ps1 -Target lan -BackendUrl http://192.168.1.10:3000 -WorkspaceUrl http://192.168.1.10:5173/
param(
    [string]$Device = '',
    [ValidateSet('deployed', 'emulator', 'lan')]
    [string]$Target = 'deployed',
    [string]$BackendUrl = '',
    [string]$WorkspaceUrl = ''
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

$scriptRoot = [System.IO.Path]::GetFullPath($PSScriptRoot)
$projectRoot = [System.IO.Path]::GetFullPath((Split-Path -Parent $scriptRoot))

if (-not (Get-Command flutter -ErrorAction SilentlyContinue)) {
    throw 'Flutter was not found on PATH. Install Flutter and ensure it is available in the user PATH.'
}

# Resolve the shared backend URL for the selected target.
if ([string]::IsNullOrWhiteSpace($BackendUrl)) {
    $BackendUrl = switch ($Target) {
        'emulator' { 'http://10.0.2.2:3000' }
        'lan' { throw 'For -Target lan, pass -BackendUrl http://<YOUR-PC-LAN-IP>:3000.' }
        default { 'https://peso-jobkonek.vercel.app' }
    }
}
$BackendUrl = $BackendUrl.Trim().TrimEnd('/')

# Resolve the embedded React workspace URL. Native builds default to
# localhost:5173, which never works on a device, so it must be supplied.
if ([string]::IsNullOrWhiteSpace($WorkspaceUrl)) {
    $WorkspaceUrl = switch ($Target) {
        'emulator' { 'http://10.0.2.2:5173/' }
        'lan' {
            $backend = [uri]$BackendUrl
            "http://$($backend.Host):5173/"
        }
        default { "$BackendUrl/nsrp/" }
    }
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

if ($api.Scheme -eq 'http' -and $Target -eq 'deployed') {
    Write-Warning "Backend '$BackendUrl' uses HTTP. Android release builds block cleartext; debug builds allow it. Prefer HTTPS for a deployed backend."
}

$flutterArgs = @('run')
if (-not [string]::IsNullOrWhiteSpace($Device)) {
    $flutterArgs += @('-d', $Device)
}
$flutterArgs += @(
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
        throw "flutter run failed with exit code $LASTEXITCODE."
    }
} finally {
    Pop-Location
}

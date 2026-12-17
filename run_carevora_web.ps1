param(
    [int]$Port = 52357,
    [switch]$Rebuild,
    [switch]$NoBrowser
)

$ErrorActionPreference = "Stop"
$RepoRoot = Split-Path -Parent $MyInvocation.MyCommand.Path
Set-Location $RepoRoot

$BuildDir = Join-Path $RepoRoot "build\web"
if ($Rebuild -or -not (Test-Path (Join-Path $BuildDir "index.html"))) {
    Write-Host "[CAREVORA Web] Building release web bundle (low-memory, no debug JIT VM)..." -ForegroundColor Cyan
    flutter build web --no-pub
    if ($LASTEXITCODE -ne 0) {
        throw "flutter build web failed with exit code $LASTEXITCODE"
    }
}

$Py = Join-Path $RepoRoot "carevora-ai-service\experimental_phase_v3_5\.venv\Scripts\python.exe"
if (-not (Test-Path $Py)) {
    $Py = "python"
}

$Url = "http://localhost:$Port"
Write-Host "[CAREVORA Web] Serving $BuildDir on $Url (Press Ctrl+C to stop)..." -ForegroundColor Green
if (-not $NoBrowser) {
    Start-Process "chrome.exe" $Url
}
& $Py -m http.server $Port --bind 127.0.0.1 --directory $BuildDir

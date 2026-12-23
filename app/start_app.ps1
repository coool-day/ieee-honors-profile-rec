$ErrorActionPreference = 'Stop'
Push-Location -LiteralPath $PSScriptRoot
$activated = $false
try {
    $python = Join-Path $PSScriptRoot '.venv\Scripts\python.exe'
    if (-not (Test-Path -LiteralPath $python)) {
        python -m venv .venv
        if ($LASTEXITCODE -ne 0) { throw 'Python venv creation failed.' }
        & $python -m pip install -r requirements.txt
        if ($LASTEXITCODE -ne 0) { throw 'Dependency installation failed.' }
    }
    if (-not (Test-Path -LiteralPath 'frontend\dist\index.html')) {
        Push-Location -LiteralPath 'frontend'
        try {
            npm.cmd ci --no-audit --no-fund --maxsockets=4
            if ($LASTEXITCODE -ne 0) { throw 'npm ci failed.' }
            npm.cmd run build
            if ($LASTEXITCODE -ne 0) { throw 'Frontend build failed.' }
        } finally {
            Pop-Location
        }
    }
    . .\.venv\Scripts\Activate.ps1
    $activated = $true
    Write-Host 'IEEE Honors Class | http://127.0.0.1:8000 | Ctrl+C to stop' -ForegroundColor Cyan
    & $python -m uvicorn backend.main:app --host 127.0.0.1 --port 8000 --workers 1
} finally {
    if ($activated) { deactivate }
    Pop-Location
}


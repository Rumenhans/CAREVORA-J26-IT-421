# Controlled CAREVORA YuNet Pilot Service Launcher
# Launches an isolated AI service instance with YuNet enabled for the pilot
# while preserving DEFAULT_FACE_DETECTOR='haar' in code for immediate rollback.
$ErrorActionPreference = "Stop"

$env:OPENBLAS_NUM_THREADS = "1"
$env:OMP_NUM_THREADS = "1"
$env:CAREVORA_FACE_DETECTOR = "yunet"
$env:CAREVORA_STRICT_CONSENT = "true"

Write-Host "Starting CAREVORA AI Service in Controlled YuNet Pilot Mode (Strict Consent = true)..."
Set-Location $PSScriptRoot
C:\Users\HP\AppData\Local\Programs\Python\Python313\python.exe -m uvicorn main:app --host 127.0.0.1 --port 8000

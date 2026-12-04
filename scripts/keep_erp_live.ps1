<#
.SYNOPSIS
Keeps StoryZenic Digital ERP running continuously on http://localhost:5050 under Windows + WSL2 Docker.
#>
param(
    [string]$Distro = "Ubuntu",
    [string]$ErpPath = "/mnt/c/Users/ADMIN/.gemini/antigravity/scratch/storyzenic-erp"
)

Write-Host "[StoryZenic ERP] Starting Docker Compose services ($Distro)..." -ForegroundColor Yellow
wsl -d $Distro -u root -- bash -c "cd '$ErpPath' && docker compose up -d && while true; do curl -fsS http://127.0.0.1:5050/healthz >/dev/null 2>&1 || docker compose up -d; sleep 25; done"

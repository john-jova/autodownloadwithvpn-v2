# Start-MonitoringServer-Background.ps1
# Starts the monitoring web server in the background (hidden window)
# This script is designed to be run by Task Scheduler

param(
    [int]$Port = 8080,
    [string]$LogPath = "C:\Logs\monitoring_server_$(Get-Date -Format 'yyyyMMdd').log"
)

# Get script directory
$scriptDir = $PSScriptRoot

# Path to the monitoring server script
$serverScript = Join-Path $scriptDir "Start-MonitoringServer.ps1"

# Check if server script exists
if (-not (Test-Path $serverScript)) {
    Write-Error "Monitoring server script not found: $serverScript"
    exit 1
}

# Log the startup
$timestamp = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
Add-Content -Path $LogPath -Value "$timestamp [INFO] Starting monitoring server on port $Port"

try {
    # Start the monitoring server in a hidden window
    $process = Start-Process -FilePath "powershell.exe" `
        -ArgumentList "-NoProfile", "-ExecutionPolicy", "Bypass", "-File", "`"$serverScript`"", "-Port", $Port `
        -WindowStyle Hidden `
        -PassThru

    Add-Content -Path $LogPath -Value "$timestamp [SUCCESS] Monitoring server started (PID: $($process.Id))"
    Write-Host "Monitoring server started successfully (PID: $($process.Id))" -ForegroundColor Green
    exit 0
}
catch {
    Add-Content -Path $LogPath -Value "$timestamp [ERROR] Failed to start monitoring server: $_"
    Write-Error "Failed to start monitoring server: $_"
    exit 1
}

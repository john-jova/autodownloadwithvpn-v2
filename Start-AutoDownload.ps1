# Start-AutoDownload.ps1
# Master startup script for automatic download system
# Starts both the monitoring web server and rsync transfer process
# Designed to be run by Windows Task Scheduler at 08:00 daily

param(
    # Override configuration file path
    [string]$ConfigFile = "",

    # Optional parameter overrides
    [int]$MonitoringPort = 0,
    [string]$SourceFile = "",
    [string]$CredentialFile = "",
    [string]$LogPath = ""
)

# Get script directory
$scriptDir = $PSScriptRoot

# Load Configuration
function Load-Configuration {
    param([string]$ConfigPath)

    if ([string]::IsNullOrEmpty($ConfigPath)) {
        $ConfigPath = Join-Path $scriptDir "config.json"
    }

    if (-not (Test-Path $ConfigPath)) {
        Write-Host "ERROR: Configuration file not found: $ConfigPath" -ForegroundColor Red
        Write-Host "See CONFIG_SETUP.md for setup instructions" -ForegroundColor Yellow
        throw "Configuration file not found"
    }

    try {
        return Get-Content $ConfigPath -Raw | ConvertFrom-Json
    }
    catch {
        Write-Host "ERROR: Failed to parse configuration file: $_" -ForegroundColor Red
        throw
    }
}

# Load config
$config = Load-Configuration -ConfigPath $ConfigFile

# Apply configuration with parameter overrides
if ($MonitoringPort -eq 0) { $MonitoringPort = $config.Monitoring.Port }
if ([string]::IsNullOrEmpty($SourceFile)) { $SourceFile = $config.Transfer.SourceFile }
if ([string]::IsNullOrEmpty($CredentialFile)) { $CredentialFile = $config.VPN.CredentialFile }
if ([string]::IsNullOrEmpty($LogPath)) {
    $LogPath = Join-Path $config.Paths.LogDirectory "autodownload_startup_$(Get-Date -Format 'yyyyMMdd').log"
}

# Create log directory if it doesn't exist
$logDir = Split-Path $LogPath -Parent
if (-not (Test-Path $logDir)) {
    New-Item -ItemType Directory -Path $logDir -Force | Out-Null
}

function Write-StartupLog {
    param([string]$Message, [string]$Level = "INFO")
    $timestamp = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
    $logMessage = "$timestamp [$Level] $Message"
    Write-Host $logMessage
    Add-Content -Path $LogPath -Value $logMessage -ErrorAction SilentlyContinue
}

Write-StartupLog "============================================" "INFO"
Write-StartupLog "Auto Download System - Starting..." "INFO"
Write-StartupLog "============================================" "INFO"
Write-StartupLog ""

# Check if credential file exists
if (-not (Test-Path $CredentialFile)) {
    Write-StartupLog "ERROR: Credential file not found: $CredentialFile" "ERROR"
    Write-StartupLog "Please create credentials first by running:" "ERROR"
    Write-StartupLog "  .\RsyncTransferWithVPN.ps1 -VPNPassword 'your_password' -SaveCredentials" "ERROR"
    Write-StartupLog ""
    Write-StartupLog "Startup FAILED - credentials required" "ERROR"
    exit 1
}

# Step 1: Start Monitoring Server
Write-StartupLog "Step 1: Starting Monitoring Web Server..." "INFO"
$monitoringScript = Join-Path $scriptDir "Start-MonitoringServer-Background.ps1"

if (-not (Test-Path $monitoringScript)) {
    Write-StartupLog "ERROR: Monitoring script not found: $monitoringScript" "ERROR"
    exit 1
}

try {
    & $monitoringScript -Port $MonitoringPort -LogPath $LogPath
    Start-Sleep -Seconds 2
    Write-StartupLog "  SUCCESS: Monitoring server started on http://localhost:$MonitoringPort" "SUCCESS"
}
catch {
    Write-StartupLog "  ERROR: Failed to start monitoring server: $_" "ERROR"
    Write-StartupLog "  Continuing with transfer script..." "WARNING"
}

Write-StartupLog ""

# Step 2: Start Rsync Transfer
Write-StartupLog "Step 2: Starting Rsync Transfer Process..." "INFO"
$transferScript = Join-Path $scriptDir "Start-RsyncTransfer-Background.ps1"

if (-not (Test-Path $transferScript)) {
    Write-StartupLog "ERROR: Transfer script not found: $transferScript" "ERROR"
    exit 1
}

try {
    & $transferScript -SourceFile $SourceFile -CredentialFile $CredentialFile -LogPath $LogPath
    Start-Sleep -Seconds 2
    Write-StartupLog "  SUCCESS: Rsync transfer started" "SUCCESS"
}
catch {
    Write-StartupLog "  ERROR: Failed to start transfer: $_" "ERROR"
    exit 1
}

Write-StartupLog ""
Write-StartupLog "============================================" "SUCCESS"
Write-StartupLog "Auto Download System - Started Successfully!" "SUCCESS"
Write-StartupLog "============================================" "SUCCESS"
Write-StartupLog ""
Write-StartupLog "Services running:" "INFO"
Write-StartupLog "  - Monitoring Dashboard: http://localhost:$MonitoringPort" "INFO"
Write-StartupLog "  - Rsync Transfer: Running (check dashboard for status)" "INFO"
Write-StartupLog ""
Write-StartupLog "View logs at: $LogPath" "INFO"
Write-StartupLog ""

exit 0

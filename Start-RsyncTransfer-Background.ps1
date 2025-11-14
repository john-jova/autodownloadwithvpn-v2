# Start-RsyncTransfer-Background.ps1
# Starts the rsync transfer script in the background
# This script is designed to be run by Task Scheduler
# It uses saved credentials from the credential file

param(
    [string]$SourceFile = "dbc_vm2D2025-09-25T220023_8C1E.vbk",
    [string]$CredentialFile = "C:\Scripts\rsync_credentials.xml",
    [string]$LogPath = "C:\Logs\rsync_transfer_startup_$(Get-Date -Format 'yyyyMMdd').log"
)

# Get script directory
$scriptDir = $PSScriptRoot

# Path to the rsync transfer script
$transferScript = Join-Path $scriptDir "RsyncTransferWithVPN.ps1"

# Check if transfer script exists
if (-not (Test-Path $transferScript)) {
    Write-Error "Rsync transfer script not found: $transferScript"
    exit 1
}

# Check if credential file exists
if (-not (Test-Path $CredentialFile)) {
    $timestamp = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
    Add-Content -Path $LogPath -Value "$timestamp [ERROR] Credential file not found: $CredentialFile"
    Write-Error "Credential file not found: $CredentialFile"
    Write-Error "Please create the credential file first by running:"
    Write-Error "  .\RsyncTransferWithVPN.ps1 -VPNPassword 'your_password' -SaveCredentials"
    exit 1
}

# Log the startup
$timestamp = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
Add-Content -Path $LogPath -Value "$timestamp [INFO] Starting rsync transfer for: $SourceFile"

try {
    # Start the transfer script in a new window (minimized)
    # We use -WindowStyle Minimized instead of Hidden so user can see it's running
    $process = Start-Process -FilePath "powershell.exe" `
        -ArgumentList "-NoProfile", "-ExecutionPolicy", "Bypass", "-File", "`"$transferScript`"", "-SourceFile", $SourceFile, "-UseCredentialFile", "`$true" `
        -WindowStyle Minimized `
        -PassThru

    Add-Content -Path $LogPath -Value "$timestamp [SUCCESS] Rsync transfer started (PID: $($process.Id))"
    Write-Host "Rsync transfer started successfully (PID: $($process.Id))" -ForegroundColor Green
    exit 0
}
catch {
    Add-Content -Path $LogPath -Value "$timestamp [ERROR] Failed to start rsync transfer: $_"
    Write-Error "Failed to start rsync transfer: $_"
    exit 1
}

# RsyncTransferWithVPN.ps1
# Rsync-based file transfer with VPN monitoring and scheduling
# Uses rsync daemon protocol (DeltaCopy/cwRsync) for stable transfers
# Provides TRUE block-level resume for large file transfers

param(
    # Override configuration file path
    [string]$ConfigFile = "",

    # Optional parameter overrides (will override config file values if provided)
    [string]$VPNHost = "",
    [string]$VPNPort = "",
    [string]$VPNUser = "",
    [string]$VPNPassword = "",
    [string]$RsyncServer = "",
    [string]$RsyncPort = "",
    [string]$RsyncModule = "",
    [string]$SourceFile = "",
    [string]$DestPath = "",
    [string]$AllowedStartTime = "",
    [string]$AllowedEndTime = "",
    [switch]$EnforceSchedule,
    [string]$CredentialFile = "",
    [switch]$SaveCredentials = $false,
    [switch]$UseCredentialFile,
    [string]$LogPath = ""
)

$ErrorActionPreference = "Stop"

# Load Configuration
function Load-Configuration {
    param([string]$ConfigPath)

    if ([string]::IsNullOrEmpty($ConfigPath)) {
        $ConfigPath = Join-Path $PSScriptRoot "config.json"
    }

    if (-not (Test-Path $ConfigPath)) {
        Write-Host "ERROR: Configuration file not found: $ConfigPath" -ForegroundColor Red
        Write-Host ""
        Write-Host "Please create a configuration file:" -ForegroundColor Yellow
        Write-Host "  1. Copy the template: Copy-Item config.template.json config.json" -ForegroundColor White
        Write-Host "  2. Edit config.json with your settings" -ForegroundColor White
        Write-Host ""
        Write-Host "See CONFIG_SETUP.md for detailed instructions" -ForegroundColor Cyan
        throw "Configuration file not found"
    }

    try {
        $config = Get-Content $ConfigPath -Raw | ConvertFrom-Json
        Write-Host "Configuration loaded from: $ConfigPath" -ForegroundColor Green
        return $config
    }
    catch {
        Write-Host "ERROR: Failed to parse configuration file: $_" -ForegroundColor Red
        Write-Host "Please verify the JSON syntax is valid" -ForegroundColor Yellow
        throw
    }
}

# Load config file
$config = Load-Configuration -ConfigPath $ConfigFile

# Apply configuration with parameter overrides
if ([string]::IsNullOrEmpty($VPNHost)) { $VPNHost = $config.VPN.Host }
if ([string]::IsNullOrEmpty($VPNPort)) { $VPNPort = $config.VPN.Port }
if ([string]::IsNullOrEmpty($VPNUser)) { $VPNUser = $config.VPN.User }
if ([string]::IsNullOrEmpty($CredentialFile)) { $CredentialFile = $config.VPN.CredentialFile }

if ([string]::IsNullOrEmpty($RsyncServer)) { $RsyncServer = $config.Rsync.Server }
if ([string]::IsNullOrEmpty($RsyncPort)) { $RsyncPort = $config.Rsync.Port }
if ([string]::IsNullOrEmpty($RsyncModule)) { $RsyncModule = $config.Rsync.Module }

if ([string]::IsNullOrEmpty($SourceFile)) { $SourceFile = $config.Transfer.SourceFile }
if ([string]::IsNullOrEmpty($DestPath)) { $DestPath = $config.Transfer.DestPath }
$Script:WSLDestPath = $config.Transfer.WSLDestPath

if ([string]::IsNullOrEmpty($AllowedStartTime)) { $AllowedStartTime = $config.Schedule.AllowedStartTime }
if ([string]::IsNullOrEmpty($AllowedEndTime)) { $AllowedEndTime = $config.Schedule.AllowedEndTime }
if (-not $PSBoundParameters.ContainsKey('EnforceSchedule')) { $EnforceSchedule = $config.Schedule.EnforceSchedule }

$Script:MotionProPath = $config.Paths.MotionProPath
if ([string]::IsNullOrEmpty($LogPath)) {
    $LogPath = Join-Path $config.Paths.LogDirectory "rsync_transfer_$(Get-Date -Format 'yyyyMMdd').log"
}

if (-not $PSBoundParameters.ContainsKey('UseCredentialFile')) { $UseCredentialFile = $config.Settings.UseCredentialFile }

# Import Monitoring Module
$monitoringModulePath = Join-Path $PSScriptRoot "Monitoring.psm1"
Import-Module $monitoringModulePath -Force

# Script-level variables
$Script:TransferComplete = $false
$Script:RsyncSource = "rsync://${RsyncServer}:${RsyncPort}/${RsyncModule}/${SourceFile}"

# Session tracking for metrics
$Script:SessionStartTime = $null
$Script:SessionVPNDisconnects = 0
$Script:SessionResumeCount = 0
$Script:TransferStartSize = 0

# Credential Management (VPN only - rsync daemon requires no authentication)
if ($UseCredentialFile -and (Test-Path $CredentialFile)) {
    Write-Host "Loading credentials from: $CredentialFile" -ForegroundColor Cyan
    try {
        $savedCreds = Import-Clixml $CredentialFile

        # Only use saved credentials if not provided as parameters
        if ([string]::IsNullOrEmpty($VPNPassword) -and $savedCreds.VPNPassword) {
            $VPNPassword = [Runtime.InteropServices.Marshal]::PtrToStringAuto(
                [Runtime.InteropServices.Marshal]::SecureStringToBSTR($savedCreds.VPNPassword)
            )
            Write-Host "  ✓ Loaded VPN password" -ForegroundColor Green
        }

        Write-Host "Credentials loaded successfully`n" -ForegroundColor Green
    }
    catch {
        Write-Host "Warning: Could not load credentials from file: $_" -ForegroundColor Yellow
        Write-Host "Continuing with provided parameters...`n" -ForegroundColor Yellow
    }
}
elseif ($UseCredentialFile -and -not (Test-Path $CredentialFile)) {
    Write-Host "No credential file found at: $CredentialFile" -ForegroundColor Yellow

    # Check if VPN password is provided
    if ([string]::IsNullOrEmpty($VPNPassword)) {
        Write-Host "`nVPN password is required. You can either:" -ForegroundColor Yellow
        Write-Host "  1. Provide password as parameter: -VPNPassword 'xxx'" -ForegroundColor White
        Write-Host "  2. Create a credential file by using: -SaveCredentials" -ForegroundColor White
        Write-Host "`nTo create a credential file, run this first:" -ForegroundColor Cyan
        Write-Host "  .\RsyncTransferWithVPN.ps1 -VPNPassword 'your_vpn_pwd' -SaveCredentials" -ForegroundColor Gray
        throw "Missing required VPN password"
    }
}

# Save credentials if requested
if ($SaveCredentials) {
    if ([string]::IsNullOrEmpty($VPNPassword)) {
        Write-Host "Error: Cannot save credentials - VPN password not provided" -ForegroundColor Red
        Write-Host "Usage: -VPNPassword 'your_pwd' -SaveCredentials" -ForegroundColor Yellow
        throw "Missing VPN password for saving"
    }

    Write-Host "`nSaving credentials to: $CredentialFile" -ForegroundColor Cyan

    # Ensure directory exists
    $credDir = Split-Path $CredentialFile -Parent
    if (-not (Test-Path $credDir)) {
        New-Item -ItemType Directory -Path $credDir -Force | Out-Null
    }

    # Create secure string
    $secureVPNPwd = ConvertTo-SecureString $VPNPassword -AsPlainText -Force

    # Save to file
    @{
        VPNPassword = $secureVPNPwd
    } | Export-Clixml $CredentialFile

    Write-Host "✓ Credentials saved successfully!" -ForegroundColor Green
    Write-Host "  Next time you can run without password parameter" -ForegroundColor Green
    Write-Host "  Example: .\RsyncTransferWithVPN.ps1 -SourceFile 'myfile.vbk'`n" -ForegroundColor Gray
}

# Logging function
function Write-Log {
    param(
        [string]$Message,
        [string]$Level = "INFO"
    )
    $timestamp = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
    $logMessage = "$timestamp [$Level] $Message"
    Write-Host $logMessage
    Add-Content -Path $LogPath -Value $logMessage -ErrorAction SilentlyContinue
}

# VPN Functions
function Connect-VPN {
    param([int]$Attempt = 1)

    Write-Log "Attempting VPN connection (Attempt $Attempt)..."

    # Update status
    Update-Status -State "connecting" -VPNConnected $false -Schedule @{
        in_window = Test-AllowedTransferTime
        window_start = $AllowedStartTime
        window_end = $AllowedEndTime
    }

    # Check if already connected
    $pingTest = Test-Connection -ComputerName $RsyncServer -Count 1 -Quiet -ErrorAction SilentlyContinue
    if ($pingTest) {
        Write-Log "VPN already connected" "SUCCESS"
        Update-Status -State "idle" -VPNConnected $true -Schedule @{
            in_window = Test-AllowedTransferTime
            window_start = $AllowedStartTime
            window_end = $AllowedEndTime
        }
        return $true
    }

    Write-Log "VPN not connected, initiating connection..."
    
    # Force cleanup
    Write-Log "Forcing cleanup of any stale VPN state..."
    Start-Process -FilePath $Script:MotionProPath -ArgumentList "-disconnect" -WindowStyle Hidden -ErrorAction SilentlyContinue
    Start-Sleep -Seconds 2

    Get-Process -Name "MotionPro*","vpnd" -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
    Start-Sleep -Seconds 2

    # Connect - Use Start-Process to avoid COM errors
    Write-Log "Connecting to VPN: ${VPNHost}:${VPNPort}"
    Write-Log "Launching MotionPro connection..."

    try {
        # Run MotionPro in background job using Start-Process
        $vpnJob = Start-Job -ScriptBlock {
            param($path, $vpnHost, $port, $user, $pwd)
            Start-Process -FilePath $path -ArgumentList "-connect",$vpnHost,$port,$user,$pwd,"0","0","0","0" -WindowStyle Hidden -PassThru
        } -ArgumentList $Script:MotionProPath, $VPNHost, $VPNPort, $VPNUser, $VPNPassword

        # Wait for job with timeout (10 seconds for the command to launch)
        $jobResult = Wait-Job -Job $vpnJob -Timeout 10

        if ($vpnJob.State -eq 'Completed') {
            $output = Receive-Job -Job $vpnJob
            if ($output) {
                Write-Log "MotionPro process started (PID: $($output.Id))" "INFO"
            }
        }

        # Clean up job
        Remove-Job -Job $vpnJob -Force -ErrorAction SilentlyContinue
    }
    catch {
        Write-Log "Error launching MotionPro: $_" "WARNING"
    }

    # Wait for connection
    Write-Log "Waiting for VPN to connect (timeout: 60s)..."
    $timeout = 60
    $elapsed = 0
    $lastReport = 0

    while ($elapsed -lt $timeout) {
        Start-Sleep -Seconds 2
        $elapsed += 2

        # Progress report every 10 seconds
        if ($elapsed - $lastReport -ge 10) {
            Write-Log "  Still waiting... ($elapsed / $timeout seconds)" "INFO"
            $lastReport = $elapsed
        }

        $pingTest = Test-Connection -ComputerName $RsyncServer -Count 1 -Quiet -ErrorAction SilentlyContinue
        if ($pingTest) {
            Write-Log "VPN connected after $elapsed seconds" "SUCCESS"
            Update-Status -State "idle" -VPNConnected $true -Schedule @{
                in_window = Test-AllowedTransferTime
                window_start = $AllowedStartTime
                window_end = $AllowedEndTime
            }
            return $true
        }
    }

    Write-Log "VPN connection timeout after ${elapsed}s" "ERROR"
    Update-Status -State "failed" -VPNConnected $false -Errors @("VPN connection timeout after ${elapsed}s") -Schedule @{
        in_window = Test-AllowedTransferTime
        window_start = $AllowedStartTime
        window_end = $AllowedEndTime
    }
    Write-Log "Troubleshooting:" "ERROR"
    Write-Log "  1. Check if MotionPro VPN Client is installed correctly" "ERROR"
    Write-Log "  2. Verify VPN credentials are correct" "ERROR"
    Write-Log "  3. Check if VPN server is reachable: ${VPNHost}:${VPNPort}" "ERROR"
    Write-Log "  4. Try connecting manually with MotionPro client" "ERROR"
    return $false
}

function Test-VPN {
    return Test-Connection -ComputerName $RsyncServer -Count 1 -Quiet -ErrorAction SilentlyContinue
}

function Disconnect-VPN {
    Write-Log "Disconnecting from VPN..."
    # Use Start-Process to avoid COM errors (no -Wait to prevent hanging)
    Start-Process -FilePath $Script:MotionProPath -ArgumentList "-disconnect" -WindowStyle Hidden -ErrorAction SilentlyContinue
    Start-Sleep -Seconds 2

    Get-Process -Name "MotionPro*","vpnd" -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
    Write-Log "VPN disconnected"
}

# Schedule Functions
function Test-AllowedTransferTime {
    $now = Get-Date
    $currentTime = $now.TimeOfDay
    $startTime = ([DateTime]::Parse($AllowedStartTime)).TimeOfDay
    $endTime = ([DateTime]::Parse($AllowedEndTime)).TimeOfDay
    
    $isOvernightWindow = $endTime -le $startTime
    
    if ($isOvernightWindow) {
        return ($currentTime -ge $startTime) -or ($currentTime -lt $endTime)
    } else {
        return ($currentTime -ge $startTime) -and ($currentTime -lt $endTime)
    }
}

# WSL/Rsync Functions
function Test-WSLAvailable {
    try {
        $result = wsl echo "test" 2>&1
        return $result -eq "test"
    }
    catch {
        return $false
    }
}


function Get-TransferProgress {
    $destFile = "$DestPath\$SourceFile"
    if (Test-Path $destFile) {
        $currentSize = (Get-Item $destFile).Length
        $currentGB = [math]::Round($currentSize / 1GB, 2)
        return @{
            SizeBytes = $currentSize
            SizeGB = $currentGB
            Exists = $true
        }
    }
    return @{
        SizeBytes = 0
        SizeGB = 0
        Exists = $false
    }
}

function Start-RsyncTransfer {
    Write-Log "=== Starting Rsync Transfer ===" "SUCCESS"
    Write-Log "Source: $Script:RsyncSource"
    Write-Log "Destination: $DestPath\$SourceFile"

    # Initialize session tracking if this is the first transfer
    if ($null -eq $Script:SessionStartTime) {
        $Script:SessionStartTime = Get-Date
        $progress = Get-TransferProgress
        $Script:TransferStartSize = $progress.SizeGB
    }

    # Verify VPN connectivity
    Write-Log "Verifying VPN connectivity to $RsyncServer..."
    $pingTest = Test-Connection -ComputerName $RsyncServer -Count 2 -Quiet -ErrorAction SilentlyContinue
    if (-not $pingTest) {
        Write-Log "Cannot reach rsync server $RsyncServer - VPN not connected!" "ERROR"
        $Script:SessionVPNDisconnects++
        Update-Status -State "failed" -VPNConnected $false -Errors @("Cannot reach rsync server") -Schedule @{
            in_window = Test-AllowedTransferTime
            window_start = $AllowedStartTime
            window_end = $AllowedEndTime
        }
        return "VPN_DISCONNECT"
    }
    Write-Log "Rsync server is reachable" "SUCCESS"

    # Show current progress if file exists
    $progress = Get-TransferProgress
    if ($progress.Exists) {
        Write-Log "Resuming from: $($progress.SizeGB) GB already transferred"
        $Script:SessionResumeCount++
    }

    # Ensure destination directory exists
    if (-not (Test-Path $DestPath)) {
        New-Item -ItemType Directory -Path $DestPath -Force | Out-Null
    }

    $destWSL = "$Script:WSLDestPath/$SourceFile"

    # Rsync command using daemon protocol with proper flags for resume
    # Note: --checksum removed from transfer phase for performance (verification phase still uses it)
    $rsyncCmd = "rsync -avP --partial --inplace --timeout=300 --stats '$Script:RsyncSource' '$destWSL'"

    Write-Log "Rsync command: rsync -avP --partial --inplace --timeout=300 --stats <source> <dest>"
    Write-Log "Starting rsync process..."

    
    # Create script directly in WSL to avoid BOM issues
    # Write script using bash heredoc - avoids any Windows encoding issues
    Write-Log "Creating rsync script in WSL..."

    $createScriptCmd = @"
cat > /tmp/rsync_transfer.sh << 'EOFSCRIPT'
#!/bin/bash
$rsyncCmd
exit `$?
EOFSCRIPT
chmod +x /tmp/rsync_transfer.sh
"@

    wsl bash -c $createScriptCmd
    
    # Run rsync as background job
    $rsyncJob = Start-Job -ScriptBlock {
        param($cmd)
        wsl bash -c $cmd
    } -ArgumentList $rsyncCmd

    Write-Log "Rsync process started (Job ID: $($rsyncJob.Id))"

    # Monitor
    $lastCheck = Get-Date
    $lastSize = $progress.SizeBytes
    $lastStatusUpdate = Get-Date

    while ($rsyncJob.State -eq 'Running') {
        Start-Sleep -Seconds 10

        # Check VPN every 10 seconds
        if (-not (Test-VPN)) {
            Write-Log "VPN disconnected during transfer!" "WARNING"
            Write-Log "Stopping rsync gracefully..."

            $Script:SessionVPNDisconnects++

            # Kill rsync
            wsl pkill -SIGTERM rsync 2>$null
            Start-Sleep -Seconds 5

            Stop-Job -Job $rsyncJob -ErrorAction SilentlyContinue
            Remove-Job -Job $rsyncJob -Force

            $currentProgress = Get-TransferProgress
            Write-Log "Rsync stopped at $($currentProgress.SizeGB) GB. Progress saved." "WARNING"

            Update-Status -State "paused" -VPNConnected $false -Transfer @{
                source_file = $SourceFile
                size_gb = $currentProgress.SizeGB
                transferred_gb = $currentProgress.SizeGB
                progress_percent = 0
                speed_mbps = 0
                eta_minutes = 0
                start_time = $Script:SessionStartTime.ToUniversalTime().ToString("o")
                last_update = (Get-Date).ToUniversalTime().ToString("o")
            } -Schedule @{
                in_window = Test-AllowedTransferTime
                window_start = $AllowedStartTime
                window_end = $AllowedEndTime
            } -Errors @("VPN disconnected during transfer")

            return "VPN_DISCONNECT"
        }

        # Check schedule every 10 seconds
        if ($EnforceSchedule -and -not (Test-AllowedTransferTime)) {
            Write-Log "Outside allowed transfer window - stopping" "WARNING"

            wsl pkill -SIGTERM rsync 2>$null
            Start-Sleep -Seconds 5

            Stop-Job -Job $rsyncJob -ErrorAction SilentlyContinue
            Remove-Job -Job $rsyncJob -Force

            $currentProgress = Get-TransferProgress
            Write-Log "Stopped at $($currentProgress.SizeGB) GB. Will resume in next window." "WARNING"

            Update-Status -State "paused" -VPNConnected $true -Transfer @{
                source_file = $SourceFile
                size_gb = $currentProgress.SizeGB
                transferred_gb = $currentProgress.SizeGB
                progress_percent = 0
                speed_mbps = 0
                eta_minutes = 0
                start_time = $Script:SessionStartTime.ToUniversalTime().ToString("o")
                last_update = (Get-Date).ToUniversalTime().ToString("o")
            } -Schedule @{
                in_window = $false
                window_start = $AllowedStartTime
                window_end = $AllowedEndTime
            }

            return "SCHEDULE_STOP"
        }

        # Show progress every 30 seconds
        if (((Get-Date) - $lastCheck).TotalSeconds -ge 30) {
            $currentProgress = Get-TransferProgress
            if ($currentProgress.Exists) {
                $transferred = $currentProgress.SizeBytes - $lastSize
                $speed = $transferred / ((Get-Date) - $lastCheck).TotalSeconds / 1MB
                Write-Log "Progress: $($currentProgress.SizeGB) GB (Speed: $([math]::Round($speed, 2)) MB/s)"

                # Update status every 30 seconds
                $speedMbps = $speed * 8  # Convert MB/s to Mbps
                Update-Status -State "transferring" -VPNConnected $true -Transfer @{
                    source_file = $SourceFile
                    size_gb = $currentProgress.SizeGB
                    transferred_gb = $currentProgress.SizeGB
                    progress_percent = 0  # We don't know total size from rsync daemon
                    speed_mbps = [math]::Round($speedMbps, 2)
                    eta_minutes = 0  # Unknown without total size
                    start_time = $Script:SessionStartTime.ToUniversalTime().ToString("o")
                    last_update = (Get-Date).ToUniversalTime().ToString("o")
                } -Schedule @{
                    in_window = Test-AllowedTransferTime
                    window_start = $AllowedStartTime
                    window_end = $AllowedEndTime
                }

                $lastSize = $currentProgress.SizeBytes
                $lastCheck = Get-Date
            }
        }
    }

    # Wait for completion
    $rsyncJob | Wait-Job | Out-Null
    $rsyncOutput = Receive-Job -Job $rsyncJob
    $exitCode = $rsyncJob.ChildJobs[0].State

    Remove-Job -Job $rsyncJob -Force

    # Check for errors in output
    if ($rsyncOutput -match "error" -or $rsyncOutput -match "failed") {
        Write-Log "Rsync reported errors:" "ERROR"
        Write-Log ($rsyncOutput | Out-String) "ERROR"
        return "FAILED"
    }

    # Check result
    if ($exitCode -eq 'Completed') {
        Write-Log "=== Rsync Transfer Completed ===" "SUCCESS"
        $finalProgress = Get-TransferProgress
        Write-Log "Final size: $($finalProgress.SizeGB) GB"

        Update-Status -State "verifying" -VPNConnected $true -Transfer @{
            source_file = $SourceFile
            size_gb = $finalProgress.SizeGB
            transferred_gb = $finalProgress.SizeGB
            progress_percent = 100
            speed_mbps = 0
            eta_minutes = 0
            start_time = $Script:SessionStartTime.ToUniversalTime().ToString("o")
            last_update = (Get-Date).ToUniversalTime().ToString("o")
        } -Schedule @{
            in_window = Test-AllowedTransferTime
            window_start = $AllowedStartTime
            window_end = $AllowedEndTime
        }

        return "COMPLETED"
    } else {
        Write-Log "Rsync failed or was interrupted" "ERROR"
        Write-Log "State: $exitCode"

        Update-Status -State "failed" -VPNConnected $true -Errors @("Rsync failed: $exitCode") -Schedule @{
            in_window = Test-AllowedTransferTime
            window_start = $AllowedStartTime
            window_end = $AllowedEndTime
        }

        return "FAILED"
    }
}

function Verify-TransferIntegrity {
    Write-Log "=== Starting File Integrity Verification ===" "SUCCESS"
    Write-Log "Using rsync checksum verification..."

    Update-Status -State "verifying" -VPNConnected $true -Schedule @{
        in_window = Test-AllowedTransferTime
        window_start = $AllowedStartTime
        window_end = $AllowedEndTime
    }

    $destFile = "$DestPath\$SourceFile"

    if (-not (Test-Path $destFile)) {
        Write-Log "Destination file not found: $destFile" "ERROR"
        return $false
    }

    # Verify VPN connectivity
    if (-not (Test-VPN)) {
        Write-Log "VPN not connected - cannot verify source file" "ERROR"
        return $false
    }

    $destWSL = "$Script:WSLDestPath/$SourceFile"

    Write-Log "Comparing source and destination using rsync checksums..."
    Write-Log "This may take a few minutes for large files..."

    # Use rsync with --checksum to verify file integrity
    # -n = dry-run (don't actually transfer)
    # --checksum = compare using checksums, not just size/time
    $verifyOutput = wsl rsync -avvn --checksum "$Script:RsyncSource" "$destWSL" 2>&1

    if ($LASTEXITCODE -ne 0) {
        Write-Log "Rsync verification command failed" "ERROR"
        Write-Log ($verifyOutput | Out-String) "ERROR"
        return $false
    }

    # Check if file is reported as "uptodate"
    if ($verifyOutput -match "is uptodate") {
        Write-Log "SUCCESS: File integrity verified! Source and destination checksums match." "SUCCESS"
        return $true
    } elseif ($verifyOutput -match "sending incremental file list" -and $verifyOutput -match $SourceFile) {
        Write-Log "ERROR: Files differ! Destination file is corrupted or incomplete." "ERROR"
        Write-Log "Rsync would transfer the file again to fix it." "ERROR"
        return $false
    } else {
        Write-Log "SUCCESS: Files are identical." "SUCCESS"
        return $true
    }
}

# Main execution
function Start-Main {
    Write-Log ""
    Write-Log "============================================" "SUCCESS"
    Write-Log "=== Rsync File Transfer with VPN v2.0 ===" "SUCCESS"
    Write-Log "============================================" "SUCCESS"
    Write-Log ""
    Write-Log "Configuration:"
    Write-Log "  VPN: ${VPNHost}:${VPNPort}"
    Write-Log "  Rsync Server: ${RsyncServer}:${RsyncPort}"
    Write-Log "  Rsync Module: $RsyncModule"
    Write-Log "  Source File: $SourceFile"
    Write-Log "  Destination: $DestPath"
    Write-Log "  Schedule: $AllowedStartTime - $AllowedEndTime"
    Write-Log "  Enforce Schedule: $EnforceSchedule"
    Write-Log ""

    # Initialize monitoring
    Write-Log "Initializing monitoring system..."
    Initialize-MonitoringFiles
    Write-Log "Monitoring initialized: Status and metrics tracking enabled"
    Write-Log ""
    
    # Verify WSL is available
    Write-Log "Checking WSL availability..."
    if (-not (Test-WSLAvailable)) {
        Write-Log "WSL is not available! Please install WSL2 and Ubuntu first." "ERROR"
        Write-Log "Run: wsl --install" "ERROR"
        return
    }
    Write-Log "WSL is available" "SUCCESS"
    
    # Verify rsync is installed
    Write-Log "Checking rsync installation..."
    $rsyncVersion = wsl rsync --version 2>&1
    if ($LASTEXITCODE -ne 0) {
        Write-Log "Rsync is not installed in WSL!" "ERROR"
        Write-Log "Run in WSL: sudo apt update && sudo apt install rsync -y" "ERROR"
        return
    }
    Write-Log "Rsync is installed: $($rsyncVersion -split "`n")[0]" "SUCCESS"
    
    # Verify cifs-utils is installed
    Write-Log "Checking cifs-utils installation..."
    $cifsCheck = wsl which mount.cifs 2>&1
    if ($LASTEXITCODE -ne 0) {
        Write-Log "cifs-utils is not installed in WSL!" "ERROR"
        Write-Log "Run in WSL: sudo apt install cifs-utils -y" "ERROR"
        return
    }
    Write-Log "cifs-utils is installed" "SUCCESS"
    
    Write-Log ""
    Write-Log "Starting transfer loop..."
    
    while (-not $Script:TransferComplete) {
        # Check schedule
        if ($EnforceSchedule -and -not (Test-AllowedTransferTime)) {
            Write-Log "Outside transfer window. Waiting..."
            Start-Sleep -Seconds 600  # Check every 10 minutes
            continue
        }
        
        # Ensure VPN is connected
        if (-not (Test-VPN)) {
            Write-Log "VPN not connected, attempting connection..."
            if (-not (Connect-VPN)) {
                Write-Log "VPN connection failed. Retrying in 60 seconds..." "ERROR"
                Start-Sleep -Seconds 60
                continue
            }
        }
        
        # Start transfer
        $result = Start-RsyncTransfer
        
        if ($result -eq "COMPLETED") {
            Write-Log ""
            Write-Log "Transfer completed! Starting verification..."

            if (Verify-TransferIntegrity) {
                Write-Log ""
                Write-Log "=======================================" "SUCCESS"
                Write-Log "TRANSFER COMPLETE AND VERIFIED!" "SUCCESS"
                Write-Log "=======================================" "SUCCESS"

                # Record metrics session
                $endTime = Get-Date
                $duration = ($endTime - $Script:SessionStartTime).TotalMinutes
                $finalProgress = Get-TransferProgress
                $avgSpeed = if ($duration -gt 0) {
                    (($finalProgress.SizeGB - $Script:TransferStartSize) * 1024 * 8) / $duration / 60  # Mbps
                } else { 0 }

                $sessionId = $Script:SessionStartTime.ToString("yyyyMMdd_HHmmss")
                $session = @{
                    session_id = $sessionId
                    start_time = $Script:SessionStartTime.ToUniversalTime().ToString("o")
                    end_time = $endTime.ToUniversalTime().ToString("o")
                    duration_minutes = [math]::Round($duration, 2)
                    source_file = $SourceFile
                    size_gb = $finalProgress.SizeGB
                    status = "completed"
                    avg_speed_mbps = [math]::Round($avgSpeed, 2)
                    vpn_disconnects = $Script:SessionVPNDisconnects
                    resume_count = $Script:SessionResumeCount
                    verified = $true
                }

                Add-MetricsSession -Session $session

                # Update final status
                Update-Status -State "completed" -VPNConnected $true -Transfer @{
                    source_file = $SourceFile
                    size_gb = $finalProgress.SizeGB
                    transferred_gb = $finalProgress.SizeGB
                    progress_percent = 100
                    speed_mbps = [math]::Round($avgSpeed, 2)
                    eta_minutes = 0
                    start_time = $Script:SessionStartTime.ToUniversalTime().ToString("o")
                    last_update = $endTime.ToUniversalTime().ToString("o")
                } -Schedule @{
                    in_window = Test-AllowedTransferTime
                    window_start = $AllowedStartTime
                    window_end = $AllowedEndTime
                }

                $Script:TransferComplete = $true
                break
            } else {
                Write-Log "Verification failed! Deleting corrupted file..." "ERROR"
                Remove-Item "$DestPath\$SourceFile" -Force -ErrorAction SilentlyContinue

                # Record failed session
                $endTime = Get-Date
                $duration = ($endTime - $Script:SessionStartTime).TotalMinutes
                $currentProgress = Get-TransferProgress
                $avgSpeed = if ($duration -gt 0) {
                    (($currentProgress.SizeGB - $Script:TransferStartSize) * 1024 * 8) / $duration / 60
                } else { 0 }

                $sessionId = $Script:SessionStartTime.ToString("yyyyMMdd_HHmmss")
                $session = @{
                    session_id = $sessionId
                    start_time = $Script:SessionStartTime.ToUniversalTime().ToString("o")
                    end_time = $endTime.ToUniversalTime().ToString("o")
                    duration_minutes = [math]::Round($duration, 2)
                    source_file = $SourceFile
                    size_gb = $currentProgress.SizeGB
                    status = "failed"
                    avg_speed_mbps = [math]::Round($avgSpeed, 2)
                    vpn_disconnects = $Script:SessionVPNDisconnects
                    resume_count = $Script:SessionResumeCount
                    verified = $false
                }

                Add-MetricsSession -Session $session

                # Reset session tracking for retry
                $Script:SessionStartTime = $null
                $Script:SessionVPNDisconnects = 0
                $Script:SessionResumeCount = 0

                Start-Sleep -Seconds 60
                continue
            }
        }
        elseif ($result -eq "VPN_DISCONNECT") {
            Write-Log "Reconnecting VPN and resuming..."
            Start-Sleep -Seconds 10
            continue
        }
        elseif ($result -eq "SCHEDULE_STOP") {
            Write-Log "Will resume in next window"
            Disconnect-VPN
            Start-Sleep -Seconds 600
            continue
        }
        else {
            Write-Log "Transfer failed: $result" "ERROR"
            Start-Sleep -Seconds 60
            continue
        }
    }
    
    if ($Script:TransferComplete) {
        Write-Log "Script completed successfully!" "SUCCESS"
    }
}

# Run
try {
    Start-Main
}
catch {
    Write-Log "Fatal error: $_" "ERROR"
    Write-Log $_.ScriptStackTrace "ERROR"
}
finally {
    Unmount-RemoteShareInWSL
    Write-Log "Script execution ended"
}

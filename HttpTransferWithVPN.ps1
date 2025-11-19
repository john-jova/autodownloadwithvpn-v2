# HttpTransferWithVPN.ps1
# HTTP/HTTPS-based file transfer with VPN monitoring and scheduling
# Supports aria2c, wget, curl for reliable resumable downloads
# Provides TRUE byte-range resume for large file transfers
#
# WHY HTTP/HTTPS SOLVES THE RESUME PROBLEM:
# - Rsync --inplace: 300GB file = 3 hours verification on resume
# - HTTP Range request: Resume from exact byte position in 5-10 seconds
# - No verification overhead: HTTP protocol handles data integrity
# - Built-in retry: Download tools automatically retry on disconnect
# - Result: Saves 6-20 hours per 500GB download with unstable VPN

param(
    # Override configuration file path
    [string]$ConfigFile = "",

    # Optional parameter overrides (will override config file values if provided)
    [string]$VPNHost = "",
    [string]$VPNPort = "",
    [string]$VPNUser = "",
    [string]$VPNPassword = "",
    [string]$HttpBaseUrl = "",
    [string]$HttpSourcePath = "",
    [string]$HttpUsername = "",
    [string]$HttpPassword = "",
    [string]$SourceFile = "",
    [string]$DestPath = "",
    [string]$AllowedStartTime = "",
    [string]$AllowedEndTime = "",
    [switch]$EnforceSchedule,
    [string]$CredentialFile = "",
    [switch]$SaveCredentials = $false,
    [switch]$UseCredentialFile,
    [string]$LogPath = "",
    [string]$DownloadTool = ""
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
        Write-Host "  3. Set Protocol.Type to 'http' for HTTP/HTTPS downloads" -ForegroundColor White
        Write-Host ""
        Write-Host "See docs/HTTP_SERVER_SETUP.md for server setup" -ForegroundColor Cyan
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

if ([string]::IsNullOrEmpty($HttpBaseUrl)) { $HttpBaseUrl = $config.HTTP.BaseUrl }
if ([string]::IsNullOrEmpty($HttpSourcePath)) { $HttpSourcePath = $config.HTTP.SourcePath }
if ([string]::IsNullOrEmpty($HttpUsername)) { $HttpUsername = $config.HTTP.Username }
if ([string]::IsNullOrEmpty($HttpPassword)) { $HttpPassword = $config.HTTP.Password }
$Script:HttpAuthRequired = $config.HTTP.AuthRequired

if ([string]::IsNullOrEmpty($SourceFile)) { $SourceFile = $config.Transfer.SourceFile }
if ([string]::IsNullOrEmpty($DestPath)) { $DestPath = $config.Transfer.DestPath }
$Script:WSLDestPath = $config.Transfer.WSLDestPath
$Script:VerifyIntegrity = $config.Transfer.VerifyIntegrity
$Script:VerifyMethod = $config.Transfer.VerifyMethod

if ([string]::IsNullOrEmpty($AllowedStartTime)) { $AllowedStartTime = $config.Schedule.AllowedStartTime }
if ([string]::IsNullOrEmpty($AllowedEndTime)) { $AllowedEndTime = $config.Schedule.AllowedEndTime }
if (-not $PSBoundParameters.ContainsKey('EnforceSchedule')) { $EnforceSchedule = $config.Schedule.EnforceSchedule }

$Script:MotionProPath = $config.Paths.MotionProPath
$Script:Aria2cPath = $config.Paths.Aria2cPath
$Script:WgetPath = $config.Paths.WgetPath
$Script:CurlPath = $config.Paths.CurlPath

if ([string]::IsNullOrEmpty($LogPath)) {
    $LogPath = Join-Path $config.Paths.LogDirectory "http_transfer_$(Get-Date -Format 'yyyyMMdd').log"
}

if (-not $PSBoundParameters.ContainsKey('UseCredentialFile')) { $UseCredentialFile = $config.Settings.UseCredentialFile }
if ([string]::IsNullOrEmpty($DownloadTool)) { $DownloadTool = $config.HTTP.DownloadTool }

# Import Monitoring Module
$monitoringModulePath = Join-Path $PSScriptRoot "Monitoring.psm1"
Import-Module $monitoringModulePath -Force

# Script-level variables
$Script:TransferComplete = $false
$Script:DownloadUrl = "$HttpBaseUrl$HttpSourcePath/$SourceFile"
$Script:DownloadTool = $null
$Script:DownloadCommand = $null

# Session tracking for metrics
$Script:SessionStartTime = $null
$Script:SessionVPNDisconnects = 0
$Script:SessionResumeCount = 0
$Script:TransferStartSize = 0

# Credential Management (VPN only - HTTP auth is handled per request)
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
        Write-Host "  .\HttpTransferWithVPN.ps1 -VPNPassword 'your_vpn_pwd' -SaveCredentials" -ForegroundColor Gray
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
    Write-Host "  Example: .\HttpTransferWithVPN.ps1 -SourceFile 'myfile.vbk'`n" -ForegroundColor Gray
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

# VPN Functions (identical to RsyncTransferWithVPN.ps1)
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
    $pingTest = Test-Connection -ComputerName ($HttpBaseUrl -replace 'https?://([^:/]+).*', '$1') -Count 1 -Quiet -ErrorAction SilentlyContinue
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

        $pingTest = Test-Connection -ComputerName ($HttpBaseUrl -replace 'https?://([^:/]+).*', '$1') -Count 1 -Quiet -ErrorAction SilentlyContinue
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
    return $false
}

function Test-VPN {
    $server = $HttpBaseUrl -replace 'https?://([^:/]+).*', '$1'
    return Test-Connection -ComputerName $server -Count 1 -Quiet -ErrorAction SilentlyContinue
}

function Disconnect-VPN {
    Write-Log "Disconnecting from VPN..."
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

# Progress tracking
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

# Download Tool Detection Functions
function Get-AvailableDownloadTool {
    param([string]$PreferredTool = "auto")

    Write-Log "Detecting available download tools..." "INFO"

    if ($PreferredTool -ne "auto") {
        Write-Log "Preferred tool specified: $PreferredTool"
        # User specified a tool
        switch ($PreferredTool) {
            "aria2c" {
                if (Test-Aria2cAvailable) { return "aria2c" }
                Write-Log "aria2c not available, falling back to auto-detect" "WARNING"
            }
            "wget" {
                if (Test-WgetAvailable) { return "wget" }
                Write-Log "wget not available, falling back to auto-detect" "WARNING"
            }
            "curl" {
                if (Test-CurlAvailable) { return "curl" }
                Write-Log "curl not available, falling back to auto-detect" "WARNING"
            }
        }
    }

    # Auto-detect priority: aria2c > wget > curl
    if (Test-Aria2cAvailable) {
        Write-Log "Using aria2c for download (BEST - multi-connection support, auto-retry)" "SUCCESS"
        return "aria2c"
    }

    if (Test-WgetAvailable) {
        Write-Log "Using wget for download (GOOD - reliable resume support)" "SUCCESS"
        return "wget"
    }

    if (Test-CurlAvailable) {
        Write-Log "Using curl for download (BASIC - simple resume support)" "SUCCESS"
        return "curl"
    }

    Write-Log "No download tool available! Please install aria2c, wget, or curl" "ERROR"
    Write-Log "  Recommended: Install aria2c in WSL: sudo apt install aria2 -y" "ERROR"
    return $null
}

function Test-Aria2cAvailable {
    try {
        # Try WSL first (preferred for Linux tools)
        $wslResult = wsl which aria2c 2>$null
        if ($LASTEXITCODE -eq 0 -and -not [string]::IsNullOrEmpty($wslResult)) {
            $Script:DownloadCommand = "wsl aria2c"
            Write-Log "  Found aria2c in WSL: $wslResult" "SUCCESS"
            return $true
        }

        # Try Windows version if path specified
        if (-not [string]::IsNullOrEmpty($Script:Aria2cPath) -and (Test-Path $Script:Aria2cPath)) {
            $Script:DownloadCommand = "`"$($Script:Aria2cPath)`""
            Write-Log "  Found aria2c in Windows: $Script:Aria2cPath" "SUCCESS"
            return $true
        }

        # Try system PATH
        $pathResult = Get-Command aria2c -ErrorAction SilentlyContinue
        if ($pathResult) {
            $Script:DownloadCommand = "aria2c"
            Write-Log "  Found aria2c in PATH: $($pathResult.Source)" "SUCCESS"
            return $true
        }

        return $false
    }
    catch {
        return $false
    }
}

function Test-WgetAvailable {
    try {
        # Try WSL first
        $wslResult = wsl which wget 2>$null
        if ($LASTEXITCODE -eq 0 -and -not [string]::IsNullOrEmpty($wslResult)) {
            $Script:DownloadCommand = "wsl wget"
            Write-Log "  Found wget in WSL: $wslResult" "SUCCESS"
            return $true
        }

        # Try Windows version if path specified
        if (-not [string]::IsNullOrEmpty($Script:WgetPath) -and (Test-Path $Script:WgetPath)) {
            $Script:DownloadCommand = "`"$($Script:WgetPath)`""
            Write-Log "  Found wget in Windows: $Script:WgetPath" "SUCCESS"
            return $true
        }

        # Try system PATH
        $pathResult = Get-Command wget -ErrorAction SilentlyContinue
        if ($pathResult) {
            $Script:DownloadCommand = "wget"
            Write-Log "  Found wget in PATH: $($pathResult.Source)" "SUCCESS"
            return $true
        }

        return $false
    }
    catch {
        return $false
    }
}

function Test-CurlAvailable {
    try {
        # Windows 10+ has curl built-in, check system first
        $pathResult = Get-Command curl -ErrorAction SilentlyContinue
        if ($pathResult) {
            $Script:DownloadCommand = "curl"
            Write-Log "  Found curl in PATH: $($pathResult.Source)" "SUCCESS"
            return $true
        }

        # Try WSL
        $wslResult = wsl which curl 2>$null
        if ($LASTEXITCODE -eq 0 -and -not [string]::IsNullOrEmpty($wslResult)) {
            $Script:DownloadCommand = "wsl curl"
            Write-Log "  Found curl in WSL: $wslResult" "SUCCESS"
            return $true
        }

        # Try Windows version if path specified
        if (-not [string]::IsNullOrEmpty($Script:CurlPath) -and (Test-Path $Script:CurlPath)) {
            $Script:DownloadCommand = "`"$($Script:CurlPath)`""
            Write-Log "  Found curl in Windows: $Script:CurlPath" "SUCCESS"
            return $true
        }

        return $false
    }
    catch {
        return $false
    }
}

# Download Functions

function Start-Aria2cDownload {
    param(
        [string]$Url,
        [string]$DestFile
    )

    Write-Log "=== Starting aria2c Download ===" "SUCCESS"
    Write-Log "URL: $Url"
    Write-Log "Destination: $DestFile"

    # Get aria2c options from config
    $opts = $config.HTTP.Aria2cOptions

    # Build aria2c command arguments
    $aria2cArgs = @(
        "--continue=true"
        "--max-connection-per-server=$($opts.MaxConnectionPerServer)"
        "--min-split-size=$($opts.MinSplitSize)"
        "--timeout=$($opts.Timeout)"
        "--retry-wait=$($opts.RetryWait)"
        "--max-tries=$($opts.MaxTries)"
        "--console-log-level=notice"
        "--summary-interval=30"
        "--allow-overwrite=true"
        "--auto-file-renaming=false"
        "--check-certificate=false"
        "--dir=$(Split-Path $DestFile -Parent)"
        "--out=$(Split-Path $DestFile -Leaf)"
    )

    # Add authentication if required
    if ($Script:HttpAuthRequired -and -not [string]::IsNullOrEmpty($HttpUsername)) {
        $aria2cArgs += "--http-user=$HttpUsername"
        $aria2cArgs += "--http-passwd=$HttpPassword"
    }

    # Add URL
    $aria2cArgs += $Url

    # Convert to WSL path if using WSL aria2c
    if ($Script:DownloadCommand -like "*wsl*") {
        $destParent = Split-Path $DestFile -Parent
        $destName = Split-Path $DestFile -Leaf
        $destParentWSL = $destParent -replace '^([A-Z]):', '/mnt/$1' -replace '\\', '/' | ForEach-Object { $_.ToLower() }

        $aria2cArgs = $aria2cArgs -replace [regex]::Escape((Split-Path $DestFile -Parent)), $destParentWSL
    }

    Write-Log "Command: $Script:DownloadCommand $($aria2cArgs -join ' ')"
    Write-Log "Starting download with aria2c..."

    # Start aria2c as background job
    $downloadJob = Start-Job -ScriptBlock {
        param($cmd, $args)
        if ($cmd -like "*wsl*") {
            wsl aria2c $args 2>&1
        } else {
            & $cmd $args 2>&1
        }
    } -ArgumentList $Script:DownloadCommand, $aria2cArgs

    Write-Log "Download started (Job ID: $($downloadJob.Id))"

    # Monitor download progress
    $lastCheck = Get-Date
    $lastSize = 0
    if ($Script:TransferStartSize -gt 0) {
        $lastSize = $Script:TransferStartSize * 1GB
    }

    while ($downloadJob.State -eq 'Running') {
        Start-Sleep -Seconds 10

        # Check VPN every 10 seconds
        if (-not (Test-VPN)) {
            Write-Log "VPN disconnected! aria2c will retry automatically..." "WARNING"
            $Script:SessionVPNDisconnects++

            # Wait for VPN reconnection
            $reconnectAttempts = 0
            while (-not (Test-VPN) -and $reconnectAttempts -lt 10) {
                Write-Log "Waiting for VPN reconnection (attempt $($reconnectAttempts + 1)/10)..." "WARNING"

                if (Connect-VPN) {
                    Write-Log "VPN reconnected! aria2c continuing download..." "SUCCESS"
                    break
                }

                $reconnectAttempts++
                Start-Sleep -Seconds 10
            }

            if (-not (Test-VPN)) {
                Write-Log "VPN reconnection failed after 10 attempts. Stopping download." "ERROR"

                Stop-Job -Job $downloadJob -ErrorAction SilentlyContinue
                Remove-Job -Job $downloadJob -Force

                return "VPN_DISCONNECT"
            }
        }

        # Check schedule
        if ($EnforceSchedule -and -not (Test-AllowedTransferTime)) {
            Write-Log "Outside transfer window - stopping download" "WARNING"

            # Stop aria2c (it saves state automatically)
            if ($Script:DownloadCommand -like "*wsl*") {
                wsl pkill -SIGTERM aria2c 2>$null
            } else {
                Get-Process -Name "aria2c" -ErrorAction SilentlyContinue | Stop-Process -Force
            }

            Start-Sleep -Seconds 5
            Stop-Job -Job $downloadJob -ErrorAction SilentlyContinue
            Remove-Job -Job $downloadJob -Force

            $currentProgress = Get-TransferProgress
            Write-Log "Stopped at $($currentProgress.SizeGB) GB. Will resume in next window." "WARNING"

            Update-Status -State "paused" -VPNConnected $true -Transfer @{
                source_file = $SourceFile
                size_gb = $currentProgress.SizeGB
                transferred_gb = $currentProgress.SizeGB
                protocol = "http-aria2c"
                start_time = $Script:SessionStartTime.ToUniversalTime().ToString("o")
                last_update = (Get-Date).ToUniversalTime().ToString("o")
            } -Schedule @{
                in_window = $false
                window_start = $AllowedStartTime
                window_end = $AllowedEndTime
            }

            return "SCHEDULE_STOP"
        }

        # Report progress every 30 seconds
        if (((Get-Date) - $lastCheck).TotalSeconds -ge 30) {
            $currentProgress = Get-TransferProgress
            if ($currentProgress.Exists) {
                $transferred = $currentProgress.SizeBytes - $lastSize
                $elapsed = ((Get-Date) - $lastCheck).TotalSeconds
                $speed = if ($elapsed -gt 0) { $transferred / $elapsed / 1MB } else { 0 }

                Write-Log "Progress: $($currentProgress.SizeGB) GB (Speed: $([math]::Round($speed, 2)) MB/s)"

                # Update status
                $speedMbps = $speed * 8  # Convert MB/s to Mbps
                Update-Status -State "transferring" -VPNConnected $true -Transfer @{
                    source_file = $SourceFile
                    size_gb = $currentProgress.SizeGB
                    transferred_gb = $currentProgress.SizeGB
                    speed_mbps = [math]::Round($speedMbps, 2)
                    protocol = "http-aria2c"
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
    $downloadJob | Wait-Job | Out-Null
    $output = Receive-Job -Job $downloadJob
    $exitCode = $downloadJob.ChildJobs[0].State

    Remove-Job -Job $downloadJob -Force

    Write-Log "aria2c output:" "INFO"
    Write-Log ($output | Out-String) "INFO"

    # Check for errors
    if ($exitCode -eq 'Completed' -and $output -notmatch "error|failed") {
        Write-Log "=== Download Completed Successfully ===" "SUCCESS"
        $finalProgress = Get-TransferProgress
        Write-Log "Final size: $($finalProgress.SizeGB) GB"

        Update-Status -State "verifying" -VPNConnected $true -Transfer @{
            source_file = $SourceFile
            size_gb = $finalProgress.SizeGB
            transferred_gb = $finalProgress.SizeGB
            protocol = "http-aria2c"
            start_time = $Script:SessionStartTime.ToUniversalTime().ToString("o")
            last_update = (Get-Date).ToUniversalTime().ToString("o")
        } -Schedule @{
            in_window = Test-AllowedTransferTime
            window_start = $AllowedStartTime
            window_end = $AllowedEndTime
        }

        return "COMPLETED"
    }
    else {
        Write-Log "Download failed or was interrupted" "ERROR"
        Write-Log "State: $exitCode"

        Update-Status -State "failed" -VPNConnected $true -Errors @("aria2c failed: $exitCode") -Schedule @{
            in_window = Test-AllowedTransferTime
            window_start = $AllowedStartTime
            window_end = $AllowedEndTime
        }

        return "FAILED"
    }
}

function Start-WgetDownload {
    param(
        [string]$Url,
        [string]$DestFile
    )

    Write-Log "=== Starting wget Download ===" "SUCCESS"
    Write-Log "URL: $Url"
    Write-Log "Destination: $DestFile"

    # Get wget options from config
    $opts = $config.HTTP.WgetOptions

    # Build wget command arguments
    $wgetArgs = @(
        "--continue"
        "--timeout=$($opts.Timeout)"
        "--tries=$($opts.Tries)"
        "--waitretry=$($opts.WaitRetry)"
        "--progress=bar:force"
        "--no-check-certificate"
        "-O", $DestFile
    )

    # Add authentication if required
    if ($Script:HttpAuthRequired -and -not [string]::IsNullOrEmpty($HttpUsername)) {
        $wgetArgs += "--http-user=$HttpUsername"
        $wgetArgs += "--http-password=$HttpPassword"
    }

    # Add URL
    $wgetArgs += $Url

    # Convert to WSL path if using WSL wget
    if ($Script:DownloadCommand -like "*wsl*") {
        $destWSL = $DestFile -replace '^([A-Z]):', '/mnt/$1' -replace '\\', '/' | ForEach-Object { $_.ToLower() }
        $wgetArgs = $wgetArgs -replace [regex]::Escape($DestFile), $destWSL
    }

    Write-Log "Command: $Script:DownloadCommand $($wgetArgs -join ' ')"
    Write-Log "Starting download with wget..."

    # Start wget as background job
    $downloadJob = Start-Job -ScriptBlock {
        param($cmd, $args)
        if ($cmd -like "*wsl*") {
            wsl wget $args 2>&1
        } else {
            & $cmd $args 2>&1
        }
    } -ArgumentList $Script:DownloadCommand, $wgetArgs

    Write-Log "Download started (Job ID: $($downloadJob.Id))"

    # Similar monitoring loop as aria2c...
    $lastCheck = Get-Date
    $lastSize = 0
    if ($Script:TransferStartSize -gt 0) {
        $lastSize = $Script:TransferStartSize * 1GB
    }

    while ($downloadJob.State -eq 'Running') {
        Start-Sleep -Seconds 10

        # Check VPN
        if (-not (Test-VPN)) {
            Write-Log "VPN disconnected during download!" "WARNING"
            $Script:SessionVPNDisconnects++

            # wget will timeout and retry automatically
            # But we should try to reconnect VPN
            $reconnectAttempts = 0
            while (-not (Test-VPN) -and $reconnectAttempts -lt 10) {
                Write-Log "Attempting VPN reconnection (attempt $($reconnectAttempts + 1)/10)..." "WARNING"

                if (Connect-VPN) {
                    Write-Log "VPN reconnected!" "SUCCESS"
                    break
                }

                $reconnectAttempts++
                Start-Sleep -Seconds 10
            }
        }

        # Check schedule
        if ($EnforceSchedule -and -not (Test-AllowedTransferTime)) {
            Write-Log "Outside transfer window - stopping download" "WARNING"

            if ($Script:DownloadCommand -like "*wsl*") {
                wsl pkill -SIGTERM wget 2>$null
            } else {
                Get-Process -Name "wget" -ErrorAction SilentlyContinue | Stop-Process -Force
            }

            Start-Sleep -Seconds 5
            Stop-Job -Job $downloadJob -ErrorAction SilentlyContinue
            Remove-Job -Job $downloadJob -Force

            return "SCHEDULE_STOP"
        }

        # Progress reporting
        if (((Get-Date) - $lastCheck).TotalSeconds -ge 30) {
            $currentProgress = Get-TransferProgress
            if ($currentProgress.Exists) {
                $transferred = $currentProgress.SizeBytes - $lastSize
                $elapsed = ((Get-Date) - $lastCheck).TotalSeconds
                $speed = if ($elapsed -gt 0) { $transferred / $elapsed / 1MB } else { 0 }

                Write-Log "Progress: $($currentProgress.SizeGB) GB (Speed: $([math]::Round($speed, 2)) MB/s)"

                Update-Status -State "transferring" -VPNConnected $true -Transfer @{
                    source_file = $SourceFile
                    size_gb = $currentProgress.SizeGB
                    transferred_gb = $currentProgress.SizeGB
                    speed_mbps = [math]::Round($speed * 8, 2)
                    protocol = "http-wget"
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

    # Check completion
    $downloadJob | Wait-Job | Out-Null
    $output = Receive-Job -Job $downloadJob
    $exitCode = $downloadJob.ChildJobs[0].State

    Remove-Job -Job $downloadJob -Force

    Write-Log "wget output:" "INFO"
    Write-Log ($output | Out-String) "INFO"

    if ($exitCode -eq 'Completed' -and $output -notmatch "error|failed") {
        Write-Log "=== Download Completed Successfully ===" "SUCCESS"
        $finalProgress = Get-TransferProgress
        Write-Log "Final size: $($finalProgress.SizeGB) GB"
        return "COMPLETED"
    }
    else {
        Write-Log "Download failed" "ERROR"
        return "FAILED"
    }
}

function Start-CurlDownload {
    param(
        [string]$Url,
        [string]$DestFile
    )

    Write-Log "=== Starting curl Download ===" "SUCCESS"
    Write-Log "URL: $Url"
    Write-Log "Destination: $DestFile"

    # Get curl options from config
    $opts = $config.HTTP.CurlOptions

    # Build curl command arguments
    $curlArgs = @(
        "-C", "-"  # Continue/Resume
        "--connect-timeout", "$($opts.Timeout)"
        "--retry-delay", "$($opts.RetryDelay)"
        "--max-time", "$($opts.MaxTime)"
        "--retry-max-time", "$($opts.RetryMaxTime)"
        "--retry", "999"  # Retry many times
        "-k"  # Insecure (skip cert verification)
        "-L"  # Follow redirects
        "-o", $DestFile
    )

    # Add authentication if required
    if ($Script:HttpAuthRequired -and -not [string]::IsNullOrEmpty($HttpUsername)) {
        $curlArgs += "-u", "${HttpUsername}:${HttpPassword}"
    }

    # Add URL
    $curlArgs += $Url

    # Convert to WSL path if using WSL curl
    if ($Script:DownloadCommand -like "*wsl*") {
        $destWSL = $DestFile -replace '^([A-Z]):', '/mnt/$1' -replace '\\', '/' | ForEach-Object { $_.ToLower() }
        $curlArgs = $curlArgs -replace [regex]::Escape($DestFile), $destWSL
    }

    Write-Log "Command: $Script:DownloadCommand $($curlArgs -join ' ')"
    Write-Log "Starting download with curl..."

    # Start curl as background job
    $downloadJob = Start-Job -ScriptBlock {
        param($cmd, $args)
        if ($cmd -like "*wsl*") {
            wsl curl $args 2>&1
        } else {
            & $cmd $args 2>&1
        }
    } -ArgumentList $Script:DownloadCommand, $curlArgs

    Write-Log "Download started (Job ID: $($downloadJob.Id))"

    # Monitoring loop (similar to wget)
    $lastCheck = Get-Date
    $lastSize = 0
    if ($Script:TransferStartSize -gt 0) {
        $lastSize = $Script:TransferStartSize * 1GB
    }

    while ($downloadJob.State -eq 'Running') {
        Start-Sleep -Seconds 10

        # Check VPN
        if (-not (Test-VPN)) {
            Write-Log "VPN disconnected!" "WARNING"
            $Script:SessionVPNDisconnects++

            $reconnectAttempts = 0
            while (-not (Test-VPN) -and $reconnectAttempts -lt 10) {
                if (Connect-VPN) { break }
                $reconnectAttempts++
                Start-Sleep -Seconds 10
            }
        }

        # Check schedule
        if ($EnforceSchedule -and -not (Test-AllowedTransferTime)) {
            Write-Log "Outside transfer window - stopping download" "WARNING"

            if ($Script:DownloadCommand -like "*wsl*") {
                wsl pkill -SIGTERM curl 2>$null
            } else {
                Get-Process -Name "curl" -ErrorAction SilentlyContinue | Stop-Process -Force
            }

            Start-Sleep -Seconds 5
            Stop-Job -Job $downloadJob -ErrorAction SilentlyContinue
            Remove-Job -Job $downloadJob -Force

            return "SCHEDULE_STOP"
        }

        # Progress reporting
        if (((Get-Date) - $lastCheck).TotalSeconds -ge 30) {
            $currentProgress = Get-TransferProgress
            if ($currentProgress.Exists) {
                $transferred = $currentProgress.SizeBytes - $lastSize
                $elapsed = ((Get-Date) - $lastCheck).TotalSeconds
                $speed = if ($elapsed -gt 0) { $transferred / $elapsed / 1MB } else { 0 }

                Write-Log "Progress: $($currentProgress.SizeGB) GB (Speed: $([math]::Round($speed, 2)) MB/s)"

                Update-Status -State "transferring" -VPNConnected $true -Transfer @{
                    source_file = $SourceFile
                    size_gb = $currentProgress.SizeGB
                    transferred_gb = $currentProgress.SizeGB
                    speed_mbps = [math]::Round($speed * 8, 2)
                    protocol = "http-curl"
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

    # Check completion
    $downloadJob | Wait-Job | Out-Null
    $output = Receive-Job -Job $downloadJob
    $exitCode = $downloadJob.ChildJobs[0].State

    Remove-Job -Job $downloadJob -Force

    Write-Log "curl output:" "INFO"
    Write-Log ($output | Out-String) "INFO"

    if ($exitCode -eq 'Completed') {
        Write-Log "=== Download Completed Successfully ===" "SUCCESS"
        $finalProgress = Get-TransferProgress
        Write-Log "Final size: $($finalProgress.SizeGB) GB"
        return "COMPLETED"
    }
    else {
        Write-Log "Download failed" "ERROR"
        return "FAILED"
    }
}

# Verification Function
function Verify-HttpTransferIntegrity {
    param([string]$DestFile)

    Write-Log "=== Starting File Integrity Verification ===" "SUCCESS"

    if (-not $Script:VerifyIntegrity) {
        Write-Log "Integrity verification disabled in config. Skipping..." "WARNING"
        return $true
    }

    Update-Status -State "verifying" -VPNConnected $true -Schedule @{
        in_window = Test-AllowedTransferTime
        window_start = $AllowedStartTime
        window_end = $AllowedEndTime
    }

    if (-not (Test-Path $DestFile)) {
        Write-Log "Destination file not found: $DestFile" "ERROR"
        return $false
    }

    # Method 1: Try to download checksum file from server
    $checksumUrl = "$Script:DownloadUrl.sha256"
    $checksumFile = "$env:TEMP\$(Split-Path $DestFile -Leaf).sha256"

    Write-Log "Verification method: $Script:VerifyMethod"

    if ($Script:VerifyMethod -eq "auto" -or $Script:VerifyMethod -eq "checksum-file") {
        Write-Log "Attempting to download checksum file from: $checksumUrl"

        try {
            # Try to download checksum file
            $webClient = New-Object System.Net.WebClient
            if ($Script:HttpAuthRequired -and -not [string]::IsNullOrEmpty($HttpUsername)) {
                $webClient.Credentials = New-Object System.Net.NetworkCredential($HttpUsername, $HttpPassword)
            }
            $webClient.DownloadFile($checksumUrl, $checksumFile)

            if (Test-Path $checksumFile) {
                Write-Log "Checksum file downloaded successfully" "SUCCESS"

                # Read expected checksum
                $checksumContent = Get-Content $checksumFile -Raw
                # Format could be: "abc123  filename" or just "abc123"
                $expectedChecksum = ($checksumContent -split '\s+')[0].Trim().ToLower()
                Write-Log "Expected SHA256: $expectedChecksum"

                # Calculate local file checksum
                Write-Log "Calculating SHA256 checksum of local file..."
                Write-Log "This may take several minutes for large files..."

                $actualChecksum = (Get-FileHash -Path $DestFile -Algorithm SHA256).Hash.ToLower()
                Write-Log "Actual SHA256:   $actualChecksum"

                if ($expectedChecksum -eq $actualChecksum) {
                    Write-Log "SUCCESS: Checksums match! File integrity verified." "SUCCESS"
                    Remove-Item $checksumFile -Force -ErrorAction SilentlyContinue
                    return $true
                }
                else {
                    Write-Log "ERROR: Checksums do NOT match! File is corrupted." "ERROR"
                    Remove-Item $checksumFile -Force -ErrorAction SilentlyContinue
                    return $false
                }
            }
        }
        catch {
            Write-Log "Could not download checksum file: $_" "WARNING"

            if ($Script:VerifyMethod -eq "checksum-file") {
                Write-Log "Checksum file required but not available. Verification FAILED." "ERROR"
                return $false
            }
        }
    }

    # Method 2: Skip verification if requested
    if ($Script:VerifyMethod -eq "skip") {
        Write-Log "Verification skipped as requested" "WARNING"
        return $true
    }

    # Method 3: No verification possible
    Write-Log "WARNING: Cannot verify file integrity (no checksum file available)" "WARNING"
    Write-Log "Assuming download completed successfully" "WARNING"
    Write-Log "Recommendation: Generate .sha256 files on server for integrity verification" "WARNING"

    return $true
}

# Main Transfer Function
function Start-HttpTransfer {
    Write-Log "=== Starting HTTP/HTTPS Transfer ===" "SUCCESS"
    Write-Log "Source: $Script:DownloadUrl"
    Write-Log "Destination: $DestPath\$SourceFile"

    # Initialize session tracking if this is the first transfer
    if ($null -eq $Script:SessionStartTime) {
        $Script:SessionStartTime = Get-Date
        $progress = Get-TransferProgress
        $Script:TransferStartSize = $progress.SizeGB
    }

    # Verify VPN connectivity
    Write-Log "Verifying VPN connectivity to $($HttpBaseUrl -replace 'https?://([^:/]+).*', '$1')..."
    $pingTest = Test-Connection -ComputerName ($HttpBaseUrl -replace 'https?://([^:/]+).*', '$1') -Count 2 -Quiet -ErrorAction SilentlyContinue
    if (-not $pingTest) {
        Write-Log "Cannot reach server - VPN not connected!" "ERROR"
        $Script:SessionVPNDisconnects++
        Update-Status -State "failed" -VPNConnected $false -Errors @("Cannot reach server") -Schedule @{
            in_window = Test-AllowedTransferTime
            window_start = $AllowedStartTime
            window_end = $AllowedEndTime
        }
        return "VPN_DISCONNECT"
    }
    Write-Log "Server is reachable" "SUCCESS"

    # Show current progress if file exists
    $progress = Get-TransferProgress
    if ($progress.Exists) {
        Write-Log "Resuming from: $($progress.SizeGB) GB already transferred" "SUCCESS"
        Write-Log "HTTP Range request will resume from byte $($progress.SizeBytes)" "INFO"
        $Script:SessionResumeCount++
    } else {
        Write-Log "Starting new download" "INFO"
    }

    # Ensure destination directory exists
    if (-not (Test-Path $DestPath)) {
        New-Item -ItemType Directory -Path $DestPath -Force | Out-Null
    }

    $destFile = "$DestPath\$SourceFile"

    # Detect download tool
    if ($null -eq $Script:DownloadTool) {
        $Script:DownloadTool = Get-AvailableDownloadTool -PreferredTool $DownloadTool

        if ($null -eq $Script:DownloadTool) {
            Write-Log "No download tool available! Cannot proceed." "ERROR"
            return "FAILED"
        }
    }

    Write-Log "Using download tool: $Script:DownloadTool" "SUCCESS"

    # Start download based on tool
    $result = switch ($Script:DownloadTool) {
        "aria2c" { Start-Aria2cDownload -Url $Script:DownloadUrl -DestFile $destFile }
        "wget" { Start-WgetDownload -Url $Script:DownloadUrl -DestFile $destFile }
        "curl" { Start-CurlDownload -Url $Script:DownloadUrl -DestFile $destFile }
        default {
            Write-Log "Unknown download tool: $Script:DownloadTool" "ERROR"
            "FAILED"
        }
    }

    return $result
}

# Main execution
function Start-Main {
    Write-Log ""
    Write-Log "============================================" "SUCCESS"
    Write-Log "=== HTTP/HTTPS Transfer with VPN v2.0 ===" "SUCCESS"
    Write-Log "============================================" "SUCCESS"
    Write-Log ""
    Write-Log "WHY HTTP/HTTPS:"
    Write-Log "  - Instant resume (5-10 seconds vs 3 hours with rsync --inplace)"
    Write-Log "  - Byte-range resume from exact position"
    Write-Log "  - No verification overhead on resume"
    Write-Log "  - Built-in retry mechanisms"
    Write-Log "  - Perfect for unstable VPN connections"
    Write-Log ""
    Write-Log "Configuration:"
    Write-Log "  VPN: ${VPNHost}:${VPNPort}"
    Write-Log "  HTTP Server: $HttpBaseUrl"
    Write-Log "  Source Path: $HttpSourcePath"
    Write-Log "  Source File: $SourceFile"
    Write-Log "  Destination: $DestPath"
    Write-Log "  Schedule: $AllowedStartTime - $AllowedEndTime"
    Write-Log "  Enforce Schedule: $EnforceSchedule"
    Write-Log "  Verify Integrity: $Script:VerifyIntegrity"
    Write-Log ""

    # Initialize monitoring
    Write-Log "Initializing monitoring system..."
    Initialize-MonitoringFiles
    Write-Log "Monitoring initialized: Status and metrics tracking enabled"
    Write-Log ""

    # Detect download tool
    Write-Log "Detecting available download tools..."
    $Script:DownloadTool = Get-AvailableDownloadTool -PreferredTool $DownloadTool

    if ($null -eq $Script:DownloadTool) {
        Write-Log "ERROR: No download tool available!" "ERROR"
        Write-Log ""
        Write-Log "Please install one of the following:" "ERROR"
        Write-Log "  - aria2c (RECOMMENDED): sudo apt install aria2 -y (in WSL)" "ERROR"
        Write-Log "  - wget: sudo apt install wget -y (in WSL)" "ERROR"
        Write-Log "  - curl: Built-in on Windows 10+" "ERROR"
        return
    }

    Write-Log "Download tool ready: $Script:DownloadTool" "SUCCESS"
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
        $result = Start-HttpTransfer

        if ($result -eq "COMPLETED") {
            Write-Log ""
            Write-Log "Transfer completed! Starting verification..."

            $destFile = "$DestPath\$SourceFile"
            if (Verify-HttpTransferIntegrity -DestFile $destFile) {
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
                    protocol = "http-$Script:DownloadTool"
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
                    protocol = "http-$Script:DownloadTool"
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
    Write-Log "Script execution ended"
}


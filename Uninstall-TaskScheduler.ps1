# Uninstall-TaskScheduler.ps1
# Completely removes the Auto-Download Task Scheduler task
# Stops all running processes and unregisters the scheduled task

param(
    # Override configuration file path
    [string]$ConfigFile = "",

    # Optional parameter overrides
    [string]$TaskName = "",

    # Force removal without confirmation
    [switch]$Force,

    # Also remove credential file
    [switch]$RemoveCredentials,

    # Also remove log files
    [switch]$RemoveLogs
)

# Load Configuration
function Load-Configuration {
    param([string]$ConfigPath)

    if ([string]::IsNullOrEmpty($ConfigPath)) {
        $ConfigPath = Join-Path $PSScriptRoot "config.json"
    }

    if (Test-Path $ConfigPath) {
        try {
            return Get-Content $ConfigPath -Raw | ConvertFrom-Json
        }
        catch {
            Write-Host "WARNING: Failed to parse configuration file" -ForegroundColor Yellow
            return $null
        }
    }
    else {
        Write-Host "WARNING: Configuration file not found: $ConfigPath" -ForegroundColor Yellow
        return $null
    }
}

# Requires Administrator privileges
if (-not ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    Write-Host "ERROR: This script requires Administrator privileges" -ForegroundColor Red
    Write-Host "Please run PowerShell as Administrator and try again" -ForegroundColor Yellow
    exit 1
}

Write-Host "============================================" -ForegroundColor Cyan
Write-Host "Uninstall Auto-Download Task Scheduler" -ForegroundColor Cyan
Write-Host "============================================" -ForegroundColor Cyan
Write-Host ""

# Load config and apply overrides
$config = Load-Configuration -ConfigPath $ConfigFile

if ($config -and [string]::IsNullOrEmpty($TaskName)) {
    $TaskName = $config.Settings.TaskName
}

if ([string]::IsNullOrEmpty($TaskName)) {
    $TaskName = "AutoDownloadWithVPN"
    Write-Host "WARNING: Using default task name: $TaskName" -ForegroundColor Yellow
}

$scriptDir = $PSScriptRoot
$stopScript = Join-Path $scriptDir "Stop-AutoDownload.ps1"

# Step 1: Stop all running processes
Write-Host "Step 1: Stopping all running processes..." -ForegroundColor Yellow
Write-Host ""

if (Test-Path $stopScript) {
    & $stopScript -Force
} else {
    Write-Host "WARNING: Stop script not found: $stopScript" -ForegroundColor Yellow
    Write-Host "Skipping process termination. Manual cleanup may be required." -ForegroundColor Yellow
}

Write-Host ""

# Step 2: Remove scheduled task
Write-Host "Step 2: Removing scheduled task..." -ForegroundColor Yellow

$existingTask = Get-ScheduledTask -TaskName $TaskName -ErrorAction SilentlyContinue

if (-not $existingTask) {
    Write-Host "  Task '$TaskName' not found - nothing to remove" -ForegroundColor Yellow
} else {
    Write-Host "  Found task: $TaskName" -ForegroundColor White

    if (-not $Force) {
        Write-Host ""
        $confirmation = Read-Host "Remove scheduled task '$TaskName'? (Y/N)"
        if ($confirmation -ne 'Y' -and $confirmation -ne 'y') {
            Write-Host "Operation cancelled." -ForegroundColor Yellow
            exit 0
        }
    }

    try {
        Unregister-ScheduledTask -TaskName $TaskName -Confirm:$false -ErrorAction Stop
        Write-Host "  [SUCCESS] Scheduled task removed" -ForegroundColor Green
    }
    catch {
        Write-Host "  [ERROR] Failed to remove scheduled task: $_" -ForegroundColor Red
    }
}

Write-Host ""

# Step 3: Optional - Remove credentials
if ($RemoveCredentials) {
    Write-Host "Step 3: Removing credential file..." -ForegroundColor Yellow

    $credFile = if ($config) { $config.VPN.CredentialFile } else { "C:\Scripts\rsync_credentials.xml" }

    if (Test-Path $credFile) {
        try {
            Remove-Item $credFile -Force -ErrorAction Stop
            Write-Host "  [SUCCESS] Credential file removed: $credFile" -ForegroundColor Green
        }
        catch {
            Write-Host "  [ERROR] Failed to remove credential file: $_" -ForegroundColor Red
        }
    } else {
        Write-Host "  Credential file not found: $credFile" -ForegroundColor Yellow
    }

    Write-Host ""
}

# Step 4: Optional - Remove logs
if ($RemoveLogs) {
    Write-Host "Step 4: Removing log files..." -ForegroundColor Yellow

    $logDir = if ($config) { $config.Paths.LogDirectory } else { "C:\Logs" }

    if (Test-Path $logDir) {
        $logFiles = Get-ChildItem $logDir -Filter "rsync_*.log" -ErrorAction SilentlyContinue

        if ($logFiles) {
            $removedCount = 0
            foreach ($logFile in $logFiles) {
                try {
                    Remove-Item $logFile.FullName -Force -ErrorAction Stop
                    $removedCount++
                }
                catch {
                    Write-Host "  [ERROR] Failed to remove: $($logFile.Name)" -ForegroundColor Red
                }
            }
            Write-Host "  [SUCCESS] Removed $removedCount log file(s)" -ForegroundColor Green
        } else {
            Write-Host "  No log files found in: $logDir" -ForegroundColor Yellow
        }

        # Also remove status and metrics files
        $statusFile = Join-Path $logDir "rsync_status.json"
        $metricsFile = Join-Path $logDir "rsync_metrics.json"

        foreach ($file in @($statusFile, $metricsFile)) {
            if (Test-Path $file) {
                try {
                    Remove-Item $file -Force -ErrorAction Stop
                    Write-Host "  [SUCCESS] Removed: $(Split-Path $file -Leaf)" -ForegroundColor Green
                }
                catch {
                    Write-Host "  [ERROR] Failed to remove: $(Split-Path $file -Leaf)" -ForegroundColor Red
                }
            }
        }
    } else {
        Write-Host "  Log directory not found: $logDir" -ForegroundColor Yellow
    }

    Write-Host ""
}

# Summary
Write-Host "============================================" -ForegroundColor Cyan
Write-Host "Uninstall Complete" -ForegroundColor Cyan
Write-Host "============================================" -ForegroundColor Cyan
Write-Host ""
Write-Host "The Auto-Download Task Scheduler has been removed." -ForegroundColor Green
Write-Host ""

if (-not $RemoveCredentials) {
    Write-Host "NOTE: Credential file was NOT removed" -ForegroundColor Yellow
    Write-Host "  To remove credentials, run:" -ForegroundColor White
    Write-Host "    .\Uninstall-TaskScheduler.ps1 -RemoveCredentials" -ForegroundColor Gray
    Write-Host ""
}

if (-not $RemoveLogs) {
    Write-Host "NOTE: Log files were NOT removed" -ForegroundColor Yellow
    Write-Host "  To remove logs, run:" -ForegroundColor White
    Write-Host "    .\Uninstall-TaskScheduler.ps1 -RemoveLogs" -ForegroundColor Gray
    Write-Host ""
}

Write-Host "To reinstall, run: .\Install-TaskScheduler.ps1" -ForegroundColor Cyan
Write-Host ""

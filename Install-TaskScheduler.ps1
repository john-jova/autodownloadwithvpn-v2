# Install-TaskScheduler.ps1
# Automatically creates a Windows Task Scheduler task to run the auto download system
# The task will run daily at configured time

param(
    # Override configuration file path
    [string]$ConfigFile = "",

    # Optional parameter overrides
    [string]$TaskName = "",
    [string]$TaskDescription = "Automatically starts rsync transfer and monitoring server daily",
    [string]$StartTime = "",
    [string]$SourceFile = "",
    [switch]$Force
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
            Write-Host "ERROR: Failed to parse configuration file" -ForegroundColor Red
            throw
        }
    }
    else {
        Write-Host "ERROR: Configuration file not found: $ConfigPath" -ForegroundColor Red
        Write-Host "See CONFIG_SETUP.md for setup instructions" -ForegroundColor Yellow
        throw "Configuration file not found"
    }
}

# Load config and apply overrides
$config = Load-Configuration -ConfigPath $ConfigFile

if ([string]::IsNullOrEmpty($TaskName)) { $TaskName = $config.Settings.TaskName }
if ([string]::IsNullOrEmpty($StartTime)) { $StartTime = $config.Schedule.TaskSchedulerStartTime }
if ([string]::IsNullOrEmpty($SourceFile)) { $SourceFile = $config.Transfer.SourceFile }

# Requires Administrator privileges
if (-not ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    Write-Host "ERROR: This script requires Administrator privileges" -ForegroundColor Red
    Write-Host "Please run PowerShell as Administrator and try again" -ForegroundColor Yellow
    exit 1
}

$scriptDir = $PSScriptRoot
$masterScript = Join-Path $scriptDir "Start-AutoDownload.ps1"

# Verify master script exists
if (-not (Test-Path $masterScript)) {
    Write-Host "ERROR: Master script not found: $masterScript" -ForegroundColor Red
    exit 1
}

Write-Host "============================================" -ForegroundColor Cyan
Write-Host "Task Scheduler Installation" -ForegroundColor Cyan
Write-Host "============================================" -ForegroundColor Cyan
Write-Host ""

# Check if task already exists
$existingTask = Get-ScheduledTask -TaskName $TaskName -ErrorAction SilentlyContinue

if ($existingTask -and -not $Force) {
    Write-Host "Task '$TaskName' already exists!" -ForegroundColor Yellow
    Write-Host ""
    Write-Host "Options:" -ForegroundColor Yellow
    Write-Host "  1. Use -Force to overwrite the existing task" -ForegroundColor White
    Write-Host "  2. Delete the task manually: Unregister-ScheduledTask -TaskName '$TaskName'" -ForegroundColor White
    Write-Host ""
    exit 1
}

if ($existingTask -and $Force) {
    Write-Host "Removing existing task '$TaskName'..." -ForegroundColor Yellow
    Unregister-ScheduledTask -TaskName $TaskName -Confirm:$false
    Write-Host "  Task removed" -ForegroundColor Green
    Write-Host ""
}

# Create task action
Write-Host "Creating scheduled task..." -ForegroundColor Cyan
Write-Host "  Task Name: $TaskName" -ForegroundColor White
Write-Host "  Description: $TaskDescription" -ForegroundColor White
Write-Host "  Start Time: $StartTime daily" -ForegroundColor White
Write-Host "  Script: $masterScript" -ForegroundColor White
Write-Host ""

# Build arguments for the PowerShell script
$arguments = "-NoProfile -ExecutionPolicy Bypass -File `"$masterScript`" -SourceFile `"$SourceFile`""

# Create task action
$action = New-ScheduledTaskAction `
    -Execute "PowerShell.exe" `
    -Argument $arguments `
    -WorkingDirectory $scriptDir

# Create task trigger (daily at specified time)
$trigger = New-ScheduledTaskTrigger -Daily -At $StartTime

# Create task settings
$settings = New-ScheduledTaskSettingsSet `
    -AllowStartIfOnBatteries `
    -DontStopIfGoingOnBatteries `
    -StartWhenAvailable `
    -RunOnlyIfNetworkAvailable `
    -MultipleInstances IgnoreNew

# Get current user
$principal = New-ScheduledTaskPrincipal `
    -UserId $env:USERNAME `
    -LogonType Interactive `
    -RunLevel Highest

# Register the task
try {
    Register-ScheduledTask `
        -TaskName $TaskName `
        -Description $TaskDescription `
        -Action $action `
        -Trigger $trigger `
        -Settings $settings `
        -Principal $principal `
        -Force | Out-Null

    Write-Host "SUCCESS: Task '$TaskName' created successfully!" -ForegroundColor Green
    Write-Host ""
    Write-Host "Task Details:" -ForegroundColor Cyan
    Write-Host "  - Runs daily at $StartTime" -ForegroundColor White
    Write-Host "  - User: $env:USERNAME" -ForegroundColor White
    Write-Host "  - Script: $masterScript" -ForegroundColor White
    Write-Host ""
    Write-Host "Next Steps:" -ForegroundColor Yellow
    Write-Host "  1. Verify credentials are saved at: C:\Scripts\rsync_credentials.xml" -ForegroundColor White
    Write-Host "  2. Test the task manually:" -ForegroundColor White
    Write-Host "     Start-ScheduledTask -TaskName '$TaskName'" -ForegroundColor Gray
    Write-Host "  3. View task status:" -ForegroundColor White
    Write-Host "     Get-ScheduledTask -TaskName '$TaskName' | Get-ScheduledTaskInfo" -ForegroundColor Gray
    Write-Host "  4. Open Task Scheduler GUI to verify:" -ForegroundColor White
    Write-Host "     taskschd.msc" -ForegroundColor Gray
    Write-Host ""
    Write-Host "To remove the task:" -ForegroundColor Yellow
    Write-Host "  Unregister-ScheduledTask -TaskName '$TaskName' -Confirm:`$false" -ForegroundColor Gray
    Write-Host ""
}
catch {
    Write-Host "ERROR: Failed to create scheduled task" -ForegroundColor Red
    Write-Host "Error: $_" -ForegroundColor Red
    exit 1
}

# Display task information
Write-Host "Task successfully installed!" -ForegroundColor Green
Write-Host ""
Write-Host "You can now:" -ForegroundColor Cyan
Write-Host "  - Wait for tomorrow at $StartTime for automatic start" -ForegroundColor White
Write-Host "  - Or test it now: Start-ScheduledTask -TaskName '$TaskName'" -ForegroundColor White
Write-Host ""

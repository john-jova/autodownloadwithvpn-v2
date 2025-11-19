# Stop-AutoDownload.ps1
# Stops all running auto-download background processes
# Supports both rsync and HTTP/HTTPS download protocols
# This script kills PowerShell processes and download tools (aria2c, wget, curl, rsync)

param(
    [switch]$Force,
    [switch]$Verbose
)

Write-Host "============================================" -ForegroundColor Cyan
Write-Host "Stop Auto-Download System" -ForegroundColor Cyan
Write-Host "============================================" -ForegroundColor Cyan
Write-Host ""

$scriptDir = $PSScriptRoot

# List of script names to stop
$scriptsToStop = @(
    "RsyncTransferWithVPN.ps1",
    "HttpTransferWithVPN.ps1",
    "Start-MonitoringServer.ps1",
    "Start-AutoDownload.ps1",
    "Start-RsyncTransfer-Background.ps1",
    "Start-HttpTransfer-Background.ps1",
    "Start-MonitoringServer-Background.ps1"
)

$stoppedProcesses = 0
$errorCount = 0

# Function to get PowerShell processes running our scripts
function Get-AutoDownloadProcesses {
    $processes = @()

    foreach ($scriptName in $scriptsToStop) {
        $scriptPath = Join-Path $scriptDir $scriptName

        # Find PowerShell processes with matching command line
        $procs = Get-WmiObject Win32_Process -Filter "Name='powershell.exe'" | Where-Object {
            $cmdLine = $_.CommandLine
            if ($cmdLine) {
                $cmdLine -like "*$scriptName*"
            }
        }

        if ($procs) {
            foreach ($proc in $procs) {
                $processes += [PSCustomObject]@{
                    ProcessId = $proc.ProcessId
                    ScriptName = $scriptName
                    CommandLine = $proc.CommandLine
                    CreationDate = $proc.CreationDate
                }
            }
        }
    }

    return $processes
}

Write-Host "Searching for running auto-download processes..." -ForegroundColor Yellow

$runningProcesses = Get-AutoDownloadProcesses

if ($runningProcesses.Count -eq 0) {
    Write-Host "No auto-download processes are currently running." -ForegroundColor Green
    Write-Host ""
    exit 0
}

Write-Host "Found $($runningProcesses.Count) process(es) to stop:" -ForegroundColor Yellow
Write-Host ""

foreach ($proc in $runningProcesses) {
    Write-Host "  [PID: $($proc.ProcessId)] $($proc.ScriptName)" -ForegroundColor White
    if ($Verbose) {
        Write-Host "    Command: $($proc.CommandLine)" -ForegroundColor Gray
    }
}

Write-Host ""

if (-not $Force) {
    $confirmation = Read-Host "Stop these processes? (Y/N)"
    if ($confirmation -ne 'Y' -and $confirmation -ne 'y') {
        Write-Host "Operation cancelled." -ForegroundColor Yellow
        exit 0
    }
}

Write-Host ""
Write-Host "Stopping processes..." -ForegroundColor Yellow

foreach ($proc in $runningProcesses) {
    try {
        Stop-Process -Id $proc.ProcessId -Force -ErrorAction Stop
        Write-Host "  [SUCCESS] Stopped PID $($proc.ProcessId) - $($proc.ScriptName)" -ForegroundColor Green
        $stoppedProcesses++
    }
    catch {
        Write-Host "  [ERROR] Failed to stop PID $($proc.ProcessId) - $($proc.ScriptName)" -ForegroundColor Red
        Write-Host "    Error: $_" -ForegroundColor Red
        $errorCount++
    }
}

Write-Host ""
Write-Host "============================================" -ForegroundColor Cyan
Write-Host "Summary" -ForegroundColor Cyan
Write-Host "============================================" -ForegroundColor Cyan
Write-Host "  Stopped: $stoppedProcesses process(es)" -ForegroundColor Green
if ($errorCount -gt 0) {
    Write-Host "  Errors: $errorCount" -ForegroundColor Red
}
Write-Host ""

# Also stop any orphaned download tool processes
$downloadTools = @("rsync", "aria2c", "wget", "curl")
$orphanedProcesses = @()

foreach ($tool in $downloadTools) {
    $toolProcesses = Get-Process -Name $tool -ErrorAction SilentlyContinue
    if ($toolProcesses) {
        $orphanedProcesses += $toolProcesses
    }
}

if ($orphanedProcesses.Count -gt 0) {
    Write-Host "Found $($orphanedProcesses.Count) download tool process(es) still running:" -ForegroundColor Yellow
    foreach ($proc in $orphanedProcesses) {
        Write-Host "  [PID: $($proc.Id)] $($proc.ProcessName)" -ForegroundColor Gray
    }
    Write-Host ""

    if ($Force) {
        Write-Host "Stopping download tool processes..." -ForegroundColor Yellow
        foreach ($proc in $orphanedProcesses) {
            try {
                Stop-Process -Id $proc.Id -Force -ErrorAction Stop
                Write-Host "  [SUCCESS] Stopped PID $($proc.Id) - $($proc.ProcessName)" -ForegroundColor Green
            }
            catch {
                Write-Host "  [ERROR] Failed to stop PID $($proc.Id) - $($proc.ProcessName)" -ForegroundColor Red
            }
        }
    } else {
        Write-Host "Use -Force to also stop download tool processes" -ForegroundColor Yellow
    }
    Write-Host ""
}

# Also try to kill WSL download processes
Write-Host "Stopping WSL download processes..." -ForegroundColor Yellow
foreach ($tool in $downloadTools) {
    try {
        wsl pkill -SIGTERM $tool 2>$null
    }
    catch {
        # Silently ignore errors
    }
}

if ($stoppedProcesses -gt 0) {
    Write-Host "All auto-download processes have been stopped." -ForegroundColor Green
}
else {
    Write-Host "No processes were stopped." -ForegroundColor Yellow
}
Write-Host ""

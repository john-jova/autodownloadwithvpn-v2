# Monitoring.psm1
# Status and Metrics Management Module for Rsync Transfer Monitoring

# Load Configuration
function Get-MonitoringConfig {
    $configPath = Join-Path $PSScriptRoot "config.json"
    if (Test-Path $configPath) {
        try {
            return Get-Content $configPath -Raw | ConvertFrom-Json
        }
        catch {
            Write-Warning "Failed to parse configuration file, using defaults"
        }
    }
    return $null
}

# Load config and set defaults
$config = Get-MonitoringConfig
if ($config) {
    $Script:StatusFile = $config.Paths.StatusFile
    $Script:MetricsFile = $config.Paths.MetricsFile
    $Script:MaxMetricsHistory = $config.Settings.MaxMetricsHistory
}
else {
    # Fallback defaults
    $Script:StatusFile = "C:\Logs\rsync_status.json"
    $Script:MetricsFile = "C:\Logs\rsync_metrics.json"
    $Script:MaxMetricsHistory = 100
}

# Status Schema
# {
#   "timestamp": "2025-11-14T10:30:00Z",
#   "state": "transferring|idle|connecting|verifying|completed|failed",
#   "vpn_connected": true|false,
#   "transfer": {
#     "source_file": "filename.vbk",
#     "size_gb": 150.5,
#     "transferred_gb": 45.2,
#     "progress_percent": 30.0,
#     "speed_mbps": 12.5,
#     "eta_minutes": 120,
#     "start_time": "2025-11-14T08:00:00Z",
#     "last_update": "2025-11-14T10:30:00Z"
#   },
#   "schedule": {
#     "in_window": true,
#     "window_start": "08:00",
#     "window_end": "02:00"
#   },
#   "errors": []
# }

# Metrics Schema (array of sessions)
# [
#   {
#     "session_id": "20251114_080000",
#     "start_time": "2025-11-14T08:00:00Z",
#     "end_time": "2025-11-14T12:00:00Z",
#     "duration_minutes": 240,
#     "source_file": "filename.vbk",
#     "size_gb": 150.5,
#     "status": "completed|failed|interrupted",
#     "avg_speed_mbps": 10.5,
#     "vpn_disconnects": 2,
#     "resume_count": 3,
#     "verified": true
#   }
# ]

function Initialize-MonitoringFiles {
    <#
    .SYNOPSIS
    Initialize monitoring files if they don't exist
    #>

    # Ensure directory exists
    $logDir = Split-Path $Script:StatusFile -Parent
    if (-not (Test-Path $logDir)) {
        New-Item -ItemType Directory -Path $logDir -Force | Out-Null
    }

    # Initialize status file
    if (-not (Test-Path $Script:StatusFile)) {
        $initialStatus = @{
            timestamp = (Get-Date).ToUniversalTime().ToString("o")
            state = "idle"
            vpn_connected = $false
            transfer = $null
            schedule = $null
            errors = @()
        }
        $initialStatus | ConvertTo-Json -Depth 10 | Set-Content $Script:StatusFile
    }

    # Initialize metrics file
    if (-not (Test-Path $Script:MetricsFile)) {
        @() | ConvertTo-Json | Set-Content $Script:MetricsFile
    }
}

function Update-Status {
    <#
    .SYNOPSIS
    Update the current status file
    #>
    param(
        [Parameter(Mandatory=$true)]
        [ValidateSet("transferring", "idle", "connecting", "verifying", "completed", "failed", "paused")]
        [string]$State,

        [bool]$VPNConnected = $false,

        [hashtable]$Transfer = $null,

        [hashtable]$Schedule = $null,

        [string[]]$Errors = @()
    )

    try {
        $status = @{
            timestamp = (Get-Date).ToUniversalTime().ToString("o")
            state = $State
            vpn_connected = $VPNConnected
            transfer = $Transfer
            schedule = $Schedule
            errors = $Errors
        }

        $status | ConvertTo-Json -Depth 10 | Set-Content $Script:StatusFile -ErrorAction Stop
    }
    catch {
        Write-Warning "Failed to update status file: $_"
    }
}

function Get-CurrentStatus {
    <#
    .SYNOPSIS
    Read the current status from file
    #>
    try {
        if (Test-Path $Script:StatusFile) {
            return Get-Content $Script:StatusFile -Raw | ConvertFrom-Json
        }
    }
    catch {
        Write-Warning "Failed to read status file: $_"
    }
    return $null
}

function Add-MetricsSession {
    <#
    .SYNOPSIS
    Add a completed transfer session to metrics history
    #>
    param(
        [Parameter(Mandatory=$true)]
        [hashtable]$Session
    )

    try {
        # Read existing metrics
        $metrics = @()
        if (Test-Path $Script:MetricsFile) {
            $content = Get-Content $Script:MetricsFile -Raw
            if ($content) {
                $metrics = $content | ConvertFrom-Json
                if ($metrics -isnot [Array]) {
                    $metrics = @($metrics)
                }
            }
        }

        # Add new session
        $metrics += $Session

        # Keep only last N sessions
        if ($metrics.Count -gt $Script:MaxMetricsHistory) {
            $metrics = $metrics[-$Script:MaxMetricsHistory..-1]
        }

        # Save
        $metrics | ConvertTo-Json -Depth 10 | Set-Content $Script:MetricsFile
    }
    catch {
        Write-Warning "Failed to add metrics session: $_"
    }
}

function Get-Metrics {
    <#
    .SYNOPSIS
    Get metrics history
    #>
    param(
        [int]$Last = 0  # 0 = all, N = last N sessions
    )

    try {
        if (Test-Path $Script:MetricsFile) {
            $content = Get-Content $Script:MetricsFile -Raw
            if ($content) {
                $metrics = $content | ConvertFrom-Json

                if ($Last -gt 0 -and $metrics.Count -gt $Last) {
                    return $metrics[-$Last..-1]
                }

                return $metrics
            }
        }
    }
    catch {
        Write-Warning "Failed to read metrics file: $_"
    }
    return @()
}

function Get-MetricsSummary {
    <#
    .SYNOPSIS
    Get summary statistics from metrics
    #>
    try {
        $metrics = Get-Metrics

        if ($metrics.Count -eq 0) {
            return @{
                total_sessions = 0
                completed = 0
                failed = 0
                total_data_gb = 0
                avg_speed_mbps = 0
            }
        }

        $completed = @($metrics | Where-Object { $_.status -eq "completed" })
        $failed = @($metrics | Where-Object { $_.status -eq "failed" -or $_.status -eq "interrupted" })

        return @{
            total_sessions = $metrics.Count
            completed = $completed.Count
            failed = $failed.Count
            total_data_gb = ($metrics | Measure-Object -Property size_gb -Sum).Sum
            avg_speed_mbps = if ($completed.Count -gt 0) {
                ($completed | Measure-Object -Property avg_speed_mbps -Average).Average
            } else { 0 }
        }
    }
    catch {
        Write-Warning "Failed to calculate metrics summary: $_"
        return $null
    }
}

# Export functions
Export-ModuleMember -Function @(
    'Initialize-MonitoringFiles',
    'Update-Status',
    'Get-CurrentStatus',
    'Add-MetricsSession',
    'Get-Metrics',
    'Get-MetricsSummary'
)

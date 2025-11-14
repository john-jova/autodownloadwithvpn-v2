# Start-MonitoringServer.ps1
# Simple HTTP server for Rsync Transfer Monitoring Dashboard

param(
    # Override configuration file path
    [string]$ConfigFile = "",

    # Optional parameter overrides
    [int]$Port = 0,
    [string]$LogPath = "",
    [int]$LogTailLines = 0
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
            Write-Warning "Failed to parse configuration file, using defaults"
        }
    }
    return $null
}

# Load config and apply overrides
$config = Load-Configuration -ConfigPath $ConfigFile

if ($config) {
    if ($Port -eq 0) { $Port = $config.Monitoring.Port }
    if ($LogTailLines -eq 0) { $LogTailLines = $config.Monitoring.LogTailLines }
    if ([string]::IsNullOrEmpty($LogPath)) {
        $LogPath = Join-Path $config.Paths.LogDirectory "rsync_transfer_$(Get-Date -Format 'yyyyMMdd').log"
    }
}
else {
    # Fallback defaults
    if ($Port -eq 0) { $Port = 8080 }
    if ($LogTailLines -eq 0) { $LogTailLines = 100 }
    if ([string]::IsNullOrEmpty($LogPath)) {
        $LogPath = "C:\Logs\rsync_transfer_$(Get-Date -Format 'yyyyMMdd').log"
    }
}

# Import monitoring module
$monitoringModulePath = Join-Path $PSScriptRoot "Monitoring.psm1"
Import-Module $monitoringModulePath -Force

Write-Host "============================================" -ForegroundColor Cyan
Write-Host "  Rsync Transfer Monitoring Server" -ForegroundColor Cyan
Write-Host "============================================" -ForegroundColor Cyan
Write-Host ""
Write-Host "Starting HTTP server on http://localhost:$Port" -ForegroundColor Green
Write-Host ""
Write-Host "Available endpoints:" -ForegroundColor Yellow
Write-Host "  http://localhost:$Port/                - Dashboard" -ForegroundColor White
Write-Host "  http://localhost:$Port/api/status      - Current status (JSON)" -ForegroundColor White
Write-Host "  http://localhost:$Port/api/metrics     - Historical metrics (JSON)" -ForegroundColor White
Write-Host "  http://localhost:$Port/api/summary     - Metrics summary (JSON)" -ForegroundColor White
Write-Host "  http://localhost:$Port/api/logs        - Recent log entries (JSON)" -ForegroundColor White
Write-Host "  http://localhost:$Port/shutdown        - Stop server" -ForegroundColor White
Write-Host ""
Write-Host "To stop server: Visit http://localhost:$Port/shutdown or press Ctrl+C" -ForegroundColor Yellow
Write-Host ""

# Initialize monitoring files
Initialize-MonitoringFiles

# Create HTTP listener
$listener = New-Object System.Net.HttpListener
$listener.Prefixes.Add("http://localhost:$Port/")
$listener.Prefixes.Add("http://127.0.0.1:$Port/")

# Variable to track if server should stop
$script:shouldStop = $false

try {
    $listener.Start()
    Write-Host "Server started successfully!" -ForegroundColor Green
    Write-Host "Listening for requests..." -ForegroundColor Cyan
    Write-Host ""

    while ($listener.IsListening -and -not $script:shouldStop) {
        # Get context - this is a blocking call
        $context = $listener.GetContext()
        $request = $context.Request
        $response = $context.Response

        $timestamp = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
        Write-Host "[$timestamp] $($request.HttpMethod) $($request.Url.PathAndQuery)" -ForegroundColor Gray

        # Set CORS headers
        $response.AddHeader("Access-Control-Allow-Origin", "*")
        $response.AddHeader("Access-Control-Allow-Methods", "GET, OPTIONS")
        $response.AddHeader("Access-Control-Allow-Headers", "Content-Type")

        # Disable caching for API responses
        $response.AddHeader("Cache-Control", "no-cache, no-store, must-revalidate")
        $response.AddHeader("Pragma", "no-cache")
        $response.AddHeader("Expires", "0")

        # Handle OPTIONS request (CORS preflight)
        if ($request.HttpMethod -eq "OPTIONS") {
            $response.StatusCode = 200
            $response.Close()
            continue
        }

        # Route handling
        $path = $request.Url.AbsolutePath
        $content = ""
        $contentType = "application/json"

        try {
            Write-Host "  Processing: $path" -ForegroundColor DarkGray
            switch -Regex ($path) {
                '^/$' {
                    # Serve dashboard HTML
                    $dashboardPath = Join-Path $PSScriptRoot "dashboard.html"
                    if (Test-Path $dashboardPath) {
                        $content = Get-Content $dashboardPath -Raw
                        $contentType = "text/html"
                    } else {
                        $content = "<html><body><h1>Dashboard not found</h1><p>Please create dashboard.html</p></body></html>"
                        $contentType = "text/html"
                    }
                }

                '^/api/status$' {
                    # Get current status
                    $status = Get-CurrentStatus
                    if ($null -eq $status) {
                        $status = @{
                            timestamp = (Get-Date).ToUniversalTime().ToString("o")
                            state = "idle"
                            vpn_connected = $false
                            transfer = $null
                            schedule = $null
                            errors = @()
                        }
                    }
                    $content = $status | ConvertTo-Json -Depth 10
                }

                '^/api/metrics$' {
                    # Get metrics history
                    $last = if ($request.QueryString["last"]) {
                        [int]$request.QueryString["last"]
                    } else { 0 }

                    $metrics = Get-Metrics -Last $last
                    # Ensure metrics is an array (handle null/empty cases)
                    if ($null -eq $metrics -or $metrics.Count -eq 0) {
                        $content = "[]"
                    } else {
                        $content = $metrics | ConvertTo-Json -Depth 10 -AsArray
                    }
                }

                '^/api/summary$' {
                    # Get metrics summary
                    $summary = Get-MetricsSummary
                    if ($null -eq $summary) {
                        $summary = @{
                            total_sessions = 0
                            completed = 0
                            failed = 0
                            total_data_gb = 0
                            avg_speed_mbps = 0
                        }
                    }
                    $content = $summary | ConvertTo-Json -Depth 10
                }

                '^/api/logs$' {
                    # Get recent log entries - simplified to avoid hanging
                    try {
                        Write-Host "    Logs requested - returning minimal data to avoid blocking" -ForegroundColor DarkGray

                        # For now, just return empty logs to keep server responsive
                        # Reading large log files that are being actively written causes hangs
                        # TODO: Implement background job to read logs asynchronously

                        $content = @{
                            lines = @("Logs disabled - file reading causes server hangs when file is being written")
                            count = 1
                            note = "Enable logs by implementing async file reading"
                        } | ConvertTo-Json -Compress

                        Write-Host "    Returned placeholder response" -ForegroundColor DarkGray
                    }
                    catch {
                        Write-Host "Error processing logs: $_" -ForegroundColor Red
                        $content = @{
                            lines = @()
                            count = 0
                            error = "Error: $($_.Exception.Message)"
                        } | ConvertTo-Json -Compress
                    }
                }

                '^/shutdown$' {
                    # Shutdown endpoint
                    Write-Host "`nShutdown requested via /shutdown endpoint" -ForegroundColor Yellow
                    $script:shouldStop = $true
                    $content = @"
<!DOCTYPE html>
<html>
<head>
    <title>Server Stopping</title>
    <style>
        body { font-family: Arial, sans-serif; text-align: center; padding: 50px; background: linear-gradient(135deg, #667eea 0%, #764ba2 100%); color: white; }
        h1 { font-size: 3em; }
    </style>
</head>
<body>
    <h1>✓ Server Stopping</h1>
    <p>The monitoring server is shutting down...</p>
    <p>You can close this window.</p>
</body>
</html>
"@
                    $contentType = "text/html"
                    $listener.Stop()  # Stop listener immediately
                }

                default {
                    # 404 Not Found
                    $response.StatusCode = 404
                    $content = @{
                        error = "Not Found"
                        path = $path
                    } | ConvertTo-Json
                }
            }

            # Send response
            $response.ContentType = $contentType

            # Ensure content is not null
            if ([string]::IsNullOrEmpty($content)) {
                $content = "{}"
            }

            Write-Host "  Sending response: $($content.Length) bytes" -ForegroundColor DarkGray

            try {
                $buffer = [System.Text.Encoding]::UTF8.GetBytes($content)
                $response.ContentLength64 = $buffer.Length
                $response.OutputStream.Write($buffer, 0, $buffer.Length)
                $response.OutputStream.Flush()
                Write-Host "  Response sent successfully" -ForegroundColor DarkGray
            }
            catch {
                Write-Host "  Error sending response: $_" -ForegroundColor Red
                throw
            }
        }
        catch {
            Write-Host "Error handling request: $_" -ForegroundColor Red
            Write-Host "  Error details: $($_.Exception.ToString())" -ForegroundColor Red
            try {
                $response.StatusCode = 500
                $errorContent = @{
                    error = "Internal Server Error"
                    message = $_.Exception.Message
                } | ConvertTo-Json
                $buffer = [System.Text.Encoding]::UTF8.GetBytes($errorContent)
                $response.ContentLength64 = $buffer.Length
                $response.OutputStream.Write($buffer, 0, $buffer.Length)
            }
            catch {
                Write-Host "  Error sending error response: $_" -ForegroundColor Red
            }
        }
        finally {
            try {
                $response.Close()
                Write-Host "  Response closed" -ForegroundColor DarkGray
            }
            catch {
                Write-Host "  Error closing response: $_" -ForegroundColor Red
            }
        }
    }
}
catch [System.Management.Automation.PipelineStoppedException] {
    # Ctrl+C was pressed - this is normal shutdown
    Write-Host "`n`nCtrl+C detected - shutting down server..." -ForegroundColor Yellow
}
catch {
    # Check if it's Ctrl+C related
    if ($_.Exception.Message -match "aborted|stopped|cancelled") {
        Write-Host "`n`nShutdown requested - stopping server..." -ForegroundColor Yellow
    }
    else {
        Write-Host "Error starting server: $_" -ForegroundColor Red
        Write-Host ""
        Write-Host "Common issues:" -ForegroundColor Yellow
        Write-Host "  1. Port $Port is already in use - try a different port with -Port parameter" -ForegroundColor White
        Write-Host "  2. Insufficient permissions - try running as Administrator" -ForegroundColor White
        Write-Host "  3. Windows Firewall blocking the port" -ForegroundColor White
    }
}
finally {
    if ($null -ne $listener) {
        if ($listener.IsListening) {
            Write-Host "Stopping listener..." -ForegroundColor Gray
            $listener.Stop()
        }
        $listener.Close()
    }
    Write-Host ""
    Write-Host "Server stopped" -ForegroundColor Yellow
}

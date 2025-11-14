# Rsync Transfer Monitoring System

## Overview

This monitoring system provides real-time status tracking and historical metrics for the rsync file transfer operations. It consists of:

1. **Monitoring Module** (`Monitoring.psm1`) - Core data management
2. **Web API Server** (`Start-MonitoringServer.ps1`) - HTTP API for status/metrics
3. **Dashboard** (`dashboard.html`) - Web-based UI for visualization
4. **Integrated Script** (`RsyncTransferWithVPN.ps1`) - Main transfer script with monitoring hooks

## Features

### Real-time Status Monitoring
- Current transfer state (idle, connecting, transferring, verifying, completed, failed, paused)
- VPN connection status
- Transfer progress (GB transferred, current speed)
- Schedule window status
- Error tracking

### Historical Metrics
- Transfer session history (last 100 sessions)
- Average transfer speeds
- Success/failure rates
- Total data transferred
- VPN disconnect counts
- Resume operation tracking

### Web Dashboard
- Live status cards
- Transfer progress visualization
- Speed history charts
- Summary statistics
- Real-time log viewer
- Auto-refresh every 5 seconds

## Quick Start

### 1. Start the Monitoring Server

```powershell
# Start with default settings (port 8080)
.\Start-MonitoringServer.ps1

# Start on a custom port
.\Start-MonitoringServer.ps1 -Port 9090

# Specify custom log path
.\Start-MonitoringServer.ps1 -LogPath "D:\Logs\my_transfer.log"
```

### 2. Run the Transfer Script

The monitoring is automatically integrated into `RsyncTransferWithVPN.ps1`. Just run it normally:

```powershell
.\RsyncTransferWithVPN.ps1 -VPNPassword "your_password" -SourceFile "myfile.vbk"
```

### 3. Access the Dashboard

Open your web browser and navigate to:
```
http://localhost:8080
```

## API Endpoints

The monitoring server provides the following REST API endpoints:

### GET /
- Returns the dashboard HTML interface

### GET /api/status
- Returns current transfer status as JSON
- Updates every time the transfer script writes status

**Response Example:**
```json
{
  "timestamp": "2025-11-14T10:30:00Z",
  "state": "transferring",
  "vpn_connected": true,
  "transfer": {
    "source_file": "backup.vbk",
    "size_gb": 150.5,
    "transferred_gb": 45.2,
    "progress_percent": 0,
    "speed_mbps": 12.5,
    "eta_minutes": 0,
    "start_time": "2025-11-14T08:00:00Z",
    "last_update": "2025-11-14T10:30:00Z"
  },
  "schedule": {
    "in_window": true,
    "window_start": "08:00",
    "window_end": "02:00"
  },
  "errors": []
}
```

### GET /api/metrics
- Returns historical transfer session data
- Optional query parameter: `?last=N` to get last N sessions

**Response Example:**
```json
[
  {
    "session_id": "20251114_080000",
    "start_time": "2025-11-14T08:00:00Z",
    "end_time": "2025-11-14T12:00:00Z",
    "duration_minutes": 240,
    "source_file": "backup.vbk",
    "size_gb": 150.5,
    "status": "completed",
    "avg_speed_mbps": 10.5,
    "vpn_disconnects": 2,
    "resume_count": 3,
    "verified": true
  }
]
```

### GET /api/summary
- Returns aggregated statistics summary

**Response Example:**
```json
{
  "total_sessions": 10,
  "completed": 8,
  "failed": 2,
  "total_data_gb": 1500.5,
  "avg_speed_mbps": 12.3
}
```

### GET /api/logs
- Returns recent log entries (last 100 lines by default)
- Optional: Configure with `-LogTailLines` parameter when starting server

**Response Example:**
```json
{
  "lines": [
    "2025-11-14 10:30:00 [INFO] Transfer progress: 45.2 GB",
    "2025-11-14 10:30:30 [SUCCESS] Speed: 12.5 MB/s"
  ],
  "count": 2
}
```

## Data Storage

### Status File
- Location: `C:\Logs\rsync_status.json`
- Updated every 30 seconds during transfer
- Contains current state snapshot

### Metrics File
- Location: `C:\Logs\rsync_metrics.json`
- Stores last 100 transfer sessions
- Updated when transfer completes (success or failure)

### Log File
- Location: `C:\Logs\rsync_transfer_YYYYMMDD.log`
- Daily log rotation
- Contains detailed operational logs

## Integration Details

The main transfer script (`RsyncTransferWithVPN.ps1`) updates monitoring at these key points:

1. **VPN Connection**: Updates status when connecting/connected/failed
2. **Transfer Start**: Initializes session tracking
3. **Progress Updates**: Every 30 seconds during transfer
4. **VPN Disconnect**: Records disconnect events
5. **Transfer Complete**: Records final metrics session
6. **Verification**: Updates state during file verification

## Dashboard Features

### Status Card
- Current transfer state with color-coded badges
- VPN connection indicator (green = connected, red = disconnected)
- Schedule window indicator (green = in window, yellow = outside window)

### Transfer Progress Card
- File name being transferred
- Total GB transferred
- Current transfer speed in Mbps

### Statistics Summary Card
- Total sessions count
- Completed sessions count
- Total data transferred (all sessions)
- Average transfer speed across all completed sessions

### Speed History Chart
- Bar chart showing average speed for last 10 sessions
- X-axis: Session start time
- Y-axis: Speed in Mbps

### Logs Viewer
- Last 100 log lines
- Color-coded by severity:
  - Red: ERROR
  - Green: SUCCESS
  - Yellow: WARNING
  - Gray: INFO
- Auto-scrolls to latest entries

## Troubleshooting

### Server won't start
**Issue**: "Port already in use"
**Solution**: Use a different port: `.\Start-MonitoringServer.ps1 -Port 9090`

**Issue**: "Access Denied"
**Solution**: Run PowerShell as Administrator

### Dashboard shows "No data"
**Issue**: Transfer script not running or monitoring not initialized
**Solution**:
1. Verify `RsyncTransferWithVPN.ps1` is running
2. Check that `Monitoring.psm1` is in the same directory
3. Verify status file exists: `C:\Logs\rsync_status.json`

### API returns errors
**Issue**: Monitoring files not found
**Solution**: Run `Initialize-MonitoringFiles` from PowerShell:
```powershell
Import-Module .\Monitoring.psm1
Initialize-MonitoringFiles
```

### Logs not showing
**Issue**: Log file path incorrect
**Solution**: Start server with correct log path:
```powershell
.\Start-MonitoringServer.ps1 -LogPath "C:\Logs\rsync_transfer_$(Get-Date -Format 'yyyyMMdd').log"
```

## Advanced Usage

### Custom Status Updates

You can manually update status from PowerShell:

```powershell
Import-Module .\Monitoring.psm1

Update-Status -State "idle" -VPNConnected $true -Schedule @{
    in_window = $true
    window_start = "08:00"
    window_end = "02:00"
}
```

### Querying Metrics Programmatically

```powershell
Import-Module .\Monitoring.psm1

# Get all metrics
$metrics = Get-Metrics

# Get last 5 sessions
$recent = Get-Metrics -Last 5

# Get summary
$summary = Get-MetricsSummary
```

### External Monitoring Integration

The API endpoints can be integrated with external monitoring tools:

```bash
# Curl examples
curl http://localhost:8080/api/status
curl http://localhost:8080/api/metrics?last=5
curl http://localhost:8080/api/summary
```

### Alerting Integration

You can build custom alerting by polling the API:

```powershell
# Example: Check if VPN is connected
$status = Invoke-RestMethod -Uri "http://localhost:8080/api/status"
if (-not $status.vpn_connected) {
    # Send alert (email, webhook, etc.)
    Write-Warning "VPN disconnected!"
}
```

## Performance Notes

- Status file updates: ~30 second intervals during transfer
- Metrics storage: Last 100 sessions (configurable in `Monitoring.psm1`)
- Dashboard refresh: 5 seconds (configurable in `dashboard.html`)
- API response time: < 100ms typical

## Security Considerations

- The monitoring server binds to localhost only (127.0.0.1)
- No authentication required (suitable for local development)
- For production use, consider:
  - Adding authentication middleware
  - Using HTTPS
  - Restricting IP access with firewall rules
  - Running server as a Windows Service

## Customization

### Change Refresh Interval

Edit `dashboard.html`, line with `setInterval`:
```javascript
setInterval(updateAll, 5000); // Change 5000 to desired milliseconds
```

### Increase Metrics History

Edit `Monitoring.psm1`, change:
```powershell
$Script:MaxMetricsHistory = 100  # Increase this number
```

### Customize Chart Display

Edit `dashboard.html`, modify the Chart.js options in `initChart()` function.

## License

Same as parent project (see LICENSE file).

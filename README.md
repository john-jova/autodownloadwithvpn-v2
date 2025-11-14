# Auto Download with VPN

Automated file transfer system using rsync over VPN with Windows Task Scheduler integration and web-based monitoring dashboard.

## Features

- **Automated Daily Transfers**: Schedule file downloads at specific times using Windows Task Scheduler
- **VPN Management**: Automatic VPN connection/reconnection with MotionPro
- **Resume Capability**: True block-level resume for interrupted large file transfers
- **Web Dashboard**: Real-time monitoring at http://localhost:8080
- **Schedule Enforcement**: Configure allowed transfer windows (e.g., 08:00 - 02:00)
- **Secure Credentials**: Encrypted credential storage using Windows DPAPI

## Quick Start

### Prerequisites

1. **Windows with WSL2** (Ubuntu recommended)
2. **PowerShell 5.1+**
3. **MotionPro VPN Client** installed
4. **rsync** installed in WSL: `sudo apt install rsync cifs-utils -y`

### Installation

1. Clone this repository:
   ```powershell
   git clone https://github.com/john-jova/autodownloadwithvpn.git
   cd autodownloadwithvpn
   ```

2. Save your VPN credentials:
   ```powershell
   .\RsyncTransferWithVPN.ps1 -VPNPassword 'your_vpn_password' -SaveCredentials
   ```

3. Install Task Scheduler auto-start (runs as Administrator):
   ```powershell
   .\Install-TaskScheduler.ps1
   ```

4. Done! The system will automatically start daily at 08:00 AM.

### Manual Start

To start manually without Task Scheduler:

```powershell
# Start everything
.\Start-AutoDownload.ps1

# Or start components separately:
.\Start-MonitoringServer.ps1        # Web dashboard only
.\RsyncTransferWithVPN.ps1          # Transfer only
```

### Access Monitoring Dashboard

Open your browser to: **http://localhost:8080**

## Project Structure

```
autodownloadwithvpn/
├── Main Scripts (Root)
│   ├── Install-TaskScheduler.ps1              # Auto-install Task Scheduler task
│   ├── Start-AutoDownload.ps1                 # Master startup script
│   ├── Start-MonitoringServer-Background.ps1  # Background monitoring server
│   ├── Start-RsyncTransfer-Background.ps1     # Background transfer script
│   ├── Start-MonitoringServer.ps1             # Monitoring web server
│   ├── RsyncTransferWithVPN.ps1               # Main transfer script
│   ├── Monitoring.psm1                        # Monitoring module
│   └── dashboard.html                         # Web dashboard UI
│
├── doc/                                       # Documentation
│   ├── TASK_SCHEDULER_SETUP.md               # Task Scheduler setup guide
│   ├── MONITORING.md                          # Monitoring system docs
│   ├── RSYNC_MOUNT_FIX_GUIDE.md              # Rsync troubleshooting
│   └── WSL_SUDO_HANGING_FIX.md               # WSL sudo issues
│
├── troubleshoot/                              # Troubleshooting scripts
│   ├── Debug-NetUse.ps1                       # Debug network mapping
│   ├── Diagnose-SudoFix.ps1                   # Diagnose sudo issues
│   ├── Test-DirectMount-Fixed.ps1             # Test WSL mounting
│   ├── Test-WSL-UNC-Access.ps1                # Test WSL UNC paths
│   └── Restart-WSLAndVerify.ps1               # WSL restart helper
│
└── archive/                                   # Archived/deprecated scripts
    ├── Fix-SudoPassword-Simple.ps1
    └── Setup-WSLSudoMount.ps1
```

## Main Scripts

### Install-TaskScheduler.ps1
Automatically creates Windows Task Scheduler task for daily auto-start at 08:00.

**Usage:**
```powershell
.\Install-TaskScheduler.ps1                    # Default: 08:00 daily
.\Install-TaskScheduler.ps1 -StartTime "09:30" # Custom time
.\Install-TaskScheduler.ps1 -Force             # Overwrite existing task
```

### Start-AutoDownload.ps1
Master script that launches both monitoring server and transfer process.

**Usage:**
```powershell
.\Start-AutoDownload.ps1                       # Use defaults
.\Start-AutoDownload.ps1 -MonitoringPort 9000  # Custom port
```

### RsyncTransferWithVPN.ps1
Main transfer script with VPN management and resume capability.

**Usage:**
```powershell
# First time (save credentials)
.\RsyncTransferWithVPN.ps1 -VPNPassword 'pwd' -SaveCredentials

# Subsequent runs (uses saved credentials)
.\RsyncTransferWithVPN.ps1 -SourceFile "myfile.vbk"

# Custom configuration
.\RsyncTransferWithVPN.ps1 `
    -SourceFile "myfile.vbk" `
    -DestPath "E:\BACKUP" `
    -AllowedStartTime "08:00" `
    -AllowedEndTime "02:00"
```

### Start-MonitoringServer.ps1
Web-based monitoring dashboard server.

**Usage:**
```powershell
.\Start-MonitoringServer.ps1              # Default port 8080
.\Start-MonitoringServer.ps1 -Port 9000   # Custom port
```

Access at: http://localhost:8080

## Configuration

### Transfer Schedule

Edit `RsyncTransferWithVPN.ps1` parameters:
- `$AllowedStartTime = "08:00"` - When transfers can start
- `$AllowedEndTime = "02:00"` - When transfers must stop (overnight window)
- `$EnforceSchedule = $true` - Enable/disable schedule enforcement

### VPN Settings

Edit `RsyncTransferWithVPN.ps1` parameters:
- `$VPNHost` - VPN server hostname
- `$VPNPort` - VPN server port
- `$VPNUser` - VPN username
- Credentials stored at: `C:\Scripts\rsync_credentials.xml`

### Rsync Source

Edit `RsyncTransferWithVPN.ps1` parameters:
- `$RsyncServer` - Rsync daemon server IP
- `$RsyncPort` - Rsync daemon port (default: 873)
- `$RsyncModule` - DeltaCopy virtual directory name
- `$SourceFile` - File to download

## Documentation

Detailed guides in the `doc/` folder:

- **[TASK_SCHEDULER_SETUP.md](doc/TASK_SCHEDULER_SETUP.md)** - Complete Task Scheduler setup guide
- **[MONITORING.md](doc/MONITORING.md)** - Monitoring system documentation
- **[RSYNC_MOUNT_FIX_GUIDE.md](doc/RSYNC_MOUNT_FIX_GUIDE.md)** - Troubleshooting rsync issues
- **[WSL_SUDO_HANGING_FIX.md](doc/WSL_SUDO_HANGING_FIX.md)** - Fixing WSL sudo hangs

## Troubleshooting

### Common Issues

**VPN won't connect:**
1. Verify MotionPro is installed: `C:\Program Files\Array Networks\MotionPro VPN Client\MotionPro.exe`
2. Check credentials: `Test-Path C:\Scripts\rsync_credentials.xml`
3. Manually test VPN connection with MotionPro client

**Transfer fails:**
1. Check WSL is running: `wsl echo "test"`
2. Verify rsync installed: `wsl which rsync`
3. Check VPN connection: `Test-Connection 10.67.1.130`

**Monitoring server won't start:**
1. Check port 8080 is free: `netstat -ano | findstr :8080`
2. Try different port: `.\Start-MonitoringServer.ps1 -Port 9000`

**Task Scheduler doesn't run:**
1. Check task exists: `Get-ScheduledTask -TaskName "AutoDownloadWithVPN"`
2. View task history in Task Scheduler (taskschd.msc)
3. Ensure credentials are saved

### Troubleshooting Scripts

Located in `troubleshoot/` folder:

- `Debug-NetUse.ps1` - Debug network drive mapping issues
- `Diagnose-SudoFix.ps1` - Diagnose WSL sudo problems
- `Test-DirectMount-Fixed.ps1` - Test WSL mount functionality
- `Test-WSL-UNC-Access.ps1` - Test WSL UNC path access
- `Restart-WSLAndVerify.ps1` - Restart WSL and verify setup

## Logs

All logs stored in `C:\Logs\`:
- `autodownload_startup_YYYYMMDD.log` - Startup logs
- `rsync_transfer_YYYYMMDD.log` - Transfer logs
- `monitoring_server_YYYYMMDD.log` - Server logs

## Monitoring API

The monitoring server provides REST API endpoints:

- `GET /` - Web dashboard (HTML)
- `GET /api/status` - Current transfer status (JSON)
- `GET /api/metrics` - Historical metrics (JSON)
- `GET /api/summary` - Metrics summary (JSON)
- `GET /api/logs` - Recent log entries (JSON)
- `GET /shutdown` - Stop monitoring server

## Security

- Credentials encrypted using Windows DPAPI
- Only the user who created credentials can decrypt them
- Task runs with highest privileges (required for VPN operations)
- Keep credential file secure: `C:\Scripts\rsync_credentials.xml`

## Requirements

### Windows Side
- Windows 10/11 with WSL2
- PowerShell 5.1 or higher
- MotionPro VPN Client
- Administrator privileges (for Task Scheduler)

### WSL Side
- Ubuntu 20.04+ (or compatible distro)
- rsync: `sudo apt install rsync`
- cifs-utils: `sudo apt install cifs-utils`

## License

See [LICENSE](LICENSE) file for details.

## Support

For issues or questions:
1. Check documentation in `doc/` folder
2. Review troubleshooting section above
3. Run troubleshooting scripts in `troubleshoot/` folder
4. Check logs in `C:\Logs\`
5. Open an issue on GitHub

## Contributing

Contributions welcome! Please:
1. Fork the repository
2. Create a feature branch
3. Make your changes
4. Submit a pull request

## Changelog

### Latest
- Added Task Scheduler auto-start functionality
- Reorganized project structure (doc/, troubleshoot/, archive/)
- Created comprehensive README
- Added background process management

### Previous
- Implemented web-based monitoring dashboard
- Added VPN auto-reconnect
- Implemented block-level resume
- Added schedule enforcement
- Created encrypted credential storage

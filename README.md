# Auto Download with VPN

Automated file transfer system with **dual protocol support** (Rsync & HTTP/HTTPS) over VPN, featuring Windows Task Scheduler integration and web-based monitoring dashboard.

## 🚀 **NEW: HTTP/HTTPS Support - Solves Unstable VPN Resume Problem!**

**The Problem**: With rsync --inplace, resuming a 300GB download takes 3 hours of verification. With an unstable VPN disconnecting 2-4 times/day, you waste 6-12 hours just on verification!

**The Solution**: HTTP/HTTPS protocol with instant resume (5-10 seconds) using aria2c/wget/curl. **Saves 6-20 hours per 500GB download!**

See [Protocol Comparison](docs/PROTOCOL_COMPARISON.md) for details.

## Features

- **🆕 Dual Protocol Support**: Choose between Rsync or HTTP/HTTPS
  - **Rsync**: Traditional daemon protocol (stable connections)
  - **HTTP/HTTPS**: Instant resume, perfect for unstable VPN (RECOMMENDED)
- **⚡ Instant Resume**: HTTP protocol resumes in 5-10 seconds (vs 3 hours with rsync)
- **Automated Daily Transfers**: Schedule file downloads at specific times using Windows Task Scheduler
- **VPN Management**: Automatic VPN connection/reconnection with MotionPro
- **Resume Capability**: True block-level resume for interrupted large file transfers
- **Multiple Download Tools**: Supports aria2c (best), wget, and curl
- **Web Dashboard**: Real-time monitoring at http://localhost:8080
- **Schedule Enforcement**: Configure allowed transfer windows (e.g., 08:00 - 02:00)
- **Secure Credentials**: Encrypted credential storage using Windows DPAPI
- **Integrity Verification**: SHA256 checksum verification for HTTP downloads

## Quick Start

### 🎯 Choose Your Protocol

**Use HTTP/HTTPS if:**
- VPN is unstable (2+ disconnects/day) ✅ **RECOMMENDED**
- Downloading large files (>100GB)
- Want instant resume (5-10 seconds)
- Server has web server (nginx/Apache/IIS)

**Use Rsync if:**
- VPN connection is very stable
- Already have rsync daemon
- Need delta sync capability

See [Protocol Comparison](docs/PROTOCOL_COMPARISON.md) for detailed comparison.

---

### Prerequisites

**Client (Windows):**
1. **Windows with WSL2** (Ubuntu recommended)
2. **PowerShell 5.1+**
3. **MotionPro VPN Client** installed

**For Rsync Protocol:**
4. **rsync** installed in WSL: `sudo apt install rsync cifs-utils -y`

**For HTTP/HTTPS Protocol (recommended):**
4. **aria2c** installed in WSL: `sudo apt install aria2 -y` (or wget/curl)

**Server:**
- For HTTP/HTTPS: See [HTTP Server Setup Guide](docs/HTTP_SERVER_SETUP.md)
- For Rsync: rsync daemon configured

### Installation

1. Clone this repository:
   ```powershell
   git clone https://github.com/john-jova/autodownloadwithvpn-v2.git
   cd autodownloadwithvpn-v2
   ```

2. Create configuration file:
   ```powershell
   Copy-Item config.template.json config.json
   notepad config.json  # Edit with your settings
   ```

3. **Configure for HTTP/HTTPS** (recommended) or Rsync:

   **For HTTP/HTTPS** (instant resume):
   ```json
   {
     "Protocol": { "Type": "http" },
     "HTTP": {
       "BaseUrl": "http://10.0.0.1:8080",
       "SourcePath": "/backups"
     },
     "Transfer": {
       "SourceFile": "backup-file.vbk",
       "DestPath": "E:\\Downloads"
     }
   }
   ```

   **For Rsync** (traditional):
   ```json
   {
     "Protocol": { "Type": "rsync" },
     "Rsync": {
       "Server": "10.0.0.1",
       "Port": "873",
       "Module": "Backup"
     }
   }
   ```

4. Save your VPN credentials:
   ```powershell
   .\HttpTransferWithVPN.ps1 -VPNPassword 'your_password' -SaveCredentials
   # Or for rsync:
   .\RsyncTransferWithVPN.ps1 -VPNPassword 'your_password' -SaveCredentials
   ```

5. Install Task Scheduler auto-start (runs as Administrator):
   ```powershell
   .\Install-TaskScheduler.ps1
   ```

6. Done! The system will automatically start daily at 08:00 AM.

### Manual Start

To start manually without Task Scheduler:

```powershell
# Start everything (auto-detects protocol from config.json)
.\Start-AutoDownload.ps1

# Or start components separately:
.\Start-MonitoringServer.ps1        # Web dashboard only
.\HttpTransferWithVPN.ps1           # HTTP/HTTPS transfer
.\RsyncTransferWithVPN.ps1          # Rsync transfer

# Stop all processes
.\Stop-AutoDownload.ps1
```

### Access Monitoring Dashboard

Open your browser to: **http://localhost:8080**

---

## 📚 Documentation

- **[HTTP Server Setup Guide](docs/HTTP_SERVER_SETUP.md)** - Set up nginx/Apache/IIS for HTTP downloads
- **[Protocol Comparison](docs/PROTOCOL_COMPARISON.md)** - Rsync vs HTTP/HTTPS detailed comparison
- **[Example Configurations](examples/)** - nginx and Apache config files

**Legacy Documentation:**
- [Task Scheduler Setup](doc/TASK_SCHEDULER_SETUP.md)
- [Monitoring System](doc/MONITORING.md)
- [Rsync Troubleshooting](doc/RSYNC_MOUNT_FIX_GUIDE.md)

## Project Structure

```
autodownloadwithvpn-v2/
├── Main Scripts (Root)
│   ├── Install-TaskScheduler.ps1              # Auto-install Task Scheduler task
│   ├── Start-AutoDownload.ps1                 # Master startup script (protocol-aware)
│   ├── Stop-AutoDownload.ps1                  # Stop all download processes
│   ├── Start-MonitoringServer-Background.ps1  # Background monitoring server
│   ├── Start-RsyncTransfer-Background.ps1     # Background rsync transfer
│   ├── Start-MonitoringServer.ps1             # Monitoring web server
│   ├── RsyncTransferWithVPN.ps1               # Rsync transfer script
│   ├── HttpTransferWithVPN.ps1                # 🆕 HTTP/HTTPS transfer script
│   ├── Monitoring.psm1                        # Monitoring module
│   ├── dashboard.html                         # Web dashboard UI
│   ├── config.template.json                   # Configuration template
│   └── config.json                            # Your configuration (git-ignored)
│
├── docs/                                      # 🆕 New documentation
│   ├── HTTP_SERVER_SETUP.md                   # HTTP/HTTPS server setup guide
│   └── PROTOCOL_COMPARISON.md                 # Rsync vs HTTP comparison
│
├── examples/                                  # 🆕 Example configurations
│   ├── nginx-fileserver.conf                  # Nginx config example
│   └── apache-fileserver.conf                 # Apache config example
│
├── doc/                                       # Legacy documentation
│   ├── TASK_SCHEDULER_SETUP.md               # Task Scheduler setup guide
│   ├── MONITORING.md                          # Monitoring system docs
│   ├── RSYNC_MOUNT_FIX_GUIDE.md              # Rsync troubleshooting
│   └── WSL_SUDO_HANGING_FIX.md               # WSL sudo issues
│
├── troubleshoot/                              # Troubleshooting scripts
│   └── ...                                    # Various troubleshooting tools
│
└── archive/                                   # Archived/deprecated scripts
    └── ...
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

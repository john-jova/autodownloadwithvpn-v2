# Task Scheduler Auto-Start Setup Guide

This guide explains how to set up automatic startup of the rsync transfer and monitoring web server using Windows Task Scheduler.

## Overview

The auto-start system consists of:
- **Monitoring Web Server**: Provides a dashboard at http://localhost:8080
- **Rsync Transfer Process**: Automatically downloads files using VPN
- **Task Scheduler**: Runs both services daily at 08:00 AM

## Quick Setup (Recommended)

### Step 1: Save VPN Credentials

Before setting up auto-start, you need to save your VPN credentials:

```powershell
.\RsyncTransferWithVPN.ps1 -VPNPassword 'your_vpn_password' -SaveCredentials
```

This creates an encrypted credential file at `C:\Scripts\rsync_credentials.xml`.

### Step 2: Install Task Scheduler Task

Run the installation script as Administrator:

```powershell
# Right-click PowerShell and select "Run as Administrator"
.\Install-TaskScheduler.ps1
```

That's it! The system will now start automatically every day at 08:00 AM.

## Manual Setup (Alternative)

If you prefer to set up Task Scheduler manually:

### 1. Open Task Scheduler

```powershell
taskschd.msc
```

Or search for "Task Scheduler" in Windows Start menu.

### 2. Create New Task

1. Click "Create Task..." (not "Create Basic Task")
2. In the **General** tab:
   - Name: `AutoDownloadWithVPN`
   - Description: `Automatically starts rsync transfer and monitoring server`
   - Select "Run whether user is logged on or not"
   - Check "Run with highest privileges"

### 3. Configure Trigger

In the **Triggers** tab:
1. Click "New..."
2. Begin the task: `On a schedule`
3. Settings: `Daily`
4. Start time: `08:00:00`
5. Recur every: `1 days`
6. Check "Enabled"
7. Click "OK"

### 4. Configure Action

In the **Actions** tab:
1. Click "New..."
2. Action: `Start a program`
3. Program/script: `PowerShell.exe`
4. Add arguments:
   ```
   -NoProfile -ExecutionPolicy Bypass -File "C:\Path\To\Your\Project\Start-AutoDownload.ps1"
   ```
   Replace `C:\Path\To\Your\Project\` with the actual path to this repository.
5. Start in: `C:\Path\To\Your\Project\`
6. Click "OK"

### 5. Configure Settings

In the **Settings** tab:
- Check "Allow task to be run on demand"
- Check "Run task as soon as possible after a scheduled start is missed"
- Check "If the task fails, restart every": `10 minutes`
- Check "Stop the task if it runs longer than": Uncheck this
- "If the running task does not end when requested": `Do not stop`

### 6. Save the Task

Click "OK" to save. You may be prompted for your Windows password.

## Testing

### Test the Task Immediately

```powershell
Start-ScheduledTask -TaskName "AutoDownloadWithVPN"
```

### Check Task Status

```powershell
Get-ScheduledTask -TaskName "AutoDownloadWithVPN" | Get-ScheduledTaskInfo
```

### View Task History

1. Open Task Scheduler (`taskschd.msc`)
2. Find your task in the Task Scheduler Library
3. Click on the "History" tab (may need to enable history first)

## Configuration

### Change Start Time

To change the daily start time from 08:00 to another time:

```powershell
# Reinstall with different time
.\Install-TaskScheduler.ps1 -StartTime "09:30" -Force
```

### Change Source File

To download a different file:

```powershell
# Reinstall with different source file
.\Install-TaskScheduler.ps1 -SourceFile "different_file.vbk" -Force
```

### Change Monitoring Port

Edit `Start-AutoDownload.ps1` and modify the `$MonitoringPort` parameter default value.

## Monitoring

### Access the Dashboard

Open your browser and go to:
```
http://localhost:8080
```

The dashboard shows:
- Current transfer status
- Transfer progress and speed
- VPN connection status
- Schedule window status
- Recent logs

### Check Logs

Logs are stored in `C:\Logs\`:
- `autodownload_startup_YYYYMMDD.log` - Startup logs
- `rsync_transfer_YYYYMMDD.log` - Transfer logs
- `monitoring_server_YYYYMMDD.log` - Server logs

## Troubleshooting

### Task doesn't start at scheduled time

1. Check Task Scheduler history:
   ```powershell
   Get-ScheduledTask -TaskName "AutoDownloadWithVPN" | Get-ScheduledTaskInfo
   ```

2. Ensure computer is not in sleep mode at 08:00
   - Go to Settings > System > Power & Sleep
   - Adjust sleep settings or enable "Wake timers"

3. Check task settings allow wake:
   - Open Task Scheduler
   - Right-click task > Properties
   - Conditions tab > Check "Wake the computer to run this task"

### Credential errors

If you see "Credential file not found" errors:

```powershell
# Recreate credentials
.\RsyncTransferWithVPN.ps1 -VPNPassword 'your_password' -SaveCredentials
```

### Monitoring server doesn't start

1. Check if port 8080 is already in use:
   ```powershell
   netstat -ano | findstr :8080
   ```

2. Try a different port:
   ```powershell
   # Edit Start-AutoDownload.ps1 and change $MonitoringPort
   ```

### Transfer doesn't start

1. Check WSL is running:
   ```powershell
   wsl echo "test"
   ```

2. Check rsync is installed in WSL:
   ```powershell
   wsl which rsync
   ```

3. Check VPN credentials are correct in credential file

## Uninstallation

### Remove Task Scheduler Task

```powershell
Unregister-ScheduledTask -TaskName "AutoDownloadWithVPN" -Confirm:$false
```

### Remove Credentials

```powershell
Remove-Item "C:\Scripts\rsync_credentials.xml"
```

## Scripts Reference

### Main Scripts

- `Start-AutoDownload.ps1` - Master startup script (runs both services)
- `Install-TaskScheduler.ps1` - Automatic task installation
- `Start-MonitoringServer-Background.ps1` - Starts monitoring server
- `Start-RsyncTransfer-Background.ps1` - Starts rsync transfer

### Supporting Scripts

- `RsyncTransferWithVPN.ps1` - Main transfer logic
- `Start-MonitoringServer.ps1` - Monitoring server implementation
- `Monitoring.psm1` - Monitoring functions module

## Advanced Configuration

### Run Multiple Transfers

To download multiple files, create separate tasks:

```powershell
.\Install-TaskScheduler.ps1 -TaskName "AutoDownload-File1" -SourceFile "file1.vbk" -StartTime "08:00"
.\Install-TaskScheduler.ps1 -TaskName "AutoDownload-File2" -SourceFile "file2.vbk" -StartTime "09:00"
```

### Change Schedule Window

Edit the parameters in `RsyncTransferWithVPN.ps1`:
- `$AllowedStartTime` - When transfers can start (default: 08:00)
- `$AllowedEndTime` - When transfers must stop (default: 02:00)
- `$EnforceSchedule` - Enable/disable schedule enforcement

### Disable Monitoring Server

If you only want the transfer without monitoring:

Edit `Start-AutoDownload.ps1` and comment out the monitoring server section.

## Support

For issues or questions:
1. Check the troubleshooting section above
2. Review logs in `C:\Logs\`
3. Check Task Scheduler history
4. Verify all prerequisites are installed (WSL, rsync, cifs-utils)

## Security Notes

- Credentials are stored encrypted using Windows DPAPI
- Only the user who created the credentials can decrypt them
- Task runs with highest privileges (required for VPN operations)
- Keep credential file secure at `C:\Scripts\rsync_credentials.xml`

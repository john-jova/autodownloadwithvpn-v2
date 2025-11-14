# Configuration Setup Guide

## Initial Setup

1. **Copy the template configuration file:**
   ```powershell
   Copy-Item config.template.json config.json
   ```

2. **Edit `config.json` with your settings:**
   - Update VPN credentials and server details
   - Set your rsync server IP and module name
   - Configure source file and destination paths
   - Adjust schedule and monitoring settings

3. **IMPORTANT:** The `config.json` file is git-ignored and will NOT be committed to the repository. Your sensitive configuration remains private.

## Configuration File Structure

### VPN Settings
- **Host**: Your VPN server hostname
- **Port**: VPN server port (usually 443)
- **User**: Your VPN username
- **CredentialFile**: Path to encrypted credential file (created by the script)

### Rsync Settings
- **Server**: Target rsync server IP address
- **Port**: Rsync daemon port (usually 873)
- **Module**: DeltaCopy virtual directory/module name

### Transfer Settings
- **SourceFile**: Name of the file to download
- **DestPath**: Windows destination path
- **WSLDestPath**: WSL mount point (usually `/mnt/` + drive letter)

### Schedule Settings
- **AllowedStartTime**: Start of transfer window (24-hour format)
- **AllowedEndTime**: End of transfer window (24-hour format)
- **EnforceSchedule**: Enable/disable schedule enforcement
- **TaskSchedulerStartTime**: When Windows Task Scheduler should start the script

### Monitoring Settings
- **Port**: Web dashboard port (default: 8080)
- **LogTailLines**: Number of log lines to display in dashboard

### Paths
- **LogDirectory**: Directory for all log files
- **MotionProPath**: Full path to MotionPro VPN client executable
- **StatusFile**: Path to current status JSON file
- **MetricsFile**: Path to historical metrics JSON file

## Security Notes

- The `config.json` file is **automatically ignored by git**
- Never commit `config.json` to the repository
- VPN passwords are stored encrypted in the credential file using Windows DPAPI
- Only the user who created the credential file can decrypt it

## Troubleshooting

If scripts cannot find the configuration file:
1. Ensure `config.json` exists in the same directory as the scripts
2. Verify the JSON syntax is valid (use a JSON validator)
3. Check that all required fields are present

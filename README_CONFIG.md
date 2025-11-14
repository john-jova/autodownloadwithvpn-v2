# Configuration System - Migration Guide

## What Changed?

Your AutoDownloadWithVPN scripts have been refactored to use a **centralized, secure configuration system**. All user-specific and sensitive settings are now stored in a single `config.json` file that is **git-ignored** for security.

## Quick Start

### 1. Create Your Configuration File

```powershell
# Copy the template
Copy-Item config.template.json config.json

# Edit with your settings
notepad config.json
```

### 2. Fill in Your Settings

Edit `config.json` with your actual values:

```json
{
  "VPN": {
    "Host": "your-vpn-server.com",      # Your VPN server
    "Port": "443",
    "User": "your-username",             # Your VPN username
    "CredentialFile": "C:\\Scripts\\rsync_credentials.xml"
  },
  "Rsync": {
    "Server": "10.0.0.1",                # Your rsync server IP
    "Port": "873",
    "Module": "YourModule"               # Your DeltaCopy module name
  },
  "Transfer": {
    "SourceFile": "your-backup.vbk",     # File to download
    "DestPath": "E:\\YourPath",          # Windows destination
    "WSLDestPath": "/mnt/e/YourPath"     # WSL destination
  }
  // ... see config.template.json for all options
}
```

### 3. Save VPN Credentials

```powershell
# Run once to save encrypted VPN password
.\RsyncTransferWithVPN.ps1 -VPNPassword 'your_password' -SaveCredentials
```

### 4. Run Your Scripts

All scripts now automatically load from `config.json`:

```powershell
# Main transfer script
.\RsyncTransferWithVPN.ps1

# Master startup script
.\Start-AutoDownload.ps1

# Install Task Scheduler
.\Install-TaskScheduler.ps1

# Monitoring server
.\Start-MonitoringServer.ps1
```

## Benefits of New Configuration System

### ✅ Security
- **Git-ignored:** `config.json` is never committed to repository
- **Your settings stay private:** VPN credentials, server IPs, paths remain local
- **No accidental exposure:** `.gitignore` prevents commits

### ✅ Flexibility
- **Easy updates:** Change settings in one place
- **Multiple environments:** Use different config files for dev/prod
- **Parameter overrides:** Still supports command-line parameters

### ✅ Maintainability
- **Centralized configuration:** All settings in one file
- **Clear structure:** JSON format is easy to read and edit
- **Template provided:** `config.template.json` shows all options

## File Structure

```
autodownloadwithvpn/
├── config.json                    # YOUR settings (git-ignored, create from template)
├── config.template.json           # Template with example values (committed)
├── .gitignore                     # Ensures config.json is never committed
├── CONFIG_SETUP.md               # Detailed setup instructions
├── SECURITY_CLEANUP.md           # Guide for removing sensitive data from git history
├── README_CONFIG.md              # This file
├── Remove-SensitiveDataFromHistory.ps1  # Optional cleanup script
└── ... (all your scripts now use config.json)
```

## Migration from Old Version

If you were using the old hardcoded configuration:

### Before (Old Way - Insecure)
```powershell
# Settings hardcoded in script or parameters
.\RsyncTransferWithVPN.ps1 `
  -VPNHost "vpn.example.com" `
  -VPNUser "myuser" `
  -RsyncServer "10.0.0.1" `
  -SourceFile "backup.vbk" `
  # ... many parameters ...
```

### After (New Way - Secure)
```powershell
# Settings loaded from config.json
.\RsyncTransferWithVPN.ps1

# Or override specific settings
.\RsyncTransferWithVPN.ps1 -SourceFile "different-backup.vbk"
```

## Configuration Schema

### VPN Settings
| Field | Description | Example |
|-------|-------------|---------|
| `Host` | VPN server hostname | `vpn.company.com` |
| `Port` | VPN server port | `443` |
| `User` | VPN username | `john.doe` |
| `CredentialFile` | Encrypted password file | `C:\Scripts\rsync_credentials.xml` |

### Rsync Settings
| Field | Description | Example |
|-------|-------------|---------|
| `Server` | Rsync daemon IP | `10.67.1.130` |
| `Port` | Rsync daemon port | `873` |
| `Module` | DeltaCopy module name | `Backup` |

### Transfer Settings
| Field | Description | Example |
|-------|-------------|---------|
| `SourceFile` | File to download | `backup_2025.vbk` |
| `DestPath` | Windows destination path | `E:\Backups` |
| `WSLDestPath` | WSL mount path | `/mnt/e/Backups` |

### Schedule Settings
| Field | Description | Example |
|-------|-------------|---------|
| `AllowedStartTime` | Transfer window start | `08:00` |
| `AllowedEndTime` | Transfer window end | `02:00` |
| `EnforceSchedule` | Enable schedule enforcement | `true` |
| `TaskSchedulerStartTime` | Task Scheduler start time | `08:00` |

### Monitoring Settings
| Field | Description | Example |
|-------|-------------|---------|
| `Port` | Web dashboard port | `8080` |
| `LogTailLines` | Log lines to display | `100` |

### Path Settings
| Field | Description | Example |
|-------|-------------|---------|
| `LogDirectory` | Directory for logs | `C:\Logs` |
| `MotionProPath` | VPN client executable | `C:\Program Files\...` |
| `StatusFile` | Status JSON file | `C:\Logs\rsync_status.json` |
| `MetricsFile` | Metrics JSON file | `C:\Logs\rsync_metrics.json` |

## Advanced Usage

### Using a Custom Config File

```powershell
# Development environment
.\RsyncTransferWithVPN.ps1 -ConfigFile "config.dev.json"

# Production environment
.\RsyncTransferWithVPN.ps1 -ConfigFile "config.prod.json"
```

### Overriding Specific Settings

```powershell
# Use config.json but override source file
.\RsyncTransferWithVPN.ps1 -SourceFile "special-backup.vbk"

# Use config.json but override monitoring port
.\Start-MonitoringServer.ps1 -Port 9090
```

## Security Best Practices

1. **Never commit `config.json`** - It's git-ignored for a reason
2. **Use strong passwords** - VPN credentials are encrypted with Windows DPAPI
3. **Restrict file permissions** - Only your user should access `config.json`
4. **Review git history** - See `SECURITY_CLEANUP.md` if sensitive data was previously committed
5. **Use environment-specific configs** - Different settings for dev/test/prod

## Troubleshooting

### "Configuration file not found"
```powershell
# Copy the template and edit it
Copy-Item config.template.json config.json
notepad config.json
```

### "Failed to parse configuration file"
- Validate JSON syntax using an online JSON validator
- Check for missing commas, quotes, or braces
- Ensure all paths use double backslashes: `C:\\Path\\To\\File`

### "VPN password not found"
```powershell
# Save credentials first
.\RsyncTransferWithVPN.ps1 -VPNPassword 'your_password' -SaveCredentials
```

## Support

- **Setup Guide:** See `CONFIG_SETUP.md`
- **Security Cleanup:** See `SECURITY_CLEANUP.md`
- **Issues:** Check script output for detailed error messages

## Summary

The new configuration system provides:
- ✅ **Security:** Sensitive data never committed to git
- ✅ **Simplicity:** One config file for all settings
- ✅ **Flexibility:** Easy to update, override, or use multiple environments
- ✅ **Maintainability:** Clear structure, well-documented

Your sensitive configuration is now secure and private!

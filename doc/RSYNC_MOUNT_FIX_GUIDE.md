# RSYNC MOUNTING FIX GUIDE

## 🔴 THE PROBLEM

Your script was failing with the error:
```
2025-11-13 12:42:24 [ERROR] Fatal error: 找不到網路連線。
```
(Translation: "Network connection not found")

This occurred when trying to execute:
```powershell
net use \\10.67.1.130\e$\Backup\dbc_vm2_2025-09-26 /user:administrator [PASSWORD]
```

## 🔍 ROOT CAUSE ANALYSIS

### What Was Wrong:
1. **Windows Authentication Approach**: The script was trying to use Windows `net use` command to authenticate to the SMB share
2. **DRVFS Mount Dependency**: After Windows auth, it tried to mount the authenticated path via DRVFS in WSL
3. **Network Path Issue**: The Windows `net use` command couldn't find the network path even though ping worked

### Why It Failed:
- The VPN connection allows ping (ICMP) but the SMB/CIFS ports might be filtered differently
- Windows SMB client might have different requirements than WSL's CIFS mount
- The administrative share (e$) might have special access restrictions via Windows networking

## ✅ THE SOLUTION

### Changed Approach:
**FROM**: Windows `net use` → DRVFS mount in WSL
**TO**: Direct CIFS mount in WSL (as per original guide)

### Key Changes:

1. **Removed Windows Authentication**:
   - No more `net use` commands
   - No dependency on Windows SMB client

2. **Direct CIFS Mount in WSL**:
```bash
sudo mount -t cifs '//10.67.1.130/e$/Backup/dbc_vm2_2025-09-26' '/mnt/remote_backup' \
  -o username='administrator',password='[PASSWORD]',vers=3.0,noperm
```

3. **Fixed Mount Point**:
   - Changed from `/mnt/remote` to `/mnt/remote_backup` consistently
   - Matches the original guide exactly

## 📋 PREREQUISITES CHECK

Before running the fixed script, verify these are installed:

```powershell
# 1. Check WSL is installed
wsl echo "WSL works"

# 2. Check rsync is installed in WSL
wsl rsync --version

# 3. Check cifs-utils is installed in WSL
wsl which mount.cifs
```

If any are missing:
```bash
# In WSL/Ubuntu:
sudo apt update
sudo apt install rsync cifs-utils -y
```

## 🧪 TESTING THE FIX

### Test 1: Manual Mount Test
```bash
# In WSL, test the mount manually:
sudo mkdir -p /mnt/remote_backup
sudo mount -t cifs '//10.67.1.130/e$/Backup/dbc_vm2_2025-09-26' '/mnt/remote_backup' \
  -o username='administrator',password='YOUR_PASSWORD',vers=3.0,noperm

# Check if you can see files:
ls -lh /mnt/remote_backup/*.bin

# Unmount when done:
sudo umount /mnt/remote_backup
```

### Test 2: Run Fixed Script
```powershell
# Copy the fixed script
Copy-Item "RsyncTransferWithVPN.ps1" "C:\Scripts\" -Force

# Run with your test file
C:\Scripts\RsyncTransferWithVPN.ps1 `
    -SourceFile "test-100MB.bin" `
    -VPNPassword "YOUR_VPN_PASSWORD" `
    -SharePassword "YOUR_SHARE_PASSWORD" `
    -EnforceSchedule:$false
```

## 🎯 WHY THIS FIX WORKS

1. **WSL's CIFS client** is more compatible with Linux-style SMB shares
2. **Direct mounting** bypasses Windows networking stack issues
3. **No intermediate authentication** - simpler, more reliable
4. **Follows the original guide** exactly as intended

## 🚀 DEPLOYMENT

```powershell
# 1. Backup old script
Copy-Item "C:\Scripts\RsyncTransferWithVPN.ps1" `
          "C:\Scripts\RsyncTransferWithVPN.ps1.bak" -Force

# 2. Deploy fixed script
Copy-Item "RsyncTransferWithVPN.ps1" "C:\Scripts\" -Force

# 3. Test with small file first
C:\Scripts\RsyncTransferWithVPN.ps1 `
    -SourceFile "test-100MB.bin" `
    -VPNPassword $vpnPwd `
    -SharePassword $sharePwd `
    -EnforceSchedule:$false

# 4. If successful, run production transfer
C:\Scripts\RsyncTransferWithVPN.ps1 `
    -SourceFile "dbc_vm2D2025-09-25T220023_8C1E.vbk" `
    -VPNPassword $vpnPwd `
    -SharePassword $sharePwd
```

## 📊 MONITORING

Watch the logs for successful mount:
```
2025-11-13 XX:XX:XX [INFO] Mounting remote share in WSL using CIFS...
2025-11-13 XX:XX:XX [SUCCESS] Server 10.67.1.130 is reachable
2025-11-13 XX:XX:XX [INFO] Mounting share using CIFS...
2025-11-13 XX:XX:XX [SUCCESS] Mount successful! File found:
2025-11-13 XX:XX:XX [INFO] -rw-r--r-- 1 root root 503G Sep 26 06:33 /mnt/remote_backup/dbc_vm2D2025-09-25T220023_8C1E.vbk
```

## ⚠️ TROUBLESHOOTING

### If Mount Still Fails:

1. **Try SMB version 2.1**:
   - The script automatically falls back to `vers=2.1` if `vers=3.0` fails

2. **Check credentials**:
```bash
# Test with smbclient first
wsl smbclient //10.67.1.130/e$ -U administrator
# Enter password when prompted
# If successful, type 'ls' to list files, then 'exit'
```

3. **Check special characters in password**:
   - If password has single quotes, the script escapes them
   - Try changing password to alphanumeric only for testing

4. **Verify VPN allows SMB ports**:
```powershell
Test-NetConnection -ComputerName 10.67.1.130 -Port 445
Test-NetConnection -ComputerName 10.67.1.130 -Port 139
```

## 📝 SUMMARY

The key insight is that Windows `net use` and WSL CIFS mounts work differently:
- **Windows net use**: Uses Windows SMB client, NTLM/Kerberos auth, Windows networking stack
- **WSL CIFS mount**: Uses Linux CIFS client, simpler auth, Linux networking stack

By switching to direct CIFS mounting in WSL (as the original guide intended), we bypass the Windows networking issues completely.

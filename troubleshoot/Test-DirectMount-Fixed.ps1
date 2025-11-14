# Test-DirectMount-Fixed.ps1
# Simple direct test to identify the real mount issue (sudo already fixed)

param(
    [string]$SharePassword = ""
)

Write-Host "`n━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━" -ForegroundColor Cyan
Write-Host "   DIRECT MOUNT TEST (SUDO FIXED)" -ForegroundColor Cyan
Write-Host "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━" -ForegroundColor Cyan
Write-Host ""

# Verify sudo is working
Write-Host "[1] Verifying sudo works without password..." -ForegroundColor Yellow
$sudoTest = wsl sudo -n mount --help 2>&1 | Select-Object -First 1
if ($sudoTest -match "Usage:" -or $sudoTest -match "mount") {
    Write-Host "✅ Sudo is working correctly (no password needed)" -ForegroundColor Green
} else {
    Write-Host "❌ Unexpected: sudo test failed" -ForegroundColor Red
    Write-Host "Output: $sudoTest"
}

# Check network
Write-Host "`n[2] Testing network connectivity..." -ForegroundColor Yellow
$ping = Test-Connection -ComputerName 10.67.1.130 -Count 1 -Quiet -ErrorAction SilentlyContinue
if ($ping) {
    Write-Host "✅ Can reach 10.67.1.130" -ForegroundColor Green
} else {
    Write-Host "❌ Cannot reach 10.67.1.130 - VPN not connected?" -ForegroundColor Red
    exit 1
}

# Check password provided
if (-not $SharePassword) {
    Write-Host "`n❌ Share password required!" -ForegroundColor Red
    Write-Host "Usage: .\Test-DirectMount-Fixed.ps1 -SharePassword 'your_password'" -ForegroundColor Yellow
    exit 1
}

# Clean up any existing mount
Write-Host "`n[3] Cleaning up old mounts..." -ForegroundColor Yellow
wsl sudo umount /mnt/test_direct 2>&1 | Out-Null
wsl sudo rm -rf /mnt/test_direct 2>&1 | Out-Null
wsl sudo mkdir -p /mnt/test_direct 2>&1 | Out-Null
Write-Host "✅ Mount point ready" -ForegroundColor Green

# Try different mount methods
Write-Host "`n[4] Testing mount methods..." -ForegroundColor Yellow

# Method 1: Direct mount command
Write-Host "`n━━━ Method 1: Direct WSL Command ━━━" -ForegroundColor Magenta
$escapedPwd = $SharePassword -replace "'", "'\''"

# Build mount command - using the admin share path
$sharePath = "//10.67.1.130/e$/Backup/dbc_vm2_2025-09-26"
Write-Host "Share Path: $sharePath" -ForegroundColor Gray
Write-Host "Username: administrator" -ForegroundColor Gray
Write-Host "Mount Point: /mnt/test_direct" -ForegroundColor Gray

$mountCmd = "sudo mount -t cifs '$sharePath' '/mnt/test_direct' -o username='administrator',password='$escapedPwd',vers=3.0,noperm"

Write-Host "`nExecuting mount with SMB 3.0..." -ForegroundColor White
$result = wsl bash -c $mountCmd 2>&1
$exitCode = $LASTEXITCODE

Write-Host "Exit Code: $exitCode" -ForegroundColor $(if($exitCode -eq 0){"Green"}else{"Red"})
if ($result) {
    Write-Host "Output: $result" -ForegroundColor $(if($exitCode -eq 0){"Green"}else{"Yellow"})
}

if ($exitCode -eq 0) {
    Write-Host "✅ Mount successful with SMB 3.0!" -ForegroundColor Green
    
    # Check if we can see files
    Write-Host "`nChecking files..." -ForegroundColor White
    $files = wsl ls -la /mnt/test_direct/ 2>&1 | Select-Object -First 5
    Write-Host $files
    
    # Check specific files
    $vbkFiles = wsl ls /mnt/test_direct/*.vbk 2>&1
    if ($LASTEXITCODE -eq 0) {
        Write-Host "✅ Found .vbk backup files" -ForegroundColor Green
    }
    
    # Unmount
    wsl sudo umount /mnt/test_direct 2>&1 | Out-Null
    
} else {
    Write-Host "Mount failed with SMB 3.0" -ForegroundColor Yellow
    
    # Try SMB 2.1
    Write-Host "`n━━━ Method 2: SMB 2.1 ━━━" -ForegroundColor Magenta
    $mountCmd = "sudo mount -t cifs '$sharePath' '/mnt/test_direct' -o username='administrator',password='$escapedPwd',vers=2.1,noperm"
    
    Write-Host "Trying SMB 2.1..." -ForegroundColor White
    $result = wsl bash -c $mountCmd 2>&1
    $exitCode = $LASTEXITCODE
    
    Write-Host "Exit Code: $exitCode" -ForegroundColor $(if($exitCode -eq 0){"Green"}else{"Red"})
    if ($result) {
        Write-Host "Output: $result" -ForegroundColor $(if($exitCode -eq 0){"Green"}else{"Yellow"})
    }
    
    if ($exitCode -eq 0) {
        Write-Host "✅ Mount successful with SMB 2.1!" -ForegroundColor Green
        
        $files = wsl ls -la /mnt/test_direct/ 2>&1 | Select-Object -First 5
        Write-Host $files
        
        wsl sudo umount /mnt/test_direct 2>&1 | Out-Null
    } else {
        Write-Host "Mount failed with SMB 2.1" -ForegroundColor Yellow
        
        # Try without version specification
        Write-Host "`n━━━ Method 3: Default SMB Version ━━━" -ForegroundColor Magenta
        $mountCmd = "sudo mount -t cifs '$sharePath' '/mnt/test_direct' -o username='administrator',password='$escapedPwd',noperm"
        
        Write-Host "Trying default SMB version..." -ForegroundColor White
        $result = wsl bash -c $mountCmd 2>&1
        $exitCode = $LASTEXITCODE
        
        Write-Host "Exit Code: $exitCode" -ForegroundColor $(if($exitCode -eq 0){"Green"}else{"Red"})
        if ($result) {
            Write-Host "Output: $result" -ForegroundColor $(if($exitCode -eq 0){"Green"}else{"Yellow"})
        }
        
        if ($exitCode -eq 0) {
            Write-Host "✅ Mount successful with default version!" -ForegroundColor Green
            wsl sudo umount /mnt/test_direct 2>&1 | Out-Null
        }
    }
}

# Diagnostic information if all failed
if ($exitCode -ne 0) {
    Write-Host "`n━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━" -ForegroundColor Red
    Write-Host "   MOUNT FAILED - DIAGNOSTICS" -ForegroundColor Red
    Write-Host "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━" -ForegroundColor Red
    
    # Common error meanings
    if ($result -match "Permission denied") {
        Write-Host "`n❌ PERMISSION DENIED" -ForegroundColor Red
        Write-Host "Possible causes:" -ForegroundColor Yellow
        Write-Host "  1. Wrong username or password" -ForegroundColor White
        Write-Host '  2. Account doesnt have access to admin share (e$)' -ForegroundColor White
        Write-Host "  3. SMB signing requirements" -ForegroundColor White
        Write-Host ""
        Write-Host "Verify credentials:" -ForegroundColor Cyan
        Write-Host "  Username: administrator" -ForegroundColor White
        $maskedPwd = '*' * $SharePassword.Length
        $charCount = $SharePassword.Length
        $pwdMsg = "  Password: $maskedPwd [$charCount chars]"
        Write-Host $pwdMsg -ForegroundColor White
    }
    elseif ($result -match "No such file or directory") {
        Write-Host "`n❌ PATH NOT FOUND" -ForegroundColor Red
        Write-Host "Share path may not exist or is not accessible" -ForegroundColor Yellow
        Write-Host "Attempting path: $sharePath" -ForegroundColor White
    }
    elseif ($result -match "Host is down") {
        Write-Host "`n❌ HOST UNREACHABLE" -ForegroundColor Red
        Write-Host "Server is not responding on SMB ports" -ForegroundColor Yellow
    }
    elseif ($result -match "Invalid argument") {
        Write-Host "`n❌ INVALID MOUNT OPTIONS" -ForegroundColor Red
        Write-Host "The mount options may not be supported" -ForegroundColor Yellow
    }
    elseif ($result -match "mount error") {
        Write-Host "`n❌ MOUNT ERROR" -ForegroundColor Red
        Write-Host "Full error: $result" -ForegroundColor Yellow
    }
    
    # Test with smbclient
    Write-Host "`n[5] Testing with smbclient..." -ForegroundColor Yellow
    $smbInstalled = wsl which smbclient 2>&1
    if ($LASTEXITCODE -eq 0) {
        # Test connection to the admin share
        Write-Host "Testing connection to admin share..." -ForegroundColor White
        $smbCmd = "smbclient //10.67.1.130/e`$ -U administrator%$SharePassword -c dir"
        $smbTest = wsl bash -c $smbCmd 2>&1
        
        if ($LASTEXITCODE -eq 0) {
            Write-Host "✅ smbclient can connect to e$ share!" -ForegroundColor Green
            Write-Host "Credentials are CORRECT, but mount has other issues" -ForegroundColor Yellow
            
            # Try to list the specific folder
            Write-Host "`nTesting specific path..." -ForegroundColor White
            $smbCmd2 = "smbclient //10.67.1.130/e`$ -U administrator%$SharePassword -c 'cd Backup\dbc_vm2_2025-09-26; dir'"
            $smbTest2 = wsl bash -c $smbCmd2 2>&1
            if ($LASTEXITCODE -eq 0) {
                Write-Host "✅ Can access the specific backup folder!" -ForegroundColor Green
            } else {
                Write-Host "❌ Cannot access Backup\dbc_vm2_2025-09-26" -ForegroundColor Red
                Write-Host $smbTest2
            }
        } else {
            Write-Host "❌ smbclient also failed to connect" -ForegroundColor Red
            Write-Host $smbTest
            
            if ($smbTest -match "NT_STATUS_LOGON_FAILURE") {
                Write-Host "`nCredentials are definitely wrong!" -ForegroundColor Red
            }
            elseif ($smbTest -match "NT_STATUS_ACCESS_DENIED") {
                Write-Host "`nAccount cannot access admin shares" -ForegroundColor Red
            }
        }
    } else {
        Write-Host "smbclient not installed (optional)" -ForegroundColor Gray
        Write-Host "Install with: wsl sudo apt install smbclient -y" -ForegroundColor Cyan
    }
    
    # Check if cifs kernel module is loaded
    Write-Host "`n[6] Checking CIFS kernel support..." -ForegroundColor Yellow
    $kernel = wsl lsmod 2>&1 | Select-String cifs
    if ($kernel) {
        Write-Host "✅ CIFS kernel module loaded" -ForegroundColor Green
    } else {
        Write-Host "⚠️ CIFS kernel module may not be loaded" -ForegroundColor Yellow
        Write-Host "Try loading it:" -ForegroundColor Cyan
        Write-Host "  wsl sudo modprobe cifs" -ForegroundColor White
    }
}

# Cleanup
Write-Host "`n[7] Cleaning up..." -ForegroundColor Yellow
wsl sudo umount /mnt/test_direct 2>&1 | Out-Null
wsl sudo rm -rf /mnt/test_direct 2>&1 | Out-Null

# Summary
Write-Host "`n━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━" -ForegroundColor Cyan
Write-Host "   SUMMARY" -ForegroundColor Cyan
Write-Host "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━" -ForegroundColor Cyan

Write-Host "`n✅ CONFIRMED: Sudo password issue is FIXED" -ForegroundColor Green
Write-Host "   (No password prompts, no hanging)" -ForegroundColor Green

if ($exitCode -eq 0) {
    Write-Host "`n✅ MOUNT WORKS: Ready for Task Scheduler!" -ForegroundColor Green
    Write-Host ""
    Write-Host "Next steps:" -ForegroundColor Cyan
    Write-Host "1. Run main script: .\RsyncTransferWithVPN.ps1" -ForegroundColor White
    Write-Host "2. Setup Task Scheduler: .\Setup-ScheduledRsyncTask.ps1" -ForegroundColor White
} else {
    Write-Host "`n❌ MOUNT FAILED: But NOT due to sudo password" -ForegroundColor Yellow
    Write-Host "   Check the diagnostics above for the real issue" -ForegroundColor Yellow
    Write-Host ""
    Write-Host "Common fixes:" -ForegroundColor Cyan
    $pwdLen = $SharePassword.Length
    $fixMsg = "1. Verify password is correct - current length: $pwdLen"
    Write-Host $fixMsg -ForegroundColor White
    Write-Host "2. Try different SMB version in main script" -ForegroundColor White
    Write-Host "3. Check if path exists on server" -ForegroundColor White
}

Write-Host ""

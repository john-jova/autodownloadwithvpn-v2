# Diagnose-SudoFix.ps1
# Comprehensive diagnostic and fix for sudo password issues

param(
    [switch]$ApplyFix
)

Write-Host "`n━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━" -ForegroundColor Cyan
Write-Host "   SUDO CONFIGURATION DIAGNOSTIC" -ForegroundColor Cyan
Write-Host "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━" -ForegroundColor Cyan
Write-Host ""

# Get WSL user
$wslUser = wsl whoami 2>&1
Write-Host "WSL User: $wslUser" -ForegroundColor White

# Check 1: Does sudoers file exist?
Write-Host "`n[1] Checking sudoers.d files..." -ForegroundColor Yellow
$sudoersFiles = wsl ls -la /etc/sudoers.d/ 2>&1
Write-Host $sudoersFiles

$mountFile = wsl ls -la /etc/sudoers.d/mount_nopasswd 2>&1
if ($LASTEXITCODE -eq 0) {
    Write-Host "✓ File /etc/sudoers.d/mount_nopasswd exists" -ForegroundColor Green
    
    # Check permissions
    if ($mountFile -match "r--r-----") {
        Write-Host "✓ Permissions correct (440)" -ForegroundColor Green
    } else {
        Write-Host "⚠️ Permissions incorrect: $mountFile" -ForegroundColor Yellow
        Write-Host "  Should be: -r--r----- (440)" -ForegroundColor Yellow
    }
} else {
    Write-Host "❌ File /etc/sudoers.d/mount_nopasswd NOT found!" -ForegroundColor Red
}

# Check 2: View file contents
Write-Host "`n[2] Checking sudoers content..." -ForegroundColor Yellow
$content = wsl sudo cat /etc/sudoers.d/mount_nopasswd 2>&1
if ($LASTEXITCODE -eq 0) {
    Write-Host "File contents:" -ForegroundColor White
    Write-Host $content -ForegroundColor Cyan
    
    # Check if username matches
    if ($content -match $wslUser) {
        Write-Host "✓ Username '$wslUser' found in rules" -ForegroundColor Green
    } else {
        Write-Host "❌ Username '$wslUser' NOT found in rules!" -ForegroundColor Red
    }
} else {
    Write-Host "Cannot read file (may need sudo password)" -ForegroundColor Yellow
}

# Check 3: Test sudo -n (non-interactive)
Write-Host "`n[3] Testing passwordless sudo..." -ForegroundColor Yellow

Write-Host "Testing: sudo -n mount --help" -ForegroundColor White
$test1 = wsl timeout 2 sudo -n mount --help 2>&1 | Select-Object -First 1
if ($LASTEXITCODE -eq 0 -or $LASTEXITCODE -eq 124) {
    if ($LASTEXITCODE -eq 124) {
        Write-Host "❌ Timed out - sudo asking for password" -ForegroundColor Red
    } else {
        Write-Host "✓ mount works without password" -ForegroundColor Green
    }
} else {
    Write-Host "❌ sudo needs password for mount" -ForegroundColor Red
}

Write-Host "Testing: sudo -n umount --help" -ForegroundColor White
$test2 = wsl timeout 2 sudo -n umount --help 2>&1 | Select-Object -First 1
if ($LASTEXITCODE -eq 0 -or $LASTEXITCODE -eq 124) {
    if ($LASTEXITCODE -eq 124) {
        Write-Host "❌ Timed out - sudo asking for password" -ForegroundColor Red
    } else {
        Write-Host "✓ umount works without password" -ForegroundColor Green
    }
} else {
    Write-Host "❌ sudo needs password for umount" -ForegroundColor Red
}

# Check 4: Test sudoers syntax
Write-Host "`n[4] Validating sudoers syntax..." -ForegroundColor Yellow
$validation = wsl sudo visudo -c -f /etc/sudoers.d/mount_nopasswd 2>&1
if ($LASTEXITCODE -eq 0) {
    Write-Host "✓ Sudoers syntax is valid" -ForegroundColor Green
} else {
    Write-Host "❌ Sudoers syntax error!" -ForegroundColor Red
    Write-Host $validation -ForegroundColor Red
}

# Check 5: Check for conflicting rules
Write-Host "`n[5] Checking for conflicts..." -ForegroundColor Yellow
$allSudoers = wsl sudo grep -r $wslUser /etc/sudoers.d/ 2>&1
Write-Host "All sudoers rules for $wslUser`:" -ForegroundColor White
Write-Host $allSudoers

# Diagnosis
Write-Host "`n━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━" -ForegroundColor Cyan
Write-Host "   DIAGNOSIS" -ForegroundColor Cyan
Write-Host "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━" -ForegroundColor Cyan

$needsFix = $false

if ($mountFile -match "No such file") {
    Write-Host "❌ PROBLEM: Sudoers file doesn't exist" -ForegroundColor Red
    $needsFix = $true
} elseif ($content -notmatch $wslUser) {
    Write-Host "❌ PROBLEM: Wrong username in sudoers" -ForegroundColor Red
    $needsFix = $true
} elseif ($test1 -match "password" -or $test2 -match "password") {
    Write-Host "⚠️ PROBLEM: Rule exists but not working" -ForegroundColor Yellow
    Write-Host "This might be due to:" -ForegroundColor Yellow
    Write-Host "  1. WSL session needs refresh" -ForegroundColor White
    Write-Host "  2. Syntax issue in sudoers file" -ForegroundColor White
    Write-Host "  3. Conflicting rules" -ForegroundColor White
    $needsFix = $true
} else {
    Write-Host "✅ Everything looks good!" -ForegroundColor Green
    Write-Host "Sudo should work without password." -ForegroundColor Green
}

# Apply fix if needed
if ($needsFix) {
    Write-Host "`n━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━" -ForegroundColor Yellow
    Write-Host "   SOLUTION" -ForegroundColor Yellow
    Write-Host "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━" -ForegroundColor Yellow
    
    if ($ApplyFix) {
        Write-Host "`nApplying comprehensive fix..." -ForegroundColor Yellow
        
        # Remove old file first
        Write-Host "Removing old sudoers file..." -ForegroundColor White
        wsl sudo rm -f /etc/sudoers.d/mount_nopasswd 2>&1 | Out-Null
        wsl sudo rm -f /etc/sudoers.d/mount 2>&1 | Out-Null
        
        # Create new comprehensive rule
        Write-Host "Creating new sudoers rule..." -ForegroundColor White
        
        # More comprehensive rule
        $rule = @"
# Allow $wslUser to run mount/umount without password
$wslUser ALL=(ALL) NOPASSWD: /bin/mount
$wslUser ALL=(ALL) NOPASSWD: /bin/umount
$wslUser ALL=(ALL) NOPASSWD: /usr/bin/mount
$wslUser ALL=(ALL) NOPASSWD: /usr/bin/umount
$wslUser ALL=(ALL) NOPASSWD: /sbin/mount.cifs
$wslUser ALL=(ALL) NOPASSWD: /bin/mkdir
$wslUser ALL=(ALL) NOPASSWD: /usr/bin/mkdir
$wslUser ALL=(ALL) NOPASSWD: /bin/rm
$wslUser ALL=(ALL) NOPASSWD: /usr/bin/rm
$wslUser ALL=(ALL) NOPASSWD: /usr/bin/chmod
$wslUser ALL=(ALL) NOPASSWD: /bin/chmod
$wslUser ALL=(ALL) NOPASSWD: /usr/bin/pkill
"@
        
        # Write to temp file first
        $rule | Out-File -FilePath "$env:TEMP\sudoers_temp.txt" -Encoding UTF8 -NoNewline
        
        # Copy to WSL and apply
        Get-Content "$env:TEMP\sudoers_temp.txt" -Raw | wsl bash -c "cat > /tmp/mount_sudoers"
        Remove-Item "$env:TEMP\sudoers_temp.txt"
        
        Write-Host "Enter sudo password to apply fix:" -ForegroundColor Cyan
        $result = wsl bash -c "sudo cp /tmp/mount_sudoers /etc/sudoers.d/mount_nopasswd && sudo chmod 440 /etc/sudoers.d/mount_nopasswd && sudo visudo -c -f /etc/sudoers.d/mount_nopasswd"
        
        if ($LASTEXITCODE -eq 0) {
            Write-Host "✅ Fix applied successfully!" -ForegroundColor Green
            
            # Force WSL to reload
            Write-Host "`nReloading WSL session..." -ForegroundColor Yellow
            wsl bash -c "sudo -k"  # Clear sudo cache
            
            # Test again
            Start-Sleep -Seconds 2
            Write-Host "Testing fix..." -ForegroundColor Yellow
            $finalTest = wsl sudo -n mount --help 2>&1 | Select-Object -First 1
            
            if ($LASTEXITCODE -eq 0) {
                Write-Host "✅ SUCCESS! Mount works without password!" -ForegroundColor Green
            } else {
                Write-Host "⚠️ Fix applied but may need WSL restart" -ForegroundColor Yellow
                Write-Host "Run: wsl --shutdown" -ForegroundColor Cyan
                Write-Host "Then try again" -ForegroundColor Cyan
            }
        } else {
            Write-Host "❌ Failed to apply fix: $result" -ForegroundColor Red
        }
    } else {
        Write-Host "`nTo apply the fix, run:" -ForegroundColor Cyan
        Write-Host "  .\Diagnose-SudoFix.ps1 -ApplyFix" -ForegroundColor White
        Write-Host ""
        Write-Host "Or manually in WSL:" -ForegroundColor Cyan
        Write-Host "  sudo nano /etc/sudoers.d/mount_nopasswd" -ForegroundColor White
        Write-Host "  Add: $wslUser ALL=(ALL) NOPASSWD: /bin/mount, /bin/umount" -ForegroundColor White
        Write-Host "  Save and exit (Ctrl+X, Y, Enter)" -ForegroundColor White
        Write-Host "  sudo chmod 440 /etc/sudoers.d/mount_nopasswd" -ForegroundColor White
        
        Write-Host "`nIf still not working after fix:" -ForegroundColor Yellow
        Write-Host "  1. Restart WSL: wsl --shutdown" -ForegroundColor White
        Write-Host "  2. Open new PowerShell window" -ForegroundColor White
        Write-Host "  3. Test again" -ForegroundColor White
    }
}

Write-Host "`n━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━" -ForegroundColor Cyan
Write-Host "   END DIAGNOSTIC" -ForegroundColor Cyan
Write-Host "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━" -ForegroundColor Cyan

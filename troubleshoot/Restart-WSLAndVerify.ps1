# Restart-WSLAndVerify.ps1
# Restarts WSL to ensure sudo fix takes effect

Write-Host "`n━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━" -ForegroundColor Cyan
Write-Host "   WSL RESTART & VERIFICATION" -ForegroundColor Cyan
Write-Host "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━" -ForegroundColor Cyan
Write-Host ""

# Check current status
Write-Host "[1] Current Status Check..." -ForegroundColor Yellow
$beforeTest = wsl sudo -n mount --help 2>&1 | Select-Object -First 1
if ($LASTEXITCODE -eq 0) {
    Write-Host "✅ Sudo already working without password!" -ForegroundColor Green
    Write-Host "No restart needed." -ForegroundColor Green
    
    $response = Read-Host "`nRestart WSL anyway? (y/n)"
    if ($response -ne 'y') {
        exit 0
    }
} else {
    Write-Host "❌ Sudo still requires password" -ForegroundColor Yellow
    Write-Host "Restarting WSL to apply sudoers changes..." -ForegroundColor White
}

# Shutdown WSL
Write-Host "`n[2] Shutting down WSL..." -ForegroundColor Yellow
wsl --shutdown

Write-Host "Waiting for WSL to fully stop (5 seconds)..." -ForegroundColor White
Start-Sleep -Seconds 5

# Restart WSL
Write-Host "`n[3] Starting WSL..." -ForegroundColor Yellow
$testStart = wsl echo "WSL Started" 2>&1
if ($testStart -eq "WSL Started") {
    Write-Host "✓ WSL started successfully" -ForegroundColor Green
} else {
    Write-Host "⚠️ WSL may need manual start" -ForegroundColor Yellow
}

# Clear sudo cache
Write-Host "`n[4] Clearing sudo cache..." -ForegroundColor Yellow
wsl sudo -k 2>&1 | Out-Null

# Verify sudoers file exists
Write-Host "`n[5] Checking sudoers file..." -ForegroundColor Yellow
$fileCheck = wsl ls -la /etc/sudoers.d/mount_nopasswd 2>&1
if ($LASTEXITCODE -eq 0) {
    Write-Host "✓ Sudoers file exists" -ForegroundColor Green
    Write-Host $fileCheck
    
    # Show contents
    $content = wsl cat /etc/sudoers.d/mount_nopasswd 2>&1
    if ($LASTEXITCODE -eq 0) {
        Write-Host "`nFile contents:" -ForegroundColor White
        Write-Host $content -ForegroundColor Cyan
    }
} else {
    Write-Host "❌ Sudoers file NOT found!" -ForegroundColor Red
    Write-Host "Run: .\Fix-SudoPassword-Simple.ps1" -ForegroundColor Yellow
    exit 1
}

# Test sudo without password
Write-Host "`n[6] Testing sudo mount..." -ForegroundColor Yellow

# Test with timeout to avoid hanging
$mountTest = ""
$job = Start-Job -ScriptBlock { wsl sudo -n mount --help 2>&1 }
$completed = Wait-Job -Job $job -Timeout 3
if ($completed) {
    $mountTest = Receive-Job -Job $job
    Remove-Job -Job $job
    
    if ($job.State -eq "Completed" -and $mountTest) {
        Write-Host "✅ SUCCESS: Mount works without password!" -ForegroundColor Green
        $success = $true
    } else {
        Write-Host "❌ Mount still requires password" -ForegroundColor Red
        $success = $false
    }
} else {
    Stop-Job -Job $job
    Remove-Job -Job $job -Force
    Write-Host "❌ Command timed out - sudo asking for password" -ForegroundColor Red
    $success = $false
}

# Final status
Write-Host "`n━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━" -ForegroundColor Cyan
Write-Host "   FINAL STATUS" -ForegroundColor Cyan
Write-Host "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━" -ForegroundColor Cyan

if ($success) {
    Write-Host "`n✅ READY FOR UNATTENDED OPERATION!" -ForegroundColor Green
    Write-Host "Sudo password issue is FIXED." -ForegroundColor Green
    Write-Host ""
    Write-Host "You can now run:" -ForegroundColor Cyan
    Write-Host "  1. .\Test-CIFSMount-Corrected.ps1 -SharePassword 'pwd'" -ForegroundColor White
    Write-Host "  2. .\RsyncTransferWithVPN.ps1" -ForegroundColor White
    Write-Host "  3. Task Scheduler (fully unattended)" -ForegroundColor White
} else {
    Write-Host "`n⚠️ STILL NOT WORKING" -ForegroundColor Yellow
    Write-Host ""
    Write-Host "Try these steps:" -ForegroundColor Cyan
    Write-Host ""
    Write-Host "1. Run comprehensive diagnostic:" -ForegroundColor White
    Write-Host "   .\Diagnose-SudoFix.ps1 -ApplyFix" -ForegroundColor Cyan
    Write-Host ""
    Write-Host "2. Manual fix in WSL:" -ForegroundColor White
    Write-Host "   wsl" -ForegroundColor Cyan
    $wslUser = wsl whoami 2>&1
    Write-Host "   sudo nano /etc/sudoers.d/mount_nopasswd" -ForegroundColor Cyan
    Write-Host "   # Add this line:" -ForegroundColor Gray
    Write-Host "   $wslUser ALL=(ALL) NOPASSWD: /bin/mount, /bin/umount" -ForegroundColor Yellow
    Write-Host "   # Save with Ctrl+X, Y, Enter" -ForegroundColor Gray
    Write-Host "   sudo chmod 440 /etc/sudoers.d/mount_nopasswd" -ForegroundColor Cyan
    Write-Host "   exit" -ForegroundColor Cyan
    Write-Host ""
    Write-Host "3. Then run this script again:" -ForegroundColor White
    Write-Host "   .\Restart-WSLAndVerify.ps1" -ForegroundColor Cyan
}

Write-Host ""

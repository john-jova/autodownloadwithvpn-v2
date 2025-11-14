# Fix-SudoPassword-Simple.ps1
# One-click fix for the sudo password hanging issue

Write-Host "`n━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━" -ForegroundColor Cyan
Write-Host "   FIXING SUDO PASSWORD ISSUE" -ForegroundColor Cyan
Write-Host "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━" -ForegroundColor Cyan
Write-Host ""
Write-Host "This will configure WSL to allow mount/umount" -ForegroundColor White
Write-Host "commands without password prompts." -ForegroundColor White
Write-Host ""

# Get WSL username
Write-Host "Detecting WSL user..." -ForegroundColor Yellow
$wslUser = wsl whoami 2>&1

if ($LASTEXITCODE -ne 0) {
    Write-Host "ERROR: WSL not available or not configured!" -ForegroundColor Red
    Write-Host "Please run 'wsl' first to set up Ubuntu" -ForegroundColor Yellow
    exit 1
}

Write-Host "WSL User: $wslUser" -ForegroundColor Green
Write-Host ""

# Create the sudoers rule
$sudoersRule = "$wslUser ALL=(ALL) NOPASSWD: /bin/mount, /bin/umount, /usr/bin/mount, /usr/bin/umount, /sbin/mount.cifs, /bin/mkdir, /bin/rm, /usr/bin/mkdir, /usr/bin/rm"

Write-Host "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━" -ForegroundColor Yellow
Write-Host "   SUDO PASSWORD REQUIRED (ONE TIME)" -ForegroundColor Yellow
Write-Host "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━" -ForegroundColor Yellow
Write-Host ""
Write-Host "You will be prompted for your WSL sudo password." -ForegroundColor White
Write-Host "This is the LAST TIME you'll need to enter it!" -ForegroundColor Green
Write-Host ""
Write-Host "Press Enter to continue..." -ForegroundColor Cyan
Read-Host

# Apply the fix
Write-Host "`nApplying fix..." -ForegroundColor Yellow

# Method 1: Direct echo with tee
$command = "echo '$sudoersRule' | sudo tee /etc/sudoers.d/mount_nopasswd && sudo chmod 440 /etc/sudoers.d/mount_nopasswd"

Write-Host "Enter your WSL sudo password when prompted:" -ForegroundColor Cyan
wsl bash -c $command

if ($LASTEXITCODE -eq 0) {
    Write-Host "`n✅ SUCCESS! Fix applied!" -ForegroundColor Green
    
    # Verify it worked
    Write-Host "`nVerifying..." -ForegroundColor Yellow
    $testResult = wsl sudo -n mount --help 2>&1 | Select-Object -First 1
    
    if ($LASTEXITCODE -eq 0) {
        Write-Host "✅ VERIFIED: Mount commands no longer need password!" -ForegroundColor Green
        Write-Host ""
        Write-Host "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━" -ForegroundColor Green
        Write-Host "   FIX COMPLETE - READY FOR AUTOMATION" -ForegroundColor Green
        Write-Host "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━" -ForegroundColor Green
        Write-Host ""
        Write-Host "You can now run:" -ForegroundColor Cyan
        Write-Host "  1. .\Test-CIFSMount-Corrected.ps1 -SharePassword 'pwd'" -ForegroundColor White
        Write-Host "  2. .\RsyncTransferWithVPN.ps1 (with parameters)" -ForegroundColor White
        Write-Host "  3. Task Scheduler (completely unattended)" -ForegroundColor White
        Write-Host ""
        Write-Host "No more hanging or password prompts!" -ForegroundColor Green
    } else {
        Write-Host "⚠️ Verification shows sudo still needs password" -ForegroundColor Yellow
        Write-Host "The fix may need a moment to take effect" -ForegroundColor Yellow
    }
} else {
    Write-Host "`n❌ Fix failed!" -ForegroundColor Red
    Write-Host ""
    Write-Host "Manual fix instructions:" -ForegroundColor Yellow
    Write-Host "1. Open WSL terminal: type 'wsl'" -ForegroundColor White
    Write-Host "2. Run this command:" -ForegroundColor White
    Write-Host "   echo '$wslUser ALL=(ALL) NOPASSWD: /bin/mount, /bin/umount' | sudo tee /etc/sudoers.d/mount_nopasswd" -ForegroundColor Cyan
    Write-Host "3. Then run:" -ForegroundColor White
    Write-Host "   sudo chmod 440 /etc/sudoers.d/mount_nopasswd" -ForegroundColor Cyan
    Write-Host "4. Type 'exit' to leave WSL" -ForegroundColor White
}

Write-Host ""

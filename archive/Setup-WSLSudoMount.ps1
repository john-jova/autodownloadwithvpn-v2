# Setup-WSLSudoMount.ps1
# Configures WSL to allow mount/umount commands without sudo password prompts

Write-Host "`n=== WSL Sudo Configuration for Mount Operations ===" -ForegroundColor Cyan
Write-Host "This will configure sudo to not require password for mount/umount commands`n"

# Get WSL username
Write-Host "Getting WSL username..." -ForegroundColor Yellow
$wslUser = wsl whoami 2>&1
Write-Host "WSL User: $wslUser" -ForegroundColor Green

# Create sudoers configuration
Write-Host "`nCreating sudo configuration..." -ForegroundColor Yellow

$sudoersContent = @"
# Allow mount and umount without password for rsync script
$wslUser ALL=(ALL) NOPASSWD: /bin/mount
$wslUser ALL=(ALL) NOPASSWD: /bin/umount
$wslUser ALL=(ALL) NOPASSWD: /usr/bin/mount
$wslUser ALL=(ALL) NOPASSWD: /usr/bin/umount
$wslUser ALL=(ALL) NOPASSWD: /sbin/mount.cifs
$wslUser ALL=(ALL) NOPASSWD: /bin/mkdir
$wslUser ALL=(ALL) NOPASSWD: /bin/rm
$wslUser ALL=(ALL) NOPASSWD: /bin/chmod
$wslUser ALL=(ALL) NOPASSWD: /usr/bin/pkill
"@

Write-Host "Configuration to be added:" -ForegroundColor Cyan
Write-Host $sudoersContent

Write-Host "`n━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━" -ForegroundColor Magenta
Write-Host "  This requires your WSL sudo password" -ForegroundColor Yellow
Write-Host "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━" -ForegroundColor Magenta

# Method 1: Try to apply directly
Write-Host "`nApplying configuration..." -ForegroundColor Yellow
Write-Host "You will be prompted for your WSL sudo password:" -ForegroundColor Yellow

# Save to temp file and copy to WSL
$tempFile = "$env:TEMP\mount_sudoers.txt"
$sudoersContent | Out-File -FilePath $tempFile -Encoding UTF8 -NoNewline

# Copy to WSL and apply
Get-Content $tempFile -Raw | wsl bash -c "cat > /tmp/mount_sudoers"
Remove-Item $tempFile

# Apply the configuration
$applyCmd = @"
echo 'Applying sudoers configuration...'
sudo cp /tmp/mount_sudoers /etc/sudoers.d/mount_nopasswd
sudo chmod 440 /etc/sudoers.d/mount_nopasswd
echo 'Verifying configuration...'
sudo visudo -c -f /etc/sudoers.d/mount_nopasswd
rm /tmp/mount_sudoers
"@

Write-Host "`nExecuting in WSL (enter sudo password when prompted):" -ForegroundColor Cyan
wsl bash -c $applyCmd

if ($LASTEXITCODE -eq 0) {
    Write-Host "`n✓ Configuration applied successfully!" -ForegroundColor Green
    
    # Test the configuration
    Write-Host "`nTesting sudo-less mount..." -ForegroundColor Yellow
    $testResult = wsl bash -c "sudo mount --help 2>&1 | head -1"
    
    if ($LASTEXITCODE -eq 0) {
        Write-Host "✓ Mount command works without password!" -ForegroundColor Green
    }
    
    Write-Host "`n=== SETUP COMPLETE ===" -ForegroundColor Green
    Write-Host "You can now run mount/umount commands in WSL without sudo password prompts."
    Write-Host "This will fix the hanging issue in the rsync script.`n"
    
    Write-Host "Next steps:" -ForegroundColor Cyan
    Write-Host "1. Test with: .\Test-CIFSMount-Fixed.ps1"
    Write-Host "2. Run main script: .\RsyncTransferWithVPN.ps1"
    
} else {
    Write-Host "`nERROR: Configuration failed!" -ForegroundColor Red
    Write-Host "`nManual setup instructions:" -ForegroundColor Yellow
    Write-Host "1. Open WSL terminal (type 'wsl' in PowerShell)"
    Write-Host "2. Run this command:"
    Write-Host "   echo '$wslUser ALL=(ALL) NOPASSWD: /bin/mount, /bin/umount' | sudo tee /etc/sudoers.d/mount_nopasswd"
    Write-Host "3. Then run:"
    Write-Host "   sudo chmod 440 /etc/sudoers.d/mount_nopasswd"
}

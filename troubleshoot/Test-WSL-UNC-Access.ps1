# Quick test: Can WSL access the UNC path directly?

# Test if Windows has access
$uncPath = "\\10.67.1.130\e$\Backup\dbc_vm2_2025-09-26"
Write-Host "Testing Windows access to: $uncPath"

if (Test-Path $uncPath) {
    Write-Host "✓ Windows can access the path" -ForegroundColor Green
    
    # Convert to WSL format
    # WSL can access UNC paths as: //wsl$/Ubuntu/mnt/...
    # Or we can use: //server/share format directly
    
    Write-Host "`nTesting WSL access..."
    
    # Method 1: Try UNC path directly in WSL
    $wslUncPath = $uncPath -replace "\\\\", "//" -replace "\\", "/"
    Write-Host "WSL UNC path: $wslUncPath"
    
    $result = wsl ls "$wslUncPath" 2>&1
    if ($LASTEXITCODE -eq 0) {
        Write-Host "✓ WSL can access UNC path directly!" -ForegroundColor Green
        Write-Host "Files found:"
        Write-Host $result
    } else {
        Write-Host "✗ WSL cannot access UNC directly" -ForegroundColor Red
        Write-Host "Error: $result"
        
        # Method 2: Try using DRVFS to mount UNC
        Write-Host "`nTrying to mount UNC in WSL..."
        wsl sudo mkdir -p /mnt/remote 2>&1 | Out-Null
        
        $mountCmd = "sudo mount -t drvfs '$uncPath' /mnt/remote"
        Write-Host "Mount command: $mountCmd"
        
        $mountResult = wsl bash -c $mountCmd 2>&1
        Write-Host "Mount result: $mountResult"
        
        $result = wsl ls /mnt/remote 2>&1
        if ($LASTEXITCODE -eq 0) {
            Write-Host "✓ Successfully mounted in WSL!" -ForegroundColor Green
            Write-Host "Files:"
            Write-Host $result
        } else {
            Write-Host "✗ Mount failed" -ForegroundColor Red
        }
    }
} else {
    Write-Host "✗ Windows cannot access the path (need credentials?)" -ForegroundColor Red
    
    # Try with credentials
    Write-Host "`nAttempting to connect to share first..."
    $sharePath = "\\10.67.1.130\e$"
    $password = Read-Host "Enter share password"
    
    net use $sharePath /user:administrator $password
    
    if (Test-Path $uncPath) {
        Write-Host "✓ Now accessible after authentication" -ForegroundColor Green
    }
}

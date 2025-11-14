# Debug-NetUse.ps1
# Test net use command to see what's failing

param(
    [string]$Path = "\\10.67.1.130\e$\Backup\dbc_vm2_2025-09-26",
    [string]$User = "administrator",
    [string]$Password = ""
)

Write-Host "`n=== Testing net use command ===" -ForegroundColor Cyan

# Test 1: Exact command you run manually
Write-Host "`n[Test 1] Manual-style command:"
Write-Host "Command: net use $Path /user:$User PASSWORD" -ForegroundColor Yellow

$result1 = net use $Path /user:$User $Password 2>&1
Write-Host "Exit code: $LASTEXITCODE"
Write-Host "Output: $result1"

if ($LASTEXITCODE -eq 0) {
    Write-Host "SUCCESS!" -ForegroundColor Green
    
    # Verify access
    if (Test-Path $Path) {
        Write-Host "Can access path: YES" -ForegroundColor Green
        
        # Try listing files
        $files = Get-ChildItem $Path -ErrorAction SilentlyContinue | Select-Object -First 5
        Write-Host "Files found: $($files.Count)"
        $files | ForEach-Object { Write-Host "  - $($_.Name)" }
    } else {
        Write-Host "Can access path: NO" -ForegroundColor Red
    }
    
    # Clean up
    net use $Path /delete /yes 2>&1 | Out-Null
} else {
    Write-Host "FAILED!" -ForegroundColor Red
}

# Test 2: With quotes around password
Write-Host "`n[Test 2] With quotes around password:"
$result2 = net use $Path /user:$User "`"$Password`"" 2>&1
Write-Host "Exit code: $LASTEXITCODE"
Write-Host "Output: $result2"

if ($LASTEXITCODE -eq 0) {
    Write-Host "SUCCESS with quotes!" -ForegroundColor Green
    net use $Path /delete /yes 2>&1 | Out-Null
}

# Test 3: Parent share first
Write-Host "`n[Test 3] Parent share first:"
$parentShare = "\\10.67.1.130\e$"
Write-Host "Command: net use $parentShare /user:$User PASSWORD"

net use $parentShare /delete /yes 2>&1 | Out-Null
$result3 = net use $parentShare /user:$User $Password 2>&1
Write-Host "Exit code: $LASTEXITCODE"
Write-Host "Output: $result3"

if ($LASTEXITCODE -eq 0) {
    Write-Host "Parent share: SUCCESS!" -ForegroundColor Green
    
    # Now test subfolder access
    if (Test-Path $Path) {
        Write-Host "Subfolder accessible: YES" -ForegroundColor Green
    } else {
        Write-Host "Subfolder accessible: NO" -ForegroundColor Red
    }
    
    net use $parentShare /delete /yes 2>&1 | Out-Null
}

# Test 4: Using cmdkey
Write-Host "`n[Test 4] Using cmdkey credential storage:"
cmdkey /delete:10.67.1.130 2>&1 | Out-Null
cmdkey /add:10.67.1.130 /user:$User /pass:$Password 2>&1 | Out-Null

Start-Sleep -Seconds 2

if (Test-Path $Path) {
    Write-Host "Access with cmdkey: SUCCESS!" -ForegroundColor Green
} else {
    Write-Host "Access with cmdkey: FAILED" -ForegroundColor Red
}

cmdkey /delete:10.67.1.130 2>&1 | Out-Null

Write-Host "`n=== Tests Complete ===" -ForegroundColor Cyan

# Remove-SensitiveDataFromHistory.ps1
# Helper script to remove sensitive configuration from git history
#
# WARNING: This script rewrites git history!
# - All collaborators will need to re-clone the repository
# - Existing clones will be out of sync
# - Backup your repository before running this
#
# See SECURITY_CLEANUP.md for detailed instructions and alternatives

param(
    [switch]$DryRun = $false,
    [switch]$Force = $false
)

Write-Host "============================================" -ForegroundColor Yellow
Write-Host "Git History Cleanup - Sensitive Data Removal" -ForegroundColor Yellow
Write-Host "============================================" -ForegroundColor Yellow
Write-Host ""

if (-not $Force) {
    Write-Host "WARNING: This script will rewrite git history!" -ForegroundColor Red
    Write-Host ""
    Write-Host "Before proceeding:" -ForegroundColor Yellow
    Write-Host "  1. Read SECURITY_CLEANUP.md for full details" -ForegroundColor White
    Write-Host "  2. Backup your repository: cp -r .git .git.backup" -ForegroundColor White
    Write-Host "  3. Coordinate with team members" -ForegroundColor White
    Write-Host "  4. Ensure you have git-filter-repo installed" -ForegroundColor White
    Write-Host ""
    Write-Host "To proceed, run with -Force parameter" -ForegroundColor Cyan
    Write-Host "To see what would be changed, run with -DryRun" -ForegroundColor Cyan
    Write-Host ""
    exit 0
}

# Check if git-filter-repo is available
$filterRepoCheck = wsl which git-filter-repo 2>&1
if ($LASTEXITCODE -ne 0) {
    Write-Host "ERROR: git-filter-repo is not installed in WSL" -ForegroundColor Red
    Write-Host ""
    Write-Host "To install:" -ForegroundColor Yellow
    Write-Host "  wsl sudo apt update" -ForegroundColor Gray
    Write-Host "  wsl sudo apt install git-filter-repo -y" -ForegroundColor Gray
    Write-Host ""
    Write-Host "Alternatively, install via pip:" -ForegroundColor Yellow
    Write-Host "  wsl pip3 install git-filter-repo" -ForegroundColor Gray
    Write-Host ""
    exit 1
}

Write-Host "Creating replacement patterns file..." -ForegroundColor Cyan

# Create temporary replacements file
$replacements = @"
vpn.sng01.softlayer.com==>VPN_SERVER_HOSTNAME
johnyue==>VPN_USERNAME
10.67.1.130==>RSYNC_SERVER_IP
dbc_vm2D2025-09-25T220023_8C1E.vbk==>SOURCE_FILE_NAME
E:\\GALAXYLINK==>DESTINATION_PATH
E:\GALAXYLINK==>DESTINATION_PATH
C:\\Scripts==>SCRIPTS_PATH
C:\Scripts==>SCRIPTS_PATH
C:\\Logs==>LOGS_PATH
C:\Logs==>LOGS_PATH
/mnt/e/GALAXYLINK==>WSL_DESTINATION_PATH
"@

$replacementsFile = "/tmp/git_replacements.txt"
$replacements | wsl bash -c "cat > $replacementsFile"

Write-Host "Replacement patterns created at: $replacementsFile" -ForegroundColor Green
Write-Host ""
Write-Host "Patterns to replace:" -ForegroundColor Yellow
$replacements -split "`n" | ForEach-Object { Write-Host "  $_" -ForegroundColor Gray }
Write-Host ""

if ($DryRun) {
    Write-Host "DRY RUN MODE - No changes will be made" -ForegroundColor Cyan
    Write-Host ""
    Write-Host "To actually perform the cleanup:" -ForegroundColor Yellow
    Write-Host "  1. Backup: cp -r .git .git.backup" -ForegroundColor White
    Write-Host "  2. Run: .\Remove-SensitiveDataFromHistory.ps1 -Force" -ForegroundColor White
    Write-Host ""
    exit 0
}

# Confirm one more time
Write-Host "FINAL CONFIRMATION" -ForegroundColor Red
Write-Host "This will permanently rewrite git history." -ForegroundColor Yellow
Write-Host ""
$confirmation = Read-Host "Type 'YES' to proceed"

if ($confirmation -ne "YES") {
    Write-Host "Aborted by user" -ForegroundColor Yellow
    exit 0
}

Write-Host ""
Write-Host "Backing up .git directory..." -ForegroundColor Cyan
wsl bash -c "cp -r .git .git.backup.$(date +%Y%m%d_%H%M%S)"

Write-Host "Running git-filter-repo..." -ForegroundColor Cyan
Write-Host ""

wsl git filter-repo --replace-text $replacementsFile --force

if ($LASTEXITCODE -eq 0) {
    Write-Host ""
    Write-Host "============================================" -ForegroundColor Green
    Write-Host "SUCCESS: Git history has been cleaned!" -ForegroundColor Green
    Write-Host "============================================" -ForegroundColor Green
    Write-Host ""
    Write-Host "Next steps:" -ForegroundColor Yellow
    Write-Host "  1. Review the changes: git log --all --oneline" -ForegroundColor White
    Write-Host "  2. Force push to remote:" -ForegroundColor White
    Write-Host "     git push origin --force --all" -ForegroundColor Gray
    Write-Host "     git push origin --force --tags" -ForegroundColor Gray
    Write-Host "  3. Notify team members to re-clone the repository" -ForegroundColor White
    Write-Host ""
    Write-Host "Backup location: .git.backup.*" -ForegroundColor Cyan
    Write-Host ""
}
else {
    Write-Host ""
    Write-Host "ERROR: git-filter-repo failed" -ForegroundColor Red
    Write-Host "Your repository was backed up to .git.backup.*" -ForegroundColor Yellow
    Write-Host "You can restore with: rm -rf .git && mv .git.backup.* .git" -ForegroundColor Gray
    Write-Host ""
    exit 1
}

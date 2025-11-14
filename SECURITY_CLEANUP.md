# Security Cleanup Guide

## Overview

This guide helps you remove sensitive configuration data from your git history. After refactoring to use `config.json`, your sensitive data (VPN credentials, server IPs, etc.) is now in a git-ignored file. However, the **old commits still contain this sensitive data**.

## What Was Exposed in Git History?

Based on the refactoring, the following sensitive data was previously hardcoded in scripts:

1. **VPN Configuration:**
   - VPN server hostname: `vpn.sng01.softlayer.com`
   - VPN username: `johnyue`
   - VPN port: `443`

2. **Target Server Information:**
   - Rsync server IP: `10.67.1.130`
   - Rsync port: `873`
   - Module name: `Backup`

3. **File & Path Details:**
   - Source file names (backup file names)
   - Local paths: `E:\GALAXYLINK`, `C:\Scripts`, `C:\Logs`

## Options for Cleanup

### Option 1: Continue with Current Repository (Recommended for Private Repos)

If your repository is **private** and you trust all current collaborators:

1. The new configuration system prevents future exposure
2. `.gitignore` prevents `config.json` from being committed
3. Accept that historical commits contain this data
4. **Action:** Just continue working - no history rewrite needed

**Pros:** Simple, no risk of breaking others' work
**Cons:** Sensitive data remains in history

---

### Option 2: Rewrite Git History (For Maximum Security)

If you need to **completely remove** sensitive data from all commits:

⚠️ **WARNING:** This rewrites git history and can break existing clones!

#### Prerequisites

- Install `git-filter-repo` (recommended) or use BFG Repo-Cleaner
- Backup your repository first
- Coordinate with team members (they'll need to re-clone)

#### Method A: Using git-filter-repo (Recommended)

```bash
# 1. Backup your repository
cd /home/user/autodownloadwithvpn
cp -r .git .git.backup

# 2. Install git-filter-repo
# On Ubuntu/Debian:
# sudo apt install git-filter-repo

# 3. Create a replacement patterns file
cat > /tmp/replacements.txt <<'EOF'
vpn.sng01.softlayer.com==>VPN_SERVER_HOSTNAME
johnyue==>VPN_USERNAME
10.67.1.130==>RSYNC_SERVER_IP
dbc_vm2D2025-09-25T220023_8C1E.vbk==>SOURCE_FILE_NAME
E:\\GALAXYLINK==>DESTINATION_PATH
C:\\Scripts==>SCRIPTS_PATH
C:\\Logs==>LOGS_PATH
EOF

# 4. Run filter-repo to replace sensitive strings
git filter-repo --replace-text /tmp/replacements.txt --force

# 5. Force push to remote (CAUTION!)
git push origin --force --all
git push origin --force --tags
```

#### Method B: Using BFG Repo-Cleaner

```bash
# 1. Download BFG
wget https://repo1.maven.org/maven2/com/madgag/bfg/1.14.0/bfg-1.14.0.jar
alias bfg='java -jar bfg-1.14.0.jar'

# 2. Create a passwords file with sensitive strings
cat > passwords.txt <<'EOF'
vpn.sng01.softlayer.com
johnyue
10.67.1.130
dbc_vm2D2025-09-25T220023_8C1E.vbk
EOF

# 3. Run BFG to replace passwords
bfg --replace-text passwords.txt /home/user/autodownloadwithvpn

# 4. Clean up
cd /home/user/autodownloadwithvpn
git reflog expire --expire=now --all
git gc --prune=now --aggressive

# 5. Force push
git push origin --force --all
```

---

### Option 3: Fresh Start (Nuclear Option)

If the repository is small or you want a completely clean slate:

```bash
# 1. Export just your latest code (without history)
cd /home/user/autodownloadwithvpn
mkdir ../autodownloadwithvpn-clean
cp -r * ../autodownloadwithvpn-clean/
cp .gitignore ../autodownloadwithvpn-clean/

# 2. Initialize new repository
cd ../autodownloadwithvpn-clean
git init
git add .
git commit -m "Initial commit with secure configuration system"

# 3. Replace remote repository
# Delete old repo on GitHub and create new one, then:
git remote add origin <new-repo-url>
git push -u origin main
```

---

## After Cleanup Checklist

Regardless of which option you choose:

- [ ] Ensure `config.json` is in `.gitignore`
- [ ] Never commit `config.json` or `*.xml` credential files
- [ ] Copy `config.template.json` to `config.json` and fill with your settings
- [ ] Verify credentials files are not tracked: `git ls-files | grep -E '(config.json|*.xml)'` should return nothing
- [ ] Inform team members if history was rewritten
- [ ] Consider rotating credentials if data was exposed publicly

## Best Practices Going Forward

1. **Always use environment variables or config files** for sensitive data
2. **Never commit** `.env`, `config.json`, or credential files
3. **Use template files** (like `config.template.json`) for documentation
4. **Pre-commit hooks** can prevent accidental commits of sensitive files
5. **Regular audits:** `git log -p | grep -i password` to check for leaks

## Need Help?

If you're unsure which option to choose:
- **Private repo, trusted team:** Option 1
- **Public repo or untrusted access:** Option 2 or 3
- **Starting fresh/small project:** Option 3

For this project, since we're on a feature branch, the safest approach is to:
1. Merge this refactoring to main
2. Delete old branches with sensitive data
3. Consider Option 2 if the repo was ever public

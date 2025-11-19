# HTTP/HTTPS Server Setup Guide

This guide explains how to set up an HTTP/HTTPS file server for use with the AutoDownloadWithVPN HTTP/HTTPS download method.

## 🎯 Why HTTP/HTTPS?

**The Problem with Rsync `--inplace`:**
- Resume verification for a 300GB file takes **3 hours**
- VPN disconnects 2-4 times/day = **6-12 hours** wasted on verification
- Total: **25-30 hours** of verification time for a 500GB download

**HTTP/HTTPS Solution:**
- Resume uses HTTP Range header: instant (5-10 seconds)
- No verification overhead on resume
- aria2c/wget/curl automatically retry on disconnect
- **Saves 25-30 hours** per 500GB download with unstable VPN

## 📋 Requirements

**Server Side:**
- Web server capable of serving static files
- Support for HTTP Range requests (enabled by default in most servers)
- Accessible from VPN network
- Optional: HTTPS/SSL for encryption
- Optional: Checksum files (.sha256) for integrity verification

**Client Side:**
- One of: aria2c (recommended), wget, or curl
- VPN client (MotionPro or similar)
- PowerShell 5.1+ or PowerShell Core

---

## 🐧 Linux Server Setup

### Option 1: Nginx (Recommended)

**Why Nginx:**
- Lightweight and fast
- Built-in range request support
- Easy configuration
- Excellent for serving large files

**Installation:**
```bash
# Ubuntu/Debian
sudo apt update
sudo apt install nginx -y

# CentOS/RHEL
sudo yum install nginx -y

# Arch
sudo pacman -S nginx
```

**Configuration:**
```bash
sudo nano /etc/nginx/sites-available/fileserver
```

**Basic Configuration:**
```nginx
server {
    listen 8080;
    server_name _;

    # File serving directory
    root /srv/backups;

    # Enable directory listing (optional)
    autoindex on;
    autoindex_exact_size off;
    autoindex_localtime on;

    # Enable range requests (default, but explicit)
    add_header Accept-Ranges bytes;

    # Large file support
    client_max_body_size 0;
    client_body_timeout 300s;
    send_timeout 300s;

    # Logging
    access_log /var/log/nginx/fileserver_access.log;
    error_log /var/log/nginx/fileserver_error.log;

    location /backups {
        alias /srv/backups;

        # Optional: Basic authentication
        # auth_basic "Restricted Access";
        # auth_basic_user_file /etc/nginx/.htpasswd;

        # Optional: Restrict to VPN network only
        # allow 10.0.0.0/8;
        # deny all;
    }
}
```

**With HTTPS/SSL:**
```nginx
server {
    listen 443 ssl;
    server_name backup.example.com;

    ssl_certificate /etc/ssl/certs/backup.crt;
    ssl_certificate_key /etc/ssl/private/backup.key;

    root /srv/backups;
    autoindex on;

    location /backups {
        alias /srv/backups;
    }
}
```

**Enable and Start:**
```bash
# Enable site
sudo ln -s /etc/nginx/sites-available/fileserver /etc/nginx/sites-enabled/

# Test configuration
sudo nginx -t

# Restart nginx
sudo systemctl restart nginx

# Enable on boot
sudo systemctl enable nginx
```

**Create backup directory:**
```bash
sudo mkdir -p /srv/backups
sudo chown www-data:www-data /srv/backups
sudo chmod 755 /srv/backups
```

**Generate checksums:**
```bash
cd /srv/backups
for file in *.vbk; do
    sha256sum "$file" > "$file.sha256"
done
```

---

### Option 2: Apache

**Installation:**
```bash
# Ubuntu/Debian
sudo apt install apache2 -y

# CentOS/RHEL
sudo yum install httpd -y
```

**Configuration:**
```bash
sudo nano /etc/apache2/sites-available/fileserver.conf
```

**Configuration File:**
```apache
<VirtualHost *:8080>
    DocumentRoot /srv/backups

    <Directory /srv/backups>
        Options +Indexes +FollowSymLinks
        AllowOverride None
        Require all granted

        # Optional: Basic authentication
        # AuthType Basic
        # AuthName "Restricted Access"
        # AuthUserFile /etc/apache2/.htpasswd
        # Require valid-user
    </Directory>

    # Large file support
    LimitRequestBody 0
    TimeOut 300

    ErrorLog ${APACHE_LOG_DIR}/fileserver_error.log
    CustomLog ${APACHE_LOG_DIR}/fileserver_access.log combined
</VirtualHost>
```

**Enable and start:**
```bash
# Enable site
sudo a2ensite fileserver

# Reload Apache
sudo systemctl reload apache2

# Enable on boot
sudo systemctl enable apache2
```

---

### Option 3: Python SimpleHTTPServer (Testing Only)

**For Quick Testing:**
```bash
# Python 3
cd /srv/backups
python3 -m http.server 8080

# Python 2
cd /srv/backups
python -m SimpleHTTPServer 8080
```

**⚠️ WARNING:**
- No authentication
- Single-threaded (slow)
- Not suitable for production
- Use only for testing

---

## 🪟 Windows Server Setup

### Option 1: IIS (Internet Information Services)

**Installation:**
1. Open Server Manager
2. Add Roles and Features
3. Select "Web Server (IIS)"
4. Include "Static Content" feature
5. Complete installation

**Configuration:**
1. Open IIS Manager
2. Right-click "Sites" → "Add Website"
3. Configure:
   - **Site name:** FileServer
   - **Physical path:** E:\Backups
   - **Port:** 8080
4. Configure MIME types (if needed):
   - Add: `.vbk` → `application/octet-stream`
5. Optional: Configure authentication
   - Enable "Basic Authentication" for password protection

**Generate Checksums (PowerShell):**
```powershell
cd E:\Backups
Get-ChildItem -Filter *.vbk | ForEach-Object {
    $hash = (Get-FileHash -Algorithm SHA256 $_.FullName).Hash.ToLower()
    "$hash  $($_.Name)" | Out-File "$($_.FullName).sha256" -Encoding ASCII
}
```

---

### Option 2: HFS (HTTP File Server)

**Why HFS:**
- Simple GUI application
- No installation required
- Easy to configure
- Good for Windows users

**Setup:**
1. Download HFS from https://www.rejetto.com/hfs/
2. Run HFS.exe (no installation needed)
3. Drag & drop folder `E:\Backups` into HFS window
4. Configure port (default 80, change to 8080)
5. Optional: Set password for folder (right-click → Set password)
6. Optional: Restrict to VPN IP range

**Advantages:**
- Very easy to use
- Portable (no installation)
- Built-in bandwidth control

**Disadvantages:**
- Less efficient than IIS/nginx
- Windows-only

---

### Option 3: Nginx for Windows

**Installation:**
1. Download nginx for Windows from https://nginx.org/en/download.html
2. Extract to `C:\nginx`
3. Edit `conf\nginx.conf`:

```nginx
http {
    server {
        listen 8080;
        location /backups {
            alias E:/Backups;
            autoindex on;
        }
    }
}
```

4. Start nginx:
```cmd
cd C:\nginx
start nginx
```

**Stop nginx:**
```cmd
nginx -s stop
```

---

## 🔒 Security Configuration

### Basic Authentication (Linux - Nginx/Apache)

**Create password file:**
```bash
# Install htpasswd utility
sudo apt install apache2-utils -y

# Create user
sudo htpasswd -c /etc/nginx/.htpasswd username

# Add more users (without -c flag)
sudo htpasswd /etc/nginx/.htpasswd another_user
```

**Update nginx config:**
```nginx
location /backups {
    auth_basic "Restricted Access";
    auth_basic_user_file /etc/nginx/.htpasswd;
}
```

### SSL/HTTPS Setup

**Generate self-signed certificate (testing):**
```bash
sudo openssl req -x509 -nodes -days 365 -newkey rsa:2048 \
    -keyout /etc/ssl/private/backup.key \
    -out /etc/ssl/certs/backup.crt
```

**For production:** Use Let's Encrypt
```bash
sudo apt install certbot python3-certbot-nginx -y
sudo certbot --nginx -d backup.yourdomain.com
```

### Firewall Configuration

**Linux (ufw):**
```bash
# Allow port 8080 from VPN network only
sudo ufw allow from 10.0.0.0/8 to any port 8080

# Or allow from anywhere (less secure)
sudo ufw allow 8080
```

**Windows Firewall:**
```powershell
# Allow port 8080 from VPN network
New-NetFirewallRule -DisplayName "FileServer HTTP" -Direction Inbound `
    -LocalPort 8080 -Protocol TCP -Action Allow `
    -RemoteAddress 10.0.0.0/8
```

---

## 🧪 Testing Your Server

### Test from Client

**1. Test basic connectivity:**
```powershell
Invoke-WebRequest -Uri "http://10.0.0.1:8080/backups/file.vbk" -Method Head
```

**2. Test range request support:**
```powershell
$headers = @{ Range = "bytes=0-1023" }
Invoke-WebRequest -Uri "http://10.0.0.1:8080/backups/file.vbk" `
    -Headers $headers -OutFile test.dat

# Check if only 1KB was downloaded
(Get-Item test.dat).Length  # Should be 1024 bytes
```

**3. Test checksum download:**
```powershell
Invoke-WebRequest -Uri "http://10.0.0.1:8080/backups/file.vbk.sha256" `
    -OutFile file.vbk.sha256
Get-Content file.vbk.sha256
```

**4. Test authentication (if enabled):**
```powershell
$cred = Get-Credential
Invoke-WebRequest -Uri "http://10.0.0.1:8080/backups/file.vbk" `
    -Credential $cred -Method Head
```

---

## 📝 Checksum File Format

**Linux (sha256sum format):**
```
abc123def456...  filename.vbk
```

**Generate:**
```bash
sha256sum file.vbk > file.vbk.sha256
```

**Windows (PowerShell format):**
```
abc123def456...  filename.vbk
```

**Generate:**
```powershell
$hash = (Get-FileHash -Algorithm SHA256 file.vbk).Hash.ToLower()
"$hash  $(Split-Path file.vbk -Leaf)" | Out-File "file.vbk.sha256" -Encoding ASCII
```

---

## 🔧 Client Configuration

**config.json:**
```json
{
  "Protocol": {
    "Type": "http"
  },
  "HTTP": {
    "BaseUrl": "http://10.0.0.1:8080",
    "SourcePath": "/backups",
    "AuthRequired": false,
    "Username": "",
    "Password": "",
    "DownloadTool": "auto"
  },
  "Transfer": {
    "SourceFile": "backup-2024-01-15.vbk",
    "DestPath": "E:\\Downloads",
    "VerifyIntegrity": true,
    "VerifyMethod": "auto"
  }
}
```

**With Authentication:**
```json
{
  "HTTP": {
    "BaseUrl": "https://backup.example.com",
    "SourcePath": "/backups",
    "AuthRequired": true,
    "Username": "your-username",
    "Password": "your-password"
  }
}
```

---

## 🐛 Troubleshooting

### Problem: "Range requests not supported"

**Check:**
```bash
curl -I -H "Range: bytes=0-1023" http://10.0.0.1:8080/backups/file.vbk
```

**Should see:**
```
HTTP/1.1 206 Partial Content
Content-Range: bytes 0-1023/500000000000
Accept-Ranges: bytes
```

**Fix (nginx):**
```nginx
add_header Accept-Ranges bytes;
```

---

### Problem: Large file timeout

**Nginx:**
```nginx
client_body_timeout 600s;
send_timeout 600s;
keepalive_timeout 600s;
```

**Apache:**
```apache
TimeOut 600
```

---

### Problem: Permission denied

**Linux:**
```bash
sudo chown -R www-data:www-data /srv/backups
sudo chmod -R 755 /srv/backups
```

**Windows:**
- Right-click folder → Properties → Security
- Add IIS_IUSRS with Read permissions

---

### Problem: Checksum verification fails

**Check format:**
```bash
cat file.vbk.sha256
# Should be: hash_value  filename
# NOT: hash_value
```

**Regenerate:**
```bash
sha256sum file.vbk | tee file.vbk.sha256
```

---

## 📊 Performance Comparison

| Server | Speed | Memory | Setup Difficulty |
|--------|-------|--------|------------------|
| **Nginx** | Fastest | Low | Medium |
| **Apache** | Fast | Medium | Medium |
| **IIS** | Fast | Medium | Easy (GUI) |
| **HFS** | Good | Low | Very Easy |
| **Python** | Slow | Low | Very Easy (testing only) |

---

## 🎯 Recommended Setup

**For Production (Linux):**
- Use **Nginx** with HTTPS
- Enable authentication
- Restrict to VPN network
- Generate checksum files
- Use logrotate for logs

**For Production (Windows):**
- Use **IIS** with HTTPS
- Enable Basic Authentication
- Configure Windows Firewall
- Schedule checksum generation

**For Testing:**
- Use Python SimpleHTTPServer or HFS
- No auth required
- Quick to set up and tear down

---

## 🔗 Next Steps

1. **Set up server** using one of the options above
2. **Generate checksums** for all backup files
3. **Test connectivity** from client
4. **Configure client** (see main README.md)
5. **Start download** and monitor progress

---

## 📚 Additional Resources

- [Nginx Documentation](https://nginx.org/en/docs/)
- [Apache HTTP Server Docs](https://httpd.apache.org/docs/)
- [IIS Documentation](https://docs.microsoft.com/en-us/iis/)
- [HTTP Range Requests](https://developer.mozilla.org/en-US/docs/Web/HTTP/Range_requests)

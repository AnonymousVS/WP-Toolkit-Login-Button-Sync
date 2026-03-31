# WP-Toolkit-Login-Button-Sync

Fix the **Login button** in cPanel WordPress Toolkit that stops working after changing passwords in the WordPress dashboard.

## Problem

When you change a WordPress admin password through the WordPress dashboard, the **Login button in WP Toolkit stops working** — it asks you to enter a password every time instead of auto-login.

This happens because WP Toolkit stores its own copy of the password internally. When you change the password in WordPress, WP Toolkit doesn't know about it — the stored password becomes outdated and the Login button breaks.

```
Change password via WP Toolkit    → Updates both WP DB + WP Toolkit ✓ (Login button works)
Change password via WP Dashboard   → Updates only WP DB             ✗ (Login button breaks)
```

## Solution

This script uses `wp-toolkit --setup -generate-admin-password` to re-sync the password so WP Toolkit knows the current credentials. It scans all addon domains, checks which sites need syncing, and fixes only those — sites that are already OK are skipped.

Includes a `setup-cron` command that runs the fix automatically every day at 4:00 AM, so you never have to worry about it again.

## Features

- Scans all addon domains from `/etc/userdomains` automatically
- Filters out main domains, cPanel subdomains, `nobody`, `*`
- Supports both path structures:
  - `/home/USERNAME/DOMAIN/`
  - `/home/USERNAME/public_html/DOMAIN/`
- **Check mode**: report only, no changes
- **Fix mode**: only fixes sites that need syncing, skips the rest
- **Cron**: runs daily, no duplicates no matter how many times you set it up
- Generates detailed reports and logs in `/var/log/wp-toolkit-sync/`

## Requirements

- cPanel/WHM server with WordPress Toolkit installed
- Root SSH access
- `/usr/local/bin/wp-toolkit` (comes with WP Toolkit)

## Install

```bash
curl -sL https://raw.githubusercontent.com/AnonymousVS/WP-Toolkit-Login-Button-Sync/main/wp-toolkit-login-button-sync.sh -o /usr/local/sbin/wp-toolkit-login-button-sync.sh && chmod +x /usr/local/sbin/wp-toolkit-login-button-sync.sh && echo "✓ Installed"
```

## Usage

### Step 1: Check (no changes, report only)

```bash
wp-toolkit-login-button-sync.sh check
```

Example output:

```
  ✓ OK (synced):          1850
  ! Need sync:            412
  ✗ Broken/Error:         23
  → No WordPress/Toolkit: 89
```

### Step 2: Test fix (dry-run, no changes)

```bash
wp-toolkit-login-button-sync.sh fix --dry-run
```

### Step 3: Fix

```bash
wp-toolkit-login-button-sync.sh fix
```

Type `y` and press Enter when prompted.

### Step 4: Setup daily cron (4:00 AM)

```bash
wp-toolkit-login-button-sync.sh setup-cron
```

### Step 5: Verify cron

```bash
crontab -l | grep wp-toolkit
```

Expected output:

```
0 4 * * * /usr/local/sbin/wp-toolkit-login-button-sync.sh fix --yes >> /var/log/wp-toolkit-sync/daily.log 2>&1
```

Done. The cron will handle everything automatically from now on.

## All Commands

| Command | Description |
|---|---|
| `check` | Scan all addon domains and report status (no changes) |
| `check --user USERNAME` | Check only a specific cPanel user |
| `fix` | Fix sites that need syncing (asks for confirmation) |
| `fix --yes` | Fix without asking (for cron) |
| `fix --dry-run` | Show what would be fixed without making changes |
| `fix --user USERNAME` | Fix only a specific cPanel user |
| `setup-cron` | Set up daily cron at 4:00 AM (safe to run multiple times) |
| `remove-cron` | Remove the cron job |

## Quick Start (all commands in order)

```bash
# 1) SSH into your server
ssh root@YOUR_SERVER_IP

# 2) Download and install
curl -sL https://raw.githubusercontent.com/AnonymousVS/WP-Toolkit-Login-Button-Sync/main/wp-toolkit-login-button-sync.sh -o /usr/local/sbin/wp-toolkit-login-button-sync.sh && chmod +x /usr/local/sbin/wp-toolkit-login-button-sync.sh && echo "✓ Installed"

# 3) Check current status
wp-toolkit-login-button-sync.sh check

# 4) Test before fixing
wp-toolkit-login-button-sync.sh fix --dry-run

# 5) Fix (type y and press Enter)
wp-toolkit-login-button-sync.sh fix

# 6) Setup daily cron at 4:00 AM
wp-toolkit-login-button-sync.sh setup-cron

# 7) Verify cron is set
crontab -l | grep wp-toolkit
```

## Update

To update to the latest version, run the install command again — it overwrites the old file:

```bash
curl -sL https://raw.githubusercontent.com/AnonymousVS/WP-Toolkit-Login-Button-Sync/main/wp-toolkit-login-button-sync.sh -o /usr/local/sbin/wp-toolkit-login-button-sync.sh && chmod +x /usr/local/sbin/wp-toolkit-login-button-sync.sh && echo "✓ Updated"
```

The cron does not need to be set up again — it already points to the same file.

## Logs

```bash
# Daily cron log
cat /var/log/wp-toolkit-sync/daily.log

# Latest report
ls -lt /var/log/wp-toolkit-sync/report-*.txt | head -5

# Read a specific report
cat /var/log/wp-toolkit-sync/report-20260401_040001.txt
```

## How It Works

```
/etc/userdomains + /etc/trueuserdomains
  ↓
Filter: addon domains only
(remove: main domains, cPanel subdomains, nobody, *, .cp:)
  ↓
Each addon domain → check 2 paths:
  /home/USERNAME/DOMAIN/wp-config.php
  /home/USERNAME/public_html/DOMAIN/wp-config.php
  ↓
Find WP Toolkit instance ID matching the path
  ↓
Check: does WP Toolkit have valid stored credentials?
  ↓
  OK         → skip (Login button already works)
  NEED_SYNC  → run: wp-toolkit --setup -generate-admin-password
  BROKEN     → try fix, report if failed
  NO_WP      → skip (not a WordPress site)
  ↓
Report + Log
```

## Uninstall

```bash
# Remove cron
wp-toolkit-login-button-sync.sh remove-cron

# Remove script
rm -f /usr/local/sbin/wp-toolkit-login-button-sync.sh

# Remove logs (optional)
rm -rf /var/log/wp-toolkit-sync/
```

## Why Softaculous Doesn't Have This Problem

Softaculous uses a completely different login mechanism — it creates a WordPress auth cookie directly using the user ID, bypassing the password entirely. WP Toolkit uses stored passwords to log in, which is why it breaks when passwords are changed outside of WP Toolkit.

## License

MIT

<img src="Recovery%20Lock%20Password%20Icon.png" alt="Recovery Lock Password" width="128">

# Set Recovery Lock Password
![platform][platform-Jamf-shield] ![language][language-zshell-shield] ![api][api-Jamf Pro-shield]

**macOS** script for use in **Jamf** that generates a 28-digit numerical Recovery Lock password and applies it to the Mac computer via the Jamf Pro API.

---

## Overview

| Script | Generates RLP | Looks Up Serial | Fetches Management ID | Submits MDM Command | Cleans Up Token |
|--------|---------------|-----------------|-----------------------|---------------------|-----------------|
| [Set Recovery Lock Password](Set%20Recovery%20Lock%20Password.zsh) | ✅ | ✅ | ✅ | ✅ | ✅ |

---

## Table of Contents

- [What It Does](#what-it-does)
- [Where It Looks](#where-it-looks)
- [How It Works](#how-it-works)
- [Usage](#usage)
- [Notes for Developers](#notes-for-developers)

---

## What It Does

- Checks the Mac computer is Apple silicon before doing anything
- Generates a random 28-digit numerical Recovery Lock password
- Looks up the Mac computer in Jamf Pro by serial number
- Submits a `SET_RECOVERY_LOCK` MDM command via the Jamf Pro API
- Translates common Jamf Pro API error codes into readable log messages
- Invalidates the bearer token on every exit, success or failure

---

## Where It Looks

**Jamf Pro API endpoints:**
```
POST /api/v1/auth/token
GET  /api/v3/computers-inventory
POST /api/v2/mdm/commands
POST /api/v1/auth/invalidate-token
```

**System-level paths:**
- `IOPlatformExpertDevice` (IORegistry, for the serial number)
- `/usr/bin/jot` (password generation)

**Log file:**
```
~/Library/Logs/ORG/Set Recovery Lock Password <date>.log
```
Falls back to `/Library/Logs/ORG/` when no user is logged in.

---

## How It Works

1. **Preflight Checks**
   - Verifies Jamf parameters 4–6 are filled in
   - Exits if the Mac computer isn't Apple silicon:
     ```
     sysctl -in hw.optional.arm64
     ```
   - Reads the serial number from IORegistry:
     ```
     ioreg -rd1 -c IOPlatformExpertDevice
     ```

2. **Generate Recovery Lock Password**
   - Produces a 28-digit numerical string (never logged):
     ```
     jot -r 28 0 9 | tr -d '\n'
     ```

3. **Authenticate to Jamf Pro**
   - Requests a bearer token from `POST /api/v1/auth/token`
   - Sets a `trap` so the token is invalidated however the script exits

4. **Look Up Computer Record**
   - Queries the computers inventory filtered by serial number:
     ```
     GET /api/v3/computers-inventory?filter=hardware.serialNumber=="<serial>"
     ```
   - Pulls the computer ID and Management ID from the first result

5. **Submit MDM Command**
   - Posts `SET_RECOVERY_LOCK` with the generated password to `POST /api/v2/mdm/commands`

6. **Handle Errors**
   - Maps known codes (`INVALID_FIELD`, `INVALID_REQUEST`, `RESOURCE_NOT_FOUND`, `UNAUTHORIZED`, `FORBIDDEN`) to readable log messages
   - Falls back to Jamf's error description plus the HTTP code

7. **Clean Up**
   - Invalidates the bearer token via `POST /api/v1/auth/invalidate-token`

---

## Usage

Intended to be deployed as a Jamf policy:

- Runs as root (Jamf policy)
- Scope to Apple silicon Mac computers only
- No user interaction required

**Parameters:**

| Parameter | Variable | Description | Default |
|-----------|----------|-------------|---------|
| Parameter 4 | `jamf_url` | Jamf Pro server URL | None |
| Parameter 5 | `api_username` | API service account username | None |
| Parameter 6 | `api_password` | API service account password | None |

---

## Notes for Developers

- Recovery Lock only applies to Apple silicon Mac computers; Intel-based Mac computers use EFI passwords instead, so the script exits with an error on Intel before touching the API
- `hw.optional.arm64` is used instead of `uname -m` or `arch` so the check still works if the script runs under Rosetta
- Uses only the Jamf Pro API (v1/v3/v2), no Classic API calls
- Each API call lives in its own function (`getApiToken`, `invalidateToken`, `getComputerRecord`, `sendRecoveryLockCommand`) so it can be reused in other scripts
- The MDM command JSON is sent to curl on stdin (heredoc), so the password doesn't show up in the process list
- `plutil` is used throughout instead of `jq` for JSON parsing because this script ain't that deep

### API Permissions

The Jamf Pro API role assigned to the service account requires the following privileges:

| Endpoint | Method | Permission |
|----------|--------|------------|
| `/api/v1/auth/token` | POST | Jamf Pro Server Objects → Jamf Pro User Accounts & Groups → Read |
| `/api/v1/auth/invalidate-token` | POST | Jamf Pro Server Objects → Jamf Pro User Accounts & Groups → Read |
| `/api/v3/computers-inventory` | GET | Jamf Pro Server Objects → Computers → Read |
| `/api/v2/mdm/commands` | POST | Jamf Pro Server Actions → Send Computer Remote Commands |

[platform-Jamf-shield]: https://img.shields.io/badge/platform-Jamf-blue
[language-zshell-shield]: https://img.shields.io/badge/language-zshell-green
[api-Jamf Pro-shield]: https://img.shields.io/badge/api-Jamf_Pro-purple

#!/bin/zsh --no-rcs

####################################################################################################
#
# Set Recovery Lock Password
#
####################################################################################################
#
# Description
#
#   Generates a 28-digit numerical Recovery Lock password and sends it to this Mac computer
#   with a SET_RECOVERY_LOCK MDM command via the Jamf Pro API.
#
####################################################################################################
#
# HISTORY
#
#   Version 1.0.0, 12.17.2026, Mike Fredette (@beatlemike)
#
####################################################################################################

####################################################################################################
#
# Global Variables
#
####################################################################################################

# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #
# Jamf Parameters
# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #

jamf_url="$4"                           # Parameter 4 (eg: https://yourserver.jamfcloud.com)
api_username="$5"                       # Parameter 5 (eg: API service account username)
api_password="$6"                       # Parameter 6 (eg: API service account password)

# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #
# Variable Types
# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #

api_token=""                            # Jamf Pro API bearer token
computer_record=""                      # JSON from the computers inventory lookup
api_response=""                         # Body and HTTP code from the MDM command

# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #
# User
# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #

# Get the logged in user and their home folder
logged_in_user=$(/usr/bin/stat -f %Su /dev/console)
user_home=$(/usr/bin/dscl . -read "/Users/$logged_in_user" NFSHomeDirectory | /usr/bin/awk '{print $2}')

# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #
# Logging
# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #

# Use the user's Logs folder if someone's logged in, otherwise the system Logs folder
if [[ -z "$logged_in_user" || "$logged_in_user" == "root" || "$logged_in_user" == "loginwindow" ]]; then
	log_dir="/Library/Logs/ORG"
else
	log_dir="$user_home/Library/Logs/ORG"
fi
log_name="Set Recovery Lock Password $(/bin/date "+%Y-%m-%d %H.%M.%S").log"
logfile="$log_dir/$log_name"

####################################################################################################
#
# Functions
#
####################################################################################################

# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #
# Logging
# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #

# Logs a timestamped message to terminal
logMe() {
	local msg="$1"
	local notimestamp="$2"

	if [[ -z "$msg" || -n "$notimestamp" ]]; then
		echo "$msg"
		[[ -n "$logfile" ]] && echo "$msg" >> "$logfile"
		return
	fi

	local ts
	ts=$(date "+%b %e %T")

	echo "$ts $msg"
	[[ -n "$logfile" ]] && echo "$ts $msg" >> "$logfile"
}

# Logs a success message
logSuccess() {
	logMe "✅ $1"
}

# Logs a warning message
logWarn() {
	logMe "⚠️ $1"
}

# Logs an error message
logError() {
	logMe "❌ $1"
}

# Logs the closing banner and exits with the given code
exitScript() {
	logMe ""
	logMe "================================================================" "banner"
	if [[ "$1" -eq 0 ]]; then
		logMe " ✅ Set Recovery Lock Password Complete" "banner"
	else
		logMe " ❌ Set Recovery Lock Password Failed ($1)" "banner"
	fi
	logMe "================================================================" "banner"

	exit "$1"
}

# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #
# Jamf Pro API
# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #

# Requests a bearer token from Jamf Pro and stores it in api_token
getApiToken() {
	local auth_response
	auth_response=$(/usr/bin/curl -s -X POST \
		-u "${api_username}:${api_password}" \
		"${jamf_url}/api/v1/auth/token")
	api_token=$(/usr/bin/plutil -extract token raw -o - - <<< "$auth_response" 2>/dev/null)
}

# Kills the bearer token so it can't be reused
invalidateToken() {
	[[ -z "$api_token" ]] && return
	/usr/bin/curl -s -X POST \
		-H "Authorization: Bearer ${api_token}" \
		"${jamf_url}/api/v1/auth/invalidate-token" >/dev/null 2>&1
	api_token=""
}

# Looks up a computer by serial number ($1) and stores the JSON in computer_record
getComputerRecord() {
	local serial="$1"
	computer_record=$(/usr/bin/curl -s --get \
		-H "accept: application/json" \
		-H "Authorization: Bearer ${api_token}" \
		--data-urlencode "filter=hardware.serialNumber==\"${serial}\"" \
		"${jamf_url}/api/v3/computers-inventory")
}

# Sends SET_RECOVERY_LOCK to a Management ID ($1) with a new password ($2)
# Stores the response body plus HTTP code (last line) in api_response
sendRecoveryLockCommand() {
	local management_id="$1"
	local new_password="$2"
	api_response=$(/usr/bin/curl -s -w "\n%{http_code}" -X POST \
		-H "accept: application/json" \
		-H "Authorization: Bearer ${api_token}" \
		-H "Content-Type: application/json" \
		-d @- "${jamf_url}/api/v2/mdm/commands" <<-EOF
		{
			"clientData": [
				{
					"managementId": "${management_id}",
					"clientType": "COMPUTER"
				}
			],
			"commandData": {
				"commandType": "SET_RECOVERY_LOCK",
				"newPassword": "${new_password}"
			}
		}
		EOF
	)
}

####################################################################################################
#
# Do The Thing
#
####################################################################################################

/bin/mkdir -p "$log_dir"
[[ "$log_dir" == "$user_home"* ]] && /usr/sbin/chown -R "$logged_in_user" "$log_dir"
logMe ""

# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #
# Begin Log
# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #

logMe "================================================================" "banner"
logMe " Set Recovery Lock Password" "banner"
logMe "================================================================" "banner"
logMe ""

logSuccess "Logged in user: $logged_in_user"
logSuccess "User home: $user_home"
logMe ""

# Invalidate the bearer token no matter how the script exits
trap invalidateToken EXIT

# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #
# Preflight Checks
# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #

logMe "----------------------------------------------------------------" "banner"
logMe " Preflight Checks" "banner"
logMe "----------------------------------------------------------------" "banner"
logMe ""

# Make sure all the Jamf parameters got filled in
if [[ -z "$jamf_url" || -z "$api_username" || -z "$api_password" ]]; then
	logError "One or more required Jamf parameters are missing"
	exitScript 1
fi
logSuccess "Jamf parameters found"

# Recovery Lock is Apple silicon only, bail on Intel
if [[ "$(/usr/sbin/sysctl -in hw.optional.arm64)" != "1" ]]; then
	logError "This computer is not Apple silicon, Recovery Lock is not supported"
	exitScript 1
fi
logSuccess "Apple silicon detected"

# Pull the serial number from IORegistry
serial_number=$(/usr/sbin/ioreg -rd1 -c IOPlatformExpertDevice | /usr/bin/awk -F'"' '/IOPlatformSerialNumber/ {print $4}')
if [[ -z "$serial_number" ]]; then
	logError "Unable to determine the computer serial number"
	exitScript 1
fi
logSuccess "Serial number: $serial_number"

# Roll 28 random digits for the new password (never logged)
recovery_password=$(/usr/bin/jot -r 28 0 9 | /usr/bin/tr -d '\n')
logSuccess "Generated 28-digit Recovery Lock password"
logMe ""

# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #
# Jamf Pro API
# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #

logMe "----------------------------------------------------------------" "banner"
logMe " Jamf Pro API" "banner"
logMe "----------------------------------------------------------------" "banner"
logMe ""

# Get a bearer token
logMe "Requesting Jamf Pro API token..."
getApiToken
if [[ -z "$api_token" ]]; then
	logError "Unable to obtain a Jamf Pro API token, check the Jamf URL and API credentials"
	exitScript 1
fi
logSuccess "API token received"

# Find this computer in Jamf Pro and grab its IDs
logMe "Looking up this computer in Jamf Pro..."
getComputerRecord "$serial_number"
computer_id=$(/usr/bin/plutil -extract results.0.id raw -o - - <<< "$computer_record" 2>/dev/null)
management_id=$(/usr/bin/plutil -extract results.0.general.managementId raw -o - - <<< "$computer_record" 2>/dev/null)

if [[ -z "$computer_id" ]]; then
	logError "Unable to locate this computer in Jamf Pro using serial number $serial_number"
	exitScript 1
fi
logSuccess "Jamf Pro computer ID: $computer_id"

if [[ -z "$management_id" ]]; then
	logError "Jamf Pro did not return a valid Management ID for this computer"
	exitScript 1
fi
logSuccess "Management ID: $management_id"

# Send the Recovery Lock command
logMe "Submitting Recovery Lock command..."
sendRecoveryLockCommand "$management_id" "$recovery_password"

# Split the HTTP code (last line) from the response body
http_code=$(echo "$api_response" | /usr/bin/tail -n1)
response_body=$(echo "$api_response" | /usr/bin/sed '$d')

# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #
# Process Response
# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #

if [[ "$http_code" == "200" || "$http_code" == "201" ]]; then
	logSuccess "Recovery Lock command submitted successfully"
else
	# Translate Jamf's error code into something readable
	error_code=$(/usr/bin/plutil -extract errors.0.code raw -o - - <<< "$response_body" 2>/dev/null)
	error_description=$(/usr/bin/plutil -extract errors.0.description raw -o - - <<< "$response_body" 2>/dev/null)

	case "$error_code" in
		INVALID_FIELD)
			logError "Jamf Pro rejected the request because the submitted data was invalid"
			;;
		INVALID_REQUEST)
			logError "Jamf Pro rejected the request format"
			;;
		RESOURCE_NOT_FOUND)
			logError "Jamf Pro could not find the requested computer record"
			;;
		UNAUTHORIZED)
			logError "The API account does not have permission to submit this command"
			;;
		FORBIDDEN)
			logError "The API account is authenticated, but does not have sufficient privileges"
			;;
		*)
			if [[ -n "$error_description" ]]; then
				logError "$error_description (HTTP $http_code)"
			else
				logError "An unknown error occurred while submitting the Recovery Lock command (HTTP $http_code)"
			fi
			;;
	esac

	exitScript 1
fi

####################################################################################################
#
# Exit
#
####################################################################################################

exitScript 0

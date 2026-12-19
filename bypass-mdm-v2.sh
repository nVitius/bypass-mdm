#!/bin/bash

# Define color codes
RED='\033[1;31m'
GRN='\033[1;32m'
BLU='\033[1;34m'
YEL='\033[1;33m'
CYAN='\033[1;36m'
NC='\033[0m'

# Error handling function
error_exit() {
	echo -e "${RED}ERROR: $1${NC}" >&2
	exit 1
}

account_error() {
	error_exit "$1. Setup stopped. A partial account may remain."
}

# Warning function
warn() {
	echo -e "${YEL}WARNING: $1${NC}" >&2
}

# Success function
success() {
	echo -e "${GRN}✓ $1${NC}" >&2
}

# Info function
info() {
	echo -e "${BLU}ℹ $1${NC}" >&2
}

# Validation function for username
validate_username() {
	local username="$1"

	# Check if username is empty
	if [ -z "$username" ]; then
		echo "Username cannot be empty"
		return 1
	fi

	# Check length (1-31 characters for macOS)
	if [ ${#username} -gt 31 ]; then
		echo "Username too long (max 31 characters)"
		return 1
	fi

	# Check for valid characters (alphanumeric, underscore, hyphen)
	if ! [[ "$username" =~ ^[a-zA-Z0-9_-]+$ ]]; then
		echo "Username can only contain letters, numbers, underscore, and hyphen"
		return 1
	fi

	# Check if starts with letter or underscore
	if ! [[ "$username" =~ ^[a-zA-Z_] ]]; then
		echo "Username must start with a letter or underscore"
		return 1
	fi

	return 0
}

# Adapted from PR #174. Do not accept two mounted volumes just because their
# names look related. Read the mount point and group from the same snapshot.
mounted_group() {
	local path="$1" plist mount group
	[ -d "$path" ] || return 1
	[ ! -L "$path" ] || return 1
	plist=$(diskutil info -plist "$path" 2>/dev/null) || return 1
	mount=$(plutil -extract MountPoint raw -expect string - 2>/dev/null <<< "$plist") || return 1
	[ "$mount" = "$path" ] || return 1
	group=$(plutil -extract APFSVolumeGroupID raw -expect string - 2>/dev/null <<< "$plist") || return 1
	[[ $group =~ ^[a-fA-F0-9]{8}(-[a-fA-F0-9]{4}){3}-[a-fA-F0-9]{12}$ ]] || return 1
	printf '%s\n' "$group"
}

validate_target_volumes() {
	local system_group_id data_group_id
	[ "$system_path" != "$data_path" ] || error_exit "Expected two distinct volumes"
	[ -d "$system_path/System/Library/CoreServices" ] || error_exit "Missing macOS system files"
	[ -d "$dscl_path" ] || error_exit "Account database unavailable. The Data volume may be locked."
	system_group_id=$(mounted_group "$system_path") || error_exit "Cannot verify the mounted System volume"
	data_group_id=$(mounted_group "$data_path") || error_exit "Cannot verify the mounted Data volume"
	if [ "$system_group_id" != "$data_group_id" ]; then
		error_exit "Selected System and Data volumes are not in the same APFS volume group"
	fi
	if [ -n "$target_volume_group_id" ] && [ "$target_volume_group_id" != "$system_group_id" ]; then
		error_exit "The selected APFS volume group changed while the script was running"
	fi
	target_volume_group_id="$system_group_id"
}

# A failed directory query is not evidence that a username or UID is free.
# Refuse configured installations and collisions, including orphaned homes.
require_fresh_install() {
	local name="$1" records home="$data_path/Users/$1"
	if [ -e "$data_path/private/var/db/.AppleSetupDone" ] || [ -L "$data_path/Users" ] ||
		[ -e "$home" ] || [ -L "$home" ]; then
		error_exit "Existing installation or home directory. No changes made."
	fi
	records=$(dscl -f "$dscl_path" localhost -list /Local/Default/Users UniqueID 2>/dev/null) ||
		error_exit "Cannot check existing accounts. No changes made."
	LC_ALL=C awk -v name="$name" '
		NF != 2 || $2 !~ /^-?[0-9]+$/ || $2 >= 500 || tolower($1) == tolower(name) { bad=1 }
		$1 == "root" && $2 == 0 { root=1 }
		END { exit (bad || !root) }
	' <<< "$records" || error_exit "Existing account or unverifiable user IDs. No changes made."
}

# Function to detect system volumes with multiple fallback strategies
detect_volumes() {
	local system_vol=""
	local data_vol=""

	info "Detecting system volumes..." >&2

	# Strategy 1: Look for common macOS APFS volume patterns
	# List all volumes and look for system volume (ends with or contains common names)
	for vol in /Volumes/*; do
		if [ -d "$vol" ]; then
			vol_name=$(basename "$vol")

			# Check if this looks like a system volume (not Data, not recovery)
			if [[ ! "$vol_name" =~ "Data"$ ]] && [[ ! "$vol_name" =~ "Recovery" ]] && [ -d "$vol/System" ]; then
				system_vol="$vol_name"
				info "Found system volume: $system_vol" >&2
				break
			fi
		fi
	done

	# Strategy 2: If no system volume found, try looking for any volume with /System directory
	if [ -z "$system_vol" ]; then
		for vol in /Volumes/*; do
			if [ -d "$vol/System" ]; then
				system_vol=$(basename "$vol")
				warn "Using volume with /System directory: $system_vol" >&2
				break
			fi
		done
	fi

	# Strategy 3: Check for Data volume
	if [ -d "/Volumes/Data" ]; then
		data_vol="Data"
		info "Found data volume: $data_vol" >&2
	elif [ -n "$system_vol" ] && [ -d "/Volumes/$system_vol - Data" ]; then
		data_vol="$system_vol - Data"
		info "Found data volume: $data_vol" >&2
	else
		# Look for any volume ending with "Data"
		for vol in /Volumes/*Data; do
			if [ -d "$vol" ]; then
				data_vol=$(basename "$vol")
				warn "Found data volume: $data_vol" >&2
				break
			fi
		done
	fi

	# Validate findings
	if [ -z "$system_vol" ]; then
		error_exit "Could not detect system volume. Please ensure you're running this in Recovery mode with a macOS installation present."
	fi

	if [ -z "$data_vol" ]; then
		error_exit "Could not detect data volume. Please ensure you're running this in Recovery mode with a macOS installation present."
	fi

	case "$system_vol$data_vol" in
		*'|'*|*[[:cntrl:]]*) error_exit "Unsupported volume name" ;;
	esac
	printf '%s|%s\n' "$system_vol" "$data_vol"
}

# Allow the validation functions to be tested without starting the menu.
if [ "${BASH_SOURCE[0]}" != "$0" ]; then
	return 0
fi

if [ "$#" -ne 0 ] || [ "$EUID" -ne 0 ] || [ ! -t 0 ] || [ -d /System/Volumes/Data/Users ]; then
	error_exit "This setup script is not an update tool. Run check-update.sh in normal macOS."
fi

# Detect volumes at startup
volume_info=$(detect_volumes) || exit 1
IFS='|' read -r system_volume data_volume <<< "$volume_info"
target_volume_group_id=""

# Display header
echo ""
echo -e "${CYAN}╔═══════════════════════════════════════════════╗${NC}"
echo -e "${CYAN}║  Bypass MDM By Assaf Dori (assafdori.com)   ║${NC}"
echo -e "${CYAN}╚═══════════════════════════════════════════════╝${NC}"
echo ""
success "System Volume: $system_volume"
success "Data Volume: $data_volume"
echo ""

# Prompt user for choice
PS3='Please enter your choice: '
options=("Bypass MDM from Recovery" "Reboot & Exit")
select opt in "${options[@]}"; do
	case $opt in
	"Bypass MDM from Recovery")
		echo ""
		echo -e "${YEL}═══════════════════════════════════════${NC}"
		echo -e "${YEL}  Starting MDM Bypass Process${NC}"
		echo -e "${YEL}═══════════════════════════════════════${NC}"
		echo ""

		system_path="/Volumes/$system_volume"
		data_path="/Volumes/$data_volume"
		dscl_path="$data_path/private/var/db/dslocal/nodes/Default"
		validate_target_volumes

		IFS= read -r -p "Temporary account name: " username || error_exit "Cancelled"
		if ! validation_msg=$(validate_username "$username"); then
			error_exit "$validation_msg"
		fi
		require_fresh_install "$username"
		IFS= read -r -p "Full name: " realName || error_exit "Cancelled"
		realName="${realName:-$username}"
		user_home="$data_path/Users/$username"
		available_uid=501

		printf 'System: %s\nData: %s\nNew administrator: %s\n' "$system_path" "$data_path" "$username"
		warn "This will change local accounts, network settings and setup files. It cannot release a device from Apple Business."
		IFS= read -r -p "Type CONFIRM to modify this installation: " response || error_exit "Cancelled"
		[ "$response" = CONFIRM ] || error_exit "Cancelled. No changes made."

		# Recheck both the mount identity and account state immediately before writes.
		validate_target_volumes
		require_fresh_install "$username"

		# Create User with error handling
		info "Creating user account: $username"

		if ! dscl -f "$dscl_path" localhost -create "/Local/Default/Users/$username" 2>/dev/null; then
			account_error "Failed to create user account"
		fi

		dscl -f "$dscl_path" localhost -create "/Local/Default/Users/$username" UserShell "/bin/zsh" || account_error "Failed to set user shell"
		dscl -f "$dscl_path" localhost -create "/Local/Default/Users/$username" RealName "$realName" || account_error "Failed to set real name"
		dscl -f "$dscl_path" localhost -create "/Local/Default/Users/$username" UniqueID "$available_uid" || account_error "Failed to set UID"
		dscl -f "$dscl_path" localhost -create "/Local/Default/Users/$username" PrimaryGroupID "20" || account_error "Failed to set GID"

		mkdir "$user_home" || account_error "Could not create a new home directory"

		dscl -f "$dscl_path" localhost -create "/Local/Default/Users/$username" NFSHomeDirectory "/Users/$username" || account_error "Failed to set home directory"

		# Let Directory Services prompt. Never store, print or pass a password in argv.
		info "Choose a unique temporary password at the Directory Services prompt."
		if ! dscl -f "$dscl_path" localhost -passwd "/Local/Default/Users/$username"; then
			account_error "Failed to set user password"
		fi

		if ! dscl -f "$dscl_path" localhost -append "/Local/Default/Groups/admin" GroupMembership "$username" 2>/dev/null; then
			account_error "Failed to add user to admin group"
		fi

		success "User account created successfully"
		echo ""

		# Block MDM domains
		info "Blocking MDM enrollment domains..."

		hosts_file="$system_path/etc/hosts"
		if [ ! -f "$hosts_file" ]; then
			warn "Hosts file does not exist, creating it"
			touch "$hosts_file" || error_exit "Failed to create hosts file"
		fi

		# Check if entries already exist to avoid duplicates
		grep -q "deviceenrollment.apple.com" "$hosts_file" 2>/dev/null || echo "0.0.0.0 deviceenrollment.apple.com" >>"$hosts_file"
		grep -q "mdmenrollment.apple.com" "$hosts_file" 2>/dev/null || echo "0.0.0.0 mdmenrollment.apple.com" >>"$hosts_file"
		grep -q "iprofiles.apple.com" "$hosts_file" 2>/dev/null || echo "0.0.0.0 iprofiles.apple.com" >>"$hosts_file"

		success "MDM domains blocked in hosts file"
		echo ""

		# Remove configuration profiles
		info "Configuring MDM bypass settings..."

		config_path="$system_path/var/db/ConfigurationProfiles/Settings"

		# Create config directory if it doesn't exist
		if [ ! -d "$config_path" ]; then
			if mkdir -p "$config_path" 2>/dev/null; then
				success "Created configuration directory"
			else
				warn "Could not create configuration directory"
			fi
		fi

		# Mark setup as done
		touch "$data_path/private/var/db/.AppleSetupDone" 2>/dev/null && success "Marked setup as complete" || warn "Could not mark setup as complete"

		# Remove activation records
		rm -rf "$config_path/.cloudConfigHasActivationRecord" 2>/dev/null && success "Removed activation record" || info "No activation record to remove"
		rm -rf "$config_path/.cloudConfigRecordFound" 2>/dev/null && success "Removed cloud config record" || info "No cloud config record to remove"

		# Create bypass markers
		touch "$config_path/.cloudConfigProfileInstalled" 2>/dev/null && success "Created profile installed marker" || warn "Could not create profile marker"
		touch "$config_path/.cloudConfigRecordNotFound" 2>/dev/null && success "Created record not found marker" || warn "Could not create not found marker"

		echo ""
		echo -e "${GRN}╔═══════════════════════════════════════════════╗${NC}"
		echo -e "${YEL}║     Finished. Review any warnings above.     ║${NC}"
		echo -e "${GRN}╚═══════════════════════════════════════════════╝${NC}"
		echo ""
		echo -e "${CYAN}Next steps:${NC}"
		echo -e "  1. Close this terminal window"
		echo -e "  2. Reboot your Mac"
		echo "  3. Use the password you set for $username."
		echo ""
		break
		;;
	"Reboot & Exit")
		echo ""
		info "Rebooting system..."
		reboot
		break
		;;
	*)
		echo -e "${RED}Invalid option $REPLY${NC}"
		;;
	esac
done

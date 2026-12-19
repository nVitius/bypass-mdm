#!/bin/bash

# Never let a request for help or a check start the legacy installer's menu.
if [ "$#" -ne 0 ] || [ "$EUID" -ne 0 ] || [ ! -t 0 ] || [ -d /System/Volumes/Data/Users ]; then
    echo "Legacy setup script. For an existing Mac, use check-update.sh in normal macOS." >&2
    exit 1
fi

# Keep the legacy script standalone, but refuse ambiguous hard-coded targets.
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

# Define color codes
RED='\033[1;31m'
GRN='\033[1;32m'
YEL='\033[1;33m'
CYAN='\033[1;36m'
NC='\033[0m'

# Display header
echo -e "${CYAN}Bypass MDM By Assaf Dori (assafdori.com)${NC}"
echo ""

# Prompt user for choice
PS3='Please enter your choice: '
options=("Bypass MDM from Recovery" "Reboot & Exit")
select opt in "${options[@]}"; do
    case $opt in
        "Bypass MDM from Recovery")
            # Bypass MDM from Recovery
            echo -e "${YEL}Bypass MDM from Recovery"
            if [ -d "/Volumes/Macintosh HD - Data" ] || [ ! -d /Volumes/Data/Users ] || [ -L /Volumes/Data/Users ] ||
                [ -e /Volumes/Data/private/var/db/.AppleSetupDone ]; then
                echo "Refusing to rename a disk or change an existing installation." >&2
                exit 1
            fi

            # Create Temporary User
            echo -e "${NC}Create a Temporary User"
            IFS= read -r -p "Enter Temporary Fullname (Default is 'Apple'): " realName || exit 1
            realName="${realName:=Apple}"
            IFS= read -r -p "Enter Temporary Username (Default is 'Apple'): " username || exit 1
            username="${username:=Apple}"
            IFS= read -r -p "Type CONFIRM to modify Macintosh HD and Data: " response || exit 1
            [ "$response" = CONFIRM ] || exit 1
            if ! system_group=$(mounted_group "/Volumes/Macintosh HD") ||
                ! data_group=$(mounted_group /Volumes/Data) || [ "$system_group" != "$data_group" ]; then
                echo "Cannot verify the APFS volume pair. No changes made." >&2
                exit 1
            fi

            # Create User
            dscl_path='/Volumes/Data/private/var/db/dslocal/nodes/Default'
            if ! [[ "$username" =~ ^[a-zA-Z_][a-zA-Z0-9_-]{0,30}$ ]] ||
                [ -e "/Volumes/Data/Users/$username" ] || [ -L "/Volumes/Data/Users/$username" ]; then
                echo "Invalid name or existing home directory." >&2
                exit 1
            fi
            records=$(dscl -f "$dscl_path" localhost -list /Local/Default/Users UniqueID) || exit 1
            LC_ALL=C awk -v name="$username" '
                NF != 2 || $2 !~ /^-?[0-9]+$/ || $2 >= 500 || tolower($1) == tolower(name) { bad=1 }
                $1 == "root" && $2 == 0 { root=1 }
                END { exit (bad || !root) }
            ' <<< "$records" || { echo "Existing account or unverifiable user IDs." >&2; exit 1; }
            echo -e "${GRN}Creating Temporary User"
            trap 'echo "Account setup failed. A partial account may remain." >&2; exit 1' ERR
            dscl -f "$dscl_path" localhost -create "/Local/Default/Users/$username"
            dscl -f "$dscl_path" localhost -create "/Local/Default/Users/$username" UserShell "/bin/zsh"
            dscl -f "$dscl_path" localhost -create "/Local/Default/Users/$username" RealName "$realName"
            dscl -f "$dscl_path" localhost -create "/Local/Default/Users/$username" UniqueID "501"
            dscl -f "$dscl_path" localhost -create "/Local/Default/Users/$username" PrimaryGroupID "20"
            mkdir "/Volumes/Data/Users/$username"
            dscl -f "$dscl_path" localhost -create "/Local/Default/Users/$username" NFSHomeDirectory "/Users/$username"
            dscl -f "$dscl_path" localhost -passwd "/Local/Default/Users/$username"
            dscl -f "$dscl_path" localhost -append "/Local/Default/Groups/admin" GroupMembership "$username"
            trap - ERR

            # Block MDM domains
            echo "0.0.0.0 deviceenrollment.apple.com" >>/Volumes/Macintosh\ HD/etc/hosts
            echo "0.0.0.0 mdmenrollment.apple.com" >>/Volumes/Macintosh\ HD/etc/hosts
            echo "0.0.0.0 iprofiles.apple.com" >>/Volumes/Macintosh\ HD/etc/hosts
            echo -e "${GRN}Successfully blocked MDM & Profile Domains"

            # Remove configuration profiles
            touch /Volumes/Data/private/var/db/.AppleSetupDone
            rm -rf /Volumes/Macintosh\ HD/var/db/ConfigurationProfiles/Settings/.cloudConfigHasActivationRecord
            rm -rf /Volumes/Macintosh\ HD/var/db/ConfigurationProfiles/Settings/.cloudConfigRecordFound
            touch /Volumes/Macintosh\ HD/var/db/ConfigurationProfiles/Settings/.cloudConfigProfileInstalled
            touch /Volumes/Macintosh\ HD/var/db/ConfigurationProfiles/Settings/.cloudConfigRecordNotFound

            echo -e "${GRN}MDM enrollment has been bypassed!${NC}"
            echo -e "${NC}Exit terminal and reboot your Mac.${NC}"
            break
            ;;
        "Disable Notification (SIP)")
            # Disable Notification (SIP)
            echo -e "${RED}Please Insert Your Password To Proceed${NC}"
            sudo rm /var/db/ConfigurationProfiles/Settings/.cloudConfigHasActivationRecord
            sudo rm /var/db/ConfigurationProfiles/Settings/.cloudConfigRecordFound
            sudo touch /var/db/ConfigurationProfiles/Settings/.cloudConfigProfileInstalled
            sudo touch /var/db/ConfigurationProfiles/Settings/.cloudConfigRecordNotFound
            break
            ;;
        "Disable Notification (Recovery)")
            # Disable Notification (Recovery)
            rm -rf /Volumes/Macintosh\ HD/var/db/ConfigurationProfiles/Settings/.cloudConfigHasActivationRecord
            rm -rf /Volumes/Macintosh\ HD/var/db/ConfigurationProfiles/Settings/.cloudConfigRecordFound
            touch /Volumes/Macintosh\ HD/var/db/ConfigurationProfiles/Settings/.cloudConfigProfileInstalled
            touch /Volumes/Macintosh\ HD/var/db/ConfigurationProfiles/Settings/.cloudConfigRecordNotFound
            break
            ;;
        "Check MDM Enrollment")
            # Check MDM Enrollment
            echo ""
            echo -e "${GRN}Check MDM Enrollment. Error is success${NC}"
            echo ""
            echo -e "${RED}Please Insert Your Password To Proceed${NC}"
            echo ""
            sudo profiles show -type enrollment
            break
            ;;
        "Reboot & Exit")
            # Reboot & Exit
            echo "Rebooting..."
            reboot
            break
            ;;
        *) echo "Invalid option $REPLY" ;;
    esac
done

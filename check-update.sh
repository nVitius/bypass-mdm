#!/bin/bash
# Read-only, standalone check for a running Mac. Compatible with macOS Bash 3.2.

chip_family() {
    local arm
    arm=$(sysctl -n hw.optional.arm64 2>/dev/null) || arm=""
    # uname can report x86_64 under Rosetta.
    case "$arm" in
        1) echo "Apple silicon" ;;
        0) echo "Intel" ;;
        *)
            if [ "$(uname -m)" = arm64 ]; then
                echo "Apple silicon"
            elif [ "$(sysctl -n machdep.cpu.vendor 2>/dev/null)" = GenuineIntel ]; then
                echo Intel
            else
                echo Unknown
            fi
            ;;
    esac
}

enrollment_field() {
    # Only emit known values. Other lines can contain private server URLs.
    local label=$1 line result=Unknown seen=0
    while IFS= read -r line; do
        case "$line" in
            "$label: "*)
                seen=$((seen + 1))
                case "${line#*: }" in
                    Yes|"Yes ("*")") result=Yes ;;
                    No) result=No ;;
                esac
                ;;
        esac
    done <<< "$2"
    if [ "$seen" -eq 1 ]; then
        echo "$result"
    else
        echo Unknown
    fi
}

volume_group() {
    local plist mount group
    plist=$(diskutil info -plist "$1" 2>/dev/null) || return 1
    mount=$(plutil -extract MountPoint raw -expect string - 2>/dev/null <<< "$plist") || return 1
    [ "$mount" = "$1" ] || return 1
    group=$(plutil -extract APFSVolumeGroupID raw -expect string - 2>/dev/null <<< "$plist") || return 1
    [[ $group =~ ^[a-fA-F0-9]{8}(-[a-fA-F0-9]{4}){3}-[a-fA-F0-9]{12}$ ]] || return 1
    printf '%s\n' "$group"
}

check_group() {
    # Compare the booted pair only. Never guess from volume names.
    local system_group data_group
    system_group=$(volume_group /) || system_group=""
    data_group=$(volume_group /System/Volumes/Data) || data_group=""
    if [ -z "$system_group" ] || [ -z "$data_group" ]; then
        echo Unknown
    elif [ "$system_group" = "$data_group" ]; then
        echo Matched
    else
        echo Mismatch
    fi
}

main() {
    local version chip enrollment mdm dep filevault group
    local LC_ALL=C PATH=/usr/bin:/bin:/usr/sbin:/sbin
    export LC_ALL PATH
    if [ "$#" -gt 1 ]; then
        echo "Usage: check-update.sh [--demo | --help]" >&2
        return 2
    fi
    case "${1-}" in
        --help|-h)
            echo "Usage: check-update.sh [--demo | --help]"
            echo "Read local status in normal macOS, or show simulated results with --demo."
            return 0
            ;;
        --demo)
            echo "DEMO — simulated results only"
            version=26.0.1
            chip="Apple silicon"
            group=Matched
            filevault=On
            dep=No
            mdm=No
            ;;
        "")
            if [ "$(uname -s)" != Darwin ] || [ "$EUID" -eq 0 ]; then
                echo "Run in normal macOS as your regular user, without sudo." >&2
                return 1
            fi
            version=$(sw_vers -productVersion 2>/dev/null) || version=Unknown
            [[ "$version" =~ ^[0-9]+([.][0-9]+)*$ ]] || version=Unknown
            chip=$(chip_family)
            group=$(check_group)
            filevault=$(fdesetup status 2>/dev/null) || filevault=""
            case "$filevault" in
                "FileVault is On.") filevault=On ;;
                "FileVault is Off.") filevault=Off ;;
                *) filevault=Unknown ;;
            esac
            enrollment=$(profiles status -type enrollment 2>/dev/null) || enrollment=""
            dep=$(enrollment_field "Enrolled via DEP" "$enrollment")
            mdm=$(enrollment_field "MDM enrollment" "$enrollment")
            ;;
        *)
            echo "Usage: check-update.sh [--demo | --help]" >&2
            return 2
            ;;
    esac

    printf 'macOS %s (%s)\n' "$version" "$chip"
    printf 'MDM enrollment: %s\nEnrolled via DEP: %s\n' "$mdm" "$dep"
    printf 'FileVault: %s\nAPFS volume group: %s\n\n' "$filevault" "$group"
    echo "Local status cannot confirm release from Apple Business or predict a future prompt."
    if [ "$mdm" = Yes ] || [ "$dep" = Yes ]; then
        echo "Enrollment reported. Request confirmation of unenrollment and release before upgrading."
    elif [ "$mdm" = Unknown ] || [ "$dep" = Unknown ]; then
        echo "Check System Settings > General > Device Management for installed profiles."
    fi
    if [ "$group" != Matched ]; then
        echo "The startup volume pair could not be verified. Review it in Disk Utility before proceeding."
    fi
    if [ "$filevault" != Off ]; then
        echo "Confirm that you have your own FileVault recovery method available."
    fi
    echo "Before updating, make an independent backup and test restoring a personal file."
    echo "Review Users & Groups for any temporary administrator left from setup."
}

if [ "${BASH_SOURCE[0]}" = "$0" ]; then
    main "$@"
fi

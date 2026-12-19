#!/bin/bash
set -eu

cd "$(dirname "$0")/.."
# shellcheck disable=SC1091
source ./check-update.sh

# FD 3 reaches the test even when the caller captures stdout and hides stderr.
probe() {
    if [[ $fixture == offline ]]; then
        echo "Unexpected probe: $*" >&3
        return 1
    fi
    case "$*" in
        'uname -s') echo Darwin ;;
        'uname -m') echo x86_64 ;; # Also exercises Apple silicon under Rosetta.
        'sw_vers -productVersion') echo 26.0.1 ;;
        'sysctl -n hw.optional.arm64')
            case $fixture in
                intel) echo 0 ;;
                older_intel) return 1 ;;
                *) echo 1 ;;
            esac ;;
        'sysctl -n machdep.cpu.vendor')
            [[ $fixture == older_intel ]] || return 1
            echo GenuineIntel ;;
        'diskutil info -plist /'|'diskutil info -plist /System/Volumes/Data')
            local group=11111111-1111-4111-8111-111111111111 mount=$4
            if [[ $fixture == malformed ]]; then group=invalid; fi
            if [[ $4 != / ]]; then
                case $fixture in
                    intel) group=22222222-2222-4222-8222-222222222222 ;;
                    repeated_root) mount=/ ;;
                    missing) echo '<plist version="1.0"><dict/></plist>'; return ;;
                esac
            fi
            printf '<plist version="1.0"><dict><key>MountPoint</key><string>%s</string>
                <key>APFSVolumeGroupID</key><string>%s</string></dict></plist>\n' "$mount" "$group" ;;
        'profiles status -type enrollment')
            case $fixture in
                intel) printf 'Enrolled via DEP: Yes\nMDM enrollment: No\n' ;;
                missing) echo 'Enrollment unavailable' ;;
                duplicate) printf 'Enrolled via DEP: Yes\nMDM enrollment: Yes\nMDM enrollment: No\n' ;;
                *) printf 'Enrolled via DEP: No\nMDM enrollment: Yes (User Approved)\n' ;;
            esac
            echo 'MDM server: https://private.example/enrollment' ;;
        'fdesetup status')
            case $fixture in
                intel) echo 'FileVault is Off.' ;;
                missing) echo 'Status unavailable' ;;
                *) echo 'FileVault is On.' ;;
            esac ;;
        *) echo "Unexpected probe: $*" >&3; return 1 ;;
    esac
    # A failed command can still emit plausible output.
    [[ $fixture != failed || $1 == uname ]]
}
sw_vers() { probe sw_vers "$@"; }
sysctl() { probe sysctl "$@"; }
uname() { probe uname "$@"; }
diskutil() { probe diskutil "$@"; }
profiles() { probe profiles "$@"; }
fdesetup() { probe fdesetup "$@"; }

fail() { echo "FAIL ($fixture): $*" >&2; exit 1; }
check_report() {
    fixture=$1
    local expected=$2 result=0
    shift 2
    report=$(main "$@" 3>&1 2>&1) || result=$?
    [[ $result == "$expected" ]] || fail "expected exit $expected, got $result"
    case $report in
        *'Unexpected probe:'*) fail "unexpected system query" ;;
        *private.example*|*11111111-*|*22222222-*) fail "sensitive data in output" ;;
    esac
}
expect() {
    local label
    for label in "$@"; do
        [[ $report == *"$label"* ]] || fail "missing $label"
    done
}

check_report offline 0 --demo
expect DEMO
check_report offline 0 --help
expect 'Usage:'
check_report offline 2 --invalid
check_report offline 2 --demo --help
check_report silicon 0
expect 'macOS 26.0.1' 'Apple silicon' 'MDM enrollment: Yes' 'Enrolled via DEP: No' \
    'FileVault: On' 'APFS volume group: Matched'
check_report intel 0
expect 'Intel' 'MDM enrollment: No' 'Enrolled via DEP: Yes' \
    'FileVault: Off' 'APFS volume group: Mismatch'
check_report duplicate 0
expect 'Enrolled via DEP: Yes' 'MDM enrollment: Unknown'
check_report older_intel 0
expect 'Intel'
for test_case in repeated_root malformed; do
    check_report "$test_case" 0
    expect 'APFS volume group: Unknown'
done
for test_case in missing failed; do
    check_report "$test_case" 0
    expect 'MDM enrollment: Unknown' 'Enrolled via DEP: Unknown' \
        'FileVault: Unknown' 'APFS volume group: Unknown'
done
expect 'macOS Unknown (Unknown)'
echo 'Update check tests passed.'

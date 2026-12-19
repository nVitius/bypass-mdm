#!/bin/bash
# Exercise the rejection paths with temporary fixtures, never the setup menu.
set -eu
cd "$(dirname "$0")/.."
# shellcheck disable=SC1091
source ./bypass-mdm-v2.sh

fail() { echo "FAIL: $*" >&2; exit 1; }
reject() {
    local expected=$1 message
    shift
    if message=$("$@" 2>&1); then fail "unexpected success for $*"; fi
    [[ "$message" == *"$expected"* ]] || fail "expected '$expected', got '$message'"
}

for script in bypass-mdm.sh bypass-mdm-v2.sh; do
    reject 'check-update.sh' /bin/bash "$script" --help </dev/null
    reject 'check-update.sh' /bin/bash "$script" </dev/null
done

fixture=$(mktemp -d)
trap 'rm -rf "$fixture"' EXIT
system_path="$fixture/Macintosh HD"
data_path="$fixture/Macintosh HD - Data"
dscl_path="$data_path/private/var/db/dslocal/nodes/Default"
mkdir -p "$system_path/System/Library/CoreServices" "$dscl_path" "$data_path/Users"

diskutil() {
    [[ $1 == info && $2 == -plist ]] || return 1
    local mount=$3 group=$system_group
    if [[ $mount == "$data_path" ]]; then
        group=$data_group
        mount=$data_mount
    fi
    printf '<plist version="1.0"><dict><key>MountPoint</key><string>%s</string>
      <key>APFSVolumeGroupID</key><string>%s</string></dict></plist>\n' "$mount" "$group"
}
dscl() {
    [[ $* == "-f $dscl_path localhost -list /Local/Default/Users UniqueID" ]] || return 1
    printf '%s\n' "$accounts"
    return "$query_result"
}

target_volume_group_id=""
system_group=11111111-1111-4111-8111-111111111111
data_group=$system_group
data_mount=$data_path
validate_target_volumes
[[ $target_volume_group_id == "$system_group" ]] || fail "group not recorded"
data_mount="/"
reject 'Cannot verify' validate_target_volumes
data_mount=$data_path
data_group=""
reject 'Cannot verify' validate_target_volumes
data_group=22222222-2222-4222-8222-222222222222
reject 'not in the same' validate_target_volumes
system_group=$data_group
reject 'volume group changed' validate_target_volumes
dscl_path="$fixture/unmounted"
reject 'Account database unavailable' validate_target_volumes
dscl_path="$data_path/private/var/db/dslocal/nodes/Default"

query_result=0
accounts=$'root 0\ndaemon 1\nnobody -2'
require_fresh_install guesttest
reject 'Existing account' require_fresh_install Root
query_result=1
reject 'Cannot check' require_fresh_install guesttest
query_result=0
for invalid in '' 'missing' 'daemon 1' $'root 0\nsomeone 501' $'root 0\nother 1001'; do
    accounts=$invalid
    reject 'Existing account' require_fresh_install guesttest
done
accounts='root 0'
mkdir "$data_path/Users/guesttest"
reject 'home directory' require_fresh_install guesttest
ln -s "$fixture/nonexistent" "$data_path/Users/broken"
reject 'home directory' require_fresh_install broken
touch "$data_path/private/var/db/.AppleSetupDone"
reject 'Existing installation' require_fresh_install unused
echo 'Setup guard tests passed.'

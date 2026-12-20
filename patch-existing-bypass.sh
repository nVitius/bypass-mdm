#!/bin/bash
#
# patch-existing-bypass.sh — Harden an existing v2 MDM bypass.
# Run from Recovery Mode (Utilities > Terminal):
#   bash patch-existing-bypass.sh
#
# What this does (non-destructive — only adds protections, touches nothing else):
#   1. Adds IPv6 (::) host blocks for MDM enrollment domains alongside
#      existing IPv4 (0.0.0.0) entries. Without these, an IPv6-capable or
#      NAT64 network can still reach Apple's enrollment servers.
#   2. Removes DEP markers that v2 missed — the timer/nag files that make
#      the "Enroll in Device Management" badge reappear after reboot.
#   3. Disables the enrollment daemon via a launchd override on the Data
#      volume, which survives macOS updates (they reseal the System volume
#      but leave the Data volume alone).
#
# Safe to run more than once — every step checks before acting.

set -euo pipefail

RED='\033[1;31m'; GRN='\033[1;32m'; BLU='\033[1;34m'
YEL='\033[1;33m'; CYAN='\033[1;36m'; NC='\033[0m'

success() { echo -e "${GRN}✓ $1${NC}"; }
info()    { echo -e "${BLU}ℹ $1${NC}"; }
warn()    { echo -e "${YEL}⚠ $1${NC}"; }
step()    { echo -e "${CYAN}▸ $1${NC}"; }

PB=/usr/libexec/PlistBuddy

# ── Locate and mount the Data volume ──────────────────────────────────────
step "Locating Data volume..."

DATA_DEV=$(diskutil apfs list 2>/dev/null \
    | awk '/\(Data\)/{for(i=1;i<=NF;i++) if($i ~ /^disk[0-9]+s[0-9]+$/) {print $i; exit}}')

if [ -z "$DATA_DEV" ]; then
    DATA_DEV=$(diskutil list 2>/dev/null \
        | awk '/[[:space:]]Data[[:space:]]/{for(i=1;i<=NF;i++) if($i ~ /^disk[0-9]+s[0-9]+$/) v=$i} END{print v}')
fi

if [ -z "$DATA_DEV" ]; then
    warn "Could not auto-detect. Your disks:"
    diskutil list
    echo ""
    read -p "Type the Data volume identifier (e.g. disk3s1): " DATA_DEV
    DATA_DEV="${DATA_DEV#/dev/}"
fi

[ -n "$DATA_DEV" ] || { echo -e "${RED}No Data volume identifier provided.${NC}"; exit 1; }

get_mount() { diskutil info "/dev/$DATA_DEV" 2>/dev/null | awk -F': *' '/Mount Point/{print $2}' | sed 's/[[:space:]]*$//'; }

DATA_MNT=$(get_mount)
if [ -z "$DATA_MNT" ] || [ ! -d "$DATA_MNT" ]; then
    diskutil mount "/dev/$DATA_DEV" 2>/dev/null
    DATA_MNT=$(get_mount)
fi
if [ -z "$DATA_MNT" ] || [ ! -d "$DATA_MNT" ]; then
    warn "Data volume appears FileVault-locked."
    echo -e "${YEL}Enter the password of an account on this Mac (or recovery key):${NC}"
    diskutil apfs unlockVolume "/dev/$DATA_DEV" \
        || { echo -e "${RED}Failed to unlock. Re-run with a valid password or recovery key.${NC}"; exit 1; }
    DATA_MNT=$(get_mount)
fi

[ -d "$DATA_MNT" ] || { echo -e "${RED}Data volume not mounted.${NC}"; exit 1; }
success "Data volume mounted at: $DATA_MNT"

HOSTS="$DATA_MNT/private/etc/hosts"
CFG="$DATA_MNT/private/var/db/ConfigurationProfiles/Settings"
LAUNCHD_DISABLED="$DATA_MNT/private/var/db/com.apple.xpc.launchd/disabled.plist"

echo ""
echo -e "${CYAN}╔════════════════════════════════════════════════╗${NC}"
echo -e "${CYAN}║   MDM Bypass Patch — Harden Existing v2        ║${NC}"
echo -e "${CYAN}╚════════════════════════════════════════════════╝${NC}"
echo ""

# ── 1. IPv6 host blocking ────────────────────────────────────────────────
step "Checking hosts file for IPv6 MDM domain blocks"

[ -f "$HOSTS" ] || { mkdir -p "$(dirname "$HOSTS")"; touch "$HOSTS"; }

for domain in deviceenrollment.apple.com mdmenrollment.apple.com iprofiles.apple.com acmdm.apple.com; do
    grep -qF "0.0.0.0 $domain" "$HOSTS" 2>/dev/null \
        && info "IPv4 block exists for $domain" \
        || { echo "0.0.0.0 $domain" >> "$HOSTS"; success "Added IPv4 block for $domain"; }

    grep -qE "^::[[:space:]]+$domain" "$HOSTS" 2>/dev/null \
        && info "IPv6 block exists for $domain" \
        || { echo ":: $domain" >> "$HOSTS"; success "Added IPv6 block for $domain"; }
done
echo ""

# ── 2. Clean up DEP markers ──────────────────────────────────────────────
step "Cleaning up DEP markers"

mkdir -p "$CFG"

for marker in \
    .cloudConfigHasActivationRecord \
    .cloudConfigRecordFound \
    .cloudConfigTimerCheck \
    .profilesDEPTimerCheck \
    com.apple.mdm.depnag.plist \
    com.apple.mdm.prelogin.plist
do
    if [ -e "$CFG/$marker" ]; then
        rm -f "$CFG/$marker"
        success "Removed $marker"
    else
        info "No $marker present"
    fi
done

for marker in .cloudConfigProfileInstalled .cloudConfigRecordNotFound; do
    if [ -e "$CFG/$marker" ]; then
        info "$marker already in place"
    else
        touch "$CFG/$marker"
        success "Created $marker"
    fi
done
echo ""

# ── 3. Disable enrollment daemon via launchd override ─────────────────────
step "Adding durable launchd override to disable enrollment daemon"

mkdir -p "$(dirname "$LAUNCHD_DISABLED")"

if [ ! -f "$LAUNCHD_DISABLED" ]; then
    cat > "$LAUNCHD_DISABLED" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict/></plist>
PLIST
    success "Created launchd disabled plist"
fi

for label in com.apple.ManagedClient.enroll com.apple.mdmclient.daemon.runatboot; do
    if $PB -c "Print :$label" "$LAUNCHD_DISABLED" 2>/dev/null | grep -q "true"; then
        info "$label already disabled"
    else
        $PB -c "Add :$label bool true" "$LAUNCHD_DISABLED" 2>/dev/null \
            || $PB -c "Set :$label true" "$LAUNCHD_DISABLED" 2>/dev/null
        success "Disabled $label"
    fi
done
echo ""

# ── Summary ───────────────────────────────────────────────────────────────
echo -e "${GRN}╔════════════════════════════════════════════════╗${NC}"
echo -e "${GRN}║              Patch Applied Successfully         ║${NC}"
echo -e "${GRN}╚════════════════════════════════════════════════╝${NC}"
echo ""
echo -e "${CYAN}What was hardened:${NC}"
echo "  • MDM domains blocked over both IPv4 and IPv6"
echo "  • All known DEP timer/nag markers cleaned up"
echo "  • Enrollment daemon disabled via launchd override (survives updates)"
echo ""
echo -e "${CYAN}After a future macOS update:${NC} re-run this from Recovery."
echo -e "${CYAN}The launchd override should persist, but verify by re-running.${NC}"
echo ""
echo -e "${YEL}Never run 'profiles renew' or Erase All Content & Settings — both re-arm DEP.${NC}"
echo ""

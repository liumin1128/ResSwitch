#!/bin/zsh
# Remove ColorSync profiles left behind by older ResSwitch versions and rebuild
# the ColorSync device registry.
#
# Why: ResSwitch used to give every virtual display a random serial number, so
# macOS treated each switch as a new monitor and wrote one
# `ResSwitch · ….icc` into /Library/ColorSync/Profiles/Displays (plus one
# device-registry entry). Those files are root-owned and never removed. After a
# few hundred switches, ColorSync's profile-cache rebuild gets slow enough that
# System Settings › Displays hangs for tens of seconds.
#
# Usage:
#   sudo scripts/cleanup-colorsync.sh
#
# The profiles are moved to a dated folder on the invoking user's Desktop; the
# registry cache is deleted so it is rebuilt from the displays that are
# currently connected. Side effect: custom colour-profile assignments on every
# display are reset to the system default.

set -euo pipefail

if [ "$(id -u)" -ne 0 ]; then
    echo "This script needs root: sudo $0" >&2
    exit 1
fi

TARGET_USER="${SUDO_USER:-$USER}"
USER_HOME=$(eval echo "~$TARGET_USER")
BACKUP="$USER_HOME/Desktop/ResSwitch-Cleanup-$(date +%Y%m%d-%H%M%S)"
PROFILE_DIR="/Library/ColorSync/Profiles/Displays"
REGISTRY="/Library/Caches/ColorSync/com.apple.colorsync.devices"

mkdir -p "$BACKUP"

moved=0
if [ -d "$PROFILE_DIR" ]; then
    cd "$PROFILE_DIR"
    for f in ResSwitch*.icc; do
        [ -e "$f" ] || continue
        mv -- "$f" "$BACKUP/"
        moved=$((moved + 1))
    done
fi

if [ -f "$REGISTRY" ]; then
    cp "$REGISTRY" "$BACKUP/" 2>/dev/null || true
    rm -f "$REGISTRY"
fi

killall colorsyncd 2>/dev/null || true
killall colorsync.displayservices 2>/dev/null || true
sudo -u "$TARGET_USER" killall colorsync.useragent 2>/dev/null || true

echo "moved $moved ResSwitch profile(s) to $BACKUP"
echo "ColorSync device registry was cleared; it will be rebuilt from the connected displays."
echo "Open System Settings › Displays to verify."

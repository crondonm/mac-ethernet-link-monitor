#!/bin/bash
# uninstall.sh — stop and remove the link-monitor LaunchAgent for an interface.
#
# Usage:   ./uninstall.sh [IFACE]   (default: en0)
#          Pass the SAME target you installed with — a device (en7) or the quoted
#          hardware-port name, e.g. "USB 10/100/1000 LAN".
#
# Leaves the installed script (~/bin/link-monitor.sh) and the logs/state
# (~/.link-monitor) in place; delete them by hand if you want a clean sweep.
set -euo pipefail

IFACE="${1:-en0}"
# Must match install.sh's slugging so the label lines up for a port name.
SLUG="$(printf '%s' "$IFACE" | tr -c 'A-Za-z0-9._-' '_' | sed 's/__*/_/g; s/^_//; s/_$//')"
LABEL="com.$(id -un).linkmonitor.$SLUG"
PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"

launchctl bootout "gui/$(id -u)/$LABEL" 2>/dev/null || true
rm -f "$PLIST"

echo "Removed $LABEL (no longer runs, won't auto-start at login)."
echo "Left in place: ~/bin/link-monitor.sh and ~/.link-monitor/  (delete manually if desired)."

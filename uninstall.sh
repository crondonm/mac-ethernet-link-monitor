#!/bin/bash
# uninstall.sh — stop and remove the link-monitor LaunchAgent for an interface.
#
# Usage:   ./uninstall.sh [IFACE]   (default: en0)
#
# Leaves the installed script (~/bin/link-monitor.sh) and the logs/state
# (~/.link-monitor) in place; delete them by hand if you want a clean sweep.
set -euo pipefail

IFACE="${1:-en0}"
LABEL="com.$(id -un).linkmonitor.$IFACE"
PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"

launchctl bootout "gui/$(id -u)/$LABEL" 2>/dev/null || true
rm -f "$PLIST"

echo "Removed $LABEL (no longer runs, won't auto-start at login)."
echo "Left in place: ~/bin/link-monitor.sh and ~/.link-monitor/  (delete manually if desired)."

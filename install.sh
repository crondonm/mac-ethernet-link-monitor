#!/bin/bash
# install.sh — install link-monitor as a per-user LaunchAgent so it watches your
# interface continuously and restarts at login.
#
# Usage:   ./install.sh [IFACE] [INTERVAL_SEC] [REMIND_SEC]
#   IFACE         interface to watch              (default: en0)
#                 — a device (en7) OR a quoted hardware-port name, e.g.
#                   "USB 10/100/1000 LAN"; a port name is re-resolved to its
#                   current enX on every check, so it survives a USB re-enumeration.
#   INTERVAL_SEC  seconds between checks          (default: 5)
#   REMIND_SEC    re-remind every N s while down  (default: 300)
#
# Find your interface with:  networksetup -listallhardwareports   (or  ifconfig)
set -euo pipefail

IFACE="${1:-en0}"
INTERVAL="${2:-5}"
REMIND="${3:-300}"

# A hardware-port name can't appear verbatim in a launchd label or filename, so
# slug it for those (a plain device like en7 is unchanged). The real IFACE is
# still handed to the script as its watch target.
SLUG="$(printf '%s' "$IFACE" | tr -c 'A-Za-z0-9._-' '_' | sed 's/__*/_/g; s/^_//; s/_$//')"

SRC_DIR="$(cd "$(dirname "$0")" && pwd)"
BIN_DIR="$HOME/bin"
SCRIPT_DST="$BIN_DIR/link-monitor.sh"
LABEL="com.$(id -un).linkmonitor.$SLUG"
PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"
STATE_DIR="$HOME/.link-monitor"

mkdir -p "$BIN_DIR" "$HOME/Library/LaunchAgents" "$STATE_DIR"
install -m 0755 "$SRC_DIR/link-monitor.sh" "$SCRIPT_DST"

cat > "$PLIST" <<PLIST_EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>Label</key>
    <string>$LABEL</string>
    <key>ProgramArguments</key>
    <array>
        <string>/bin/bash</string>
        <string>$SCRIPT_DST</string>
        <string>$IFACE</string>
        <string>$INTERVAL</string>
        <string>$REMIND</string>
    </array>
    <key>RunAtLoad</key>
    <true/>
    <key>KeepAlive</key>
    <true/>
    <key>StandardOutPath</key>
    <string>$STATE_DIR/$SLUG.out</string>
    <key>StandardErrorPath</key>
    <string>$STATE_DIR/$SLUG.err</string>
</dict>
</plist>
PLIST_EOF

plutil -lint "$PLIST" >/dev/null
launchctl bootout "gui/$(id -u)/$LABEL" 2>/dev/null || true
launchctl bootstrap "gui/$(id -u)" "$PLIST"

echo "Installed and running: $LABEL"
echo "  watching $IFACE  (check every ${INTERVAL}s, remind every ${REMIND}s while down)"
echo "  script:  $SCRIPT_DST"
echo "  log:     $STATE_DIR/$SLUG.log"
echo
echo "Tip: the first alert dialog will ask macOS for permission to control your"
echo "computer / send events — allow it so the popup can appear."

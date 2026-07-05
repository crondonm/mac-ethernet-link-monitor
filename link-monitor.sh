#!/bin/bash
# link-monitor.sh — watch a macOS network interface and pop an actionable alert
# when the link drops (or the adapter disconnects), so you know when to replug.
#
# Usage:   link-monitor.sh [IFACE] [INTERVAL_SEC] [REMIND_SEC]
#   IFACE         interface to watch                   (default: en0)
#                 — a BSD device (en7) OR a hardware-port name you can quote,
#                   e.g. "USB 10/100/1000 LAN". A port name is re-resolved to its
#                   current enX every check, so a USB adapter that re-enumerates
#                   to a different device number is still tracked. List names with
#                   `networksetup -listallhardwareports`.
#   INTERVAL_SEC  seconds between checks               (default: 5)
#   REMIND_SEC    re-remind every N s while down       (default: 300; 0 = no repeat)
#
# On a drop you get a center-screen dialog with buttons — no terminal needed:
#   • Snooze N min         quiet for a while, then remind again if still down
#   • Mute till it's back   quiet until the link returns, then re-arm
#   • Dismiss              leave it; remind again per REMIND_SEC
# Snooze and mute auto-clear the moment the link returns, so the next real drop
# alerts you again. A reconnect shows a quiet notification banner.
#
# Why a dialog and not a notification with buttons? Current macOS removed the old
# notification action-button API (NSUserNotification); helpers like
# terminal-notifier silently show a button that does nothing. An osascript dialog
# is the only dependency-free way to get real clickable buttons without shipping
# a signed .app.
#
# State + logs:  ~/.link-monitor/<iface>.log   (a hardware-port name is slugged
#                for filenames, e.g. "USB 10/100/1000 LAN" -> USB_10_100_1000_LAN)

IFACE="${1:-en0}"                       # BSD device (en7) OR hardware-port name
INTERVAL="${2:-5}"
REMIND="${3:-300}"
SNOOZE_MIN="${SNOOZE_MIN:-30}"          # how long the "Snooze" button silences for
CTL="$HOME/.link-monitor"               # per-user state dir
# A hardware-port name may contain spaces/slashes that can't go in a filename, so
# slug the target for the log and marker files (a plain device like en7 is unchanged).
SLUG="$(printf '%s' "$IFACE" | tr -c 'A-Za-z0-9._-' '_' | sed 's/__*/_/g; s/^_//; s/_$//')"
LOG="$CTL/$SLUG.log"
SNOOZE_F="$CTL/$SLUG.snooze_until"       # epoch seconds; reminders silent until then
MUTE_F="$CTL/$SLUG.muted"               # presence = silent until the link reconnects
mkdir -p "$CTL"

ts() { date "+%Y-%m-%d %H:%M:%S"; }

banner() {  # title, message, sound-name — passive Notification Center banner
  /usr/bin/osascript -e "display notification \"$2\" with title \"$1\" sound name \"$3\"" >/dev/null 2>&1
}

# alert: play a sound and pop a front-most dialog with buttons. Whichever button
# the user clicks writes the control file directly, so they never touch a
# terminal. Auto-dismisses after 110s (treated as Dismiss) so it never blocks.
alert() {  # title, message
  /usr/bin/afplay /System/Library/Sounds/Basso.aiff >/dev/null 2>&1 &
  local btn
  btn="$(/usr/bin/osascript <<OSA 2>/dev/null
try
  tell application "System Events"
    set r to button returned of (display dialog "$2" with title "$1" buttons {"Mute till it's back", "Snooze ${SNOOZE_MIN} min", "Dismiss"} default button "Dismiss" with icon caution giving up after 110)
  end tell
on error
  set r to "Dismiss"
end try
return r
OSA
)"
  case "$btn" in
    "Snooze ${SNOOZE_MIN} min") echo $(( $(date +%s) + SNOOZE_MIN*60 )) > "$SNOOZE_F"; rm -f "$MUTE_F"
                                echo "$(ts) user: snoozed ${SNOOZE_MIN}m" | tee -a "$LOG" ;;
    "Mute till it's back")      : > "$MUTE_F"; rm -f "$SNOOZE_F"
                                echo "$(ts) user: muted until reconnect" | tee -a "$LOG" ;;
  esac
}

# resolve_iface: map the watch target to its current BSD device name and print it
# (nothing if the device isn't present). IFACE may be a device (en7) or a
# hardware-port name ("USB 10/100/1000 LAN"); re-resolving every poll means a USB
# adapter that re-enumerates to a different enX is still tracked, and pinning by
# port name never watches the wrong device after a reshuffle.
resolve_iface() {
  # Already a present BSD device → use as-is (skips the networksetup lookup).
  if printf '%s' "$IFACE" | grep -qE '^[a-z][a-z0-9]*[0-9]$' && /sbin/ifconfig "$IFACE" >/dev/null 2>&1; then
    printf '%s' "$IFACE"; return
  fi
  # Otherwise treat it as a hardware-port name and find its device.
  /usr/sbin/networksetup -listallhardwareports 2>/dev/null | awk -v want="$IFACE" '
    /^Hardware Port: / { sub(/^Hardware Port: /, ""); port = $0 }
    /^Device: /        { sub(/^Device: /, "");        if (port == want) { print; exit } }'
}

link_state() {  # -> up | down | gone
  local dev; dev="$(resolve_iface)"
  if [ -z "$dev" ]; then
    echo gone
  elif /sbin/ifconfig "$dev" 2>/dev/null | grep -q "status: active"; then
    echo up
  else
    echo down
  fi
}

silenced() {  # echo "muted"/"snoozed" if alerts are currently suppressed, else nothing
  if [ -f "$MUTE_F" ]; then echo muted; return; fi
  if [ -f "$SNOOZE_F" ]; then
    local until; until="$(cat "$SNOOZE_F" 2>/dev/null)"
    if [ -n "$until" ] && [ "$(date +%s)" -lt "$until" ]; then echo snoozed; return; fi
    rm -f "$SNOOZE_F"  # expired — drop the marker
  fi
}

prev=""
last_alert=0
echo "$(ts) monitor started (iface=$IFACE interval=${INTERVAL}s remind=${REMIND}s snooze=${SNOOZE_MIN}m)" | tee -a "$LOG"

while true; do
  state="$(link_state)"
  now="$(date +%s)"
  sil="$(silenced)"

  if [ "$state" != "$prev" ]; then
    case "$state" in
      up)
        echo "$(ts) LINK UP — $IFACE active" | tee -a "$LOG"
        rm -f "$SNOOZE_F" "$MUTE_F"   # re-arm: next real drop alerts again
        banner "Link restored" "$IFACE is active again." "Glass"
        ;;
      down)
        echo "$(ts) LINK DOWN — $IFACE present but no carrier${sil:+ ($sil — silent)}" | tee -a "$LOG"
        if [ -z "$sil" ]; then
          alert "Link DOWN" "$IFACE has no link — check the cable / replug the adapter."
          last_alert="$now"
        fi
        ;;
      gone)
        echo "$(ts) ADAPTER GONE — $IFACE not present (USB detached)${sil:+ ($sil — silent)}" | tee -a "$LOG"
        if [ -z "$sil" ]; then
          alert "Adapter unplugged" "$IFACE disappeared — replug the adapter."
          last_alert="$now"
        fi
        ;;
    esac
    prev="$state"
  elif [ "$state" != "up" ] && [ -z "$sil" ] && [ "$REMIND" -gt 0 ] && [ $((now - last_alert)) -ge "$REMIND" ]; then
    alert "$IFACE still down" "$IFACE still has no link — replug to reconnect."
    last_alert="$now"
  fi

  sleep "$INTERVAL"
done

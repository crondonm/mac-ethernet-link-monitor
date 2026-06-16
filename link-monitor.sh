#!/bin/bash
# link-monitor.sh — watch a macOS network interface and pop an actionable alert
# when the link drops (or the adapter disconnects), so you know when to replug.
#
# Usage:   link-monitor.sh [IFACE] [INTERVAL_SEC] [REMIND_SEC]
#   IFACE         interface to watch                   (default: en0)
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
# State + logs:  ~/.link-monitor/<iface>.log

IFACE="${1:-en0}"
INTERVAL="${2:-5}"
REMIND="${3:-300}"
SNOOZE_MIN="${SNOOZE_MIN:-30}"          # how long the "Snooze" button silences for
CTL="$HOME/.link-monitor"               # per-user state dir
LOG="$CTL/$IFACE.log"
SNOOZE_F="$CTL/$IFACE.snooze_until"      # epoch seconds; reminders silent until then
MUTE_F="$CTL/$IFACE.muted"              # presence = silent until the link reconnects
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

link_state() {  # -> up | down | gone
  if ! /sbin/ifconfig "$IFACE" >/dev/null 2>&1; then
    echo gone
  elif /sbin/ifconfig "$IFACE" 2>/dev/null | grep -q "status: active"; then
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

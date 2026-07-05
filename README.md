# mac-ethernet-link-monitor

A tiny, dependency-free macOS utility that watches a network interface and pops an
**actionable alert the moment the link drops** — so you know to replug a flaky
USB Ethernet adapter instead of discovering the dead connection ten minutes later.

When the link goes down (or the adapter is yanked from USB), you get a
center-screen dialog with real buttons:

| Button | What it does |
|---|---|
| **Snooze 30 min** | go quiet for a while, then remind again if it's still down |
| **Mute till it's back** | go quiet until the link returns — for when you've unplugged on purpose |
| **Dismiss** | leave it; it reminds again on the next interval |

Snooze and mute **auto-clear the moment the link comes back**, so the next real
drop always alerts you. A reconnect shows a quiet notification banner.

It uses only tools that ship with macOS — `bash`, `osascript`, `ifconfig`,
`launchctl`, `afplay` — so there is **nothing to install** beyond the script.

## Why a dialog instead of a notification with buttons?

Current macOS removed the old notification action-button API
(`NSUserNotification`). Helper tools such as `terminal-notifier` still *accept*
`-actions`, but on recent macOS they silently render a button that does nothing
(or no button at all). The only way to get reliable, clickable buttons without
shipping a code-signed `.app` bundle is an `osascript` dialog — which is what
this tool uses.

## Requirements

- macOS (tested on recent releases; uses only built-in command-line tools)
- A network interface to watch (built-in Ethernet, a USB/Thunderbolt adapter, etc.)

## Install

```bash
git clone https://github.com/crondonm/mac-ethernet-link-monitor.git
cd mac-ethernet-link-monitor
./install.sh en7          # <- replace en7 with your interface
```

`install.sh` copies the script to `~/bin/link-monitor.sh`, writes a per-user
LaunchAgent, and starts it. It will auto-start at login and restart itself if it
ever crashes (`KeepAlive`).

**Find your interface** with either of:

```bash
networksetup -listallhardwareports     # human-readable names → device (enX)
ifconfig                               # raw list; look for "status: active"
```

> **USB adapters — pin by name, not number.** A USB Ethernet adapter's `enX`
> number can change when you replug it or reboot, which would leave the monitor
> watching the wrong device. To avoid that, install with the **hardware-port
> name** instead of the number — quoted exactly as
> `networksetup -listallhardwareports` prints it:
>
> ```bash
> ./install.sh "USB 10/100/1000 LAN"
> ```
>
> The monitor re-resolves that name to its current `enX` on every check, so it
> keeps tracking the adapter across re-enumerations. (A plain device like `en7`
> still works and skips the lookup.)

The first time an alert fires, macOS may ask for permission to control your
computer / send events — **allow it** so the dialog can appear.

### Options

```bash
./install.sh [IFACE] [INTERVAL_SEC] [REMIND_SEC]
```

| Arg | Default | Meaning |
|---|---|---|
| `IFACE` | `en0` | interface to watch — a device (`en7`) or a quoted hardware-port name (`"USB 10/100/1000 LAN"`) |
| `INTERVAL_SEC` | `5` | seconds between link checks |
| `REMIND_SEC` | `300` | re-remind every N seconds while still down (`0` = never repeat) |

The snooze duration defaults to 30 minutes; override it by setting `SNOOZE_MIN`
in the environment before launch (e.g. in the LaunchAgent).

## Usage

Once installed it just runs in the background. You only ever interact with it
through the alert dialog. Everything it does is timestamped to a log:

```bash
tail -f ~/.link-monitor/en7.log     # live history (use your interface name)
```

Example log:

```
2026-06-15 21:24:20 monitor started (iface=en7 interval=5s remind=300s snooze=30m)
2026-06-15 21:24:20 LINK UP — en7 active
2026-06-15 22:01:07 LINK DOWN — en7 present but no carrier
2026-06-15 22:01:39 user: snoozed 30m
2026-06-15 22:33:12 LINK UP — en7 active
```

### Managing it

```bash
# is it running?
launchctl list | grep linkmonitor

# stop & disable (also stops auto-start at login)
./uninstall.sh en7

# run once in the foreground (no LaunchAgent), e.g. to try it out:
./link-monitor.sh en7 5 300
```

## How it works

Every `INTERVAL_SEC` it reads `ifconfig <iface>` and classifies the state as:

- **up** — interface present and `status: active`
- **down** — interface present but no carrier (cable/link problem)
- **gone** — interface not present (USB adapter detached)

On a transition into `down`/`gone` it fires the alert dialog; while still down it
re-reminds every `REMIND_SEC` unless snoozed or muted. Snooze/mute are just marker
files under `~/.link-monitor/`, cleared automatically when the link returns.

## Uninstall

```bash
./uninstall.sh en7
```

This removes the LaunchAgent. The script (`~/bin/link-monitor.sh`) and logs
(`~/.link-monitor/`) are left in place; delete them by hand for a clean sweep.

## License

[MIT](LICENSE) © Carlos Rondón-Moreno

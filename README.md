# sketchybar-menubar

Hides [SketchyBar](https://github.com/FelixKratz/SketchyBar) while the native macOS
menu bar is showing, and shows it again once the menu bar has slid away. That includes
the time a menu is open, so the two bars never draw on top of each other.

It reacts to the menu bar itself, not to the pointer, and uses no CPU while idle.

![Before: with sketchybar-toggle, SketchyBar comes back over an open menu. After: with sketchybar-menubar, it stays hidden until the menu closes.](docs/demo.gif)

Before and after, recorded on macOS 27.2.1 ([full-resolution MP4, 60 fps](docs/demo.mp4)). The same pointer
moves open the File menu: with a pointer-based tool SketchyBar comes back on top of the
menu bar, and with sketchybar-menubar it stays hidden until the menu closes.

## Why

With "Automatically hide and show the menu bar" on, SketchyBar sits where the menu bar
would be. Tools such as [sketchybar-toggle](https://github.com/malpern/sketchybar-toggle)
hide SketchyBar when the pointer reaches the top of the screen, and show it again when
the pointer moves away. That guess breaks in common cases:

| What you do | Pointer-based | sketchybar-menubar |
|---|---|---|
| Push the pointer to the top edge | SketchyBar hides | SketchyBar hides |
| Open a menu (File, Edit, ...) and move down into it | SketchyBar comes back over the menu bar | stays hidden until the menu closes |
| Click a menu bar icon whose panel opens lower down | SketchyBar may come back | stays hidden while the menu bar shows |

## Requirements

- macOS with **"Automatically hide and show the menu bar"** turned on
  (System Settings > Control Center), set to Always or On Desktop Only. If it is off, the
  tool leaves SketchyBar visible and exits, at startup or as soon as you turn it off. Turn
  it back on, then run `brew services restart sketchybar-menubar`.
- SketchyBar.
- Tested on **macOS 15.8, 26.7, 27.2.1 and 27.3**. See [Compatibility](#compatibility).

## Install

With Homebrew:

```sh
brew install sahil30488/tap/sketchybar-menubar
brew services start sketchybar-menubar   # runs now and at every login
```

In a Brewfile, mark it as trusted, as Homebrew requires for third-party taps:

```ruby
brew "sahil30488/tap/sketchybar-menubar", trusted: true
```

Or build it yourself (needs the Xcode Command Line Tools):

```sh
git clone https://github.com/sahil30488/sketchybar-menubar
cd sketchybar-menubar
swift build -c release
cp .build/release/sketchybar-menubar /usr/local/bin/   # or anywhere on your PATH
```

### Add one line to sketchybarrc

A `sketchybar --reload`, or a restart of SketchyBar, shows the bar again without telling
anyone. If the menu bar is showing at that moment, both bars overlap until it next
slides away. Add this at the end of `sketchybarrc`, so SketchyBar tells
sketchybar-menubar every time it starts or reloads:

```sh
sketchybar-menubar --resync
```

It returns at once, and does nothing if sketchybar-menubar is not running.

### Start it from your SketchyBar config instead

If you would rather not use `brew services`, start it at the end of `sketchybarrc`:

```sh
pkill -x sketchybar-menubar
sketchybar-menubar &
```

Run only one copy, either way: a second copy notices the first and exits. If you used
sketchybar-toggle, stop it first. See [Conflicts](#conflicts).

## Usage

```
sketchybar-menubar [--debug] [--dump-windows] [--version] [--help]
```

| Option | What it does |
|---|---|
| `--debug` | Logs every menu bar event and SketchyBar command to stderr |
| `--dump-windows` | Prints the windows at the top of each display as JSON, then exits |
| `--resync` | Tells the running copy to set SketchyBar again, then exits. For the end of `sketchybarrc`, see [above](#add-one-line-to-sketchybarrc) |
| `--version`, `--help` | The usual |

It finds `sketchybar` on your `PATH` or in the usual Homebrew, Nix and MacPorts
folders. Set `SKETCHYBAR_BIN` to its full path if it lives somewhere else.

When it quits, for any reason it can handle (Ctrl+C, `kill`, logout,
`brew services stop`), it shows SketchyBar again, so the bar is never left hidden.

## How it works

1. **Notifications.** The window server sends `kCGSServerShowBackstopMenuBar` (1302)
   when the auto-hidden menu bar is revealed, and `kCGSServerHidBackstopMenuBar` (1301)
   once it has slid away. An open menu keeps the menu bar revealed, so 1301 waits until
   the menu closes. The program sleeps until one arrives, then runs
   `sketchybar --bar hidden=on` or `hidden=off`.
2. **Direct check.** At startup, after wake and after display changes, it also looks at
   the menu bar's window directly, in case a notification was missed. Reading window
   positions needs no permissions.
3. **Safe commands.** Commands run one at a time, in order. A change only counts once
   SketchyBar reports it, because the `sketchybar` command exits with success even
   when SketchyBar is not running. If a change does not take, most often because
   SketchyBar has not started yet right after login, it tries again every 2 seconds for
   up to 2 minutes.
4. **Watchdog while hidden.** While SketchyBar is hidden, it checks the menu bar's
   window every 2 seconds. If the menu bar has gone but 1301 never arrived, it shows
   SketchyBar and logs a warning. It runs only while the menu bar is revealed, so
   nothing runs while idle. It cannot work in full-screen apps (see
   [Compatibility](#compatibility)).

The notifications come from SkyLight, a **private** macOS framework that SketchyBar
itself also relies on. Apple does not document it, so a macOS update can change it.
sketchybar-menubar is built so that such a change leaves SketchyBar visible, never stuck
hidden, and says so in [its log](#check-the-log):

| If a macOS update... | What happens |
|---|---|
| removes the registration call | It shows SketchyBar, logs `SLSRegisterNotifyProc not found` and exits |
| stops sending 1301 | The watchdog shows SketchyBar 2 to 4 seconds after the menu bar goes, and logs a warning (not in full-screen apps) |
| stops sending both notifications | SketchyBar stays visible and the menu bar slides over it; `--debug` shows no `notification` lines |

## Compatibility

| macOS | Status |
|---|---|
| 27.3 | Tested: menus, quick and repeated reveals, full-screen apps |
| 27.2.1 | Tested: menus, quick and repeated reveals, sleep, restart, logout |
| 27.0 to 27.2 | Likely: Apple's binaries in these versions contain the notification names |
| 26.7, 15.8 | Tested in CI on every push and weekly: with auto-hide on, a scripted pointer reveals and hides the menu bar three times, and the notifications, window check and SketchyBar commands are all checked. Menus are not covered there |
| Older | Unknown; needs macOS 13 or later to run |

Several displays: this is untested. At startup, after wake and after display changes,
a menu bar showing on any display hides SketchyBar on all of them. After that, each
notification decides, and it is not known whether macOS sends them per display.

Full-screen apps: hiding and showing work as usual. The window check cannot tell there
whether the menu bar is hidden, because macOS keeps a menu bar window at the top of the
screen either way. So if sketchybar-menubar starts or the Mac wakes while a full-screen
app is in front, SketchyBar stays hidden until the menu bar next slides down and away,
and the watchdog cannot help there.

### Why it works across versions

The two notifications are not new to macOS 27:

- **The names are over ten years old.** `kCGSServerHidBackstopMenuBar = 1301` and
  `kCGSServerShowBackstopMenuBar = 1302` appear in the reverse-engineered window server
  header [`CGSEvent.h`](https://github.com/NUIKit/CGSInternal/blob/master/CGSEvent.h),
  added in 2015. The "backstop" menu bar is the one that slides down while it is
  normally hidden: over full-screen apps since macOS 10.7, and with auto-hide since
  10.11. The related `CGSShowBackstopMenuBar` functions go back to Mac OS X 10.4.
- **Apple still uses them.** The names are in the strings of Apple's own CoreDisplay
  binary on macOS 27.2 and 27.3
  ([snapshots](https://github.com/BarutSRB/macOS-API/tree/main/snapshots)).
- **Others rely on them on 27.2.1.**
  [SketchyBar#892](https://github.com/FelixKratz/SketchyBar/pull/892) and a
  [Barik fix](https://github.com/bottlebrushes/barik-but-better/pull/36) both use them.
  Both only turn it on for macOS 27, because the problem they fix first appeared there,
  not because the notifications are missing before it.

They are confirmed on macOS 15.8 and 26.7 by this project's
[menu bar probe](.github/workflows/menubar-probe.yml), which runs on GitHub's macOS
runners. An earlier probe elsewhere that saw nothing on 26.5.1 never revealed the menu
bar while it listened.

The startup check reads the menu bar's window directly. On macOS 15.8, 26.7, 27.2 and
27.3 the menu bar is the same kind of window: a full-width "Window Server" window on
layer 24. Control Center's small windows next to it are the status icons, not the menu
bar.

### Help test it

If you run a macOS version not listed above, please open an issue with:

1. The output of `sketchybar-menubar --debug` while you move the pointer to the top
   edge and away again. On a working system you see `notification 1302` and then
   `notification 1301`.
2. The output of `sketchybar-menubar --dump-windows`, once with the menu bar hidden and
   once with it showing. Run `sleep 3; sketchybar-menubar --dump-windows` in a
   terminal, then move the pointer to the top edge within three seconds.

Reports from setups with several displays are just as welcome.

## Conflicts

Anything else that runs `sketchybar --bar hidden=...` fights with sketchybar-menubar,
and SketchyBar then hides or comes back at the wrong moments. Common causes:

- a second copy of sketchybar-menubar, for example the brew service plus a copy started
  from `sketchybarrc`
- sketchybar-toggle
- your own scripts, or AeroSpace callbacks that hide the bar

What it does about each, without polling:

| Conflict | Noticed | What happens |
|---|---|---|
| A second copy | At startup | It waits up to 3 s for the first to exit (so `pkill -x sketchybar-menubar; sketchybar-menubar &` works), then shows an alert and exits without touching the bar |
| sketchybar-toggle running | At startup | Logs a warning naming its PID and shows an alert |
| Anything else changing the bar | At the next menu bar notification | Logs a warning the first time and shows an alert the second time, then sets the bar as the menu bar requires |

The last check asks SketchyBar for its state before each change, so it costs one extra
query per notification and nothing while idle. Without the
[`--resync` line](#add-one-line-to-sketchybarrc), a `sketchybar --reload` while the menu
bar shows can trigger it once, harmlessly, which is why the alert waits for a second
change.

### Alerts

Problems you have to fix also appear in a small alert window, because few people read
the log: the conflicts above, auto-hide being off, an unsupported macOS, `sketchybar`
not found, and the watchdog having to show the bar. Each appears at most once per run,
and the alert closes on its own after 30 seconds. It takes keyboard focus while it is
open, so pressing Return closes it.

It uses an alert rather than a notification banner because a command-line tool cannot
ask for notification permission, and macOS silently drops banners sent through
`osascript` unless Script Editor may post notifications.

## Troubleshooting

### Check the log

When it runs as a brew service, everything it prints goes to one file:

```sh
tail -f "$(brew --prefix)/var/log/sketchybar-menubar.log"
```

| Log line | Meaning |
|---|---|
| `warning: the menu bar is gone but notification 1301 never arrived` | macOS may have changed its notifications. Please open an issue with the log |
| `SLSRegisterNotifyProc not found` or `could not register for notification` | This macOS version is not supported; SketchyBar was left visible |
| `another sketchybar-menubar is already running` | A second copy started and exited. Run only one: the brew service or a copy from sketchybarrc |
| `sketchybar-toggle is also running` | Stop sketchybar-toggle, which hides and shows the bar too |
| `something else set SketchyBar to hidden=...` | Another tool, script or AeroSpace callback changes the bar. See [Conflicts](#conflicts) |
| `could not set hidden=... (is SketchyBar running?); trying again` | SketchyBar was not running, often right after login, before it started. It tries again every 2 s |
| `SketchyBar answered after N s` | SketchyBar came up and the change was applied. Nothing to do |
| `SketchyBar still did not answer after 120 s` | SketchyBar is not running. It tries again at the next menu bar change |
| `"Automatically hide and show the menu bar" is not set to Always or On Desktop Only` | Auto-hide is off, so it exited and left SketchyBar visible. Turn the setting on, then restart the service |

For more detail, stop the service and run it in a terminal with `--debug`, which also
logs every notification and command:

```sh
brew services stop sketchybar-menubar
sketchybar-menubar --debug
```

When you open an issue, include the log, your macOS version and the `--debug` output.

### Common problems

- **SketchyBar never comes back:** run with `--debug` and check the log.
- **Nothing happens:** run `sketchybar-menubar --debug` in a terminal and move the
  pointer to the top edge. You should see `notification 1302`, then `notification 1301`
  when you move away.
- **"sketchybar not found":** set `SKETCHYBAR_BIN`.
- **SketchyBar shows over the menu bar after a `sketchybar --reload`:** add the
  [`--resync` line](#add-one-line-to-sketchybarrc) to `sketchybarrc`.
- **SketchyBar shows over the menu bar right after login:** fixed in 0.1.4. Run
  `brew upgrade sketchybar-menubar`.

## Changes

### Unreleased

- New `--resync` option for the end of `sketchybarrc`. A SketchyBar reload or restart
  shows the bar again without telling anyone, so it overlapped the menu bar if that was
  showing. `--resync` asks the running copy to set the bar again.

### 0.1.4

- Fixes SketchyBar showing over the menu bar after login. If the pointer rested at the
  top edge, the menu bar was revealed before SketchyBar had started, so the hide
  command failed, and no later notification came to retry it. A failed change is now
  tried again every 2 s for up to 2 minutes.

### 0.1.3

- Problems you have to fix also show an alert window, not only a log line. See
  [Alerts](#alerts).

### 0.1.2

- Exits and leaves SketchyBar visible when "Automatically hide and show the menu bar"
  is off, or is turned off while it runs.
- Only one copy runs at a time. A second copy exits and says which PID holds the lock.
- Warns when sketchybar-toggle is running, and when anything else changes the bar.
  After such a change it no longer skips a show or hide that is needed.

### 0.1.1

- Fail-safe: every startup failure shows SketchyBar before exiting, and a watchdog shows
  it again if the menu bar goes away without notification 1301.
- Trusts notification 1301 again, after a check of the menu bar's window kept
  SketchyBar hidden in full-screen apps.
- Tested on macOS 27.3. The README explains how to read the log.

### 0.1.0

- First release.

## Development

```sh
swift build
swift test
```

The decision logic lives in `SketchyBarMenubarCore` and is tested with window lists
recorded by `--dump-windows`. `Sources/sketchybar-menubar` holds everything that talks
to macOS and SketchyBar.

## Credits

- The idea of following the menu bar's own window comes from
  [@nobv](https://github.com/nobv) in
  [sketchybar-toggle#8](https://github.com/malpern/sketchybar-toggle/issues/8).
- [sketchybar-toggle](https://github.com/malpern/sketchybar-toggle) by
  [@malpern](https://github.com/malpern), which solved this first.
- [SketchyBar](https://github.com/FelixKratz/SketchyBar) by
  [@FelixKratz](https://github.com/FelixKratz).

## License

MIT

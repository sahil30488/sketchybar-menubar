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
  (System Settings > Control Center). It warns at startup if this looks off.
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

### Start it from your SketchyBar config instead

If you would rather not use `brew services`, start it at the end of `sketchybarrc`:

```sh
pkill -x sketchybar-menubar
sketchybar-menubar &
```

Run only one copy, either way. If you used sketchybar-toggle, stop it first.

## Usage

```
sketchybar-menubar [--debug] [--dump-windows] [--version] [--help]
```

| Option | What it does |
|---|---|
| `--debug` | Logs every menu bar event and SketchyBar command to stderr |
| `--dump-windows` | Prints the windows at the top of each display as JSON, then exits |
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
   `sketchybar --bar hidden=on` or `hidden=off`. Before showing the bar on 1301, it
   checks that no other display's menu bar is still visible.
2. **Direct check.** At startup, after wake and after display changes, it also looks at
   the menu bar's window directly, in case a notification was missed. Reading window
   positions needs no permissions.
3. **Safe commands.** Commands run one at a time, in order. A change only counts once
   SketchyBar reports it, because the `sketchybar` command exits with success even
   when SketchyBar is not running.

The notifications come from SkyLight, a **private** macOS framework that SketchyBar
itself also relies on. Apple does not document it, so a macOS update can change it. If
that happens, sketchybar-menubar exits with a clear message and SketchyBar simply stays
visible.

## Compatibility

| macOS | Status |
|---|---|
| 27.3 | Tested: menus, quick and repeated reveals |
| 27.2.1 | Tested: menus, quick and repeated reveals, sleep, restart, logout |
| 27.0 to 27.2 | Likely: Apple's binaries in these versions contain the notification names |
| 26.7, 15.8 | Tested in CI on every push and weekly: with auto-hide on, a scripted pointer reveals and hides the menu bar three times, and the notifications, window check and SketchyBar commands are all checked. Menus are not covered there |
| Older | Unknown; needs macOS 13 or later to run |

Several displays: a menu bar showing on any display hides SketchyBar on all of them.
When one display's menu bar slides away while another's is still showing (with
"Displays have separate Spaces" on), SketchyBar stays hidden until that one goes too.
This is untested with real displays.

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

## Troubleshooting

- **SketchyBar never comes back:** check that auto-hide is on, then run with `--debug`.
- **Nothing happens:** run `sketchybar-menubar --debug` in a terminal and move the
  pointer to the top edge. You should see `notification 1302`, then `notification 1301`
  when you move away.
- **"sketchybar not found":** set `SKETCHYBAR_BIN`.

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

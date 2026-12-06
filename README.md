# MacAdapt

A menu bar app that makes switching windows on macOS work the way people coming from Windows expect, and the way European keyboards make awkward.

Product page, with a demo of the switcher you can try in the browser: https://42forge-be.github.io/macadapt-site/ (source in [42forge-be/macadapt-site](https://github.com/42forge-be/macadapt-site)).

It adds two shortcuts:

| Shortcut | Switches between |
|---|---|
| **⌘ + the key above Tab** | Windows of the app you are in |
| **⌥ + Tab** | All windows of all apps, like Alt+Tab on Windows |

Hold the modifier and tap the key to move through the open windows, let go to switch. **⇧** goes backwards, the **arrow keys** move in any direction, a **click** picks a window directly, and **Esc** cancels. A single quick tap flips to the previous window without showing anything.

The windows are shown as a grid of live pictures, each shaped like its window, or as a plain list. See [Window previews](#window-previews).

## What it fixes

- **The key is found by position, not by character.** macOS's own ⌘+` is tied to a character that sits in a different, often awkward place on ISO and AZERTY keyboards. MacAdapt uses the physical key above Tab on every layout, including third-party ISO keyboards that macOS misidentifies as ANSI.
- **Minimized windows are included.** macOS skips them. MacAdapt lists them, marked "Minimized", and restores the one you pick.
- **Only the window you pick comes forward.** With ⌥+Tab, the chosen app's other windows stay where they were, instead of all jumping to the front.
- **A no-op tells you so.** If the app has only one window, a short note says that, instead of the shortcut silently doing nothing.

## Status

Working prototype, version 0.1.0. Built and tested on macOS 27.2 on Apple silicon only. Not notarized, no installer, no automatic updates.

## Requirements

- macOS 13 or later
- Xcode or the Xcode command line tools (Swift 5.9 or later) to build

## Build and run

```bash
scripts/build-app.sh --run
```

This compiles the package, assembles `build/MacAdapt.app`, signs it and launches it. Without `--run` it only builds.

On first launch a welcome window asks for **Accessibility** access (System Settings → Privacy & Security → Accessibility). MacAdapt needs it to see other apps' windows and bring them forward. The window updates by itself once access is granted.

### Window previews

The grid of window pictures needs a second, optional permission: **Screen Recording** (System Settings → Privacy & Security → Screen & System Audio Recording). Turn it on from the welcome window or with **Show Window Previews** in the menu, then quit and reopen MacAdapt, which macOS requires before the permission applies.

Without it, MacAdapt works the same and shows a list of titles instead. Pictures are taken on the Mac when the switcher opens, held in memory only for the windows listed, and never saved or sent anywhere. macOS may remind you from time to time that MacAdapt can record the screen.

### Signing

macOS ties the Accessibility and Screen Recording grants to the app's code signature. The build script signs with the first code-signing certificate in your keychain, so the grants survive rebuilds. With no certificate it signs ad hoc, and you have to grant access again after every build. Set `SIGN_IDENTITY` to choose a specific certificate.

## Settings

All in the menu bar icon's menu:

- Which physical key ⌘ pairs with: the key above Tab, or the extra key next to left Shift on ISO keyboards
- ⌥+Tab on or off
- Show window previews
- Include minimized windows
- Launch at login

## Tests

Two scripts drive the running app with simulated keypresses and report PASS or FAIL per step. Each opens throwaway windows and takes keyboard focus for a few seconds. MacAdapt must be running, and the terminal you run them from needs Accessibility access too.

```bash
swift scripts/e2e-test.swift
```

```bash
swift scripts/e2e-all-windows.swift
```

The first covers ⌘ + key above Tab within one app, including a minimized window. The second starts a second app and covers ⌥+Tab across apps.

## Troubleshooting

Print what MacAdapt sees (permission, keyboard type, key codes, windows of the app in front):

```bash
build/MacAdapt.app/Contents/MacOS/MacAdapt --diagnose
```

Show its log for the last five minutes. It records key codes and window counts, and the name of the app in front, never window titles:

```bash
/usr/bin/log show --last 5m --predicate 'subsystem == "com.macadapt.app"'
```

## How it works

- **`HotkeyTap`** installs a system-wide event tap and matches the shortcuts by key code, reading the keyboard type from each event so a laptop keyboard and an external one can differ.
- **`WindowCycler`** reads windows through the Accessibility API on a background queue, keeps a stable list for as long as the modifier is held, and focuses the selection on release.
- **`SwitcherOverlay`** draws the grid or the list in a non-activating panel, so the app you are in keeps focus until you let go.
- **`GridLayout`** sizes the cards: every picture has the same height and its window's own proportions, rows are evened out, and the picture height shrinks until everything fits on screen.
- **`Thumbnails`** takes the window pictures in the background and keeps small copies for the windows currently listed.
- **`PrivateAPI`** wraps the undocumented calls used to map Accessibility windows to on-screen windows, to raise a single window of another app, and to picture one window even while it is minimized. They are looked up at runtime; if one is missing, MacAdapt falls back to a normal app switch or to the list.

## Known limits

- Windows on other Spaces and in full screen are not listed.
- Tabs merged into one window count as one window.
- Window previews have only been tested with MacAdapt started from a terminal that has Screen Recording access, not yet with the permission granted to MacAdapt itself.
- It depends on undocumented macOS calls and on Accessibility access, so it cannot be distributed through the Mac App Store.
- Not yet tested: windows of hidden apps, and restoring a minimized window that belongs to another app.

## Licence

Proprietary. Copyright © 2026 42forge, all rights reserved. See [LICENSE](LICENSE).

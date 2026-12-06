# MacAdapt

A menu bar app that makes switching windows on macOS work the way people coming from Windows expect, and the way European keyboards make awkward.

It adds two shortcuts:

| Shortcut | Switches between |
|---|---|
| **⌘ + the key above Tab** | Windows of the app you are in |
| **⌥ + Tab** | All windows of all apps, like Alt+Tab on Windows |

Hold the modifier and tap the key to move through a list, let go to switch. **⇧** goes backwards, **Esc** cancels. A single quick tap flips to the previous window without showing the list.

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

### Signing

macOS ties the Accessibility grant to the app's code signature. The build script signs with the first code-signing certificate in your keychain, so the grant survives rebuilds. With no certificate it signs ad hoc, and you have to grant access again after every build. Set `SIGN_IDENTITY` to choose a specific certificate.

## Settings

All in the menu bar icon's menu:

- Which physical key ⌘ pairs with: the key above Tab, or the extra key next to left Shift on ISO keyboards
- ⌥+Tab on or off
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
- **`SwitcherOverlay`** draws the list in a non-activating panel.
- **`PrivateAPI`** wraps the undocumented calls used to map Accessibility windows to on-screen windows and to raise a single window of another app. They are looked up at runtime; if one is missing, MacAdapt falls back to a normal app switch.

## Known limits

- Windows on other Spaces and in full screen are not listed.
- The list is keyboard-only; clicking a row does nothing.
- It depends on undocumented macOS calls and on Accessibility access, so it cannot be distributed through the Mac App Store.
- Not yet tested: windows of hidden apps, and restoring a minimized window that belongs to another app.

## Licence

Proprietary. Copyright © 2026 42forge, all rights reserved. See [LICENSE](LICENSE).

// End-to-end check of the running MacAdapt app. Opens three throwaway windows
// (one minimized), sends the shortcut as simulated keypresses, and reports
// PASS/FAIL per step. MacAdapt must be running with Accessibility access, and
// so must the terminal you run this from. Takes focus for about eight seconds.
//
//   swift scripts/e2e-test.swift [overlay-screenshot.png]

import AppKit
import ApplicationServices
import Carbon.HIToolbox

let app = NSApplication.shared
app.setActivationPolicy(.regular)

func makeWindow(_ title: String, _ x: CGFloat) -> NSWindow {
    let w = NSWindow(contentRect: NSRect(x: x, y: 300, width: 320, height: 200),
                     styleMask: [.titled, .miniaturizable, .closable], backing: .buffered, defer: false)
    w.title = title
    w.isReleasedWhenClosed = false
    w.makeKeyAndOrderFront(nil)
    return w
}
let a = makeWindow("A", 200), b = makeWindow("B", 260), c = makeWindow("C", 320)

let src = CGEventSource(stateID: .hidSystemState)
func key(_ code: CGKeyCode, down: Bool, flags: CGEventFlags) {
    let e = CGEvent(keyboardEventSource: src, virtualKey: code, keyDown: down)!
    e.flags = flags
    e.post(tap: .cghidEventTap)
}
func cmd(down: Bool) { key(55, down: down, flags: down ? .maskCommand : []) }

// Key above Tab: 10 on a keyboard macOS treats as ISO, 50 otherwise.
let probe = CGEvent(keyboardEventSource: src, virtualKey: 0, keyDown: true)!
let kbdType = probe.getIntegerValueField(.keyboardEventKeyboardType)
let isISO = Int(KBGetLayoutType(Int16(truncatingIfNeeded: kbdType))) == kKeyboardISO
let aboveTab: CGKeyCode = isISO ? 10 : 50
print("simulated keyboard type \(kbdType) (\(isISO ? "ISO" : "ANSI")), pressing keyCode \(aboveTab)")

func hotkey(shift: Bool = false) {
    let f: CGEventFlags = shift ? [.maskCommand, .maskShift] : .maskCommand
    key(aboveTab, down: true, flags: f); key(aboveTab, down: false, flags: f)
}
func escape() { key(53, down: true, flags: .maskCommand); key(53, down: false, flags: .maskCommand) }

/// Window number of MacAdapt's switcher list, if it is on screen.
func overlayWindow() -> Int? {
    let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
    for w in list where (w[kCGWindowOwnerName as String] as? String) == "MacAdapt" {
        let bounds = w[kCGWindowBounds as String] as? [String: Any] ?? [:]
        if (w[kCGWindowLayer as String] as? Int ?? 0) > 0, (bounds["Width"] as? Double ?? 0) >= 400 {
            return w[kCGWindowNumber as String] as? Int
        }
    }
    return nil
}

var failures = 0
func check(_ label: String, main expect: String, cMinimized: Bool, overlay: Bool) {
    let main = app.mainWindow?.title ?? "none"
    let shown = overlayWindow() != nil
    let ok = main == expect && c.isMiniaturized == cMinimized && shown == overlay
    if !ok { failures += 1 }
    print("\(ok ? "PASS" : "FAIL")  \(label): front=\(main) (want \(expect)), C minimized=\(c.isMiniaturized) (want \(cMinimized)), list shown=\(shown) (want \(overlay))")
}

var t = 0.0
func at(_ delay: Double, _ block: @escaping () -> Void) {
    t += delay
    DispatchQueue.main.asyncAfter(deadline: .now() + t, execute: block)
}

at(0.3) { app.activate(ignoringOtherApps: true); b.makeKeyAndOrderFront(nil) }
at(0.5) { c.miniaturize(nil) }
at(1.2) {
    b.makeKeyAndOrderFront(nil)
    print("test app frontmost: \(NSWorkspace.shared.frontmostApplication?.processIdentifier == getpid())")
    check("start", main: "B", cMinimized: true, overlay: false)
    cmd(down: true); hotkey()
}
// Windows front-to-back: B, A, C(minimized)
at(0.1) { check("quick tap, ⌘ still down: nothing moved, no list yet", main: "B", cMinimized: true, overlay: false); cmd(down: false) }
at(0.5) { check("quick tap released -> previous window", main: "A", cMinimized: true, overlay: false); cmd(down: true); hotkey() }
at(0.15) { hotkey() }
// Now A, B, C -> two presses select C
at(0.4) {
    check("two presses held: list shown, nothing moved", main: "A", cMinimized: true, overlay: true)
    if CommandLine.arguments.count > 1, let id = overlayWindow() {
        let shot = Process()
        shot.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        shot.arguments = ["-x", "-l", "\(id)", CommandLine.arguments[1]]
        try? shot.run(); shot.waitUntilExit()
    }
    cmd(down: false)
}
at(1.1) { check("released -> minimized window restored, list gone", main: "C", cMinimized: false, overlay: false); cmd(down: true); hotkey() }
// Now C, A, B
at(0.3) { escape() }
at(0.2) { cmd(down: false) }
at(0.4) { check("press then Esc -> nothing changes", main: "C", cMinimized: false, overlay: false); cmd(down: true); hotkey() }
at(0.15) { hotkey(shift: true) }
at(0.3) { cmd(down: false) }
at(0.4) { check("forward then ⇧ back to start -> nothing changes", main: "C", cMinimized: false, overlay: false); cmd(down: true); hotkey(shift: true) }
at(0.1) { cmd(down: false) }
at(0.5) { check("⇧ tap -> last window in the list", main: "B", cMinimized: false, overlay: false) }
at(0.2) { print(failures == 0 ? "ALL PASSED" : "\(failures) FAILED"); exit(failures == 0 ? 0 : 1) }
app.run()

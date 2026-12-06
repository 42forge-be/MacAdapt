// End-to-end check of ⌥+Tab (all windows of all apps) against the running
// MacAdapt app. Starts a second throwaway app so there are windows from two
// different processes, then sends simulated keypresses and reports PASS/FAIL.
// MacAdapt must be running with Accessibility access, and so must the terminal
// you run this from. Takes focus for about twelve seconds.
//
//   swift scripts/e2e-all-windows.swift [overlay-screenshot.png]

import AppKit
import ApplicationServices

let app = NSApplication.shared
app.setActivationPolicy(.regular)

func makeWindow(_ title: String, _ x: CGFloat, _ y: CGFloat = 300) -> NSWindow {
    let w = NSWindow(contentRect: NSRect(x: x, y: y, width: 320, height: 200),
                     styleMask: [.titled, .miniaturizable, .closable], backing: .buffered, defer: false)
    w.title = title
    w.isReleasedWhenClosed = false
    w.makeKeyAndOrderFront(nil)
    return w
}

// Helper mode: a second app with one window that just sits there.
if CommandLine.arguments.contains("--helper") {
    let h = makeWindow("MacAdapt test helper", 420, 360)
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { app.activate(ignoringOtherApps: true); h.makeKeyAndOrderFront(nil) }
    DispatchQueue.main.asyncAfter(deadline: .now() + 20) { exit(0) }
    app.run()
}

let helper = Process()
helper.executableURL = URL(fileURLWithPath: "/usr/bin/swift")
helper.arguments = [#filePath, "--helper"]
try helper.run()
defer { helper.terminate() }

let a = makeWindow("A", 200), b = makeWindow("B", 260)

let src = CGEventSource(stateID: .hidSystemState)
func key(_ code: CGKeyCode, down: Bool, flags: CGEventFlags) {
    let e = CGEvent(keyboardEventSource: src, virtualKey: code, keyDown: down)!
    e.flags = flags
    e.post(tap: .cghidEventTap)
}
func option(down: Bool) { key(58, down: down, flags: down ? .maskAlternate : []) }
func tab() { key(48, down: true, flags: .maskAlternate); key(48, down: false, flags: .maskAlternate) }
func escape() { key(53, down: true, flags: .maskAlternate); key(53, down: false, flags: .maskAlternate) }

func onScreen() -> [[String: Any]] {
    CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
}
func overlayWindow() -> Int? {
    for w in onScreen() where (w[kCGWindowOwnerName as String] as? String) == "MacAdapt" {
        let bounds = w[kCGWindowBounds as String] as? [String: Any] ?? [:]
        if (w[kCGWindowLayer as String] as? Int ?? 0) > 0, (bounds["Width"] as? Double ?? 0) >= 400 {
            return w[kCGWindowNumber as String] as? Int
        }
    }
    return nil
}
var helperWindow: Int?
func findHelperWindow() -> Int? {
    for w in onScreen() where (w[kCGWindowOwnerPID as String] as? Int).map({ Int32($0) }) == helper.processIdentifier
        && (w[kCGWindowLayer as String] as? Int) == 0 {
        return w[kCGWindowNumber as String] as? Int
    }
    return nil
}
/// Names of our three test windows, front to back, as the window server stacks them.
func stacking() -> String {
    var names: [String] = []
    for w in onScreen() where (w[kCGWindowLayer as String] as? Int) == 0 {
        guard let id = w[kCGWindowNumber as String] as? Int else { continue }
        if id == a.windowNumber { names.append("A") }
        if id == b.windowNumber { names.append("B") }
        if id == helperWindow { names.append("H") }
    }
    return names.joined(separator: ">")
}
func frontApp() -> String {
    let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier
    return pid == getpid() ? "test" : (pid == helper.processIdentifier ? "helper" : "other")
}

var failures = 0
func check(_ label: String, front: String, stack: String, overlay: Bool = false) {
    let gotFront = frontApp(), gotStack = stacking(), shown = overlayWindow() != nil
    let ok = gotFront == front && gotStack == stack && shown == overlay
    if !ok { failures += 1 }
    print("\(ok ? "PASS" : "FAIL")  \(label): front app=\(gotFront) (want \(front)), stacking=\(gotStack) (want \(stack)), list shown=\(shown) (want \(overlay))")
}

var t = 0.0
func at(_ delay: Double, _ block: @escaping () -> Void) {
    t += delay
    DispatchQueue.main.asyncAfter(deadline: .now() + t, execute: block)
}

// Give the helper time to compile, launch and come to the front.
at(5.0) {
    helperWindow = findHelperWindow()
    guard helperWindow != nil else { print("FAIL  helper app did not start"); exit(1) }
    app.activate(ignoringOtherApps: true); a.makeKeyAndOrderFront(nil); b.makeKeyAndOrderFront(nil)
}
at(0.8) { check("start", front: "test", stack: "B>A>H"); option(down: true); tab() }
at(0.1) { option(down: false) }
at(0.7) { check("quick ⌥Tab -> previous window (same app)", front: "test", stack: "A>B>H"); option(down: true); tab() }
at(0.15) { tab() }
at(0.4) {
    check("two presses held: list shown, nothing moved", front: "test", stack: "A>B>H", overlay: true)
    if CommandLine.arguments.count > 1, let id = overlayWindow() {
        let shot = Process()
        shot.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        shot.arguments = ["-x", "-l", "\(id)", CommandLine.arguments[1]]
        try? shot.run(); shot.waitUntilExit()
    }
    option(down: false)
}
at(0.9) { check("released -> other app's window comes forward", front: "helper", stack: "H>A>B"); option(down: true); tab() }
at(0.15) { tab() }
at(0.3) { option(down: false) }
at(0.9) { check("back to B: only B is raised, A stays behind the helper", front: "test", stack: "B>H>A"); option(down: true); tab() }
at(0.3) { escape() }
at(0.2) { option(down: false) }
at(0.6) { check("press then Esc -> nothing changes", front: "test", stack: "B>H>A") }
at(0.2) { print(failures == 0 ? "ALL PASSED" : "\(failures) FAILED"); helper.terminate(); exit(failures == 0 ? 0 : 1) }
app.run()

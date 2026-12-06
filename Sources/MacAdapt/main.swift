import AppKit
import ApplicationServices

// `MacAdapt --diagnose` prints what the app can see and exits. Handy for
// checking permission and window detection without touching the keyboard.
if CommandLine.arguments.contains("--diagnose") {
    let type = PhysicalKey.currentKeyboardType
    print("Accessibility trusted: \(AXIsProcessTrusted())")
    print("Keyboard: type \(type), \(PhysicalKey.isISO(keyboardType: type) ? "ISO" : "ANSI/JIS")")
    for choice in HotkeyChoice.allCases {
        let code = PhysicalKey.keyCode(for: choice, keyboardType: type)
        let label = PhysicalKey.label(for: code, keyboardType: type) ?? "?"
        print("  \(choice.title): keyCode \(code), prints \"\(label)\"")
    }
    if let front = NSWorkspace.shared.frontmostApplication {
        let app = AXUIElementCreateApplication(front.processIdentifier)
        let windows = WindowCycler.cyclableWindows(of: app, includeMinimized: true)
        print("Frontmost app: \(front.localizedName ?? "?") with \(windows.count) cyclable window(s)")
        for (index, window) in windows.enumerated() {
            let title = WindowCycler.string(window, kAXTitleAttribute) ?? "(untitled)"
            let tag = WindowCycler.isMinimized(window) ? " [minimized]" : ""
            print("  \(index): \(title)\(tag)")
        }
    }
    exit(0)
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()

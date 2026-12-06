import CoreGraphics
import Foundation
import os

let log = Logger(subsystem: "com.macadapt.app", category: "cycle")

/// What a shortcut switches between.
enum SwitchScope {
    /// ⌘ + key above Tab: windows of the app in front.
    case currentApp
    /// ⌥ + Tab: every window of every app, like Alt+Tab on Windows.
    case allApps
}

/// System-wide event tap that catches the shortcuts before the frontmost app
/// sees them. Requires Accessibility permission.
final class HotkeyTap {
    /// Called on the main thread for each press. `backwards` is true with ⇧ held.
    var onCycle: ((_ scope: SwitchScope, _ backwards: Bool) -> Void)?
    /// Called on the main thread when the modifier is released after one or more presses.
    var onRelease: (() -> Void)?
    /// Called on the main thread when Escape is pressed while the modifier is still held.
    var onCancel: (() -> Void)?
    /// Called on the main thread for an arrow key while the modifier is still held.
    var onMove: ((SwitcherMove) -> Void)?

    private var port: CFMachPort?
    private var source: CFRunLoopSource?
    /// The shortcut currently in progress (its modifier is still held).
    private var cycling: SwitchScope?

    var isRunning: Bool { port != nil }

    /// Returns false if the tap could not be created (permission missing).
    @discardableResult
    func start() -> Bool {
        if port != nil { return true }

        let mask = CGEventMask(1 << CGEventType.keyDown.rawValue)
            | CGEventMask(1 << CGEventType.flagsChanged.rawValue)

        guard let port = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: hotkeyTapCallback,
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else { return false }

        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, port, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: port, enable: true)

        self.port = port
        self.source = source
        return true
    }

    func stop() {
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        if let port {
            CGEvent.tapEnable(tap: port, enable: false)
            CFMachPortInvalidate(port)
        }
        source = nil
        port = nil
        cycling = nil
    }

    private static let arrows: [CGKeyCode: SwitcherMove] = [123: .left, 124: .right, 125: .down, 126: .up]

    /// Returns true when the event was ours and must not reach the app.
    fileprivate func handle(type: CGEventType, event: CGEvent) -> Bool {
        switch type {
        case .tapDisabledByTimeout, .tapDisabledByUserInput:
            // macOS switches a tap off if a callback is slow; turn it back on.
            if let port { CGEvent.tapEnable(tap: port, enable: true) }
            return false

        case .flagsChanged:
            guard let scope = cycling else { return false }
            let held: CGEventFlags = scope == .currentApp ? .maskCommand : .maskAlternate
            if !event.flags.contains(held) {
                cycling = nil
                log.notice("modifier released, flags=\(event.flags.rawValue, format: .hex)")
                onRelease?()
            }
            return false

        case .keyDown:
            let pressed = CGKeyCode(event.getIntegerValueField(.keyboardEventKeycode))
            if cycling != nil, pressed == 53 { // Escape: back out without switching
                cycling = nil
                log.notice("cancelled with escape")
                onCancel?()
                return true
            }

            if cycling != nil, let move = Self.arrows[pressed] {
                DispatchQueue.main.async { [weak self] in self?.onMove?(move) }
                return true
            }

            let flags = event.flags
            guard !flags.contains(.maskControl) else { return false }
            let command = flags.contains(.maskCommand)
            let option = flags.contains(.maskAlternate)

            let scope: SwitchScope
            if command, !option, cycling != .allApps {
                // Physical position, so read the type of the keyboard that sent it.
                let keyboardType = Int(event.getIntegerValueField(.keyboardEventKeyboardType))
                guard pressed == PhysicalKey.keyCode(for: Settings.hotkey, keyboardType: keyboardType)
                else { return false }
                scope = .currentApp
            } else if option, !command, cycling != .currentApp, Settings.allWindowsEnabled {
                guard pressed == 48 else { return false } // Tab: same key code on every layout
                scope = .allApps
            } else {
                return false
            }

            cycling = scope
            let backwards = flags.contains(.maskShift)
            log.notice("hotkey scope=\(scope == .allApps ? "all" : "app", privacy: .public) keyCode=\(pressed) backwards=\(backwards)")
            // Do the Accessibility work after returning, so a slow target app
            // can never stall the tap (which would get it disabled).
            DispatchQueue.main.async { [weak self] in self?.onCycle?(scope, backwards) }
            return true

        default:
            return false
        }
    }
}

private func hotkeyTapCallback(
    proxy: CGEventTapProxy,
    type: CGEventType,
    event: CGEvent,
    userInfo: UnsafeMutableRawPointer?
) -> Unmanaged<CGEvent>? {
    guard let userInfo else { return Unmanaged.passUnretained(event) }
    let tap = Unmanaged<HotkeyTap>.fromOpaque(userInfo).takeUnretainedValue()
    return tap.handle(type: type, event: event) ? nil : Unmanaged.passUnretained(event)
}

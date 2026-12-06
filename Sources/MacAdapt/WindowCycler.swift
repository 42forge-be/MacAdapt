import AppKit
import ApplicationServices

/// One row in the switcher list.
struct SwitcherItem: Identifiable, Equatable {
    let id: Int
    let title: String
    let minimized: Bool
    /// Small trailing label: "Minimized" or "Hidden".
    let tag: String?
    let pid: pid_t
    /// Name of the owning app.
    let appName: String
    /// Window-server ID, used to fetch a preview picture. Nil if unknown.
    let windowID: CGWindowID?
    /// Width divided by height of the window, for a card of matching shape.
    let aspect: CGFloat
}

/// What the overlay needs to draw after a press.
struct SwitcherSnapshot {
    let scope: SwitchScope
    let heading: String
    /// App whose icon goes in the heading; nil when the list spans all apps.
    let headingPid: pid_t?
    let items: [SwitcherItem]
    let selected: Int
    /// How many presses this session has seen. The overlay uses it to stay
    /// out of the way on a single quick tap.
    let presses: Int
}

/// A running app, captured on the main thread for use on the cycler queue.
struct AppInfo {
    let pid: pid_t
    let name: String
    let hidden: Bool

    init(_ app: NSRunningApplication) {
        pid = app.processIdentifier
        name = app.localizedName ?? "App"
        hidden = app.isHidden
    }
}

/// Picks among windows, minimized ones included: either those of the app in
/// front, or every window of every app.
///
/// A "session" lasts for as long as the shortcut's modifier stays down. The
/// window order is captured on the first press and each press only moves a
/// selection through that list; nothing on screen changes until the modifier
/// is released, at which point the selected window comes to the front. Because
/// the list is front-to-back, a single quick tap always flips between the two
/// most recently used windows, like Alt+Tab.
final class WindowCycler {
    private struct Entry {
        let window: AXUIElement
        let app: AXUIElement
        let info: AppInfo
        let windowID: CGWindowID?
        let title: String
        let minimized: Bool
        let size: CGSize?
    }

    private struct Session {
        let scope: SwitchScope
        let front: AppInfo
        let entries: [Entry]
        let items: [SwitcherItem]
        /// Position of the window in front when the session began; -1 if none.
        let start: Int
        var index: Int
        var presses = 0
    }

    private var session: Session?

    /// All Accessibility calls run here, in order, off the main thread.
    /// Restoring a minimized window blocks for the length of the Dock
    /// animation (~0.6 s); on the main thread that would stall the event tap
    /// and with it every keystroke on the system.
    private let queue = DispatchQueue(label: "com.macadapt.cycler", qos: .userInteractive)

    /// Called on the main thread after each press that moved the selection.
    var onUpdate: ((SwitcherSnapshot) -> Void)?
    /// Called on the main thread when a session ends, committed or not.
    var onEnd: (() -> Void)?
    /// Called on the main thread when a press had nothing to switch to.
    var onNothingToCycle: ((_ message: String) -> Void)?

    // MARK: - Entry points (call on the main thread)

    func step(scope: SwitchScope, backwards: Bool, includeMinimized: Bool) {
        guard let frontApp = NSWorkspace.shared.frontmostApplication else { return }
        let front = AppInfo(frontApp)
        let apps: [AppInfo] = scope == .allApps
            ? NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular }.map(AppInfo.init)
            : []
        queue.async { [weak self] in
            self?.performStep(scope: scope, front: front, apps: apps, backwards: backwards, includeMinimized: includeMinimized)
        }
    }

    /// Talks to every running app once, so the first real shortcut press
    /// doesn't pay for setting up two dozen Accessibility connections.
    func prewarm() {
        let apps = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular }.map(AppInfo.init)
        queue.async { _ = Self.entriesAcrossApps(apps, includeMinimized: true) }
    }

    /// Arrow keys: jump the selection straight to a position in the list.
    func select(_ index: Int) {
        queue.async { [weak self] in self?.performSelect(index) }
    }

    /// Mouse click on a window in the list: select it and switch right away.
    func choose(_ index: Int) {
        queue.async { [weak self] in
            self?.performSelect(index)
            self?.finish(commit: true)
        }
    }

    /// Modifier released: bring the selected window forward.
    func commit() {
        queue.async { [weak self] in self?.finish(commit: true) }
    }

    /// Escape: leave everything as it was.
    func cancel() {
        queue.async { [weak self] in self?.finish(commit: false) }
    }

    // MARK: - Work (cycler queue)

    private func performStep(scope: SwitchScope, front: AppInfo, apps: [AppInfo], backwards: Bool, includeMinimized: Bool) {
        let reusable = session.map { $0.scope == scope && (scope == .allApps || $0.front.pid == front.pid) } ?? false
        if !reusable {
            session = makeSession(scope: scope, front: front, apps: apps, includeMinimized: includeMinimized)
            log.notice("front app: \(front.name, privacy: .public)")
        }
        guard var current = session, !current.entries.isEmpty else {
            session = nil
            report(scope == .currentApp ? "\(front.name) has no windows" : "No windows open")
            return
        }

        let count = current.entries.count
        if count == 1 {
            // Nothing to choose between. Still bring the lone window up if it
            // isn't already the one in front (minimized, or the front app has none).
            session = nil
            let only = current.entries[0]
            if only.minimized || current.start != 0 {
                focus(only, front: front)
            } else {
                report(scope == .currentApp ? "\(front.name) has only one window" : "Only one window open")
            }
            return
        }

        if current.index < 0 {
            current.index = backwards ? count - 1 : 0
        } else {
            current.index = (current.index + (backwards ? -1 : 1) + count) % count
        }
        current.presses += 1
        session = current
        publish(current)
    }

    private func performSelect(_ index: Int) {
        guard var current = session, current.entries.indices.contains(index) else { return }
        current.index = index
        // Counts as a deliberate move, so the list shows without waiting.
        current.presses = max(current.presses + 1, 2)
        session = current
        publish(current)
    }

    private func publish(_ current: Session) {
        let snapshot = SwitcherSnapshot(
            scope: current.scope,
            heading: current.scope == .currentApp ? current.front.name : "All Windows",
            headingPid: current.scope == .currentApp ? current.front.pid : nil,
            items: current.items,
            selected: current.index,
            presses: current.presses
        )
        DispatchQueue.main.async { [weak self] in self?.onUpdate?(snapshot) }
    }

    private func finish(commit: Bool) {
        let ended = session
        session = nil
        // Take the list off screen before the window moves, not after.
        DispatchQueue.main.async { [weak self] in self?.onEnd?() }

        guard commit, let ended, ended.index >= 0, ended.index != ended.start else { return }
        focus(ended.entries[ended.index], front: ended.front)
        log.notice("focused window \(ended.index) of \(ended.entries.count)")
    }

    private func report(_ message: String) {
        DispatchQueue.main.async { [weak self] in self?.onNothingToCycle?(message) }
    }

    // MARK: - Snapshot

    private func makeSession(scope: SwitchScope, front: AppInfo, apps: [AppInfo], includeMinimized: Bool) -> Session {
        let began = DispatchTime.now()
        let entries: [Entry]
        switch scope {
        case .currentApp:
            entries = Self.entries(for: front, includeMinimized: includeMinimized, timeout: 0.3)
        case .allApps:
            entries = Self.entriesAcrossApps(apps, includeMinimized: includeMinimized)
        }

        let frontApp = AXUIElementCreateApplication(front.pid)
        AXUIElementSetMessagingTimeout(frontApp, 0.3)
        let main = Self.element(frontApp, kAXMainWindowAttribute) ?? Self.element(frontApp, kAXFocusedWindowAttribute)
        let index = main.flatMap { main in entries.firstIndex { CFEqual($0.window, main) } } ?? -1

        let items = entries.enumerated().map { offset, entry in
            SwitcherItem(
                id: offset,
                title: entry.title.isEmpty ? (scope == .allApps ? entry.info.name : "Untitled") : entry.title,
                minimized: entry.minimized,
                tag: entry.minimized ? "Minimized" : (entry.info.hidden ? "Hidden" : nil),
                pid: entry.info.pid,
                appName: entry.info.name,
                windowID: entry.windowID,
                aspect: entry.size.map { $0.height > 0 ? $0.width / $0.height : 1.5 } ?? 1.5
            )
        }

        let millis = (DispatchTime.now().uptimeNanoseconds - began.uptimeNanoseconds) / 1_000_000
        log.notice("new session: \(entries.count) windows, front index \(index), built in \(millis) ms")
        return Session(scope: scope, front: front, entries: entries, items: items, start: index, index: index)
    }

    /// One app's windows, front-to-back.
    private static func entries(for info: AppInfo, includeMinimized: Bool, timeout: Float) -> [Entry] {
        let app = AXUIElementCreateApplication(info.pid)
        // Never let an unresponsive app hang us.
        AXUIElementSetMessagingTimeout(app, timeout)
        return cyclableWindows(of: app, includeMinimized: includeMinimized).map { window in
            Entry(
                window: window,
                app: app,
                info: info,
                windowID: PrivateAPI.windowID(of: window),
                title: string(window, kAXTitleAttribute)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "",
                minimized: isMinimized(window),
                size: size(of: window)
            )
        }
    }

    /// Every app's windows in one list: what is on screen first, in true
    /// front-to-back order, then minimized and hidden windows.
    private static func entriesAcrossApps(_ apps: [AppInfo], includeMinimized: Bool) -> [Entry] {
        // Ask all apps at once; one slow app shouldn't hold up the rest.
        var perApp = [[Entry]](repeating: [], count: apps.count)
        let lock = NSLock()
        DispatchQueue.concurrentPerform(iterations: apps.count) { index in
            let found = entries(for: apps[index], includeMinimized: includeMinimized, timeout: 0.2)
            lock.lock()
            perApp[index] = found
            lock.unlock()
        }
        let all = perApp.flatMap { $0 }

        // The window server knows the real stacking order across apps.
        let onScreen = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
            as? [[String: Any]] ?? []
        var rank: [CGWindowID: Int] = [:]
        for (position, window) in onScreen.enumerated() where (window[kCGWindowLayer as String] as? Int) == 0 {
            if let id = window[kCGWindowNumber as String] as? Int { rank[CGWindowID(id)] = position }
        }

        var visible: [(Int, Entry)] = []
        var rest: [Entry] = []
        for entry in all {
            if !entry.minimized, !entry.info.hidden, let id = entry.windowID, let position = rank[id] {
                visible.append((position, entry))
            } else {
                rest.append(entry)
            }
        }
        visible.sort { $0.0 < $1.0 }
        return visible.map { $0.1 } + rest
    }

    /// Real document/dialog windows in front-to-back order. Filters out
    /// palettes, popovers and other helper windows apps expose over AX.
    static func cyclableWindows(of app: AXUIElement, includeMinimized: Bool) -> [AXUIElement] {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, kAXWindowsAttribute as CFString, &value) == .success,
              let all = value as? [AXUIElement]
        else { return [] }

        let wanted: Set<String> = [kAXStandardWindowSubrole as String, kAXDialogSubrole as String]
        var windows = all.filter { window in
            guard let subrole = string(window, kAXSubroleAttribute) else { return false }
            return wanted.contains(subrole)
        }
        // Some apps don't report subroles at all; better to cycle everything than nothing.
        if windows.isEmpty { windows = all }
        if !includeMinimized { windows.removeAll(where: isMinimized) }
        return windows
    }

    // MARK: - Focus

    private func focus(_ entry: Entry, front: AppInfo) {
        if entry.info.hidden {
            NSRunningApplication(processIdentifier: entry.info.pid)?.unhide()
        }
        if Self.isMinimized(entry.window) { Self.setMinimized(entry.window, false) }

        if entry.info.pid == front.pid, !entry.info.hidden {
            // Same app: it is already active, so raising the window is enough.
            Self.raise(entry)
            return
        }

        // Another app: activate it with only this window coming forward.
        let activated = entry.windowID.map { PrivateAPI.bringToFront(pid: entry.info.pid, windowID: $0) } ?? false
        Self.raise(entry)
        if !activated {
            // Public fallback. Works, but macOS may bring the app's other windows along.
            AXUIElementSetAttributeValue(entry.app, kAXFrontmostAttribute as CFString, kCFBooleanTrue)
            NSRunningApplication(processIdentifier: entry.info.pid)?.activate(options: [])
            log.notice("single-window activation unavailable, used fallback")
        }
    }

    private static func raise(_ entry: Entry) {
        AXUIElementPerformAction(entry.window, kAXRaiseAction as CFString)
        AXUIElementSetAttributeValue(entry.window, kAXMainAttribute as CFString, kCFBooleanTrue)
        AXUIElementSetAttributeValue(entry.app, kAXFocusedWindowAttribute as CFString, entry.window)
    }

    // MARK: - Accessibility helpers

    static func isMinimized(_ window: AXUIElement) -> Bool {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(window, kAXMinimizedAttribute as CFString, &value) == .success
        else { return false }
        return (value as? Bool) ?? false
    }

    private static func setMinimized(_ window: AXUIElement, _ minimized: Bool) {
        let flag: CFBoolean = minimized ? kCFBooleanTrue : kCFBooleanFalse
        AXUIElementSetAttributeValue(window, kAXMinimizedAttribute as CFString, flag)
    }

    private static func size(of window: AXUIElement) -> CGSize? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(window, kAXSizeAttribute as CFString, &value) == .success,
              let value, CFGetTypeID(value) == AXValueGetTypeID()
        else { return nil }
        var size = CGSize.zero
        return AXValueGetValue(value as! AXValue, .cgSize, &size) ? size : nil
    }

    static func string(_ element: AXUIElement, _ attribute: String) -> String? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success
        else { return nil }
        return value as? String
    }

    private static func element(_ parent: AXUIElement, _ attribute: String) -> AXUIElement? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(parent, attribute as CFString, &value) == .success,
              let value, CFGetTypeID(value) == AXUIElementGetTypeID()
        else { return nil }
        return (value as! AXUIElement)
    }
}

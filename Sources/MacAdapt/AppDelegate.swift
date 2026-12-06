import AppKit
import ApplicationServices
import ServiceManagement
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let state = AppState()
    private let cycler = WindowCycler()
    private let tap = HotkeyTap()
    private let hud = Hud()
    private let overlay = SwitcherOverlay()

    private var statusItem: NSStatusItem?
    private var onboardingWindow: NSWindow?
    private var trustTimer: Timer?

    // MARK: - Lifecycle

    func applicationDidFinishLaunching(_ notification: Notification) {
        setUpStatusItem()

        tap.onCycle = { [weak self] scope, backwards in
            self?.cycler.step(scope: scope, backwards: backwards, includeMinimized: Settings.includeMinimized)
        }
        tap.onRelease = { [weak self] in
            self?.cycler.commit()
        }
        tap.onCancel = { [weak self] in
            self?.cycler.cancel()
        }
        tap.onMove = { [weak self] move in
            guard let self, let index = self.overlay.target(for: move) else { return }
            self.cycler.select(index)
        }
        overlay.onPick = { [weak self] index in
            self?.cycler.choose(index)
        }
        cycler.onUpdate = { [weak self] snapshot in
            self?.overlay.update(snapshot)
        }
        cycler.onEnd = { [weak self] in
            self?.overlay.hide()
        }
        cycler.onNothingToCycle = { [weak self] message in
            self?.hud.show(message)
        }

        refreshShortcutLabel()
        refreshTrust()

        // Pay first-use costs now rather than on the first shortcut press.
        IconCache.shared.start()
        DispatchQueue.main.async { [weak self] in self?.overlay.prewarm() }

        // Accessibility has no change notification we can rely on, so poll.
        // This is also what lets the welcome window flip to "ready" by itself.
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in self?.refreshTrust() }
        RunLoop.main.add(timer, forMode: .common)
        trustTimer = timer

        if !state.trusted { showOnboarding() }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    // MARK: - Permission

    private func refreshTrust() {
        let trusted = AXIsProcessTrusted()
        if trusted != state.trusted { state.trusted = trusted }
        let previews = Thumbnails.hasAccess
        if previews != state.previewsPermitted { state.previewsPermitted = previews }

        if trusted {
            if !tap.isRunning, tap.start() { cycler.prewarm() }
        } else if tap.isRunning {
            // A live tap without permission can make the keyboard sluggish.
            tap.stop()
        }
        updateStatusIcon()
    }

    private func requestAccessibility() {
        // Registers the app in the Accessibility list (and shows the system
        // prompt the first time), then jumps straight to the right pane.
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)

        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    // MARK: - Onboarding window

    private func showOnboarding() {
        if onboardingWindow == nil {
            let view = OnboardingView(
                state: state,
                openSettings: { [weak self] in self?.requestAccessibility() },
                enablePreviews: { [weak self] in self?.togglePreviews() },
                done: { [weak self] in self?.onboardingWindow?.close() }
            )
            let window = NSWindow(contentViewController: NSHostingController(rootView: view))
            window.title = "Welcome to MacAdapt"
            window.styleMask = [.titled, .closable]
            window.isReleasedWhenClosed = false
            window.center()
            onboardingWindow = window
        }
        NSApp.activate(ignoringOtherApps: true)
        onboardingWindow?.makeKeyAndOrderFront(nil)
    }

    // MARK: - Menu bar

    private func setUpStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu
        statusItem = item
        updateStatusIcon()
    }

    private func updateStatusIcon() {
        guard let button = statusItem?.button else { return }
        let name = state.trusted ? "macwindow.on.rectangle" : "exclamationmark.triangle"
        let image = NSImage(systemSymbolName: name, accessibilityDescription: "MacAdapt")
        image?.isTemplate = true
        button.image = image
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        refreshShortcutLabel()
        menu.removeAllItems()

        if state.trusted {
            let status = NSMenuItem(title: "Active: \(state.shortcutLabel)", action: nil, keyEquivalent: "")
            status.isEnabled = false
            menu.addItem(status)
        } else {
            menu.addItem(item("Grant Accessibility Access…", #selector(openOnboarding)))
        }

        menu.addItem(.separator())

        for choice in HotkeyChoice.allCases {
            let entry = item(choice.title, #selector(chooseHotkey(_:)))
            entry.representedObject = choice.rawValue
            entry.state = Settings.hotkey == choice ? .on : .off
            menu.addItem(entry)
        }

        menu.addItem(.separator())

        let allWindows = item("⌥ Tab Switches Between All Windows", #selector(toggleAllWindows))
        allWindows.state = Settings.allWindowsEnabled ? .on : .off
        menu.addItem(allWindows)

        let previews = item("Show Window Previews", #selector(togglePreviews))
        previews.state = (Settings.previewsEnabled && Thumbnails.hasAccess) ? .on : .off
        menu.addItem(previews)

        let minimized = item("Include Minimized Windows", #selector(toggleMinimized))
        minimized.state = Settings.includeMinimized ? .on : .off
        menu.addItem(minimized)

        let login = item("Launch at Login", #selector(toggleLaunchAtLogin))
        login.state = SMAppService.mainApp.status == .enabled ? .on : .off
        menu.addItem(login)

        menu.addItem(.separator())
        menu.addItem(item("How It Works…", #selector(openOnboarding)))
        let quit = NSMenuItem(title: "Quit MacAdapt", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        menu.addItem(quit)
    }

    private func item(_ title: String, _ action: Selector) -> NSMenuItem {
        let entry = NSMenuItem(title: title, action: action, keyEquivalent: "")
        entry.target = self
        return entry
    }

    /// "⌘ + <" on a Belgian board, "⌘ + `" on a US one.
    private func refreshShortcutLabel() {
        let type = PhysicalKey.currentKeyboardType
        var label = Settings.hotkey.title
        let code = PhysicalKey.keyCode(for: Settings.hotkey, keyboardType: type)
        if let key = PhysicalKey.label(for: code, keyboardType: type) {
            label = "⌘ + \(key)"
        }
        if label != state.shortcutLabel { state.shortcutLabel = label }
    }

    // MARK: - Actions

    @objc private func openOnboarding() {
        showOnboarding()
    }

    @objc private func chooseHotkey(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String,
              let choice = HotkeyChoice(rawValue: raw)
        else { return }
        Settings.hotkey = choice
        refreshShortcutLabel()
    }

    @objc private func toggleAllWindows() {
        Settings.allWindowsEnabled.toggle()
    }

    @objc private func togglePreviews() {
        if Thumbnails.hasAccess {
            Settings.previewsEnabled.toggle()
        } else {
            // Not permitted yet: ask. macOS applies it once MacAdapt is reopened.
            Settings.previewsEnabled = true
            Thumbnails.requestAccess()
        }
    }

    @objc private func toggleMinimized() {
        Settings.includeMinimized.toggle()
    }

    @objc private func toggleLaunchAtLogin() {
        let service = SMAppService.mainApp
        do {
            if service.status == .enabled {
                try service.unregister()
            } else {
                try service.register()
            }
        } catch {
            let alert = NSAlert()
            alert.messageText = "Couldn't change Launch at Login"
            alert.informativeText = error.localizedDescription
            NSApp.activate(ignoringOtherApps: true)
            alert.runModal()
        }
    }
}

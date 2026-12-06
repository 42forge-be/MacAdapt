import AppKit

/// A short note in the middle of the screen for when a press can't do
/// anything ("Safari has only one window"). Without it a correct no-op is
/// indistinguishable from a broken shortcut.
final class Hud {
    private var panel: NSPanel?
    private var hideWork: DispatchWorkItem?

    /// Call on the main thread.
    func show(_ message: String) {
        let label = NSTextField(labelWithString: message)
        label.font = .systemFont(ofSize: 15, weight: .medium)
        label.textColor = .labelColor
        label.sizeToFit()

        let size = NSSize(width: label.frame.width + 44, height: label.frame.height + 28)
        let background = NSVisualEffectView(frame: NSRect(origin: .zero, size: size))
        background.material = .hudWindow
        background.state = .active
        background.blendingMode = .behindWindow
        background.wantsLayer = true
        background.layer?.cornerRadius = 12
        background.layer?.masksToBounds = true
        label.setFrameOrigin(NSPoint(x: 22, y: 14))
        background.addSubview(label)

        let panel = self.panel ?? makePanel()
        self.panel = panel
        panel.contentView = background

        // NSScreen.main is the display that currently has keyboard focus,
        // i.e. where the user is looking.
        if let area = (NSScreen.main ?? NSScreen.screens.first)?.visibleFrame {
            let origin = NSPoint(x: area.midX - size.width / 2, y: area.midY - size.height / 2)
            panel.setFrame(NSRect(origin: origin, size: size), display: true)
        }
        panel.alphaValue = 1
        panel.orderFrontRegardless()

        hideWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.fadeOut() }
        hideWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2, execute: work)
    }

    private func fadeOut() {
        guard let panel else { return }
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0.25
            panel.animator().alphaValue = 0
        }, completionHandler: {
            // A newer note may have reappeared while this one was fading.
            if panel.alphaValue == 0 { panel.orderOut(nil) }
        })
    }

    private func makePanel() -> NSPanel {
        let panel = NSPanel(
            contentRect: .zero,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .statusBar
        panel.ignoresMouseEvents = true
        panel.collectionBehavior = [.canJoinAllSpaces, .transient, .ignoresCycle]
        return panel
    }
}

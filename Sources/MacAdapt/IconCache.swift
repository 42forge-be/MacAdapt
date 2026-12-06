import AppKit

/// Small, ready-to-draw app icons keyed by process.
///
/// `NSRunningApplication.icon` hands back a full multi-resolution icon that is
/// only decoded when first drawn. Doing that for two dozen apps at the moment
/// the switcher opens made its first appearance visibly late, so icons are
/// shrunk to list size ahead of time, in the background.
final class IconCache {
    static let shared = IconCache()

    private var icons: [pid_t: NSImage] = [:]
    private let lock = NSLock()
    private let queue = DispatchQueue(label: "com.macadapt.icons", qos: .utility)
    private var observers: [NSObjectProtocol] = []

    /// Loads icons for everything running now and keeps up with launches and quits.
    func start() {
        let center = NSWorkspace.shared.notificationCenter
        observers.append(center.addObserver(forName: NSWorkspace.didLaunchApplicationNotification, object: nil, queue: nil) { [weak self] note in
            guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
            self?.queue.async { self?.load(app) }
        })
        observers.append(center.addObserver(forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: nil) { [weak self] note in
            guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
            self?.lock.lock()
            self?.icons[app.processIdentifier] = nil
            self?.lock.unlock()
        })

        let running = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular }
        queue.async { [weak self] in running.forEach { self?.load($0) } }
    }

    /// The cached icon, or one made on the spot for an app we haven't seen yet.
    func icon(for pid: pid_t) -> NSImage? {
        lock.lock()
        let cached = icons[pid]
        lock.unlock()
        if let cached { return cached }
        guard let app = NSRunningApplication(processIdentifier: pid) else { return nil }
        return load(app)
    }

    @discardableResult
    private func load(_ app: NSRunningApplication) -> NSImage? {
        guard let icon = app.icon else { return nil }
        let small = Self.thumbnail(of: icon)
        lock.lock()
        icons[app.processIdentifier] = small
        lock.unlock()
        return small
    }

    /// A 40 pt copy (the largest size any view draws) with a single 2x
    /// bitmap, so drawing it is a plain blit.
    private static func thumbnail(of image: NSImage) -> NSImage {
        let points = NSSize(width: 40, height: 40)
        guard let bitmap = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: 80, pixelsHigh: 80,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
        ) else { return image }
        // Set the point size first: the drawing context takes its scale from it.
        bitmap.size = points
        guard let context = NSGraphicsContext(bitmapImageRep: bitmap) else { return image }

        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        context.imageInterpolation = .high
        image.draw(in: NSRect(origin: .zero, size: points), from: .zero, operation: .copy, fraction: 1)
        NSGraphicsContext.restoreGraphicsState()

        let result = NSImage(size: points)
        result.addRepresentation(bitmap)
        return result
    }
}

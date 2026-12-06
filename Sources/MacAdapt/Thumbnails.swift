import AppKit

/// Small pictures of windows for the preview grid.
///
/// Pictures are taken on this Mac, kept in memory only for the windows
/// currently listed, and never written to disk or sent anywhere.
final class Thumbnails {
    static let shared = Thumbnails()

    /// Tallest card the grid ever draws, in pixels at 2x.
    private static let maxPixelHeight: CGFloat = 352

    /// Previews need macOS Screen Recording access, and the capture call itself.
    static var hasAccess: Bool {
        PrivateAPI.canCaptureWindows && CGPreflightScreenCaptureAccess()
    }

    /// Shows the system prompt (first time only) and opens the settings pane.
    /// macOS applies the change after the app is reopened.
    static func requestAccess() {
        CGRequestScreenCaptureAccess()
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
            NSWorkspace.shared.open(url)
        }
    }

    // Main thread only.
    private var cache: [CGWindowID: NSImage] = [:]
    private var generation = 0

    private let captures: OperationQueue = {
        let queue = OperationQueue()
        queue.name = "com.macadapt.thumbnails"
        queue.maxConcurrentOperationCount = 4
        queue.qualityOfService = .userInitiated
        return queue
    }()

    /// Pictures already on hand from the last time these windows were listed.
    func cached(_ ids: [CGWindowID]) -> [CGWindowID: NSImage] {
        var found: [CGWindowID: NSImage] = [:]
        for id in ids { found[id] = cache[id] }
        return found
    }

    /// Takes a fresh picture of each window, in the order given, and hands
    /// each one to `deliver` on the main thread as soon as it is ready.
    func refresh(_ ids: [CGWindowID], deliver: @escaping (CGWindowID, NSImage) -> Void) {
        captures.cancelAllOperations()
        generation += 1
        let current = generation

        // Forget windows that are no longer listed.
        let wanted = Set(ids)
        cache = cache.filter { wanted.contains($0.key) }

        for id in ids {
            let operation = BlockOperation()
            operation.addExecutionBlock { [weak self, unowned operation] in
                guard !operation.isCancelled,
                      let picture = PrivateAPI.captureWindow(id),
                      let image = Self.downscaled(picture)
                else { return }
                DispatchQueue.main.async {
                    guard let self else { return }
                    self.cache[id] = image
                    if self.generation == current { deliver(id, image) }
                }
            }
            captures.addOperation(operation)
        }
    }

    /// The list closed: stop work that nobody will see.
    func stop() {
        captures.cancelAllOperations()
        generation += 1
    }

    /// Shrinks a full-size window picture to card size right away, so only
    /// the small copy stays in memory.
    private static func downscaled(_ picture: CGImage) -> NSImage? {
        let scale = min(1, maxPixelHeight / CGFloat(picture.height))
        let width = max(1, Int(CGFloat(picture.width) * scale))
        let height = max(1, Int(CGFloat(picture.height) * scale))
        guard let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        context.interpolationQuality = .high
        context.draw(picture, in: CGRect(x: 0, y: 0, width: width, height: height))
        guard let small = context.makeImage() else { return nil }
        return NSImage(cgImage: small, size: NSSize(width: CGFloat(width) / 2, height: CGFloat(height) / 2))
    }
}

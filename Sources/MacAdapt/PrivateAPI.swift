import ApplicationServices
import Foundation

/// Undocumented system calls, used for three things the public API can't do:
/// telling which on-screen window an Accessibility element is, bringing a
/// single window of another app to the front without dragging all of that
/// app's other windows along (the Windows Alt+Tab behaviour), and taking a
/// picture of one window even while it is minimized.
///
/// Every symbol is looked up at runtime. If Apple removes one in a future
/// macOS, the lookup returns nil and callers fall back to public API, instead
/// of the app failing to launch.
enum PrivateAPI {
    private typealias GetWindowFn = @convention(c) (AXUIElement, UnsafeMutablePointer<CGWindowID>) -> AXError
    private typealias GetPSNFn = @convention(c) (pid_t, UnsafeMutablePointer<ProcessSerialNumber>) -> OSStatus
    private typealias SetFrontFn = @convention(c) (UnsafeMutablePointer<ProcessSerialNumber>, CGWindowID, UInt32) -> CGError
    private typealias PostEventFn = @convention(c) (UnsafeMutablePointer<ProcessSerialNumber>, UnsafeMutablePointer<UInt8>) -> CGError
    private typealias ConnectionFn = @convention(c) () -> Int32
    private typealias CaptureFn = @convention(c) (Int32, UnsafeMutablePointer<CGWindowID>, UInt32, UInt32) -> Unmanaged<CFArray>?

    private static let skyLight = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY)
    private static let anyImage = UnsafeMutableRawPointer(bitPattern: -2) // RTLD_DEFAULT

    private static func lookup<T>(_ name: String, in handle: UnsafeMutableRawPointer?) -> T? {
        guard let handle, let symbol = dlsym(handle, name) else { return nil }
        return unsafeBitCast(symbol, to: T.self)
    }

    private static let getWindow: GetWindowFn? = lookup("_AXUIElementGetWindow", in: anyImage)
    private static let getPSN: GetPSNFn? = lookup("GetProcessForPID", in: anyImage)
    private static let setFront: SetFrontFn? = lookup("_SLPSSetFrontProcessWithOptions", in: skyLight)
    private static let postEvent: PostEventFn? = lookup("SLPSPostEventRecordTo", in: skyLight)
    private static let mainConnection: ConnectionFn? = lookup("CGSMainConnectionID", in: skyLight)
    private static let captureList: CaptureFn? = lookup("CGSHWCaptureWindowList", in: skyLight)

    /// Whether single-window capture is possible at all on this macOS.
    static var canCaptureWindows: Bool { mainConnection != nil && captureList != nil }

    /// A picture of one window at 1x, including minimized windows. Needs
    /// Screen Recording access; returns nil without it. Safe off the main thread.
    static func captureWindow(_ id: CGWindowID) -> CGImage? {
        guard let mainConnection, let captureList else { return nil }
        var id = id
        let ignoreClipShape: UInt32 = 0x0800
        let nominalResolution: UInt32 = 0x0200
        let images = captureList(mainConnection(), &id, 1, ignoreClipShape | nominalResolution)?
            .takeRetainedValue() as? [CGImage]
        return images?.first
    }

    /// The window-server ID behind an Accessibility window element.
    static func windowID(of element: AXUIElement) -> CGWindowID? {
        guard let getWindow else { return nil }
        var id: CGWindowID = 0
        guard getWindow(element, &id) == .success, id != 0 else { return nil }
        return id
    }

    /// Makes `pid` the active app with only this one window raised and keyed.
    /// Returns false if the calls are unavailable or refused.
    static func bringToFront(pid: pid_t, windowID: CGWindowID) -> Bool {
        guard let getPSN, let setFront, let postEvent else { return false }

        var psn = ProcessSerialNumber()
        guard getPSN(pid, &psn) == noErr else { return false }

        let userGenerated: UInt32 = 0x200
        guard setFront(&psn, windowID, userGenerated) == .success else { return false }

        // Tell the app which of its windows became key: a synthetic
        // activate/deactivate event pair addressed to that window.
        var bytes = [UInt8](repeating: 0, count: 0xf8)
        bytes[0x04] = 0xf8
        bytes[0x3a] = 0x10
        withUnsafeBytes(of: windowID) { id in
            for (offset, byte) in id.enumerated() { bytes[0x3c + offset] = byte }
        }
        for offset in 0x20..<0x30 { bytes[offset] = 0xff }
        bytes[0x08] = 0x01
        _ = postEvent(&psn, &bytes)
        bytes[0x08] = 0x02
        _ = postEvent(&psn, &bytes)
        return true
    }
}

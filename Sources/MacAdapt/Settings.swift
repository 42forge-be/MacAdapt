import Foundation

enum Settings {
    private static let defaults = UserDefaults.standard
    private static let hotkeyKey = "hotkeyChoice"
    private static let includeMinimizedKey = "includeMinimized"
    private static let allWindowsKey = "allWindowsEnabled"

    static var hotkey: HotkeyChoice {
        get { defaults.string(forKey: hotkeyKey).flatMap(HotkeyChoice.init(rawValue:)) ?? .aboveTab }
        set { defaults.set(newValue.rawValue, forKey: hotkeyKey) }
    }

    /// ⌥ + Tab switches between all windows of all apps.
    static var allWindowsEnabled: Bool {
        get { defaults.object(forKey: allWindowsKey) as? Bool ?? true }
        set { defaults.set(newValue, forKey: allWindowsKey) }
    }

    static var includeMinimized: Bool {
        get { defaults.object(forKey: includeMinimizedKey) as? Bool ?? true }
        set { defaults.set(newValue, forKey: includeMinimizedKey) }
    }
}

import Carbon.HIToolbox
import CoreGraphics

/// Which physical key (together with ⌘) cycles windows.
///
/// We match on the key's position, never on the character it types, so the
/// shortcut sits in the same place on US ANSI, ISO QWERTY and Belgian AZERTY.
enum HotkeyChoice: String, CaseIterable {
    /// The key directly above Tab (left of "1").
    case aboveTab
    /// The extra ISO key between left Shift and the first letter key.
    case nextToLeftShift

    var title: String {
        switch self {
        case .aboveTab: return "⌘ + key above Tab"
        case .nextToLeftShift: return "⌘ + key next to left Shift (ISO keyboards)"
        }
    }
}

enum PhysicalKey {
    /// Virtual key code for a physical position on a keyboard of the given type.
    ///
    /// The two candidate key codes trade places depending on what macOS thinks
    /// the keyboard is. The key above Tab always sends the same USB code, and
    /// macOS turns it into `kVK_ANSI_Grave` (50) on a board it treats as ANSI
    /// and `kVK_ISO_Section` (10) on one it treats as ISO; the extra ISO key
    /// next to left Shift gets whichever of the two is left over.
    ///
    /// Following macOS's own classification (read per event, since a laptop
    /// and an external board can differ) therefore lands on the right physical
    /// key even for the many third-party ISO boards that report as ANSI.
    static func keyCode(for choice: HotkeyChoice, keyboardType: Int) -> CGKeyCode {
        let iso = isISO(keyboardType: keyboardType)
        switch choice {
        case .aboveTab:
            return CGKeyCode(iso ? kVK_ISO_Section : kVK_ANSI_Grave)
        case .nextToLeftShift:
            return CGKeyCode(iso ? kVK_ANSI_Grave : kVK_ISO_Section)
        }
    }

    static func isISO(keyboardType: Int) -> Bool {
        let layout = KBGetLayoutType(Int16(truncatingIfNeeded: keyboardType))
        return Int(layout) == kKeyboardISO
    }

    /// Type of the keyboard that was used most recently.
    static var currentKeyboardType: Int { Int(LMGetKbdType()) }

    /// The character printed on a key in the active input source, e.g. "<" or
    /// "@" on Belgian AZERTY. Used only for display.
    static func label(for keyCode: CGKeyCode, keyboardType: Int) -> String? {
        guard let source = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(),
              let raw = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData)
        else { return nil }

        let data = Unmanaged<CFData>.fromOpaque(raw).takeUnretainedValue() as Data
        var deadKeyState: UInt32 = 0
        var length = 0
        var chars = [UniChar](repeating: 0, count: 4)

        let status = data.withUnsafeBytes { buffer -> OSStatus in
            guard let layout = buffer.bindMemory(to: UCKeyboardLayout.self).baseAddress else {
                return OSStatus(paramErr)
            }
            return UCKeyTranslate(
                layout,
                keyCode,
                UInt16(kUCKeyActionDisplay),
                0,
                UInt32(truncatingIfNeeded: keyboardType),
                OptionBits(kUCKeyTranslateNoDeadKeysBit),
                &deadKeyState,
                chars.count,
                &length,
                &chars
            )
        }

        guard status == noErr, length > 0 else { return nil }
        let text = String(utf16CodeUnits: chars, count: length)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : text.uppercased()
    }
}

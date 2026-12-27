import AppKit
import Carbon.HIToolbox

/// A physical key and its Carbon modifiers. Arrow and keypad events carry extra
/// AppKit flags, which must be ignored when comparing or registering shortcuts.
struct ShortcutStroke: Hashable, Codable {
    let code: UInt16
    let modifiers: UInt32

    init(_ key: Int, flags: NSEvent.ModifierFlags = [.control, .option]) {
        code = UInt16(key)
        var mask: UInt32 = 0
        if flags.contains(.control) { mask |= UInt32(controlKey) }
        if flags.contains(.option)  { mask |= UInt32(optionKey) }
        if flags.contains(.shift)   { mask |= UInt32(shiftKey) }
        if flags.contains(.command) { mask |= UInt32(cmdKey) }
        modifiers = mask
    }

    var isValid: Bool {
        let required = UInt32(cmdKey | controlKey | optionKey)
        return code <= 127 && modifiers & required != 0 &&
            modifiers & ~(required | UInt32(shiftKey)) == 0
    }

    var label: String {
        var text = ""
        if modifiers & UInt32(controlKey) != 0 { text += "⌃" }
        if modifiers & UInt32(optionKey) != 0 { text += "⌥" }
        if modifiers & UInt32(shiftKey) != 0 { text += "⇧" }
        if modifiers & UInt32(cmdKey) != 0 { text += "⌘" }
        return text + keyName
    }

    private var keyName: String {
        if let name = Self.specialKeys[Int(code)] { return name }
        if let index = Self.functionKeys.firstIndex(of: Int(code)) { return "F\(index + 1)" }
        return translatedKey() ?? "Key \(code)"
    }

    private static let specialKeys = [
        kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_UpArrow: "↑", kVK_DownArrow: "↓",
        kVK_Delete: "⌫", kVK_ForwardDelete: "⌦", kVK_Space: "Space", kVK_Tab: "⇥",
        kVK_Return: "↩", kVK_Escape: "⎋", kVK_Home: "↖", kVK_End: "↘", kVK_Help: "Help",
        kVK_PageUp: "⇞", kVK_PageDown: "⇟", kVK_ANSI_KeypadEnter: "⌤",
        kVK_ANSI_KeypadClear: "Clear", kVK_ANSI_KeypadDecimal: "Pad .",
        kVK_ANSI_KeypadMultiply: "Pad ×", kVK_ANSI_KeypadPlus: "Pad +",
        kVK_ANSI_KeypadDivide: "Pad /", kVK_ANSI_KeypadMinus: "Pad −", kVK_ANSI_KeypadEquals: "Pad =",
        kVK_ANSI_Keypad0: "Pad 0", kVK_ANSI_Keypad1: "Pad 1", kVK_ANSI_Keypad2: "Pad 2",
        kVK_ANSI_Keypad3: "Pad 3", kVK_ANSI_Keypad4: "Pad 4", kVK_ANSI_Keypad5: "Pad 5",
        kVK_ANSI_Keypad6: "Pad 6", kVK_ANSI_Keypad7: "Pad 7", kVK_ANSI_Keypad8: "Pad 8",
        kVK_ANSI_Keypad9: "Pad 9"
    ]
    private static let functionKeys = [
        kVK_F1, kVK_F2, kVK_F3, kVK_F4, kVK_F5, kVK_F6, kVK_F7, kVK_F8, kVK_F9, kVK_F10,
        kVK_F11, kVK_F12, kVK_F13, kVK_F14, kVK_F15, kVK_F16, kVK_F17, kVK_F18, kVK_F19, kVK_F20
    ]

    /// Derive key labels from the active layout instead of assuming US QWERTY.
    private func translatedKey() -> String? {
        guard let source = TISCopyCurrentASCIICapableKeyboardLayoutInputSource()?.takeRetainedValue(),
              let data = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else { return nil }
        let layoutData = Unmanaged<CFData>.fromOpaque(data).takeUnretainedValue()
        return withExtendedLifetime(layoutData) {
            guard let bytes = CFDataGetBytePtr(layoutData) else { return nil }
            let layout = UnsafeRawPointer(bytes).assumingMemoryBound(to: UCKeyboardLayout.self)
            var deadKey: UInt32 = 0
            var length = 0
            var chars = [UniChar](repeating: 0, count: 8)
            let status = UCKeyTranslate(
                layout, code, UInt16(kUCKeyActionDisplay), 0, UInt32(LMGetKbdType()),
                OptionBits(kUCKeyTranslateNoDeadKeysMask), &deadKey, 8, &length, &chars
            )
            guard status == noErr, length > 0 else { return nil }
            let value = String(utf16CodeUnits: chars, count: length)
            guard value.rangeOfCharacter(from: .controlCharacters) == nil else { return nil }
            return value.uppercased()
        }
    }
}

extension ShortcutCommand {
    static func available(profileIDs: [UUID]) -> [Self] {
        TileAction.allCases.map(Self.tile) + [.showOrganizer, .arrangeAll, .undoArrangement, .hideOthers]
            + profileIDs.map(Self.profile)
    }

    fileprivate var preferenceKey: String {
        switch self {
        case let .tile(action): "tile.\(action.rawValue)"
        case .showOrganizer: "showOrganizer"
        case .arrangeAll: "arrangeAll"
        case .undoArrangement: "undoArrangement"
        case .hideOthers: "hideOthers"
        case let .profile(id): "profile.\(id.uuidString)"
        }
    }

    var shortcutName: String {
        switch self {
        case let .tile(action): action.title
        case .showOrganizer: "Show Mullion"
        case .arrangeAll: "Arrange all"
        case .undoArrangement: "Undo arrangement"
        case .hideOthers: "Hide others"
        case .profile: "a saved profile"
        }
    }

    var defaultStroke: ShortcutStroke? {
        switch self {
        case .tile(.left): ShortcutStroke(kVK_LeftArrow)
        case .tile(.right): ShortcutStroke(kVK_RightArrow)
        case .tile(.top): ShortcutStroke(kVK_UpArrow)
        case .tile(.bottom): ShortcutStroke(kVK_DownArrow)
        case .tile(.topLeft): ShortcutStroke(kVK_ANSI_U)
        case .tile(.topRight): ShortcutStroke(kVK_ANSI_I)
        case .tile(.bottomLeft): ShortcutStroke(kVK_ANSI_J)
        case .tile(.bottomRight): ShortcutStroke(kVK_ANSI_K)
        case .tile(.leftThird): ShortcutStroke(kVK_ANSI_D)
        case .tile(.centerThird): ShortcutStroke(kVK_ANSI_F)
        case .tile(.rightThird): ShortcutStroke(kVK_ANSI_G)
        case .tile(.leftTwoThirds): ShortcutStroke(kVK_ANSI_E)
        case .tile(.rightTwoThirds): ShortcutStroke(kVK_ANSI_T)
        case .tile(.maximize): ShortcutStroke(kVK_Return)
        case .tile(.center): ShortcutStroke(kVK_ANSI_C)
        case .tile(.restore): ShortcutStroke(kVK_Delete)
        case .tile(.previousDisplay): ShortcutStroke(kVK_LeftArrow, flags: [.control, .option, .command])
        case .tile(.nextDisplay): ShortcutStroke(kVK_RightArrow, flags: [.control, .option, .command])
        case .showOrganizer: ShortcutStroke(kVK_ANSI_M)
        case .hideOthers: ShortcutStroke(kVK_ANSI_H)
        case .arrangeAll: ShortcutStroke(kVK_ANSI_A)
        case .profile, .undoArrangement: nil
        }
    }
}

/// Persist only deviations from defaults. Clearing a default is distinct from
/// leaving it alone, so a disabled shortcut stays disabled across launches.
struct ShortcutBindings: Codable {
    private enum Override: Codable {
        case assigned(ShortcutStroke)
        case disabled
    }
    private var overrides: [String: Override] = [:]

    subscript(command: ShortcutCommand) -> ShortcutStroke? {
        get {
            switch overrides[command.preferenceKey] {
            case .assigned(let stroke): stroke
            case .disabled: nil
            case .none: command.defaultStroke
            }
        }
        set {
            if newValue == command.defaultStroke {
                overrides.removeValue(forKey: command.preferenceKey)
            } else {
                overrides[command.preferenceKey] = newValue.map(Override.assigned) ?? .disabled
            }
        }
    }

    func conflict(_ stroke: ShortcutStroke, for command: ShortcutCommand,
                  in commands: [ShortcutCommand]) -> ShortcutCommand? {
        commands.first { $0 != command && self[$0] == stroke }
    }
}

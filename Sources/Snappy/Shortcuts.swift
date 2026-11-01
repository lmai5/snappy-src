import AppKit
import Carbon

struct Shortcut: Codable {
    var keyCode: Int
    var modifiers: Int // Carbon modifier flags
    var chars: String = ""

    init(keyCode: Int, modifiers: Int, chars: String = "") {
        self.keyCode = keyCode
        self.modifiers = modifiers
        self.chars = chars
    }

    /// Builds a shortcut from a key press; requires ⌃, ⌥ or ⌘ unless it's a function key.
    init?(event: NSEvent) {
        let flags = event.modifierFlags
        var m = 0
        if flags.contains(.control) { m |= controlKey }
        if flags.contains(.option) { m |= optionKey }
        if flags.contains(.shift) { m |= shiftKey }
        if flags.contains(.command) { m |= cmdKey }
        let code = Int(event.keyCode)
        guard m & (controlKey | optionKey | cmdKey) != 0 || Self.fKeys.keys.contains(code) else { return nil }
        self.init(keyCode: code, modifiers: m, chars: event.charactersIgnoringModifiers ?? "")
    }

    var display: String {
        var s = ""
        if modifiers & controlKey != 0 { s += "⌃" }
        if modifiers & optionKey != 0 { s += "⌥" }
        if modifiers & shiftKey != 0 { s += "⇧" }
        if modifiers & cmdKey != 0 { s += "⌘" }
        return s + (Self.names[keyCode] ?? Self.fKeys[keyCode].map { "F\($0)" } ?? chars.uppercased())
    }

    var menuKey: String {
        if let n = Self.fKeys[keyCode] { return String(UnicodeScalar(0xF703 + n)!) }
        return Self.menuKeys[keyCode] ?? chars.lowercased()
    }

    var menuModifiers: NSEvent.ModifierFlags {
        var f: NSEvent.ModifierFlags = []
        if modifiers & controlKey != 0 { f.insert(.control) }
        if modifiers & optionKey != 0 { f.insert(.option) }
        if modifiers & shiftKey != 0 { f.insert(.shift) }
        if modifiers & cmdKey != 0 { f.insert(.command) }
        return f
    }

    func sameKeys(as other: Shortcut) -> Bool { keyCode == other.keyCode && modifiers == other.modifiers }

    private static let names: [Int: String] = [
        kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_UpArrow: "↑", kVK_DownArrow: "↓",
        kVK_Return: "↩", kVK_ANSI_KeypadEnter: "⌤", kVK_Space: "Space", kVK_Tab: "⇥",
        kVK_Delete: "⌫", kVK_ForwardDelete: "⌦", kVK_Escape: "⎋",
        kVK_Home: "↖", kVK_End: "↘", kVK_PageUp: "⇞", kVK_PageDown: "⇟",
    ]

    private static let menuKeys: [Int: String] = [
        kVK_LeftArrow: "\u{F702}", kVK_RightArrow: "\u{F703}", kVK_UpArrow: "\u{F700}", kVK_DownArrow: "\u{F701}",
        kVK_Return: "\r", kVK_ANSI_KeypadEnter: "\u{3}", kVK_Space: " ", kVK_Tab: "\t",
        kVK_Delete: "\u{8}", kVK_ForwardDelete: "\u{7F}", kVK_Escape: "\u{1B}",
        kVK_Home: "\u{F729}", kVK_End: "\u{F72B}", kVK_PageUp: "\u{F72C}", kVK_PageDown: "\u{F72D}",
    ]

    private static let fKeys: [Int: Int] = [
        kVK_F1: 1, kVK_F2: 2, kVK_F3: 3, kVK_F4: 4, kVK_F5: 5, kVK_F6: 6,
        kVK_F7: 7, kVK_F8: 8, kVK_F9: 9, kVK_F10: 10, kVK_F11: 11, kVK_F12: 12,
    ]
}

enum Action: String, CaseIterable {
    case left, right, up, down, maximize, displayLeft, displayRight

    var title: String {
        switch self {
        case .left: "Snap Left"
        case .right: "Snap Right"
        case .up: "Snap Up"
        case .down: "Snap Down / Restore"
        case .maximize: "Maximize"
        case .displayLeft: "Move to Left Display"
        case .displayRight: "Move to Right Display"
        }
    }

    var defaultShortcut: Shortcut {
        let ctrlOpt = controlKey | optionKey
        switch self {
        case .left: return Shortcut(keyCode: kVK_LeftArrow, modifiers: ctrlOpt)
        case .right: return Shortcut(keyCode: kVK_RightArrow, modifiers: ctrlOpt)
        case .up: return Shortcut(keyCode: kVK_UpArrow, modifiers: ctrlOpt)
        case .down: return Shortcut(keyCode: kVK_DownArrow, modifiers: ctrlOpt)
        case .maximize: return Shortcut(keyCode: kVK_Return, modifiers: ctrlOpt)
        case .displayLeft: return Shortcut(keyCode: kVK_LeftArrow, modifiers: ctrlOpt | shiftKey)
        case .displayRight: return Shortcut(keyCode: kVK_RightArrow, modifiers: ctrlOpt | shiftKey)
        }
    }

    func perform() {
        let s = Snapper.shared
        switch self {
        case .left: s.handle(.left)
        case .right: s.handle(.right)
        case .up: s.handle(.up)
        case .down: s.handle(.down)
        case .maximize: s.maximize()
        case .displayLeft: s.moveToDisplay(toLeft: true)
        case .displayRight: s.moveToDisplay(toLeft: false)
        }
    }

    private var defaultsKey: String { "shortcut." + rawValue }

    /// The user's shortcut, the default if never changed, or nil if cleared.
    var shortcut: Shortcut? {
        get {
            guard let data = UserDefaults.standard.data(forKey: defaultsKey) else { return defaultShortcut }
            return data.isEmpty ? nil : try? JSONDecoder().decode(Shortcut.self, from: data)
        }
        nonmutating set {
            let data = newValue.flatMap { try? JSONEncoder().encode($0) } ?? Data()
            UserDefaults.standard.set(data, forKey: defaultsKey)
        }
    }

    static func resetAll() {
        for a in allCases { UserDefaults.standard.removeObject(forKey: a.defaultsKey) }
    }
}

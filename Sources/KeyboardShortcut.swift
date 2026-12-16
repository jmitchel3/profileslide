import Cocoa

/// Store physical keys so a recorded shortcut still works when the input source changes.
struct KeyChord: Hashable {
    static let modifiers: CGEventFlags = [.maskControl, .maskAlternate, .maskShift, .maskCommand]
    static let digits: [Int64] = [18, 19, 20, 21, 23, 22, 26, 28, 25]
    static let newTab = KeyChord(17, .maskCommand)
    let code: Int64
    private let bits: UInt64
    var flags: CGEventFlags { CGEventFlags(rawValue: bits) }

    init(_ code: Int64, _ flags: CGEventFlags) {
        self.code = code
        bits = flags.intersection(Self.modifiers).rawValue
    }

    private static let names: [Int64: String] = [
        0: "A", 1: "S", 2: "D", 3: "F", 4: "H", 5: "G", 6: "Z", 7: "X", 8: "C", 9: "V",
        11: "B", 12: "Q", 13: "W", 14: "E", 15: "R", 16: "Y", 17: "T",
        18: "1", 19: "2", 20: "3", 21: "4", 22: "6", 23: "5", 24: "=", 25: "9", 26: "7",
        27: "-", 28: "8", 29: "0", 30: "]", 31: "O", 32: "U", 33: "[", 34: "I", 35: "P",
        37: "L", 38: "J", 39: "'", 40: "K", 41: ";", 42: "\\", 43: ",", 44: "/", 45: "N",
        46: "M", 47: ".", 49: "Space", 50: "`", 123: "←", 124: "→", 125: "↓", 126: "↑"
    ]
    private static let symbols: [(CGEventFlags, String)] = [
        (.maskControl, "⌃"), (.maskAlternate, "⌥"), (.maskShift, "⇧"), (.maskCommand, "⌘")
    ]

    var modifierLabel: String { Self.symbols.filter { flags.contains($0.0) }.map(\.1).joined() }
    var label: String { modifierLabel + (Self.names[code] ?? "?") }

    var problem: String? {
        guard Self.names[code] != nil else { return "Choose a letter, number, symbol, arrow or Space." }
        guard !flags.intersection([.maskControl, .maskAlternate, .maskCommand]).isEmpty else {
            return "Include Control, Option or Command."
        }
        if flags == .maskCommand && [0, 6, 7, 8, 9, 12, 13, 17].contains(code) {
            return "\(label) is reserved. Choose a different shortcut."
        }
        if flags == [.maskCommand, .maskAlternate] && code == 12 { return "⌥⌘Q quits ProfileSlide." }
        return nil
    }

    var json: [String: Any] { ["keyCode": code, "modifiers": modifierLabel] }

    init?(json: Any?) {
        guard let dict = json as? [String: Any], let code = dict["keyCode"] as? Int64,
              let symbols = dict["modifiers"] as? String else { return nil }
        var flags: CGEventFlags = []
        for symbol in symbols {
            guard let match = Self.symbols.first(where: { $0.1 == String(symbol) }) else { return nil }
            flags.insert(match.0)
        }
        self.init(code, flags)
        guard problem == nil else { return nil }
    }
}

enum ShortcutAction: Hashable {
    case previous, left, right, switcher, global
    case profile(String)

    static let commands: [Self] = [.previous, .left, .right, .switcher, .global]

    var title: String {
        switch self {
        case .previous: "Previous profile"
        case .left: "Profile to the left"
        case .right: "Profile to the right"
        case .switcher: "Command Bar in Chrome"
        case .global: "Command Bar in any app"
        case .profile(let dir): dir
        }
    }

    var defaultKey: KeyChord? {
        switch self {
        case .previous: KeyChord(50, .maskControl)
        case .left: KeyChord(123, .maskControl)
        case .right: KeyChord(124, .maskControl)
        case .switcher: KeyChord(49, .maskControl)
        case .global: KeyChord(49, [.maskControl, .maskAlternate])
        case .profile: nil
        }
    }

    fileprivate var configKey: String {
        switch self {
        case .previous: "previousProfile"
        case .left: "left"
        case .right: "right"
        case .switcher: "quickSwitcher"
        case .global: "globalQuickSwitcher"
        case .profile(let dir): dir
        }
    }
}

enum NumberShortcuts: String, CaseIterable {
    case control, option, controlShift, controlOption, off
    var flags: CGEventFlags {
        switch self {
        case .control: .maskControl
        case .option: .maskAlternate
        case .controlShift: [.maskControl, .maskShift]
        case .controlOption: [.maskControl, .maskAlternate]
        case .off: []
        }
    }
    var label: String { self == .off ? "Off" : KeyChord(18, flags).label + " – " + KeyChord(25, flags).label }

    func index(for chord: KeyChord) -> Int? {
        guard self != .off, chord.flags == flags else { return nil }
        return KeyChord.digits.firstIndex(of: chord.code)
    }
}

struct ShortcutBindings: Equatable {
    var numbers: NumberShortcuts = .control
    var keys: [ShortcutAction: KeyChord] = [:]

    init(json: [String: Any] = [:]) {
        let shortcuts = json["shortcuts"] as? [String: Any] ?? [:]
        numbers = NumberShortcuts(rawValue: shortcuts["numbers"] as? String ?? "") ?? .control
        if json["controlNumberShortcuts"] as? Bool == false { numbers = .off }
        for action in ShortcutAction.commands {
            switch action {
            case .left, .right: if json["arrowShortcuts"] as? Bool == false { continue }
            case .switcher: if json["quickSwitcherEnabled"] as? Bool == false { continue }
            case .global: if json["globalQuickSwitcherEnabled"] as? Bool == false { continue }
            default: break
            }
            let item = shortcuts[action.configKey]
            let key = item == nil ? action.defaultKey : KeyChord(json: item)
            if let key, problem(with: key, for: action) == nil { keys[action] = key }
        }
        let profiles = shortcuts["profiles"] as? [String: Any] ?? [:]
        for dir in profiles.keys.sorted() where !dir.isEmpty {
            if let key = KeyChord(json: profiles[dir]), problem(with: key, for: .profile(dir)) == nil {
                keys[.profile(dir)] = key
            }
        }
    }

    var jsonFields: [String: Any] {
        var shortcuts: [String: Any] = ["numbers": numbers.rawValue]
        var profiles: [String: Any] = [:]
        for action in ShortcutAction.commands {
            if let key = keys[action] { shortcuts[action.configKey] = key.json }
            else { shortcuts[action.configKey] = false }
        }
        for (action, key) in keys {
            if case .profile(let dir) = action { profiles[dir] = key.json }
        }
        shortcuts["profiles"] = profiles
        return ["shortcuts": shortcuts, "controlNumberShortcuts": numbers != .off,
                "arrowShortcuts": keys[.left] != nil || keys[.right] != nil,
                "quickSwitcherEnabled": keys[.switcher] != nil, "globalQuickSwitcherEnabled": keys[.global] != nil]
    }

    func action(for key: KeyChord) -> ShortcutAction? { keys.first { $0.value == key }?.key }

    func profileKey(dir: String, index: Int) -> KeyChord? {
        if let key = keys[.profile(dir)] { return key }
        guard numbers != .off, KeyChord.digits.indices.contains(index) else { return nil }
        return KeyChord(KeyChord.digits[index], numbers.flags)
    }

    func problem(with key: KeyChord, for action: ShortcutAction) -> String? {
        if let problem = key.problem { return problem }
        if action == .global && key.flags.intersection([.maskControl, .maskCommand]).isEmpty {
            return "Include Control or Command for a shortcut that works in every app."
        }
        if numbers.index(for: key) != nil { return "\(key.label) is assigned to profile numbers." }
        if let other = self.action(for: key), other != action {
            return "\(key.label) is already assigned to \(other.title)."
        }
        return nil
    }
}

/// Record actual Chrome focus changes, including ones made outside ProfileSlide.
/// Repeated notifications for a second window or tab in one profile don't pollute history.
struct ProfileRecency {
    private(set) var recent: [String] = []

    mutating func note(_ dir: String?) {
        guard let dir, recent.first != dir else { return }
        recent.removeAll { $0 == dir }
        recent.insert(dir, at: 0)
    }

    func previous(current: String?, visible: Set<String>, open: Set<String>) -> String? {
        guard let current else { return nil }
        return recent.first { $0 != current && visible.contains($0) && open.contains($0) }
    }
}

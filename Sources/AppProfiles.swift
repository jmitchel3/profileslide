import Cocoa

let catalog = ProfileCatalog(
    localStateURL: FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Application Support/Google/Chrome/Local State"),
    configURL: appSupportDir.appendingPathComponent("config.json")
)

func preferences() -> AppPreferences { catalog.preferences }
func loadProfiles() -> [Profile] { catalog.loadProfiles() }
func orderedProfiles(includeHidden: Bool = false) -> [Profile] {
    catalog.orderedProfiles(includeHidden: includeHidden)
}

func isRecordingShortcut() -> Bool { ShortcutRecorder.isRecording && NSApp.isActive }

func profileShortcutLabel(for dir: String, index: Int) -> String? {
    preferences().shortcuts.profileKey(dir: dir, index: index)?.label
}

func assignProfileShortcut(to item: NSMenuItem, dir: String, index: Int) {
    preferences().shortcuts.profileKey(dir: dir, index: index)?.apply(to: item)
}

func assignSwitcherShortcut(to item: NSMenuItem) {
    item.keyEquivalent = ""
    preferences().shortcuts.keys[.global]?.apply(to: item)
}

private extension KeyChord {
    func apply(to item: NSMenuItem) {
        switch code {
        case 49: item.keyEquivalent = " "
        case 123: item.keyEquivalent = "\u{F702}"
        case 124: item.keyEquivalent = "\u{F703}"
        case 125: item.keyEquivalent = "\u{F701}"
        case 126: item.keyEquivalent = "\u{F700}"
        default: item.keyEquivalent = String(label.dropFirst(modifierLabel.count)).lowercased()
        }
        item.keyEquivalentModifierMask = NSEvent.ModifierFlags(rawValue: UInt(flags.rawValue))
    }
}

func lockPinnedTabsEnabled() -> Bool { preferences().lockPinnedTabs }
func lockTabGroupsEnabled() -> Bool { preferences().lockTabGroups }

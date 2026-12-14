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

func shortcutsEnabled() -> Bool { preferences().controlNumberShortcuts }
func arrowShortcutsEnabled() -> Bool { preferences().arrowShortcuts }
func quickSwitcherEnabled() -> Bool { preferences().quickSwitcherEnabled }
func globalQuickSwitcherEnabled() -> Bool { preferences().globalQuickSwitcherEnabled }
func lockPinnedTabsEnabled() -> Bool { preferences().lockPinnedTabs }
func lockTabGroupsEnabled() -> Bool { preferences().lockTabGroups }

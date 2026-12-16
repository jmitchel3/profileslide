import Cocoa

// These operations hold the original NSRunningApplication on the main actor.
// A Chrome restart invalidates every tab result, even if IDs are recycled.
func searchableTabs(in chrome: NSRunningApplication, visible: Set<String>) async throws -> OpenTabList {
    try Task.checkCancellation()
    let ax = try ChromeWindows(chrome).descriptions
    let list = try await ChromeAutomation.shared.run(pid: chrome.processIdentifier) { browser in
        try OpenTabList(ax: ax, visibleDirs: visible, from: browser)
    }
    try Task.checkCancellation()
    guard !chrome.isTerminated else { throw TabError.changed }
    return list
}

func focusOpenTab(_ item: OpenTab, in chrome: NSRunningApplication, afterWake: Bool = false) async throws {
    try Task.checkCancellation()
    let before = try ChromeWindows(chrome)
    let frontmost = NSWorkspace.shared.frontmostApplication?.processIdentifier
    let profiles = orderedProfiles()
    guard let profile = profiles.first(where: { $0.dir == item.dir }),
          !afterWake || (chrome.isActive && before.focusedDir == item.dir) else { throw TabError.changed }

    let ax = before.descriptions
    let index = try await ChromeAutomation.shared.run(pid: chrome.processIdentifier) { browser in
        try item.select(in: browser, ax: ax)
    }
    try Task.checkCancellation()
    let window = before.elements[index]
    let current = try ChromeWindows(chrome)
    guard let target = current.index(of: window), current.descriptions[target].dir == item.dir,
          orderedProfiles().contains(where: { $0.dir == item.dir }),
          NSWorkspace.shared.frontmostApplication?.processIdentifier == frontmost || chrome.isActive
    else { throw TabError.changed }
    // A slow Apple event must not steal focus after a later window switch.
    if let original = before.focused, let now = current.focused,
       !CFEqual(original, now) && !CFEqual(window, now) { throw TabError.changed }
    if afterWake {
        guard chrome.isActive, current.focusedDir == item.dir else { throw TabError.changed }
        if current.focusedIndex == target { return }
    }
    pendingOpen.cancelFocus()
    SetupGuide.shared.willSwitch(to: item.dir, in: current.app)
    raiseProfileWindow(window, for: profile, in: chrome, sourceWindow: before.focused)
}

/// Called after waking a sleeping result. Never create a second copy, guess
/// which redirect belongs to this URL, or revisit a profile the user left.
func focusRestoredPage(_ url: String, in profile: Profile) async -> Bool {
    guard let chrome = chromeApp(), chrome.isActive,
          let start = try? ChromeWindows(chrome), start.focusedDir == profile.dir,
          let focused = start.focused, orderedProfiles().contains(where: { $0.dir == profile.dir }) else {
        return false
    }
    do {
        let list = try await searchableTabs(in: chrome, visible: [profile.dir])
        guard let match = list.tabs.first(where: { $0.tab.url == url }),
              let current = element(start.app, kAXFocusedWindowAttribute),
              CFEqual(current, focused), chrome.isActive else { return false }
        try await focusOpenTab(match, in: chrome, afterWake: true)
        return true
    } catch { return false }
}

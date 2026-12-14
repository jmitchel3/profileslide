// Arc-style pinned tab & tab group protection for Google Chrome via Accessibility.
// Intercepts ⌘W on locked tabs (pinned tabs and/or tabs inside tab groups) to jump to
// another tab instead of closing them, blocks middle-click closing on locked tabs and
// group headers, and keeps locked tabs open during Move Tab.

import Cocoa
import ApplicationServices

private let axTabButtonSubrole = "AXTabButton"

/// Finds Chrome's AXTabGroup for `window`, preferring the overlay's cached sidebar element.
private func tabGroup(in window: AXUIElement) -> AXUIElement? {
    if let cachedWindow = overlay?.window, CFEqual(cachedWindow, window), let strip = overlay?.tabStrip {
        if role(strip) == "AXTabGroup" { return strip }
        if let tg = children(strip).first(where: { role($0) == "AXTabGroup" }) { return tg }
    }
    var level = [window]
    for _ in 0..<10 {
        var next: [AXUIElement] = []
        for e in level {
            for c in children(e) {
                let r = role(c)
                if r == "AXTabGroup" { return c }
                if r != "AXWebArea" { next.append(c) }
            }
        }
        level = next
    }
    return nil
}

private struct TabElement {
    let element: AXUIElement
    let isPinned: Bool
    let isInGroup: Bool

    func lockedKind(lockPinned: Bool, lockGroups: Bool) -> LockedTabKind? {
        if lockPinned && isPinned { return .pinned }
        if lockGroups && isInGroup { return .tabGroup }
        return nil
    }

    func isLocked(lockPinned: Bool, lockGroups: Bool) -> Bool {
        lockedKind(lockPinned: lockPinned, lockGroups: lockGroups) != nil
    }
}

private struct WindowTabs {
    let tabs: [TabElement]
    let groupHeaders: [AXUIElement]
}

private func isTabSelected(_ tab: AXUIElement) -> Bool {
    if (attr(tab, kAXSelectedAttribute) as? Bool) == true { return true }
    if (attr(tab, kAXValueAttribute) as? Int) == 1 { return true }
    return false
}

private func tabTitle(_ tab: AXUIElement) -> String {
    if let t = str(tab, kAXTitleAttribute), !t.isEmpty { return t }
    return str(tab, kAXDescriptionAttribute) ?? ""
}

private func hasOpenSheet(_ window: AXUIElement) -> Bool {
    if let sheets = attr(window, "AXSheets") as? [AXUIElement], !sheets.isEmpty { return true }
    return false
}

/// Recursively collects Chrome tab buttons (`AXRadioButton` with `AXTabButton` subrole) inside
/// a scroll area, tagging tabs that live alongside a nested `AXTabGroup` header as grouped.
private func collectScrollAreaTabs(
    in root: AXUIElement,
    isPinnedArea: Bool,
    maxDepth: Int = 6
) -> (tabs: [TabElement], groupHeaders: [AXUIElement]) {
    var tabs: [TabElement] = []
    var headers: [AXUIElement] = []

    func walk(_ e: AXUIElement, inGroup: Bool, depth: Int) {
        let r = role(e)
        if r == "AXRadioButton", str(e, kAXSubroleAttribute) == axTabButtonSubrole {
            tabs.append(TabElement(element: e, isPinned: isPinnedArea, isInGroup: !isPinnedArea && inGroup))
            return
        }
        if !isPinnedArea, r == "AXTabGroup" {
            headers.append(e)
            return
        }
        guard r != "AXWebArea", depth < maxDepth else { return }
        let kids = children(e)
        let groupContainer = !isPinnedArea && (inGroup || kids.contains { role($0) == "AXTabGroup" })
        for c in kids {
            walk(c, inGroup: groupContainer, depth: depth + 1)
        }
    }

    walk(root, inGroup: false, depth: 0)
    return (tabs, headers)
}

/// Fallback walker for horizontal / non-split tab strips where pinned, grouped, and ungrouped
/// tabs live inside a single `AXTabGroup`.
private func collectNonSplitTabs(in tg: AXUIElement, maxDepth: Int = 6) -> WindowTabs {
    var tabs: [TabElement] = []
    var headers: [AXUIElement] = []

    func walk(_ e: AXUIElement, inGroup: Bool, depth: Int) {
        let r = role(e)
        if r == "AXRadioButton", str(e, kAXSubroleAttribute) == axTabButtonSubrole {
            let title = tabTitle(e)
            let pinned = isPinnedTabTitle(title)
            let grouped = !pinned && (inGroup || isGroupedTabTitle(title))
            tabs.append(TabElement(element: e, isPinned: pinned, isInGroup: grouped))
            return
        }
        if r == "AXTabGroup" {
            headers.append(e)
            return
        }
        guard r != "AXWebArea", depth < maxDepth else { return }
        let kids = children(e)
        let groupContainer = inGroup || kids.contains { role($0) == "AXTabGroup" }
        for c in kids {
            walk(c, inGroup: groupContainer, depth: depth + 1)
        }
    }

    for c in children(tg) {
        walk(c, inGroup: false, depth: 0)
    }
    return WindowTabs(tabs: tabs, groupHeaders: headers)
}

/// Reads tabs from `tg`. When `includeUnpinnedArea` is false on Chrome's split vertical tab
/// strip (two `AXScrollArea`s), skips walking the unpinned scroll area entirely.
private func readTabs(inTabGroup tg: AXUIElement, includeUnpinnedArea: Bool) -> WindowTabs {
    let scrollAreas = children(tg).filter { role($0) == "AXScrollArea" }
    if scrollAreas.count >= 2 {
        let pinned = collectScrollAreaTabs(in: scrollAreas[0], isPinnedArea: true).tabs
        guard includeUnpinnedArea else {
            return WindowTabs(tabs: pinned, groupHeaders: [])
        }
        let unpinned = collectScrollAreaTabs(in: scrollAreas[1], isPinnedArea: false)
        return WindowTabs(tabs: pinned + unpinned.tabs, groupHeaders: unpinned.groupHeaders)
    }
    return collectNonSplitTabs(in: tg)
}

/// Remembers the most recently active unlocked tab per Chrome window so ⌘W on a pinned or
/// grouped tab jumps right back to what you were working on (Arc-style).
final class PinnedTabTracker {
    static let shared = PinnedTabTracker()

    private struct RememberedTab {
        let window: AXUIElement
        let tab: AXUIElement
        let title: String
    }

    private var remembered: [RememberedTab] = []
    private var lastObservedWindow: AXUIElement?
    private var lastObservedTitle: String?

    /// Called when Chrome's focused window refreshes; only inspects tabs when the focused
    /// window or its title actually changes (i.e. tab switch or navigation).
    func noteFocusedWindow(_ window: AXUIElement, title: String) {
        if let prev = lastObservedWindow, CFEqual(prev, window), lastObservedTitle == title {
            return
        }
        lastObservedWindow = window
        lastObservedTitle = title
        let lockPinned = lockPinnedTabsEnabled()
        let lockGroups = lockTabGroupsEnabled()
        guard lockPinned || lockGroups else { return }
        guard str(window, kAXSubroleAttribute) == kAXStandardWindowSubrole,
              let tg = tabGroup(in: window) else { return }

        let all = readTabs(inTabGroup: tg, includeUnpinnedArea: true).tabs
        // If a locked tab is active, keep the previously remembered unlocked tab intact.
        if all.contains(where: { $0.isLocked(lockPinned: lockPinned, lockGroups: lockGroups) && isTabSelected($0.element) }) {
            return
        }
        guard let activeUnlocked = all.first(where: {
            !$0.isLocked(lockPinned: lockPinned, lockGroups: lockGroups) && isTabSelected($0.element)
        }) else { return }
        record(window: window, tab: activeUnlocked.element, title: tabTitle(activeUnlocked.element))
    }

    func resetObservedWindow() {
        lastObservedWindow = nil
        lastObservedTitle = nil
    }

    private func record(window: AXUIElement, tab: AXUIElement, title: String) {
        remembered.removeAll { CFEqual($0.window, window) }
        remembered.insert(RememberedTab(window: window, tab: tab, title: title), at: 0)
        if remembered.count > 16 { remembered.removeLast(remembered.count - 16) }
    }

    fileprivate func lastUnlocked(for window: AXUIElement) -> (tab: AXUIElement, title: String)? {
        guard let entry = remembered.first(where: { CFEqual($0.window, window) }) else { return nil }
        return (entry.tab, entry.title)
    }
}

private func focusedStandardChromeWindow() -> AXUIElement? {
    guard let chrome = chromeApp(), chrome.isActive else { return nil }
    let app = chromeAX(chrome)
    guard let window = element(app, kAXFocusedWindowAttribute),
          str(window, kAXSubroleAttribute) == kAXStandardWindowSubrole,
          !hasOpenSheet(window) else { return nil }
    return window
}

/// A move may close the source only when a specific selected tab is known
/// to be unlocked. Missing Accessibility information means copy only.
func canCloseForMove(in window: AXUIElement) -> Bool {
    guard !hasOpenSheet(window), let group = tabGroup(in: window) else { return false }
    let selected = readTabs(inTabGroup: group, includeUnpinnedArea: true).tabs.filter { isTabSelected($0.element) }
    guard selected.count == 1, let tab = selected.first, !tabTitle(tab.element).isEmpty else { return false }
    return !tab.isLocked(lockPinned: lockPinnedTabsEnabled(), lockGroups: lockTabGroupsEnabled())
}

/// Make only the swallow/pass decision inside the event tap. In a split
/// strip, a selected pin never requires walking the regular tabs here.
private func selectedLockedTab(in group: AXUIElement, lockPinned: Bool, lockGroups: Bool) -> TabElement? {
    let areas = children(group).filter { role($0) == "AXScrollArea" }
    if areas.count >= 2 {
        if lockPinned, let pin = collectScrollAreaTabs(in: areas[0], isPinnedArea: true)
            .tabs.first(where: { isTabSelected($0.element) }) {
            return pin
        }
        guard lockGroups else { return nil }
        return collectScrollAreaTabs(in: areas[1], isPinnedArea: false)
            .tabs.first { $0.isInGroup && isTabSelected($0.element) }
    }
    return collectNonSplitTabs(in: group).tabs.first {
        $0.isLocked(lockPinned: lockPinned, lockGroups: lockGroups) && isTabSelected($0.element)
    }
}

/// Handles ⌘W on a locked tab. Return immediately after swallowing the key,
/// then choose a fallback only if the user is still on that exact tab.
func handleLockedTabCloseShortcut(isRepeat: Bool) -> Bool {
    let lockPinned = lockPinnedTabsEnabled()
    let lockGroups = lockTabGroupsEnabled()
    guard lockPinned || lockGroups,
          let window = focusedStandardChromeWindow(), let group = tabGroup(in: window),
          let active = selectedLockedTab(in: group, lockPinned: lockPinned, lockGroups: lockGroups)
    else { return false }
    if !isRepeat {
        DispatchQueue.main.async {
            redirectLockedTab(active.element, in: window)
        }
    }
    return true
}

private func redirectLockedTab(_ selected: AXUIElement, in window: AXUIElement) {
    guard let current = focusedStandardChromeWindow(), CFEqual(current, window),
          isTabSelected(selected), let group = tabGroup(in: window) else { return }
    let lockPinned = lockPinnedTabsEnabled()
    let lockGroups = lockTabGroupsEnabled()
    let allTabs = readTabs(inTabGroup: group, includeUnpinnedArea: true).tabs
    guard let active = allTabs.first(where: { CFEqual($0.element, selected) }),
          let kind = active.lockedKind(lockPinned: lockPinned, lockGroups: lockGroups) else { return }

    // A remembered element that still belongs to the strip requires no frame
    // or title reads. Use visual order only when that element is gone.
    let remembered = PinnedTabTracker.shared.lastUnlocked(for: window)
    let action: PinnedTabCloseAction
    if let remembered, let index = allTabs.firstIndex(where: {
        CFEqual($0.element, remembered.tab) && !$0.isLocked(lockPinned: lockPinned, lockGroups: lockGroups)
    }) {
        action = .switchToTab(index: index)
    } else {
        let descriptors = allTabs.enumerated().map { index, tab in
            TabItemDescriptor(index: index, isPinned: tab.isPinned, isInGroup: tab.isInGroup,
                              isSelected: CFEqual(tab.element, selected),
                              title: remembered == nil ? "" : tabTitle(tab.element),
                              frame: frame(tab.element) ?? .zero)
        }
        action = pinnedTabCloseAction(tabs: descriptors, lockPinned: lockPinned, lockGroups: lockGroups,
                                      lastActiveUnpinnedTitle: remembered?.title)
    }

    // Reading a large tree takes time. Never pull the user back after a switch.
    guard let focused = focusedStandardChromeWindow(), CFEqual(focused, window), isTabSelected(selected)
    else { return }
    let label = kind == .pinned ? "Pinned tab" : "Group tab"
    switch action {
    case .passThrough:
        return
    case .switchToTab(let index):
        guard AXUIElementPerformAction(allTabs[index].element, kAXPressAction as CFString) == .success else { return }
        overlay?.flash(name: "\(label) kept")
    case .stayLocked:
        overlay?.flash(name: "\(label) locked")
    }
    performSwitchHaptic()
}

/// Handles middle-click when Chrome is frontmost. Returns true to swallow the click if it
/// lands on a locked tab (pinned or grouped) or a tab group header.
func handleLockedTabMiddleClick(at point: CGPoint) -> Bool {
    let lockPinned = lockPinnedTabsEnabled()
    let lockGroups = lockTabGroupsEnabled()
    guard lockPinned || lockGroups else { return false }

    let winFrame = overlay?.lastWindowFrame ?? focusedStandardChromeWindow().flatMap(frame)
    let sidebarFrame = overlay?.lastSidebarFrame
    guard shouldInspectTabStripForMiddleClick(point: point, windowFrame: winFrame, sidebarFrame: sidebarFrame) else {
        return false
    }
    guard let window = focusedStandardChromeWindow(),
          let tg = tabGroup(in: window) else { return false }

    let windowTabs = readTabs(inTabGroup: tg, includeUnpinnedArea: lockGroups)
    let lockedOnly = windowTabs.tabs.filter { $0.isLocked(lockPinned: lockPinned, lockGroups: lockGroups) }
    guard !lockedOnly.isEmpty || (lockGroups && !windowTabs.groupHeaders.isEmpty) else {
        return false
    }

    let descriptors = lockedOnly.enumerated().map { idx, tab in
        TabItemDescriptor(
            index: idx,
            isPinned: tab.isPinned,
            isInGroup: tab.isInGroup,
            isSelected: false,
            title: "",
            frame: frame(tab.element) ?? .zero
        )
    }
    let headerFrames = lockGroups ? windowTabs.groupHeaders.compactMap(frame) : []
    guard let hitKind = lockedTabMiddleClickKind(
        at: point,
        tabs: descriptors,
        groupHeaderFrames: headerFrames,
        lockPinned: lockPinned,
        lockGroups: lockGroups
    ) else { return false }

    let flashLabel = hitKind == .pinned ? "Pinned tab locked" : "Tab group locked"
    DispatchQueue.main.async {
        performSwitchHaptic()
        overlay?.flash(name: flashLabel)
        log("blocked middle-click on \(hitKind == .pinned ? "pinned tab" : "tab group")")
    }
    return true
}

// Arc-style pinned tab protection for Google Chrome via Accessibility.
// Intercepts ⌘W on an active pinned tab to jump to another tab instead of closing it,
// blocks middle-click closing on pinned tabs, and keeps pinned tabs open during Move Tab.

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

/// Recursively collects Chrome tab buttons (`AXRadioButton` with `AXTabButton` subrole).
private func collectTabButtons(in root: AXUIElement, maxDepth: Int = 6) -> [AXUIElement] {
    var result: [AXUIElement] = []
    func walk(_ e: AXUIElement, depth: Int) {
        let r = role(e)
        if r == "AXRadioButton", str(e, kAXSubroleAttribute) == axTabButtonSubrole {
            result.append(e)
            return
        }
        guard r != "AXWebArea", depth < maxDepth else { return }
        for c in children(e) {
            walk(c, depth: depth + 1)
        }
    }
    walk(root, depth: 0)
    return result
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

/// Partitioned tab elements inside a Chrome window's tab strip.
private struct WindowTabs {
    let pinned: [AXUIElement]
    let unpinned: [AXUIElement]
}

/// Reads tabs from `tg`; when `includeUnpinned` is false and the window uses Chrome's
/// split vertical tab strip (two `AXScrollArea`s), skips walking the unpinned scroll area.
private func readTabs(inTabGroup tg: AXUIElement, includeUnpinned: Bool) -> WindowTabs {
    let scrollAreas = children(tg).filter { role($0) == "AXScrollArea" }
    if scrollAreas.count >= 2 {
        let pinned = collectTabButtons(in: scrollAreas[0])
        let unpinned = includeUnpinned ? collectTabButtons(in: scrollAreas[1]) : []
        return WindowTabs(pinned: pinned, unpinned: unpinned)
    }
    // Horizontal / non-split tab strip fallback.
    let all = collectTabButtons(in: tg)
    var pinned: [AXUIElement] = []
    var unpinned: [AXUIElement] = []
    for tab in all {
        if isPinnedTabTitle(tabTitle(tab)) {
            pinned.append(tab)
        } else {
            unpinned.append(tab)
        }
    }
    return WindowTabs(pinned: pinned, unpinned: unpinned)
}

private func readWindowTabs(in window: AXUIElement, includeUnpinned: Bool) -> WindowTabs? {
    guard let tg = tabGroup(in: window) else { return nil }
    return readTabs(inTabGroup: tg, includeUnpinned: includeUnpinned)
}

/// Remembers the most recently active unpinned tab per Chrome window so ⌘W on a pinned tab
/// jumps right back to what you were working on (Arc-style).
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
        guard lockPinnedTabsEnabled() else { return }
        guard str(window, kAXSubroleAttribute) == kAXStandardWindowSubrole else { return }

        guard let tabs = readWindowTabs(in: window, includeUnpinned: true) else { return }
        if tabs.pinned.contains(where: isTabSelected) { return }
        guard let activeUnpinned = tabs.unpinned.first(where: isTabSelected) else { return }
        record(window: window, tab: activeUnpinned, title: tabTitle(activeUnpinned))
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

    fileprivate func lastUnpinned(for window: AXUIElement) -> (tab: AXUIElement, title: String)? {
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

/// Returns true if the focused Chrome window's active tab is currently pinned.
func isFocusedTabPinned() -> Bool {
    guard let window = focusedStandardChromeWindow(),
          let tabs = readWindowTabs(in: window, includeUnpinned: false) else { return false }
    return tabs.pinned.contains(where: isTabSelected)
}

/// Handles ⌘W when Chrome is frontmost. Returns true to swallow the keystroke (protecting
/// the pinned tab and switching to another tab Arc-style), or false to let Chrome handle ⌘W.
func handlePinnedTabCloseShortcut(isRepeat: Bool) -> Bool {
    guard let window = focusedStandardChromeWindow(),
          let tg = tabGroup(in: window) else { return false }
    let scrollAreas = children(tg).filter { role($0) == "AXScrollArea" }
    let full: WindowTabs
    if scrollAreas.count >= 2 {
        let pinned = collectTabButtons(in: scrollAreas[0])
        guard pinned.contains(where: isTabSelected) else { return false }
        // Swallow key autorepeat while on a pinned tab so holding ⌘W can't close or thrash tabs.
        if isRepeat { return true }
        full = WindowTabs(pinned: pinned, unpinned: collectTabButtons(in: scrollAreas[1]))
    } else {
        let candidate = readTabs(inTabGroup: tg, includeUnpinned: true)
        guard candidate.pinned.contains(where: isTabSelected) else { return false }
        if isRepeat { return true }
        full = candidate
    }
    let allElements = full.pinned + full.unpinned
    var descriptors: [TabItemDescriptor] = []
    descriptors.reserveCapacity(allElements.count)
    for (i, tab) in full.pinned.enumerated() {
        descriptors.append(TabItemDescriptor(
            index: i, isPinned: true, isSelected: isTabSelected(tab),
            title: tabTitle(tab), frame: frame(tab) ?? .zero
        ))
    }
    let offset = full.pinned.count
    for (i, tab) in full.unpinned.enumerated() {
        descriptors.append(TabItemDescriptor(
            index: offset + i, isPinned: false, isSelected: isTabSelected(tab),
            title: tabTitle(tab), frame: frame(tab) ?? .zero
        ))
    }

    let remembered = PinnedTabTracker.shared.lastUnpinned(for: window)
    let rememberedIndex = remembered.flatMap { rem in
        full.unpinned.firstIndex(where: { CFEqual($0, rem.tab) }).map { offset + $0 }
    }
    let action = pinnedTabCloseAction(
        tabs: descriptors,
        lastActiveUnpinnedIndex: rememberedIndex,
        lastActiveUnpinnedTitle: remembered?.title
    )

    switch action {
    case .passThrough:
        return false
    case .switchToTab(let targetIndex):
        let targetElement = allElements[targetIndex]
        let targetTitle = descriptors[targetIndex].title
        DispatchQueue.main.async {
            AXUIElementPerformAction(targetElement, kAXPressAction as CFString)
            performSwitchHaptic()
            overlay?.flash(name: "Pinned tab kept")
            log("pinned tab kept on ⌘W -> switched to \(targetTitle)")
        }
        return true
    case .stayLocked:
        DispatchQueue.main.async {
            performSwitchHaptic()
            overlay?.flash(name: "Pinned tab locked")
            log("pinned tab locked on ⌘W (only tab in window)")
        }
        return true
    }
}

/// Handles middle-click when Chrome is frontmost. Returns true to swallow the click if it
/// lands on a pinned tab in the tab strip.
func handlePinnedTabMiddleClick(at point: CGPoint) -> Bool {
    let winFrame = overlay?.lastWindowFrame ?? focusedStandardChromeWindow().flatMap(frame)
    let sidebarFrame = overlay?.lastSidebarFrame
    guard shouldInspectTabStripForMiddleClick(point: point, windowFrame: winFrame, sidebarFrame: sidebarFrame) else {
        return false
    }
    guard let window = focusedStandardChromeWindow(),
          let tabs = readWindowTabs(in: window, includeUnpinned: false),
          !tabs.pinned.isEmpty else {
        return false
    }
    let descriptors = tabs.pinned.enumerated().map { idx, tab in
        TabItemDescriptor(
            index: idx, isPinned: true, isSelected: false,
            title: "", frame: frame(tab) ?? .zero
        )
    }
    guard isMiddleClickOnPinnedTab(at: point, tabs: descriptors) else { return false }
    DispatchQueue.main.async {
        performSwitchHaptic()
        overlay?.flash(name: "Pinned tab locked")
        log("blocked middle-click on pinned tab")
    }
    return true
}

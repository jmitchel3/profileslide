import CoreGraphics
import Foundation

/// Why a tab is protected against accidental close.
enum LockedTabKind: Equatable {
    case pinned
    case tabGroup
}

/// Pure descriptor of a Chrome tab in a window's tab strip.
struct TabItemDescriptor: Equatable {
    let index: Int
    let isPinned: Bool
    let isInGroup: Bool
    let isSelected: Bool
    let title: String
    let frame: CGRect

    init(
        index: Int,
        isPinned: Bool,
        isInGroup: Bool = false,
        isSelected: Bool,
        title: String,
        frame: CGRect
    ) {
        self.index = index
        self.isPinned = isPinned
        self.isInGroup = isInGroup
        self.isSelected = isSelected
        self.title = title
        self.frame = frame
    }

    func lockedKind(lockPinned: Bool, lockGroups: Bool) -> LockedTabKind? {
        if lockPinned && isPinned { return .pinned }
        if lockGroups && isInGroup { return .tabGroup }
        return nil
    }

    func isLocked(lockPinned: Bool, lockGroups: Bool) -> Bool {
        lockedKind(lockPinned: lockPinned, lockGroups: lockGroups) != nil
    }
}

/// Decision for pressing ⌘W while Chrome is frontmost.
enum PinnedTabCloseAction: Equatable {
    /// Active tab is not locked (or unknown); pass ⌘W through to Chrome.
    case passThrough
    /// Active tab is locked; swallow ⌘W and activate the tab at `index`.
    case switchToTab(index: Int)
    /// Active tab is the only tab in the window and is locked; swallow ⌘W and stay put.
    case stayLocked
}

/// Fallback heuristic for non-split (e.g., horizontal) tab strips where pinned and unpinned
/// tabs share a single container. Chromium appends " - Pinned" (optionally followed by
/// status segments such as " - High memory usage - ...").
func isPinnedTabTitle(_ title: String) -> Bool {
    title.hasSuffix(" - Pinned") || title.contains(" - Pinned - ")
}

/// Fallback heuristic for detecting tabs inside a Chrome Tab Group from their AX title/description.
/// Chromium appends " - Part of group <Name>" or " - Part of unnamed group" (optionally followed
/// by status segments such as " - Inactive tab - ...").
func isGroupedTabTitle(_ title: String) -> Bool {
    title.contains(" - Part of group ")
        || title.hasSuffix(" - Part of unnamed group")
        || title.contains(" - Part of unnamed group - ")
}

/// Visual reading order for tabs: row-major (bucketed vertically so slight pixel jitter in a
/// pinned grid row doesn't scramble left-to-right order), then left-to-right, then original order.
private func visualTabOrder(_ a: TabItemDescriptor, _ b: TabItemDescriptor) -> Bool {
    let rowA = Int((a.frame.minY / 8).rounded())
    let rowB = Int((b.frame.minY / 8).rounded())
    if rowA != rowB { return rowA < rowB }
    if abs(a.frame.minX - b.frame.minX) > 1 { return a.frame.minX < b.frame.minX }
    return a.index < b.index
}

/// Arc-style ⌘W behavior for locked tabs (pinned tabs and/or tabs inside tab groups):
/// 1. If the active tab is not locked, pass ⌘W through to Chrome.
/// 2. If unlocked tabs exist, jump back to the last active unlocked tab (by index or title),
///    otherwise the first unlocked tab in visual order.
/// 3. If all tabs are locked and there are at least two, cycle to the next locked tab in visual order
///    (preferring visible tabs with non-zero frames when collapsed groups exist).
/// 4. If the active locked tab is the sole tab in the window, keep it open without closing.
func pinnedTabCloseAction(
    tabs: [TabItemDescriptor],
    lockPinned: Bool = true,
    lockGroups: Bool = false,
    lastActiveUnpinnedIndex: Int? = nil,
    lastActiveUnpinnedTitle: String? = nil
) -> PinnedTabCloseAction {
    guard let active = tabs.first(where: \.isSelected),
          active.isLocked(lockPinned: lockPinned, lockGroups: lockGroups) else {
        return .passThrough
    }

    let unlocked = tabs
        .filter { !$0.isLocked(lockPinned: lockPinned, lockGroups: lockGroups) }
        .sorted(by: visualTabOrder)
    if !unlocked.isEmpty {
        if let idx = lastActiveUnpinnedIndex,
           let remembered = unlocked.first(where: { $0.index == idx }) {
            return .switchToTab(index: remembered.index)
        }
        if let title = lastActiveUnpinnedTitle, !title.isEmpty,
           let remembered = unlocked.first(where: { $0.title == title }) {
            return .switchToTab(index: remembered.index)
        }
        return .switchToTab(index: unlocked[0].index)
    }

    let locked = tabs
        .filter { $0.isLocked(lockPinned: lockPinned, lockGroups: lockGroups) }
        .sorted(by: visualTabOrder)
    let visibleLocked = locked.filter { $0.index == active.index || ($0.frame.width > 0 && $0.frame.height > 0) }
    let cyclePool = visibleLocked.count > 1 ? visibleLocked : locked
    if cyclePool.count > 1, let pos = cyclePool.firstIndex(where: { $0.index == active.index }) {
        let next = cyclePool[(pos + 1) % cyclePool.count]
        return .switchToTab(index: next.index)
    }

    return .stayLocked
}

/// Fast geometric gate so middle-clicking links in web pages never triggers AX IPC.
func shouldInspectTabStripForMiddleClick(
    point: CGPoint,
    windowFrame: CGRect?,
    sidebarFrame: CGRect?
) -> Bool {
    if let wf = windowFrame, !wf.contains(point) { return false }
    if let sf = sidebarFrame {
        return sf.insetBy(dx: -4, dy: -4).contains(point)
    }
    if let wf = windowFrame {
        // Horizontal tab bar band at the top of the window when vertical sidebar isn't detected.
        return point.y <= wf.minY + 90
    }
    return false
}

/// Returns the lock kind when a middle-click lands on a locked tab or (when `lockGroups` is on)
/// on a tab group header frame.
func lockedTabMiddleClickKind(
    at point: CGPoint,
    tabs: [TabItemDescriptor],
    groupHeaderFrames: [CGRect] = [],
    lockPinned: Bool = true,
    lockGroups: Bool = false
) -> LockedTabKind? {
    for tab in tabs {
        guard let kind = tab.lockedKind(lockPinned: lockPinned, lockGroups: lockGroups),
              tab.frame.width > 0, tab.frame.height > 0,
              tab.frame.contains(point) else { continue }
        return kind
    }
    if lockGroups, groupHeaderFrames.contains(where: { $0.width > 0 && $0.height > 0 && $0.contains(point) }) {
        return .tabGroup
    }
    return nil
}

/// Backwards-compatible convenience check for middle-clicking a pinned tab.
func isMiddleClickOnPinnedTab(at point: CGPoint, tabs: [TabItemDescriptor]) -> Bool {
    lockedTabMiddleClickKind(at: point, tabs: tabs, lockPinned: true, lockGroups: false) == .pinned
}

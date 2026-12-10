import CoreGraphics
import Foundation

/// Pure descriptor of a Chrome tab in a window's tab strip.
struct TabItemDescriptor: Equatable {
    let index: Int
    let isPinned: Bool
    let isSelected: Bool
    let title: String
    let frame: CGRect
}

/// Decision for pressing ⌘W while Chrome is frontmost.
enum PinnedTabCloseAction: Equatable {
    /// Active tab is not pinned (or unknown); pass ⌘W through to Chrome.
    case passThrough
    /// Active tab is pinned; swallow ⌘W and activate the tab at `index`.
    case switchToTab(index: Int)
    /// Active tab is the only tab in the window and is pinned; swallow ⌘W and stay put.
    case stayLocked
}

/// Fallback heuristic for non-split (e.g., horizontal) tab strips where pinned and unpinned
/// tabs share a single container. Chromium appends " - Pinned" (optionally followed by
/// status segments such as " - High memory usage - ...").
func isPinnedTabTitle(_ title: String) -> Bool {
    title.hasSuffix(" - Pinned") || title.contains(" - Pinned - ")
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

/// Arc-style ⌘W behavior for pinned tabs:
/// 1. If the active tab is not pinned, pass ⌘W through to Chrome.
/// 2. If unpinned tabs exist, jump back to the last active unpinned tab (by index or title),
///    otherwise the first unpinned tab in visual order.
/// 3. If only pinned tabs exist and there are at least two, cycle to the next pinned tab.
/// 4. If the active pinned tab is the sole tab in the window, keep it open without closing.
func pinnedTabCloseAction(
    tabs: [TabItemDescriptor],
    lastActiveUnpinnedIndex: Int? = nil,
    lastActiveUnpinnedTitle: String? = nil
) -> PinnedTabCloseAction {
    guard let active = tabs.first(where: \.isSelected), active.isPinned else {
        return .passThrough
    }

    let unpinned = tabs.filter { !$0.isPinned }.sorted(by: visualTabOrder)
    if !unpinned.isEmpty {
        if let idx = lastActiveUnpinnedIndex,
           let remembered = unpinned.first(where: { $0.index == idx }) {
            return .switchToTab(index: remembered.index)
        }
        if let title = lastActiveUnpinnedTitle, !title.isEmpty,
           let remembered = unpinned.first(where: { $0.title == title }) {
            return .switchToTab(index: remembered.index)
        }
        return .switchToTab(index: unpinned[0].index)
    }

    let pinned = tabs.filter(\.isPinned).sorted(by: visualTabOrder)
    if pinned.count > 1, let pos = pinned.firstIndex(where: { $0.index == active.index }) {
        let next = pinned[(pos + 1) % pinned.count]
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

/// Returns true when a middle-click point lands inside any pinned tab's AX frame.
func isMiddleClickOnPinnedTab(at point: CGPoint, tabs: [TabItemDescriptor]) -> Bool {
    tabs.contains { tab in
        tab.isPinned && tab.frame.width > 0 && tab.frame.height > 0 && tab.frame.contains(point)
    }
}

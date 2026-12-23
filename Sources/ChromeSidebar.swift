import Cocoa

/// The vertical tab strip: a sidebar-shaped AXTabGroup, or (Chrome 159+, which sizes the tab group
/// to its tabs) the sidebar-shaped column holding the tab group and the New Tab button.
func isTabStrip(_ e: AXUIElement, windowFrame wf: CGRect) -> Bool {
    guard let r = role(e), r == "AXTabGroup" || r == "AXGroup",
          let f = frame(e), isSidebarFrame(f, in: wf) else { return false }
    return r == "AXTabGroup" || children(e).contains { role($0) == "AXTabGroup" }
}

func isSidebarFrame(_ f: CGRect, in wf: CGRect) -> Bool {
    f.height > wf.height * 0.5 && f.width > 0 && f.width < wf.width * 0.6
}

func findTabStrip(in window: AXUIElement) -> AXUIElement? {
    guard let wf = frame(window) else { return nil }
    var level = [window]
    for _ in 0..<8 {
        var next: [AXUIElement] = []
        for e in level {
            for c in children(e) {
                if isTabStrip(c, windowFrame: wf) { return c }
                if role(c) != "AXWebArea" { next.append(c) }
            }
        }
        level = next
    }
    return nil
}

/// Chrome 159+ lays empty full-height groups over the sidebar, so hits land on a sibling of the tab
/// column rather than inside it. Accept the sidebar container when its tab column covers the point.
func containsTabStrip(_ e: AXUIElement, at p: CGPoint, windowFrame wf: CGRect) -> Bool {
    guard role(e) == "AXGroup", let f = frame(e), isSidebarFrame(f, in: wf) else { return false }
    return children(e).contains { c in
        guard let cf = frame(c), cf.contains(p) else { return false }
        return isTabStrip(c, windowFrame: wf)
    }
}

struct DotsPlacement: Equatable {
    let maxY: CGFloat
    let compact: Bool
}

/// Where the dots' panel ends, in top-left coordinates. A full tab list pushes the New Tab button to
/// the bottom of the sidebar, so slim dots go in the gap below it. Above it they would cover tabs.
func dotsPlacement(sidebar f: CGRect, window wf: CGRect, newTab: CGRect?) -> DotsPlacement {
    let regular = DotsPlacement(maxY: f.maxY - 10, compact: false)
    guard let newTab, newTab.maxY > regular.maxY - 36 else { return regular }
    if wf.maxY - newTab.maxY >= 20 { return DotsPlacement(maxY: wf.maxY - 1, compact: true) }
    return DotsPlacement(maxY: newTab.minY - 8, compact: false)
}

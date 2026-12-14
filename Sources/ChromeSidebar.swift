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

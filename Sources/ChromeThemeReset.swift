import Cocoa

/// Chrome owns the theme. Press only its theme-specific control, never the
/// browser-wide Reset settings action or a similarly named button on a site.
enum ChromeThemeReset {
    static let appearance = "chrome://settings/appearance"

    private static func isAppearance(_ area: AXUIElement) -> Bool {
        let value = attr(area, kAXURLAttribute)
        let url = (value as? URL)?.absoluteString ?? (value as? String)
        return url == appearance || url == appearance + "/"
    }

    /// Search browser chrome first, skipping the tab list and stopping at
    /// document boundaries. Only descend into the verified settings page.
    private static func find(in root: AXUIElement, role target: String,
                             matching predicate: (AXUIElement) -> Bool) -> AXUIElement? {
        var queue = [root]
        var index = 0
        while index < queue.count && index < 300 {
            let item = queue[index]
            index += 1
            guard let kind = role(item) else { continue }
            if kind == target && predicate(item) { return item }
            if kind == "AXTabGroup" || kind == "AXToolbar" || kind == "AXButton" { continue }
            if kind == "AXWebArea" && index != 1 { continue }
            queue.append(contentsOf: children(item))
        }
        return nil
    }

    static func press(in window: AXUIElement, stillSelected: () -> Bool) -> Bool {
        guard let area = find(in: window, role: "AXWebArea", matching: isAppearance),
              let button = find(in: area, role: "AXButton", matching: { item in
                  str(item, "AXDOMIdentifier") == "useDefault" ||
                  str(item, kAXTitleAttribute) == "Reset to default theme" ||
                  str(item, kAXDescriptionAttribute) == "Reset to default theme"
              }),
              attr(button, kAXEnabledAttribute) as? Bool == true,
              isAppearance(area), stillSelected() else { return false }
        return AXUIElementPerformAction(button, kAXPressAction as CFString) == .success
    }
}

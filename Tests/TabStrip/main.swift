import Cocoa

// Exercise the real tree traversal and shortcut handler against a local AX
// tree. No system events, Accessibility permission or running Chrome needed.
final class AXUIElement: NSObject {
    let kind: String
    var kids: [AXUIElement]
    var selected = false
    var title = "Tab"
    var url: URL?
    var identifier: String?
    var enabled = true
    var rect = CGRect(x: 0, y: 0, width: 120, height: 30)

    init(_ kind: String, _ kids: [AXUIElement] = []) {
        self.kind = kind
        self.kids = kids
    }
}

struct Chrome { let isActive: Bool }
struct Overlay {
    var window: AXUIElement?
    var tabStrip: AXUIElement?
    var lastWindowFrame: CGRect?
    var lastSidebarFrame: CGRect?
    func flash(name: String) { }
}

var overlay: Overlay?
var active = true
var focused: AXUIElement?
var reads = 0
var presses: [AXUIElement] = []
var pinned = true
var grouped = true
func chromeApp() -> Chrome? { Chrome(isActive: active) }
func chromeAX(_ chrome: Chrome) -> AXUIElement { AXUIElement("AXApplication") }
func lockPinnedTabsEnabled() -> Bool { pinned }
func lockTabGroupsEnabled() -> Bool { grouped }
func performSwitchHaptic() { }
func log(_ message: String) { }

func children(_ e: AXUIElement) -> [AXUIElement] { reads += 1; return e.kids }
func role(_ e: AXUIElement) -> String? { reads += 1; return e.kind }
func frame(_ e: AXUIElement) -> CGRect? { reads += 2; return e.rect }
func element(_ e: AXUIElement, _ name: String) -> AXUIElement? {
    reads += 1
    return name == kAXFocusedWindowAttribute ? focused : nil
}
func str(_ e: AXUIElement, _ name: String) -> String? {
    reads += 1
    switch name {
    case kAXSubroleAttribute: return e.kind == "AXWindow" ? kAXStandardWindowSubrole : "AXTabButton"
    case kAXTitleAttribute: return e.title
    case "AXDOMIdentifier": return e.identifier
    default: return nil
    }
}
func attr(_ e: AXUIElement, _ name: String) -> Any? {
    reads += 1
    switch name {
    case kAXSelectedAttribute: return e.selected
    case kAXURLAttribute: return e.url
    case kAXEnabledAttribute: return e.enabled
    case kAXValueAttribute: return e.selected ? 1 : 0
    default: return nil
    }
}
@discardableResult
func AXUIElementPerformAction(_ e: AXUIElement, _ action: CFString) -> AXError {
    precondition(action as String == kAXPressAction)
    presses.append(e)
    return .success
}

// Defer the main-queue work deterministically so focus changes can be replayed.
final class DispatchQueue {
    static let main = DispatchQueue()
    private var work: [() -> Void] = []
    func async(_ body: @escaping () -> Void) { work.append(body) }
    func drain() {
        while !work.isEmpty { work.removeFirst()() }
    }
}

func window(_ pins: [AXUIElement], _ rest: [AXUIElement]) -> AXUIElement {
    let strip = AXUIElement("AXTabGroup", [AXUIElement("AXScrollArea", pins), AXUIElement("AXScrollArea", rest)])
    return AXUIElement("AXWindow", [strip])
}

for count in [10, 100, 500] {
    let selected = AXUIElement("AXRadioButton")
    selected.selected = true
    let others = (1..<count).map { _ in AXUIElement("AXRadioButton") }
    focused = window([selected], others)
    presses = []
    reads = 0
    precondition(handleLockedTabCloseShortcut(isRepeat: false))
    print("Pinned shortcut, \(count) tabs, \(reads) synchronous AX attribute requests")
    let synchronousReads = reads
    DispatchQueue.main.drain()
    precondition(presses == [others[0]] && synchronousReads > 0 && synchronousReads < 32)
}

// A nested tab group shares a parent with its header. Unlocking groups
// keeps pins protected, and no selection means a move must keep the source.
let pin = AXUIElement("AXRadioButton")
let first = AXUIElement("AXRadioButton")
let previous = AXUIElement("AXRadioButton")
let groupedTab = AXUIElement("AXRadioButton")
let header = AXUIElement("AXTabGroup")
let group = AXUIElement("AXGroup", [header, groupedTab])
let fixture = window([pin], [first, previous, group])
focused = fixture
presses = []
precondition(!canCloseForMove(in: fixture))
previous.selected = true
precondition(canCloseForMove(in: fixture))
precondition(!handleLockedTabCloseShortcut(isRepeat: false))
PinnedTabTracker.shared.noteFocusedWindow(fixture, title: "Previous")
previous.selected = false
groupedTab.selected = true
precondition(!canCloseForMove(in: fixture))
precondition(handleLockedTabCloseShortcut(isRepeat: false) && presses.isEmpty)
DispatchQueue.main.drain()
precondition(presses == [previous])
grouped = false
precondition(canCloseForMove(in: fixture))
precondition(!handleLockedTabCloseShortcut(isRepeat: false))
groupedTab.selected = false
pin.selected = true
precondition(!canCloseForMove(in: fixture))
grouped = true
presses = []

// A focus or selection change while the redirect is queued cancels it.
precondition(handleLockedTabCloseShortcut(isRepeat: false))
active = false
DispatchQueue.main.drain()
precondition(presses.isEmpty)
active = true
precondition(handleLockedTabCloseShortcut(isRepeat: false))
focused = window([], [AXUIElement("AXRadioButton")])
DispatchQueue.main.drain()
precondition(presses.isEmpty)
focused = fixture
precondition(handleLockedTabCloseShortcut(isRepeat: false))
pin.selected = false
previous.selected = true
DispatchQueue.main.drain()
precondition(presses.isEmpty)
pin.selected = true
precondition(!canCloseForMove(in: fixture)) // multiple selections
previous.selected = false
precondition(handleLockedTabCloseShortcut(isRepeat: true))
DispatchQueue.main.drain()
precondition(presses.isEmpty)
print("Group detection, remembered tabs, Move lock and focus revalidation checks passed")


// A one-piece strip uses Chrome's title suffixes. Missing titles are unsafe for Move.
let horizontal = AXUIElement("AXRadioButton")
horizontal.selected = true
horizontal.title = "Docs - Pinned"
let regular = AXUIElement("AXRadioButton")
let single = AXUIElement("AXWindow", [AXUIElement("AXTabGroup", [horizontal, regular])])
focused = single
precondition(!canCloseForMove(in: single))
precondition(handleLockedTabCloseShortcut(isRepeat: false))
DispatchQueue.main.drain()
precondition(presses == [regular])
horizontal.title = "Docs - Part of group Project"
precondition(!canCloseForMove(in: single))
horizontal.title = ""
precondition(!canCloseForMove(in: single))
horizontal.title = "Docs"
precondition(canCloseForMove(in: single))

// Group headers are protected too. A click in page content never traverses the strip.
focused = fixture
overlay = Overlay(window: fixture, tabStrip: fixture.kids.first,
                  lastWindowFrame: CGRect(x: 0, y: 0, width: 1200, height: 900),
                  lastSidebarFrame: CGRect(x: 0, y: 0, width: 220, height: 900))
header.rect = CGRect(x: 0, y: 160, width: 220, height: 25)
reads = 0
precondition(!handleLockedTabMiddleClick(at: CGPoint(x: 400, y: 160)) && reads == 0)
precondition(handleLockedTabMiddleClick(at: CGPoint(x: 70, y: 165)))
grouped = false
precondition(!handleLockedTabMiddleClick(at: CGPoint(x: 70, y: 165)))
DispatchQueue.main.drain()
print("Non-split tab, group header and page click checks passed")

// Chrome 159 can size the tab group to a short list and put an empty group
// over the column. Never traverse a web page looking for a substitute.
let shortStrip = AXUIElement("AXTabGroup")
shortStrip.rect = CGRect(x: 0, y: 70, width: 220, height: 100)
let column = AXUIElement("AXGroup", [shortStrip, AXUIElement("AXButton")])
column.rect = CGRect(x: 0, y: 0, width: 220, height: 900)
let cover = AXUIElement("AXGroup")
cover.rect = column.rect
let outer = AXUIElement("AXGroup", [cover, column])
outer.rect = column.rect
let host = AXUIElement("AXWindow", [outer])
host.rect = CGRect(x: 0, y: 0, width: 1200, height: 900)
precondition(findTabStrip(in: host) === column)
precondition(containsTabStrip(outer, at: CGPoint(x: 100, y: 500), windowFrame: host.rect))
precondition(!containsTabStrip(outer, at: CGPoint(x: 400, y: 500), windowFrame: host.rect))
host.kids = [AXUIElement("AXWebArea", [column])]
precondition(findTabStrip(in: host) == nil)
print("Short Chrome sidebar, overlapping sibling and web content checks passed")

// Dots stay at the bottom until the New Tab button reaches them, then go below it, clear of the tabs.
let sidebarRect = CGRect(x: 0, y: 79, width: 240, height: 1026)
let chromeRect = CGRect(x: 0, y: 33, width: 1728, height: 1084)
func newTab(_ y: CGFloat) -> CGRect { CGRect(x: 12, y: y, width: 216, height: 32) }
let atBottom = DotsPlacement(maxY: 1095, compact: false)
precondition(dotsPlacement(sidebar: sidebarRect, window: chromeRect, newTab: nil) == atBottom)
precondition(dotsPlacement(sidebar: sidebarRect, window: chromeRect, newTab: newTab(1020)) == atBottom)
precondition(dotsPlacement(sidebar: sidebarRect, window: chromeRect, newTab: newTab(1064))
    == DotsPlacement(maxY: 1116, compact: true))
// A Chrome layout with no gap below the button keeps the dots above it.
precondition(dotsPlacement(sidebar: sidebarRect, window: sidebarRect, newTab: newTab(1064))
    == DotsPlacement(maxY: 1056, compact: false))
print("Profile dots placement checks passed")

// Theme reset is scoped to Chrome's own Appearance document and exact
// control, including when a page contains a misleadingly named button.
let themeButton = AXUIElement("AXButton")
themeButton.title = "Reset to default theme"
let appearance = AXUIElement("AXWebArea", [AXUIElement("AXGroup", [themeButton])])
let themeWindow = AXUIElement("AXWindow", [AXUIElement("AXGroup", [appearance])])
presses = []
for address in ["https://example.com", "chrome://settings/reset", "chrome://settings/appearanceFake"] {
    appearance.url = URL(string: address)
    precondition(!ChromeThemeReset.press(in: themeWindow) { true })
}
appearance.url = URL(string: ChromeThemeReset.appearance)
let nestedPage = AXUIElement("AXWindow", [AXUIElement("AXWebArea", [appearance])])
precondition(!ChromeThemeReset.press(in: nestedPage) { true })
precondition(!ChromeThemeReset.press(in: themeWindow) { false })
themeButton.enabled = false
precondition(!ChromeThemeReset.press(in: themeWindow) { true })
themeButton.enabled = true
themeButton.title = "Reset settings"
precondition(!ChromeThemeReset.press(in: themeWindow) { true })
precondition(presses.isEmpty)
themeButton.title = "Reset to default theme"
precondition(ChromeThemeReset.press(in: themeWindow) { true })
precondition(presses == [themeButton])
themeButton.title = "Localized button label"
themeButton.identifier = "useDefault"
precondition(ChromeThemeReset.press(in: themeWindow) { true })
precondition(presses == [themeButton, themeButton])
print("Chrome Appearance URL, theme button identity, focus and disabled control checks passed")

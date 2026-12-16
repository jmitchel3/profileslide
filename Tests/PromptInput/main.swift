import Cocoa

// Exercise the event-tap handlers without posting any input to the desktop.
struct Browser { var isActive = true }
var chromeActive = true
func chromeApp() -> Browser? { Browser(isActive: chromeActive) }
var prefs = AppPreferences()
func preferences() -> AppPreferences { prefs }
var recording = false
func isRecordingShortcut() -> Bool { recording }
var canReplace = true
func canReplaceNewTab() -> Bool { canReplace }
var previousCount = 0
func switchToPreviousProfile() { previousCount += 1 }
var pinnedTabsLocked = true
var tabGroupsLocked = true
func lockPinnedTabsEnabled() -> Bool { pinnedTabsLocked }
func lockTabGroupsEnabled() -> Bool { tabGroupsLocked }
var activeTabIsLocked = false
var lockedCloseCalls: [Bool] = []
func handleLockedTabCloseShortcut(isRepeat: Bool) -> Bool {
    lockedCloseCalls.append(isRepeat)
    return activeTabIsLocked
}
var middleClickHitsLocked = false
var lockedMiddleClickPoints: [CGPoint] = []
func handleLockedTabMiddleClick(at point: CGPoint) -> Bool {
    lockedMiddleClickPoints.append(point)
    return middleClickHitsLocked
}
struct TestProfile { let dir: String }
var testDirs = ["Work", "Home"]
func orderedProfiles() -> [TestProfile] { testDirs.map(TestProfile.init) }

var switchedDirections: [Int] = []
func switchProfile(direction: Int) { switchedDirections.append(direction) }

final class OpenPrompt {
    static let shared = OpenPrompt()
    var isVisible = false
    var confirmations = 0
    var clickInside = false
    func dismiss() { isVisible = false }
    func confirm() { confirmations += 1; dismiss() }
    func receivesMouseDown(_ event: CGEvent) -> Bool { isVisible && clickInside }
}

final class QuickSwitcher {
    static let shared = QuickSwitcher()
    var isVisible = false
    var clickInside = false
    var lastGlobal: Bool?
    var selectionMoves: [Int] = []
    var query = ""
    var confirmedMoveTab: Bool?
    var newTabCount = 0
    var webCount = 0
    var allSelected = false
    func showForNewTab() { newTabCount += 1; isVisible = true }
    func selectAll() { allSelected = true }
    func confirmWebAction() { webCount += 1; dismiss() }
    func toggle(global: Bool) { lastGlobal = global; isVisible.toggle() }
    func dismiss() { isVisible = false }
    func moveSelection(by delta: Int) { selectionMoves.append(delta) }
    func appendText(_ text: String) { query.append(text) }
    func backspace() { if !query.isEmpty { query.removeLast() } }
    func confirmSelection(moveTab: Bool = false) { confirmedMoveTab = moveTab; dismiss() }
    func receivesMouseDown(_ event: CGEvent) -> Bool { isVisible && clickInside }
}

var selectedDir: String?
var selectedKey: String?
func selectProfile(at index: Int, in profiles: [TestProfile], pressed: KeyChord?) {
    selectedKey = pressed?.label
    selectedDir = profiles[index].dir
    OpenPrompt.shared.isVisible = true
}

func key(_ code: CGKeyCode, _ flags: CGEventFlags = []) -> CGEvent {
    let event = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: true)!
    event.flags = flags
    return event
}

let prompt = OpenPrompt.shared
let switcher = QuickSwitcher.shared
let enter = key(36)
let shortcut = key(19, .maskControl)
for browserKey in [key(0), key(37, .maskCommand), key(9, .maskCommand), key(20, .maskControl), key(36, .maskShift)] {
    prompt.isVisible = true
    precondition(handleKey(browserKey) === browserKey && !prompt.isVisible)
    precondition(handleKey(enter) === enter && prompt.confirmations == 0)
}

for button: (CGEventType, CGMouseButton) in [(.leftMouseDown, .left), (.rightMouseDown, .right), (.otherMouseDown, .center)] {
    let click = CGEvent(mouseEventSource: nil, mouseType: button.0, mouseCursorPosition: .zero, mouseButton: button.1)!
    prompt.isVisible = true
    prompt.clickInside = true
    precondition(handleMouseDown(click) === click && prompt.isVisible)
    prompt.clickInside = false
    precondition(handleMouseDown(click) === click && !prompt.isVisible)
    precondition(handleKey(enter) === enter && prompt.confirmations == 0)
}

// Quick Switcher input handling & global hotkey (even when Chrome is inactive).
chromeActive = false
let globalToggle = key(49, [.maskControl, .maskAlternate])
precondition(handleKey(globalToggle) == nil)
switcher.isVisible = true
precondition(handleKey(key(125)) == nil) // down
precondition(handleKey(key(126)) == nil) // up
precondition(switcher.selectionMoves == [1, -1])
let letterA = key(0)
var ch: UniChar = 97 // 'a'
letterA.keyboardSetUnicodeString(stringLength: 1, unicodeString: &ch)
precondition(handleKey(letterA) == nil && switcher.query == "a")
precondition(handleKey(key(51)) == nil && switcher.query == "") // backspace
precondition(handleKey(key(36, .maskShift)) == nil && !switcher.isVisible && switcher.confirmedMoveTab == true)

switcher.isVisible = true
precondition(handleKey(key(13, .maskCommand)) == nil && !switcher.isVisible)
let repeatW = key(13, .maskCommand)
repeatW.setIntegerValueField(.keyboardEventAutorepeat, value: 1)
let releaseW = CGEvent(keyboardEventSource: nil, virtualKey: 13, keyDown: false)!
precondition(handleKey(repeatW) == nil && handleKeyUp(releaseW) == nil)
precondition(handleKey(repeatW) === repeatW)

switcher.isVisible = true
let clickOutside = CGEvent(mouseEventSource: nil, mouseType: .leftMouseDown, mouseCursorPosition: .zero, mouseButton: .left)!
switcher.clickInside = true
precondition(handleMouseDown(clickOutside) === clickOutside && switcher.isVisible)
switcher.clickInside = false
precondition(handleMouseDown(clickOutside) === clickOutside && !switcher.isVisible)

chromeActive = true
// Adjacent cycling with ⌃← / ⌃→
precondition(handleKey(key(124, .maskControl)) == nil)
precondition(handleKey(key(123, .maskControl)) == nil)

// Locked tab protection (pinned tabs & tab groups) on ⌘W and middle-click.
activeTabIsLocked = true
pinnedTabsLocked = true
tabGroupsLocked = true
lockedCloseCalls = []
prompt.isVisible = true
precondition(handleKey(key(13, .maskCommand)) == nil && !prompt.isVisible)
precondition(lockedCloseCalls == [false])
activeTabIsLocked = false
precondition(handleKey(repeatW) == nil && lockedCloseCalls == [false])
let releaseOther = CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: false)!
precondition(handleKeyUp(releaseOther) === releaseOther && handleKey(repeatW) == nil)
precondition(handleKeyUp(releaseW) == nil)
precondition(handleKeyUp(releaseW) === releaseW)
activeTabIsLocked = true
// ⇧⌘W and ⌥⌘W pass through untouched.
let closeWin = key(13, [.maskCommand, .maskShift])
precondition(handleKey(closeWin) === closeWin)
let optClose = key(13, [.maskCommand, .maskAlternate])
precondition(handleKey(optClose) === optClose)
precondition(lockedCloseCalls == [false])
// A repeat that started elsewhere and reaches a locked tab is still handled.
precondition(handleKey(repeatW) == nil && lockedCloseCalls == [false, true])
// When active tab is not locked, ⌘W passes through to Chrome.
activeTabIsLocked = false
let normalW = key(13, .maskCommand)
precondition(handleKey(normalW) === normalW && lockedCloseCalls == [false, true, false])
// When only tabGroupsLocked is true (pinnedTabsLocked is false), ⌘W still routes to locked handler.
activeTabIsLocked = true
pinnedTabsLocked = false
tabGroupsLocked = true
precondition(handleKey(key(13, .maskCommand)) == nil && lockedCloseCalls == [false, true, false, false])
// When both preferences are off, ⌘W passes through without invoking locked handler.
tabGroupsLocked = false
let unlockedW = key(13, .maskCommand)
precondition(handleKey(unlockedW) === unlockedW && lockedCloseCalls == [false, true, false, false])
// Middle-click on locked tab is swallowed; left/right clicks and non-locked middle-clicks pass through.
pinnedTabsLocked = false
tabGroupsLocked = true
middleClickHitsLocked = true
lockedMiddleClickPoints = []
let midLocked = CGEvent(mouseEventSource: nil, mouseType: .otherMouseDown, mouseCursorPosition: CGPoint(x: 42, y: 100), mouseButton: .center)!
precondition(handleMouseDown(midLocked) == nil && lockedMiddleClickPoints == [CGPoint(x: 42, y: 100)])
let leftClick = CGEvent(mouseEventSource: nil, mouseType: .leftMouseDown, mouseCursorPosition: CGPoint(x: 42, y: 100), mouseButton: .left)!
precondition(handleMouseDown(leftClick) === leftClick && lockedMiddleClickPoints.count == 1)
middleClickHitsLocked = false
let midUnlocked = CGEvent(mouseEventSource: nil, mouseType: .otherMouseDown, mouseCursorPosition: CGPoint(x: 42, y: 200), mouseButton: .center)!
precondition(handleMouseDown(midUnlocked) === midUnlocked && lockedMiddleClickPoints.count == 2)
pinnedTabsLocked = false
tabGroupsLocked = false
middleClickHitsLocked = true
precondition(handleMouseDown(midLocked) === midLocked && lockedMiddleClickPoints.count == 2)
pinnedTabsLocked = true
tabGroupsLocked = true
activeTabIsLocked = false
middleClickHitsLocked = false

// Input arriving before a deferred selection gets to display the prompt.
precondition(handleKey(shortcut) == nil)
switcher.isVisible = true
cancelProfileInput() // Chrome lost focus before the queued selection ran.
precondition(!switcher.isVisible)
precondition(handleKey(shortcut) == nil)
let letter = key(0)
precondition(handleKey(letter) === letter)
DispatchQueue.main.async {
    precondition(!prompt.isVisible && !switcher.isVisible && handleKey(enter) === enter)
    precondition(handleKey(key(124, .maskControl)) == nil)
    precondition(handleKey(key(123, .maskControl)) == nil)
    precondition(handleKey(shortcut) == nil)
    DispatchQueue.main.async {
        precondition(switchedDirections == [1, -1])
        precondition(prompt.isVisible && handleKey(enter) == nil && prompt.confirmations == 1)
        prompt.isVisible = true
        precondition(handleKey(key(53)) == nil && !prompt.isVisible && prompt.confirmations == 1)
        runShortcutTests()
    }
}
func runShortcutTests() {
    let cmdT = key(17, .maskCommand)
    precondition(handleKey(cmdT) === cmdT)
    prefs.commandBarForNewTab = true
    canReplace = false
    precondition(handleKey(cmdT) === cmdT)
    canReplace = true
    chromeActive = false
    precondition(handleKey(cmdT) === cmdT)
    chromeActive = true
    recording = true
    precondition(handleKey(globalToggle) === globalToggle)
    recording = false
    precondition(handleKey(cmdT) == nil)
    DispatchQueue.main.async {
        precondition(switcher.newTabCount == 1 && switcher.isVisible)
        precondition(handleKey(key(0, .maskCommand)) == nil && switcher.allSelected)
        precondition(handleKey(key(36, .maskCommand)) == nil && switcher.webCount == 1 && !switcher.isVisible)
        prefs.shortcuts.numbers = .option
        prefs.shortcuts.keys[.profile("Work")] = KeyChord(13, .maskAlternate)
        prefs.shortcuts.keys[.profile("Hidden")] = KeyChord(4, .maskAlternate)
        prefs.shortcuts.keys[.left] = KeyChord(123, [.maskControl, .maskShift])
        prefs.shortcuts.keys[.global] = KeyChord(49, [.maskCommand, .maskShift])
        prefs.shortcuts.keys[.switcher] = nil
        for event in [shortcut, globalToggle, key(49, .maskControl), key(4, .maskAlternate), key(123, .maskControl)] {
            precondition(handleKey(event) === event)
        }
        precondition(handleKey(key(123, [.maskControl, .maskShift])) == nil)
        let previous = key(50, .maskControl)
        precondition(handleKey(previous) == nil)
        previous.setIntegerValueField(.keyboardEventAutorepeat, value: 1)
        precondition(handleKey(previous) == nil)
        testDirs.reverse()
        precondition(handleKey(key(13, .maskAlternate)) == nil)
        DispatchQueue.main.async {
            precondition(previousCount == 1 && switchedDirections.last == -1 && selectedDir == "Work" && selectedKey == "⌥W")
            precondition(handleKey(key(18, [.maskAlternate, .maskAlphaShift])) == nil)
            DispatchQueue.main.async {
                precondition(selectedDir == "Home" && selectedKey == "⌥1")
                chromeActive = false
                precondition(handleKey(key(49, [.maskCommand, .maskShift])) == nil)
                DispatchQueue.main.async {
                    precondition(switcher.isVisible && switcher.lastGlobal == true)
                    print("Prompt, custom bindings, previous profile and opt-in New Tab input replays passed")
                    exit(0)
                }
            }
        }
    }
}
dispatchMain()

import Foundation

// Replay a sidebar swipe with no momentum, immediately followed by a vertical page scroll.
var gesture = ScrollGesture()
func scroll(_ phase: Int64, _ momentum: Int64 = 0, dx: Double = 0, dy: Double = 0,
            sidebar: Bool = false) -> ScrollGesture.Action {
    gesture.handle(phase: phase, momentum: momentum, dx: dx, dy: dy, overSidebar: sidebar)
}
precondition(scroll(1, dx: 45, sidebar: true) == .switchProfile(-1))
precondition(scroll(4, sidebar: true) == .suppress)
precondition(scroll(1, dy: 25) == .pass)
precondition(scroll(4) == .pass)
precondition(scroll(0, 1, dy: 12) == .pass)
precondition(scroll(0, 2, dy: 8) == .pass)
precondition(scroll(0, 3) == .pass)

// The initial hit test sticks through mayBegin -> began, even if the pointer moves.
precondition(scroll(128, sidebar: true) == .pass)
precondition(scroll(1, dx: -45) == .switchProfile(1))
precondition(scroll(2, dx: -50) == .suppress)
precondition(scroll(4) == .suppress)
for phase: Int64 in [1, 2, 3] { precondition(scroll(0, phase) == .suppress) }
precondition(scroll(0, 1) == .pass)

// Both a fresh mayBegin and losing focus release pending momentum.
precondition(scroll(1, dx: 45, sidebar: true) == .switchProfile(-1))
precondition(scroll(4) == .suppress)
precondition(scroll(128) == .pass)
precondition(scroll(1, dy: 25, sidebar: true) == .pass)
precondition(scroll(4) == .pass)
precondition(scroll(0, 1) == .pass)
precondition(scroll(1, dx: 45, sidebar: true) == .switchProfile(-1))
gesture = ScrollGesture()
precondition(scroll(0, 2) == .pass)
precondition(scroll(2, dx: 60, sidebar: true) == .pass)
precondition(scroll(0, dy: 50, sidebar: true) == .pass)
// Horizontal wheel events without native gesture phases.
var wheel = ScrollGesture()
func roll(_ time: Double, _ dx: Double, _ dy: Double = 0, sidebar: Bool = true) -> ScrollGesture.Action {
    wheel.handle(phase: 0, momentum: 0, dx: dx, dy: dy, time: time, overSidebar: sidebar)
}
precondition(roll(1, 60, sidebar: false) == .pass)
precondition(roll(2, 10, 40) == .pass)
precondition(roll(3, 25) == .suppress && wheel.progress == 0)
precondition(roll(3.1, 25) == .switchProfile(-1))
precondition(roll(3.2, 80) == .suppress)
precondition(roll(4, -25) == .suppress)
precondition(roll(4.4, -25) == .suppress)
precondition(roll(4.5, -30) == .switchProfile(1))
precondition(roll(4.6, -80, sidebar: false) == .pass)
precondition(wheel.handle(phase: 1, momentum: 0, dx: 60, dy: 0, overSidebar: true) == .switchProfile(-1))
// Remote clients can forward vertical scrolling even when horizontal is unavailable.
var row = ScrollGesture()
func rowScroll(_ phase: Int64, _ dy: Double, dots: Bool = true, reversed: Bool = false,
               time: Double = 0) -> ScrollGesture.Action {
    row.handle(phase: phase, momentum: 0, dx: 0, dy: dy, time: time,
               reversed: reversed, onDots: dots, overSidebar: true)
}
precondition(rowScroll(1, 20, dots: false) == .pass)
precondition(rowScroll(2, 80) == .pass)
precondition(rowScroll(4, 0) == .pass)
precondition(rowScroll(128, 0) == .pass)
precondition(rowScroll(1, -22) == .suppress)
precondition(rowScroll(2, -25, dots: false) == .switchProfile(1))
precondition(rowScroll(2, -50) == .suppress)
precondition(rowScroll(4, 0) == .suppress)
precondition(rowScroll(0, 50) == .switchProfile(-1))
precondition(rowScroll(0, 50, time: 0.08) == .suppress)
precondition(rowScroll(0, 50, reversed: true, time: 1) == .switchProfile(1))
precondition(rowScroll(0, 60, dots: false, time: 2) == .pass)
print("Gesture replays passed")

let ada = Profile(dir: "Default", name: "Work", email: "one@example.com", color: nil, accountName: "Ada")
let grace = Profile(dir: "Profile 2", name: "Work", email: "two@example.com", color: nil, accountName: "Grace")
let personal = Profile(dir: "Profile 3", name: "Home", email: "", color: nil, accountName: nil)
let profiles = [ada, grace, personal]
// Two closed profiles after Ada: move through the prompts, reverse, or wrap back to Ada.
func swipe(_ direction: Int, pending: String? = nil, focused: String? = ada.dir) -> Int? {
    adjacentProfileIndex(in: profiles, direction: direction, pending: pending, focused: focused)
}
precondition(swipe(1) == 1)
precondition(swipe(1, pending: grace.dir) == 2)
precondition(swipe(-1, pending: personal.dir) == 1)
precondition(swipe(1, pending: personal.dir) == 0)
precondition(swipe(-1) == 2)
precondition(swipe(1, pending: "removed") == 1)
precondition(swipe(1, focused: nil) == nil && swipe(-1, focused: nil) == nil)
precondition(swipe(1, focused: "hidden") == 0 && swipe(-1, focused: "hidden") == 2)
precondition(adjacentProfileIndex(in: [ada], direction: 1, pending: nil, focused: ada.dir) == nil)
print("Swipe navigation checks passed")

// Swipes and shortcuts use the same decision when the selected profile has no window.
func selectClosed(_ dir: String, index: Int = 1, pending: String? = nil, shortcuts: Bool = true) -> ClosedProfileAction {
    let key = shortcuts ? ShortcutBindings().profileKey(dir: dir, index: index)?.label : nil
    return ClosedProfileAction(selecting: dir, pending: pending, shortcut: key)
}
precondition(selectClosed(grace.dir) == .ask(shortcut: "⌃2"))
precondition(selectClosed(grace.dir, pending: grace.dir) == .open)
precondition(selectClosed(personal.dir, index: 2, pending: grace.dir) == .ask(shortcut: "⌃3"))
precondition(selectClosed(grace.dir, shortcuts: false) == .ask(shortcut: nil))
precondition(selectClosed(grace.dir, index: 9) == .ask(shortcut: nil))
print("Closed profile prompt checks passed")

func resolve(_ suffix: String, in all: [Profile] = profiles) -> String? {
    profileDir(forWindowTitle: "Docs - Google Chrome - " + suffix, all)
}
precondition(resolve("Ada (Work)") == ada.dir)
precondition(resolve("Grace (Work)") == grace.dir)
precondition(resolve("Work") == nil)
precondition(resolve("Unknown (Work)") == nil)
precondition(resolve("Ada") == ada.dir)
precondition(resolve("Home") == personal.dir)
precondition(profileDir(forWindowTitle: "Docs", profiles) == nil)
let sameAccountName = Profile(dir: "Profile 4", name: "Work", email: "", color: nil, accountName: "Grace")
precondition(resolve("Grace (Work)", in: profiles + [sameAccountName]) == nil)

// Chrome labels the personal window "Ada" and the other window "Ada (Work)".
let home = Profile(dir: "Home", name: "Ada", email: "", color: nil, accountName: "Ada")
let shared = [home, ada]
let focusedHome = resolve("Ada", in: shared)
precondition(focusedHome == home.dir)
precondition(resolve("Ada (Work)", in: shared) == ada.dir)
precondition(adjacentProfileIndex(in: shared, direction: 1, pending: nil, focused: focusedHome) == 1)
let defaultName = Profile(dir: "DefaultName", name: "Person 1", email: "", color: nil,
                          accountName: "Ada", usesDefaultName: true)
precondition(resolve("Ada", in: [defaultName, ada]) == defaultName.dir)
precondition(resolve("Ada (Person 1)", in: [defaultName, home]) == defaultName.dir)
let managed = Profile(dir: "Managed", name: "Person 2", email: "", color: nil,
                      accountName: "Ada", usesDefaultName: true, enterpriseLabel: "Company")
precondition(resolve("Ada (Company)", in: [home, managed]) == managed.dir)
let unsigned = Profile(dir: "Unsigned", name: "Ada", email: "", color: nil, accountName: nil)
precondition(resolve("Ada", in: shared + [unsigned]) == nil)
print("Window title checks passed")

func settings(_ json: [String: Any]) -> ConfigEntry { ConfigEntry(json: json)! }
let oldEmail = settings(["match": "TWO@EXAMPLE.COM", "opens": "pages", "pages": ["https://example.com"]])
let oldName = settings(["match": "HOME", "emoji": "🏡"])
let ambiguous = settings(["match": "Work", "hidden": true])
let ordered = configure(profiles, with: [ambiguous, oldEmail, oldName])
precondition(ordered.map(\.dir) == [grace.dir, personal.dir, ada.dir])
precondition(ordered[0].settings.pages == ["https://example.com"])
precondition(ordered[0].settings.opens == .pages && ordered[1].settings.emoji == "🏡")
precondition(ordered.allSatisfy { !$0.settings.hidden })
let exact = settings(["dir": grace.dir, "emoji": "💼", "hidden": true, "opens": "lastSession"])
let renamed = Profile(dir: grace.dir, name: "Business", email: "", color: nil, accountName: nil)
let stable = configure([ada, renamed], with: [oldEmail, settings(exact.json)])
precondition(stable[0].dir == grace.dir && stable[0].settings.emoji == "💼")
precondition(stable[0].settings.hidden && stable[0].settings.opens == .lastSession)
precondition(configure(profiles, with: [oldEmail, exact])[0].settings.hidden)
precondition(resolve("Work", in: configure(profiles, with: [exact])) == nil)
precondition(settings(["dir": "Gone", "match": "home"]).profile(in: profiles) == nil)
print("Profile settings checks passed")

// Gesture sensitivity, reverse direction, and live swipe progress.
var customGesture = ScrollGesture()
precondition(customGesture.handle(phase: 1, momentum: 0, dx: 20, dy: 0, threshold: 40, reversed: false, overSidebar: true) == .suppress)
precondition(abs(customGesture.progress - 0.5) < 0.001)
precondition(customGesture.handle(phase: 2, momentum: 0, dx: 25, dy: 0, threshold: 40, reversed: false, overSidebar: true) == .switchProfile(-1))
precondition(customGesture.progress == 0)
precondition(customGesture.handle(phase: 4, momentum: 0, dx: 0, dy: 0, threshold: 40, reversed: false, overSidebar: true) == .suppress)

var lightGesture = ScrollGesture()
precondition(lightGesture.handle(phase: 1, momentum: 0, dx: -30, dy: 0, threshold: SwipeSensitivity.light.threshold, reversed: false, overSidebar: true) == .switchProfile(1))
var firmGesture = ScrollGesture()
precondition(firmGesture.handle(phase: 1, momentum: 0, dx: -45, dy: 0, threshold: SwipeSensitivity.firm.threshold, reversed: false, overSidebar: true) == .suppress)
precondition(firmGesture.handle(phase: 2, momentum: 0, dx: -20, dy: 0, threshold: SwipeSensitivity.firm.threshold, reversed: false, overSidebar: true) == .switchProfile(1))
var reversedGesture = ScrollGesture()
precondition(reversedGesture.handle(phase: 1, momentum: 0, dx: 45, dy: 0, threshold: 40, reversed: true, overSidebar: true) == .switchProfile(1))
print("Gesture sensitivity & progress checks passed")

// Preferences round-trip and ClosedProfileAction confirmClosed toggle.
var prefs = AppPreferences()
precondition(prefs.syncWindowFrame && prefs.showSwitchHUD && prefs.hapticFeedback && prefs.confirmClosedProfiles && prefs.lockPinnedTabs && prefs.lockTabGroups)
precondition(!prefs.showMenuBarItem && !prefs.swipeEntireWindow && !AppPreferences(json: [:]).swipeEntireWindow)
precondition(!AppPreferences(json: [:]).showMenuBarItem)
precondition(AppPreferences(json: [:]).lockPinnedTabs)
precondition(AppPreferences(json: [:]).lockTabGroups)
prefs.syncWindowFrame = false
prefs.swipeSensitivity = .firm
prefs.reverseSwipe = true
prefs.swipeEntireWindow = true
prefs.confirmClosedProfiles = false
prefs.showMenuBarItem = true
prefs.lockPinnedTabs = false
prefs.lockTabGroups = false
let decodedPrefs = AppPreferences(json: prefs.jsonFields)
precondition(decodedPrefs == prefs)
precondition(ClosedProfileAction(selecting: grace.dir, pending: nil, shortcut: "⌃2", confirmClosed: false) == .open)
print("Preferences checks passed")

// Fuzzy Quick Switcher filtering.
var workP = Profile(dir: "Default", name: "Work", email: "alex@company.com", color: nil, accountName: nil)
workP.settings.emoji = "💼"
var personalP = Profile(dir: "Profile 2", name: "Personal", email: "alex@gmail.com", color: nil, accountName: nil)
personalP.settings.emoji = "🏠"
var sideP = Profile(dir: "Profile 3", name: "Side Project", email: "dev@example.com", color: nil, accountName: nil)
sideP.settings.emoji = "🚀"
let catalog = [workP, personalP, sideP]
precondition(filterProfiles(catalog, query: "").map(\.dir) == [workP.dir, personalP.dir, sideP.dir])
precondition(filterProfiles(catalog, query: "wk").map(\.dir) == [workP.dir])
precondition(filterProfiles(catalog, query: "gmail").map(\.dir) == [personalP.dir])
precondition(filterProfiles(catalog, query: "proj").map(\.dir) == [sideP.dir])
precondition(filterProfiles(catalog, query: "🚀").map(\.dir) == [sideP.dir])
precondition(filterProfiles(catalog, query: "zzzz").isEmpty)
print("Quick Switcher fuzzy filter checks passed")

// Return follows the best ranked result even after a previous choice or hover.
let palette = QuickSwitcherModel()
let workshop = Profile(dir: "Workshop", name: "Workshop", email: "", color: nil, accountName: nil)
let choices = [personal, ada, workshop]
var protectedWorkshop = workshop
protectedWorkshop.settings.keepAwake = true
palette.load(profiles: [personal, protectedWorkshop], openDirs: [personal.dir, workshop.dir],
             focusedDir: personal.dir, sleeping: [:], chromeActive: true)
palette.query = "sleep others"
precondition(palette.results.isEmpty)
palette.load(profiles: choices, openDirs: [personal.dir, workshop.dir],
             focusedDir: personal.dir, sleeping: [:], chromeActive: true)
palette.query = "sleep others"
precondition(palette.selected?.id == .sleepOthers)
palette.load(profiles: choices, openDirs: [personal.dir], focusedDir: personal.dir,
             sleeping: [:], chromeActive: true, shortcutLabels: [ada.dir: "⌥W"])
precondition(palette.selectedIndex == 1 && palette.selectedProfile?.dir == ada.dir)
precondition(palette.canMoveTab(to: ada) && !palette.canMoveTab(to: personal))
palette.query = "work"
precondition(palette.selectedIndex == 0 && palette.selectedProfile?.dir == ada.dir)
precondition(palette.shortcutLabels[ada.dir] == "⌥W")
palette.moveSelection(by: -1)
precondition(palette.selectedProfile?.dir == workshop.dir)
palette.query = " WORK "
precondition(palette.selectedProfile?.dir == ada.dir)
palette.query = "nobody matching"
palette.moveSelection(by: 1)
precondition(palette.results.isEmpty && palette.selectedProfile == nil)
palette.query = " "
precondition(palette.selectedIndex == 1)
palette.load(profiles: choices, openDirs: [], focusedDir: workshop.dir,
             sleeping: [ada.dir: ["https://work.test/"]], chromeActive: false)
precondition(palette.selectedProfile?.dir == personal.dir && palette.shortcutLabels[ada.dir] == nil)
precondition(!palette.canMoveTab(to: personal))
palette.load(profiles: choices, openDirs: [], focusedDir: nil,
             sleeping: [:], chromeActive: true)
precondition(!palette.canMoveTab(to: workshop))
palette.load(profiles: [], openDirs: [], focusedDir: nil,
             sleeping: [:], chromeActive: false)
precondition(palette.selectedProfile == nil)
print("Quick Switcher selection checks passed")

// Profile switching must work before Automation replies. An explicit selection
// stays selected if late tab matches arrive above it.
var hidden = grace
hidden.settings.hidden = true
let asleep = "https://design.test/brief?document=123"
let live = OpenTab(dir: workshop.dir, windowID: "w",
                   tab: ChromeTab(id: "t", url: "https://team.test/specs", title: "Brief for review"))
let duplicate = OpenTab(dir: personal.dir, windowID: "p",
                        tab: ChromeTab(id: "u", url: live.tab.url, title: live.tab.title))
palette.load(profiles: choices + [hidden], openDirs: [personal.dir, workshop.dir, hidden.dir],
             focusedDir: personal.dir, sleeping: [ada.dir: [asleep, asleep], personal.dir: [asleep],
                                                  hidden.dir: [asleep]], chromeActive: true, previousDir: workshop.dir)
precondition(palette.selectedProfile?.dir == workshop.dir)
precondition(palette.sleepingDirs == [ada.dir])
palette.query = "brief"
precondition(palette.selected?.id == .sleeping(ada.dir, asleep))
palette.moveSelection(by: 1)
palette.receive([live, duplicate, OpenTab(dir: hidden.dir, windowID: "hidden", tab: live.tab)])
precondition(palette.results.map(\.id) == [.tab("w", "t"), .tab("p", "u"), .sleeping(ada.dir, asleep)])
precondition(palette.selected?.id == .sleeping(ada.dir, asleep))
palette.query = "ReViEw specs"
precondition(palette.selected?.id == .tab("w", "t"))
precondition(palette.selectedProfile == nil)
palette.query = "work"
precondition(palette.selectedProfile?.dir == ada.dir)
palette.query = "sleep other"
precondition(palette.selected?.id == .sleepOthers)
palette.query = "sleep others"
precondition(palette.selected?.id == .sleepOthers)
palette.query = "other"
precondition(palette.selected?.id != .sleepOthers)
palette.query = "no matching tab or profile"
precondition(palette.selected == nil && palette.webAction != nil)
palette.selectAll()
palette.appendText("Team.test")
precondition(palette.query == "Team.test" && palette.selected?.id == .tab("w", "t"))
palette.selectAll()
palette.backspace()
precondition(palette.query.isEmpty && palette.selectedProfile?.dir == workshop.dir)
palette.load(profiles: choices, openDirs: [personal.dir], focusedDir: personal.dir,
             sleeping: [:], chromeActive: true, previousDir: workshop.dir)
precondition(palette.selectedProfile?.dir == ada.dir)
palette.query = "brief"
precondition(palette.results.isEmpty)
palette.load(profiles: choices, openDirs: [personal.dir], focusedDir: personal.dir,
             sleeping: [:], chromeActive: true, newTabMode: true)
precondition(palette.selected?.id == .newTab && palette.selected?.action == "New tab")
palette.query = "hello world"
precondition(palette.selected?.id == .newTab && palette.selected?.action == "Search Google")
palette.query = "https://team.test/specs"
precondition(palette.selected?.action == "Open URL")
precondition(NewTabAction("team.test/specs") == .address(URL(string: "https://team.test/specs")!))
precondition(NewTabAction("localhost:8000/") == .address(URL(string: "https://localhost:8000/")!))
precondition(NewTabAction("file:///tmp/sample") == nil)
precondition(NewTabAction("javascript:alert(1)") == nil)
precondition(NewTabAction("https://name:password@team.test/") == nil)
precondition(NewTabAction("https://") == nil)
precondition(NewTabAction("https://team.test:65536") == nil)
precondition(NewTabAction("C++ & Swift #1")?.urls.first?.absoluteString ==
             "https://www.google.com/search?q=C%2B%2B%20%26%20Swift%20%231")
precondition(SwitcherResult.displayAddress(asleep) == "design.test/brief")
precondition(SwitcherResult.displayAddress("https://user@host.test/file?q=test#top") == "host.test/file")
print("Command Bar profile history, search, privacy, keyboard editing and new tab checks passed")

// Unified Window Mode same-display frame sync logic.
let screen1 = CGRect(x: 0, y: 0, width: 1512, height: 982)
let screen2 = CGRect(x: 1512, y: 0, width: 2560, height: 1440)
let srcOn1 = CGRect(x: 100, y: 80, width: 1200, height: 800)
let dstOn1 = CGRect(x: 200, y: 120, width: 1000, height: 700)
let dstOn2 = CGRect(x: 1700, y: 100, width: 1400, height: 900)
precondition(shouldSyncWindowFrame(source: srcOn1, target: dstOn1, screens: [screen1, screen2], sourceFullscreen: false, targetFullscreen: false))
precondition(!shouldSyncWindowFrame(source: srcOn1, target: srcOn1, screens: [screen1, screen2], sourceFullscreen: false, targetFullscreen: false))
precondition(!shouldSyncWindowFrame(source: srcOn1, target: dstOn2, screens: [screen1, screen2], sourceFullscreen: false, targetFullscreen: false))
precondition(!shouldSyncWindowFrame(source: srcOn1, target: dstOn1, screens: [screen1, screen2], sourceFullscreen: true, targetFullscreen: false))
precondition(!shouldSyncWindowFrame(source: srcOn1, target: dstOn1, screens: [screen1, screen2], sourceFullscreen: false, targetFullscreen: true))
precondition(shouldSyncWindowFrame(source: srcOn1, target: dstOn2, screens: [screen1, screen2], sourceFullscreen: false, targetFullscreen: false, targetMinimized: true))
print("Unified window sync checks passed")

// Chrome Profiles menu title matching & ambiguity rejection.
precondition(uniqueProfileMenuTitle(for: ada, in: profiles) == "Ada (Work)")
precondition(uniqueProfileMenuTitle(for: grace, in: profiles) == "Grace (Work)")
precondition(uniqueProfileMenuTitle(for: personal, in: profiles) == "Home")
precondition(uniqueProfileMenuTitle(for: grace, in: profiles + [sameAccountName]) == nil)
precondition(uniqueProfileMenuTitle(for: home, in: shared) == "Ada")
precondition(uniqueProfileMenuTitle(for: managed, in: [home, managed]) == "Ada (Company)")
print("Profiles menu title checks passed")

// Pending profile open tracking: duplicate suppression, expiry, swipe-past, and focus cancel.
var pendingTracker = PendingOpenTracker<String>()
let t0 = Date(timeIntervalSince1970: 1000)
let initialOpen = pendingTracker.begin(dir: grace.dir, context: "first", at: t0, timeout: 8)
precondition(pendingTracker.activeDir(at: t0.addingTimeInterval(2.0)) == grace.dir)
precondition(pendingTracker.shouldSuppressDuplicateOpen(for: grace.dir, hasExistingWindow: false, at: t0.addingTimeInterval(2.0)))
precondition(!pendingTracker.shouldSuppressDuplicateOpen(for: grace.dir, hasExistingWindow: true, at: t0.addingTimeInterval(2.0)))
precondition(!pendingTracker.shouldSuppressDuplicateOpen(for: personal.dir, hasExistingWindow: false, at: t0.addingTimeInterval(2.0)))
precondition(adjacentProfileIndex(in: profiles, direction: 1, pending: pendingTracker.activeDir(at: t0.addingTimeInterval(1.0)), focused: ada.dir) == 2)
pendingTracker.cancelFocus(unless: personal.dir)
precondition(pendingTracker.focusedDir == nil)
let stillOpening = t0.addingTimeInterval(2.1)
precondition(pendingTracker.activeDir(at: stillOpening) == nil)
precondition(swipe(1, pending: pendingTracker.activeDir(at: stillOpening), focused: personal.dir) == 0)
precondition(pendingTracker.shouldSuppressDuplicateOpen(for: grace.dir, hasExistingWindow: false, at: stillOpening))
pendingTracker.requestFocus(for: grace.dir, at: stillOpening)
precondition(pendingTracker.activeDir(at: stillOpening) == grace.dir)
precondition(pendingTracker.activeDir(at: t0.addingTimeInterval(8.1)) == nil)
precondition(!pendingTracker.shouldSuppressDuplicateOpen(for: grace.dir, hasExistingWindow: false, at: t0.addingTimeInterval(8.1)))
let retry = pendingTracker.begin(dir: grace.dir, context: "retry", at: t0.addingTimeInterval(9))
precondition(pendingTracker.clear(dir: grace.dir, id: initialOpen) == nil)
let another = pendingTracker.begin(dir: ada.dir, context: "another", at: t0.addingTimeInterval(10))
let concurrent = t0.addingTimeInterval(11)
precondition(pendingTracker.activeDir(at: concurrent) == ada.dir)
precondition(pendingTracker.shouldSuppressDuplicateOpen(for: grace.dir, hasExistingWindow: false, at: concurrent))
precondition(pendingTracker.clear(dir: grace.dir, id: retry)?.context == "retry")
precondition(pendingTracker.activeDir(at: concurrent) == ada.dir)
pendingTracker.cancelFocus()
precondition(pendingTracker.activeDir(at: concurrent) == nil)
precondition(pendingTracker.clear(dir: ada.dir, id: another)?.context == "another")
precondition(pendingTracker.entries.isEmpty)
print("Pending profile open checks passed")

// Headless automation Chrome listed ahead of the user's Chrome must not be picked.
let headless = ChromeCandidate(regular: false, active: false, terminated: false)
let userChrome = ChromeCandidate(regular: true, active: false, terminated: false)
precondition(pickChromeIndex([headless, headless, userChrome]) == 2)
precondition(pickChromeIndex([headless]) == nil)
precondition(pickChromeIndex([]) == nil)
// After an update relaunch, the old terminating process loses to the new one.
let dying = ChromeCandidate(regular: true, active: false, terminated: true)
precondition(pickChromeIndex([dying, userChrome]) == 1)
// A second regular Chrome (e.g. a headed test browser) loses to the active one.
let activeChrome = ChromeCandidate(regular: true, active: true, terminated: false)
precondition(pickChromeIndex([userChrome, activeChrome]) == 1)

// Pinned tab title detection (horizontal / non-split fallback).
precondition(isPinnedTabTitle("New session - Claude - Pinned"))
precondition(isPinnedTabTitle("Inbox - Mail - Pinned - High memory usage - 854 MB"))
precondition(!isPinnedTabTitle("Inbox - Mail"))
precondition(!isPinnedTabTitle("Pinned notes"))
precondition(!isPinnedTabTitle("Docs - Pinnedly"))

// ⌘W pinned tab close routing.
let pinnedRight = TabItemDescriptor(index: 0, isPinned: true, isSelected: true, title: "Claude - Pinned",
                                    frame: CGRect(x: 122, y: 93, width: 106, height: 32))
let pinnedLeft = TabItemDescriptor(index: 1, isPinned: true, isSelected: false, title: "Inbox - Pinned",
                                   frame: CGRect(x: 12, y: 93, width: 106, height: 32))
let unpinnedSecond = TabItemDescriptor(index: 2, isPinned: false, isSelected: false, title: "Docs",
                                       frame: CGRect(x: 12, y: 167, width: 216, height: 30))
let unpinnedFirst = TabItemDescriptor(index: 3, isPinned: false, isSelected: false, title: "Dashboard",
                                      frame: CGRect(x: 12, y: 135, width: 216, height: 30))

// Unpinned active tab -> pass ⌘W through to Chrome.
let activeUnpinned = TabItemDescriptor(index: 3, isPinned: false, isSelected: true, title: "Dashboard",
                                       frame: CGRect(x: 12, y: 135, width: 216, height: 30))
let inactivePinned = TabItemDescriptor(index: 0, isPinned: true, isSelected: false, title: "Claude - Pinned",
                                       frame: CGRect(x: 122, y: 93, width: 106, height: 32))
precondition(pinnedTabCloseAction(tabs: [inactivePinned, activeUnpinned]) == .passThrough)
precondition(pinnedTabCloseAction(tabs: []) == .passThrough)

// Active pinned tab with unpinned tabs: prefer remembered index, then remembered title, then first visual unpinned.
let mixedTabs = [pinnedRight, pinnedLeft, unpinnedSecond, unpinnedFirst]
precondition(pinnedTabCloseAction(tabs: mixedTabs, lastActiveUnpinnedIndex: 2, lastActiveUnpinnedTitle: "Dashboard") == .switchToTab(index: 2))
precondition(pinnedTabCloseAction(tabs: mixedTabs, lastActiveUnpinnedIndex: 99, lastActiveUnpinnedTitle: "Docs") == .switchToTab(index: 2))
precondition(pinnedTabCloseAction(tabs: mixedTabs, lastActiveUnpinnedIndex: nil, lastActiveUnpinnedTitle: "Closed Tab") == .switchToTab(index: 3))
precondition(pinnedTabCloseAction(tabs: mixedTabs) == .switchToTab(index: 3))

// Only pinned tabs: cycle in visual row-major order (left-to-right even if AX order is reversed) and wrap.
precondition(pinnedTabCloseAction(tabs: [pinnedRight, pinnedLeft]) == .switchToTab(index: 1))
let pinnedLeftSelected = TabItemDescriptor(index: 1, isPinned: true, isSelected: true, title: "Inbox - Pinned",
                                           frame: CGRect(x: 12, y: 93, width: 106, height: 32))
precondition(pinnedTabCloseAction(tabs: [inactivePinned, pinnedLeftSelected]) == .switchToTab(index: 0))

// Lone pinned tab in window: stay locked rather than closing the tab/window.
precondition(pinnedTabCloseAction(tabs: [pinnedRight]) == .stayLocked)

// Middle-click tab-strip gating and pinned-tab hit testing.
let winRect = CGRect(x: 0, y: 0, width: 1400, height: 900)
let sidebarRect = CGRect(x: 0, y: 80, width: 240, height: 820)
precondition(!shouldInspectTabStripForMiddleClick(point: CGPoint(x: 700, y: 400), windowFrame: winRect, sidebarFrame: sidebarRect))
precondition(!shouldInspectTabStripForMiddleClick(point: CGPoint(x: 1500, y: 100), windowFrame: winRect, sidebarFrame: sidebarRect))
precondition(shouldInspectTabStripForMiddleClick(point: CGPoint(x: 50, y: 105), windowFrame: winRect, sidebarFrame: sidebarRect))
precondition(shouldInspectTabStripForMiddleClick(point: CGPoint(x: 300, y: 30), windowFrame: winRect, sidebarFrame: nil))
precondition(!shouldInspectTabStripForMiddleClick(point: CGPoint(x: 300, y: 300), windowFrame: winRect, sidebarFrame: nil))
precondition(isMiddleClickOnPinnedTab(at: CGPoint(x: 150, y: 105), tabs: mixedTabs))
precondition(!isMiddleClickOnPinnedTab(at: CGPoint(x: 50, y: 150), tabs: mixedTabs))
precondition(!isMiddleClickOnPinnedTab(at: CGPoint(x: 500, y: 500), tabs: mixedTabs))

// Tab group title detection (horizontal / non-split fallback).
precondition(isGroupedTabTitle("Linodes | Akamai Cloud Manager - Part of group Infra"))
precondition(isGroupedTabTitle("Linodes - Part of group Infra - Inactive tab - 52 MB freed up"))
precondition(isGroupedTabTitle("Docs - Part of unnamed group"))
precondition(isGroupedTabTitle("Docs - Part of unnamed group - Audio playing"))
precondition(!isGroupedTabTitle("Docs - My group notes"))

// ⌘W and middle-click protection for Chrome Tab Groups.
let groupedActive = TabItemDescriptor(index: 4, isPinned: false, isInGroup: true, isSelected: true,
                                      title: "Linodes - Part of group Infra",
                                      frame: CGRect(x: 22, y: 234, width: 206, height: 30))
let groupedOther = TabItemDescriptor(index: 5, isPinned: false, isInGroup: true, isSelected: false,
                                     title: "Paracord - Part of group Paracord",
                                     frame: CGRect(x: 22, y: 164, width: 206, height: 30))
let groupedCollapsed = TabItemDescriptor(index: 6, isPinned: false, isInGroup: true, isSelected: false,
                                         title: "Hidden - Part of group Archive", frame: .zero)
let groupMix = [inactivePinned, unpinnedSecond, unpinnedFirst, groupedActive, groupedOther]

// Active grouped tab with lockGroups=true jumps to remembered unlocked tab, else first visual unlocked tab.
precondition(pinnedTabCloseAction(tabs: groupMix, lockPinned: true, lockGroups: true,
                                  lastActiveUnpinnedIndex: 2, lastActiveUnpinnedTitle: "Docs") == .switchToTab(index: 2))
precondition(pinnedTabCloseAction(tabs: groupMix, lockPinned: true, lockGroups: true) == .switchToTab(index: 3))
// With lockGroups=false, grouped tab closes normally (.passThrough).
precondition(pinnedTabCloseAction(tabs: groupMix, lockPinned: true, lockGroups: false) == .passThrough)
// With lockPinned=false and lockGroups=true, pinned tab closes normally while grouped tab stays protected.
precondition(pinnedTabCloseAction(tabs: mixedTabs, lockPinned: false, lockGroups: true) == .passThrough)
// Window with only locked tabs (pinned + grouped) cycles across visible locked tabs, skipping zero-frame collapsed tabs.
let allLocked = [inactivePinned, groupedActive, groupedCollapsed]
precondition(pinnedTabCloseAction(tabs: allLocked, lockPinned: true, lockGroups: true) == .switchToTab(index: 0))
// Lone grouped tab stays locked.
precondition(pinnedTabCloseAction(tabs: [groupedActive], lockPinned: true, lockGroups: true) == .stayLocked)

// Middle-click blocks grouped tabs and group header pills when lockGroups=true.
let groupHeader = CGRect(x: 12, y: 202, width: 216, height: 26)
precondition(lockedTabMiddleClickKind(at: CGPoint(x: 80, y: 245), tabs: groupMix, groupHeaderFrames: [groupHeader],
                                      lockPinned: true, lockGroups: true) == .tabGroup)
precondition(lockedTabMiddleClickKind(at: CGPoint(x: 80, y: 210), tabs: groupMix, groupHeaderFrames: [groupHeader],
                                      lockPinned: true, lockGroups: true) == .tabGroup)
precondition(lockedTabMiddleClickKind(at: CGPoint(x: 80, y: 245), tabs: groupMix, groupHeaderFrames: [groupHeader],
                                      lockPinned: true, lockGroups: false) == nil)
precondition(lockedTabMiddleClickKind(at: CGPoint(x: 80, y: 210), tabs: groupMix, groupHeaderFrames: [groupHeader],
                                      lockPinned: true, lockGroups: false) == nil)
precondition(lockedTabMiddleClickKind(at: CGPoint(x: 150, y: 105), tabs: groupMix, groupHeaderFrames: [groupHeader],
                                      lockPinned: true, lockGroups: true) == .pinned)
precondition(lockedTabMiddleClickKind(at: CGPoint(x: 50, y: 150), tabs: groupMix, groupHeaderFrames: [groupHeader],
                                      lockPinned: true, lockGroups: true) == nil)
print("Pinned tab and tab group protection checks passed")

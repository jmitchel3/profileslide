import Foundation

// These doubles replace only Chrome's external events. Matching, transaction
// decisions, save files and restore planning use the production implementations.
nonisolated final class Browser: TabSelector {
    var open: [ScriptWindowDescriptor]
    var pages: [String: [ChromeTab]]
    var readDenied = false
    var refusesClose = false
    var afterFirstClose: (() -> Void)?
    var closedWindows: [String] = []
    var closedTabs: [String] = []
    var tabReads: [String] = []
    var selections: [String] = []
    var ignoresSelection = false

    init(_ windows: [ScriptWindowDescriptor], _ pages: [String: [ChromeTab]]) {
        open = windows
        self.pages = pages
    }

    func windows() throws -> [ScriptWindowDescriptor] {
        if readDenied { throw TabError.permission }
        return open
    }

    func tabs(in windowID: String) throws -> [ChromeTab] {
        if readDenied { throw TabError.permission }
        guard let tabs = pages[windowID] else { throw TabError.incomplete }
        tabReads.append(windowID)
        return tabs
    }

    func selectTab(at index: Int, in windowID: String) throws {
        guard let i = open.firstIndex(where: { $0.id == windowID }),
              let tabs = pages[windowID], tabs.indices.contains(index) else { throw TabError.changed }
        let tab = tabs[index]
        selections.append(tab.id)
        if !ignoresSelection {
            open[i] = ScriptWindowDescriptor(id: windowID, frame: open[i].frame,
                                              activeTitle: tab.title, activeTabID: tab.id)
        }
    }

    func closeWindow(id: String) throws {
        closedWindows.append(id)
        if !refusesClose { open.removeAll { $0.id == id } }
        if closedWindows.count == 1 { afterFirstClose?() }
    }

    func closeTab(id: String, in windowID: String) throws {
        closedTabs.append(id)
        if !refusesClose { pages[windowID]?.removeAll { $0.id == id } }
    }
}

func expectError(_ expected: TabError, _ body: () throws -> Void) {
    do {
        try body()
        preconditionFailure("Expected \(expected)")
    } catch {
        precondition(error as? TabError == expected, "Expected \(expected), received \(error)")
    }
}

func check(_ predicate: @autoclosure () throws -> Bool, line: UInt = #line) throws {
    let result = try predicate()
    precondition(result, "Failed check at line \(line)")
}

let frame = CGRect(x: 100, y: 80, width: 1200, height: 800)
func ax(_ dir: String?, _ title: String) -> AXWindowDescriptor {
    AXWindowDescriptor(dir: dir, frame: frame, title: "\(title) - Google Chrome - \(dir ?? "Unknown")")
}
func window(_ id: String, _ title: String, _ tab: String) -> ScriptWindowDescriptor {
    ScriptWindowDescriptor(id: id, frame: frame, activeTitle: title, activeTabID: tab)
}

let work = window("w", "Inbox", "1")
let home = window("h", "Docs", "2")
let board = window("b", "Board", "3")
let inbox = ChromeTab(id: "1", url: "https://work.example/inbox")
let docs = ChromeTab(id: "2", url: "https://home.example/doc")
let project = ChromeTab(id: "3", url: "https://work.example/board")
let blank = ChromeTab(id: "4", url: "chrome://newtab/")
let pages = ["w": [inbox, blank], "h": [docs], "b": [project]]
let original = [ax("Work", "Inbox"), ax("Home", "Docs")]
let map = WindowMap(ax: original, windows: [home, work])
let browser = Browser([work, home], pages)
try check(map.window(at: 0) == work)
try check(map.window(at: 1) == home)
try check(ProfileCapture(dir: "Work", map: map, from: browser).urls == [inbox.url])

// Same location and title provide no evidence about which profile owns which URLs.
let twin = window("h", "Inbox", "2")
for order in [[twin, work], [work, twin], [work]] {
    let ambiguous = WindowMap(ax: [ax("Work", "Inbox"), ax("Home", "Inbox")], windows: order)
    expectError(.incomplete) { _ = try ProfileCapture(dir: "Work", map: ambiguous, from: browser) }
    expectError(.incomplete) { _ = try TabMove(map: ambiguous, sourceIndex: 0, target: "Home", from: browser, chromeActive: true, unlocked: true) }
}
let mismatch = WindowMap(ax: original, windows: [window("w", "Inbox changed", "1"), home])
expectError(.incomplete) { _ = try mismatch.window(at: 0) }
let partial = WindowMap(ax: original + [ax("Work", "Board")], windows: [home, work])
expectError(.incomplete) { _ = try ProfileCapture(dir: "Work", map: partial, from: browser) }
let omitted = WindowMap(ax: original, windows: [home, work, board])
expectError(.incomplete) { _ = try ProfileCapture(dir: "Work", map: omitted, from: browser) }
precondition(browser.closedWindows.isEmpty)

// Chrome appends Accessibility tab status suffixes to AXTitle that AppleScript omits.
let statusTitles = [
    "Inbox - Pinned",
    "Inbox - Part of group Work",
    "Inbox - Part of group Work - Ops",
    "Inbox - Part of unnamed group",
    "Inbox - Left view",
    "Inbox - Right view",
    "Inbox - Top view",
    "Inbox - Bottom view",
    "Inbox - Audio playing",
    "Inbox - Audio muted",
    "Inbox - High memory usage - 854 MB",
    "Inbox - Memory usage - 1.2\u{00A0}GB",
    "Inbox - Inactive tab - 52 MB freed up",
    "Inbox - Pinned - Audio playing - High memory usage - 854 MB",
    "Inbox - Left view - Part of group Work - Ops - Audio playing - High memory usage - 854 MB",
    "Inbox - You're sharing this tab with Gemini",
    "Inbox - Gemini is working on your task…",
]
for statusTitle in statusTitles {
    let pinnedMap = WindowMap(ax: [ax("Work", statusTitle), ax("Home", "Docs")], windows: [home, work])
    try check(pinnedMap.window(at: 0) == work)
    try check(ProfileCapture(dir: "Work", map: pinnedMap, from: browser).urls == [inbox.url])
}

// Non-status suffixes never falsely match or create ambiguity between sibling titles.
let nonStatusTitles = [
    "Inbox - Work",
    "Inbox - Pinnedly",
    "Inbox - Pinned - Work",
    "Inbox2 - Pinned",
    "Inbox - Part of group ",
    "Inbox - High memory usage - lots",
    "Inbox - lots freed up",
]
for nonStatus in nonStatusTitles {
    precondition(!ax("Home", nonStatus).matches(work))
}
precondition(!ax("Work", " - Pinned").matches(window("empty", "", "9")))
let siblingWork = window("h", "Inbox - Work", "2")
let siblingMap = WindowMap(ax: [ax("Work", "Inbox"), ax("Home", "Inbox - Work")], windows: [siblingWork, work])
try check(siblingMap.window(at: 0) == work)
try check(siblingMap.window(at: 1) == siblingWork)

// Real ambiguity between a pinned tab and a literal " - Pinned" page still fails closed.
let literalPinned = window("h", "Inbox - Pinned", "2")
let pinnedCollision = WindowMap(ax: [ax("Work", "Inbox - Pinned"), ax("Home", "Inbox - Pinned")],
                                windows: [literalPinned, work])
expectError(.incomplete) { _ = try pinnedCollision.window(at: 0) }
let duplicatePinned = WindowMap(ax: [ax("Work", "Inbox - Pinned"), ax("Home", "Inbox")], windows: [twin, work])
expectError(.incomplete) { _ = try duplicatePinned.window(at: 0) }
print("Window identity, ambiguity and partial capture checks passed")

// Search reads only visible, unambiguous windows. A private or hidden
// window must not be queried, even when its title matches an open tab.
let sameURL = ChromeTab(id: "second", url: inbox.url, title: "Second copy")
let searchable = Browser([home, work, board], ["w": [inbox, sameURL, blank], "h": [docs], "b": [project]])
let snapshot = try OpenTabList(ax: original + [ax("Work", "Board")], visibleDirs: ["Work"], from: searchable)
precondition(!snapshot.skippedWindow && searchable.tabReads == ["w", "b"])
precondition(snapshot.tabs.map(\.tab.id) == ["1", "second", "3"])
let target = snapshot.tabs[1]
precondition(target.dir == "Work" && target.windowID == work.id && target.tab.title == "Second copy")
searchable.tabReads = []
let ambiguousAX = [ax("Work", "Inbox"), ax("Hidden", "Inbox"), ax("Work", "Board")]
let partialSearch = try OpenTabList(ax: ambiguousAX, visibleDirs: ["Work"], from: searchable)
precondition(partialSearch.skippedWindow && partialSearch.tabs.map(\.tab.id) == ["3"])
precondition(searchable.tabReads == ["b"])
expectError(.incomplete) { _ = try target.select(in: searchable, ax: ambiguousAX) }
expectError(.changed) { _ = try target.select(in: searchable, ax: [ax("Other", "Inbox")]) }
searchable.pages["w"] = [inbox]
expectError(.changed) { _ = try target.select(in: searchable, ax: original) }
searchable.pages["w"] = [inbox, ChromeTab(id: sameURL.id, url: docs.url)]
expectError(.changed) { _ = try target.select(in: searchable, ax: original) }
precondition(searchable.selections.isEmpty)
searchable.pages["w"] = [ChromeTab(id: sameURL.id, url: sameURL.url, title: "Title changed"), inbox]
searchable.ignoresSelection = true
expectError(.changed) { _ = try target.select(in: searchable, ax: original) }
searchable.ignoresSelection = false
try check(target.select(in: searchable, ax: original.reversed()) == 1)
precondition(searchable.selections == [sameURL.id, sameURL.id])
precondition(searchable.open.first(where: { $0.id == work.id })?.activeTabID == sameURL.id)
precondition(searchable.closedTabs.isEmpty && searchable.closedWindows.isEmpty)
searchable.readDenied = true
expectError(.permission) { _ = try OpenTabList(ax: original, visibleDirs: ["Work"], from: searchable) }
print("Cross-profile tab visibility, ambiguity, duplicate URLs, reorder and stale selection checks passed")

let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
defer { try? FileManager.default.removeItem(at: folder) }
func store(_ filename: String) -> SessionStore { SessionStore(url: folder.appendingPathComponent(filename)) }

let full = WindowMap(ax: partial.ax, windows: [board, home, work])
let multi = Browser(full.windows, pages)
let capture = try ProfileCapture(dir: "Work", map: full, from: multi)
precondition(capture.urls == [inbox.url, project.url])
let sessions = store("sessions.json")
multi.readDenied = true
expectError(.permission) { _ = try ProfileCapture(dir: "Work", map: full, from: multi) }
expectError(.permission) { try capture.sleep(in: multi, store: sessions) }
multi.readDenied = false

// Invalid parent directory simulates write failure even when the process can write as root.
let invalid = store("file")
try Data("blocked".utf8).write(to: invalid.url)
let blocked = SessionStore(url: invalid.url.appendingPathComponent("sessions.json"))
expectError(.saveFailed) { try capture.sleep(in: multi, store: blocked) }
expectError(.saveFailed) { try capture.sleep(in: multi, store: invalid) }
try check(Data(contentsOf: invalid.url) == Data("blocked".utf8))
multi.pages["b"] = [project, docs]
expectError(.changed) { try capture.sleep(in: multi, store: sessions) }
multi.pages["b"] = [project]
try check(sessions.read().isEmpty)
precondition(multi.closedWindows.isEmpty)

// Save first, close exactly the captured IDs, verify the close and retain failed restores.
let late = window("late", "Other", "99")
multi.open.append(late)
try capture.sleep(in: multi, store: sessions)
precondition(multi.closedWindows == ["w", "b"] && multi.open == [home, late])
try check(capture.allClosed(in: multi))
let sleeping = try sessions.read()["Work"]!
precondition(sleeping.sleeping && sleeping.urls == capture.urls)
let refused = Browser(full.windows, pages)
refused.refusesClose = true
let refusedStore = store("refused.json")
try capture.sleep(in: refused, store: refusedStore)
try check(!capture.allClosed(in: refused))
try check(refusedStore.read()["Work"]?.sleeping == true)
let interrupted = Browser(full.windows, pages)
let interruptedStore = store("interrupted.json")
interrupted.afterFirstClose = { [weak interrupted] in interrupted?.pages["b"]?.append(docs) }
expectError(.notClosed) { try capture.sleep(in: interrupted, store: interruptedStore) }
try check(interruptedStore.read()["Work"]?.urls == capture.urls)
precondition(interrupted.closedWindows == ["w"] && interrupted.open.contains(board))
print("Sleep denial, persistence, revalidation and close checks passed")


var profile = Profile(dir: "Work", name: "Work", email: "", color: nil, accountName: nil)
profile.settings.opens = .pages
profile.settings.pages = [docs.url]
let plan = LaunchPlan(profile: profile, saved: sleeping)
precondition(plan.urls == capture.urls && plan.waking == sleeping)
try check(LaunchPlan(profile: profile, saved: sessions.read()["Work"]).urls == capture.urls)
precondition(!sleeping.restored(in: [inbox.url]))
precondition(sleeping.restored(in: [project.url, docs.url, inbox.url]))
let repeated = SavedSession(urls: [docs.url, docs.url])
precondition(!repeated.restored(in: [docs.url]))
precondition(repeated.missing(from: [docs.url]) == [docs.url])
precondition(sleeping.missing(from: [project.url, docs.url]) == [inbox.url])
precondition(repeated.restored(in: [docs.url, docs.url]))
do {
    try sessions.save(["Work": [docs.url]])
    preconditionFailure("A timer replaced a pending restore")
} catch SessionStore.Failure.pendingRestore { }
try sessions.acknowledgeWake(dir: "Work", expected: SavedSession(urls: capture.urls, savedAt: .distantPast, sleeping: true))
try check(sessions.read()["Work"] == sleeping)
try sessions.acknowledgeWake(dir: "Work", expected: sleeping)
let awake = try sessions.read()["Work"]!
precondition(!awake.sleeping && awake.urls == capture.urls)
precondition(LaunchPlan(profile: profile, saved: awake).urls == [docs.url])
profile.settings.opens = .lastSession
precondition(LaunchPlan(profile: profile, saved: awake).urls == capture.urls)
try sessions.save(["Work": []])
try check(sessions.read()["Work"]?.urls == [])
let legacy = store("legacy.json")
try Data(#"{"Work":{"urls":["https://work.example"],"savedAt":123}}"#.utf8).write(to: legacy.url)
try check(legacy.read()["Work"]?.sleeping == false)
try check(legacy.read()["Work"]?.savedAt == Date(timeIntervalSince1970: 123))
let onlyBlank = Browser([work], ["w": [ChromeTab(id: "1", url: blank.url)]])
let empty = try ProfileCapture(dir: "Work", map: map, from: onlyBlank)
expectError(.noPages) { try empty.sleep(in: onlyBlank, store: sessions) }
precondition(onlyBlank.closedWindows.isEmpty)
print("Wake retry, stale acknowledgements, duplicate URLs and legacy session checks passed")

// An existing copy, different URL, or tab arriving in an unrelated window is not a move.
let existing = ChromeTab(id: "5", url: inbox.url)
let arrival = ChromeTab(id: "6", url: inbox.url)
let sameSourceURL = ChromeTab(id: "8", url: inbox.url)
browser.pages["w"] = [inbox, sameSourceURL, blank]
browser.pages["h"] = [docs, existing]
let move = try TabMove(map: map, sourceIndex: 0, target: "Home", from: browser, chromeActive: true, unlocked: true)
let background = try TabMove(map: map, sourceIndex: 0, target: "Home", from: browser, chromeActive: false, unlocked: true)
let locked = try TabMove(map: map, sourceIndex: 0, target: "Home", from: browser, chromeActive: true, unlocked: false)
func receipt() throws -> MoveReceipt? {
    try move.receipt(in: browser, existingTargets: [ax("Home", "Docs")], newWindows: [], launchSucceeded: true)
}
try check(receipt() == nil)
browser.pages["h"]?.append(ChromeTab(id: arrival.id, url: docs.url))
try check(receipt() == nil)
browser.pages["h"] = [docs, existing, arrival]
try check(move.receipt(in: browser, existingTargets: [], newWindows: [], launchSucceeded: true) == nil)
browser.pages["h"]?.append(ChromeTab(id: "7", url: inbox.url))
try check(receipt() == nil)
browser.pages["h"] = [docs, existing, arrival]
try check(move.receipt(in: browser, existingTargets: [ax("Home", "Docs")], newWindows: [], launchSucceeded: false) == nil)
try check(move.receipt(in: browser, existingTargets: [ax("Other", "Docs")], newWindows: [], launchSucceeded: true) == nil)
let verified = try receipt()!
try check(!background.closeOriginal(in: browser, receipt: verified, stillUnlocked: true))
try check(!locked.closeOriginal(in: browser, receipt: verified, stillUnlocked: true))
try check(!move.closeOriginal(in: browser, receipt: verified, stillUnlocked: false))
precondition(browser.closedTabs.isEmpty)
precondition(verified.windowID == home.id && verified.tab == arrival)
browser.open = [window("w", "Inbox", sameSourceURL.id), home]
expectError(.unconfirmed) { _ = try move.closeOriginal(in: browser, receipt: verified, stillUnlocked: true) }
browser.open = [work, home]
browser.pages["w"] = [ChromeTab(id: "1", url: project.url), blank]
expectError(.unconfirmed) { _ = try move.closeOriginal(in: browser, receipt: verified, stillUnlocked: true) }
browser.pages["w"] = [inbox, sameSourceURL, blank]
browser.pages["h"] = [docs, existing]
expectError(.unconfirmed) { _ = try move.closeOriginal(in: browser, receipt: verified, stillUnlocked: true) }
precondition(browser.closedTabs.isEmpty)
browser.pages["h"] = [docs, existing, arrival]
browser.refusesClose = true
_ = try move.closeOriginal(in: browser, receipt: verified, stillUnlocked: true)
try check(!move.originalClosed(in: browser))
browser.refusesClose = false
_ = try move.closeOriginal(in: browser, receipt: verified, stillUnlocked: true)
try check(move.originalClosed(in: browser))
precondition(browser.closedTabs == ["1", "1"] && browser.pages["w"] == [sameSourceURL, blank])
precondition(browser.pages["h"] == [docs, existing, arrival])

// New target window with exactly the same title and frame as the source.
let cold = Browser([work], pages)
let coldMap = WindowMap(ax: [original[0]], windows: [work])
let coldMove = try TabMove(map: coldMap, sourceIndex: 0, target: "Home", from: cold, chromeActive: true, unlocked: true)
cold.open.append(window("new", "Inbox", arrival.id))
cold.pages["new"] = [arrival]
try check(coldMove.receipt(in: cold, existingTargets: [], newWindows: [ax("Other", "Inbox")], launchSucceeded: true) == nil)
let newReceipt = try coldMove.receipt(in: cold, existingTargets: [], newWindows: [ax("Home", "Inbox")], launchSucceeded: true)
try check(newReceipt?.tab == arrival)
print("Move identity, duplicate, changed source and verified destination checks passed")

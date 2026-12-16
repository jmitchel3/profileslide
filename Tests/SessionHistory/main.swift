import Foundation

func check(_ condition: @autoclosure () throws -> Bool, line: UInt = #line) throws {
    let ok = try condition()
    precondition(ok, "Failed check on line \(line)")
}

func expect<T: Error & Equatable>(_ expected: T, _ action: () throws -> Void, line: UInt = #line) {
    do {
        try action()
        preconditionFailure("Expected \(expected) on line \(line)")
    } catch {
        precondition(error as? T == expected, "Unexpected error \(error) on line \(line)")
    }
}

let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
defer { try? FileManager.default.removeItem(at: folder) }
let store = SessionStore(url: folder.appendingPathComponent("sessions.json"))
let a = "https://example.test/a"
let b = "https://example.test/b"
let c = "https://example.test/c"
let legacy = #"{"Work":{"urls":["https://example.test/a"],"savedAt":42}}"#
try Data(legacy.utf8).write(to: store.url)
var cache = SleepingProfileCache()
precondition(cache.read(store).isEmpty)
try check(store.archive(for: "Work")?.history.isEmpty == true)

// Neither timer repeats nor duplicate pages should displace useful history.
try store.save(["Work": [b, b], "Home": [c]])
let initial = try store.archive(for: "Work")!
precondition(initial.history.first?.savedAt == Date(timeIntervalSince1970: 42))
precondition(initial.history.first?.urls == [a])
try store.save(["Work": [b, b]])
try check(store.archive(for: "Work")?.history == initial.history)
try store.save(["Work": [a]])
try store.save(["Work": []])
let empty = try store.archive(for: "Work")!
precondition(empty.current.urls == [])
precondition(empty.history.map(\.urls) == [[a], [b, b]])
try check(empty.missingPages(for: empty.history[1], opened: [b, c]) == [b])
try check(empty.missingPages(for: empty.history[1], opened: [b, c, b]).isEmpty)
expect(SessionStore.Failure.staleSelection) { _ = try empty.missingPages(for: empty.current, opened: []) }

for n in 0..<12 { try store.save(["Work": ["https://example.test/\(n)"]]) }
let full = try store.archive(for: "Work")!
precondition(full.history.count == SessionArchive.historyLimit)
precondition(full.history.map(\.urls) == (6...10).reversed().map { ["https://example.test/\($0)"] })
expect(SessionStore.Failure.staleSelection) { _ = try full.missingPages(for: initial.current, opened: []) }
try check(store.archive(for: "Home")?.history.isEmpty == true)
try check(store.read()["Home"]?.urls == [c])
print("Legacy sessions, bounded distinct history, blank captures and duplicate-page recovery passed")

try store.save(["Work": [a, a, c]], sleeping: true)
let pending = try store.archive(for: "Work")!
precondition(cache.read(store) == ["Work"])
precondition(pending.current.sleeping && pending.history.allSatisfy { !$0.sleeping })
try check(pending.missingPages(for: pending.current, opened: [a]) == [a, c])
expect(SessionStore.Failure.pendingRestore) { _ = try pending.missingPages(for: pending.history[0], opened: []) }
expect(SessionStore.Failure.pendingRestore) { try store.save(["Work": [c], "Home": [a]]) }
try check(store.read()["Home"]?.urls == [c])
try store.save(["Home": [b]])
try store.clearHistory(for: "Work")
try check(store.archive(for: "Work")?.history.isEmpty == true)
try check(store.archive(for: "Home")?.history.first?.urls == [c])
try check(store.read()["Work"] == pending.current)
try check(store.acknowledgeWake(dir: "Work", expected: pending.current))
precondition(cache.read(store).isEmpty)
try check(store.read()["Work"]?.sleeping == false)
try store.save(["Work": [c]])
try check(store.archive(for: "Work")?.history.first?.sleeping == false)
let invalid = SessionArchive(current: SavedSession(urls: ["invalid"]), replacing: nil)
expect(SessionStore.Failure.invalidURL) { _ = try invalid.missingPages(for: invalid.current, opened: []) }
let broken = SessionStore(url: folder.appendingPathComponent("broken.json"))
let damaged = Data(#"{"Work":{"urls":[],"savedAt":42,"history":false}}"#.utf8)
try damaged.write(to: broken.url)
do {
    try broken.save(["Work": [a]])
    preconditionFailure("A write replaced a corrupt archive")
} catch is DecodingError {}
try check(Data(contentsOf: broken.url) == damaged)
print("Sleep badge refresh, pending wake protection, selective clearing and corrupt history checks passed")

func profile(_ name: String, hidden: Bool = false) -> Profile {
    var profile = Profile(dir: name, name: name, email: "", color: nil, accountName: nil)
    profile.settings.hidden = hidden
    return profile
}
let profiles = [profile("Work"), profile("Home"), profile("Hidden", hidden: true), profile("Closed")]
let open: Set<String> = ["Work", "Home", "Hidden", "Unknown"]
func plan(_ focused: String?, _ dirs: Set<String> = open) -> SleepPlan? {
    SleepPlan(profiles: profiles, openDirs: dirs, focusedDir: focused)
}
let confirmed = plan("Work")!
precondition(confirmed.targets.map(\.dir) == ["Home"])
precondition(plan(nil) == nil && plan("Hidden") == nil && plan("Unknown") == nil)
precondition(plan("Closed") == nil && plan("Work", ["Work", "Hidden"]) == nil)
precondition(confirmed.permits("Home", in: plan("Work")))
precondition(!confirmed.permits("Work", in: plan("Work")))
precondition(!confirmed.permits("Home", in: plan("Home")))
precondition(!confirmed.permits("Home", in: plan("Work", ["Work", "Closed"])))
precondition(!confirmed.permits("Closed", in: plan("Work", open.union(["Closed"]))))

var pinned = profiles
pinned[1].settings.keepAwake = true
let protectedPlan = SleepPlan(profiles: pinned, openDirs: open, focusedDir: "Work")
precondition(protectedPlan == nil)
precondition(!confirmed.permits("Home", in: protectedPlan))
let multiple = SleepPlan(profiles: pinned, openDirs: open.union(["Closed"]), focusedDir: "Work")
precondition(multiple?.targets.map(\.dir) == ["Closed"])
precondition(SleepPlan(profiles: pinned, openDirs: open, focusedDir: "Home")?.targets.map(\.dir) == ["Work"])

// Clock inputs are monotonic seconds. Exercise hours of idle time instantly.
var idle = IdleProfileTracker()
precondition(idle.next(in: confirmed, delay: .off, now: 0) == nil)
precondition(idle.next(in: confirmed, delay: .oneHour, now: 5000) == nil)
precondition(idle.next(in: confirmed, delay: .oneHour, now: 8599) == nil)
precondition(idle.next(in: confirmed, delay: .oneHour, now: 8600)?.dir == "Home")
precondition(!idle.isDue("Work", delay: .oneHour, now: 8600))
precondition(!idle.isDue("Home", delay: .twoHours, now: 8600))
idle.used("Home")
precondition(!idle.isDue("Home", delay: .oneHour, now: 8600))
precondition(idle.next(in: confirmed, delay: .oneHour, now: 8630) == nil)
precondition(idle.next(in: confirmed, delay: .twoHours, now: 12230) == nil)
precondition(idle.next(in: confirmed, delay: .twoHours, now: 19430)?.dir == "Home")
precondition(idle.next(in: protectedPlan, delay: .twoHours, now: 19431) == nil)
precondition(idle.next(in: confirmed, delay: .twoHours, now: 25000) == nil)
precondition(idle.next(in: plan("Home"), delay: .twoHours, now: 32200) == nil)
precondition(idle.next(in: confirmed, delay: .twoHours, now: 32300) == nil)
precondition(idle.next(in: confirmed, delay: .off, now: 40000) == nil)
precondition(idle.next(in: confirmed, delay: .twoHours, now: 50000) == nil)
let allOpen = plan("Work", open.union(["Closed"]))
precondition(idle.next(in: allOpen, delay: .fourHours, now: 60000) == nil)
precondition(idle.next(in: allOpen, delay: .fourHours, now: 74400)?.dir == "Home")
idle.used("Home")
precondition(idle.next(in: allOpen, delay: .fourHours, now: 74430)?.dir == "Closed")
print("Idle sleep opt-in, thresholds, Keep Awake, focus changes, interval changes and retries passed")

// Defensive check at the last possible point if focus changes during a
// multi-window transaction. A partial close always leaves recovery URLs.
final class FakeChrome: TabBrowser {
    var windowsInOrder: [ScriptWindowDescriptor]
    var closed = [String]()
    var changeFocusAfterFirstClose = false
    init(_ windows: [ScriptWindowDescriptor]) { windowsInOrder = windows }
    func windows() throws -> [ScriptWindowDescriptor] { windowsInOrder }
    func tabs(in windowID: String) throws -> [ChromeTab] {
        [ChromeTab(id: windowID, url: "https://example.test/\(windowID)")]
    }
    func closeWindow(id: String) throws {
        closed.append(id)
        windowsInOrder.removeAll { $0.id == id }
        if changeFocusAfterFirstClose, closed.count == 1 { windowsInOrder.reverse() }
    }
    func closeTab(id: String, in windowID: String) throws { preconditionFailure("Unexpected tab close") }
}
let windows = ["front", "one", "two"].map {
    ScriptWindowDescriptor(id: $0, frame: .zero, activeTitle: $0, activeTabID: $0)
}
let ax = windows.map {
    AXWindowDescriptor(dir: $0.id == "front" ? "Work" : "Home", frame: .zero,
                       title: "\($0.activeTitle) - Google Chrome - Profile")
}
let browser = FakeChrome(windows)
let capture = try ProfileCapture(dir: "Home", map: WindowMap(ax: ax, windows: windows), from: browser)
let batch = SessionStore(url: folder.appendingPathComponent("batch.json"))
expect(TabError.changed) { try capture.sleep(in: browser, store: batch, keepingFrontWindowID: "unknown") }
browser.windowsInOrder.reverse()
expect(TabError.changed) { try capture.sleep(in: browser, store: batch, keepingFrontWindowID: "two") }
precondition(browser.closed.isEmpty)
try check(batch.read().isEmpty)
browser.windowsInOrder = windows
browser.changeFocusAfterFirstClose = true
expect(TabError.notClosed) { try capture.sleep(in: browser, store: batch, keepingFrontWindowID: "front") }
precondition(browser.closed == ["one"])
try check(batch.read()["Home"]?.sleeping == true)
try check(batch.read()["Home"]?.urls == capture.urls)
let success = FakeChrome(windows)
try capture.sleep(in: success, store: batch, keepingFrontWindowID: "front")
precondition(success.closed == ["one", "two"])
try check(success.windows().map(\.id) == ["front"])
print("Sleep Others eligibility, focus changes, partial recovery and multi-window close checks passed")

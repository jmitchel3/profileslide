import Cocoa

// Opt-in manual integration test, using a new user-data directory and only
// direct Apple events. Never select a Chrome process by its name or bundle ID.
enum SmokeFailure: Error {
    case noChrome, wrongProcess, unexpectedContent, timeout(String), check(String)
}

func require(_ value: @autoclosure () throws -> Bool, _ text: String) throws {
    guard try value() else { throw SmokeFailure.check(text) }
}

func waitFor<T>(_ label: String, _ read: () throws -> T?) async throws -> T {
    let end = ContinuousClock.now + .seconds(12)
    while ContinuousClock.now < end {
        if let result = try read() { return result }
        try await Task.sleep(for: .milliseconds(180))
    }
    throw SmokeFailure.timeout(label)
}

let fm = FileManager.default
let root = fm.temporaryDirectory.resolvingSymlinksInPath()
    .appendingPathComponent("ProfileSlide-\(UUID().uuidString)", isDirectory: true)
let dataFolder = root.appendingPathComponent("Chrome")
let pages = ["one", "two", "three", "anchor"].map { root.appendingPathComponent($0 + ".html").absoluteString }
let sessions = SessionStore(url: root.appendingPathComponent("sessions.json"))
let chromeURL = URL(fileURLWithPath: "/Applications/Google Chrome.app")
let directoryFlag = "--user-data-dir=\(dataFolder.path)"
let options = [directoryFlag, "--no-first-run", "--no-default-browser-check", "--disable-background-networking", "--disable-sync"]

// The PID must be both the process we created and the owner of this unique folder.
func verifyProcess(_ app: NSRunningApplication) throws {
    guard app.bundleIdentifier == "com.google.Chrome", app.bundleURL == chromeURL, !app.isTerminated else {
        throw SmokeFailure.wrongProcess
    }
    let ps = Process()
    ps.executableURL = URL(fileURLWithPath: "/bin/ps")
    ps.arguments = ["-ww", "-p", String(app.processIdentifier), "-o", "args="]
    let output = Pipe()
    ps.standardOutput = output
    try ps.run()
    let args = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
    ps.waitUntilExit()
    guard ps.terminationStatus == 0, args.contains(" \(directoryFlag) ") else { throw SmokeFailure.wrongProcess }
}

struct Instance {
    let app: NSRunningApplication
    let events: ChromeEvents

    func verifiedWindows() throws -> [ScriptWindowDescriptor] {
        try verifyProcess(app)
        let windows = try events.windows()
        for win in windows {
            let tabs = try events.tabs(in: win.id)
            guard !tabs.isEmpty, tabs.allSatisfy({ pages.contains($0.url) || $0.isNewTab || $0.url == "about:blank" }) else {
                throw SmokeFailure.unexpectedContent
            }
        }
        return windows
    }

    func open(_ urls: [String], profile: String) throws {
        try verifyProcess(app)
        guard urls.allSatisfy({ pages.contains($0) || $0 == "about:blank" }), let executable = app.executableURL else {
            throw SmokeFailure.unexpectedContent
        }
        let process = chromeProfileProcess(dir: profile, urls: urls, runningExecutable: executable)
        guard process.executableURL == executable, let arguments = process.arguments else { throw SmokeFailure.wrongProcess }
        process.arguments = options + arguments
        try process.run()
        process.waitUntilExit()
        try require(process.terminationStatus == 0, "Chrome handoff")
        app.hide()
    }

    func stop() async throws {
        if app.isTerminated { return }
        _ = try verifiedWindows()
        try require(app.terminate(), "Quit temporary instance")
        let _: Bool = try await waitFor("Chrome shutdown") { app.isTerminated ? true : nil }
    }
}

private var running: Instance?

func start(_ urls: [String], profile: String) async throws -> Instance {
    guard urls.allSatisfy(pages.contains), running == nil else { throw SmokeFailure.unexpectedContent }
    let config = NSWorkspace.OpenConfiguration()
    config.createsNewApplicationInstance = true
    config.activates = false
    config.arguments = options + ["--profile-directory=" + profile] + urls
    let app = try await NSWorkspace.shared.openApplication(at: chromeURL, configuration: config)
    try verifyProcess(app)
    let instance = Instance(app: app, events: ChromeEvents(pid: app.processIdentifier))
    running = instance
    let _: Bool = try await waitFor("initial pages") {
        do {
            let wins = try instance.verifiedWindows()
            for w in wins where try instance.events.tabs(in: w.id).map(\.url) == urls { return true }
        } catch TabError.unavailable { return nil }
          catch TabError.incomplete { return nil }
          catch SmokeFailure.unexpectedContent { return nil }
        return nil
    }
    return instance
}

// Build the AX side of the match from our known fixtures. The process,
// frame, active title, IDs, URL reads, writes, moves and closes are real.
func describe(_ w: ScriptWindowDescriptor, _ dir: String) -> AXWindowDescriptor {
    AXWindowDescriptor(dir: dir, frame: w.frame, title: w.activeTitle + " - Google Chrome - " + dir)
}

// Exercise the actual cold-start command builder twice before a running
// app is known. Inject the unique data directory before starting *either*
// process, and only use the installed binary and our own local fixtures.
func checkColdHandoffs() async throws {
    let requests = [("Default", pages[0]), ("Profile 1", pages[3])]
    let processes = try requests.map { dir, url in
        let process = chromeProfileProcess(dir: dir, urls: [url], runningExecutable: nil)
        guard let executable = process.executableURL, executable == Bundle(url: chromeURL)?.executableURL,
              process.arguments == ["--profile-directory=\(dir)", url] else { throw SmokeFailure.wrongProcess }
        process.arguments = options + (process.arguments ?? [])
        return process
    }
    defer {
        // Both processes were created here, with this test's data folder.
        for process in processes where process.isRunning { process.terminate() }
    }
    for process in processes { try process.run() }
    // Either launcher can become the long-running Chrome process. Both can
    // briefly be registered, so wait for the one actually hosting both pages.
    let instance: Instance = try await waitFor("two simultaneous cold handoffs") {
        for process in processes where process.isRunning {
            guard let app = NSRunningApplication(processIdentifier: process.processIdentifier),
                  app.isFinishedLaunching, app.bundleURL == chromeURL else { continue }
            let candidate = Instance(app: app, events: ChromeEvents(pid: app.processIdentifier))
            guard let windows = try? candidate.verifiedWindows(), windows.count == 2,
                  let results = try? windows.map({ try candidate.events.tabs(in: $0.id).map(\.url) }),
                  requests.allSatisfy({ results.contains([$0.1]) }) else { continue }
            return candidate
        }
        return nil
    }
    running = instance
    let windows = try instance.verifiedWindows()
    let original = try windows.first(where: { try instance.events.tabs(in: $0.id).map(\.url) == [pages[0]] })
    guard let original else { throw SmokeFailure.check("Default profile fixture") }
    let profile = Profile(dir: "Default", name: "Practice", email: "", color: nil, accountName: nil)
    let blank = try PageRequest.links([]).plan(for: profile, saved: nil)
    try instance.open(blank.urls, profile: profile.dir)
    let _: Bool = try await waitFor("blank tab in the requested profile") {
        guard let current = try? instance.verifiedWindows(), current.count == 2,
              let window = current.first(where: { $0.id == original.id }),
              let tabs = try? instance.events.tabs(in: original.id), tabs.count == 2,
              tabs.contains(where: { $0.id == window.activeTabID && $0.url == "about:blank" }) else { return nil }
        return true
    }
    print("PASS  Blank New Tab opened in the requested Chrome profile.")
    let beforeSleep = try instance.verifiedWindows()
    guard beforeSleep.count == 2 else { throw SmokeFailure.check("Two windows before idle sleep") }
    let ax = beforeSleep.map { describe($0, $0.id == original.id ? "Default" : "Profile 1") }
    let profiles = [profile, Profile(dir: "Profile 1", name: "Work", email: "", color: nil, accountName: nil)]
    let open = Set(ax.compactMap(\.dir))
    let plan = SleepPlan(profiles: profiles, openDirs: open, focusedDir: ax[0].dir)
    var timer = IdleProfileTracker()
    try require(timer.next(in: plan, delay: .oneHour, now: 0) == nil, "No early sleep")
    guard let idle = timer.next(in: plan, delay: .oneHour, now: 3600),
          idle.dir == ax[1].dir else { throw SmokeFailure.check("Only background profile eligible") }
    let map = WindowMap(ax: ax, windows: beforeSleep)
    let capture = try ProfileCapture(dir: idle.dir, map: map, from: instance.events)
    let keep = try map.window(at: 0)
    _ = try instance.verifiedWindows()
    try capture.sleep(in: instance.events, store: sessions, keepingFrontWindowID: keep.id)
    let _: Bool = try await waitFor("idle sleep") { try capture.allClosed(in: instance.events) ? true : nil }
    try require(instance.verifiedWindows().map(\.id) == [keep.id], "Kept the front window open")
    let saved = try sessions.read()[idle.dir]
    try require(saved?.sleeping == true && saved?.urls == capture.urls, "Background URLs saved")
    print("PASS  Simulated one idle hour. Chrome closed only the background profile and kept its saved URLs.")
    try await instance.stop()
    running = nil
    print("PASS  Both links opened in separate windows when two profiles were launched from cold.")
}

func exercise() async throws {
    guard fm.fileExists(atPath: chromeURL.path) else { throw SmokeFailure.noChrome }
    try fm.createDirectory(at: root, withIntermediateDirectories: false)
    let titles = ["Shared", "Shared", "Destination", "Anchor"]
    for (i, page) in pages.enumerated() {
        try "<title>Practice \(titles[i])</title><p>Local test page \(i)</p>"
            .write(to: URL(string: page)!, atomically: true, encoding: .utf8)
    }
    let first = try await start([pages[0], pages[1]], profile: "Default")
    let original = try first.verifiedWindows()
    try require(original.count == 1, "One source window")
    try first.open([pages[2]], profile: "Profile 1")
    let windows: [ScriptWindowDescriptor] = try await waitFor("two profiles") {
        guard let wins = try? first.verifiedWindows(), wins.count == 2,
              wins.allSatisfy({ $0.activeTitle.hasPrefix("Practice ") }) else { return nil }
        return wins
    }
    let events = first.events
    guard let source = windows.first(where: { $0.id == original[0].id }),
          let destination = windows.first(where: { $0.id != source.id }) else {
        throw SmokeFailure.check("Two distinct windows")
    }
    try require(events.tabs(in: destination.id).map(\.url) == [pages[2]], "One destination page")
    let map = WindowMap(ax: [describe(source, "Default"), describe(destination, "Profile 1")], windows: windows)
    let listing = try OpenTabList(ax: map.ax, visibleDirs: ["Default", "Profile 1"], from: events)
    let shared = listing.tabs.filter { $0.tab.title == "Practice Shared" && $0.dir == "Default" }
    guard shared.count == 2, listing.tabs.count == 3,
          let previous = shared.first(where: { $0.tab.id == source.activeTabID }),
          let next = shared.first(where: { $0.tab.id != source.activeTabID }) else {
        throw SmokeFailure.check("Cross-profile search with duplicate titles")
    }
    _ = try first.verifiedWindows()
    try require(next.select(in: events, ax: map.ax) == 0, "Selected exact source tab")
    try require(first.verifiedWindows().first(where: { $0.id == source.id })?.activeTabID == next.tab.id,
                "Chrome selected the requested ID")
    try require(previous.select(in: events, ax: map.ax) == 0, "Restored original active tab")
    try require(first.verifiedWindows().count == 2, "Tab search preserved both windows")
    print("PASS  Search read both profiles and switched duplicate-titled tabs by ID.")
    let move = try TabMove(map: map, sourceIndex: 0, target: "Profile 1",
                           from: events, chromeActive: true, unlocked: true)
    let remaining = [pages[0], pages[1]].filter { $0 != move.source.url }
    try require(remaining.count == 1, "Source identity")
    // A launcher that started but subsequently failed must not permit a close.
    let failed = Process()
    failed.executableURL = URL(fileURLWithPath: "/usr/bin/false")
    try failed.run()
    failed.waitUntilExit()
    try require(failed.terminationStatus != 0, "Failed handoff")
    try require(move.receipt(in: events, existingTargets: [describe(destination, "Profile 1")],
                             newWindows: [], launchSucceeded: failed.terminationStatus == 0) == nil, "No receipt")
    try require(events.tabs(in: source.id).count == 2, "No early close")
    print("PASS  Failed handoff retained both source tabs.")
    try first.open([move.source.url], profile: "Profile 1")
    // Once the active titles match, only the pre-launch window IDs distinguish
    // the destination from the source if the frames also happen to match.
    let receipt: MoveReceipt = try await waitFor("matching tab") {
        guard let wins = try? first.verifiedWindows(), let updated = wins.first(where: { $0.id == destination.id }),
              updated.activeTitle == source.activeTitle else { return nil }
        return try move.receipt(in: events, existingTargets: [describe(updated, "Profile 1")],
                                newWindows: [], launchSucceeded: true)
    }
    try require(receipt.windowID == destination.id, "Receipt belonged to the requested profile")
    let duplicated = try first.verifiedWindows()
    try require(duplicated.count == 2 && Set(duplicated.map(\.activeTitle)).count == 1, "Duplicate window titles")
    try require(move.closeOriginal(in: events, receipt: receipt, stillUnlocked: true), "Verified close request")
    let _: Bool = try await waitFor("source close") { try move.originalClosed(in: events) ? true : nil }
    try require(events.tabs(in: source.id).map(\.url) == remaining, "The other source tab survived")
    print("PASS  Move verified a new tab by ID with duplicate active titles and closed only the original.")
    try first.open([pages[3]], profile: "Profile 1")
    let latest: [ScriptWindowDescriptor] = try await waitFor("distinct title") {
        guard let wins = try? first.verifiedWindows(), wins.count == 2,
              wins.contains(where: { $0.id == destination.id && $0.activeTitle == "Practice Anchor" })
        else { return nil }
        return wins
    }
    let ax = latest.map { describe($0, $0.id == source.id ? "Default" : "Profile 1") }
    let capture = try ProfileCapture(dir: "Profile 1", map: WindowMap(ax: ax, windows: latest), from: events)
    try require(capture.urls == [pages[2], move.source.url, pages[3]], "All target URLs")
    _ = try first.verifiedWindows()
    try capture.sleep(in: events, store: sessions)
    let _: Bool = try await waitFor("sleep close") { try capture.allClosed(in: events) ? true : nil }
    try require(first.verifiedWindows().map(\.id) == [source.id], "Source window still open")
    print("PASS  Sleep saved all three target pages and closed only the intended window.")
    try await first.stop()
    running = nil

    let profile = Profile(dir: "Profile 1", name: "Practice", email: "", color: nil, accountName: nil)
    let saved = try sessions.read()[profile.dir]
    let plan = try PageRequest.wake(move.source.url).plan(for: profile, saved: saved)
    guard let expected = plan.waking, expected.urls == capture.urls, let requested = plan.focusURL,
          requested == move.source.url else { throw SmokeFailure.check("Pending restore") }
    let second = try await start(plan.urls, profile: profile.dir)
    try require(second.app.processIdentifier != first.app.processIdentifier, "New Chrome PID")
    let restored = try second.verifiedWindows()
    try require(restored.count == 1, "One restored window")
    let actual = try second.events.tabs(in: restored[0].id).map(\.url)
    try require(expected.restored(in: actual), "Restored pages")
    let restoredAX = restored.map { describe($0, profile.dir) }
    let restoredTabs = try OpenTabList(ax: restoredAX, visibleDirs: [profile.dir], from: second.events)
    guard let selected = restoredTabs.tabs.first(where: { $0.tab.url == requested }) else {
        throw SmokeFailure.check("Requested saved page")
    }
    _ = try selected.select(in: second.events, ax: restoredAX)
    try require(second.verifiedWindows().first?.activeTabID == selected.tab.id, "Selected the requested restored tab")
    try require(second.events.tabs(in: restored[0].id).map(\.url) == actual, "No duplicate on selection")
    print("PASS  Selected a sleeping search result after restart without duplicating the tab.")
    try require(sessions.acknowledgeWake(dir: profile.dir, expected: expected), "Wake acknowledgement")
    try require(sessions.read()[profile.dir]?.sleeping == false, "Wake flag cleared")
    print("PASS  All three saved pages restored after a Chrome restart. Only then was the flag cleared.")
    try await second.stop()
    running = nil
    try await checkColdHandoffs()
}

do {
    try await exercise()
    try fm.removeItem(at: root)
    print("PASS  Disposable Chrome processes quit and the temporary files were removed.")
} catch {
    print("Stopped:", error)
    if let running { try? await running.stop() }
    print("Temporary data retained for inspection at", root.path)
    exit(1)
}

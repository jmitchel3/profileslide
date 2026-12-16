import Cocoa

/// Keep Accessibility elements on the main thread. Apple events use immutable
/// descriptions and the PID of the same running application on a serial actor.
struct ChromeWindows {
    let chrome: NSRunningApplication
    let app: AXUIElement
    let focused: AXUIElement?
    let wasActive: Bool
    let elements: [AXUIElement]
    let descriptions: [AXWindowDescriptor]

    init(_ chrome: NSRunningApplication) throws {
        guard !chrome.isTerminated else { throw TabError.unavailable }
        self.chrome = chrome
        wasActive = chrome.isActive
        app = chromeAX(chrome)
        focused = element(app, kAXFocusedWindowAttribute)
        let profiles = loadProfiles()
        guard let windows = attr(app, kAXWindowsAttribute) as? [AXUIElement] else { throw TabError.unavailable }
        var elements: [AXUIElement] = []
        var descriptions: [AXWindowDescriptor] = []
        for w in windows {
            guard let subrole = str(w, kAXSubroleAttribute) else { throw TabError.incomplete }
            guard subrole == kAXStandardWindowSubrole else { continue }
            guard let title = str(w, kAXTitleAttribute), let rect = frame(w) else { throw TabError.incomplete }
            elements.append(w)
            descriptions.append(AXWindowDescriptor(dir: profileDir(forWindowTitle: title, profiles),
                                                   frame: rect, title: title))
        }
        self.elements = elements
        self.descriptions = descriptions
    }

    func index(of window: AXUIElement) -> Int? { elements.firstIndex { CFEqual(window, $0) } }

    var focusedIndex: Int? { focused.flatMap(index(of:)) }
    var focusedDir: String? { focusedIndex.flatMap { descriptions[$0].dir } }

    var sleepPlan: SleepPlan? {
        SleepPlan(profiles: orderedProfiles(), openDirs: Set(descriptions.compactMap(\.dir)), focusedDir: focusedDir)
    }

    func unchanged(in latest: ChromeWindows, for dir: String) -> Bool {
        let original = descriptions.indices.filter { descriptions[$0].dir == dir }
        guard original.count == latest.descriptions.filter({ $0.dir == dir }).count else { return false }
        return original.allSatisfy { index in
            guard let updated = latest.index(of: elements[index]) else { return false }
            return latest.descriptions[updated] == descriptions[index]
        }
    }

    func capture(dir: String) async throws -> ProfileCapture {
        let ax = descriptions
        let capture = try await ChromeAutomation.shared.run(pid: chrome.processIdentifier) { browser in
            let map = try WindowMap(ax: ax, windows: browser.windows())
            return try ProfileCapture(dir: dir, map: map, from: browser)
        }
        guard try unchanged(in: ChromeWindows(chrome), for: dir) else { throw TabError.changed }
        return capture
    }
}

func readChromeTabs(for dir: String) async throws -> [String] {
    guard let chrome = chromeApp() else { throw TabError.unavailable }
    return try await ChromeWindows(chrome).capture(dir: dir).urls
}

func verifyRestore(dir: String, expected: SavedSession, attempts: Int = 8) async -> Bool {
    // Chrome may create the window before all of its tabs arrive.
    for _ in 0..<attempts {
        if let urls = try? await readChromeTabs(for: dir), expected.restored(in: urls) {
            if !expected.sleeping { return true }
            return (try? SessionStore.shared.acknowledgeWake(dir: dir, expected: expected)) == true
        }
        do { try await Task.sleep(for: .milliseconds(300)) } catch { return false }
    }
    return false
}

func confirmWake(of profile: Profile, expected: SavedSession) {
    Task { @MainActor in
        guard !(await verifyRestore(dir: profile.dir, expected: expected)),
              (try? SessionStore.shared.read()[profile.dir]) == expected else { return }
        showTabResult(profile, "Restore unconfirmed. Retry in Settings.", over: nil, error: true)
    }
}

private var snapshotInProgress = false
private var tabActionInProgress = false

enum SessionRecoveryError: Error { case busy, launchFailed, unconfirmed }

/// Restore by opening missing pages only. Never replace open tabs or promote
/// a historical snapshot to the current pending restore.
func restoreSnapshot(_ selected: SavedSession, for profile: Profile) async throws -> Int {
    let dir = profile.dir
    guard !tabActionInProgress, !pendingOpen.isOpening(dir) else { throw SessionRecoveryError.busy }
    tabActionInProgress = true
    defer {
        tabActionInProgress = false
        overlay?.refresh()
        MenuBarController.shared.updateButton()
    }
    let chrome = chromeApp()
    let before = try chrome.map { try ChromeWindows($0) }
    var opened = [String]()
    if let before {
        let ax = before.descriptions
        // An ambiguous capture cannot be treated as a closed profile.
        opened = try await ChromeAutomation.shared.run(pid: before.chrome.processIdentifier) { browser in
            let map = try WindowMap(ax: ax, windows: browser.windows())
            if try map.windows(for: dir).isEmpty { return [] }
            return try ProfileCapture(dir: dir, map: map, from: browser).urls
        }
        guard try before.unchanged(in: ChromeWindows(before.chrome), for: dir) else { throw TabError.changed }
    }
    guard chrome?.processIdentifier == chromeApp()?.processIdentifier,
          orderedProfiles(includeHidden: true).contains(where: { $0.dir == dir }),
          !pendingOpen.isOpening(dir), let archive = try SessionStore.shared.archive(for: dir)
    else { throw SessionStore.Failure.staleSelection }
    let missing = try archive.missingPages(for: selected, opened: opened)
    if missing.isEmpty {
        if selected.sleeping, try !SessionStore.shared.acknowledgeWake(dir: dir, expected: selected) {
            throw SessionStore.Failure.staleSelection
        }
        return 0
    }
    var attempt: UUID?
    if before?.descriptions.contains(where: { $0.dir == dir }) != true {
        attempt = pendingOpen.watch(target: profile, in: before?.app, excluding: before?.elements ?? [],
                                    referenceFrame: nil, showArrivalHUD: false)
    }
    defer { if let attempt { pendingOpen.clear(dir: dir, id: attempt) } }
    guard launchChromeProfile(dir: dir, urls: missing, chrome: chrome) else { throw SessionRecoveryError.launchFailed }
    guard await verifyRestore(dir: dir, expected: selected, attempts: 20) else { throw SessionRecoveryError.unconfirmed }
    return missing.count
}

/// Never write a partial profile or let an older timer overwrite a sleep restore.
func snapshotSessionsIfNeeded() {
    guard !snapshotInProgress, !tabActionInProgress, let chrome = chromeApp() else { return }
    let dirs = orderedProfiles(includeHidden: true).filter { $0.settings.opens == .lastSession }.map(\.dir)
    guard !dirs.isEmpty else { return }
    snapshotInProgress = true
    Task { @MainActor in
        defer { snapshotInProgress = false }
        guard let before = try? ChromeWindows(chrome) else { return }
        let ax = before.descriptions
        guard let tabs = try? await ChromeAutomation.shared.run(pid: chrome.processIdentifier, { browser in
            let map = try WindowMap(ax: ax, windows: browser.windows())
            var result = [String: [String]]()
            for dir in dirs {
                result[dir] = try? ProfileCapture(dir: dir, map: map, from: browser).urls
            }
            return result
        }), !tabActionInProgress, let current = try? ChromeWindows(chrome) else { return }
        for (dir, urls) in tabs where before.unchanged(in: current, for: dir) {
            do { try SessionStore.shared.save([dir: urls]) }
            catch SessionStore.Failure.pendingRestore { continue }
            catch { log("could not save automatic snapshot") }
        }
    }
}

private var sessionTimer: Timer?
private var idleProfiles = IdleProfileTracker()
private var previousCheck: ChromeWindows?

func resetIdleTimers() {
    idleProfiles = IdleProfileTracker()
    previousCheck = nil
}

/// A visit shorter than the session timer's 30-second interval still counts.
func noteProfileActivity(_ dir: String?) {
    idleProfiles.used(dir)
}

private func sleepIdleProfileIfNeeded() {
    let delay = preferences().idleSleep
    guard delay != .off, settingsModel?.saveFailed != true,
          let chrome = chromeApp(), chrome.isActive,
          let windows = try? ChromeWindows(chrome), let plan = windows.sleepPlan else {
        resetIdleTimers()
        return
    }
    if let previousCheck, !previousCheck.chrome.isTerminated,
       previousCheck.chrome.processIdentifier == chrome.processIdentifier {
        // Reset on new or replaced windows and active-page changes, including
        // ones that happened while another application was in front.
        for target in plan.targets where !previousCheck.unchanged(in: windows, for: target.dir) {
            noteProfileActivity(target.dir)
        }
    } else {
        resetIdleTimers()
    }
    previousCheck = windows
    guard let target = idleProfiles.next(in: plan, delay: delay, now: ProcessInfo.processInfo.systemUptime),
          !snapshotInProgress, !tabActionInProgress, !QuickSwitcher.shared.isVisible,
          !OpenPrompt.shared.isVisible, !pendingOpen.isOpening(target.dir) else { return }
    // Limit each tick to a single profile. A failed close or capture must
    // wait for a fresh interval before it can be tried again.
    tabActionInProgress = true
    Task { @MainActor in
        defer {
            noteProfileActivity(target.dir)
            tabActionInProgress = false
            overlay?.refresh()
            MenuBarController.shared.updateButton()
        }
        do {
            guard try SessionStore.shared.read()[target.dir]?.sleeping != true else { return }
            _ = try await saveAndClose(target, before: windows, plan: plan, automatic: true)
        } catch {
            log("idle profile sleep skipped or unconfirmed")
        }
    }
}

private func syncSessionTimer() {
    if chromeApp()?.isActive == true {
        if sessionTimer == nil {
            sessionTimer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { _ in
                MainActor.assumeIsolated {
                    sleepIdleProfileIfNeeded()
                    snapshotSessionsIfNeeded()
                }
            }
        }
    } else if sessionTimer != nil {
        sessionTimer?.invalidate()
        sessionTimer = nil
        snapshotSessionsIfNeeded()
    }
}

func startSessionSnapshots() {
    NSWorkspace.shared.notificationCenter.addObserver(
        forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
    ) { _ in MainActor.assumeIsolated { syncSessionTimer() } }
    syncSessionTimer()
}

private func showTabResult(_ target: Profile, _ message: String, over rect: CGRect?, error: Bool = false) {
    SwitchHUD.shared.show(profile: target, profiles: orderedProfiles(), openDirs: openProfileDirs(),
                          subtitle: message, over: rect, isError: error)
    if !error { performSwitchHaptic() }
    overlay?.refresh()
    MenuBarController.shared.updateButton()
}

private func performTabAction(_ target: Profile,
                              _ action: @escaping @MainActor (ChromeWindows) async throws -> String) {
    guard let chrome = chromeApp() else {
        showTabResult(target, TabError.unavailable.message, over: nil, error: true)
        return
    }
    let rect = element(chromeAX(chrome), kAXFocusedWindowAttribute).flatMap(frame)
    guard !tabActionInProgress else {
        showTabResult(target, "Another tab action is still in progress.", over: rect, error: true)
        return
    }
    let before: ChromeWindows
    do { before = try ChromeWindows(chrome) }
    catch {
        showTabResult(target, ((error as? TabError) ?? .unavailable).message, over: rect, error: true)
        return
    }
    tabActionInProgress = true
    Task { @MainActor in
        defer { tabActionInProgress = false }
        do {
            let message = try await action(before)
            showTabResult(target, message, over: rect)
        } catch {
            let problem = (error as? TabError) ?? .unavailable
            log("tab action failed: \(problem)")
            showTabResult(target, problem.message, over: rect, error: true)
        }
    }
}

private func saveAndClose(_ target: Profile, before: ChromeWindows, plan: SleepPlan? = nil,
                          automatic: Bool = false) async throws -> Int {
    let pid = before.chrome.processIdentifier
    let ax = before.descriptions
    let focus = before.focusedIndex
    let dir = target.dir
    let protectFocus = plan != nil
    let (saved, keepID) = try await ChromeAutomation.shared.run(pid: pid) { browser in
        let map = try WindowMap(ax: ax, windows: browser.windows())
        let front = try protectFocus ? focus.map { try map.window(at: $0).id } : nil
        return (try ProfileCapture(dir: dir, map: map, from: browser), front)
    }

    let current = try ChromeWindows(before.chrome)
    guard before.unchanged(in: current, for: dir) else { throw TabError.changed }
    if let plan {
        guard keepID != nil, let focused = before.focused, let latest = current.focused,
              CFEqual(focused, latest), plan.permits(dir, in: current.sleepPlan),
              !pendingOpen.isOpening(dir) else { throw TabError.changed }
    }
    if automatic {
        guard plan != nil, current.wasActive, !QuickSwitcher.shared.isVisible, !OpenPrompt.shared.isVisible,
              idleProfiles.isDue(dir, delay: preferences().idleSleep, now: ProcessInfo.processInfo.systemUptime)
        else { throw TabError.changed }
    }
    try await ChromeAutomation.shared.run(pid: pid) { browser in
        try saved.sleep(in: browser, store: .shared, keepingFrontWindowID: keepID)
    }
    for _ in 0..<12 {
        try await Task.sleep(for: .milliseconds(100))
        guard let closed = try? await ChromeAutomation.shared.run(pid: pid, { try saved.allClosed(in: $0) })
        else { throw TabError.notClosed }
        if closed { return saved.captures.count }
    }
    throw TabError.notClosed
}

func sleepProfile(_ target: Profile) {
    performTabAction(target) { before in
        let count = try await saveAndClose(target, before: before)
        return "Saved tabs and closed \(count == 1 ? "window" : "windows")"
    }
}

func sleepOtherProfiles() {
    guard !tabActionInProgress, let chrome = chromeApp(),
          let before = try? ChromeWindows(chrome), let plan = before.sleepPlan else {
        SleepReport.unavailable()
        return
    }
    tabActionInProgress = true
    guard SleepReport.confirm(plan) else {
        tabActionInProgress = false
        return
    }
    Task { @MainActor in
        var report = SleepReport()
        // Reacquire all AX identities between profiles. No newly opened or
        // newly hidden profile may enter the confirmed batch.
        for target in plan.targets {
            do {
                let latest = try ChromeWindows(chrome)
                guard plan.permits(target.dir, in: latest.sleepPlan),
                      before.unchanged(in: latest, for: target.dir),
                      !pendingOpen.isOpening(target.dir) else { throw TabError.changed }
                let count = try await saveAndClose(target, before: latest, plan: plan)
                report.succeeded(target, windows: count)
            } catch {
                report.failed(target, reason: (error as? TabError) ?? .unavailable)
            }
        }
        tabActionInProgress = false
        overlay?.refresh()
        MenuBarController.shared.updateButton()
        report.show()
    }
}

// A successful Process.run only means the launcher started. Wait for the
// handoff to finish and for a new, matching destination tab to be observed.
@MainActor
private final class Handoff {
    var succeeded: Bool?
}

func moveCurrentTab(to target: Profile) {
    noteProfileActivity(target.dir)
    performTabAction(target) { before in
        let chrome = before.chrome
        let pid = chrome.processIdentifier
        guard let source = before.focused,
              let index = before.index(of: source), let sourceDir = before.descriptions[index].dir else {
            throw TabError.incomplete
        }
        let active = before.wasActive && chrome.isActive
        let unlocked = active && canCloseForMove(in: source)
        let ax = before.descriptions
        let dir = target.dir
        let move = try await ChromeAutomation.shared.run(pid: pid) { browser in
            let map = try WindowMap(ax: ax, windows: browser.windows())
            return try TabMove(map: map, sourceIndex: index, target: dir, from: browser,
                               chromeActive: active, unlocked: unlocked)
        }
        let current = try ChromeWindows(chrome)
        guard before.unchanged(in: current, for: sourceDir), before.unchanged(in: current, for: dir),
              let focused = element(before.app, kAXFocusedWindowAttribute), CFEqual(source, focused) else {
            throw TabError.changed
        }

        let handoff = Handoff()
        var attempt: UUID?
        var urls = [move.source.url]
        if move.targetWindows.isEmpty {
            guard !pendingOpen.isOpening(dir) else { throw TabError.changed }
            let saved: SavedSession?
            do { saved = try SessionStore.shared.read()[dir] }
            catch { throw TabError.readFailed }
            let waking = saved?.sleeping == true ? saved : nil
            if let waking { urls += waking.missing(from: urls) }
            let ref = preferences().syncWindowFrame && !isFullscreen(source) ? frame(source) : nil
            attempt = pendingOpen.watch(target: target, in: before.app, excluding: before.elements,
                                        referenceFrame: ref, showArrivalHUD: false, waking: waking)
        }
        guard launchChromeProfile(dir: dir, urls: urls, chrome: chrome,
                                  onExit: { handoff.succeeded = $0 }) else {
            if let attempt { pendingOpen.clear(dir: dir, id: attempt) }
            throw TabError.unconfirmed
        }

        let deadline = ContinuousClock.now + .seconds(8)
        var receipt: MoveReceipt?
        while ContinuousClock.now < deadline, handoff.succeeded != false, !chrome.isTerminated {
            try await Task.sleep(for: .milliseconds(150))
            guard let success = handoff.succeeded, success, let current = try? ChromeWindows(chrome) else { continue }
            var existing: [AXWindowDescriptor] = []
            var new: [AXWindowDescriptor] = []
            for (i, window) in current.elements.enumerated() {
                if let previous = before.index(of: window) {
                    if before.descriptions[previous].dir == dir && current.descriptions[i].dir == dir {
                        existing.append(current.descriptions[i])
                    }
                } else {
                    new.append(current.descriptions[i])
                }
            }
            receipt = try? await ChromeAutomation.shared.run(pid: pid) { [existing, new] browser in
                try move.receipt(in: browser, existingTargets: existing, newWindows: new, launchSucceeded: success)
            }
            if receipt != nil { break }
        }
        guard let receipt else {
            if let attempt { pendingOpen.clear(dir: dir, id: attempt) }
            throw TabError.unconfirmed
        }
        guard !chrome.isTerminated else { throw TabError.checkOriginal }
        let stillUnlocked = unlocked && chrome.isActive &&
            str(source, kAXTitleAttribute).flatMap { profileDir(forWindowTitle: $0, loadProfiles()) } == sourceDir &&
            canCloseForMove(in: source)

        do {
            let sent = try await ChromeAutomation.shared.run(pid: pid) { browser in
                try move.closeOriginal(in: browser, receipt: receipt, stillUnlocked: stillUnlocked)
            }
            guard sent else { return "Copied tab. Original kept." }
            for _ in 0..<10 {
                try await Task.sleep(for: .milliseconds(100))
                if try await ChromeAutomation.shared.run(pid: pid, { try move.originalClosed(in: $0) }) {
                    return "Moved tab"
                }
            }
        } catch { /* The verified destination remains open. */ }
        throw TabError.checkOriginal
    }
}

func openProfileDirs() -> Set<String> {
    guard let chrome = chromeApp() else { return [] }
    return WindowProfiles(app: chromeAX(chrome), focused: nil, profiles: loadProfiles()).openDirs
}

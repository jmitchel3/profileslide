import Cocoa

/// Track arrivals independently. An older launch may still need its saved
/// pages checked after the user selects a different window.
final class PendingOpenController {
    private struct Arrival {
        let target: Profile
        let app: AXUIElement?
        let before: [AXUIElement]
        let referenceFrame: CGRect?
        let showHUD: Bool
        let waking: SavedSession?
    }

    private var tracker = PendingOpenTracker<Arrival>()
    private var timer: Timer?

    var activeDir: String? { tracker.activeDir() }

    func isOpening(_ dir: String) -> Bool { tracker.isActive(for: dir) }

    func refocusPendingOpen(for dir: String, hasExistingWindow: Bool) -> Bool {
        guard tracker.shouldSuppressDuplicateOpen(for: dir, hasExistingWindow: hasExistingWindow) else { return false }
        tracker.requestFocus(for: dir)
        return true
    }

    func cancelFocus(unless dir: String? = nil) { tracker.cancelFocus(unless: dir) }

    @discardableResult
    func clear(dir: String, id: UUID) -> Bool {
        guard tracker.clear(dir: dir, id: id) != nil else { return false }
        if tracker.entries.isEmpty {
            timer?.invalidate()
            timer = nil
        }
        return true
    }

    func watch(target: Profile, in app: AXUIElement?, excluding before: [AXUIElement],
               referenceFrame: CGRect?, showArrivalHUD: Bool = true, waking: SavedSession? = nil) -> UUID {
        let context = Arrival(target: target, app: app, before: before, referenceFrame: referenceFrame,
                              showHUD: showArrivalHUD, waking: waking)
        let id = tracker.begin(dir: target.dir, context: context)
        if timer == nil {
            timer = Timer.scheduledTimer(withTimeInterval: 0.12, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.checkNow() }
            }
        }
        return id
    }

    /// A normal switch can beat the next observer notification to the window.
    func acknowledgeArrival(for dir: String) {
        guard let entry = tracker.entries[dir], clear(dir: dir, id: entry.id) else { return }
        if let waking = entry.context.waking { confirmWake(of: entry.context.target, expected: waking) }
    }

    func checkNow() {
        for entry in tracker.entries.values {
            let arrival = entry.context
            if Date() >= entry.deadline {
                log("timed out waiting for new Chrome window")
                if arrival.showHUD, tracker.focusedDir == entry.dir {
                    let message = arrival.waking == nil ? "Couldn’t confirm the new window." : "Restore unconfirmed. Saved tabs kept."
                    SwitchHUD.shared.show(profile: arrival.target, profiles: orderedProfiles(), openDirs: openProfileDirs(),
                                          subtitle: message, over: arrival.referenceFrame, isError: true)
                }
                clear(dir: entry.dir, id: entry.id)
                continue
            }
            guard let app = arrival.app ?? chromeApp().map(chromeAX),
                  let window = profileWindows(app, for: entry.dir, excluding: arrival.before).first else { continue }
            let shouldFocus = activeDir == entry.dir
            acknowledgeArrival(for: entry.dir)
            if shouldFocus { focus(window, in: app, for: arrival) }
            overlay?.refresh()
            let elapsedMs = Int(Date().timeIntervalSince(entry.startedAt) * 1000)
            log("profile window appeared in \(elapsedMs)ms")
        }
    }

    private func focus(_ window: AXUIElement, in app: AXUIElement, for arrival: Arrival) {
        let target = arrival.target
        var hudFrame = frame(window)
        if let ref = arrival.referenceFrame, let current = hudFrame, preferences().syncWindowFrame,
           shouldSyncWindowFrame(source: ref, target: current, screens: axScreenRects(),
                                 sourceFullscreen: false, targetFullscreen: isFullscreen(window)) {
            setWindowFrame(window, to: ref)
            hudFrame = ref
        }
        AXUIElementSetAttributeValue(window, kAXMainAttribute as CFString, kCFBooleanTrue)
        AXUIElementPerformAction(window, kAXRaiseAction as CFString)
        chromeApp()?.activate()
        if arrival.showHUD {
            var open = WindowProfiles(app: app, focused: window, profiles: orderedProfiles(includeHidden: true)).openDirs
            open.insert(target.dir)
            SwitchHUD.shared.show(profile: target, profiles: orderedProfiles(), openDirs: open,
                                  over: hudFrame)
            overlay?.flash(name: target.name)
        }
        MenuBarController.shared.updateButton(focusedProfile: target)
    }
}

let pendingOpen = PendingOpenController()

import Cocoa
import ApplicationServices

nonisolated private func overlayAXCallback(_ observer: AXObserver, _ element: AXUIElement,
                                           _ notification: CFString, _ refcon: UnsafeMutableRawPointer?) {
    guard let refcon else { return }
    let overlay = Unmanaged<Overlay>.fromOpaque(refcon).takeUnretainedValue()
    // AXObserver is registered on CFRunLoopGetMain() below.
    MainActor.assumeIsolated { overlay.scheduleRefresh() }
}

final class Overlay {
    static let minimumDotsWidth: CGFloat = 84
    let panel: NSPanel
    let view = DotsView()
    var timer: Timer?
    var window: AXUIElement?
    var tabStrip: AXUIElement?
    private var bottomButton: AXUIElement?
    private(set) var lastSidebarFrame: CGRect?
    private(set) var lastWindowFrame: CGRect?
    private(set) var canSwipeAcrossWindow = false
    private var axObserver: AXObserver?
    private var observedPid: pid_t = 0
    private var observedWindow: AXUIElement?
    private var refreshScheduled = false
    private var nextLookup: TimeInterval = 0
    private var retryDelay: TimeInterval = 0.25
    private(set) var sidebarMissing = false {
        didSet { if sidebarMissing != oldValue { settingsModel?.sidebarMissing = sidebarMissing } }
    }
    var labelUntil = Date.distantPast

    init() {
        panel = NSPanel(contentRect: CGRect(x: 0, y: 0, width: 220, height: 56),
                        styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .floating
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle, .stationary]
        panel.contentView = view

        let nc = NSWorkspace.shared.notificationCenter
        for note in [NSWorkspace.didActivateApplicationNotification, NSWorkspace.didWakeNotification] {
            nc.addObserver(forName: note, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.chromeActivityChanged() }
            }
        }
        chromeActivityChanged()
    }

    func scheduleRefresh() {
        guard !refreshScheduled else { return }
        refreshScheduled = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.refreshScheduled = false
            pendingOpen.checkNow()
            self.refresh()
        }
    }

    private func installObserver(for pid: pid_t) {
        if observedPid == pid && axObserver != nil { return }
        teardownObserver()
        var obs: AXObserver?
        guard AXObserverCreate(pid, overlayAXCallback, &obs) == .success, let obs else { return }
        let appElem = AXUIElementCreateApplication(pid)
        let refcon = Unmanaged.passUnretained(self).toOpaque()
        let appNotes: [String] = [
            kAXFocusedWindowChangedNotification,
            kAXWindowCreatedNotification,
            kAXWindowMiniaturizedNotification,
            kAXWindowDeminiaturizedNotification,
        ]
        for note in appNotes {
            AXObserverAddNotification(obs, appElem, note as CFString, refcon)
        }
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(obs), .commonModes)
        axObserver = obs
        observedPid = pid
    }

    private func observeWindow(_ w: AXUIElement) {
        guard let obs = axObserver else { return }
        if let prev = observedWindow, CFEqual(prev, w) { return }
        let refcon = Unmanaged.passUnretained(self).toOpaque()
        let winNotes: [String] = [
            kAXMovedNotification,
            kAXResizedNotification,
            kAXTitleChangedNotification,
            kAXUIElementDestroyedNotification,
        ]
        if let prev = observedWindow {
            for note in winNotes { AXObserverRemoveNotification(obs, prev, note as CFString) }
        }
        for note in winNotes {
            AXObserverAddNotification(obs, w, note as CFString, refcon)
        }
        observedWindow = w
    }

    private func teardownObserver() {
        if let obs = axObserver {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(obs), .commonModes)
        }
        axObserver = nil
        observedPid = 0
        observedWindow = nil
    }

    func chromeActivityChanged() {
        if let chrome = chromeApp(), chrome.isActive {
            installTap()
            installObserver(for: chrome.processIdentifier)
            if timer == nil {
                // Lightweight fallback heartbeat for sidebar drag-resizes Chrome doesn't emit window AX events for.
                timer = Timer.scheduledTimer(withTimeInterval: 0.75, repeats: true) { [weak self] _ in
                    MainActor.assumeIsolated { self?.refresh() }
                }
            }
            refresh()
        } else {
            resetSwipe()
            canSwipeAcrossWindow = false
            window = nil
            lastSidebarFrame = nil
            lastWindowFrame = nil
            PinnedTabTracker.shared.resetObservedWindow()
            teardownObserver()
            timer?.invalidate(); timer = nil
            panel.orderOut(nil)
            cancelProfileInput()
            pendingOpen.cancelFocus()
            MenuBarController.shared.updateButton()
        }
    }

    func flash(name: String) {
        labelUntil = Date().addingTimeInterval(1.2)
        view.label = name
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { self.refresh() }
    }

    func setSwipeProgress(_ progress: Double) {
        view.swipeProgress = progress
    }

    /// Finds Chrome's bottom-pinned New Tab (`+`) button inside the vertical tab strip so
    /// the profile dots can dock clear of it.
    private func findBottomButton(in strip: AXUIElement, sidebarFrame f: CGRect) -> AXUIElement? {
        var level = [strip]
        for _ in 0..<4 {
            var next: [AXUIElement] = []
            for e in level {
                for c in children(e) {
                    let r = role(c)
                    if r == "AXButton", let bf = frame(c),
                       bf.maxY > f.maxY - 64 && bf.minY > f.maxY - 96 && bf.height > 12 && bf.height < 60 {
                        return c
                    }
                    if r != "AXScrollArea" && r != "AXWebArea" { next.append(c) }
                }
            }
            level = next
        }
        return nil
    }

    /// The New Tab button's frame, only while it sits near the bottom of the sidebar.
    private func bottomButtonFrame(in strip: AXUIElement, sidebarFrame f: CGRect) -> CGRect? {
        if let b = bottomButton, let bf = frame(b),
           bf.maxY > f.maxY - 64 && bf.minY > f.maxY - 96 && bf.height > 12 && bf.height < 60 {
            return bf
        }
        bottomButton = findBottomButton(in: strip, sidebarFrame: f)
        return bottomButton.flatMap(frame)
    }

    func sidebarFrame(in w: AXUIElement) -> CGRect? {
        if window == nil || !CFEqual(window, w) {
            window = w
            tabStrip = nil
            bottomButton = nil
            nextLookup = 0
            retryDelay = 0.25
        }
        if let t = tabStrip, let f = frame(t), let wf = frame(w), isSidebarFrame(f, in: wf) {
            return f
        }
        tabStrip = nil
        bottomButton = nil
        let now = ProcessInfo.processInfo.systemUptime
        guard now >= nextLookup else { return nil }
        if let t = findTabStrip(in: w), let f = frame(t) {
            tabStrip = t
            bottomButton = findBottomButton(in: t, sidebarFrame: f)
            retryDelay = 0.25
            nextLookup = 0
            return f
        }
        nextLookup = now + retryDelay
        retryDelay = min(4, retryDelay * 2)
        return nil
    }

    func refresh() {
        canSwipeAcrossWindow = false
        guard let chrome = chromeApp(), chrome.isActive else { panel.orderOut(nil); return }
        installObserver(for: chrome.processIdentifier)
        let app = chromeAX(chrome)
        guard let w = element(app, kAXFocusedWindowAttribute) else {
            window = nil
            lastSidebarFrame = nil
            lastWindowFrame = nil
            sidebarMissing = false
            panel.orderOut(nil)
            return
        }
        observeWindow(w)
        lastWindowFrame = frame(w)
        let sidebar = sidebarFrame(in: w)
        lastSidebarFrame = sidebar
        sidebarMissing = sidebar == nil
        let title = str(w, kAXTitleAttribute) ?? ""
        PinnedTabTracker.shared.noteFocusedWindow(w, title: title)
        let focusedDir = profileDir(forWindowTitle: title, loadProfiles())
        profileRecency.note(focusedDir)
        noteProfileActivity(focusedDir)
        // Chrome can finish writing a theme reset after Settings closes,
        // without changing Local State. Keep the active profile's dot fresh.
        if let focusedDir { _ = catalog.refreshTheme(focusedDir) }
        let all = orderedProfiles(includeHidden: true)
        let visible = all.filter { !$0.settings.hidden }
        canSwipeAcrossWindow = focusedDir != nil && visible.count > 1
        guard let f = sidebar, f.width > Self.minimumDotsWidth, visible.count > 1 else { panel.orderOut(nil); return }
        let wp = WindowProfiles(app: app, focused: w, profiles: all)
        view.update(visible, windows: wp)
        if let focusedDir = wp.focusedDir, let fp = all.first(where: { $0.dir == focusedDir }) {
            MenuBarController.shared.updateButton(focusedProfile: fp)
        }
        if Date() > labelUntil { view.label = SetupGuide.shared.dotsHint }

        // AX uses top-left origin on the primary screen; AppKit uses bottom-left.
        let primaryHeight = NSScreen.screens.first?.frame.height ?? 0
        let placement = dotsPlacement(sidebar: f, window: lastWindowFrame ?? f,
                                      newTab: tabStrip.flatMap { bottomButtonFrame(in: $0, sidebarFrame: f) })
        view.compact = placement.compact
        let width = min(f.width - 12, 260), height: CGFloat = 56
        let rect = CGRect(x: f.midX - width / 2, y: primaryHeight - placement.maxY, width: width, height: height)
        if panel.frame != rect { panel.setFrame(rect, display: true) }
        if !panel.isVisible { panel.orderFrontRegardless() }
    }
}

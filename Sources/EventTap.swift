import Cocoa
import ApplicationServices

private func acceptsSwipe(at p: CGPoint, chromePid: pid_t, entireWindow: Bool) -> Bool {
    // The floating dots belong to ProfileSlide, so Chrome's AX hit test
    // alone rejects swipes starting directly on them.
    if let panel = overlay?.panel, panel.isVisible,
       let height = NSScreen.screens.first?.frame.height,
       panel.frame.contains(CGPoint(x: p.x, y: height - p.y)) { return true }
    // Even the opt-in whole-window mode stays inside the focused profile.
    if let winFrame = overlay?.lastWindowFrame {
        guard winFrame.contains(p) else { return false }
        if entireWindow && overlay?.canSwipeAcrossWindow == true { return true }
    }
    // The overlay already found this strip in the focused Chrome window.
    // Hit testing a second time can return a covering layer or time out
    // inside the event tap, even while the dots are clearly visible.
    if let sidebar = overlay?.lastSidebarFrame { return sidebar.contains(p) }

    var hit: AXUIElement?
    guard AXUIElementCopyElementAtPosition(systemWide, Float(p.x), Float(p.y), &hit) == .success,
          let start = hit else { return false }
    var pid: pid_t = 0
    AXUIElementGetPid(start, &pid)
    guard pid == chromePid else { return false }

    var chain: [AXUIElement] = []
    var cur: AXUIElement? = start
    while let e = cur, chain.count < 40 {
        chain.append(e)
        if role(e) == kAXWindowRole { break }
        cur = element(e, kAXParentAttribute)
    }
    guard let win = chain.last, role(win) == kAXWindowRole, let wf = frame(win) else { return false }
    let roles = chain.compactMap(role)
    if roles.contains("AXWebArea") || roles.contains("AXTextField") { return false }
    return chain.contains { isTabStrip($0, windowFrame: wf) || containsTabStrip($0, at: p, windowFrame: wf) }
}

// MARK: Gesture tracking

private var gesture = ScrollGesture()
private var delivery = SwipeDelivery()
private var tap: CFMachPort?
private var monitor: Any?
private var lastScrollLog: TimeInterval = -.infinity

func resetSwipe() {
    gesture = ScrollGesture()
    delivery = SwipeDelivery()
    overlay?.setSwipeProgress(0)
}

private func requestSwitch(_ direction: Int, at time: TimeInterval, onDots: Bool) {
    delivery.switched(at: time)
    overlay?.setSwipeProgress(0)
    log(onDots ? "scroll switch over dots" : "profile swipe recognized")
    enqueueProfileSelection { switchProfile(direction: direction) }
}

/// Positions are in AX coordinates. The dots use AppKit screen coordinates.
private func handleScroll(_ input: ScrollInput, at point: CGPoint, time: TimeInterval,
                          chromePid: pid_t, source: String) -> Bool {
    let prefs = preferences()
    let screenPoint = CGPoint(x: point.x, y: (NSScreen.screens.first?.frame.height ?? 0) - point.y)
    let onDots = overlay?.view.containsDots(screenPoint: screenPoint) == true
    let action = gesture.handle(phase: input.phase, momentum: input.momentum,
                                dx: input.dx, dy: input.dy, time: time,
                                threshold: prefs.swipeSensitivity.threshold, reversed: prefs.reverseSwipe,
                                precise: input.precise, onDots: onDots,
                                overSidebar: acceptsSwipe(at: point, chromePid: chromePid,
                                                          entireWindow: prefs.swipeEntireWindow))
    // Only report input over the controls. Never log pointer locations or deltas.
    if onDots || overlay?.lastSidebarFrame?.contains(point) == true {
        if time - lastScrollLog > 1, input.dx != 0 || input.dy != 0 {
            lastScrollLog = time
            let area = onDots ? "dots" : "sidebar"
            let axis = abs(input.dx) > abs(input.dy) ? "horizontal" : "vertical"
            let kind = input.phase == 0 ? "unphased" : "phased"
            log("\(area) \(source) \(kind) \(axis) scroll: \(action == .pass ? "passed through" : "recognized")")
        }
    }
    overlay?.setSwipeProgress(gesture.progress)
    if case .switchProfile(let direction) = action {
        requestSwitch(direction, at: time, onDots: onDots)
    }
    return action != .pass
}

private func axPoint(_ screenPoint: CGPoint) -> CGPoint {
    CGPoint(x: screenPoint.x, y: (NSScreen.screens.first?.frame.height ?? 0) - screenPoint.y)
}

func handleScroll(_ event: CGEvent) -> CGEvent? {
    guard let chrome = chromeApp(), chrome.isActive else {
        resetSwipe()
        return event
    }
    let now = ProcessInfo.processInfo.systemUptime
    delivery.receivedTapScroll(at: now)
    let point = event.location == .zero ? axPoint(NSEvent.mouseLocation) : event.location
    return handleScroll(ScrollInput(event), at: point, time: now, chromePid: chrome.processIdentifier,
                        source: "Quartz") ? nil : event
}

// Some drivers and remote sessions deliver scrolls directly to AppKit or
// send a discrete swipe. A global monitor only sees other applications'
// events, so DotsView feeds its own events through the same entry point.
func handleAppKitGesture(_ event: NSEvent) {
    let now = ProcessInfo.processInfo.systemUptime
    if event.type == .scrollWheel && !delivery.acceptsAppKitScroll(at: now) { return }
    guard let chrome = chromeApp(), chrome.isActive else { return }
    let point: CGPoint
    if let window = event.window {
        point = axPoint(window.convertPoint(toScreen: event.locationInWindow))
    } else if let location = event.cgEvent?.location, location != .zero {
        point = location
    } else {
        point = axPoint(NSEvent.mouseLocation)
    }
    if event.type == .scrollWheel {
        _ = handleScroll(ScrollInput(event), at: point, time: now, chromePid: chrome.processIdentifier,
                         source: "AppKit")
    } else if event.type == .swipe,
              acceptsSwipe(at: point, chromePid: chrome.processIdentifier, entireWindow: preferences().swipeEntireWindow),
              let direction = delivery.discreteSwipe(dx: event.deltaX, dy: event.deltaY,
                                                      reversed: preferences().reverseSwipe, at: now) {
        gesture = ScrollGesture()
        requestSwitch(direction, at: now, onDots: false)
    }
}

/// Also checked when Chrome comes forward or the Mac wakes. A revoked
/// Mach port won't send the usual disabled-by-timeout callback.
func installTap() {
    if let tap, CFMachPortIsValid(tap) {
        if !CGEvent.tapIsEnabled(tap: tap) {
            resetSwipe()
            CGEvent.tapEnable(tap: tap, enable: true)
            log("re-enabled event tap on activation")
        }
        return
    }
    if monitor == nil {
        monitor = NSEvent.addGlobalMonitorForEvents(matching: [.scrollWheel, .swipe]) { event in
            MainActor.assumeIsolated { handleAppKitGesture(event) }
        }
    }
    let events: [CGEventType] = [.scrollWheel, .keyDown, .keyUp, .leftMouseDown, .rightMouseDown, .otherMouseDown]
    let mask = events.reduce(CGEventMask(0)) { $0 | (1 << $1.rawValue) }
    tap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
                            eventsOfInterest: mask, callback: { _, type, event, _ in
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            resetSwipe()
            cancelProfileInput()
            if let t = tap { CGEvent.tapEnable(tap: t, enable: true) }
            log("tap re-enabled after \(type == .tapDisabledByTimeout ? "timeout" : "user input")")
            return Unmanaged.passUnretained(event)
        }
        let result: CGEvent?
        switch type {
        case .keyDown: result = handleKey(event)
        case .keyUp: result = handleKeyUp(event)
        case .scrollWheel: result = handleScroll(event)
        case .leftMouseDown, .rightMouseDown, .otherMouseDown: result = handleMouseDown(event)
        default: result = event
        }
        guard let out = result else { return nil }
        return Unmanaged.passUnretained(out)
    }, userInfo: nil)
    guard let tap else { log("ERROR: could not create event tap"); return }
    let src = CFMachPortCreateRunLoopSource(nil, tap, 0)
    CFRunLoopAddSource(CFRunLoopGetMain(), src, .commonModes)
    CGEvent.tapEnable(tap: tap, enable: true)
    log(monitor == nil ? "event tap installed without AppKit monitor" : "event tap installed with AppKit gesture monitor")
}

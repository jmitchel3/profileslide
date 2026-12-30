import Cocoa
import ApplicationServices

func isOverSidebar(_ p: CGPoint, chromePid: pid_t) -> Bool {
    // The floating dots belong to ProfileSlide, so Chrome's AX hit test
    // alone rejects swipes starting directly on them.
    if let panel = overlay?.panel, panel.isVisible,
       let height = NSScreen.screens.first?.frame.height,
       panel.frame.contains(CGPoint(x: p.x, y: height - p.y)) { return true }
    // Fast-path bounds check against cached AX geometry avoids AX IPC on 95%+ of page scrolls.
    if let winFrame = overlay?.lastWindowFrame, !winFrame.contains(p) {
        return false
    }
    if let sidebar = overlay?.lastSidebarFrame, !sidebar.insetBy(dx: -4, dy: -4).contains(p) {
        return false
    }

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

var gesture = ScrollGesture()
private var tap: CFMachPort?

func handleScroll(_ event: CGEvent) -> CGEvent? {
    guard let chrome = chromeApp(), chrome.isActive else {
        gesture = ScrollGesture()
        overlay?.setSwipeProgress(0)
        return event
    }
    let prefs = preferences()
    let dx = event.getDoubleValueField(.scrollWheelEventPointDeltaAxis2)
    let dy = event.getDoubleValueField(.scrollWheelEventPointDeltaAxis1)
    let useLines = dx == 0 && dy == 0
    let action = gesture.handle(phase: event.getIntegerValueField(.scrollWheelEventScrollPhase),
                                momentum: event.getIntegerValueField(.scrollWheelEventMomentumPhase),
                                dx: useLines ? 10 * event.getDoubleValueField(.scrollWheelEventDeltaAxis2) : dx,
                                dy: useLines ? 10 * event.getDoubleValueField(.scrollWheelEventDeltaAxis1) : dy,
                                threshold: prefs.swipeSensitivity.threshold,
                                reversed: prefs.reverseSwipe,
                                overSidebar: isOverSidebar(event.location, chromePid: chrome.processIdentifier))
    overlay?.setSwipeProgress(gesture.progress)
    switch action {
    case .pass: return event
    case .suppress: return nil
    case .switchProfile(let direction):
        overlay?.setSwipeProgress(0)
        enqueueProfileSelection { switchProfile(direction: direction) }
        return nil
    }
}

func installTap() {
    let events: [CGEventType] = [.scrollWheel, .keyDown, .keyUp, .leftMouseDown, .rightMouseDown, .otherMouseDown]
    let mask = events.reduce(CGEventMask(0)) { $0 | (1 << $1.rawValue) }
    tap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
                            eventsOfInterest: mask, callback: { _, type, event, _ in
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            gesture = ScrollGesture()
            cancelProfileInput()
            overlay?.setSwipeProgress(0)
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
    log("event tap installed")
}

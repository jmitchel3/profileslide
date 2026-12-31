import Cocoa

// Exercise the actual Quartz and AppKit handlers, without posting an event,
// attaching a monitor, or allowing a test to access a real Chrome window.
struct Chrome {
    var isActive = true
    let processIdentifier: pid_t = 42
}
struct Dots {
    var hit = false
    func containsDots(screenPoint: CGPoint) -> Bool { hit }
}
final class Overlay {
    var view = Dots()
    var canSwipeAcrossWindow = true
    let panel: NSPanel? = nil
    let lastWindowFrame: CGRect? = CGRect(x: -1200, y: -100, width: 1200, height: 900)
    let lastSidebarFrame: CGRect? = CGRect(x: -1200, y: -70, width: 200, height: 870)
    var progress: Double = 0
    func setSwipeProgress(_ value: Double) { progress = value }
}
let overlay: Overlay? = Overlay()
var chrome = Chrome()
var prefs = AppPreferences()
var switches: [Int] = []
func chromeApp() -> Chrome? { chrome }
func preferences() -> AppPreferences { prefs }
func enqueueProfileSelection(_ select: @escaping () -> Void) { select() }
func switchProfile(direction: Int) { switches.append(direction) }
func handleKey(_ event: CGEvent) -> CGEvent? { event }
func handleKeyUp(_ event: CGEvent) -> CGEvent? { event }
func handleMouseDown(_ event: CGEvent) -> CGEvent? { event }
func cancelProfileInput() {}
func log(_ message: String) {}
var systemWide: AXUIElement { fatalError("A cached sidebar must not require a second AX hit test") }
func role(_ e: AXUIElement) -> String? { fatalError() }
func frame(_ e: AXUIElement) -> CGRect? { fatalError() }
func element(_ e: AXUIElement, _ a: String) -> AXUIElement? { fatalError() }
func children(_ e: AXUIElement) -> [AXUIElement] { fatalError() }

let strip = CGPoint(x: -1100, y: 300)
let page = CGPoint(x: -750, y: 300)
func scroll(_ x: Int32, _ y: Int32 = 0, phase: Int64 = 0, momentum: Int64 = 0,
            location: CGPoint = strip, units: CGScrollEventUnit = .pixel) -> CGEvent {
    let event = CGEvent(scrollWheelEvent2Source: nil, units: units, wheelCount: 2,
                        wheel1: y, wheel2: x, wheel3: 0)!
    event.location = location
    event.setIntegerValueField(.scrollWheelEventScrollPhase, value: phase)
    event.setIntegerValueField(.scrollWheelEventMomentumPhase, value: momentum)
    return event
}
func appKit(_ event: CGEvent) { handleAppKitGesture(NSEvent(cgEvent: event)!) }

// A short one-finger flick, its overshoot and momentum, then the return
// swipe. Use a secondary screen to catch global vs window coordinate errors.
precondition(handleScroll(scroll(-8, 2, phase: 1)) == nil)
precondition(overlay!.progress < 0)
precondition(handleScroll(scroll(-16, 6, phase: 2)) == nil)
precondition(handleScroll(scroll(-50, phase: 2)) == nil)
precondition(handleScroll(scroll(0, phase: 4)) == nil)
for phase: Int64 in [1, 2, 3] { precondition(handleScroll(scroll(-80, momentum: phase)) == nil) }
precondition(switches == [1] && overlay!.progress == 0)
precondition(handleScroll(scroll(30, phase: 1)) == nil)
precondition(handleScroll(scroll(0, phase: 4)) == nil)
precondition(switches == [1, -1])

// A pass-through must not be counted again by the AppKit fallback.
let start = scroll(10, phase: 1, location: page)
precondition(handleScroll(start) != nil)
appKit(start)
precondition(handleScroll(scroll(90, phase: 2)) != nil)
appKit(scroll(90, phase: 2))
precondition(handleScroll(scroll(0, phase: 4)) != nil)
precondition(handleScroll(scroll(4, 60, phase: 1)) != nil)
precondition(handleScroll(scroll(0, phase: 4)) != nil)
precondition(switches == [1, -1])

resetSwipe()
switches = []
// Missing begin, then a cancelled gesture, and mixed fractional axes.
precondition(handleScroll(scroll(25, phase: 2)) == nil && switches == [-1])
_ = handleScroll(scroll(0, phase: 4))
_ = handleScroll(scroll(-10, phase: 1))
_ = handleScroll(scroll(-80, phase: 8))
precondition(overlay!.progress == 0 && switches == [-1])
let fraction = scroll(0, 1)
fraction.setDoubleValueField(.scrollWheelEventFixedPtDeltaAxis2, value: -0.4)
precondition(abs(ScrollInput(fraction).dx + 4) < 0.01)
for _ in 0..<7 { _ = handleScroll(fraction) }
precondition(switches == [-1, 1])
_ = handleScroll(scroll(0))
_ = handleScroll(scroll(-100))
_ = handleScroll(scroll(3))
_ = handleScroll(scroll(-50))
precondition(switches == [-1, 1])
_ = handleScroll(scroll(14))
_ = handleScroll(scroll(10))
_ = handleScroll(scroll(40))
precondition(switches == [-1, 1, -1])
_ = handleScroll(scroll(-30))
precondition(switches == [-1, 1, -1, 1])

resetSwipe()
switches = []
appKit(scroll(0, phase: 128))
appKit(scroll(10, phase: 1))
appKit(scroll(16, phase: 2))
appKit(scroll(0, phase: 4))
for phase: Int64 in [1, 2, 3] { appKit(scroll(60, momentum: phase)) }
precondition(switches == [-1] && overlay!.progress == 0)
prefs.reverseSwipe = true
appKit(scroll(4, units: .line))
precondition(switches == [-1, 1])
resetSwipe()
overlay!.view.hit = true
appKit(scroll(0, 35, phase: 1))
precondition(switches == [-1, 1, 1])
chrome.isActive = false
appKit(scroll(-80, phase: 1))
precondition(handleScroll(scroll(-80, phase: 1)) != nil && switches == [-1, 1, 1])

overlay!.view.hit = false
chrome.isActive = true
prefs = AppPreferences()
switches = []
precondition(handleScroll(scroll(-70, phase: 1, location: page)) != nil)
prefs.swipeEntireWindow = true
precondition(handleScroll(scroll(-70, phase: 2, location: page)) != nil)
precondition(handleScroll(scroll(-70, phase: 1, location: page)) == nil)
precondition(handleScroll(scroll(0, 70, phase: 1, location: page)) != nil)
precondition(handleScroll(scroll(-70, phase: 1, location: CGPoint(x: 500, y: 500))) != nil)
overlay!.canSwipeAcrossWindow = false
precondition(handleScroll(scroll(-70, phase: 1, location: page)) != nil)
precondition(switches == [1])

var stream = SwipeDelivery()
precondition(stream.discreteSwipe(dx: 1, dy: 0, reversed: false, at: 1) == 1)
precondition(stream.discreteSwipe(dx: -1, dy: 0, reversed: false, at: 1) == -1)
precondition(stream.discreteSwipe(dx: 1, dy: 0, reversed: true, at: 1) == -1)
precondition(stream.discreteSwipe(dx: 0, dy: 1, reversed: false, at: 1) == nil)
stream.switched(at: 1)
precondition(stream.discreteSwipe(dx: 1, dy: 0, reversed: false, at: 1.05) == nil)
print("Quartz, AppKit, short flicks, mixed axes, page pass-through and momentum checks passed")

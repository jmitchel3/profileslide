import AppKit

/// Normalize Quartz and AppKit delivery before applying the same gesture rules.
/// Quartz and NSEvent use different phase constants and line vs point units.
struct ScrollInput {
    let phase: Int64
    let momentum: Int64
    let dx: Double
    let dy: Double
    let precise: Bool

    init(_ event: CGEvent) {
        phase = event.getIntegerValueField(.scrollWheelEventScrollPhase)
        momentum = event.getIntegerValueField(.scrollWheelEventMomentumPhase)
        precise = event.getIntegerValueField(.scrollWheelEventIsContinuous) != 0
        func delta(_ point: CGEventField, _ fixed: CGEventField, _ line: CGEventField) -> Double {
            let points = event.getDoubleValueField(point)
            if points != 0 { return points }
            // A slow movement may carry only a fractional line. Prefer it
            // to rounding each tiny movement up to a whole wheel notch.
            let fraction = event.getDoubleValueField(fixed)
            return 10 * (fraction != 0 ? fraction : event.getDoubleValueField(line))
        }
        dx = delta(.scrollWheelEventPointDeltaAxis2, .scrollWheelEventFixedPtDeltaAxis2, .scrollWheelEventDeltaAxis2)
        dy = delta(.scrollWheelEventPointDeltaAxis1, .scrollWheelEventFixedPtDeltaAxis1, .scrollWheelEventDeltaAxis1)
    }

    init(_ event: NSEvent) {
        switch event.phase {
        case .mayBegin: phase = Int64(CGScrollPhase.mayBegin.rawValue)
        case .began: phase = Int64(CGScrollPhase.began.rawValue)
        case .changed, .stationary: phase = Int64(CGScrollPhase.changed.rawValue)
        case .ended: phase = Int64(CGScrollPhase.ended.rawValue)
        case .cancelled: phase = Int64(CGScrollPhase.cancelled.rawValue)
        default: phase = 0
        }
        switch event.momentumPhase {
        case []: momentum = 0
        case .ended, .cancelled: momentum = Int64(CGMomentumScrollPhase.end.rawValue)
        default: momentum = Int64(CGMomentumScrollPhase.begin.rawValue)
        }
        precise = event.hasPreciseScrollingDeltas
        let scale = precise ? 1.0 : 10.0
        dx = event.scrollingDeltaX * scale
        dy = event.scrollingDeltaY * scale
    }
}

struct ScrollGesture {
    enum Action: Equatable {
        case pass, suppress, switchProfile(Int)
    }

    private var lastWheelTime: Double?
    private var awaitingBegin = false
    private var inSidebar: Bool?
    private var startedOnDots = false
    private var dx = 0.0, dy = 0.0
    private var fired = false
    private var returnTravel = 0.0
    private var suppressMomentum = false

    /// Live horizontal swipe progress in `-1.0 ... 1.0` for tactile UI feedback.
    private(set) var progress = 0.0

    mutating func handle(phase rawPhase: Int64, momentum: Int64, dx: Double, dy: Double,
                         time: Double = ProcessInfo.processInfo.systemUptime,
                         threshold: Double = 40, reversed: Bool = false, precise: Bool = false,
                         onDots: Bool = false, overSidebar: @autoclosure () -> Bool) -> Action {
        if momentum != 0 {
            let action: Action = suppressMomentum ? .suppress : .pass
            if momentum == CGMomentumScrollPhase.end.rawValue { suppressMomentum = false }
            return action
        }
        // A short one-finger flick can have little travel before momentum
        // starts. Only count actual finger travel, never inertial scrolling.
        let limit = max(12, precise ? threshold * 0.6 : threshold)
        if rawPhase == 0 {
            // No phase markers. Latch the origin of the whole burst, including
            // small diagonal samples, instead of restarting on every wobble.
            guard dx != 0 || dy != 0 else { return fired ? .suppress : .pass }
            if let lastWheelTime, time - lastWheelTime < 0.25 {
                guard startedOnDots == onDots, inSidebar == true, onDots || overSidebar() else {
                    inSidebar = false
                    self.lastWheelTime = time
                    return .pass
                }
            } else {
                self = ScrollGesture()
                startedOnDots = onDots
                inSidebar = onDots || overSidebar()
            }
            lastWheelTime = time
            // A wheel may never mark the end of a swipe. Let a deliberate
            // return stroke switch back immediately, ignoring drift and the
            // continuing tail in the same direction.
            if fired, !startedOnDots, abs(dy) > abs(dx) { return .pass }
            if fired, abs(self.dx) > abs(self.dy), abs(dx) > 1.5 * abs(dy) {
                returnTravel = max(0, returnTravel + (self.dx > 0 ? -dx : dx))
                guard returnTravel >= limit else { return .suppress }
                returnTravel = 0
                self.dx = -self.dx
                let direction = self.dx > 0 ? -1 : 1
                return .switchProfile(reversed ? -direction : direction)
            }
            defer { progress = 0 }
            return accumulate(dx, dy, limit, reversed)
        }
        if lastWheelTime != nil { self = ScrollGesture() }
        guard let phase = CGScrollPhase(rawValue: UInt32(truncatingIfNeeded: rawPhase)) else { return .pass }
        if phase == .mayBegin || (phase == .began && !awaitingBegin) ||
           (phase == .changed && precise && inSidebar == nil) {
            self = ScrollGesture()
            startedOnDots = onDots
            inSidebar = onDots || overSidebar()
        }
        awaitingBegin = phase == .mayBegin
        if phase == .cancelled {
            let action: Action = fired ? .suppress : .pass
            self = ScrollGesture()
            return action
        }
        defer {
            if phase == .ended {
                let keepMomentum = fired
                self = ScrollGesture()
                suppressMomentum = keepMomentum
            }
        }
        return accumulate(dx, dy, limit, reversed)
    }

    private mutating func accumulate(_ dx: Double, _ dy: Double, _ limit: Double, _ reversed: Bool) -> Action {
        guard inSidebar == true else { return .pass }
        guard !fired else { return .suppress }
        self.dx += dx
        self.dy += dy
        // Only the dot row accepts vertical scrolling. Never take a vertical
        // tab-list scroll that crosses the row after the gesture has begun.
        let vertical = startedOnDots && abs(self.dy) > 2 * abs(self.dx)
        let distance = vertical ? self.dy : self.dx
        guard vertical || abs(self.dx) > 1.5 * abs(self.dy) else {
            progress = 0
            return .pass
        }
        if abs(distance) >= limit {
            fired = true
            suppressMomentum = true
            progress = 0
            let direction = distance > 0 ? -1 : 1
            return .switchProfile(reversed ? -direction : direction)
        }
        progress = (reversed ? -distance : distance) / limit
        return .suppress
    }
}

/// A scroll consumed by the event tap never reaches AppKit. A passed-through
/// event can arrive again, including the start of a gesture outside Chrome.
/// Keep a single input stream for the duration of each burst.
struct SwipeDelivery {
    private var lastTapScroll: TimeInterval = -.infinity
    private var lastSwitch: TimeInterval = -.infinity

    mutating func receivedTapScroll(at time: TimeInterval) { lastTapScroll = time }

    func acceptsAppKitScroll(at time: TimeInterval) -> Bool { time - lastTapScroll >= 0.25 }

    mutating func switched(at time: TimeInterval) { lastSwitch = time }

    /// AppKit reports discrete left swipes as +1, opposite to natural scroll.
    func discreteSwipe(dx: Double, dy: Double, reversed: Bool, at time: TimeInterval) -> Int? {
        guard time - lastSwitch >= 0.25, abs(dx) > abs(dy) else { return nil }
        let direction = dx > 0 ? 1 : -1
        return reversed ? -direction : direction
    }
}

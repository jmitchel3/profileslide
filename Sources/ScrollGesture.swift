import CoreGraphics
import Foundation

struct ScrollGesture {
    enum Action: Equatable {
        case pass, suppress, switchProfile(Int)
    }

    private var lastWheelTime: Double?
    private var awaitingBegin = false
    private var inSidebar = false
    private var startedOnDots = false
    private var dx = 0.0, dy = 0.0
    private var fired = false
    private var suppressMomentum = false

    /// Live horizontal swipe progress in `-1.0 ... 1.0` for tactile UI feedback.
    private(set) var progress = 0.0

    mutating func handle(phase rawPhase: Int64, momentum: Int64, dx: Double, dy: Double,
                         time: Double = ProcessInfo.processInfo.systemUptime,
                         threshold: Double = 40, reversed: Bool = false,
                         onDots: Bool = false, overSidebar: @autoclosure () -> Bool) -> Action {
        if momentum != 0 {
            let action: Action = suppressMomentum ? .suppress : .pass
            if momentum == CGMomentumScrollPhase.end.rawValue { suppressMomentum = false }
            return action
        }
        // Remote clients and scroll wheels may send deltas without begin/end.
        // Treat one burst as one swipe and never leave progress on screen.
        if rawPhase == 0 {
            let horizontal = abs(dx) > 2 * abs(dy)
            guard horizontal || (onDots && abs(dy) > 2 * abs(dx)) else {
                self = ScrollGesture()
                return .pass
            }
            if let lastWheelTime, time - lastWheelTime < 0.25 {
                guard startedOnDots == onDots, inSidebar, onDots || overSidebar() else {
                    self = ScrollGesture()
                    return .pass
                }
            } else {
                self = ScrollGesture()
                startedOnDots = onDots
                inSidebar = onDots || overSidebar()
            }
            lastWheelTime = time
            defer { progress = 0 }
            return accumulate(dx, dy, threshold, reversed)
        }
        if lastWheelTime != nil { self = ScrollGesture() }
        guard let phase = CGScrollPhase(rawValue: UInt32(truncatingIfNeeded: rawPhase)) else { return .pass }
        if phase == .mayBegin || (phase == .began && !awaitingBegin) {
            self = ScrollGesture()
            startedOnDots = onDots
            inSidebar = onDots || overSidebar()
        }
        awaitingBegin = phase == .mayBegin
        defer {
            if phase == .ended || phase == .cancelled {
                let keepMomentum = fired && phase == .ended
                self = ScrollGesture()
                suppressMomentum = keepMomentum
            }
        }
        return accumulate(dx, dy, threshold, reversed)
    }

    private mutating func accumulate(_ dx: Double, _ dy: Double, _ threshold: Double, _ reversed: Bool) -> Action {
        guard inSidebar else { return .pass }
        self.dx += dx
        self.dy += dy
        // Only the dot row accepts vertical scrolling. Never take a vertical
        // tab-list scroll that crosses the row after the gesture has begun.
        let vertical = startedOnDots && abs(self.dy) > 2 * abs(self.dx)
        let distance = vertical ? self.dy : self.dx
        let aligned = vertical || abs(self.dx) > 2 * abs(self.dy)
        let limit = max(12, threshold)
        if aligned && !fired {
            let raw = distance / limit
            progress = max(-1.0, min(1.0, reversed ? -raw : raw))
        } else if !aligned {
            progress = 0
        }
        if !fired && aligned && abs(distance) > limit {
            fired = true
            suppressMomentum = true
            progress = 0
            let direction = distance > 0 ? -1 : 1
            return .switchProfile(reversed ? -direction : direction)
        }
        return fired || aligned ? .suppress : .pass
    }
}

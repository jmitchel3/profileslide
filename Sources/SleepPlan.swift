/// Only offer profiles whose identity is known and visible. The confirmed
/// list is fixed, even if another profile opens while the alert is showing.
struct SleepPlan {
    let keep: Profile
    let targets: [Profile]

    init?(profiles: [Profile], openDirs: Set<String>, focusedDir: String?) {
        let visible = profiles.filter { !$0.settings.hidden && openDirs.contains($0.dir) }
        guard let focusedDir, let kept = visible.first(where: { $0.dir == focusedDir }) else { return nil }
        keep = kept
        targets = visible.filter { $0.dir != focusedDir && !$0.settings.keepAwake }
        if targets.isEmpty { return nil }
    }

    func permits(_ dir: String, in latest: SleepPlan?) -> Bool {
        guard let latest, latest.keep.dir == keep.dir else { return false }
        return targets.contains { $0.dir == dir } && latest.targets.contains { $0.dir == dir }
    }
}

/// Count only observed background time. Losing sight of a profile, pinning
/// it, switching to it or changing the timer starts a fresh interval.
struct IdleProfileTracker {
    private var since: [String: Double] = [:]
    private var interval = IdleSleepDelay.off

    mutating func used(_ dir: String?) {
        if let dir { since[dir] = nil }
    }

    mutating func next(in plan: SleepPlan?, delay: IdleSleepDelay, now: Double) -> Profile? {
        guard let plan, delay != .off else {
            self = Self()
            return nil
        }
        if interval != delay {
            interval = delay
            since = [:]
        }
        var observed: [String: Double] = [:]
        for profile in plan.targets {
            observed[profile.dir] = since[profile.dir] ?? now
        }
        since = observed
        return plan.targets.first { isDue($0.dir, delay: delay, now: now) }
    }

    func isDue(_ dir: String, delay: IdleSleepDelay, now: Double) -> Bool {
        guard delay == interval, delay != .off, let start = since[dir] else { return false }
        return now - start >= Double(delay.rawValue * 60)
    }
}

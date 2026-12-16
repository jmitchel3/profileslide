/// Only offer profiles whose identity is known and visible. The confirmed
/// list is fixed, even if another profile opens while the alert is showing.
struct SleepPlan {
    let keep: Profile
    let targets: [Profile]

    init?(profiles: [Profile], openDirs: Set<String>, focusedDir: String?) {
        let visible = profiles.filter { !$0.settings.hidden && openDirs.contains($0.dir) }
        guard let focusedDir, let kept = visible.first(where: { $0.dir == focusedDir }) else { return nil }
        keep = kept
        targets = visible.filter { $0.dir != focusedDir }
        if targets.isEmpty { return nil }
    }

    func permits(_ dir: String, in latest: SleepPlan?) -> Bool {
        guard let latest, latest.keep.dir == keep.dir else { return false }
        return targets.contains { $0.dir == dir } && latest.targets.contains { $0.dir == dir }
    }
}

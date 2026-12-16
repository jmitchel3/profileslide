import Cocoa

struct SleepReport {
    private var results: [String] = []
    private var successful = 0

    static func confirm(_ plan: SleepPlan) -> Bool {
        let count = plan.targets.count
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "Sleep \(count) other profile\(count == 1 ? "" : "s")?"
        alert.informativeText = """
            \(name(plan.keep)) stays open. ProfileSlide will save URLs and close the windows of the profiles below.

            Save unfinished work first. Forms, navigation history, window layout, pins and tab groups won’t be restored.
            """
        setDetails(plan.targets.map(name), on: alert)
        alert.addButton(withTitle: "Cancel").keyEquivalent = "\u{1b}"
        let proceed = alert.addButton(withTitle: "Save & Sleep")
        proceed.hasDestructiveAction = true
        proceed.keyEquivalent = ""
        return present(alert) == .alertSecondButtonReturn
    }

    static func unavailable() {
        let alert = NSAlert()
        alert.messageText = "Can’t sleep other profiles"
        alert.informativeText = "Focus a visible Chrome profile with at least one other visible profile open, then try again after any tab actions finish."
        _ = present(alert)
    }

    mutating func succeeded(_ profile: Profile, windows: Int) {
        successful += 1
        results.append("\(Self.name(profile)) — saved tabs and closed \(windows) window\(windows == 1 ? "" : "s")")
    }

    mutating func failed(_ profile: Profile, reason: TabError) {
        results.append("\(Self.name(profile)) — \(reason.message)")
    }

    func show() {
        let alert = NSAlert()
        alert.messageText = "Slept \(successful) of \(results.count) profile\(results.count == 1 ? "" : "s")"
        if successful < results.count { alert.alertStyle = .warning }
        alert.informativeText = "Switch to a sleeping profile to reopen its pages. Check Settings for pending restores."
        Self.setDetails(results, on: alert)
        _ = Self.present(alert)
    }

    private static func name(_ profile: Profile) -> String {
        let identity = profile.email.isEmpty ? profile.dir : profile.email
        return identity == profile.name ? profile.name : "\(profile.name) (\(identity))"
    }

    private static func setDetails(_ lines: [String], on alert: NSAlert) {
        let scroll = NSTextView.scrollableTextView()
        guard let text = scroll.documentView as? NSTextView else { return }
        let height = CGFloat(min(200, 20 + lines.count * 40))
        scroll.frame = NSRect(x: 0, y: 0, width: 370, height: height)
        scroll.borderType = .bezelBorder
        text.textContainerInset = NSSize(width: 5, height: 7)
        text.font = .systemFont(ofSize: NSFont.systemFontSize)
        text.isEditable = false
        text.string = lines.joined(separator: "\n\n")
        alert.accessoryView = scroll
    }

    private static func present(_ alert: NSAlert) -> NSApplication.ModalResponse {
        let previous = NSWorkspace.shared.frontmostApplication
        NSApp.activate()
        let response = alert.runModal()
        if NSApp.isActive, previous?.processIdentifier != ProcessInfo.processInfo.processIdentifier {
            previous?.activate()
        }
        return response
    }
}

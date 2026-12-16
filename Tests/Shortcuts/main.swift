import Foundation

let defaults = AppPreferences()
precondition(!defaults.commandBarForNewTab)
precondition(defaults.shortcuts.keys.count == 5)
precondition(defaults.shortcuts.keys[.previous] == KeyChord(50, .maskControl))
precondition(defaults.shortcuts.keys[.right]?.label == "⌃→")
precondition(defaults.shortcuts.keys[.global]?.label == "⌃⌥Space")
precondition(defaults.shortcuts.profileKey(dir: "Home", index: 8)?.label == "⌃9")
precondition(defaults.shortcuts.profileKey(dir: "Home", index: 9) == nil)
let old = AppPreferences(json: ["controlNumberShortcuts": false, "arrowShortcuts": false,
                               "quickSwitcherEnabled": false, "globalQuickSwitcherEnabled": false])
precondition(old.shortcuts.numbers == .off)
precondition(old.shortcuts.keys.keys.allSatisfy { $0 == .previous })
var changed = defaults
changed.commandBarForNewTab = true
changed.shortcuts.numbers = .option
changed.shortcuts.keys[.switcher] = nil
changed.shortcuts.keys[.left] = KeyChord(123, [.maskControl, .maskShift])
changed.shortcuts.keys[.profile("Profile 2")] = KeyChord(13, .maskAlternate)
let data = try JSONSerialization.data(withJSONObject: changed.jsonFields)
let json = try JSONSerialization.jsonObject(with: data) as! [String: Any]
let decoded = AppPreferences(json: json)
precondition(decoded == changed && decoded.shortcuts.numbers == .option)
precondition(decoded.shortcuts.profileKey(dir: "Profile 2", index: 0)?.label == "⌥W")
precondition(decoded.shortcuts.profileKey(dir: "Profile 2", index: 17)?.label == "⌥W")
precondition(decoded.shortcuts.profileKey(dir: "Home", index: 0)?.label == "⌥1")
for code in KeyChord.digits {
    precondition(changed.shortcuts.problem(with: KeyChord(code, .maskAlternate), for: .previous) != nil)
}
precondition(changed.shortcuts.problem(with: KeyChord(13, .maskAlternate), for: .previous) != nil)
precondition(changed.shortcuts.problem(with: KeyChord(13, .maskAlternate), for: .profile("Profile 2")) == nil)
precondition(changed.shortcuts.problem(with: KeyChord(39, .maskAlternate), for: .global) != nil)
precondition(KeyChord(0, []).problem != nil && KeyChord(0, .maskShift).problem != nil)
precondition(KeyChord(13, .maskCommand).problem != nil && KeyChord.newTab.problem != nil)
precondition(KeyChord(1000, .maskCommand).problem != nil)
precondition(KeyChord(json: ["keyCode": Int64(49), "modifiers": "⌃??"]) == nil)
let duplicate = AppPreferences(json: ["shortcuts": ["profiles": ["Work": KeyChord(49, .maskControl).json]]])
precondition(duplicate.shortcuts.keys[.profile("Work")] == nil)
print("Default, legacy, custom, conflicting and reserved keyboard shortcut checks passed")

var recency = ProfileRecency()
let visible: Set<String> = ["Home", "Work", "Shop"]
precondition(recency.previous(current: "Home", visible: visible, open: visible) == nil)
for dir in ["Home", "Work", "Work", "Hidden", "Shop"] { recency.note(dir) }
recency.note(nil)
precondition(recency.recent == ["Shop", "Hidden", "Work", "Home"])
precondition(recency.previous(current: "Shop", visible: visible, open: visible) == "Work")
precondition(recency.previous(current: "Shop", visible: visible, open: ["Home", "Shop"]) == "Home")
precondition(recency.previous(current: nil, visible: visible, open: visible) == nil)
recency.note("Work")
precondition(recency.previous(current: "Work", visible: visible, open: visible) == "Shop")
print("Previous Profile checks passed for repeated focus, hidden profiles and closed windows")

let profile = Profile(dir: "Work", name: "Work", email: "", color: nil, accountName: nil)
let url = URL(string: "https://example.com/one?name=A%20B#section")!
let other = URL(string: "https://example.com/two")!
let saved = SavedSession(urls: [url.absoluteString, url.absoluteString, other.absoluteString], sleeping: true)
let incoming = try PageRequest.links([url]).plan(for: profile, saved: saved)
precondition(incoming.waking == saved && incoming.urls == saved.urls)
let additional = try PageRequest.links([other, other]).plan(for: profile, saved: saved)
precondition(additional.urls == [other, other, url, url].map(\.absoluteString))
let wake = try PageRequest.wake(other.absoluteString).plan(for: profile, saved: saved)
precondition(wake.focusURL == other.absoluteString && wake.urls == saved.urls && wake.waking == saved)
let blank = try PageRequest.links([]).plan(for: profile, saved: nil)
precondition(blank.urls == ["about:blank"] && blank.waking == nil)
let normal = try PageRequest.links([url]).plan(for: profile, saved: SavedSession(urls: saved.urls))
precondition(normal.urls == [url.absoluteString] && normal.waking == nil)
do {
    _ = try PageRequest.wake("https://stale.example/").plan(for: profile, saved: saved)
    preconditionFailure("Stale selection woke a changed profile")
} catch PageRequest.Failure.stale {}
do {
    _ = try PageRequest.links([url, URL(fileURLWithPath: "/fixture")]).plan(for: profile, saved: nil)
    preconditionFailure("Non-web URL was accepted")
} catch PageRequest.Failure.invalidLink {}
print("Page handoff checks passed for direct links, duplicate URLs, blank tabs and pending wakes")

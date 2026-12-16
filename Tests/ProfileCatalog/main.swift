import Foundation
import SQLite3

// Use only disposable profile data. The test logger also ensures the catalog
// never includes a profile name or email in its diagnostic messages.
func log(_ text: String) {
    precondition(!text.contains("Practice") && !text.contains("@example.com"))
}

let fileManager = FileManager.default
let folder = fileManager.temporaryDirectory.appendingPathComponent(UUID().uuidString)
let work = folder.appendingPathComponent("Profile 1")
try fileManager.createDirectory(at: work, withIntermediateDirectories: true)
defer { try? fileManager.removeItem(at: folder) }

func writeJSON(_ obj: Any, to url: URL) throws {
    try JSONSerialization.data(withJSONObject: obj).write(to: url, options: .atomic)
}

let state = folder.appendingPathComponent("Local State")
let config = folder.appendingPathComponent("settings/config.json")
let catalog = ProfileCatalog(localStateURL: state, configURL: config)
try writeJSON([
    "profile": [
        "profiles_order": ["Profile 1", "Guest", "Missing"],
        "info_cache": [
            "Default": ["name": "Practice Home"],
            "Profile 1": ["name": "Practice Work", "user_name": "Test@EXAMPLE.com",
                          "gaia_given_name": "", "gaia_name": "Morgan"],
            "Guest": ["name": "Guest", "is_ephemeral": true]
        ]
    ]
], to: state)
try writeJSON(["browser": ["theme": ["user_color2": 0x123456]]], to: work.appendingPathComponent("Preferences"))
let profiles = catalog.loadProfiles()
precondition(profiles.map(\.dir) == ["Profile 1", "Default"])
precondition(profiles[0].accountName == "Morgan" && profiles[0].email == "test@example.com")
precondition(profiles[0].color != nil && profiles[1].color == nil)
precondition(!fileManager.fileExists(atPath: config.path))
catalog.writeDefaultConfig()
precondition(catalog.configEntries().map(\.dir) == ["Profile 1", "Default"])
var prefs = catalog.preferences
precondition(prefs.idleSleep == .off)
precondition(AppPreferences(json: ["idleSleepMinutes": 2]).idleSleep == .off)
precondition(!catalog.orderedProfiles()[0].settings.keepAwake)
prefs.idleSleep = .twoHours
prefs.reverseSwipe = true
let home = ConfigEntry(dir: "Default", emoji: "🏠", keepAwake: true, opens: .pages, pages: ["https://home.example/"])
try catalog.save(preferences: prefs, entries: [home, ConfigEntry(dir: "Profile 1", hidden: true)])
catalog.writeDefaultConfig()
precondition(catalog.preferences.reverseSwipe)
let visible = catalog.orderedProfiles()
precondition(visible.count == 1 && visible[0].settings.pages == home.pages)
precondition(catalog.orderedProfiles(includeHidden: true).map(\.dir) == ["Default", "Profile 1"])
let reopened = ProfileCatalog(localStateURL: state, configURL: config)
precondition(reopened.preferences == prefs && reopened.orderedProfiles()[0].settings.emoji == home.emoji)
precondition(reopened.preferences.idleSleep == .twoHours && reopened.orderedProfiles()[0].settings.keepAwake)
try Data("partially written".utf8).write(to: state)
precondition(catalog.loadProfiles().map(\.dir) == profiles.map(\.dir))
let blocked = ProfileCatalog(localStateURL: state, configURL: state.appendingPathComponent("config.json"))
do {
    try blocked.save(preferences: prefs, entries: [])
    preconditionFailure("A failed settings write was reported as successful")
} catch { }
print("Chrome catalog, theme, profile order, preference persistence and failed write checks passed")

func populate(_ name: String, _ sql: String) {
    var db: OpaquePointer?
    precondition(sqlite3_open(work.appendingPathComponent(name).path, &db) == SQLITE_OK)
    defer { sqlite3_close(db) }
    precondition(sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK)
}
precondition(topSites(in: work).isEmpty)
precondition(!fileManager.fileExists(atPath: work.appendingPathComponent("History").path))
populate("Top Sites", """
    CREATE TABLE top_sites (url TEXT, title TEXT, url_rank INTEGER);
    INSERT INTO top_sites VALUES ('https://two.example', 'Two', 1),
                                 ('https://one.example', 'One', 0),
                                 ('chrome://newtab/', 'New Tab', 2);
    """)
populate("History", """
    CREATE TABLE urls (url TEXT, title TEXT, hidden INTEGER, visit_count INTEGER);
    INSERT INTO urls VALUES ('https://two.example', 'Duplicate', 0, 99),
                            ('https://hidden.example', 'Hidden', 1, 100),
                            ('https://four.example', '', 0, 2),
                            ('https://three.example', 'Three', 0, 10);
    """)
precondition(topSites(in: work, limit: 2).map(\.title) == ["One", "Two"])
precondition(topSites(in: work).map(\.title) == ["One", "Two", "Three", "https://four.example"])
precondition(displayHost("https://www.example.com/path?ignored=true") == "example.com/path")
print("Top Sites ordering, History fallback, filtering and duplicate checks passed")

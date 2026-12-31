import AppKit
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

// A refused read is reported, unlike a missing file, and clears once access is allowed.
let guarded = ProfileCatalog(localStateURL: state, configURL: config)
try fileManager.setAttributes([.posixPermissions: 0], ofItemAtPath: state.path)
precondition(guarded.loadProfiles().isEmpty && guarded.accessBlocked)
try fileManager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: state.path)
precondition(guarded.loadProfiles().count == 2 && !guarded.accessBlocked)
let absent = ProfileCatalog(localStateURL: folder.appendingPathComponent("Absent"), configURL: config)
precondition(absent.loadProfiles().isEmpty && !absent.accessBlocked)

func rgb(_ color: NSColor?) -> Int? {
    color.map { Int(($0.redComponent * 255).rounded()) << 16 | Int(($0.greenComponent * 255).rounded()) << 8 | Int(($0.blueComponent * 255).rounded()) }
}
func setPreferences(_ obj: Any, age: TimeInterval) throws {
    let url = work.appendingPathComponent("Preferences")
    try writeJSON(obj, to: url)
    try fileManager.setAttributes([.modificationDate: Date(timeIntervalSinceNow: age)], ofItemAtPath: url.path)
}
let themes = folder.appendingPathComponent("themes")
let theme = ProfileTheme(rgb: 0x1f6b4a)
let themeFolder = try theme.write(in: themes)
precondition(themeFolder.lastPathComponent == "Green 1F6B4A" && ProfileTheme(installedAt: themeFolder.path) == theme)
precondition(ProfileTheme(installedAt: themeFolder.appendingPathComponent("Cached Theme.pak").path) == theme)
precondition(ProfileTheme(installedAt: themes.path) == nil)
precondition(ProfileTheme.presets.first { $0.name == "Yellow" }!.theme.text.rgb == 0x17191b && theme.text.rgb == 0xffffff)
let custom = ProfileTheme(rgb: 0x87ba81)
try custom.writeWithPresets(in: themes)
let written = try Set(fileManager.contentsOfDirectory(atPath: themes.path))
precondition(written == Set(ProfileTheme.presets.map(\.theme.folderName) + ["Custom 87BA81"]))
precondition((ProfileTheme.presets.map(\.theme) + [custom]).allSatisfy { ProfileTheme(installedAt: $0.folder(in: themes).path) == $0 })
// An installed theme wins over the color Chrome remembers from its own picker.
try setPreferences(["browser": ["theme": ["user_color2": 0x123456]],
                    "extensions": ["theme": ["id": "a", "pack": themeFolder.path]]], age: 10)
precondition(rgb(catalog.refreshTheme("Profile 1").color) == 0x1f6b4a)
precondition(rgb(catalog.loadProfiles()[0].color) == 0x1f6b4a && catalog.refreshTheme("Profile 1").state == .installed(theme))
try setPreferences(["browser": ["theme": ["user_color2": 0x123456]],
                    "extensions": ["theme": ["id": "user_color_theme_id"]]], age: 20)
precondition(rgb(catalog.refreshTheme("Profile 1").color) == 0x123456)
precondition(catalog.refreshTheme("Profile 1").state == .chromeColor)
// A theme whose folder is gone can still be uninstalled.
try setPreferences(["extensions": ["theme": ["id": "a", "pack": themes.appendingPathComponent("gone").path]]], age: 30)
precondition(catalog.refreshTheme("Profile 1").color == nil && catalog.refreshTheme("Profile 1").state == .installed(nil))
// Native colors, grayscale and themes that only have an ID are resettable too.
try setPreferences(["browser": ["theme": ["is_grayscale2": true, "user_color2": 0x112233]]], age: 40)
precondition(catalog.refreshTheme("Profile 1").state == .chromeColor && catalog.refreshTheme("Profile 1").color == nil)
try setPreferences(["extensions": ["theme": ["id": "theme-without-pack"]]], age: 50)
precondition(catalog.refreshTheme("Profile 1").state == .installed(nil))
try setPreferences(["autogenerated": ["theme": ["color": 0x224466]]], age: 60)
precondition(catalog.refreshTheme("Profile 1").state == .chromeColor)
precondition(rgb(catalog.orderedProfiles()[0].color) == 0x224466)
try Data("in progress".utf8).write(to: work.appendingPathComponent("Preferences"), options: .atomic)
precondition(catalog.refreshTheme("Profile 1").state == .unknown)
precondition(rgb(catalog.refreshTheme("Profile 1").color) == 0x224466)
// Chrome 159 writes an empty ID on reset. Never reuse an obsolete pack.
try setPreferences(["extensions": ["theme": ["id": "", "pack": themeFolder.path]]], age: 70)
precondition(catalog.refreshTheme("Profile 1").state == .chromeDefault)
precondition(catalog.orderedProfiles()[0].color == nil && fileManager.fileExists(atPath: themeFolder.path))
precondition(catalog.refreshTheme("Default").state == .unknown)
print("Generated themes, installed and built-in colors, reset and unreadable preferences passed")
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

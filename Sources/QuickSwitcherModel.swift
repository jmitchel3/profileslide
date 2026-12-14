import Combine
import Foundation

final class QuickSwitcherModel: ObservableObject {
    @Published var query = "" {
        didSet { applyFilter() }
    }
    @Published private(set) var filtered: [Profile] = []
    @Published private(set) var selectedIndex = 0
    private var allProfiles: [Profile] = []
    private(set) var openDirs: Set<String> = []
    private(set) var focusedDir: String?
    private(set) var sleepingDirs: Set<String> = []
    private var chromeActive = false
    private var showShortcuts = true

    func load(profiles: [Profile], openDirs: Set<String>, focusedDir: String?,
              sleepingDirs: Set<String>, chromeActive: Bool, showShortcuts: Bool) {
        allProfiles = profiles
        self.openDirs = openDirs
        self.focusedDir = focusedDir
        self.sleepingDirs = sleepingDirs
        self.chromeActive = chromeActive
        self.showShortcuts = showShortcuts
        query = ""
    }

    private func applyFilter() {
        let search = query.trimmingCharacters(in: .whitespacesAndNewlines)
        filtered = filterProfiles(allProfiles, query: search)
        // An empty search is a shortcut to the next profile. Once the user
        // types, Return must choose the best match, regardless of the old row.
        if search.isEmpty, let current = filtered.firstIndex(where: { $0.dir == focusedDir }) {
            selectedIndex = (current + 1) % filtered.count
        } else {
            selectedIndex = 0
        }
    }

    func moveSelection(by delta: Int) {
        guard !filtered.isEmpty else { return }
        selectedIndex = (selectedIndex + delta % filtered.count + filtered.count) % filtered.count
    }

    var selectedProfile: Profile? {
        guard filtered.indices.contains(selectedIndex) else { return nil }
        return filtered[selectedIndex]
    }

    func canMoveTab(to target: Profile) -> Bool {
        guard chromeActive, let focusedDir else { return false }
        return target.dir != focusedDir
    }

    func shortcutNumber(for dir: String) -> Int? {
        guard showShortcuts, let idx = allProfiles.firstIndex(where: { $0.dir == dir }), idx < 9 else { return nil }
        return idx + 1
    }
}

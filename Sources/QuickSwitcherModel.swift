import Combine
import Foundation

enum NewTabAction: Equatable {
    case blank
    case address(URL)
    case google(URL)

    init?(_ input: String) {
        let value = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.isEmpty { self = .blank; return }
        let lower = value.lowercased()
        if lower.hasPrefix("https://") || lower.hasPrefix("http://") {
            guard let url = URL(string: value), WebLink(url) != nil else { return nil }
            self = .address(url)
            return
        }
        if !value.contains(where: \.isWhitespace),
           let url = URL(string: "https://" + value), let link = WebLink(url),
           link.host.contains(".") || link.host == "localhost" || link.host.hasPrefix("[") {
            self = .address(url)
            return
        }
        // Never submit unsupported schemes, credentials or a local path
        // to a search provider as a fallback for a failed URL.
        guard !value.contains("://"), !value.hasPrefix("/"), !value.hasPrefix("~/"),
              URL(string: value)?.scheme == nil, !value.contains("@") else { return nil }
        var search = URLComponents()
        search.scheme = "https"
        search.host = "www.google.com"
        search.path = "/search"
        search.queryItems = [URLQueryItem(name: "q", value: value)]
        search.percentEncodedQuery = search.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        guard let url = search.url else { return nil }
        self = .google(url)
    }

    var urls: [URL] {
        switch self {
        case .blank: []
        case .address(let url), .google(let url): [url]
        }
    }

    var label: String {
        switch self {
        case .blank: "New tab"
        case .address: "Open URL"
        case .google: "Search Google"
        }
    }
}

struct SwitcherResult: Identifiable {
    enum Kind {
        case profile
        case tab(OpenTab)
        case sleeping(String)
        case newTab(NewTabAction)
        case sleepOthers
    }

    enum ID: Hashable {
        case profile(String)
        case tab(String, String)
        case sleeping(String, String)
        case newTab
        case sleepOthers
    }

    let profile: Profile
    let kind: Kind

    var id: ID {
        switch kind {
        case .profile: .profile(profile.dir)
        case .tab(let item): .tab(item.windowID, item.tab.id)
        case .sleeping(let url): .sleeping(profile.dir, url)
        case .newTab: .newTab
        case .sleepOthers: .sleepOthers
        }
    }

    var section: String {
        switch kind {
        case .profile: "Profiles"
        case .tab: "Open tabs"
        case .sleeping: "Sleeping tabs"
        case .newTab: "New tab"
        case .sleepOthers: "Actions"
        }
    }

    var action: String {
        switch kind {
        case .profile: "Switch"
        case .tab: "Jump to tab"
        case .sleeping: "Wake profile"
        case .newTab(let action): action.label
        case .sleepOthers: "Review"
        }
    }

    // Omit query strings, credentials and fragments from the list.
    static func displayAddress(_ value: String) -> String {
        guard let url = URL(string: value) else { return "Saved page" }
        if url.isFileURL { return url.lastPathComponent }
        guard let host = url.host() else { return url.scheme.map { $0 + ":" } ?? "Saved page" }
        let path = url.path()
        return host + (url.port.map { ":\($0)" } ?? "") + (path == "/" ? "" : path)
    }
}

private struct SearchPage {
    let result: SwitcherResult
    private let title: String
    private let address: String

    init(_ result: SwitcherResult, title: String = "", url: String) {
        self.result = result
        self.title = title.lowercased()
        address = url.lowercased()
    }

    func matches(_ terms: [String]) -> Bool {
        terms.allSatisfy { title.contains($0) || address.contains($0) }
    }

    func rank(_ text: String) -> Int {
        if title == text || address == text { return 0 }
        if title.hasPrefix(text) { return 1 }
        if title.contains(text) { return 2 }
        return 3
    }
}

final class QuickSwitcherModel: ObservableObject {
    @Published var query = "" {
        didSet { textSelected = false; applyFilter() }
    }
    @Published private(set) var textSelected = false
    @Published private(set) var results: [SwitcherResult] = []
    @Published private(set) var selectedIndex = 0
    @Published var loading = false
    @Published var notice: String?
    private(set) var openDirs: Set<String> = []
    private(set) var focusedDir: String?
    private(set) var sleepingDirs: Set<String> = []
    private(set) var shortcutLabels: [String: String] = [:]
    private(set) var newTabMode = false
    private(set) var webAction: SwitcherResult?
    private var allProfiles: [Profile] = []
    private var previousDir: String?
    private var chromeActive = false
    private var manualSelection = false
    private var openPages: [SearchPage] = []
    private var savedPages: [SearchPage] = []

    func load(profiles: [Profile], openDirs: Set<String>, focusedDir: String?,
              sleeping: [String: [String]], chromeActive: Bool, shortcutLabels: [String: String] = [:],
              previousDir: String? = nil, newTabMode: Bool = false) {
        var seenDirs = Set<String>()
        allProfiles = profiles.filter { !$0.settings.hidden && seenDirs.insert($0.dir).inserted }
        self.openDirs = openDirs.intersection(allProfiles.map(\.dir))
        self.focusedDir = focusedDir
        self.chromeActive = chromeActive
        self.shortcutLabels = shortcutLabels
        self.previousDir = previousDir
        self.newTabMode = newTabMode
        loading = false
        notice = nil
        openPages = []
        savedPages = []
        sleepingDirs = []
        for profile in allProfiles where !openDirs.contains(profile.dir) {
            guard let urls = sleeping[profile.dir], !urls.isEmpty else { continue }
            sleepingDirs.insert(profile.dir)
            // Multiple copies of a URL wake the same session. Show one action.
            var seen = Set<String>()
            for url in urls where !url.isEmpty && seen.insert(url).inserted {
                let item = SwitcherResult(profile: profile, kind: .sleeping(url))
                savedPages.append(SearchPage(item, url: url))
            }
        }
        query = ""
    }

    func receive(_ tabs: [OpenTab]) {
        loading = false
        let visible = Dictionary(uniqueKeysWithValues: allProfiles.map { ($0.dir, $0) })
        openPages = tabs.compactMap { item in
            guard let profile = visible[item.dir], openDirs.contains(item.dir), !item.tab.isNewTab else { return nil }
            let result = SwitcherResult(profile: profile, kind: .tab(item))
            return SearchPage(result, title: item.tab.title, url: item.tab.url)
        }
        applyFilter(preservingSelection: true)
    }

    func selectAll() { textSelected = !query.isEmpty }

    func appendText(_ text: String) {
        let next = (textSelected ? "" : query) + text
        guard next.utf8.count <= 8192 else { return }
        query = next
    }

    func backspace() {
        if textSelected { query = "" }
        else if !query.isEmpty { query.removeLast() }
    }

    private func applyFilter(preservingSelection: Bool = false) {
        let previous = preservingSelection && manualSelection ? selected?.id : nil
        let search = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let focused = allProfiles.first { $0.dir == focusedDir }
        let terms = search.split(whereSeparator: \.isWhitespace).map(String.init)
        var items: [SwitcherResult] = []
        // In the standard switcher the web action always requires explicit
        // confirmation (⌘Return). Return alone never sends a local query out.
        webAction = nil
        if let focused, newTabMode || !search.isEmpty, let action = NewTabAction(query) {
            let item = SwitcherResult(profile: focused, kind: .newTab(action))
            webAction = item
            if newTabMode { items.append(item) }
        }
        items += filterProfiles(allProfiles, query: search).map { SwitcherResult(profile: $0, kind: .profile) }
        if !search.isEmpty {
            // Rank each title once. Chrome may have hundreds of open tabs.
            items += openPages.compactMap { page in
                page.matches(terms) ? (page.rank(search), page.result) : nil
            }.sorted { $0.0 < $1.0 }.map(\.1)
            items += savedPages.filter { $0.matches(terms) }.map(\.result)
        }
        let sleepMatches = search.isEmpty ? !newTabMode :
            ["sleep other profiles", "sleep others", "sleep all other profiles"].contains { $0.hasPrefix(search) }
        if sleepMatches, let focused,
           SleepPlan(profiles: allProfiles, openDirs: openDirs, focusedDir: focused.dir) != nil {
            items.append(SwitcherResult(profile: focused, kind: .sleepOthers))
        }
        results = items
        manualSelection = false
        if let previous, let i = items.firstIndex(where: { $0.id == previous }) {
            selectedIndex = i
            manualSelection = true
        } else if search.isEmpty && !newTabMode,
                  let current = allProfiles.firstIndex(where: { $0.dir == focusedDir }) {
            let recent = allProfiles.firstIndex {
                $0.dir == previousDir && $0.dir != focusedDir && openDirs.contains($0.dir)
            }
            selectedIndex = recent ?? ((current + 1) % allProfiles.count)
        } else {
            selectedIndex = 0
        }
    }

    func moveSelection(by delta: Int) {
        guard !results.isEmpty else { return }
        manualSelection = true
        selectedIndex = (selectedIndex + delta % results.count + results.count) % results.count
    }

    var selected: SwitcherResult? {
        results.indices.contains(selectedIndex) ? results[selectedIndex] : nil
    }

    var selectedProfile: Profile? {
        guard let selected, case .profile = selected.kind else { return nil }
        return selected.profile
    }

    func canMoveTab(to target: Profile) -> Bool {
        guard chromeActive, let focusedDir else { return false }
        return target.dir != focusedDir
    }

    func profileLabel(_ profile: Profile) -> String {
        guard allProfiles.contains(where: { $0.name == profile.name && $0.dir != profile.dir }) else {
            return profile.name
        }
        return profile.email.isEmpty ? profile.windowName(in: allProfiles) : profile.email
    }
}

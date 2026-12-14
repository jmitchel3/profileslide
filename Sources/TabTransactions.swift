import Foundation

nonisolated enum TabError: Error, Equatable {
    case permission, unavailable, incomplete, changed, noPages, saveFailed, pendingRestore
    case notClosed, unconfirmed, checkOriginal, readFailed

    var message: String {
        switch self {
        case .permission: return "Allow Chrome in Privacy & Security → Automation."
        case .unavailable: return "Couldn’t read Chrome. Try again."
        case .incomplete: return "Couldn’t identify every window. Move one or change its active tab."
        case .changed: return "Tabs or windows changed. Try again."
        case .noPages: return "No restorable pages. Nothing closed."
        case .saveFailed: return "Couldn’t save tabs. Windows left open."
        case .pendingRestore: return "Finish the previous restore in Settings before sleeping again."
        case .notClosed: return "Tabs saved. Couldn’t confirm all windows closed."
        case .unconfirmed: return "Couldn’t verify the move. Original kept."
        case .checkOriginal: return "Opened the destination. Check the original tab."
        case .readFailed: return "Couldn’t read saved tabs. Check sessions.json."
        }
    }
}

nonisolated struct ChromeTab: Equatable, Sendable {
    let id: String
    let url: String

    var isNewTab: Bool { url == "chrome://newtab/" || url == "chrome://newtab" }
}

nonisolated struct AXWindowDescriptor: Equatable, Sendable {
    let dir: String?
    let frame: CGRect
    let title: String

    func matches(_ other: ScriptWindowDescriptor) -> Bool {
        guard let end = title.range(of: " - Google Chrome - ", options: .backwards)?.lowerBound,
              title[..<end] == other.activeTitle else { return false }
        let f = other.frame
        return abs(frame.minX - f.minX) < 3 && abs(frame.minY - f.minY) < 3 &&
            abs(frame.width - f.width) < 3 && abs(frame.height - f.height) < 3
    }
}

nonisolated struct ScriptWindowDescriptor: Equatable, Sendable {
    let id: String
    let frame: CGRect
    let activeTitle: String
    let activeTabID: String
}

nonisolated protocol TabBrowser {
    func windows() throws -> [ScriptWindowDescriptor]
    func tabs(in windowID: String) throws -> [ChromeTab]
    func closeWindow(id: String) throws
    func closeTab(id: String, in windowID: String) throws
}

// No z-order fallback. Both directions must be unique, including against other
// profiles. A partial capture must never be treated as the whole profile.
nonisolated struct WindowMap {
    let ax: [AXWindowDescriptor]
    let windows: [ScriptWindowDescriptor]

    func window(at index: Int) throws -> ScriptWindowDescriptor {
        guard ax.indices.contains(index) else { throw TabError.incomplete }
        let candidates = windows.filter(ax[index].matches)
        guard let match = candidates.first, candidates.count == 1,
              ax.filter({ $0.matches(match) }).count == 1,
              windows.filter({ $0.id == match.id }).count == 1 else { throw TabError.incomplete }
        return match
    }

    func windows(for dir: String) throws -> [ScriptWindowDescriptor] {
        // An unseen normal window could also belong to this profile.
        guard windows.allSatisfy({ window in ax.contains { $0.dir != nil && $0.matches(window) } })
        else { throw TabError.incomplete }
        return try ax.indices.filter { ax[$0].dir == dir }.map(window(at:))
    }
}

nonisolated struct WindowCapture: Equatable, Sendable {
    let window: ScriptWindowDescriptor
    let tabs: [ChromeTab]

    init(_ window: ScriptWindowDescriptor, from browser: TabBrowser) throws {
        let tabs = try browser.tabs(in: window.id)
        guard tabs.contains(where: { $0.id == window.activeTabID }),
              Set(tabs.map(\.id)).count == tabs.count,
              tabs.allSatisfy({ !$0.id.isEmpty && !$0.url.isEmpty }) else { throw TabError.incomplete }
        self.window = window
        self.tabs = tabs
    }
}

nonisolated struct ProfileCapture: Sendable {
    let dir: String
    let captures: [WindowCapture]

    var urls: [String] { captures.flatMap(\.tabs).filter { !$0.isNewTab }.map(\.url) }

    init(dir: String, map: WindowMap, from browser: TabBrowser) throws {
        let matches = try map.windows(for: dir)
        guard !matches.isEmpty else { throw TabError.incomplete }
        self.dir = dir
        captures = try matches.map { try WindowCapture($0, from: browser) }
    }

    // Validate the entire capture before the first close, then recheck each
    // individual window immediately before addressing it by its original ID.
    func sleep(in browser: TabBrowser, store: SessionStore) throws {
        guard !urls.isEmpty else { throw TabError.noPages }
        let live = try browser.windows()
        for capture in captures {
            guard live.contains(capture.window),
                  try browser.tabs(in: capture.window.id) == capture.tabs else { throw TabError.changed }
        }
        do { try store.save([dir: urls], sleeping: true) }
        catch SessionStore.Failure.pendingRestore { throw TabError.pendingRestore }
        catch { throw TabError.saveFailed }
        do {
            for capture in captures {
                guard try browser.tabs(in: capture.window.id) == capture.tabs else { throw TabError.changed }
                try browser.closeWindow(id: capture.window.id)
            }
        } catch { throw TabError.notClosed }
    }

    func allClosed(in browser: TabBrowser) throws -> Bool {
        let live = try browser.windows()
        return !captures.contains { captured in live.contains { $0.id == captured.window.id } }
    }
}

nonisolated struct MoveReceipt: Sendable {
    let windowID: String
    let tab: ChromeTab
    fileprivate init(windowID: String, tab: ChromeTab) {
        self.windowID = windowID
        self.tab = tab
    }
}

nonisolated struct TabMove: Sendable {
    let sourceWindowID: String
    let source: ChromeTab
    let originalWindows: Set<String>
    let targetWindows: Set<String>
    let existingTabs: Set<String>
    let target: String
    private let sourceCanClose: Bool

    init(map: WindowMap, sourceIndex: Int, target: String, from browser: TabBrowser,
         chromeActive: Bool, unlocked: Bool) throws {
        let window = try map.window(at: sourceIndex)
        guard let dir = map.ax[sourceIndex].dir, dir != target else { throw TabError.incomplete }
        self.target = target
        sourceCanClose = chromeActive && unlocked
        let initial = try WindowCapture(window, from: browser)
        guard let active = initial.tabs.first(where: { $0.id == window.activeTabID }),
              !active.isNewTab else { throw TabError.noPages }
        sourceWindowID = window.id
        source = active
        originalWindows = Set(map.windows.map(\.id))
        let targets = try map.windows(for: target)
        targetWindows = Set(targets.map(\.id))
        let existing = try targets.flatMap { try browser.tabs(in: $0.id) }
        existingTabs = Set((initial.tabs + existing).map(\.id))
    }

    // Once Chrome opens the same page in Unified Window Mode, both titles and
    // frames can be identical. Only consider the IDs known to belong to the
    // target before launch, plus uniquely identified, newly created windows.
    func receipt(in browser: TabBrowser, existingTargets: [AXWindowDescriptor],
                 newWindows: [AXWindowDescriptor], launchSucceeded: Bool) throws -> MoveReceipt? {
        guard launchSucceeded else { return nil }
        let live = try browser.windows()
        let newMap = WindowMap(ax: newWindows, windows: live.filter { !originalWindows.contains($0.id) })
        var candidates = try newMap.windows(for: target)
        for window in live where targetWindows.contains(window.id) {
            if existingTargets.contains(where: { $0.dir == target && $0.matches(window) }) {
                candidates.append(window)
            }
        }
        var receipts: [MoveReceipt] = []
        for window in candidates {
            let tabs = try browser.tabs(in: window.id)
            for tab in tabs where !existingTabs.contains(tab.id) && tab.url == source.url {
                receipts.append(MoveReceipt(windowID: window.id, tab: tab))
            }
        }
        return receipts.count == 1 ? receipts.first : nil
    }

    func closeOriginal(in browser: TabBrowser, receipt: MoveReceipt, stillUnlocked: Bool) throws -> Bool {
        guard sourceCanClose, stillUnlocked else { return false }
        let windows = try browser.windows()
        guard receipt.windowID != sourceWindowID,
              targetWindows.contains(receipt.windowID) || !originalWindows.contains(receipt.windowID),
              !existingTabs.contains(receipt.tab.id), receipt.tab.url == source.url,
              windows.contains(where: { $0.id == receipt.windowID }),
              try browser.tabs(in: receipt.windowID).contains(receipt.tab),
              windows.contains(where: { $0.id == sourceWindowID && $0.activeTabID == source.id }),
              try browser.tabs(in: sourceWindowID).contains(source) else { throw TabError.unconfirmed }
        try browser.closeTab(id: source.id, in: sourceWindowID)
        return true
    }

    func originalClosed(in browser: TabBrowser) throws -> Bool {
        guard try browser.windows().contains(where: { $0.id == sourceWindowID }) else { return true }
        return try !browser.tabs(in: sourceWindowID).contains(where: { $0.id == source.id })
    }
}

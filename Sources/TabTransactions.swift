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
    var title = ""

    var isNewTab: Bool { url == "chrome://newtab/" || url == "chrome://newtab" }

    // Titles are display metadata. A badge counter or loading title can
    // change between the two identity checks made by Sleep or Move.
    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.id == rhs.id && lhs.url == rhs.url
    }
}

private nonisolated let chromeAccessibleTabSuffixes = [
    " - Pinned",
    " - Part of unnamed group",
    " - Left view",
    " - Right view",
    " - Top view",
    " - Bottom view",
    " - Camera and microphone recording",
    " - Microphone recording",
    " - Camera recording",
    " - Tab content shared",
    " - Desktop content shared",
    " - Video playing in picture-in-picture mode",
    " - Audio playing",
    " - Audio muted",
    " - Bluetooth device connected",
    " - Bluetooth scan active",
    " - USB device connected",
    " - HID device connected",
    " - Serial port connected",
    " - Network error",
    " - Crashed",
    " - VR presenting to headset",
    " - You're sharing this tab with AI Mode",
    " - You're sharing this tab with Gemini",
    " - You're sharing this tab with Gemini for the duration of this conversation",
    " - Gemini is working on your task…",
    " - Permission requested, press ⌘ + Option + Up arrow to respond",
    " - Inactive tab",
]

private nonisolated let chromeByteUnits: Set<Substring> = ["B", "KB", "kB", "MB", "GB", "TB", "PB", "byte", "bytes"]

private nonisolated func isChromeByteSize(_ text: Substring) -> Bool {
    let parts = text.split(whereSeparator: \.isWhitespace)
    guard parts.count == 2, chromeByteUnits.contains(parts[1]),
          parts[0].contains(where: { $0.isASCII && $0.isNumber }),
          parts[0].allSatisfy({ ($0.isASCII && $0.isNumber) || $0 == "." || $0 == "," }) else {
        return false
    }
    return true
}

/// Chrome's Accessibility window title can append tab status labels that its
/// AppleScript window title omits. Match only Chrome's known suffixes so a
/// window titled "Inbox - Work" never collides with "Inbox".
private nonisolated func isChromeAccessibleTabSuffix(_ suffix: Substring) -> Bool {
    guard suffix.hasPrefix(" - ") else { return false }
    var rest = suffix
    let groupPrefix = " - Part of group "
    while !rest.isEmpty {
        if let prefix = chromeAccessibleTabSuffixes.first(where: {
            rest == $0 || rest.hasPrefix($0 + " - ")
        }) {
            rest = rest.dropFirst(prefix.count)
            continue
        }
        if rest.hasPrefix(groupPrefix) && rest.count > groupPrefix.count {
            return true
        }
        if let match = chromeAccessibleTabSuffixes.first(where: { rest.hasSuffix($0) }) {
            rest = rest.dropLast(match.count)
            continue
        }
        var strippedMemory = false
        for label in [" - High memory usage - ", " - Memory usage - "] {
            if let range = rest.range(of: label, options: .backwards),
               isChromeByteSize(rest[range.upperBound...]) {
                rest = rest[..<range.lowerBound]
                strippedMemory = true
                break
            }
        }
        if strippedMemory { continue }
        if rest.hasSuffix(" freed up") {
            let withoutFreed = rest.dropLast(" freed up".count)
            if let sep = withoutFreed.range(of: " - ", options: .backwards),
               isChromeByteSize(withoutFreed[sep.upperBound...]) {
                rest = withoutFreed[..<sep.lowerBound]
                continue
            }
        }
        return false
    }
    return true
}

nonisolated struct AXWindowDescriptor: Equatable, Sendable {
    let dir: String?
    let frame: CGRect
    let title: String

    func matches(_ other: ScriptWindowDescriptor) -> Bool {
        guard let end = title.range(of: " - Google Chrome - ", options: .backwards)?.lowerBound else {
            return false
        }
        let pageTitle = title[..<end]
        let titleMatches = pageTitle == other.activeTitle || (
            !other.activeTitle.isEmpty &&
            pageTitle.range(of: other.activeTitle, options: .anchored).map {
                isChromeAccessibleTabSuffix(pageTitle[$0.upperBound...])
            } == true
        )
        guard titleMatches else { return false }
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

nonisolated protocol TabSelector: TabBrowser {
    func selectTab(at index: Int, in windowID: String) throws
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

nonisolated struct OpenTab: Sendable, Equatable {
    let dir: String
    let windowID: String
    let tab: ChromeTab

    /// Re-match the window, find the tab's current position by ID and verify
    /// Chrome's selection before raising that exact Accessibility window.
    func select(in browser: TabSelector, ax: [AXWindowDescriptor]) throws -> Int {
        let map = try WindowMap(ax: ax, windows: browser.windows())
        guard let window = map.windows.first(where: { $0.id == windowID }),
              let index = ax.firstIndex(where: { $0.dir == dir && $0.matches(window) }),
              try map.window(at: index) == window else { throw TabError.changed }
        let capture = try WindowCapture(window, from: browser)
        guard let position = capture.tabs.firstIndex(of: tab) else { throw TabError.changed }
        try Task.checkCancellation()
        if window.activeTabID != tab.id {
            try browser.selectTab(at: position, in: windowID)
        }
        guard try browser.windows().contains(where: { $0.id == windowID && $0.activeTabID == tab.id }),
              try browser.tabs(in: windowID).contains(tab) else { throw TabError.changed }
        return index
    }
}

nonisolated struct OpenTabList: Sendable {
    private(set) var tabs: [OpenTab] = []
    private(set) var skippedWindow = false

    // Search can show partial results, unlike Sleep. Never guess which
    // profile owns an ambiguous window or read tabs from a hidden profile.
    init(ax: [AXWindowDescriptor], visibleDirs: Set<String>, from browser: TabBrowser) throws {
        let map = try WindowMap(ax: ax, windows: browser.windows())
        for i in ax.indices {
            try Task.checkCancellation()
            guard let dir = ax[i].dir, visibleDirs.contains(dir) else { continue }
            do {
                let window = try map.window(at: i)
                let capture = try WindowCapture(window, from: browser)
                for tab in capture.tabs where !tab.isNewTab {
                    tabs.append(OpenTab(dir: dir, windowID: window.id, tab: tab))
                }
            } catch TabError.permission {
                throw TabError.permission
            } catch {
                skippedWindow = true
            }
        }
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
    func sleep(in browser: TabBrowser, store: SessionStore, keepingFrontWindowID: String? = nil) throws {
        guard !urls.isEmpty else { throw TabError.noPages }
        let live = try browser.windows()
        // For Sleep Others, AX and Chrome must agree on the window to keep.
        // Never use window order to identify which profile owns a window.
        if let keep = keepingFrontWindowID {
            guard live.first?.id == keep, !captures.contains(where: { $0.window.id == keep })
            else { throw TabError.changed }
        }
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
                if let keep = keepingFrontWindowID {
                    guard try browser.windows().first?.id == keep else { throw TabError.changed }
                }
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

import Foundation

nonisolated let appSupportDir = FileManager.default.homeDirectoryForCurrentUser
    .appendingPathComponent("Library/Application Support/ProfileSlide")

nonisolated struct SavedSession: Codable, Equatable, Sendable {
    let urls: [String]
    let savedAt: Date
    // Older versions of sessions.json have no sleeping key.
    private var sleepFlag: Bool?
    var sleeping: Bool {
        get { sleepFlag ?? false }
        set { sleepFlag = newValue }
    }

    func missing(from opened: [String]) -> [String] {
        var counts = Dictionary(opened.map { ($0, 1) }, uniquingKeysWith: +)
        return urls.filter { url in
            guard counts[url, default: 0] > 0 else { return true }
            counts[url, default: 0] -= 1
            return false
        }
    }

    func restored(in opened: [String]) -> Bool { missing(from: opened).isEmpty }

    enum CodingKeys: String, CodingKey {
        case urls, savedAt
        case sleepFlag = "sleeping"
    }

    init(urls: [String], savedAt: Date = Date(), sleeping: Bool = false) {
        self.urls = urls
        self.savedAt = savedAt
        self.sleepFlag = sleeping
    }
}

/// Keep the current session at its original JSON keys. Existing files and
/// readers need no migration, and clearing history cannot invalidate a wake.
nonisolated struct SessionArchive: Codable, Sendable {
    static let historyLimit = 5
    var current: SavedSession
    var history: [SavedSession]

    private enum CodingKeys: String, CodingKey { case history }

    init(current: SavedSession, replacing prior: SessionArchive?) {
        self.current = current
        // Preserve duplicate pages *within* a snapshot, but avoid retaining
        // repeated snapshots from timers or a profile toggling between states.
        history = []
        for var older in prior?.snapshots ?? [] where older.urls != current.urls {
            guard !history.contains(where: { $0.urls == older.urls }) else { continue }
            older.sleeping = false
            history.append(older)
            if history.count == Self.historyLimit { break }
        }
    }

    init(from decoder: Decoder) throws {
        current = try SavedSession(from: decoder)
        let container = try decoder.container(keyedBy: CodingKeys.self)
        history = try container.decodeIfPresent([SavedSession].self, forKey: .history) ?? []
    }

    func encode(to encoder: Encoder) throws {
        try current.encode(to: encoder)
        if !history.isEmpty {
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode(history, forKey: .history)
        }
    }

    var snapshots: [SavedSession] { current.urls.isEmpty ? history : [current] + history }

    /// A historical restore only opens missing pages. It may never consume or
    /// replace a different pending sleep, even if a stale picker is still open.
    func missingPages(for selected: SavedSession, opened: [String]) throws -> [String] {
        guard !current.sleeping || selected == current else { throw SessionStore.Failure.pendingRestore }
        guard !selected.urls.isEmpty,
              snapshots.contains(selected) ||
              (!selected.sleeping && selected.urls == current.urls) else { throw SessionStore.Failure.staleSelection }
        guard selected.urls.allSatisfy({ URL(string: $0)?.scheme != nil }) else { throw SessionStore.Failure.invalidURL }
        return selected.missing(from: opened)
    }
}

nonisolated struct SessionStore: Sendable {
    static let shared = SessionStore(url: appSupportDir.appendingPathComponent("sessions.json"))
    private static let writer = NSLock()
    let url: URL

    enum Failure: Error { case pendingRestore, staleSelection, invalidURL }

    // Regular reads skip history. In particular, the switcher and opening a
    // profile only need the current URLs and pending-wake flag.
    func read() throws -> [String: SavedSession] {
        try load(SavedSession.self)
    }

    func archive(for dir: String) throws -> SessionArchive? {
        try load(SessionArchive.self)[dir]
    }

    // Never turn a corrupt or unreadable file into a new, empty store during a write.
    private func load<T: Decodable>(_ type: T.Type) throws -> [String: T] {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        do {
            return try decoder.decode([String: T].self, from: Data(contentsOf: url))
        } catch CocoaError.fileReadNoSuchFile {
            return [:]
        }
    }

    private func persist(_ all: [String: SessionArchive]) throws {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(all)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url, options: .atomic)
    }

    // The caller supplies complete captures only. A successful all-new-tab capture
    // clears stale URLs. A late timer must never replace a pending sleep restore.
    func save(_ tabs: [String: [String]], sleeping: Bool = false) throws {
        Self.writer.lock()
        defer { Self.writer.unlock() }
        var all = try load(SessionArchive.self)
        for (dir, urls) in tabs {
            if let pending = all[dir]?.current, pending.sleeping {
                guard sleeping, pending.urls == urls else { throw Failure.pendingRestore }
            }
            let current = SavedSession(urls: urls, sleeping: sleeping)
            all[dir] = SessionArchive(current: current, replacing: all[dir])
        }
        try persist(all)
    }

    @discardableResult
    func acknowledgeWake(dir: String, expected: SavedSession) throws -> Bool {
        Self.writer.lock()
        defer { Self.writer.unlock() }
        var all = try load(SessionArchive.self)
        guard expected.sleeping, all[dir]?.current == expected else { return false }
        all[dir]?.current.sleeping = false
        try persist(all)
        return true
    }

    func clearHistory(for dir: String) throws {
        Self.writer.lock()
        defer { Self.writer.unlock() }
        var all = try load(SessionArchive.self)
        guard all[dir]?.history.isEmpty == false else { return }
        all[dir]?.history = []
        try persist(all)
    }
}

/// AX updates fire often during a resize. Only decode the file after an
/// atomic replacement, and retain directory IDs rather than page URLs.
struct SleepingProfileCache {
    private var stamp: Date?
    private var fileID: NSNumber?
    private var dirs: Set<String> = []

    mutating func read(_ store: SessionStore = .shared) -> Set<String> {
        let attributes = try? FileManager.default.attributesOfItem(atPath: store.url.path)
        let date = attributes?[.modificationDate] as? Date
        let id = attributes?[.systemFileNumber] as? NSNumber
        if date != stamp || id != fileID {
            stamp = date
            fileID = id
            let sessions = (try? store.read()) ?? [:]
            dirs = Set(sessions.filter { $0.value.sleeping && !$0.value.urls.isEmpty }.keys)
        }
        return dirs
    }
}

// Planning is read-only. Only a confirmed arrival may consume a one-time restore.
struct LaunchPlan {
    let urls: [String]
    let waking: SavedSession?

    init(profile: Profile, saved: SavedSession?) {
        if let saved, saved.sleeping, !saved.urls.isEmpty {
            waking = saved
            urls = saved.urls
        } else {
            waking = nil
            switch profile.settings.opens {
            case .newTab: urls = []
            case .pages: urls = profile.settings.pages
            case .lastSession: urls = saved?.urls ?? []
            }
        }
    }
}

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

nonisolated struct SessionStore: Sendable {
    static let shared = SessionStore(url: appSupportDir.appendingPathComponent("sessions.json"))
    private static let writer = NSLock()
    let url: URL

    enum Failure: Error { case pendingRestore }

    // Never turn a corrupt or unreadable file into a new, empty store during a write.
    func read() throws -> [String: SavedSession] {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        do {
            return try decoder.decode([String: SavedSession].self, from: Data(contentsOf: url))
        } catch CocoaError.fileReadNoSuchFile {
            return [:]
        }
    }

    private func persist(_ all: [String: SavedSession]) throws {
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
        var all = try read()
        for (dir, urls) in tabs {
            if let pending = all[dir], pending.sleeping {
                guard sleeping, pending.urls == urls else { throw Failure.pendingRestore }
            }
            all[dir] = SavedSession(urls: urls, sleeping: sleeping)
        }
        try persist(all)
    }

    @discardableResult
    func acknowledgeWake(dir: String, expected: SavedSession) throws -> Bool {
        Self.writer.lock()
        defer { Self.writer.unlock() }
        var all = try read()
        guard expected.sleeping, all[dir] == expected else { return false }
        all[dir]?.sleeping = false
        try persist(all)
        return true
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

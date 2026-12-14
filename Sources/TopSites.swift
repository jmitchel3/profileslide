import Foundation
import SQLite3

// MARK: Top sites

nonisolated struct Site: Hashable, Sendable { let url: String; let title: String }

/// The profile's most visited sites: Chrome's Top Sites list, then History by visit count.
nonisolated func topSites(in base: URL, limit: Int = 16) -> [Site] {
    guard limit > 0 else { return [] }
    var out: [Site] = []
    func query(_ file: String, _ sql: String) {
        var db: OpaquePointer?
        let uri = base.appendingPathComponent(file).absoluteString + "?immutable=1"
        guard sqlite3_open_v2(uri, &db, SQLITE_OPEN_READONLY | SQLITE_OPEN_URI, nil) == SQLITE_OK else { sqlite3_close(db); return }
        defer { sqlite3_close(db) }
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return }
        defer { sqlite3_finalize(stmt) }
        while out.count < limit, sqlite3_step(stmt) == SQLITE_ROW {
            guard let u = sqlite3_column_text(stmt, 0) else { continue }
            let url = String(cString: u)
            let title = sqlite3_column_text(stmt, 1).map { String(cString: $0) } ?? url
            guard url.hasPrefix("https://") || url.hasPrefix("http://"),
                  !out.contains(where: { $0.url == url }) else { continue }
            out.append(Site(url: url, title: title.isEmpty ? url : title))
        }
    }
    query("Top Sites", "SELECT url, title FROM top_sites ORDER BY url_rank")
    if out.count < limit {
        query("History", "SELECT url, title FROM urls WHERE hidden = 0 ORDER BY visit_count DESC LIMIT 40")
    }
    return out
}

func displayHost(_ url: String) -> String {
    guard let u = URL(string: url), let host = u.host else { return url }
    let h = host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    return u.path.count > 1 ? h + u.path : h
}

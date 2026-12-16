import Foundation

/// A direct link bypasses startup pages. A pending Sleep is different: it
/// must restore exactly once, even if the incoming URL was already saved.
enum PageRequest {
    case profile
    case wake(String)
    case links([URL])

    enum Failure: Error { case stale, invalidLink }
    struct Plan {
        let urls: [String]
        let waking: SavedSession?
        let focusURL: String?
    }

    func plan(for profile: Profile, saved: SavedSession?) throws -> Plan {
        switch self {
        case .profile:
            let launch = LaunchPlan(profile: profile, saved: saved)
            return Plan(urls: launch.urls, waking: launch.waking, focusURL: nil)
        case .wake(let url):
            guard let saved, saved.sleeping, saved.urls.contains(url) else { throw Failure.stale }
            return Plan(urls: saved.urls, waking: saved, focusURL: url)
        case .links(let links):
            guard links.allSatisfy({ WebLink($0) != nil }) else { throw Failure.invalidLink }
            let urls = links.isEmpty ? ["about:blank"] : links.map(\.absoluteString)
            let waking = saved?.sleeping == true ? saved : nil
            return Plan(urls: urls + (waking?.missing(from: urls) ?? []), waking: waking, focusURL: nil)
        }
    }
}

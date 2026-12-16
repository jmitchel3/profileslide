import Foundation

/// Keep the original URL intact for Chrome. Only the host and path participate in routing.
nonisolated struct WebLink: Equatable {
    let url: URL
    let host: String
    let path: [String]

    init?(_ url: URL) {
        guard let parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let scheme = parts.scheme?.lowercased(), scheme == "http" || scheme == "https",
              parts.user == nil, parts.password == nil,
              parts.rangeOfPort == nil || (0...65535).contains(parts.port ?? -1),
              var name = parts.encodedHost?.removingPercentEncoding?.lowercased() else { return nil }
        if name.hasSuffix(".") { name.removeLast() }
        if name.hasPrefix("[") && name.hasSuffix("]") {
            var address = in6_addr()
            guard inet_pton(AF_INET6, String(name.dropFirst().dropLast()), &address) == 1 else { return nil }
        } else {
            guard !name.isEmpty, name.utf8.count <= 253,
                  name.split(separator: ".", omittingEmptySubsequences: false).allSatisfy({ label in
                      (1...63).contains(label.utf8.count) && !label.hasPrefix("-") && !label.hasSuffix("-") &&
                      label.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") }
                  }) else { return nil }
        }

        // Split first so %2F stays within its original component. Resolve dot segments
        // before matching so /work/../personal never inherits the /work rule.
        var segments: [String] = []
        for raw in parts.percentEncodedPath.split(separator: "/", omittingEmptySubsequences: false).dropFirst() {
            let segment = raw.removingPercentEncoding ?? String(raw)
            switch segment {
            case ".": continue
            case "..": _ = segments.popLast()
            default: segments.append(segment)
            }
        }
        while segments.last == "" { segments.removeLast() }
        self.url = url
        host = name
        path = segments
    }
}

/// Exact host or *.domain, optionally followed by a case-sensitive path prefix.
/// A trailing /* is optional. The path always matches whole components.
nonisolated struct LinkPattern: Hashable, Codable {
    private let host: String
    private let subdomains: Bool
    private let path: [String]

    init?(_ input: String) {
        var value = input.trimmingCharacters(in: .whitespacesAndNewlines)
        for prefix in ["https://", "http://"] where value.lowercased().hasPrefix(prefix) {
            value.removeFirst(prefix.count)
            break
        }
        subdomains = value.hasPrefix("*.")
        if subdomains { value.removeFirst(2) }
        if value.hasSuffix("/*") { value.removeLast(2) }
        guard !value.contains(where: { $0.isWhitespace || $0.isNewline || "*?#\\".contains($0) }),
              !value.contains("//"), !value.prefix(while: { $0 != "/" }).hasSuffix(":"),
              let url = URL(string: "https://" + value), url.port == nil,
              let link = WebLink(url), !subdomains || !link.host.hasPrefix("["),
              !url.path().split(separator: "/").contains(where: {
                  $0.removingPercentEncoding == "." || $0.removingPercentEncoding == ".."
              }) else { return nil }
        host = link.host
        path = link.path
    }

    var text: String {
        let allowed = CharacterSet.urlPathAllowed.subtracting(CharacterSet(charactersIn: "/%*"))
        let suffix = path.map { "/" + ($0.addingPercentEncoding(withAllowedCharacters: allowed) ?? $0) }.joined()
        return (subdomains ? "*." : "") + host + suffix + (path.isEmpty ? "" : "/*")
    }

    func matches(_ link: WebLink) -> Bool {
        (subdomains ? link.host.hasSuffix("." + host) : link.host == host) && link.path.starts(with: path)
    }

    // Exact hosts win, followed by more specific wildcard domains, then longer paths.
    var specificity: (Int, Int, Int) { (subdomains ? 0 : 1, host.utf8.count, path.count) }

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        guard let pattern = try LinkPattern(container.decode(String.self)) else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Invalid site or path.")
        }
        self = pattern
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(text)
    }
}

nonisolated struct LinkRule: Codable, Equatable, Identifiable {
    let pattern: LinkPattern
    let dir: String
    var id: LinkPattern { pattern }
}

nonisolated struct LinkRoutes: Codable, Equatable {
    enum Fallback: String, Codable { case ask, active, profile }
    var fallback: Fallback = .ask
    var defaultDir: String?
    var rules: [LinkRule] = []

    struct Batch: Equatable {
        let dir: String?
        var links: [WebLink]
    }

    /// Unavailable destinations require a choice. Never silently send a work link
    /// to another account when its matching profile was hidden or removed.
    func destination(for link: WebLink, visible: Set<String>, active: String?) -> String? {
        let best = rules.filter { $0.pattern.matches(link) }.max { $0.pattern.specificity < $1.pattern.specificity }
        let dir: String?
        if let best {
            dir = best.dir
        } else {
            switch fallback {
            case .ask: return nil
            case .active: dir = active
            case .profile: dir = defaultDir
            }
        }
        return dir.flatMap { visible.contains($0) ? $0 : nil }
    }

    /// Keep order, including duplicate links. Ask separately about each unassigned URL.
    func batches(_ urls: [URL], visible: Set<String>, active: String?) -> [Batch] {
        var result: [Batch] = []
        for link in urls.compactMap(WebLink.init) {
            let dir = destination(for: link, visible: visible, active: active)
            if let dir, result.last?.dir == dir {
                result[result.count - 1].links.append(link)
            } else {
                result.append(Batch(dir: dir, links: [link]))
            }
        }
        return result
    }
}

struct LinkRouteStore {
    let url: URL
    enum Failure: Error { case invalid, changed }

    private func validate(_ data: LinkRoutes) throws {
        guard Set(data.rules.map(\.pattern)).count == data.rules.count,
              data.rules.allSatisfy({ !$0.dir.isEmpty }),
              data.fallback != .profile || data.defaultDir?.isEmpty == false else { throw Failure.invalid }
    }

    func read() throws -> LinkRoutes {
        do {
            let data = try JSONDecoder().decode(LinkRoutes.self, from: Data(contentsOf: url))
            try validate(data)
            return data
        } catch CocoaError.fileReadNoSuchFile {
            return LinkRoutes()
        }
    }

    func save(_ data: LinkRoutes, replacing expected: LinkRoutes) throws {
        try validate(data)
        guard try read() == expected else { throw Failure.changed }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try encoder.encode(data).write(to: url, options: .atomic)
    }
}

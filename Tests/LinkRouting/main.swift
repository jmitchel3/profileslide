import Foundation

func link(_ input: String) -> WebLink { WebLink(URL(string: input)!)! }
func rule(_ pattern: String, _ dir: String) -> LinkRule { LinkRule(pattern: LinkPattern(pattern)!, dir: dir) }

let work = "Profile 1"
let home = "Default"
let dev = "Profile 2"
let visible: Set = [work, home, dev]
let workLink = link("https://GITHUB.com/acme/project?q=42#file")
let personal = link("https://github.com/acme-team")
let unknown = link("https://unassigned.test")
let wildcard = LinkPattern("*.figma.com")!
precondition(wildcard.matches(link("https://www.figma.com/page")))
precondition(wildcard.matches(link("https://a.b.FIGMA.com./page")))
precondition(!wildcard.matches(link("https://figma.com")))
precondition(!wildcard.matches(link("https://wrongfigma.com")))
precondition(!wildcard.matches(link("https://figma.com.wrong.example")))
precondition(LinkPattern("https://BÜCHER.example")!.matches(link("http://xn--bcher-kva.example:8080/book")))
precondition(LinkPattern("[::1]")!.matches(link("http://[::1]:8080")))
precondition(LinkPattern("localhost/work")!.matches(link("http://localhost:8100/work")))
for invalid in ["", "?", "*", "*.", "*github.com", "github.*", "example.com/w*rk", "example.com/**",
                "ftp://example.com", "http://", "file:///foo", "https://name@example.com", "name:pwd@example.com",
                "example.com:8000", "example.com:70000", "example..com", "-example.com", "example-.com", "example.com:",
                "example.com/path?token", "example.com/path#tag", "example.com/../work", "example.com/%2e/work",
                "example.com/a//b", "example.com/a b", "example.com/a\\b", "https://*.example.com/other/*/part"] {
    precondition(LinkPattern(invalid) == nil, "Accepted invalid rule \(invalid)")
}
for invalid in ["file:///tmp/some-file", "chrome://settings/", "javascript:foo()", "about:blank", "x://example.com",
                "//example.com", "https://", "https:example.com", "https://foo.com@example.com", "https://a:65536/",
                "https://a:1234567890123456789012/", "https://[::::::]/"] {
    precondition(URL(string: invalid).flatMap(WebLink.init) == nil, "Accepted invalid URL \(invalid)")
}

let acme = LinkPattern("  https://GitHub.COM/Acme/*  ")!
precondition(acme == LinkPattern("github.com/Acme/"))
precondition(acme.text == "github.com/Acme/*")
precondition(acme.matches(link("https://github.com/Acme")))
precondition(acme.matches(link("https://github.com/A%63me/repo?a=1#anchor")))
precondition(!acme.matches(workLink)) // case-sensitive path
precondition(!acme.matches(link("https://github.com/Acme-other")))
precondition(!acme.matches(link("https://github.com/Acme%2Frepo")))
precondition(!acme.matches(link("https://github.com/Acme/%2e%2e/home")))
precondition(!acme.matches(link("https://github.com/?path=/Acme")))
precondition(!acme.matches(link("https://github.com//Acme")))
precondition(!acme.matches(link("https://other.github.com/Acme")))
print("Link patterns, URL validation, path boundaries and wildcard checks passed")

var routes = LinkRoutes(rules: [
    rule("github.com", home),
    rule("github.com/acme/*", work),
    rule("github.com/acme/development", dev),
    rule("*.figma.com", home),
    rule("*.design.figma.com", work),
    rule("new.design.figma.com", dev)
])
func destination(_ input: String) -> String? {
    routes.destination(for: link(input), visible: visible, active: work)
}
for _ in 0...1 {
    precondition(destination("https://github.com/acme/project") == work)
    precondition(destination("https://github.com/acme/development/team") == dev)
    precondition(destination("https://github.com/acme-other") == home)
    precondition(destination("https://sub.design.figma.com/prototype") == work)
    precondition(destination("https://new.design.figma.com/prototype") == dev)
    precondition(destination("https://figma.com") == nil)
    routes.rules.reverse()
}
routes.fallback = .active
precondition(destination("https://unassigned.test") == work)
precondition(routes.destination(for: unknown, visible: visible, active: nil) == nil)
precondition(routes.destination(for: unknown, visible: visible, active: "Hidden") == nil)
routes.fallback = .profile
routes.defaultDir = home
precondition(routes.destination(for: unknown, visible: visible, active: nil) == home)
precondition(routes.destination(for: unknown, visible: [work], active: work) == nil)
precondition(routes.destination(for: workLink, visible: [home], active: home) == nil)
routes.fallback = .ask
let input = [workLink.url, workLink.url, unknown.url, personal.url, unknown.url, unknown.url,
             URL(string: "file:///tmp/ignored")!, workLink.url]
let batches = routes.batches(input, visible: visible, active: nil)
precondition(batches.map(\.dir) == [work, nil, home, nil, nil, work])
precondition(batches.flatMap(\.links).map(\.url) == input.filter { !$0.isFileURL })
print("Rule precedence, fallback, hidden profiles and multiple-link checks passed")

let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
defer { try? FileManager.default.removeItem(at: folder) }
let store = LinkRouteStore(url: folder.appendingPathComponent("routes.json"))
let empty = try store.read()
precondition(empty == LinkRoutes())
routes.rules.append(rule("naïve.example/another%20page", dev))
try store.save(routes, replacing: empty)
let saved = try store.read()
precondition(saved == routes)
do {
    try store.save(empty, replacing: empty)
    preconditionFailure("Permitted stale settings overwrite")
} catch LinkRouteStore.Failure.changed {}
var conflict = saved
conflict.rules.append(rule("GITHUB.COM/acme/", home))
do {
    try store.save(conflict, replacing: saved)
    preconditionFailure("Permitted ambiguous duplicate pattern")
} catch LinkRouteStore.Failure.invalid {}
let corrupt = Data("broken".utf8)
try corrupt.write(to: store.url)
do {
    try store.save(empty, replacing: saved)
    preconditionFailure("Permitted corrupt settings overwrite")
} catch is DecodingError {}
let unchanged = try Data(contentsOf: store.url)
precondition(unchanged == corrupt)
print("Link routing settings persistence and corruption checks passed")

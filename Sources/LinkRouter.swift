import SwiftUI

/// Handles only links macOS explicitly sends to ProfileSlide. Opening a destination
/// always targets Chrome directly, including when this app is the default browser.
final class LinkRouter: NSObject, NSWindowDelegate, ObservableObject {
    static let shared = LinkRouter()
    private let store = LinkRouteStore(url: appSupportDir.appendingPathComponent("routes.json"))
    private var settings: NSWindow?
    private var picker: NSWindow?
    private var pending: [LinkRoutes.Batch] = []

    var settingsVisible: Bool { settings?.isVisible == true }
    @Published private(set) var profiles: [Profile] = []
    @Published private(set) var routes = LinkRoutes()
    @Published private(set) var unreadable = false
    @Published private(set) var handledSchemes = Set<String>()
    @Published private(set) var changingDefault = false
    @Published var edit: LinkRuleDraft?
    @Published var issue: String?

    func handle(_ urls: [URL]) {
        // Capture the active profile once, before opening anything in the batch.
        let rules = (try? store.read()) ?? LinkRoutes()
        let visible = Set(orderedProfiles().map(\.dir))
        let active = rules.fallback == .active ? chromeApp().flatMap { try? ChromeWindows($0).focusedDir } : nil
        pending += rules.batches(urls, visible: visible, active: active)
        if let picker {
            NSApp.activate(ignoringOtherApps: true)
            picker.makeKeyAndOrderFront(nil)
        } else {
            openNext()
        }
    }

    private func openNext() {
        while picker == nil && !pending.isEmpty {
            let batch = pending.removeFirst()
            let visible = orderedProfiles()
            if let destination = visible.first(where: { $0.dir == batch.dir }) {
                openProfileURLs(batch.links.map(\.url), in: destination)
                continue
            }

            // A destination may have disappeared while an earlier picker was up.
            let links = batch.links
            pending.insert(contentsOf: links.dropFirst().map { .init(dir: nil, links: [$0]) }, at: 0)
            let link = links[0]
            let view = LinkProfilePicker(link: link, profiles: visible) { [weak self] choice in
                guard let self else { return }
                switch choice {
                case .cancel: break
                case .retry:
                    self.pending.insert(.init(dir: nil, links: [link]), at: 0)
                case .open(let dir):
                    // openNext re-checks visibility before sending a link to the selected account.
                    self.pending.insert(.init(dir: dir, links: [link]), at: 0)
                }
                self.picker?.close()
            }
            let window = NSPanel(contentViewController: NSHostingController(rootView: view))
            window.styleMask = [.titled, .closable]
            window.title = "Open Link in Chrome"
            window.level = .floating
            window.hidesOnDeactivate = false
            window.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
            window.isReleasedWhenClosed = false
            window.delegate = self
            window.center()
            picker = window
            cancelProfileInput()
            NSApp.activate(ignoringOtherApps: true)
            window.makeKeyAndOrderFront(nil)
        }
    }

    func openSettings() {
        reload()
        if settings == nil {
            let window = NSWindow(contentViewController: NSHostingController(rootView: LinkRoutingSettings(router: self)))
            window.title = "Link Routing"
            window.styleMask = [.titled, .closable]
            window.isReleasedWhenClosed = false
            window.delegate = self
            window.center()
            settings = window
        }
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        settings?.makeKeyAndOrderFront(nil)
    }

    func closeSettings() {
        edit = nil
        settings?.close()
    }

    func windowDidBecomeKey(_ notification: Notification) {
        if notification.object as? NSWindow === settings { reload() }
    }

    func windowWillClose(_ notification: Notification) {
        guard let window = notification.object as? NSWindow else { return }
        if window === picker {
            picker = nil
            DispatchQueue.main.async { self.openNext() }
        } else if window === settings {
            settings = nil
            edit = nil
            issue = nil
            hideDockIfWindowsClosed()
        }
    }

    func reload() {
        profiles = orderedProfiles()
        do {
            routes = try store.read()
            unreadable = false
        } catch {
            routes = LinkRoutes()
            unreadable = true
        }
        handledSchemes = Self.schemes(for: Bundle.main.bundleURL)
    }

    @discardableResult
    func save(_ newRoutes: LinkRoutes) -> Bool {
        do {
            try store.save(newRoutes, replacing: routes)
            routes = newRoutes
            issue = nil
            return true
        } catch LinkRouteStore.Failure.changed {
            reload()
            issue = "Rules changed. Check the latest rules and try again."
        } catch {
            issue = "Couldn’t save routes.json. Check the file and try again."
        }
        return false
    }

    // MARK: Default browser

    private static func schemes(for app: URL) -> Set<String> {
        Set(["http", "https"].filter { scheme in
            let probe = URL(string: "\(scheme)://example.invalid/")!
            return NSWorkspace.shared.urlForApplication(toOpen: probe)?.standardizedFileURL.path == app.standardizedFileURL.path
        })
    }

    /// Only called from one of the explicit default-browser buttons in Settings.
    func requestDefault(useChrome: Bool) {
        guard !changingDefault else { return }
        let chrome = NSWorkspace.shared.urlForApplication(withBundleIdentifier: chromeBundleID)
        guard let app = useChrome ? chrome : Bundle.main.bundleURL else {
            issue = "Couldn’t find Google Chrome."
            return
        }
        issue = nil
        changingDefault = true
        Task {
            defer {
                changingDefault = false
                handledSchemes = Self.schemes(for: Bundle.main.bundleURL)
            }
            do {
                // macOS may update both schemes in response to the first request.
                for scheme in ["https", "http"] where !Self.schemes(for: app).contains(scheme) {
                    try await NSWorkspace.shared.setDefaultApplication(at: app, toOpenURLsWithScheme: scheme)
                }
                if Self.schemes(for: app).count != 2 { throw CocoaError(.userCancelled) }
            } catch {
                issue = "The default browser change wasn’t completed. Check System Settings → Desktop & Dock."
            }
        }
    }

    // MARK: Context menu

    func addRuleForCurrentSite(to profile: Profile) {
        Task {
            do {
                let host = try await currentSite()
                openSettings()
                guard !unreadable, edit == nil, profiles.contains(where: { $0.dir == profile.dir }) else { return }
                let old = routes.rules.first { $0.pattern.text == host }
                edit = LinkRuleDraft(original: old, pattern: host, dir: profile.dir)
            } catch {
                let alert = NSAlert()
                alert.messageText = "Couldn’t identify the current site"
                alert.informativeText = (error as? TabError)?.message ??
                    "Open a regular HTTP or HTTPS page in Chrome and try again."
                NSApp.activate(ignoringOtherApps: true)
                alert.runModal()
            }
        }
    }

    private func currentSite() async throws -> String {
        guard let chrome = chromeApp(), chrome.isActive else { throw TabError.unavailable }
        let before = try ChromeWindows(chrome)
        guard let index = before.focusedIndex, let source = before.focused, let dir = before.focusedDir else {
            throw TabError.incomplete
        }
        let ax = before.descriptions
        let host = try await ChromeAutomation.shared.run(pid: chrome.processIdentifier) { browser in
            let map = try WindowMap(ax: ax, windows: browser.windows())
            let window = try map.window(at: index)
            let capture = try WindowCapture(window, from: browser)
            guard let tab = capture.tabs.first(where: { $0.id == window.activeTabID }),
                  let url = URL(string: tab.url), let link = WebLink(url) else { throw URLError(.badURL) }
            guard try browser.windows().contains(window),
                  try browser.tabs(in: window.id).contains(tab) else { throw TabError.changed }
            return link.host
        }
        let current = try ChromeWindows(chrome)
        guard chrome.isActive, let focused = current.focused, CFEqual(source, focused),
              before.unchanged(in: current, for: dir) else { throw TabError.changed }
        return host
    }
}

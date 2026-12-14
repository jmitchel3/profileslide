import Cocoa
import ApplicationServices

let chromeBundleID = "com.google.Chrome"

let systemWide = AXUIElementCreateSystemWide()

func attr(_ e: AXUIElement, _ a: String) -> AnyObject? {
    var v: AnyObject?
    return AXUIElementCopyAttributeValue(e, a as CFString, &v) == .success ? v : nil
}

func element(_ e: AXUIElement, _ a: String) -> AXUIElement? {
    guard let v = attr(e, a), CFGetTypeID(v) == AXUIElementGetTypeID() else { return nil }
    return (v as! AXUIElement)
}

func str(_ e: AXUIElement, _ a: String) -> String? { attr(e, a) as? String }
func role(_ e: AXUIElement) -> String? { str(e, kAXRoleAttribute) }
func children(_ e: AXUIElement) -> [AXUIElement] { (attr(e, kAXChildrenAttribute) as? [AXUIElement]) ?? [] }

func frame(_ e: AXUIElement) -> CGRect? {
    guard let p = attr(e, kAXPositionAttribute), let s = attr(e, kAXSizeAttribute) else { return nil }
    var pt = CGPoint.zero, sz = CGSize.zero
    AXValueGetValue(p as! AXValue, .cgPoint, &pt)
    AXValueGetValue(s as! AXValue, .cgSize, &sz)
    return CGRect(origin: pt, size: sz)
}

func isFullscreen(_ window: AXUIElement) -> Bool {
    (attr(window, "AXFullScreen") as? Bool) == true
}

func setWindowFrame(_ window: AXUIElement, to rect: CGRect) {
    var pos = rect.origin, size = rect.size
    if let pv = AXValueCreate(.cgPoint, &pos) {
        AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, pv)
    }
    if let sv = AXValueCreate(.cgSize, &size) {
        AXUIElementSetAttributeValue(window, kAXSizeAttribute as CFString, sv)
    }
}

/// Converts NSScreen frames (bottom-left origin) to AX top-left coordinates.
func axScreenRects() -> [CGRect] {
    let primaryHeight = NSScreen.screens.first?.frame.height ?? 0
    return NSScreen.screens.map { s in
        CGRect(x: s.frame.minX, y: primaryHeight - s.frame.maxY, width: s.frame.width, height: s.frame.height)
    }
}

/// The user's Chrome. Automation tools (Puppeteer, agent-browser) run headless Chrome under the same
/// bundle ID, and LaunchServices may list them first, so taking `.first` latches onto a process that
/// never activates after the real Chrome restarts or updates.
func chromeApp() -> NSRunningApplication? {
    let apps = NSRunningApplication.runningApplications(withBundleIdentifier: chromeBundleID)
    let pick = pickChromeIndex(apps.map {
        ChromeCandidate(regular: $0.activationPolicy == .regular, active: $0.isActive, terminated: $0.isTerminated)
    })
    return pick.map { apps[$0] }
}

func chromeAX(_ chrome: NSRunningApplication) -> AXUIElement {
    let app = AXUIElementCreateApplication(chrome.processIdentifier)
    AXUIElementSetMessagingTimeout(app, 0.25)
    return app
}

func standardWindows(_ app: AXUIElement) -> [AXUIElement] {
    ((attr(app, kAXWindowsAttribute) as? [AXUIElement]) ?? []).filter {
        str($0, kAXSubroleAttribute) == kAXStandardWindowSubrole
    }
}

func profileWindows(_ app: AXUIElement, for dir: String, excluding existing: [AXUIElement] = []) -> [AXUIElement] {
    let profiles = loadProfiles()
    return standardWindows(app).filter { window in
        !existing.contains { CFEqual($0, window) } &&
            profileDir(forWindowTitle: str(window, kAXTitleAttribute) ?? "", profiles) == dir
    }
}

struct WindowProfiles {
    var openDirs = Set<String>()
    var focusedDir: String?

    init() {}

    init(app: AXUIElement, focused: AXUIElement?, profiles: [Profile]) {
        for window in standardWindows(app) {
            guard let title = str(window, kAXTitleAttribute),
                  let dir = profileDir(forWindowTitle: title, profiles) else { continue }
            openDirs.insert(dir)
            if let focused, CFEqual(focused, window) { focusedDir = dir }
        }
    }
}

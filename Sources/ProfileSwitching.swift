import Cocoa

func switchProfile(direction: Int) {
    guard let chrome = chromeApp(), chrome.isActive else { return }
    let focused = element(chromeAX(chrome), kAXFocusedWindowAttribute)
        .flatMap { str($0, kAXTitleAttribute) }
        .flatMap { profileDir(forWindowTitle: $0, loadProfiles()) }
    let profiles = orderedProfiles()
    let pending = OpenPrompt.shared.profile?.dir ?? pendingOpen.activeDir
    guard let index = adjacentProfileIndex(in: profiles, direction: direction,
                                          pending: pending, focused: focused) else { return }
    selectProfile(at: index, in: profiles)
}

/// Opens a profile directly inside the running Chrome process by invoking its Profiles menu item
/// via Accessibility, avoiding any subprocess spawn or LaunchServices delay.
func openViaChromeProfilesMenu(_ target: Profile, in app: AXUIElement, allProfiles: [Profile]) -> Bool {
    guard let expectedTitle = uniqueProfileMenuTitle(for: target, in: allProfiles),
          let menuBar = element(app, kAXMenuBarAttribute) else { return false }
    let topItems = children(menuBar)
    let knownTitles = Set(allProfiles.map { $0.windowName(in: allProfiles) })

    func submenu(of barItem: AXUIElement) -> AXUIElement? {
        children(barItem).first { role($0) == kAXMenuRole } ?? children(barItem).first
    }

    // Fast path: English Chrome titles the menu "Profiles" (historically "People").
    var candidateMenus: [AXUIElement] = []
    for item in topItems {
        let title = str(item, kAXTitleAttribute) ?? ""
        if title == "Profiles" || title == "People", let menu = submenu(of: item) {
            candidateMenus.append(menu)
        }
    }
    // Locale-independent fallback: find the menu containing known profile titles.
    if candidateMenus.isEmpty {
        let minMatches = min(2, knownTitles.count)
        for item in topItems.dropFirst(2) {
            guard let menu = submenu(of: item) else { continue }
            let count = children(menu).reduce(0) { acc, sub in
                guard let t = str(sub, kAXTitleAttribute), knownTitles.contains(t) else { return acc }
                return acc + 1
            }
            if count >= minMatches {
                candidateMenus.append(menu)
                break
            }
        }
    }

    for menu in candidateMenus {
        let matching = children(menu).filter { item in
            str(item, kAXTitleAttribute) == expectedTitle &&
                (attr(item, kAXEnabledAttribute) as? Bool) != false
        }
        guard matching.count == 1, let item = matching.first else { continue }
        // If already checked (e.g. 0-window edge case where Chrome thinks this profile is active),
        // fall back to launching via executable so Chrome always creates a window.
        let mark = str(item, kAXMenuItemMarkCharAttribute) ?? ""
        guard mark.isEmpty else { return false }
        return AXUIElementPerformAction(item, kAXPressAction as CFString) == .success
    }
    return false
}

/// Launches a Chrome profile (and optional URLs). When Chrome is already running, invokes Chrome's
/// executable directly so it hands off over Chrome's SingletonSocket without LaunchServices `-n`
/// overhead, Dock bounce, or focus flicker.
@discardableResult
func launchChromeProfile(dir: String, urls: [String] = [], chrome: NSRunningApplication? = chromeApp(),
                         onExit: (@MainActor @Sendable (Bool) -> Void)? = nil) -> Bool {
    let p = Process()
    if let chrome, let execURL = chrome.executableURL {
        p.executableURL = execURL
        p.arguments = ["--profile-directory=\(dir)"] + urls
    } else {
        p.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        p.arguments = ["-b", chromeBundleID, "--args", "--profile-directory=\(dir)"] + urls
    }
    p.standardOutput = FileHandle.nullDevice
    p.standardError = FileHandle.nullDevice
    p.terminationHandler = { proc in
        let status = proc.terminationStatus
        DispatchQueue.main.async {
            if status != 0 { log("Chrome launcher exited with status \(status)") }
            onExit?(status == 0)
        }
    }
    do {
        try p.run()
        return true
    } catch {
        log("could not launch Chrome")
        return false
    }
}

func activateProfile(_ target: Profile, ifClosed: ClosedProfileAction = .open, allowLaunchChrome: Bool = false) {
    guard let chrome = chromeApp() else {
        if allowLaunchChrome && !pendingOpen.refocusPendingOpen(for: target.dir, hasExistingWindow: false) {
            openProfileWindow(target)
        }
        return
    }
    let app = chromeAX(chrome)
    let sourceWindow = element(app, kAXFocusedWindowAttribute)
    let sourceFrame = sourceWindow.flatMap(frame)

    // Windows come front-to-back, so the first match is the most recently used.
    let matches = profileWindows(app, for: target.dir)
    let prompt = OpenPrompt.shared
    if pendingOpen.refocusPendingOpen(for: target.dir, hasExistingWindow: !matches.isEmpty) {
        if prompt.isVisible { prompt.dismiss() }
        log("ignored duplicate open")
        let visibleProfiles = orderedProfiles()
        var openDirs = openProfileDirs()
        openDirs.insert(target.dir)
        SwitchHUD.shared.show(profile: target, profiles: visibleProfiles, openDirs: openDirs,
                              subtitle: "Opening…", over: sourceFrame)
        return
    }
    pendingOpen.cancelFocus(unless: target.dir)
    if matches.isEmpty, case .ask(let shortcut) = ifClosed {
        performSwitchHaptic()
        prompt.show(target, shortcut: shortcut, over: sourceFrame)
        return
    }
    if prompt.isVisible { prompt.dismiss() }
    snapshotSessionsIfNeeded() // save the tabs of the profile being left
    SetupGuide.shared.willSwitch(to: target.dir, in: app)
    let visible = matches.first { (attr($0, kAXMinimizedAttribute) as? Bool) != true }
    guard let w = visible ?? matches.first else { openProfileWindow(target); return }
    pendingOpen.acknowledgeArrival(for: target.dir)

    let wasMinimized = (attr(w, kAXMinimizedAttribute) as? Bool) == true
    if wasMinimized {
        AXUIElementSetAttributeValue(w, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
    }

    // Unified Window Mode: match incoming window frame on the same display for an Arc-like single-browser feel.
    let prefs = preferences()
    var hudFrame = frame(w) ?? sourceFrame
    if prefs.syncWindowFrame,
       let srcWin = sourceWindow,
       !CFEqual(srcWin, w),
       let srcFrame = sourceFrame,
       let dstFrame = frame(w),
       shouldSyncWindowFrame(source: srcFrame, target: dstFrame, screens: axScreenRects(),
                             sourceFullscreen: isFullscreen(srcWin), targetFullscreen: isFullscreen(w),
                             targetMinimized: wasMinimized) {
        setWindowFrame(w, to: srcFrame)
        hudFrame = srcFrame
    }

    AXUIElementSetAttributeValue(w, kAXMainAttribute as CFString, kCFBooleanTrue)
    AXUIElementPerformAction(w, kAXRaiseAction as CFString)
    chrome.activate()
    performSwitchHaptic()
    log("switched profile")

    let visibleProfiles = orderedProfiles()
    var openDirs = WindowProfiles(app: app, focused: w, profiles: orderedProfiles(includeHidden: true)).openDirs
    openDirs.insert(target.dir)
    SwitchHUD.shared.show(profile: target, profiles: visibleProfiles, openDirs: openDirs, over: hudFrame)
    overlay?.flash(name: target.name)
    MenuBarController.shared.updateButton(focusedProfile: target)
}

/// Opens a window for a profile with none, then aligns and focuses it.
func openProfileWindow(_ target: Profile) {
    let chrome = chromeApp()
    let app = chrome.map(chromeAX)
    let sourceWindow = app.flatMap { element($0, kAXFocusedWindowAttribute) }
    let sourceFrame = sourceWindow.flatMap(frame)
    let sourceFullscreen = sourceWindow.map(isFullscreen) ?? false
    let alignTarget = (preferences().syncWindowFrame && !sourceFullscreen) ? sourceFrame : nil
    let allProfiles = orderedProfiles(includeHidden: true)
    let before = app.map(standardWindows) ?? []
    let plan: LaunchPlan
    do {
        plan = try LaunchPlan(profile: target, saved: SessionStore.shared.read()[target.dir])
    } catch {
        SwitchHUD.shared.show(profile: target, profiles: allProfiles, openDirs: openProfileDirs(),
                              subtitle: "Couldn’t read saved tabs.", over: sourceFrame, isError: true)
        return
    }
    let urls = plan.urls
    let attempt = pendingOpen.watch(target: target, in: app, excluding: before,
                                    referenceFrame: alignTarget, waking: plan.waking)

    var openedViaMenu = false
    if let app, urls.isEmpty {
        openedViaMenu = openViaChromeProfilesMenu(target, in: app, allProfiles: allProfiles)
    }
    if !openedViaMenu {
        if !urls.isEmpty { log("  with \(urls.count) tab(s) (\(target.settings.opens.rawValue))") }
        let dir = target.dir
        let failed: @MainActor @Sendable () -> Void = {
            let shouldNotify = pendingOpen.activeDir == dir
            guard pendingOpen.clear(dir: dir, id: attempt), shouldNotify else { return }
            SwitchHUD.shared.show(profile: target, profiles: allProfiles, openDirs: openProfileDirs(),
                                  subtitle: "Chrome couldn’t start. Saved tabs kept.", over: sourceFrame, isError: true)
        }
        let ok = launchChromeProfile(dir: dir, urls: urls, chrome: chrome) { success in
            if !success { failed() }
        }
        guard ok else { failed(); return }
    }

    performSwitchHaptic()
    log("opening window via \(openedViaMenu ? "Profiles menu" : (chrome != nil ? "Chrome executable" : "open"))")

    let visibleProfiles = allProfiles.filter { !$0.settings.hidden }
    var openDirs = Set(before.compactMap { w in
        str(w, kAXTitleAttribute).flatMap { profileDir(forWindowTitle: $0, allProfiles) }
    })
    openDirs.insert(target.dir)
    SwitchHUD.shared.show(profile: target, profiles: visibleProfiles, openDirs: openDirs,
                          subtitle: urls.isEmpty ? "Opening…" : "Opening \(urls.count) tab\(urls.count == 1 ? "" : "s")…",
                          over: sourceFrame)
    overlay?.flash(name: target.name)
    MenuBarController.shared.updateButton(focusedProfile: target)
}

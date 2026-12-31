import SwiftUI

let themesDir = appSupportDir.appendingPathComponent("themes", isDirectory: true)

extension ProfileTheme {
    nonisolated init?(_ color: NSColor?) {
        guard let c = color?.usingColorSpace(.sRGB) else { return nil }
        let v = [c.redComponent, c.greenComponent, c.blueComponent].map { Int((min(1, max(0, $0)) * 255).rounded()) }
        self.init(rgb: v[0] << 16 | v[1] << 8 | v[2])
    }

    var color: Color {
        Color(.sRGB, red: Double(rgb >> 16) / 255, green: Double(rgb >> 8 & 255) / 255, blue: Double(rgb & 255) / 255)
    }
}

// SwiftUI views have a method named overlay.
private func refreshDots() { overlay?.refresh() }

/// Opens one of Chrome's own pages in a window that is certain to belong to this profile.
private func openChromePage(_ url: String, for dir: String) async throws -> (NSRunningApplication, AXUIElement) {
    guard let chrome = chromeApp() else { throw TabError.unavailable }
    let windows = try ChromeWindows(chrome)
    guard let index = windows.descriptions.firstIndex(where: { $0.dir == dir }) else { throw TabError.incomplete }
    let ax = windows.descriptions
    try await ChromeAutomation.shared.run(pid: chrome.processIdentifier) { browser in
        let window = try WindowMap(ax: ax, windows: browser.windows()).window(at: index)
        try Task.checkCancellation()
        try browser.openTab(url, in: window.id)
    }
    try Task.checkCancellation()
    AXUIElementSetAttributeValue(windows.elements[index], kAXMainAttribute as CFString, kCFBooleanTrue)
    AXUIElementPerformAction(windows.elements[index], kAXRaiseAction as CFString)
    chrome.activate()
    return (chrome, windows.elements[index])
}

/// Wait briefly for the new tab's Accessibility tree. A focus change, an
/// ambiguous profile or an unrecognized control leaves the last step to the user.
private func resetChromeTheme(for dir: String) async throws -> Bool {
    let (chrome, window) = try await openChromePage(ChromeThemeReset.appearance, for: dir)
    let app = chromeAX(chrome)
    func stillSelected() -> Bool {
        guard !Task.isCancelled, chrome.isActive, !chrome.isTerminated,
              let focused = element(app, kAXFocusedWindowAttribute), CFEqual(focused, window),
              let title = str(focused, kAXTitleAttribute) else { return false }
        return profileDir(forWindowTitle: title, loadProfiles()) == dir
    }
    for delay in [300, 450, 750] {
        try await Task.sleep(for: .milliseconds(delay))
        guard stillSelected() else { return false }
        if ChromeThemeReset.press(in: window, stillSelected: stillSelected) { return true }
    }
    return false
}

/// Colors the profile's Chrome windows. Chrome requires the user to load the theme.
struct ProfileThemeSection: View {
    let row: SettingsModel.Row
    @State private var chosen: ProfileTheme?
    @State private var installing = false
    @State private var resetting = false
    @State private var confirmReset = false
    @State private var pageTask: Task<Void, Never>?
    @State private var themeState = ProfileCatalog.ThemeState.unknown
    /// The theme in place when the install began, to notice Chrome loading a different one.
    @State private var previous: ProfileTheme?
    @State private var isOpen = false
    @State private var message: String?

    private var installed: ProfileTheme? {
        guard case .installed(let theme) = themeState else { return nil }
        return theme
    }

    private var status: String {
        switch themeState {
        case .installed(let theme): theme.map { "Installed theme: \($0.name)" } ?? "Chrome theme installed"
        case .chromeColor: "Custom Chrome color"
        case .chromeDefault: "Chrome default"
        case .unknown: "Chrome appearance"
        }
    }

    /// Starts with the profile's own color if it isn't a preset: a custom theme, or the color picked in Chrome.
    private var swatches: [(name: String, theme: ProfileTheme)] {
        guard let current = ProfileTheme(row.color),
              !ProfileTheme.presets.contains(where: { $0.theme == current }) else { return ProfileTheme.presets }
        return [("Current color", current)] + ProfileTheme.presets
    }

    var body: some View {
        Section {
            HStack(spacing: 9) {
                ForEach(swatches, id: \.name) { preset in
                    Button { choose(preset.theme) } label: {
                        Circle().fill(preset.theme.color).frame(width: 22, height: 22)
                            .padding(3)
                            .overlay(Circle().strokeBorder(Color.primary, lineWidth: (chosen ?? installed) == preset.theme ? 2 : 0))
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .help(preset.name)
                    .accessibilityLabel(preset.name)
                    .accessibilityAddTraits((chosen ?? installed) == preset.theme ? .isSelected : [])
                }
                Spacer()
                ColorPicker("Custom color", selection: Binding(
                    get: { (chosen ?? installed ?? swatches[0].theme).color },
                    set: { if let theme = ProfileTheme(NSColor($0)) { choose(theme) } }
                ), supportsOpacity: false)
                .labelsHidden()
                .help("Custom color")
            }
            if let chosen, chosen != installed {
                if installing {
                    VStack(alignment: .leading, spacing: 5) {
                        Text("On Chrome’s Extensions page:").fontWeight(.medium)
                        Text("1. Turn on Developer mode, at the top right.")
                        Text("2. Choose Load unpacked.")
                        Text("3. Press ⇧⌘G, paste, and press Return. Check that the folder is “\(chosen.folderName)”, then choose Select.")
                    }
                    HStack {
                        Text("Waiting for Chrome. This can take a few seconds after you finish.")
                            .font(.caption).foregroundStyle(.secondary)
                        Spacer()
                        Button("Copy Path Again") { copyPath(chosen) }
                    }
                } else {
                    HStack {
                        Text(isOpen ? "Copies the theme’s folder path and opens Chrome’s Extensions page." : "Open this profile to install the theme.")
                            .font(.caption).foregroundStyle(.secondary)
                        Spacer()
                        if isOpen {
                            Button("Install Theme…") { install(chosen) }
                        } else {
                            Button("Open Profile") { openProfile() }
                        }
                    }
                }
            }
            HStack {
                if resetting {
                    Text("Checking Chrome’s appearance…")
                    Spacer()
                    Button("Stop Checking") { stopWaiting(); message = nil }
                } else {
                    Text(status)
                    Spacer()
                    if isOpen {
                        Button("Reset Theme…") { confirmReset = true }
                            .help("Restore Chrome’s default theme for this profile")
                    } else if chosen == nil || chosen == installed {
                        Button("Open Profile to Reset…") { openProfile() }
                    }
                }
            }
            if let message { Text(message).font(.caption).foregroundStyle(.secondary) }
        } header: {
            Text("Window Color")
        } footer: {
            Text("A theme colors this profile’s windows, tab sidebar and dot. Reset Theme restores Chrome’s default appearance.")
        }
        .alert("Reset the theme for \(row.name)?", isPresented: $confirmReset) {
            Button("Reset Theme") { resetTheme() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Chrome will remove this profile’s theme or custom color. Its tabs and other browser settings will stay the same.")
        }
        .task {
            while !Task.isCancelled {
                refresh()
                try? await Task.sleep(for: .seconds(1))
            }
        }
        .onDisappear { stopWaiting() }
    }

    private func choose(_ theme: ProfileTheme) {
        guard theme != chosen else { return }
        chosen = theme
        message = nil
        stopWaiting()
    }

    private func stopWaiting() {
        pageTask?.cancel()
        pageTask = nil
        installing = false
        resetting = false
        settingsWindow?.level = .normal
    }

    private func refresh() {
        isOpen = openProfileDirs().contains(row.id)
        let current = catalog.refreshTheme(row.id)
        let wasCustomized = themeState != .chromeDefault && themeState != .unknown
        themeState = current.state
        if installing, let chosen {
            if installed == chosen {
                stopWaiting()
                self.chosen = nil
                message = "Theme installed."
            } else if let installed, installed != previous {
                previous = installed
                copyPath(chosen)
                message = "Chrome loaded \(installed.name) instead of \(chosen.name). The path is copied again, so repeat steps 2 and 3."
            }
        } else if resetting, current.state == .chromeDefault, wasCustomized || message != nil {
            stopWaiting()
            message = "Theme reset to Chrome’s default."
        }
        guard current.color != row.color else { return }
        settingsModel?.reload()
        refreshDots()
    }

    private func openProfile() {
        guard let profile = orderedProfiles(includeHidden: true).first(where: { $0.dir == row.id }) else { return }
        activateProfile(profile, allowLaunchChrome: true)
    }

    private func copyPath(_ theme: ProfileTheme) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(theme.folder(in: themesDir).path, forType: .string)
    }

    private func install(_ theme: ProfileTheme) {
        message = nil
        do { try theme.writeWithPresets(in: themesDir) } catch {
            message = "Couldn’t save the theme."
            return
        }
        copyPath(theme)
        previous = installed
        stopWaiting()
        installing = true
        settingsWindow?.level = .floating
        pageTask = Task { @MainActor in
            do { _ = try await openChromePage("chrome://extensions", for: row.id) } catch {
                if !Task.isCancelled { message = "In this profile, go to chrome://extensions." }
            }
        }
    }

    private func resetTheme() {
        stopWaiting()
        chosen = nil
        message = nil
        resetting = true
        settingsWindow?.level = .floating
        pageTask = Task { @MainActor in
            do {
                let pressed = try await resetChromeTheme(for: row.id)
                try Task.checkCancellation()
                if pressed {
                    // Chrome writes Preferences asynchronously. Never announce
                    // success just because the Accessibility action succeeded.
                    try await Task.sleep(for: .seconds(6))
                }
                refresh()
                guard resetting else { return }
                if themeState == .chromeDefault {
                    stopWaiting()
                    message = "Chrome reports its default theme."
                } else {
                    message = "In Chrome’s Appearance settings, choose Reset to default next to Theme."
                }
            } catch {
                guard !Task.isCancelled else { return }
                message = "In this profile, open chrome://settings/appearance and choose Reset to default next to Theme."
            }
        }
    }
}

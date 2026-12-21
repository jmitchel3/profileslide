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

/// Opens chrome://extensions in a window that is certain to belong to this profile.
func openExtensionsPage(for dir: String) async throws {
    guard let chrome = chromeApp() else { throw TabError.unavailable }
    let windows = try ChromeWindows(chrome)
    guard let index = windows.descriptions.firstIndex(where: { $0.dir == dir }) else { throw TabError.incomplete }
    let ax = windows.descriptions
    try await ChromeAutomation.shared.run(pid: chrome.processIdentifier) { browser in
        let window = try WindowMap(ax: ax, windows: browser.windows()).window(at: index)
        try browser.openTab("chrome://extensions/", in: window.id)
    }
    AXUIElementSetAttributeValue(windows.elements[index], kAXMainAttribute as CFString, kCFBooleanTrue)
    AXUIElementPerformAction(windows.elements[index], kAXRaiseAction as CFString)
    chrome.activate()
}

/// Colors the profile's Chrome windows. Chrome requires the user to load the theme.
struct ProfileThemeSection: View {
    let row: SettingsModel.Row
    @State private var chosen: ProfileTheme?
    @State private var installing = false
    @State private var isOpen = false
    @State private var installed: ProfileTheme?
    @State private var message: String?

    /// Starts with the color picked in Chrome, which Chrome itself only shows as a pale tint.
    private var swatches: [(name: String, theme: ProfileTheme)] {
        guard installed == nil, let current = ProfileTheme(row.color),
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
                        Text("3. Press ⇧⌘G, paste, and press Return. Then choose Select.")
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
            if let message { Text(message).font(.caption).foregroundStyle(.secondary) }
        } header: {
            Text("Window Color")
        } footer: {
            Text("Optional. Colors this profile’s windows, tab sidebar and dot. To go back, choose a color or reset the theme in Chrome’s Customize Chrome panel.")
        }
        .task {
            while !Task.isCancelled {
                refresh()
                try? await Task.sleep(for: .seconds(1))
            }
        }
        .onDisappear { setInstalling(false) }
    }

    private func choose(_ theme: ProfileTheme) {
        guard theme != chosen else { return }
        chosen = theme
        message = nil
        setInstalling(false)
    }

    /// Keep the steps in view while Chrome is in front.
    private func setInstalling(_ value: Bool) {
        installing = value
        settingsWindow?.level = value ? .floating : .normal
    }

    private func refresh() {
        isOpen = openProfileDirs().contains(row.id)
        let color = catalog.refreshThemeColor(row.id)
        installed = catalog.installedTheme(row.id)
        if installing, installed == chosen {
            setInstalling(false)
            message = "Theme installed."
        }
        guard color != row.color else { return }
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
        do { _ = try theme.write(in: themesDir) } catch {
            message = "Couldn’t save the theme."
            return
        }
        copyPath(theme)
        setInstalling(true)
        Task { @MainActor in
            do { try await openExtensionsPage(for: row.id) } catch {
                message = "Couldn’t open the page. In this profile, go to chrome://extensions."
            }
        }
    }
}

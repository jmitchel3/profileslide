// Settings window in the style of macOS System Settings.
// Opened by launching the app again or right-clicking the profile dots.

import SwiftUI
import ServiceManagement

let appDisplayName = "ProfileSlide"

final class SettingsModel: ObservableObject {
    struct Row: Identifiable, Equatable {
        let id: String // profile directory
        let name: String
        let email: String
        let color: NSColor?
        var emoji: String
        var hidden: Bool
        var keepAwake: Bool
        var opens: OpenMode
        var pages: [String]
    }

    @Published var rows: [Row] = [] { didSet { if !loading { save() } } }
    @Published var prefs = AppPreferences() {
        didSet {
            if !loading {
                save()
                MenuBarController.shared.syncVisibility()
                overlay?.refresh()
            }
        }
    }

    var shortcutLabels: [String: String] {
        var labels: [String: String] = [:]
        for (i, row) in rows.filter({ !$0.hidden }).enumerated() {
            labels[row.id] = prefs.shortcuts.profileKey(dir: row.id, index: i)?.label
        }
        return labels
    }

    @Published var sidebarMissing = false
    @Published var accessibilityAllowed = AXIsProcessTrusted()
    @Published var profilesBlocked = false
    @Published var launchAtLogin = SMAppService.mainApp.status == .enabled {
        didSet {
            guard launchAtLogin != (SMAppService.mainApp.status == .enabled) else { return }
            do {
                if launchAtLogin { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            } catch {
                log("launch at login change failed")
                launchAtLogin = SMAppService.mainApp.status == .enabled
            }
        }
    }
    @Published var saveFailed = false
    private var loading = false
    private var unmatchedEntries: [ConfigEntry] = []

    init() { reload() }

    func reload() {
        loading = true
        defer { loading = false }
        let all = orderedProfiles(includeHidden: true)
        profilesBlocked = catalog.accessBlocked
        unmatchedEntries = catalog.configEntries().filter { $0.profile(in: all) == nil }
        rows = all.map { p in
            let e = p.settings
            return Row(id: p.dir, name: p.name, email: p.email, color: p.color,
                       emoji: e.emoji, hidden: e.hidden, keepAwake: e.keepAwake,
                       opens: e.opens, pages: e.pages)
        }
        prefs = preferences()
        launchAtLogin = SMAppService.mainApp.status == .enabled
        accessibilityAllowed = AXIsProcessTrusted()
        sidebarMissing = overlay?.sidebarMissing ?? false
    }

    func save() {
        let list = rows.map { row in
            let pages = row.pages.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty && $0 != "https://" }
            return ConfigEntry(dir: row.id, emoji: row.emoji, hidden: row.hidden, keepAwake: row.keepAwake,
                               opens: row.opens, pages: pages)
        } + unmatchedEntries
        resetIdleTimers()
        do {
            try catalog.save(preferences: prefs, entries: list)
            saveFailed = false
        } catch {
            saveFailed = true
        }
    }
}

// MARK: Views

struct AppIconTile: View {
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(LinearGradient(colors: [Color(red: 0.36, green: 0.55, blue: 1.0), Color(red: 0.33, green: 0.30, blue: 0.92)],
                                     startPoint: .top, endPoint: .bottom))
            Image(systemName: "hand.draw.fill")
                .font(.system(size: 21, weight: .semibold))
                .foregroundStyle(.white)
        }
        .frame(width: 42, height: 42)
        .shadow(color: .black.opacity(0.12), radius: 1, y: 1)
    }
}

/// Rounded-square tile in the profile's theme color, like System Settings icons.
struct ProfileTile: View {
    let color: NSColor?
    let emoji: String
    var size: CGFloat = 28

    var body: some View {
        let base = Color(nsColor: color ?? .systemGray)
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.25, style: .continuous)
                .fill(LinearGradient(colors: [base.opacity(0.75), base], startPoint: .top, endPoint: .bottom))
            if emoji.isEmpty {
                Circle().fill(.white.opacity(0.9)).frame(width: size * 0.28, height: size * 0.28)
            } else {
                Text(emoji).font(.system(size: size * 0.57))
            }
        }
        .frame(width: size, height: size)
    }
}

let suggestedEmoji = ["🎮", "🖥️", "🚀", "🌶️", "🎬", "🪐", "💼", "🏠",
                      "🎓", "💻", "📚", "🧪", "🎨", "🎧", "🛒", "💰",
                      "❤️", "⭐️", "🔥", "🌊", "🌲", "☕️", "✈️", "⚽️"]

struct EmojiPicker: View {
    @Binding var emoji: String
    @Binding var isPresented: Bool
    private let columns = Array(repeating: GridItem(.fixed(30), spacing: 4), count: 8)

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            LazyVGrid(columns: columns, spacing: 4) {
                ForEach(suggestedEmoji, id: \.self) { e in
                    Button {
                        emoji = e; isPresented = false
                    } label: {
                        Text(e).font(.system(size: 19))
                            .frame(width: 30, height: 30)
                            .background(RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(emoji == e ? Color.accentColor.opacity(0.22) : .clear))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            Divider()
            HStack(spacing: 8) {
                TextField("Other", text: $emoji)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 64)
                    .multilineTextAlignment(.center)
                    .onChange(of: emoji) { _, v in
                        if v.count > 1 { emoji = String(v.suffix(1)) }
                    }
                Button {
                    NSApp.orderFrontCharacterPalette(nil)
                } label: {
                    Image(systemName: "face.smiling")
                }
                .help("Emoji & Symbols")
                Spacer()
                Button("Use Dot") { emoji = ""; isPresented = false }
            }
        }
        .padding(12)
        .frame(width: 284)
    }
}

struct ProfileRow: View {
    @Binding var row: SettingsModel.Row
    var shortcut: String?
    var onDetails: () -> Void = {}
    @State private var picking = false

    var body: some View {
        HStack(spacing: 10) {
            Button { picking = true } label: { ProfileTile(color: row.color, emoji: row.emoji) }
                .buttonStyle(.plain)
                .help("Choose an emoji")
                .popover(isPresented: $picking, arrowEdge: .bottom) {
                    EmojiPicker(emoji: $row.emoji, isPresented: $picking)
                }
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 5) {
                    Text(row.name)
                    if row.keepAwake {
                        Image(systemName: "pin.fill").font(.caption).foregroundStyle(.secondary)
                            .help("Keep awake")
                    }
                }
                if !row.email.isEmpty {
                    Text(row.email).font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer()
            Button(action: onDetails) {
                Image(systemName: "paintpalette").foregroundStyle(.secondary).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Choose a window color or reset the theme")
            .accessibilityLabel("Window color for \(row.name)")
            Button(action: onDetails) {
                HStack(spacing: 3) {
                    Text(row.opens.title)
                    Image(systemName: "chevron.right").font(.caption.weight(.semibold))
                }
                .font(.callout).foregroundStyle(.secondary)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Choose what this profile opens with")
            if let shortcut {
                Text(shortcut)
                    .font(.callout.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(Color.secondary.opacity(0.12)))
            }
            Toggle("Show", isOn: Binding(get: { !row.hidden }, set: { row.hidden = !$0 }))
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
            Image(systemName: "line.3.horizontal")
                .foregroundStyle(.tertiary)
                .help("Drag to reorder")
        }
        .padding(.vertical, 2)
        .opacity(row.hidden ? 0.55 : 1)
        .contentShape(Rectangle())
    }
}

/// Live reordering: rows swap places as a dragged row passes over them.
struct RowDropDelegate: DropDelegate {
    let target: String
    @Binding var dragging: String?
    let model: SettingsModel

    func dropEntered(info: DropInfo) {
        guard let d = dragging, d != target,
              let from = model.rows.firstIndex(where: { $0.id == d }),
              let to = model.rows.firstIndex(where: { $0.id == target }) else { return }
        withAnimation(.easeInOut(duration: 0.15)) {
            model.rows.move(fromOffsets: IndexSet(integer: from), toOffset: to > from ? to + 1 : to)
        }
    }
    func dropUpdated(info: DropInfo) -> DropProposal? { DropProposal(operation: .move) }
    func performDrop(info: DropInfo) -> Bool { dragging = nil; return true }
}

struct SleepSettingsSection: View {
    @ObservedObject var model: SettingsModel
    @State private var pending: IdleSleepDelay?

    var body: some View {
        Section {
            Picker("Sleep idle profiles", selection: Binding(
                get: { model.prefs.idleSleep },
                set: { delay in
                    if model.prefs.idleSleep == .off && delay != .off { pending = delay }
                    else { model.prefs.idleSleep = delay }
                }
            )) {
                ForEach(IdleSleepDelay.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            .alert("Enable automatic sleep?", isPresented: Binding(
                get: { pending != nil }, set: { if !$0 { pending = nil } }
            ), presenting: pending) { delay in
                Button("Cancel", role: .cancel) {}
                Button("Enable Auto-Sleep") { model.prefs.idleSleep = delay }
            } message: { _ in
                Text("Idle background profiles will close without another prompt. Only URLs are saved. Unfinished forms, calls, media and downloads may be interrupted. Pin profiles under Keep Awake to protect them.")
            }
            if model.rows.contains(where: { !$0.hidden }) {
                DisclosureGroup("Keep Awake") {
                    ForEach($model.rows) { $row in
                        if !row.hidden {
                            Toggle(isOn: $row.keepAwake) {
                                HStack {
                                    ProfileTile(color: row.color, emoji: row.emoji, size: 22)
                                    Text(row.name)
                                    Text(row.email.isEmpty ? row.id : row.email)
                                        .foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                                }
                            }
                            .toggleStyle(.checkbox)
                        }
                    }
                }
            }
        } header: {
            Text("Profile Sleep")
        } footer: {
            Text("Automatic sleep saves URLs and closes idle profiles while Chrome is in front. Active, hidden and pinned profiles stay open, including when you use Sleep Other Profiles.")
                .font(.footnote).foregroundStyle(.secondary)
        }
    }
}

struct SettingsView: View {
    @ObservedObject var model: SettingsModel
    @State private var dragging: String?
    @State private var editing: String?
    @State private var editingShortcuts = false

    private func move(_ id: String, by delta: Int) {
        guard let i = model.rows.firstIndex(where: { $0.id == id }) else { return }
        let j = i + delta
        guard model.rows.indices.contains(j) else { return }
        withAnimation { model.rows.swapAt(i, j) }
    }

    var body: some View {
        Form {
            Section {
                HStack(spacing: 12) {
                    AppIconTile()
                    VStack(alignment: .leading, spacing: 2) {
                        Text(appDisplayName).font(.headline)
                        Text("Swipe sideways with one finger on a Magic Mouse or two on a trackpad.")
                            .font(.callout).foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 4)
            }

            Section {
                if model.saveFailed {
                    HStack {
                        Label("Couldn’t save settings.", systemImage: "exclamationmark.triangle")
                        Spacer()
                        Button("Retry") { model.save() }
                    }
                }
                let labels = model.shortcutLabels
                ForEach($model.rows) { $row in
                    ProfileRow(row: $row, shortcut: labels[row.id], onDetails: { editing = row.id })
                        .opacity(dragging == row.id ? 0.4 : 1)
                        .onDrag {
                            dragging = row.id
                            return NSItemProvider(object: row.id as NSString)
                        }
                        .onDrop(of: [.text], delegate: RowDropDelegate(target: row.id, dragging: $dragging, model: model))
                        .contextMenu {
                            Button("Move Up") { move(row.id, by: -1) }
                            Button("Move Down") { move(row.id, by: 1) }
                        }
                }
            } header: {
                Text("Profiles")
            } footer: {
                Text("Drag to reorder. Click an icon to change its emoji, or the palette to set or reset the profile’s theme. Hold ⌥ and click a dot to move the current tab to that profile. Right-click a dot to sleep or switch.")
                    .font(.footnote).foregroundStyle(.secondary)
            }

            Section {
                Toggle("Match window frame when switching", isOn: $model.prefs.syncWindowFrame)
                Toggle("Show switch banner HUD", isOn: $model.prefs.showSwitchHUD)
                Toggle("Trackpad haptic feedback", isOn: $model.prefs.hapticFeedback)
                Toggle("Ask before opening closed profiles", isOn: $model.prefs.confirmClosedProfiles)
                Picker("Swipe sensitivity", selection: $model.prefs.swipeSensitivity) {
                    ForEach(SwipeSensitivity.allCases) { Text($0.title).tag($0) }
                }
                Toggle("Reverse swipe direction", isOn: $model.prefs.reverseSwipe)
                Toggle("Swipe anywhere in the Chrome window", isOn: $model.prefs.swipeEntireWindow)
            } header: {
                Text("Switching & Feel")
            } footer: {
                Text(model.prefs.swipeEntireWindow
                     ? "Sideways swipes switch profiles throughout the focused window, replacing horizontal page scrolling and back or forward gestures."
                     : "Start a sideways swipe over Chrome’s vertical tabs or the profile dots. Pages keep their usual scroll and navigation gestures.")
                    .font(.footnote).foregroundStyle(.secondary)
            }

            Section {
                LabeledContent("Keyboard shortcuts") {
                    Button("Customize…") { editingShortcuts = true }
                }
                Toggle("Open the Command Bar with ⌘T", isOn: $model.prefs.commandBarForNewTab)
                if let shortcut = model.prefs.shortcuts.keys[.switcher] {
                    LabeledContent("Command Bar in Chrome", value: shortcut.label)
                }
                if let shortcut = model.prefs.shortcuts.keys[.global] {
                    LabeledContent("Command Bar in any app", value: shortcut.label)
                }
            } header: {
                Text("Command Bar & Shortcuts")
            } footer: {
                Text("Search profiles and tabs. Press ↩ to open a result or ⌘↩ to open a URL or search Google. Enabling ⌘T replaces New Tab in supported Chrome windows.")
                    .font(.footnote).foregroundStyle(.secondary)
            }

            Section {
                LabeledContent("Open links in a specific Chrome profile") {
                    Button("Link Routing…") { LinkRouter.shared.openSettings() }
                }
            } header: {
                Text("Links")
            } footer: {
                Text("Choose profiles by website and set a fallback for links from other apps.")
                    .font(.footnote).foregroundStyle(.secondary)
            }

            SleepSettingsSection(model: model)

            Section {
                Toggle("Lock pinned tabs", isOn: $model.prefs.lockPinnedTabs)
                Toggle("Lock tabs in tab groups", isOn: $model.prefs.lockTabGroups)
            } header: {
                Text("Tabs")
            } footer: {
                Text("Pressing ⌘W on a locked tab switches to another tab instead of closing it, and middle-clicking won't close locked tabs or tab groups.")
                    .font(.footnote).foregroundStyle(.secondary)
            }

            Section("General") {
                Toggle("Show in menu bar", isOn: $model.prefs.showMenuBarItem)
                Button("Show Setup Guide…") { SetupGuide.shared.show() }
                Toggle("Open at login", isOn: $model.launchAtLogin)
                LabeledContent("Accessibility") {
                    if model.accessibilityAllowed {
                        Label("Allowed", systemImage: "checkmark.circle.fill")
                            .foregroundStyle(.secondary)
                    } else {
                        Button("Open Privacy Settings…") {
                            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
                        }
                    }
                }
                if model.profilesBlocked {
                    LabeledContent {
                        Button("Open Privacy Settings…", action: openProfileAccessSettings)
                    } label: {
                        Text("Chrome profiles blocked by macOS")
                        Text("In Full Disk Access, turn on ProfileSlide, click Choose Folders, then allow the Google folder.")
                    }
                }
                if model.accessibilityAllowed && model.sidebarMissing {
                    Label("Chrome sidebar not detected", systemImage: "sidebar.left")
                }
            }

            Section {
                HStack {
                    Button("Show Config in Finder") { NSWorkspace.shared.activateFileViewerSelecting([catalog.configURL]) }
                    Button("Show Logs in Finder") { NSWorkspace.shared.activateFileViewerSelecting([logURL]) }
                    Spacer()
                    Button("Quit Completely") { quitCompletely() }
                        .help("Stops swipe switching until you open the app again")
                }
            }
        }
        .formStyle(.grouped)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            if model.profilesBlocked { model.reload() }
        }
        .onDrop(of: [.text], isTargeted: nil) { _ in dragging = nil; return true } // drag ended outside a row
        .frame(width: 560, height: 680)
        .sheet(isPresented: $editingShortcuts) { ShortcutEditor(model: model) }
        .sheet(isPresented: Binding(get: { editing != nil }, set: { if !$0 { editing = nil } })) {
            if let id = editing, let i = model.rows.firstIndex(where: { $0.id == id }) {
                ProfileDetailView(row: $model.rows[i], onDone: { editing = nil })
            }
        }
    }
}

// MARK: Window

var settingsWindow: NSWindow?
var settingsModel: SettingsModel?

func hideDockIfWindowsClosed() {
    DispatchQueue.main.async {
        if settingsWindow?.isVisible != true && SetupGuide.shared.window?.isVisible != true && !LinkRouter.shared.settingsVisible {
            NSApp.setActivationPolicy(.accessory)
        }
    }
}

final class SettingsWindowDelegate: NSObject, NSWindowDelegate {
    func windowWillClose(_ notification: Notification) {
        hideDockIfWindowsClosed()
    }
}
let settingsWindowDelegate = SettingsWindowDelegate()

func showSettings() {
    if let model = settingsModel {
        model.reload()
    } else {
        let model = SettingsModel()
        let w = NSWindow(contentViewController: NSHostingController(rootView: SettingsView(model: model)))
        w.title = appDisplayName
        w.styleMask = [.titled, .closable, .fullSizeContentView]
        w.titlebarAppearsTransparent = false
        w.isReleasedWhenClosed = false
        w.delegate = settingsWindowDelegate
        w.center()
        settingsWindow = w
        settingsModel = model
    }
    NSApp.setActivationPolicy(.regular) // Dock icon + menu bar while Settings is open
    NSApp.activate(ignoringOtherApps: true)
    settingsWindow?.makeKeyAndOrderFront(nil)
}

/// Debug aid: render a window of ours to a PNG (no Screen Recording permission needed).
/// `--snapshot-settings <png>`, `--snapshot-prompt <png>`, `--snapshot-switcher <png>`, `--snapshot-hud <png>`, or `--snapshot-dots <png>`.
func snapshot(_ which: String, to path: String) {
    let profiles = orderedProfiles()
    var dotsPanel: NSPanel?
    if which == "prompt", let first = profiles.first {
        OpenPrompt.shared.show(first, shortcut: "⌃3", over: nil)
    } else if which == "switcher" {
        QuickSwitcher.shared.show(global: true, previewProfiles: profiles)
    } else if which == "hud", let first = profiles.first {
        SwitchHUD.shared.show(profile: first, profiles: profiles, openDirs: [first.dir], over: nil, duration: 3.0)
    } else if which == "dots" {
        let p = NSPanel(contentRect: CGRect(x: 300, y: 300, width: 260, height: 56),
                        styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.isOpaque = false; p.backgroundColor = .clear; p.hasShadow = false; p.level = .floating
        let dv = DotsView(frame: CGRect(x: 0, y: 0, width: 260, height: 56))
        var wp = WindowProfiles()
        if profiles.count >= 3 {
            wp.openDirs = [profiles[2].dir, profiles[3 % profiles.count].dir]
            wp.focusedDir = profiles[2].dir
        } else if let first = profiles.first {
            wp.openDirs = [first.dir]; wp.focusedDir = first.dir
        }
        dv.update(profiles, windows: wp)
        dv.label = profiles.count >= 3 ? "\(profiles[2].name) · ⌃3" : nil
        p.contentView = dv
        p.orderFrontRegardless()
        dotsPanel = p
    } else {
        showSettings()
    }
    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
        // CGWindowListCreateImage is hidden from the SDK but still exported; capturing our
        // own window needs no Screen Recording permission.
        typealias CreateImage = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?
        let number: Int?
        switch which {
        case "prompt": number = OpenPrompt.shared.windowNumber
        case "switcher": number = QuickSwitcher.shared.windowNumber
        case "hud": number = SwitchHUD.shared.windowNumber
        case "dots": number = dotsPanel?.windowNumber
        default: number = settingsWindow?.windowNumber
        }
        guard let n = number,
              let sym = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImage"),
              let img = unsafeBitCast(sym, to: CreateImage.self)(.null, 1 << 3, UInt32(n), (1 << 0) | (1 << 3))?
                .takeRetainedValue() else { exit(1) }
        let rep = NSBitmapImageRep(cgImage: img)
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
        exit(0)
    }
}

// MARK: Profile detail (what it opens with)

struct ProfileDetailView: View {
    @Binding var row: SettingsModel.Row
    let onDone: () -> Void
    @State private var showingSites = false
    @State private var isOpen = false
    @State private var busy = false
    @State private var message: String?
    @State private var session: SavedSession?

    private var footer: String {
        switch row.opens {
        case .newTab: return "Chrome opens this profile the way it normally does."
        case .lastSession: return "Reopens the tabs this profile had the last time it was open. Tabs are saved every 30 seconds while Chrome is in front, and when you switch away."
        case .pages: return "Opens these pages, in this order, whenever this profile is opened from a dot or shortcut."
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                ProfileTile(color: row.color, emoji: row.emoji, size: 40)
                VStack(alignment: .leading, spacing: 1) {
                    Text(row.name).font(.headline)
                    if !row.email.isEmpty { Text(row.email).font(.caption).foregroundStyle(.secondary) }
                }
                Spacer()
            }
            .padding(.horizontal, 20).padding(.top, 20)

            Form {
                Section {
                    Picker("When opened", selection: $row.opens) {
                        ForEach(OpenMode.allCases) { Text($0.title).tag($0) }
                    }
                } footer: {
                    Text(footer).font(.footnote).foregroundStyle(.secondary)
                }
                Section {
                    Button("Session History…") {
                        guard let profile = orderedProfiles(includeHidden: true).first(where: { $0.dir == row.id }) else { return }
                        showSessionHistory(for: profile) {
                            isOpen = openProfileDirs().contains(row.id)
                            reloadSession()
                        }
                    }
                    .disabled(busy)
                } footer: {
                    Text("Review saved URLs and restore missing pages from an earlier snapshot.")
                }
                if let saved = session, saved.sleeping {
                    Section("Saved for restore") {
                        Text("\(saved.urls.count) saved page\(saved.urls.count == 1 ? "" : "s"). Automatic saves pause until you finish restoring.")
                        if isOpen {
                            Text("Some pages may have redirected. Check the open tabs before marking them as restored.")
                                .font(.caption).foregroundStyle(.secondary)
                            HStack {
                                Button("Restore Missing Pages") { retryRestore(saved) }
                                Spacer()
                                Button("Mark as Restored") { finishRestore(saved) }
                                    .help("Use after checking redirected pages or a window Chrome left open. Automatic snapshots can then resume.")
                            }
                            .disabled(busy)
                        } else {
                            Text("Switch to this profile to restore its pages.").foregroundStyle(.secondary)
                        }
                    }
                }
                ProfileThemeSection(row: row)
                switch row.opens {
                case .pages: pagesSection
                case .lastSession: sessionSection
                case .newTab: EmptyView()
                }
            }
            .formStyle(.grouped)

            HStack {
                if let m = message {
                    Text(m).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                Button("Done", action: onDone).keyboardShortcut(.defaultAction)
            }
            .padding(.horizontal, 20).padding(.bottom, 16)
        }
        .frame(width: 500, height: 560)
        .onAppear {
            isOpen = openProfileDirs().contains(row.id)
            reloadSession()
        }
    }

    private func reloadSession() {
        do { session = try SessionStore.shared.read()[row.id] }
        catch { message = TabError.readFailed.message }
    }

    private func finishRestore(_ saved: SavedSession) {
        do {
            let complete = try SessionStore.shared.acknowledgeWake(dir: row.id, expected: saved)
            message = complete ? "Marked as restored. Saved URLs kept." : "Saved session changed."
            reloadSession()
        } catch { message = "Couldn’t update the session file." }
    }

    private func retryRestore(_ saved: SavedSession) {
        let dir = row.id
        busy = true
        message = nil
        Task { @MainActor in
            defer { busy = false }
            do {
                let missing = try await saved.missing(from: readChromeTabs(for: dir))
                guard row.id == dir, try SessionStore.shared.read()[dir] == saved else {
                    reloadSession()
                    return
                }
                if missing.isEmpty {
                    finishRestore(saved)
                } else if launchChromeProfile(dir: dir, urls: missing) {
                    let restored = await verifyRestore(dir: dir, expected: saved)
                    message = restored ? "Restored saved pages." : "Check for redirects. Saved pages kept."
                    reloadSession()
                } else {
                    message = "Couldn’t open Chrome. Saved pages kept."
                }
            } catch {
                message = ((error as? TabError) ?? .readFailed).message
            }
        }
    }

    @ViewBuilder private var pagesSection: some View {
        Section("Pages") {
            if row.pages.isEmpty {
                Text("No pages yet.").foregroundStyle(.secondary)
            }
            ForEach(row.pages.indices, id: \.self) { i in
                HStack {
                    TextField("https://", text: Binding(get: { i < row.pages.count ? row.pages[i] : "" },
                                                        set: { if i < row.pages.count { row.pages[i] = $0 } }))
                        .textFieldStyle(.plain)
                    Button {
                        if i < row.pages.count { row.pages.remove(at: i) }
                    } label: {
                        Image(systemName: "minus.circle.fill").foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            HStack {
                Button("Add Page") { row.pages.append("https://") }
                Button("Add Top Site") { showingSites = true }
                    .popover(isPresented: $showingSites) {
                        TopSitePicker(dir: row.id) { site in
                            if !row.pages.contains(site.url) { row.pages.append(site.url) }
                            showingSites = false
                        }
                    }
                Spacer()
                if busy { ProgressView().controlSize(.small) }
                Button("Use Current Tabs") { useCurrentTabs() }
                    .disabled(!isOpen || busy)
                    .help(isOpen ? "Replace the list with this profile's open tabs" : "Open this profile first")
            }
        }
    }

    @ViewBuilder private var sessionSection: some View {
        Section {
            if let s = session, !s.urls.isEmpty {
                ForEach(Array(s.urls.prefix(12).enumerated()), id: \.offset) { _, url in
                    Text(displayHost(url)).lineLimit(1).truncationMode(.middle)
                }
                if s.urls.count > 12 {
                    Text("and \(s.urls.count - 12) more").foregroundStyle(.secondary)
                }
            } else {
                Text("Nothing saved yet. Open this profile and its tabs are saved automatically.")
                    .foregroundStyle(.secondary)
            }
            HStack {
                Spacer()
                if busy { ProgressView().controlSize(.small) }
                Button("Save Now") { saveNow() }.disabled(!isOpen || busy || session?.sleeping == true)
            }
        } header: {
            if let s = session {
                Text("Saved \(s.savedAt.formatted(.relative(presentation: .named)))")
            } else {
                Text("Saved Session")
            }
        }
    }

    private func readTabs(_ then: @escaping ([String]) throws -> Void) {
        let dir = row.id
        busy = true
        message = nil
        Task { @MainActor in
            defer { busy = false }
            do {
                let urls = try await readChromeTabs(for: dir)
                guard row.id == dir else { return }
                try then(urls)
            } catch let error as TabError {
                message = error.message
            } catch SessionStore.Failure.pendingRestore {
                message = "Previous sleep restore still pending. Saved tabs kept."
            } catch {
                message = "Couldn’t write the session file."
            }
        }
    }

    private func useCurrentTabs() {
        readTabs { urls in
            guard !urls.isEmpty else { message = "No pages to add."; return }
            row.pages = urls
        }
    }

    private func saveNow() {
        readTabs { urls in
            try SessionStore.shared.save([row.id: urls])
            reloadSession()
            message = "Saved \(urls.count) page\(urls.count == 1 ? "" : "s")."
        }
    }
}

private struct TopSitePicker: View {
    let dir: String
    let pick: (Site) -> Void
    @State private var sites: [Site]?

    var body: some View {
        Group {
            if let sites {
                if sites.isEmpty {
                    Text("No top sites available.").foregroundStyle(.secondary)
                } else {
                    ScrollView {
                        VStack(alignment: .leading) {
                            ForEach(sites, id: \.self) { site in
                                Button {
                                    pick(site)
                                } label: {
                                    VStack(alignment: .leading) {
                                        Text(site.title).lineLimit(1)
                                        Text(displayHost(site.url)).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                                    }
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(4).contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    .frame(height: 280)
                }
            } else {
                ProgressView().controlSize(.small)
            }
        }
        .frame(width: 310).padding()
        .task(id: dir) {
            let folder = catalog.localStateURL.deletingLastPathComponent().appendingPathComponent(dir)
            sites = await Task.detached { topSites(in: folder) }.value
        }
    }
}

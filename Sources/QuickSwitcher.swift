// Non-activating Command Bar. The event tap handles keyboard input while
// Chrome, or the app that invoked the global shortcut, stays focused.

import SwiftUI

final class QuickSwitcher {
    static let shared = QuickSwitcher()
    private let panel: NSPanel
    private(set) var model = QuickSwitcherModel()
    private(set) var isVisible = false
    private var chrome: NSRunningApplication?
    private var tabFetch: Task<Void, Never>?
    private var jump: Task<Void, Never>?

    init() {
        panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                        backing: .buffered, defer: true)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .floating
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle, .transient]
    }

    var windowNumber: Int { panel.windowNumber }

    func receivesMouseDown(_ event: CGEvent) -> Bool {
        isVisible && NSWindow.windowNumber(at: event.unflippedLocation, belowWindowWithWindowNumber: 0) == windowNumber
    }

    func toggle(global: Bool) {
        if isVisible { dismiss() } else { show(global: global) }
    }

    func showForNewTab() { show(global: false, newTabMode: true) }

    func show(global: Bool, previewProfiles: [Profile]? = nil, newTabMode: Bool = false) {
        if isVisible { dismiss() }
        jump?.cancel()
        if OpenPrompt.shared.isVisible { OpenPrompt.shared.dismiss() }
        SwitchHUD.shared.dismiss()

        let profiles = previewProfiles ?? orderedProfiles()
        let chrome = previewProfiles == nil ? chromeApp() : nil
        let isChromeActive = chrome?.isActive == true
        var windows = WindowProfiles()
        var targetWindowFrame: CGRect?
        if let chrome {
            let app = chromeAX(chrome)
            let focused = element(app, kAXFocusedWindowAttribute)
            windows = WindowProfiles(app: app, focused: focused, profiles: orderedProfiles(includeHidden: true))
            if isChromeActive { targetWindowFrame = focused.flatMap(frame) }
            // The front window could have changed after the hotkey callback.
            if newTabMode && !profiles.contains(where: { $0.dir == windows.focusedDir }) {
                if isChromeActive { nativeNewTab(in: app) }
                return
            }
        }
        guard !profiles.isEmpty, !newTabMode || isChromeActive else { return }
        self.chrome = chrome
        let sessions = previewProfiles == nil ? (try? SessionStore.shared.read()) ?? [:] : [:]
        let sleeping = sessions.filter { $0.value.sleeping }.mapValues(\.urls)
        let shortcuts = preferences().shortcuts
        var labels: [String: String] = [:]
        for (index, profile) in profiles.enumerated() {
            labels[profile.dir] = shortcuts.profileKey(dir: profile.dir, index: index)?.label
        }
        model.load(profiles: profiles, openDirs: windows.openDirs, focusedDir: windows.focusedDir,
                   sleeping: sleeping, chromeActive: isChromeActive, shortcutLabels: labels,
                   previousDir: previewProfiles == nil ? previousProfileDir(in: windows, visible: profiles) : nil,
                   newTabMode: newTabMode)

        let view = QuickSwitcherView(model: model) { [weak self] item, moveTab in
            self?.activate(item, moveTab: moveTab)
        }
        let host = FirstMouseHostingView(rootView: view)
        let size = host.fittingSize
        panel.contentView = host

        let primaryHeight = NSScreen.screens.first?.frame.height ?? 0
        let origin: CGPoint
        if !global, let f = targetWindowFrame {
            let top = primaryHeight - f.minY
            let y = max(primaryHeight - f.maxY + 40, top - size.height - 90)
            origin = CGPoint(x: f.midX - size.width / 2, y: y)
        } else {
            let screen = NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) }) ?? NSScreen.main
            let s = screen?.visibleFrame ?? .zero
            origin = CGPoint(x: s.midX - size.width / 2, y: s.midY - size.height / 2 + 60)
        }
        let rect = CGRect(origin: origin, size: size)
        let destination = NSScreen.screens.first { $0.frame.contains(CGPoint(x: rect.midX, y: rect.midY)) }
        panel.setFrame(panel.constrainFrameRect(rect, to: destination), display: true)
        panel.alphaValue = 0
        isVisible = true
        panel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.14
            panel.animator().alphaValue = 1
        }
        log("opened command bar")
    }

    @discardableResult
    private func nativeNewTab(in app: AXUIElement) -> Bool {
        // A direct menu press keeps an Incognito window private and avoids
        // re-posting the same key event into our own ⌘T binding.
        guard let menuBar = element(app, kAXMenuBarAttribute) else { return false }
        for barItem in children(menuBar) {
            guard let menu = children(barItem).first else { continue }
            for item in children(menu) {
                if str(item, kAXMenuItemCmdCharAttribute)?.lowercased() == "t",
                   attr(item, kAXMenuItemCmdModifiersAttribute) as? Int == 0 {
                    return AXUIElementPerformAction(item, kAXPressAction as CFString) == .success
                }
            }
        }
        return false
    }

    func dismiss() {
        guard isVisible else { return }
        isVisible = false
        tabFetch?.cancel()
        tabFetch = nil
        chrome = nil
        panel.orderOut(nil)
        // Drop the query and local tab metadata as soon as the panel closes.
        panel.contentView = nil
        model = QuickSwitcherModel()
    }

    func moveSelection(by delta: Int) { model.moveSelection(by: delta) }
    func selectAll() { model.selectAll() }
    func backspace() { model.backspace() }

    func appendText(_ text: String) {
        model.appendText(text)
        // Don't require Automation to open the palette or use Previous Profile.
        // Read live tabs once on the first search, outside the keyboard callback.
        guard tabFetch == nil, let chrome, !model.openDirs.isEmpty, !model.query.isEmpty else { return }
        model.loading = true
        tabFetch = Task { @MainActor [model] in
            do {
                let list = try await searchableTabs(in: chrome, visible: model.openDirs)
                guard !Task.isCancelled else { return }
                if list.skippedWindow { model.notice = "Some Chrome windows couldn’t be identified." }
                model.receive(list.tabs)
            } catch {
                guard !Task.isCancelled else { return }
                model.loading = false
                model.notice = (error as? TabError)?.message ?? "Open tabs unavailable."
            }
        }
    }

    func confirmSelection(moveTab: Bool = false) {
        guard let item = model.selected else { return }
        activate(item, moveTab: moveTab)
    }

    func confirmWebAction() {
        guard let item = model.webAction else { return }
        activate(item, moveTab: false)
    }

    private func activate(_ item: SwitcherResult, moveTab: Bool) {
        if moveTab {
            guard case .profile = item.kind, model.canMoveTab(to: item.profile) else { return }
        }
        let chrome = chrome
        dismiss()
        // Keep synchronous Accessibility reads and any confirmation UI out of
        // the event tap, including the exact target validation on Return.
        DispatchQueue.main.async { [weak self] in
            guard let self, !self.isVisible,
                  let target = orderedProfiles().first(where: { $0.dir == item.profile.dir }) else { return }
            switch item.kind {
            case .profile:
                if moveTab { moveCurrentTab(to: target) }
                else { activateProfile(target, ifClosed: .open, allowLaunchChrome: true) }
            case .tab(let tab):
                guard let chrome else { return }
                jump = Task { @MainActor in
                    do {
                        try await focusOpenTab(tab, in: chrome)
                    } catch {
                        guard !Task.isCancelled else { return }
                        SwitchHUD.shared.show(profile: target, profiles: orderedProfiles(), openDirs: openProfileDirs(),
                                              subtitle: (error as? TabError)?.message ?? "Tab unavailable.",
                                              over: nil, isError: true)
                    }
                }
            case .sleeping(let url):
                wakeAndFocusSavedPage(url, in: target)
            case .newTab(let action):
                // Use Chrome’s native command for an empty ⌘T. This preserves
                // the chosen window and any custom New Tab extension.
                if case .blank = action, let chrome, chrome.isActive,
                   let current = try? ChromeWindows(chrome), current.focusedDir == target.dir,
                   nativeNewTab(in: current.app) { return }
                openProfileURLs(action.urls, in: target)
            case .sleepOthers:
                guard let chrome, (try? ChromeWindows(chrome).focusedDir) == target.dir else { return }
                sleepOtherProfiles()
            }
        }
    }
}

struct QuickSwitcherView: View {
    @ObservedObject var model: QuickSwitcherModel
    let onSelect: (SwitcherResult, Bool) -> Void
    @State private var hovered: SwitcherResult.ID?

    private var accentTint: Color {
        model.selected?.profile.color.map { Color(nsColor: $0) } ?? .accentColor
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.secondary)
                if model.query.isEmpty {
                    Text(model.newTabMode ? "Search Google or enter a URL…" : "Search profiles and tabs…")
                        .foregroundStyle(.secondary)
                } else {
                    HStack(spacing: 2) {
                        Text(verbatim: model.query)
                            .lineLimit(1).truncationMode(.head)
                            .background(model.textSelected ? Color.accentColor.opacity(0.3) : .clear)
                        Rectangle().fill(accentTint).frame(width: 1.5, height: 16)
                    }
                }
                Spacer(minLength: 0)
                if model.loading {
                    ProgressView().controlSize(.small)
                        .accessibilityLabel("Finding open tabs")
                }
            }
            .font(.system(size: 15, weight: .medium, design: .rounded))
            .padding(.horizontal, 16)
            .frame(height: 48)
            Divider().opacity(0.45)
            VStack(spacing: 0) {
                if let notice = model.notice {
                    Label(notice, systemImage: "exclamationmark.triangle")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 16).padding(.top, 9)
                }
                if model.results.isEmpty {
                    VStack(spacing: 6) {
                        Image(systemName: "rectangle.on.rectangle.slash")
                            .font(.system(size: 22))
                        Text(model.loading ? "Finding open tabs…" : "No matching profiles or tabs")
                            .font(.system(size: 13, weight: .medium, design: .rounded))
                    }
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    results
                }
            }
            .frame(height: 294)
            Divider().opacity(0.45)
            footer
        }
        .frame(width: 496)
        .background {
            ZStack {
                VisualEffect(material: .popover)
                LinearGradient(colors: [accentTint.opacity(0.14), accentTint.opacity(0.03), .clear],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
            .strokeBorder(Color.white.opacity(0.3), lineWidth: 0.6))
        .shadow(color: .black.opacity(0.28), radius: 30, y: 14)
        .shadow(color: .black.opacity(0.08), radius: 6, y: 2)
        .padding(32)
    }

    private var results: some View {
        let items = model.results
        return ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                        if index == 0 || items[index - 1].section != item.section {
                            Text(item.section)
                                .font(.system(size: 11, weight: .semibold, design: .rounded))
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 10).padding(.vertical, 5)
                        }
                        CommandRow(item: item, model: model, selected: index == model.selectedIndex,
                                   hovered: hovered == item.id)
                            .id(item.id)
                            .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                            .onHover { over in
                                if over { hovered = item.id }
                                else if hovered == item.id { hovered = nil }
                            }
                            .onTapGesture {
                                onSelect(item, NSEvent.modifierFlags.contains(.option))
                            }
                            .accessibilityAddTraits(.isButton)
                            .accessibilityAction { onSelect(item, false) }
                    }
                }
                .padding(8)
            }
            .onChange(of: model.selected?.id, initial: true) { _, value in
                if let value { proxy.scrollTo(value, anchor: .center) }
            }
        }
    }

    private var footer: some View {
        HStack(spacing: 12) {
            if let selected = model.selected {
                hint("↩", selected.action)
                if let profile = model.selectedProfile, model.canMoveTab(to: profile) {
                    hint("⇧↩", "Move Tab")
                }
            } else if model.webAction == nil {
                hint("⌫", "Edit search")
            }
            Spacer(minLength: 0)
            if let web = model.webAction, model.selected?.id != .newTab {
                Button { onSelect(web, false) } label: {
                    hint("⌘↩", web.action + " · " + model.profileLabel(web.profile))
                }
                .buttonStyle(.plain)
                .help(web.action + " in " + model.profileLabel(web.profile))
            }
            hint("esc", "Close")
        }
        .padding(.horizontal, 14)
        .frame(height: 38)
        .background(Color.primary.opacity(0.03))
    }

    private func hint(_ key: String, _ label: String) -> some View {
        HStack(spacing: 4) {
            Keycap(text: key)
            Text(label).lineLimit(1).font(.system(size: 11, weight: .medium, design: .rounded))
                .foregroundStyle(.secondary)
        }
    }
}

private struct CommandRow: View {
    let item: SwitcherResult
    let model: QuickSwitcherModel
    let selected: Bool
    let hovered: Bool

    private var profile: Profile { item.profile }
    private var tint: Color { Color(nsColor: profile.color ?? .systemGray) }

    var body: some View {
        HStack(spacing: 10) {
            switch item.kind {
            case .profile:
                profileRow
            case .tab(let match):
                let address = SwitcherResult.displayAddress(match.tab.url)
                let title = match.tab.title.isEmpty || match.tab.title == match.tab.url ? address : match.tab.title
                actionRow(icon: "macwindow", title: title, detail: title == address ? "" : address)
            case .sleeping(let url):
                actionRow(icon: "moon.zzz", title: SwitcherResult.displayAddress(url),
                          detail: "Wake and restore saved tabs")
            case .newTab(let action):
                actionRow(icon: "plus.square", title: action.label, detail: model.query)
            case .sleepOthers:
                actionRow(icon: "moon.stars", title: "Sleep Other Profiles…",
                          detail: "Keep this profile open")
            }
        }
        .frame(maxWidth: .infinity, minHeight: 31)
        .padding(.horizontal, 10).padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous)
            .fill(selected ? tint.opacity(0.18) : (hovered ? Color.primary.opacity(0.05) : .clear)))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
            .strokeBorder(selected ? tint.opacity(0.32) : .clear, lineWidth: 0.75))
    }

    @ViewBuilder private var profileRow: some View {
        let open = model.openDirs.contains(profile.dir)
        let current = profile.dir == model.focusedDir
        ProfileTile(color: profile.color, emoji: profile.settings.emoji, size: 30)
            .opacity(open || current ? 1 : 0.65)
        labels(title: profile.name, detail: profile.email)
        Spacer(minLength: 4)
        if current { badge("Active") }
        else if model.sleepingDirs.contains(profile.dir) { badge("Sleeping") }
        Circle().fill(open ? Color.green.opacity(0.85) : Color.secondary.opacity(0.3))
            .frame(width: 6, height: 6).help(open ? "Window open" : "Closed")
        if let key = model.shortcutLabels[profile.dir] { Keycap(text: key) }
    }

    @ViewBuilder private func actionRow(icon: String, title: String, detail: String) -> some View {
        Image(systemName: icon)
            .font(.system(size: 15, weight: .medium))
            .frame(width: 30, height: 30)
            .background(tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
        labels(title: title, detail: detail)
        Spacer(minLength: 4)
        badge(model.profileLabel(profile))
    }

    private func labels(title: String, detail: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(verbatim: title)
                .font(.system(size: 13.5, weight: selected ? .semibold : .medium, design: .rounded))
            if !detail.isEmpty {
                Text(verbatim: detail)
                    .font(.system(size: 11, design: .rounded))
                    .foregroundStyle(.secondary)
                    .truncationMode(.middle)
            }
        }
        .lineLimit(1)
    }

    private func badge(_ label: String) -> some View {
        Text(verbatim: label)
            .font(.system(size: 11, weight: .medium, design: .rounded))
            .lineLimit(1).truncationMode(.middle)
            .padding(.horizontal, 7).padding(.vertical, 3)
            .background(tint.opacity(0.14), in: Capsule())
            .frame(maxWidth: 138, alignment: .trailing)
            .layoutPriority(1)
    }
}

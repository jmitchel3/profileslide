import SwiftUI

private func linkProfileName(_ profile: Profile, in profiles: [Profile]) -> String {
    guard profiles.contains(where: { $0.dir != profile.dir && $0.name == profile.name }) else { return profile.name }
    return "\(profile.name) (\(profile.dir))"
}

struct LinkProfilePicker: View {
    enum Choice { case open(String), cancel, retry }
    let link: WebLink
    let profiles: [Profile]
    let choose: (Choice) -> Void
    @State private var selection = 0
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Label(link.host, systemImage: "link")
                    .font(.headline).lineLimit(2).truncationMode(.middle)
                if !link.path.isEmpty {
                    Text(link.url.path()).lineLimit(1).truncationMode(.middle)
                        .font(.callout).foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 6)
            if profiles.isEmpty {
                Text("Show at least one profile in Settings or create a profile in Chrome, then try again.")
                    .fixedSize(horizontal: false, vertical: true)
                Button("Show Settings…") { showSettings() }
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(spacing: 2) {
                            ForEach(Array(profiles.enumerated()), id: \.element.dir) { index, profile in
                                Button { choose(.open(profile.dir)) } label: {
                                    HStack {
                                        ProfileTile(color: profile.color, emoji: profile.settings.emoji)
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(linkProfileName(profile, in: profiles))
                                                .lineLimit(1).fontWeight(.medium)
                                            if !profile.email.isEmpty {
                                                Text(profile.email).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                                            }
                                        }
                                        Spacer()
                                        if index == selection {
                                            Image(systemName: "return").foregroundStyle(.secondary)
                                        }
                                    }
                                    .padding(8)
                                    .background(RoundedRectangle(cornerRadius: 9)
                                        .fill(Color.accentColor.opacity(selection == index ? 0.17 : 0)))
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .id(index)
                            }
                        }
                    }
                    .frame(height: min(CGFloat(profiles.count) * 49, 294))
                    .focusable().focusEffectDisabled().focused($focused)
                    .onAppear { focused = true }
                    .onKeyPress(.upArrow) { move(-1, proxy); return .handled }
                    .onKeyPress(.downArrow) { move(1, proxy); return .handled }
                }
            }
            HStack {
                Spacer()
                Button("Cancel") { choose(.cancel) }.keyboardShortcut(.cancelAction)
                Button(profiles.isEmpty ? "Retry" : "Open") {
                    if profiles.indices.contains(selection) {
                        choose(.open(profiles[selection].dir))
                    } else {
                        choose(.retry)
                    }
                }.keyboardShortcut(.defaultAction)
            }
        }
        .frame(width: 344, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
        .padding(16)
    }

    private func move(_ delta: Int, _ proxy: ScrollViewProxy) {
        selection = (selection + delta + profiles.count) % profiles.count
        proxy.scrollTo(selection)
    }
}

struct LinkRuleDraft: Identifiable {
    let id = UUID()
    var original: LinkRule?
    var pattern: String
    var dir: String
}

struct LinkRoutingSettings: View {
    @ObservedObject var router: LinkRouter
    @State private var deleting: LinkRule?

    private var status: String {
        switch router.handledSchemes.count {
        case 2: return "ProfileSlide is your default browser"
        case 1: return "Routing \(router.handledSchemes.contains("https") ? "HTTPS" : "HTTP") only"
        default: return "ProfileSlide isn’t the default browser"
        }
    }

    var body: some View {
        Form {
            Section {
                HStack {
                    Label(status, systemImage: "globe")
                    Spacer()
                    if router.handledSchemes.count < 2 {
                        Button("Make Default…") { router.requestDefault(useChrome: false) }
                            .disabled(router.unreadable || router.profiles.isEmpty)
                    }
                    if !router.handledSchemes.isEmpty {
                        Button("Use Chrome…") { router.requestDefault(useChrome: true) }
                    }
                }
                .disabled(router.changingDefault)
            } header: {
                Text("External links")
            } footer: {
                Text("Choose ProfileSlide as your default browser to route links from other apps to Chrome. Links you follow inside Chrome stay there.")
            }

            if router.unreadable {
                Section {
                    Label("Couldn’t read routes.json. You’ll be asked where to open links.", systemImage: "exclamationmark.triangle")
                    Button("Retry") { router.reload() }
                }
            } else {
                Section {
                    Picker("Unmatched links", selection: unmatchedLinks) {
                        Text("Ask every time").tag(LinkRoutes.Fallback.ask)
                        Text("Active Chrome profile").tag(LinkRoutes.Fallback.active)
                        Text("Specific profile").tag(LinkRoutes.Fallback.profile).disabled(router.profiles.isEmpty)
                    }
                    if router.routes.fallback == .profile {
                        LinkDestinationPicker(profiles: router.profiles, dir: Binding(
                            get: { router.routes.defaultDir ?? "" },
                            set: { dir in
                                var routes = router.routes
                                routes.defaultDir = dir
                                router.save(routes)
                            }))
                    }
                } footer: {
                    Text("If the chosen profile is hidden or unavailable, you’ll be asked where to open the link.")
                }

                Section {
                    if router.profiles.isEmpty {
                        Text("Show a profile in Settings or create one in Chrome to add rules.").foregroundStyle(.secondary)
                    }
                    ForEach(router.routes.rules) { rule in
                        HStack {
                            Text(rule.pattern.text).lineLimit(1).truncationMode(.middle)
                                .help(rule.pattern.text)
                            Spacer()
                            if let profile = router.profiles.first(where: { $0.dir == rule.dir }) {
                                ProfileTile(color: profile.color, emoji: profile.settings.emoji, size: 21)
                                Text(linkProfileName(profile, in: router.profiles))
                                    .lineLimit(1).frame(maxWidth: 160, alignment: .leading)
                            } else {
                                Label("Unavailable", systemImage: "exclamationmark.triangle").foregroundStyle(.secondary)
                            }
                            Button("Edit…") {
                                router.edit = LinkRuleDraft(original: rule, pattern: rule.pattern.text, dir: rule.dir)
                            }
                            Button("Remove Rule", systemImage: "trash") { deleting = rule }
                                .labelStyle(.iconOnly).help("Remove Rule")
                        }
                    }
                    Button("Add Rule…", systemImage: "plus") {
                        router.edit = LinkRuleDraft(pattern: "", dir: router.profiles.first?.dir ?? "")
                    }
                    .disabled(router.profiles.isEmpty)
                } header: {
                    Text("Site rules")
                } footer: {
                    Text("Exact hosts take priority over wildcards. More specific subdomains win, then longer paths. You can also right-click a profile dot to add the current site.")
                }
            }
            if let issue = router.issue {
                Section { Label(issue, systemImage: "exclamationmark.triangle").foregroundStyle(.secondary) }
            }
        }
        .formStyle(.grouped)
        .frame(width: 556, height: 566)
        .sheet(item: $router.edit) { draft in
            LinkRuleEditor(router: router, draft: draft)
        }
        .alert("Remove rule?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
               presenting: deleting) { rule in
            Button("Remove", role: .destructive) {
                var routes = router.routes
                routes.rules.removeAll { $0 == rule }
                router.save(routes)
            }
            Button("Cancel", role: .cancel) {}
        } message: { rule in Text(rule.pattern.text) }
    }

    private var unmatchedLinks: Binding<LinkRoutes.Fallback> {
        // Use a closure here. Passing a method as Binding's setter crashes
        // Swift 6.3.3 during optimized IR generation on the Intel runner.
        Binding(get: { router.routes.fallback }, set: { fallback in
            var routes = router.routes
            routes.fallback = fallback
            if fallback == .profile && routes.defaultDir == nil { routes.defaultDir = router.profiles.first?.dir }
            router.save(routes)
        })
    }
}

private struct LinkDestinationPicker: View {
    let profiles: [Profile]
    @Binding var dir: String
    var body: some View {
        Picker("Open in", selection: $dir) {
            if !profiles.contains(where: { $0.dir == dir }) {
                Text("Unavailable profile").tag(dir).disabled(true)
            }
            ForEach(profiles, id: \.dir) { profile in
                Text(linkProfileName(profile, in: profiles)).tag(profile.dir)
            }
        }
    }
}

private struct LinkRuleEditor: View {
    @ObservedObject var router: LinkRouter
    @State var draft: LinkRuleDraft
    @State private var saveFailed = false
    @FocusState private var editing: Bool

    private var problem: String? {
        guard let pattern = LinkPattern(draft.pattern) else {
            return draft.pattern.isEmpty ? nil : "Use a domain and optional path. Leave out ports, queries and fragments."
        }
        if router.routes.rules.contains(where: { $0.pattern == pattern && $0 != draft.original }) {
            return "This site already has a rule. Edit that rule to change its destination."
        }
        if !router.profiles.contains(where: { $0.dir == draft.dir }) { return "Choose a visible profile." }
        return nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(draft.original == nil ? "New Link Rule" : "Edit Link Rule").font(.headline)
            TextField("Site or path", text: $draft.pattern, prompt: Text("github.com/my-org/*"))
                .textFieldStyle(.roundedBorder).autocorrectionDisabled().focused($editing)
            Text("Use example.com for one host or *.example.com for subdomains. Paths match the page and its descendants, with case preserved.")
                .font(.callout).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            LinkDestinationPicker(profiles: router.profiles, dir: $draft.dir)
            if let problem = problem ?? (saveFailed ? router.issue : nil) {
                Label(problem, systemImage: "exclamationmark.triangle")
                    .font(.callout).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                Spacer()
                Button("Cancel") { router.edit = nil }.keyboardShortcut(.cancelAction)
                Button("Save Rule", action: save)
                    .keyboardShortcut(.defaultAction)
                    .disabled(problem != nil || draft.pattern.isEmpty)
            }
        }
        .frame(width: 374, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
        .padding(20)
        .onAppear { editing = true }
    }

    private func save() {
        guard let pattern = LinkPattern(draft.pattern), problem == nil else { return }
        var routes = router.routes
        let rule = LinkRule(pattern: pattern, dir: draft.dir)
        if let old = draft.original {
            guard let index = routes.rules.firstIndex(of: old) else {
                saveFailed = true
                router.issue = "The original rule changed. Close this editor and try again."
                return
            }
            routes.rules[index] = rule
        } else {
            routes.rules.append(rule)
        }
        if router.save(routes) { router.edit = nil } else { saveFailed = true }
    }
}

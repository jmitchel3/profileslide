import SwiftUI

/// Only record events delivered to ProfileSlide while the editor is in front.
/// The session event tap passes these through so an existing global binding
/// can be recorded or reassigned without opening the Command Bar.
final class ShortcutRecorder: ObservableObject {
    private static weak var active: ShortcutRecorder?
    static var isRecording: Bool { active?.target != nil }
    @Published private(set) var target: ShortcutAction?
    @Published var problem: String?
    private var monitor: Any?

    func toggle(_ action: ShortcutAction, in model: SettingsModel) {
        let cancel = target == action
        stop()
        guard !cancel else { return }
        Self.active = self
        target = action
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self, weak model] event in
            let code = Int64(event.keyCode)
            let flags = CGEventFlags(rawValue: UInt64(event.modifierFlags.rawValue))
            let isRepeat = event.isARepeat
            let handled = MainActor.assumeIsolated {
                guard let self, let model, let target = self.target else { return false }
                if code == 53 { self.stop(); return true }
                guard !isRepeat else { return true }
                let key = KeyChord(code, flags)
                if let error = model.prefs.shortcuts.problem(with: key, for: target) {
                    self.problem = error
                } else {
                    model.prefs.shortcuts.keys[target] = key
                    self.stop()
                }
                return true
            }
            return handled ? nil : event
        }
    }

    func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        target = nil
        problem = nil
        if Self.active === self { Self.active = nil }
    }
}

struct ShortcutEditor: View {
    @ObservedObject var model: SettingsModel
    @StateObject private var recorder = ShortcutRecorder()
    @Environment(\.dismiss) private var dismiss
    @State private var confirmingReset = false

    private var numbers: Binding<NumberShortcuts> {
        Binding(get: { model.prefs.shortcuts.numbers }, set: { selection in
            recorder.stop()
            if let (_, key) = model.prefs.shortcuts.keys.first(where: { selection.index(for: $0.value) != nil }) {
                recorder.problem = "Clear \(key.label) before assigning this number range."
            } else {
                model.prefs.shortcuts.numbers = selection
            }
        })
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Keyboard Shortcuts").font(.headline)
                Spacer()
                Button("Restore Defaults…") {
                    recorder.stop()
                    confirmingReset = true
                }
            }
            .padding(.horizontal, 20).padding(.top, 18)
            Form {
                Section {
                    ForEach(ShortcutAction.commands, id: \.self) { action in
                        LabeledContent(action.title) { controls(action) }
                    }
                    Picker("Profiles by position", selection: numbers) {
                        ForEach(NumberShortcuts.allCases, id: \.self) { Text($0.label).tag($0) }
                    }
                } footer: {
                    Text("Click a shortcut and press a new combination. macOS may reserve some shortcuts. Only the global Command Bar works outside Chrome.")
                }
                Section {
                    ForEach(model.rows) { row in
                        HStack {
                            ProfileTile(color: row.color, emoji: row.emoji, size: 24)
                            VStack(alignment: .leading) {
                                Text(row.name).lineLimit(1)
                                if !row.email.isEmpty { Text(row.email).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
                            }
                            Spacer()
                            if row.hidden { Text("Hidden").font(.caption).foregroundStyle(.secondary) }
                            controls(.profile(row.id))
                        }
                    }
                } header: {
                    Text("Individual profiles")
                } footer: {
                    Text("These shortcuts stay with each profile when you reorder it. Hidden profiles keep their shortcuts but don’t respond until shown.")
                }
            }
            .formStyle(.grouped)
            HStack(alignment: .center) {
                if let problem = recorder.problem {
                    Label(problem, systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
                } else if recorder.target != nil {
                    Text("Press a shortcut, or Esc to cancel.").foregroundStyle(.secondary)
                } else if model.saveFailed {
                    Text("Couldn’t save shortcuts. Retry in Settings.").foregroundStyle(.red)
                }
                Spacer()
                Button("Done") { recorder.stop(); dismiss() }.keyboardShortcut(.defaultAction)
            }
            .font(.callout)
            .padding(.horizontal, 20).padding(.bottom, 16)
        }
        .frame(width: 510, height: 590)
        .alert("Restore default shortcuts?", isPresented: $confirmingReset) {
            Button("Cancel", role: .cancel) {}
            Button("Restore Defaults", role: .destructive) { model.prefs.shortcuts = ShortcutBindings() }
        } message: {
            Text("This also clears individual profile shortcuts.")
        }
        .onDisappear { recorder.stop() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.willResignActiveNotification)) { _ in
            recorder.stop()
        }
    }

    @ViewBuilder private func controls(_ action: ShortcutAction) -> some View {
        let current = model.prefs.shortcuts.keys[action]
        let active = recorder.target == action
        HStack(spacing: 8) {
            Button { recorder.toggle(action, in: model) } label: {
                Text(active ? "Press keys…" : current?.label ?? "Record")
                    .monospacedDigit().frame(minWidth: 82)
            }
            .foregroundStyle(active ? Color.accentColor : .primary)
            .accessibilityLabel("Record shortcut for \(action.title)")
            .accessibilityValue(current?.label ?? "Off")
            Button {
                recorder.stop()
                model.prefs.shortcuts.keys[action] = nil
            } label: {
                Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .disabled(current == nil)
            .help("Clear shortcut")
        }
    }
}

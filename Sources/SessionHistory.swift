import SwiftUI

/// Presented from the profile detail sheet. The parent owns the child until
/// it is dismissed, so the settings window keeps its usual Dock behavior.
func showSessionHistory(for profile: Profile, onClose: @escaping () -> Void = {}) {
    guard let parent = NSApp.keyWindow else { return }
    let sheet = NSWindow(contentRect: .zero, styleMask: [.titled], backing: .buffered, defer: true)
    let view = SessionHistoryView(profile: profile) { [weak sheet] in
        if let sheet { sheet.sheetParent?.endSheet(sheet) }
    }
    sheet.contentViewController = NSHostingController(rootView: view)
    sheet.setContentSize(NSSize(width: 490, height: 490))
    parent.beginSheet(sheet) { _ in onClose() }
}

private struct SessionHistoryView: View {
    let profile: Profile
    let onDone: () -> Void
    @State private var archive: SessionArchive?
    @State private var busy = false
    @State private var confirmClear = false
    @State private var message: String?
    @State private var error = false

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                ProfileTile(color: profile.color, emoji: profile.settings.emoji, size: 36)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Session History").font(.headline)
                    Text(profile.name).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer()
                Button("Clear History…") { confirmClear = true }
                    .disabled(busy || archive?.history.isEmpty != false)
            }
            .padding(.horizontal, 20).padding(.top, 18)

            Form {
                if let archive, !archive.snapshots.isEmpty {
                    if !archive.current.urls.isEmpty {
                        Section(archive.current.sleeping ? "Saved for wake" : "Latest snapshot") {
                            snapshotRow(archive.current)
                        }
                    }
                    if !archive.history.isEmpty {
                        Section {
                            ForEach(Array(archive.history.enumerated()), id: \.offset) { _, saved in
                                snapshotRow(saved).disabled(archive.current.sleeping)
                            }
                        } header: {
                            Text("Earlier snapshots")
                        } footer: {
                            if archive.current.sleeping {
                                Text("Finish restoring the sleeping profile before opening an earlier snapshot.")
                            }
                        }
                    }
                } else if !error {
                    ContentUnavailableView("No saved pages", systemImage: "clock.arrow.circlepath",
                        description: Text("Use Sleep or choose Last Session to start saving pages."))
                }
            }
            .formStyle(.grouped)
            .disabled(busy)

            VStack(alignment: .leading, spacing: 12) {
                Text("Up to \(SessionArchive.historyLimit) earlier snapshots are kept on this Mac. Restoring opens missing URLs and keeps your current tabs.")
                    .font(.caption).foregroundStyle(.secondary)
                HStack {
                    if busy {
                        ProgressView().controlSize(.small)
                        Text("Checking pages in Chrome…").font(.callout)
                    } else if let message {
                        Label(message, systemImage: error ? "exclamationmark.triangle" : "checkmark.circle")
                            .font(.caption)
                            .foregroundStyle(error ? Color.orange : Color.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer()
                    Button("Done", action: onDone).keyboardShortcut(.defaultAction).disabled(busy)
                }
            }
            .padding(.horizontal, 20).padding(.bottom, 16)
        }
        .frame(width: 490, height: 490)
        .onAppear { reload() }
        .onExitCommand { if !busy { onDone() } }
        .alert("Clear earlier snapshots?", isPresented: $confirmClear) {
            Button("Cancel", role: .cancel) {}
            Button("Clear History", role: .destructive) {
                do {
                    try SessionStore.shared.clearHistory(for: profile.dir)
                    report("Cleared earlier snapshots.")
                } catch {
                    report("Couldn’t clear history. Check the session file.", error: true)
                }
                reload()
            }
        } message: {
            Text("This deletes earlier URLs for \(profile.name). The current session and any pending restore stay saved.")
        }
    }

    private func snapshotRow(_ saved: SavedSession) -> some View {
        DisclosureGroup {
            ForEach(Array(saved.urls.enumerated()), id: \.offset) { _, url in
                Text(displayHost(url)).lineLimit(1).truncationMode(.middle)
                    .font(.callout).foregroundStyle(.secondary)
            }
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(saved.savedAt.formatted(date: .abbreviated, time: .standard))
                    Text("\(saved.urls.count) page\(saved.urls.count == 1 ? "" : "s")")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Button(saved.sleeping ? "Undo Sleep" : "Restore") { restore(saved) }
                    .help("Open only the pages that are missing from this profile")
            }
        }
    }

    private func report(_ text: String, error: Bool = false) {
        self.error = error
        message = text
    }

    private func reload() {
        do { archive = try SessionStore.shared.archive(for: profile.dir) }
        catch { archive = nil; report(TabError.readFailed.message, error: true) }
    }

    private func restore(_ saved: SavedSession) {
        busy = true
        Task { @MainActor in
            defer {
                busy = false
                reload()
            }
            do {
                let count = try await restoreSnapshot(saved, for: profile)
                report(count == 0 ? "All pages were already open." : "Restored \(count) page\(count == 1 ? "" : "s").")
            } catch SessionRecoveryError.busy {
                report("A tab action is in progress. Try again shortly.", error: true)
            } catch SessionRecoveryError.unconfirmed {
                report("Check for redirects in Chrome. Saved pages kept.", error: true)
            } catch SessionRecoveryError.launchFailed {
                report("Couldn’t start Chrome. Saved pages kept.", error: true)
            } catch SessionStore.Failure.staleSelection, SessionStore.Failure.pendingRestore {
                report("The session changed. Review the updated snapshots.", error: true)
            } catch let error as TabError {
                report(error.message, error: true)
            } catch {
                report(TabError.readFailed.message, error: true)
            }
        }
    }
}

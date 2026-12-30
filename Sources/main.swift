// Profile switching for Google Chrome on macOS:
// horizontal two-finger swipe over Chrome's vertical tab sidebar, interactive profile dots,
// unified window alignment, Quick Switcher, Move Tab, Sleep Profile, and menu bar companion.
// Logs to ~/Library/Logs/ProfileSlide/poc.log

import Cocoa
import ApplicationServices

// MARK: Main

// Settings from before the rename to ProfileSlide.
let legacySupportDir = appSupportDir.deletingLastPathComponent().appendingPathComponent("ChromeProfileSwipe")
if !FileManager.default.fileExists(atPath: appSupportDir.path) {
    try? FileManager.default.moveItem(at: legacySupportDir, to: appSupportDir)
}
try? FileManager.default.createDirectory(at: logDir, withIntermediateDirectories: true)
AXUIElementSetMessagingTimeout(systemWide, 0.15)
let app = NSApplication.shared
app.setActivationPolicy(.accessory)
log("started pid \(ProcessInfo.processInfo.processIdentifier)")

var overlay: Overlay!

func quitCompletely() { NSApp.terminate(nil) }

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        guard !isSnapshot else { return }
        let guide = SetupGuide.shared
        if AXIsProcessTrusted() {
            start()
            if MissingAccess.current == .profiles && !guide.isFirstPresentation { guide.showAccess() }
        } else {
            Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { timer in
                guard AXIsProcessTrusted() else { return }
                timer.invalidate()
                MainActor.assumeIsolated {
                    start()
                    guide.permissionGranted()
                }
            }
        }
        if guide.isFirstPresentation { guide.show() }
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        guard !isSnapshot else { return }
        LinkRouter.shared.handle(urls)
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        let guide = SetupGuide.shared
        if guide.window != nil || guide.isFirstPresentation { guide.show() } else { showSettings() }
        return true
    }

    @objc func hideToBackground() {
        LinkRouter.shared.closeSettings()
        settingsWindow?.close()
        SetupGuide.shared.window?.close()
    }
}

func installMainMenu() {
    let main = NSMenu()
    let appItem = NSMenuItem(); main.addItem(appItem)
    let appMenu = NSMenu()
    appMenu.addItem(withTitle: "About \(appDisplayName)", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
    appMenu.addItem(.separator())
    appMenu.addItem(withTitle: "Hide to Background", action: #selector(AppDelegate.hideToBackground), keyEquivalent: "q").target = appDelegate
    let quit = NSMenuItem(title: "Quit \(appDisplayName) Completely", action: #selector(AppDelegate.quitFromMenu), keyEquivalent: "q")
    quit.keyEquivalentModifierMask = [.command, .option]
    quit.target = appDelegate
    appMenu.addItem(quit)
    appItem.submenu = appMenu

    let editItem = NSMenuItem(); main.addItem(editItem)
    let edit = NSMenu(title: "Edit")
    edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
    edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
    edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
    edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
    edit.addItem(.separator())
    let emoji = edit.addItem(withTitle: "Emoji & Symbols", action: #selector(NSApplication.orderFrontCharacterPalette(_:)), keyEquivalent: " ")
    emoji.keyEquivalentModifierMask = [.command, .control]
    editItem.submenu = edit

    let windowItem = NSMenuItem(); main.addItem(windowItem)
    let window = NSMenu(title: "Window")
    window.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
    windowItem.submenu = window
    NSApp.mainMenu = main
}

extension AppDelegate {
    @objc func quitFromMenu() { quitCompletely() }
}
let appDelegate = AppDelegate()
app.delegate = appDelegate
installMainMenu()

func start() {
    settingsModel?.accessibilityAllowed = true
    catalog.writeDefaultConfig()
    overlay = Overlay()
    installTap()
    startSessionSnapshots()
    MenuBarController.shared.syncVisibility()
}

let args = CommandLine.arguments
let snapshotIndex = args.firstIndex(where: { $0.hasPrefix("--snapshot-") })
let isSnapshot = snapshotIndex != nil
if let i = snapshotIndex, i + 1 < args.count {
    snapshot(String(args[i].dropFirst("--snapshot-".count)), to: args[i + 1])
}
app.run()

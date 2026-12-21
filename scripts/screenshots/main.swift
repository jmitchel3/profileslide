// Renders docs/command-bar.png and docs/setup-tabs.png from the app's own views with made-up profiles.
// Run it with scripts/make-screenshots.sh, which compiles it in place of Sources/main.swift.
import SwiftUI

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
app.appearance = NSAppearance(named: .aqua)

// Declared by Sources/main.swift in the app.
var overlay: Overlay!
func quitCompletely() { NSApp.terminate(nil) }
func start() {}

/// The desk color from scripts/demo/scene.html.
let ground = NSColor(srgbRed: 0xcd / 255, green: 0xd1 / 255, blue: 0xd4 / 255, alpha: 1)

func profile(_ name: String, _ rgb: Int) -> Profile {
    let color = NSColor(srgbRed: CGFloat(rgb >> 16) / 255, green: CGFloat(rgb >> 8 & 255) / 255, blue: CGFloat(rgb & 255) / 255, alpha: 1)
    return Profile(dir: name, name: name, email: "", color: color, accountName: nil)
}

func commandBar() -> some View {
    let model = QuickSwitcherModel()
    model.load(profiles: [profile("Work", 0x1d4f91), profile("Personal", 0xcf432b), profile("Side Project", 0xf0b323), profile("Band", 0x1f6b4a)],
               openDirs: ["Work", "Personal", "Side Project"], focusedDir: "Work",
               sleeping: ["Band": ["https://docs.example.com/lisbon-tour-dates"]], chromeActive: true)
    model.query = "lisbon"
    model.receive([
        OpenTab(dir: "Personal", windowID: "1", tab: ChromeTab(id: "1", url: "https://flights.example.com/lisbon", title: "Flights to Lisbon")),
        OpenTab(dir: "Work", windowID: "2", tab: ChromeTab(id: "2", url: "https://calendar.example.com/lisbon-offsite", title: "Lisbon offsite agenda")),
    ])
    return QuickSwitcherView(model: model) { _, _ in }
}

func materials(in view: NSView) -> [NSVisualEffectView] {
    (view as? NSVisualEffectView).map { [$0] } ?? view.subviews.flatMap(materials)
}

/// Draws controls as they look in the frontmost window, without taking focus from another app.
final class FrontmostLookWindow: NSWindow {
    override var isKeyWindow: Bool { true }
    override var isMainWindow: Bool { true }
}

/// Shows the view briefly in a window of ours and captures that window, which needs no Screen Recording permission.
func capture(_ view: some View, to path: String) async {
    let host = NSHostingView(rootView: view.environment(\.controlActiveState, .key))
    let size = host.fittingSize
    let window = FrontmostLookWindow(contentRect: CGRect(origin: .zero, size: size), styleMask: .borderless, backing: .buffered, defer: false)
    let backdrop = NSView(frame: CGRect(origin: .zero, size: size))
    backdrop.wantsLayer = true
    backdrop.layer?.backgroundColor = ground.cgColor
    host.frame = backdrop.bounds
    backdrop.addSubview(host)
    window.contentView = backdrop
    NotificationCenter.default.post(name: NSWindow.didBecomeKeyNotification, object: window)
    window.hasShadow = false
    window.center()
    window.orderFrontRegardless()
    try? await Task.sleep(for: .milliseconds(300))
    // Sample the backdrop, not whatever is on the desktop.
    materials(in: host).forEach { $0.blendingMode = .withinWindow }
    try? await Task.sleep(for: .milliseconds(700))
    typealias CreateImage = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?
    guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImage"),
          let image = unsafeBitCast(symbol, to: CreateImage.self)(.null, 1 << 3, UInt32(window.windowNumber), (1 << 0) | (1 << 3))?
              .takeRetainedValue(),
          let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else {
        fputs("Couldn't capture \(path)\n", stderr)
        exit(1)
    }
    do { try png.write(to: URL(fileURLWithPath: path)) } catch { fputs("\(error)\n", stderr); exit(1) }
    print("\(path) (\(image.width)x\(image.height))")
    window.orderOut(nil)
}

Task {
    await capture(commandBar(), to: "docs/command-bar.png")
    await capture(SetupView(guide: .shared), to: "docs/setup-tabs.png")
    exit(0)
}
app.run()

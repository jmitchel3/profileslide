import Cocoa

private var emojiImages: [String: NSImage] = [:]
private let emojiCIContext = CIContext(options: [.useSoftwareRenderer: false])

/// Renders an emoji at crisp 2x Retina resolution, optionally desaturated (for closed profiles).
func emojiImage(_ e: String, size: CGFloat, gray: Bool) -> NSImage {
    let key = "\(e)|\(size)|\(gray)"
    if let img = emojiImages[key] { return img }
    let s = NSAttributedString(string: e, attributes: [.font: NSFont.systemFont(ofSize: size)])
    let rawSize = s.size()
    let sz = NSSize(width: ceil(rawSize.width) + 2, height: ceil(rawSize.height) + 2)
    let scale: CGFloat = 2
    let pxW = max(1, Int(ceil(sz.width * scale)))
    let pxH = max(1, Int(ceil(sz.height * scale)))

    guard let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: pxW, pixelsHigh: pxH,
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
        colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
    ) else {
        let fallback = NSImage(size: sz, flipped: false) { r in s.draw(in: r); return true }
        emojiImages[key] = fallback
        return fallback
    }
    rep.size = sz
    NSGraphicsContext.saveGraphicsState()
    if let ctx = NSGraphicsContext(bitmapImageRep: rep) {
        NSGraphicsContext.current = ctx
        ctx.imageInterpolation = .high
        s.draw(at: NSPoint(x: (sz.width - rawSize.width) / 2, y: (sz.height - rawSize.height) / 2))
    }
    NSGraphicsContext.restoreGraphicsState()

    var img = NSImage(size: sz)
    img.addRepresentation(rep)

    if gray, let ci = CIImage(bitmapImageRep: rep),
       let f = CIFilter(name: "CIColorControls") {
        f.setValue(ci, forKey: kCIInputImageKey)
        f.setValue(0, forKey: kCIInputSaturationKey)
        if let out = f.outputImage, let cg = emojiCIContext.createCGImage(out, from: ci.extent) {
            img = NSImage(cgImage: cg, size: sz)
        }
    }
    emojiImages[key] = img
    return img
}

private final class DotsCanvasView: NSView {
    var onDraw: ((NSRect) -> Void)?
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func draw(_ dirtyRect: NSRect) { onDraw?(dirtyRect) }
}

final class DotsView: NSView {
    private struct Dot: Equatable {
        let color: NSColor?
        let emoji: String
        let isOpen: Bool
        let sleeping: Bool
        let active: Bool
    }
    private var profiles: [Profile] = []
    private var dots: [Dot] = []
    private var sleepCache = SleepingProfileCache()
    private let moon = NSImage(systemSymbolName: "moon.fill", accessibilityDescription: "Sleeping")?
        .withSymbolConfiguration(.init(paletteColors: [.systemIndigo]))
    private var hoveredIndex: Int? { didSet { if hoveredIndex != oldValue { canvas.needsDisplay = true } } }
    private var trackingArea: NSTrackingArea?
    private let pillBackdrop = NSVisualEffectView()
    private let canvas = DotsCanvasView()
    var swipeProgress: Double = 0 {
        didSet {
            if abs(swipeProgress - oldValue) > 0.01 {
                updateBackdropFrame()
                canvas.needsDisplay = true
            }
        }
    }
    var label: String? { didSet { if label != oldValue { canvas.needsDisplay = true } } }

    let dot: CGFloat = 7, activeDot: CGFloat = 9, maxSpacing: CGFloat = 24
    /// Slim dots that fit between Chrome's New Tab button and the window's bottom edge.
    var compact = false {
        didSet {
            guard compact != oldValue else { return }
            pillBackdrop.layer?.cornerRadius = pillHeight / 2
            updateBackdropFrame()
            canvas.needsDisplay = true
        }
    }
    private var pillBottom: CGFloat { compact ? 1 : 2 }
    private var pillHeight: CGFloat { compact ? 17 : 30 }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        pillBackdrop.material = .popover
        pillBackdrop.blendingMode = .behindWindow
        pillBackdrop.state = .active
        pillBackdrop.wantsLayer = true
        pillBackdrop.layer?.cornerRadius = pillHeight / 2
        pillBackdrop.layer?.masksToBounds = true
        pillBackdrop.layer?.borderWidth = 0.5
        pillBackdrop.layer?.borderColor = NSColor.separatorColor.withAlphaComponent(0.35).cgColor
        addSubview(pillBackdrop)

        canvas.autoresizingMask = [.width, .height]
        canvas.frame = bounds
        canvas.onDraw = { [weak self] rect in self?.drawDots(rect) }
        addSubview(canvas)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }

    override func layout() {
        super.layout()
        canvas.frame = bounds
        updateBackdropFrame()
    }

    func update(_ profiles: [Profile], windows: WindowProfiles) {
        self.profiles = profiles // click targets track configuration even when the dots look identical
        let sleeping = sleepCache.read()
        let next = profiles.map { profile in
            let isOpen = windows.openDirs.contains(profile.dir)
            return Dot(color: profile.color, emoji: profile.settings.emoji, isOpen: isOpen,
                       sleeping: !isOpen && sleeping.contains(profile.dir), active: windows.focusedDir == profile.dir)
        }
        if let h = hoveredIndex, !profiles.indices.contains(h) { hoveredIndex = nil }
        updateBackdropFrame()
        if dots != next { dots = next; canvas.needsDisplay = true }
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let ta = trackingArea { removeTrackingArea(ta) }
        let ta = NSTrackingArea(rect: bounds,
                                options: [.mouseEnteredAndExited, .mouseMoved, .activeAlways, .inVisibleRect],
                                owner: self, userInfo: nil)
        addTrackingArea(ta)
        trackingArea = ta
    }

    private var effectiveSpacing: CGFloat {
        guard !profiles.isEmpty else { return maxSpacing }
        return min(maxSpacing, max(16, (bounds.width - 20) / CGFloat(profiles.count)))
    }

    private func pillRect() -> CGRect {
        let sp = effectiveSpacing
        let contentWidth = CGFloat(profiles.count) * sp
        let width = min(bounds.width - 4, contentWidth + 14)
        let swipeOffset = CGFloat(swipeProgress) * 8
        let x = max(2, min(bounds.width - width - 2, (bounds.width - width) / 2 + swipeOffset))
        return CGRect(x: x, y: pillBottom, width: max(0, width), height: pillHeight)
    }

    func containsDots(screenPoint: CGPoint) -> Bool {
        guard let window, window.isVisible else { return false }
        return pillRect().contains(convert(window.convertPoint(fromScreen: screenPoint), from: nil))
    }

    private func updateBackdropFrame() {
        pillBackdrop.isHidden = profiles.isEmpty
        if !profiles.isEmpty {
            pillBackdrop.frame = pillRect()
            pillBackdrop.layer?.borderColor = NSColor.separatorColor.withAlphaComponent(0.32).cgColor
        }
    }

    private func dotCenters() -> [CGPoint] {
        let sp = effectiveSpacing
        let total = CGFloat(profiles.count) * sp
        let pr = pillRect()
        let x0 = pr.midX - total / 2 + sp / 2
        let cy = pillBottom + pillHeight / 2
        return profiles.indices.map { CGPoint(x: x0 + CGFloat($0) * sp, y: cy) }
    }

    private func dotIndex(at point: CGPoint) -> Int? {
        let half = effectiveSpacing / 2
        return dotCenters().firstIndex(where: {
            abs($0.x - point.x) < half && point.y >= pillBottom && point.y <= pillBottom + pillHeight
        })
    }

    override func scrollWheel(with event: NSEvent) { handleAppKitGesture(event) }
    override func swipe(with event: NSEvent) { handleAppKitGesture(event) }

    override func mouseMoved(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        hoveredIndex = dotIndex(at: p)
    }

    override func mouseExited(with event: NSEvent) {
        hoveredIndex = nil
    }

    private var displayedLabel: String? {
        if let h = hoveredIndex, profiles.indices.contains(h), dots.indices.contains(h) {
            let p = profiles[h]
            let isOpen = dots[h].isOpen || dots[h].active
            if NSEvent.modifierFlags.contains(.option), !dots[h].active {
                return "Move tab → \(p.name)"
            }
            var parts = [p.name]
            if let shortcut = profileShortcutLabel(for: p.dir, index: h) { parts.append(shortcut) }
            if !isOpen { parts.append(dots[h].sleeping ? "sleeping" : "closed") }
            return parts.joined(separator: " · ")
        }
        return label
    }

    private func drawDots(_ dirtyRect: NSRect) {
        let centers = dotCenters()
        let scale: CGFloat = compact ? 0.75 : 1
        let haloSize: CGFloat = compact ? 16 : 24
        for (i, c) in centers.enumerated() where i < dots.count {
            let active = dots[i].active, isOpen = dots[i].isOpen
            let hovered = hoveredIndex == i
            let tintColor = dots[i].color ?? NSColor.controlAccentColor

            if active {
                let halo = CGRect(x: c.x - haloSize / 2, y: c.y - haloSize / 2, width: haloSize, height: haloSize)
                let bg = NSBezierPath(ovalIn: halo)
                tintColor.withAlphaComponent(0.18).setFill()
                bg.fill()
                tintColor.withAlphaComponent(0.32).setStroke()
                bg.lineWidth = 0.75
                bg.stroke()
            } else if hovered {
                let halo = CGRect(x: c.x - haloSize / 2 + 1, y: c.y - haloSize / 2 + 1, width: haloSize - 2, height: haloSize - 2)
                let bg = NSBezierPath(ovalIn: halo)
                NSColor.labelColor.withAlphaComponent(0.09).setFill()
                bg.fill()
            }

            if !dots[i].emoji.isEmpty {
                let size: CGFloat = (active ? 14.5 : (hovered ? 13.5 : 12.5)) * scale
                let img = emojiImage(dots[i].emoji, size: size, gray: !isOpen && !active && !hovered)
                let sz = img.size
                let alpha: CGFloat = active ? 1 : (hovered ? 0.95 : (isOpen ? 0.68 : 0.45))
                img.draw(in: CGRect(x: round(c.x - sz.width / 2), y: round(c.y - sz.height / 2),
                                    width: sz.width, height: sz.height),
                         from: .zero, operation: .sourceOver, fraction: alpha)
                if dots[i].sleeping {
                    let badge = CGRect(x: c.x + min(2, effectiveSpacing / 2 - 10), y: c.y - 11 * scale,
                                       width: 10 * scale, height: 10 * scale)
                    NSColor.windowBackgroundColor.setFill()
                    NSBezierPath(ovalIn: badge).fill()
                    moon?.draw(in: badge.insetBy(dx: 1, dy: 1))
                }
                continue
            }
            if dots[i].sleeping, let moon {
                moon.draw(in: CGRect(x: c.x - 6, y: c.y - 6, width: 12, height: 12))
                continue
            }
            let d = (active ? activeDot : (hovered ? dot + 1.5 : dot)) * scale
            let color = dots[i].color ?? NSColor.labelColor
            let path = NSBezierPath(ovalIn: CGRect(x: c.x - d / 2, y: c.y - d / 2, width: d, height: d))
            if isOpen || active {
                (active ? color : color.withAlphaComponent(hovered ? 0.85 : 0.45)).setFill(); path.fill()
            } else {
                (hovered ? color.withAlphaComponent(0.85) : NSColor.systemGray.withAlphaComponent(0.6)).setStroke()
                path.lineWidth = hovered ? 1.4 : 1
                path.stroke()
            }
        }
        if let text = displayedLabel, !text.isEmpty {
            let attrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 10.5, weight: .semibold),
                .foregroundColor: NSColor.labelColor.withAlphaComponent(0.9),
            ]
            let s = NSAttributedString(string: text, attributes: attrs)
            let sz = s.size()
            let padX: CGFloat = 8, padY: CGFloat = 2.5
            let pillW = min(bounds.width - 4, sz.width + padX * 2)
            let pillH = sz.height + padY * 2
            let tipRect = CGRect(x: (bounds.width - pillW) / 2, y: pillBottom + pillHeight + 4, width: pillW, height: pillH)
            let bg = NSBezierPath(roundedRect: tipRect, xRadius: pillH / 2, yRadius: pillH / 2)
            NSColor.windowBackgroundColor.withAlphaComponent(0.92).setFill()
            bg.fill()
            NSColor.separatorColor.withAlphaComponent(0.35).setStroke()
            bg.lineWidth = 0.5
            bg.stroke()
            let textRect = CGRect(x: tipRect.minX + padX, y: tipRect.minY + padY,
                                  width: tipRect.width - padX * 2, height: sz.height)
            s.draw(with: textRect, options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
        }
    }

    override func rightMouseDown(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        let menu = NSMenu()
        if let i = dotIndex(at: p), profiles.indices.contains(i), dots.indices.contains(i) {
            let target = profiles[i]
            let dotState = dots[i]
            let verb = dotState.isOpen ? "Switch to" : (dotState.sleeping ? "Wake" : "Open")
            let switchItem = menu.addItem(
                withTitle: "\(verb) \(target.name)",
                action: #selector(contextSwitchProfile(_:)), keyEquivalent: "")
            switchItem.target = self; switchItem.representedObject = target.dir

            if !dotState.active {
                let moveItem = menu.addItem(
                    withTitle: "Move Current Tab to \(target.name)",
                    action: #selector(contextMoveTab(_:)), keyEquivalent: "")
                moveItem.target = self; moveItem.representedObject = target.dir
            }
            if dotState.isOpen {
                let sleepItem = menu.addItem(
                    withTitle: "Sleep \(target.name) (Save & Close)",
                    action: #selector(contextSleepProfile(_:)), keyEquivalent: "")
                sleepItem.target = self; sleepItem.representedObject = target.dir
            }
            menu.addItem(.separator())
        }
        if dots.contains(where: \.active) {
            let rule = menu.addItem(withTitle: "Always Open This Site In", action: nil, keyEquivalent: "")
            let destinations = NSMenu()
            for profile in profiles {
                let duplicate = profiles.contains { $0.name == profile.name && $0.dir != profile.dir }
                let title = duplicate ? "\(profile.name) (\(profile.dir))" : profile.name
                let item = destinations.addItem(withTitle: title, action: #selector(routeSite(_:)), keyEquivalent: "")
                item.target = self
                item.representedObject = profile.dir
            }
            rule.submenu = destinations
            if zip(dots, profiles).contains(where: { $0.isOpen && !$0.active && !$1.settings.keepAwake }) {
                menu.addItem(withTitle: "Sleep Other Profiles…", action: #selector(sleepOthers), keyEquivalent: "").target = self
            }
            menu.addItem(.separator())
        }
        menu.addItem(withTitle: "Command Bar…", action: #selector(openQuickSwitcher), keyEquivalent: "").target = self
        menu.addItem(withTitle: "Settings…", action: #selector(openSettings), keyEquivalent: "").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit \(appDisplayName)", action: #selector(quit), keyEquivalent: "").target = self
        NSMenu.popUpContextMenu(menu, with: event, for: self)
    }

    @objc func contextSwitchProfile(_ sender: NSMenuItem) {
        guard let dir = sender.representedObject as? String,
              let p = profiles.first(where: { $0.dir == dir }) else { return }
        activateProfile(p)
    }

    @objc func contextMoveTab(_ sender: NSMenuItem) {
        guard let dir = sender.representedObject as? String,
              let p = profiles.first(where: { $0.dir == dir }) else { return }
        moveCurrentTab(to: p)
    }

    @objc func contextSleepProfile(_ sender: NSMenuItem) {
        guard let dir = sender.representedObject as? String,
              let p = profiles.first(where: { $0.dir == dir }) else { return }
        sleepProfile(p)
    }

    @objc private func routeSite(_ sender: NSMenuItem) {
        guard let dir = sender.representedObject as? String,
              let profile = orderedProfiles().first(where: { $0.dir == dir }) else { return }
        LinkRouter.shared.addRuleForCurrentSite(to: profile)
    }

    @objc private func sleepOthers() { sleepOtherProfiles() }

    @objc func openQuickSwitcher() { QuickSwitcher.shared.show(global: false) }
    @objc func openSettings() { showSettings() }
    @objc func quit() { quitCompletely() }

    private var pressedDot: String?

    override func hitTest(_ point: NSPoint) -> NSView? {
        // The visual effect backdrop is decorative. Keep drag tracking here.
        super.hitTest(point) == nil ? nil : self
    }

    override func mouseDown(with event: NSEvent) {
        pressedDot = nil
        let p = convert(event.locationInWindow, from: nil)
        guard let i = dotIndex(at: p), profiles.indices.contains(i) else { return }
        if event.modifierFlags.contains(.option), dots.indices.contains(i), !dots[i].active {
            moveCurrentTab(to: profiles[i])
        } else {
            pressedDot = profiles[i].dir
            hoveredIndex = i
        }
    }

    override func mouseDragged(with event: NSEvent) {
        guard pressedDot != nil else { return }
        mouseMoved(with: event)
    }

    override func mouseUp(with event: NSEvent) {
        defer { pressedDot = nil }
        guard let pressedDot, profiles.contains(where: { $0.dir == pressedDot }) else { return }
        mouseMoved(with: event)
        guard let index = hoveredIndex else { return }
        log(pressedDot == profiles[index].dir ? "dot click" : "dot drag")
        activateProfile(profiles[index])
    }
}

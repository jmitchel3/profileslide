import Foundation

/// A solid-color Chrome theme. Chrome only installs themes from its Web Store or from a folder
/// the user picks on the Extensions page, so ProfileSlide writes the folder and the user loads it.
nonisolated struct ProfileTheme: Equatable, Sendable {
    let rgb: Int

    static let presets: [(name: String, theme: ProfileTheme)] = [
        ("Blue", 0x1d4f91), ("Red", 0xc62828), ("Yellow", 0xf0b323), ("Green", 0x1f6b4a),
        ("Teal", 0x0f6e78), ("Orange", 0xc4560f), ("Pink", 0xc2476b), ("Graphite", 0x3f4549),
    ].map { ($0.0, ProfileTheme(rgb: $0.1)) }

    init(rgb: Int) { self.rgb = rgb & 0xffffff }

    var hex: String { String(format: "%06X", rgb) }
    private var presetName: String? { Self.presets.first { $0.theme == self }?.name }
    /// What the app calls this color, and what Chrome calls the theme.
    var name: String { presetName ?? "Custom \(hex)" }
    /// Names the color, so the right folder is easy to spot in Chrome's file picker.
    var folderName: String { presetName.map { "\($0) \(hex)" } ?? name }
    private var channels: [Int] { [rgb >> 16 & 255, rgb >> 8 & 255, rgb & 255] }

    /// WCAG relative luminance.
    private var luminance: Double {
        let c = channels.map { v -> Double in
            let x = Double(v) / 255
            return x <= 0.04045 ? x / 12.92 : pow((x + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * c[0] + 0.7152 * c[1] + 0.0722 * c[2]
    }

    /// White or near-black, whichever reads better on the frame.
    var text: ProfileTheme {
        let dark = ProfileTheme(rgb: 0x17191b)
        let onWhite = 1.05 / (luminance + 0.05), onDark = (luminance + 0.05) / (dark.luminance + 0.05)
        return onWhite >= onDark ? ProfileTheme(rgb: 0xffffff) : dark
    }

    /// Mixes away from the text color, so text on the result stays readable.
    private func shade(_ amount: Double) -> [Int] {
        let end = text.rgb == 0xffffff ? 0.0 : 255.0
        return channels.map { Int((Double($0) + (end - Double($0)) * amount).rounded()) }
    }

    var manifest: [String: Any] {
        let text = text.channels
        // Chrome fills the selected tab with the toolbar color.
        let colors: [String: [Int]] = [
            "frame": channels, "frame_inactive": channels, "toolbar": shade(0.22),
            "tab_text": text, "tab_background_text": text, "bookmark_text": text, "toolbar_button_icon": text,
            "omnibox_background": shade(0.42), "omnibox_text": text,
            // Without these, pages flash the toolbar color before they paint.
            "ntp_background": [255, 255, 255], "ntp_text": [23, 25, 27],
        ]
        return ["manifest_version": 3, "version": "1.0", "name": "ProfileSlide \(name)", "theme": ["colors": colors]]
    }

    func folder(in root: URL) -> URL { root.appendingPathComponent(folderName, isDirectory: true) }

    /// One folder per color. Chrome keeps reading it, so existing folders are never removed.
    func write(in root: URL) throws -> URL {
        let folder = folder(in: root)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try JSONSerialization.data(withJSONObject: manifest, options: [.prettyPrinted, .sortedKeys])
            .write(to: folder.appendingPathComponent("manifest.json"), options: .atomic)
        return folder
    }

    /// Writes every preset along with this theme, so all of them are there to pick in Chrome.
    func writeWithPresets(in root: URL) throws {
        for preset in Self.presets { _ = try preset.theme.write(in: root) }
        _ = try write(in: root)
    }

    /// The frame color of an installed theme, ours or from the Chrome Web Store.
    init?(installedAt pack: String) {
        var folder = URL(fileURLWithPath: pack)
        if folder.pathExtension == "pak" { folder.deleteLastPathComponent() }
        guard let data = try? Data(contentsOf: folder.appendingPathComponent("manifest.json")),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let colors = (json["theme"] as? [String: Any])?["colors"] as? [String: Any],
              let color = (colors["frame"] ?? colors["toolbar"]) as? [Double], color.count >= 3,
              color.prefix(3).allSatisfy({ (0...255).contains($0) }) else { return nil }
        self.init(rgb: Int(color[0]) << 16 | Int(color[1]) << 8 | Int(color[2]))
    }
}

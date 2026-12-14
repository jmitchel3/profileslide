import Foundation

nonisolated let logDir = FileManager.default.homeDirectoryForCurrentUser
    .appendingPathComponent("Library/Logs/ProfileSlide")
nonisolated let logURL = logDir.appendingPathComponent("poc.log")

/// Keep file IO off the event tap. One actor owns the formatter, the write
/// count and rotation, even when multiple tasks finish at the same time.
private actor LogWriter {
    static let shared = LogWriter()
    private let backup = logDir.appendingPathComponent("poc.log.1")
    private let timestamp = ISO8601DateFormatter()
    private var writes = 0

    func append(_ message: String, at date: Date) {
        let data = Data("\(timestamp.string(from: date)) \(message)\n".utf8)
        writes += 1
        if writes >= 50 {
            writes = 0
            if let size = (try? FileManager.default.attributesOfItem(atPath: logURL.path))?[.size] as? UInt64,
               size > 512 * 1024 {
                try? FileManager.default.removeItem(at: backup)
                try? FileManager.default.moveItem(at: logURL, to: backup)
            }
        }
        if let file = try? FileHandle(forWritingTo: logURL) {
            defer { try? file.close() }
            if (try? file.seekToEnd()) != nil { try? file.write(contentsOf: data) }
        } else {
            try? data.write(to: logURL, options: .withoutOverwriting)
        }
    }
}

nonisolated func log(_ message: String) {
    let now = Date()
    Task { await LogWriter.shared.append(message, at: now) }
}

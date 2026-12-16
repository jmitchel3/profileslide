import AppKit

let chromeBundleID = "com.google.Chrome"

/// LaunchServices may ignore `open --args` on the second request while Chrome
/// is starting up. Deliver URLs directly to Chrome's executable on warm and
/// cold starts so its own single-instance handoff processes each batch.
func chromeProfileProcess(dir: String, urls: [String], runningExecutable: URL?) -> Process {
    let p = Process()
    var executable = runningExecutable
    if executable == nil && !urls.isEmpty,
       let bundle = NSWorkspace.shared.urlForApplication(withBundleIdentifier: chromeBundleID) {
        executable = Bundle(url: bundle)?.executableURL
    }
    if let execURL = executable {
        p.executableURL = execURL
        p.arguments = ["--profile-directory=\(dir)"] + urls
    } else {
        p.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        p.arguments = ["-b", chromeBundleID, "--args", "--profile-directory=\(dir)"] + urls
    }
    p.standardOutput = FileHandle.nullDevice
    p.standardError = FileHandle.nullDevice
    return p
}

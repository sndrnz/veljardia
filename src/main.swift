import AppKit

// Opens every link or file it receives in Ardia, in the profile set in Info.plist.
// The profile is addressed by its ID, so renaming it in Ardia doesn't break the app.
let info = Bundle.main.infoDictionary ?? [:]
let profileID = info["ArdiaProfileID"] as? String ?? "default"
let profileName = info["ArdiaProfileName"] as? String ?? profileID
let logURL = FileManager.default.homeDirectoryForCurrentUser
    .appendingPathComponent("Library/Logs/ArdiaProfileOpener.log")

func fourCC(_ s: String) -> UInt32 { s.utf8.reduce(0) { ($0 << 8) | UInt32($1) } }

func log(_ msg: String) {
    let line = "[\(Date())] [\(profileName)] \(msg)\n"
    if let h = try? FileHandle(forWritingTo: logURL) {
        h.seekToEndOfFile(); h.write(Data(line.utf8)); try? h.close()
    } else {
        try? Data(line.utf8).write(to: logURL)
    }
}

func asString(_ s: String) -> String {
    "\"" + s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
}

func openInArdia(_ urls: [String]) {
    guard !urls.isEmpty else { return }
    let tabs = urls.map { "make new tab with properties {URL:\(asString($0))}" }.joined(separator: "\n")
    let source = """
    tell application "Ardia"
        if (count windows) = 0 then make new window
        focus profile id \(asString(profileID))
        \(tabs)
        activate
    end tell
    """
    var error: NSDictionary?
    NSAppleScript(source: source)?.executeAndReturnError(&error)
    if let error {
        log("AppleScript failed (\(error[NSAppleScript.errorMessage] ?? error)); falling back to plain open: \(urls)")
        if let ardia = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.ardia.browser") {
            NSWorkspace.shared.open(urls.compactMap(URL.init(string:)), withApplicationAt: ardia,
                                    configuration: NSWorkspace.OpenConfiguration())
        }
    } else {
        log("opened: \(urls)")
    }
}

final class Delegate: NSObject, NSApplicationDelegate {
    var quitTimer: Timer?

    func applicationWillFinishLaunching(_ n: Notification) {
        let m = NSAppleEventManager.shared()
        m.setEventHandler(self, andSelector: #selector(handle(_:reply:)), forEventClass: fourCC("GURL"), andEventID: fourCC("GURL"))
        m.setEventHandler(self, andSelector: #selector(handle(_:reply:)), forEventClass: fourCC("aevt"), andEventID: fourCC("odoc"))
    }

    func applicationDidFinishLaunching(_ n: Notification) { armQuitTimer() }

    @objc func handle(_ event: NSAppleEventDescriptor, reply: NSAppleEventDescriptor) {
        var urls: [String] = []
        if let direct = event.paramDescriptor(forKeyword: fourCC("----")) {
            let items = direct.descriptorType == fourCC("list")
                ? (0..<direct.numberOfItems).compactMap { direct.atIndex($0 + 1) } : [direct]
            for item in items {
                if event.eventID == fourCC("odoc"), let f = item.fileURLValue { urls.append(f.absoluteString) }
                else if let s = item.stringValue { urls.append(s) }
            }
        }
        openInArdia(urls)
        armQuitTimer()
    }

    func armQuitTimer() {
        quitTimer?.invalidate()
        quitTimer = Timer.scheduledTimer(withTimeInterval: 3, repeats: false) { _ in NSApp.terminate(nil) }
    }
}

let app = NSApplication.shared
let delegate = Delegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()

import AppKit

// Opens every link or file it receives in Ardia, in the profile set in Info.plist.
// It drives Ardia through its `ardia call` CLI (the control socket): the front window
// switches to the profile and each link opens there in a new tab. Opened on its own (from
// Finder, Raycast or the Dock), it just switches the front window to the profile. The
// profile is addressed by its ID, so renaming it in Ardia doesn't break the app.
let info = Bundle.main.infoDictionary ?? [:]
let profileID = info["ArdiaProfileID"] as? String ?? "default"
let profileName = info["ArdiaProfileName"] as? String ?? profileID
let home = FileManager.default.homeDirectoryForCurrentUser
let cliPath = (info["ArdiaCLI"] as? String).map { ($0 as NSString).expandingTildeInPath }
    ?? home.appendingPathComponent(".local/bin/ardia").path
let ardiaBundleID = "com.ardia.browser"
let logURL = home.appendingPathComponent("Library/Logs/ArdiaProfileOpener.log")

func fourCC(_ s: String) -> UInt32 { s.utf8.reduce(0) { ($0 << 8) | UInt32($1) } }

func log(_ msg: String) {
    let line = "[\(Date())] [\(profileName)] \(msg)\n"
    if let h = try? FileHandle(forWritingTo: logURL) {
        h.seekToEndOfFile(); h.write(Data(line.utf8)); try? h.close()
    } else {
        try? Data(line.utf8).write(to: logURL)
    }
}

struct CLIError: Error, CustomStringConvertible {
    let status: Int32
    let description: String
}

/// Runs `ardia call <method> --params <json> --json` and returns the parsed result.
@discardableResult
func ardia(_ method: String, _ params: [String: Any] = [:]) throws -> Any {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: cliPath)
    let json = String(data: try JSONSerialization.data(withJSONObject: params), encoding: .utf8)!
    p.arguments = ["call", method, "--params", json, "--json"]
    let out = Pipe(), err = Pipe()
    p.standardOutput = out
    p.standardError = err
    try p.run()
    let data = out.fileHandleForReading.readDataToEndOfFile()
    let errText = String(data: err.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
    p.waitUntilExit()
    guard p.terminationStatus == 0 else {
        throw CLIError(status: p.terminationStatus,
                       description: "\(method): \(errText.trimmingCharacters(in: .whitespacesAndNewlines))")
    }
    return try JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])
}

/// The windows Ardia reports; launches Ardia first if its control socket isn't reachable.
func ardiaWindows() throws -> [[String: Any]] {
    do {
        return try ardia("windows") as? [[String: Any]] ?? []
    } catch let e as CLIError where e.status == 2 {
        log("Ardia not reachable, launching it")
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: ardiaBundleID) else { throw e }
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
        // Give Ardia up to 20 s to answer, then up to 5 s more to restore its windows, so
        // nothing opens in an extra window next to the restored ones.
        for _ in 0..<40 {
            Thread.sleep(forTimeInterval: 0.5)
            guard var windows = try? ardia("windows") as? [[String: Any]] else { continue }
            for _ in 0..<10 where windows.isEmpty {
                Thread.sleep(forTimeInterval: 0.5)
                windows = (try? ardia("windows") as? [[String: Any]]) ?? windows
            }
            return windows
        }
        throw e
    }
}

/// Brings Ardia's front window to the profile and opens `urls` there in new tabs. With no
/// URLs it only switches the profile. Without a window it opens one in the profile.
func openInArdia(_ urls: [String]) {
    do {
        let normal = try ardiaWindows().filter { $0["kind"] as? String == "normal" }
        let front = normal.first { $0["focused"] as? Bool == true } ?? normal.first
        var pending = urls
        let windowID: String
        if let id = front?["id"] as? String {
            windowID = id
            if front?["profile"] as? String != profileID {
                try ardia("windows.switchProfile", ["window": windowID, "profile": profileID])
            }
        } else {
            var params: [String: Any] = ["profile": profileID]
            if !pending.isEmpty { params["url"] = pending.removeFirst() }
            let w = try ardia("windows.create", params) as? [String: Any]
            guard let id = w?["id"] as? String else { throw CLIError(status: 1, description: "windows.create: no window id") }
            windowID = id
        }
        for url in pending {
            try ardia("run", ["command": "newTab", "window": windowID])
            let w = try ardia("windows.get", ["window": windowID]) as? [String: Any]
            guard let tab = w?["activeTab"] as? String else { throw CLIError(status: 1, description: "windows.get: no active tab") }
            try ardia("tabs.navigate", ["tab": tab, "url": url])
        }
        try ardia("windows.focus", ["window": windowID])
        if let running = NSRunningApplication.runningApplications(withBundleIdentifier: ardiaBundleID).first {
            NSApp.yieldActivation(to: running)
            running.activate()
        }
        log(urls.isEmpty ? "switched to the profile" : "opened: \(urls)")
    } catch {
        log("ardia CLI failed (\(error)); falling back to plain open: \(urls)")
        if let ardiaURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: ardiaBundleID) {
            if urls.isEmpty {
                NSWorkspace.shared.openApplication(at: ardiaURL, configuration: NSWorkspace.OpenConfiguration())
            } else {
                NSWorkspace.shared.open(urls.compactMap(URL.init(string:)), withApplicationAt: ardiaURL,
                                        configuration: NSWorkspace.OpenConfiguration())
            }
        }
    }
}

final class Delegate: NSObject, NSApplicationDelegate {
    var quitTimer: Timer?

    func applicationWillFinishLaunching(_ n: Notification) {
        let m = NSAppleEventManager.shared()
        m.setEventHandler(self, andSelector: #selector(handle(_:reply:)), forEventClass: fourCC("GURL"), andEventID: fourCC("GURL"))
        m.setEventHandler(self, andSelector: #selector(handle(_:reply:)), forEventClass: fourCC("aevt"), andEventID: fourCC("odoc"))
        // A launch without links (Finder, Raycast, Dock) sends "oapp" in place of GURL/odoc,
        // and opening it again while it still runs sends "rapp".
        m.setEventHandler(self, andSelector: #selector(handle(_:reply:)), forEventClass: fourCC("aevt"), andEventID: fourCC("oapp"))
        m.setEventHandler(self, andSelector: #selector(handle(_:reply:)), forEventClass: fourCC("aevt"), andEventID: fourCC("rapp"))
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

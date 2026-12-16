import AppKit
import Network
import Security
import ApplicationServices

@main final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var listener: NWListener?
    private var statusItem: NSStatusItem?
    private var playButton: NSButton?
    private var libraryMenu: NSMenu?
    private let queue = DispatchQueue(label: "com.omoni.web.server")
    private var commands: [[String: String]] = []
    private var snapshot: [String: Any] = [:]
    private let service = "com.omoni.web.spotify"
    private var quitting = false
    static func main() { let app = NSApplication.shared; let delegate = AppDelegate(); app.delegate = delegate; app.setActivationPolicy(.accessory); app.run(); _ = delegate }
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Keep all four controls together so macOS cannot separate them.
        let item = NSStatusBar.system.statusItem(withLength: 100)
        guard let bar = item.button else { return }
        let menu = NSMenu(); menu.delegate = self; libraryMenu = menu; statusItem = item
        addBarButton(to: bar, x: 0, symbol: "music.note", label: "Library and search", action: #selector(showLibraryMenu(_:)))
        addBarButton(to: bar, x: 25, symbol: "backward.end.fill", label: "Previous track", action: #selector(previousTrack))
        playButton = addBarButton(to: bar, x: 50, symbol: "play.fill", label: "Play", action: #selector(togglePlayback))
        addBarButton(to: bar, x: 75, symbol: "forward.end.fill", label: "Next track", action: #selector(nextTrack))
        do {
            let params = NWParameters.tcp; params.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: 8888)
            let server = try NWListener(using: params); listener = server
            server.newConnectionHandler = { [weak self] connection in guard let self = self else { return }; connection.start(queue: self.queue); self.receive(connection, Data()) }
            server.stateUpdateHandler = { [weak self] state in
                switch state {
                case .ready: DispatchQueue.main.async { self?.openPlayer() }
                case .failed(let error): DispatchQueue.main.async { let alert = NSAlert(); alert.messageText = "Omoni couldn’t start"; alert.informativeText = "Quit any other Omoni app and try again.\n\n\(error.localizedDescription)"; alert.runModal(); NSApp.terminate(nil) }
                default: break
                }
            }
            server.start(queue: queue)
        } catch { let alert = NSAlert(); alert.messageText = "Omoni couldn’t start"; alert.informativeText = error.localizedDescription; alert.runModal(); NSApp.terminate(nil) }
    }
    @discardableResult private func addBarButton(to bar: NSStatusBarButton, x: CGFloat, symbol: String, label: String, action: Selector) -> NSButton {
        let button = NSButton(frame: NSRect(x: x, y: 0, width: 25, height: NSStatusBar.system.thickness))
        button.isBordered = false; button.imagePosition = .imageOnly
        button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: label)
        button.image?.isTemplate = true; button.toolTip = label; button.setAccessibilityLabel(label)
        button.target = self; button.action = action; bar.addSubview(button)
        return button
    }
    @objc private func showLibraryMenu(_ sender: NSButton) {
        libraryMenu?.popUp(positioning: nil, at: NSPoint(x: 0, y: 0), in: sender)
    }
    private func updatePlayIcon() {
        let playing = snapshot["playing"] as? Bool == true
        let label = playing ? "Pause" : "Play"
        playButton?.image = NSImage(systemSymbolName: playing ? "pause.fill" : "play.fill", accessibilityDescription: label)
        playButton?.image?.isTemplate = true; playButton?.toolTip = label; playButton?.setAccessibilityLabel(label)
    }
    func menuWillOpen(_ menu: NSMenu) {
        menu.removeAllItems()
        let title = (snapshot["title"] as? String) ?? "Omoni"
        let artist = (snapshot["artist"] as? String) ?? "Open Omoni to connect"
        let heading = NSMenuItem(title: String(title.prefix(55)), action: nil, keyEquivalent: ""); heading.isEnabled = false; menu.addItem(heading)
        let subheading = NSMenuItem(title: String(artist.prefix(55)), action: nil, keyEquivalent: ""); subheading.isEnabled = false; menu.addItem(subheading)
        menu.addItem(.separator())
        add(menu, "Previous Track", #selector(previousTrack))
        add(menu, (snapshot["playing"] as? Bool == true) ? "Pause" : "Play", #selector(togglePlayback))
        add(menu, "Next Track", #selector(nextTrack))
        menu.addItem(.separator())
        add(menu, "Search Songs and Artists…", #selector(search))
        submenu(menu, title: "Search Results", key: "results")
        submenu(menu, title: "Playlists", key: "playlists")
        submenu(menu, title: "Saved Albums", key: "albums")
        submenu(menu, title: "Liked Songs", key: "liked")
        add(menu, "Refresh Library", #selector(refreshLibrary))
        if let problem = snapshot["message"] as? String, !problem.isEmpty { menu.addItem(.separator()); let m = NSMenuItem(title: String(problem.prefix(80)), action: nil, keyEquivalent: ""); m.isEnabled = false; menu.addItem(m) }
        menu.addItem(.separator()); add(menu, "Show Omoni Window", #selector(showPlayer)); add(menu, "Hide Omoni Window", #selector(hidePlayer)); add(menu, "Sign Out", #selector(signOut)); add(menu, "Quit Omoni", #selector(quit))
    }
    private func add(_ menu: NSMenu, _ title: String, _ action: Selector) { let item = NSMenuItem(title: title, action: action, keyEquivalent: ""); item.target = self; menu.addItem(item) }
    private func submenu(_ menu: NSMenu, title: String, key: String) {
        let parent = NSMenuItem(title: title, action: nil, keyEquivalent: ""); let child = NSMenu(title: title)
        let items = snapshot[key] as? [[String: String]] ?? []
        if items.isEmpty { let empty = NSMenuItem(title: key == "results" ? "Search to see results" : "No items loaded", action: nil, keyEquivalent: ""); empty.isEnabled = false; child.addItem(empty) }
        for data in items.prefix(50) {
            let item = NSMenuItem(title: String((data["name"] ?? "Untitled").prefix(70)), action: #selector(selectItem(_:)), keyEquivalent: "")
            item.target = self; item.representedObject = data; child.addItem(item)
        }
        parent.submenu = child; menu.addItem(parent)
    }
    @objc func selectItem(_ sender: NSMenuItem) { guard let item = sender.representedObject as? [String:String], let uri = item["uri"], let kind = item["kind"] else { return }; enqueue(["type":"select", "uri":uri, "kind":kind]) }
    @objc func search() { NSApp.activate(ignoringOtherApps: true); let alert = NSAlert(); alert.messageText = "Search Spotify"; alert.informativeText = "Enter a song or artist name."; alert.addButton(withTitle:"Search"); alert.addButton(withTitle:"Cancel"); let field = NSTextField(frame: NSRect(x:0,y:0,width:280,height:24)); alert.accessoryView = field; alert.window.initialFirstResponder = field; if alert.runModal() == .alertFirstButtonReturn { let value = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines); if !value.isEmpty { snapshot["results"] = [["name":"Searching…"]]; enqueue(["type":"search", "query":value]) } } }
    @objc func refreshLibrary() { enqueue(["type":"refresh"]) }
    @objc func previousTrack() { enqueue(["type":"previous"]) }; @objc func togglePlayback() { enqueue(["type":"toggle"]) }; @objc func nextTrack() { enqueue(["type":"next"]) }; @objc func signOut() { enqueue(["type":"logout"]); showPlayer() }
    private func enqueue(_ command: [String:String]) { queue.async { [weak self] in guard let self = self else { return }; if self.commands.count < 20 { self.commands.append(command) } } }
    private func receive(_ connection: NWConnection, _ buffer: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] data, _, complete, error in
            guard let self = self else { connection.cancel(); return }; var all = buffer; if let data = data { all.append(data) }
            guard all.count <= 131072 else { connection.cancel(); return }
            guard let boundary = all.range(of: Data("\r\n\r\n".utf8)) else { if !complete && error == nil { self.receive(connection, all) } else { connection.cancel() }; return }
            let headers = String(data: all[..<boundary.lowerBound], encoding: .utf8) ?? ""
            let lengthLine = headers.components(separatedBy:"\r\n").first { $0.lowercased().hasPrefix("content-length:") }
            let length = Int(lengthLine?.split(separator: ":", maxSplits: 1).last?.trimmingCharacters(in:.whitespaces) ?? "0") ?? 0
            guard length >= 0 && length <= 65536 else { connection.cancel(); return }
            let body = all[boundary.upperBound...]
            if body.count < length { if !complete && error == nil { self.receive(connection, all) } else { connection.cancel() }; return }
            self.handle(connection, headers: headers, body: Data(body.prefix(length)))
        }
    }
    private func handle(_ connection: NWConnection, headers: String, body: Data) {
        let lines = headers.components(separatedBy:"\r\n"), parts = (lines.first ?? "").split(separator:" ")
        let path = parts.count > 1 ? parts[1].split(separator:"?", maxSplits:1).first.map(String.init) ?? "" : ""
        let method = parts.first.map(String.init) ?? ""
        let host = lines.first { $0.lowercased().hasPrefix("host:") }?.lowercased() ?? ""
        let origin = lines.first { $0.lowercased().hasPrefix("origin:") }?.lowercased() ?? ""
        let custom = lines.contains { $0.lowercased() == "x-omoni-request: 1" }
        let local = host == "host: 127.0.0.1:8888"
        let internalRequest = local && custom && (origin.isEmpty || origin == "origin: http://127.0.0.1:8888")
        var status = "200 OK", type = "application/json", response = Data("{}".utf8)
        if local && method == "GET" && (path == "/" || path == "/callback"), let url = Bundle.main.url(forResource:"index", withExtension:"html") {
            type = "text/html; charset=utf-8"; response = (try? Data(contentsOf:url)) ?? Data()
        } else if internalRequest && method == "GET" && path == "/command" {
            response = (try? JSONSerialization.data(withJSONObject:["commands":commands])) ?? Data("{}".utf8); commands.removeAll()
        } else if internalRequest && method == "POST" && path == "/state", let state = (try? JSONSerialization.jsonObject(with: body)) as? [String:Any] {
            DispatchQueue.main.async { self.snapshot = state; self.updatePlayIcon() }
        } else if internalRequest && method == "GET" && path == "/auth" {
            response = (try? JSONSerialization.data(withJSONObject:["refresh":self.readKey() ?? ""])) ?? Data("{}".utf8)
        } else if internalRequest && method == "POST" && path == "/auth", let data = (try? JSONSerialization.jsonObject(with:body)) as? [String:String] {
            if !self.saveKey(data["refresh"] ?? "") { status = "500 Internal Server Error" }
        } else if internalRequest && method == "POST" && path == "/minimize" {
            DispatchQueue.main.async { self.minimizeOmoni(interactive: false) }
        } else if internalRequest && method == "POST" && path == "/quit-ack" {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { self.finishQuit() }
        } else { status = "404 Not Found" }
        let header = "HTTP/1.1 \(status)\r\nContent-Type: \(type)\r\nCache-Control: no-store\r\nX-Content-Type-Options: nosniff\r\nContent-Length: \(response.count)\r\nConnection: close\r\n\r\n"
        var output = Data(header.utf8); output.append(response); connection.send(content:output, completion:.contentProcessed { _ in connection.cancel() })
    }
    private func readKey() -> String? { let query:[String:Any] = [kSecClass as String:kSecClassGenericPassword,kSecAttrService as String:service,kSecAttrAccount as String:"refresh",kSecReturnData as String:true,kSecMatchLimit as String:kSecMatchLimitOne]; var result: CFTypeRef?; guard SecItemCopyMatching(query as CFDictionary,&result) == errSecSuccess, let data = result as? Data else { return nil }; return String(data:data,encoding:.utf8) }
    private func saveKey(_ value:String) -> Bool {
        let query:[String:Any] = [kSecClass as String:kSecClassGenericPassword,kSecAttrService as String:service,kSecAttrAccount as String:"refresh"]
        if value.isEmpty { let result = SecItemDelete(query as CFDictionary); return result == errSecSuccess || result == errSecItemNotFound }
        let attributes = [kSecValueData as String:Data(value.utf8)] as CFDictionary
        let updated = SecItemUpdate(query as CFDictionary, attributes)
        if updated == errSecSuccess { return true }
        guard updated == errSecItemNotFound else { return false }
        var item = query; item[kSecValueData as String] = Data(value.utf8)
        return SecItemAdd(item as CFDictionary,nil) == errSecSuccess
    }
    @objc func openPlayer() {
        guard let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier:"com.google.Chrome"), let chrome = Bundle(url:appURL)?.executableURL else { let alert = NSAlert(); alert.messageText = "Google Chrome is needed"; alert.informativeText = "Install Google Chrome, then open Omoni again."; alert.runModal(); return }
        let process = Process(); process.executableURL = chrome; process.arguments = ["--app=http://127.0.0.1:8888/", "--window-size=780,460"]
        do { try process.run() } catch { let alert = NSAlert(); alert.messageText = "Couldn’t open Chrome"; alert.informativeText = error.localizedDescription; alert.runModal() }
    }
    @objc func showPlayer() { if !setMinimized(false) { openPlayer() } }
    @objc func hidePlayer() { minimizeOmoni(interactive: true) }
    private func minimizeOmoni(interactive: Bool) {
        guard AXIsProcessTrusted() else {
            if interactive {
                NSApp.activate(ignoringOtherApps: true)
                let alert = NSAlert(); alert.messageText = "Omoni cannot access window controls yet"
                alert.informativeText = "In System Preferences → Security & Privacy → Privacy → Accessibility, enable this exact copy of Omoni. If it is already checked, remove the old Omoni entry and add this copy again, then quit and reopen Omoni.\n\nCurrent app: \(Bundle.main.bundleURL.path)"
                alert.addButton(withTitle: "Open Privacy Settings"); alert.addButton(withTitle: "Show This App"); alert.addButton(withTitle: "Not Now")
                let choice = alert.runModal()
                if choice == .alertFirstButtonReturn, let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") { NSWorkspace.shared.open(url) }
                else if choice == .alertSecondButtonReturn { NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL]) }
            }
            return
        }
        if !setMinimized(true) && interactive {
            let alert = NSAlert(); alert.messageText = "Omoni’s window wasn’t found"
            alert.informativeText = "Open Omoni Music Player in Chrome, then try Hide Omoni Window again. Other Chrome windows will stay open."
            alert.runModal()
        }
    }
    private func playerWindows() -> [(NSRunningApplication, AXUIElement)] {
        guard AXIsProcessTrusted() else { return [] }
        var found: [(NSRunningApplication, AXUIElement)] = []
        for app in NSRunningApplication.runningApplications(withBundleIdentifier:"com.google.Chrome") {
            let ax = AXUIElementCreateApplication(app.processIdentifier); var value: CFTypeRef?
            guard AXUIElementCopyAttributeValue(ax,kAXWindowsAttribute as CFString,&value) == .success, let windows = value as? [AXUIElement] else { continue }
            for window in windows {
                var value: CFTypeRef?; AXUIElementCopyAttributeValue(window,kAXTitleAttribute as CFString,&value)
                let title = (value as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                if title == "Omoni Music Player" || title == "Omoni Music Player - Google Chrome" || title == "Omoni" || title == "Omoni - Google Chrome" {
                    found.append((app, window))
                }
            }
        }
        return found
    }
    private func setMinimized(_ minimized: Bool) -> Bool {
        var changed = false
        for (app, window) in playerWindows() {
            let result = AXUIElementSetAttributeValue(window,kAXMinimizedAttribute as CFString,minimized ? kCFBooleanTrue : kCFBooleanFalse)
            if result == .success { changed = true; if !minimized { app.activate(options:[.activateIgnoringOtherApps]) } }
            else if minimized {
                var button: CFTypeRef?
                if AXUIElementCopyAttributeValue(window,kAXMinimizeButtonAttribute as CFString,&button) == .success, let button = button, CFGetTypeID(button) == AXUIElementGetTypeID() {
                    if AXUIElementPerformAction(button as! AXUIElement,kAXPressAction as CFString) == .success { changed = true }
                }
            }
        }
        return changed
    }
    private func closePlayerWindows() -> Bool {
        let windows = playerWindows(); guard !windows.isEmpty else { return false }
        var closed = false
        for (_, window) in windows {
            var button: CFTypeRef?
            if AXUIElementCopyAttributeValue(window,kAXCloseButtonAttribute as CFString,&button) == .success, let button = button, CFGetTypeID(button) == AXUIElementGetTypeID() {
                if AXUIElementPerformAction(button as! AXUIElement,kAXPressAction as CFString) == .success { closed = true }
            }
        }
        return closed
    }
    @objc func quit() {
        guard !quitting else { return }
        quitting = true
        queue.async { self.commands.removeAll(); self.commands.append(["type":"shutdown"]) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 8) {
            guard self.quitting else { return }
            if self.closePlayerWindows() { self.quitting = false; NSApplication.shared.terminate(nil); return }
            self.quitting = false
            let alert = NSAlert(); alert.messageText = "Omoni couldn’t reach its player"
            alert.informativeText = "If music is still playing, close the Omoni Music Player window in Chrome. You can then quit Omoni."
            alert.addButton(withTitle: "Quit Anyway"); alert.addButton(withTitle: "Keep Open")
            if alert.runModal() == .alertFirstButtonReturn { NSApplication.shared.terminate(nil) }
        }
    }
    private func finishQuit() {
        guard quitting else { return }
        quitting = false
        _ = closePlayerWindows()
        NSApplication.shared.terminate(nil)
    }
    func applicationWillTerminate(_ notification: Notification) { listener?.cancel() }
}

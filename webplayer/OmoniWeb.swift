import AppKit
import Network
import Security

@main final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate, NSWindowDelegate {
    private var listener: NWListener?
    private var statusItem: NSStatusItem?
    private var playButton: NSButton?
    private var libraryMenu: NSMenu?
    private var playerWindow: NSWindow?
    private var playerTitle: NSTextField?
    private var playerArtist: NSTextField?
    private var playerStatus: NSTextField?
    private var windowPlayButton: NSButton?
    private let queue = DispatchQueue(label: "com.omoni.web.server")
    private var commands: [[String: String]] = []
    private var snapshot: [String: Any] = [:]
    private let service = "com.omoni.web.spotify"
    private var quitting = false
    private var chromeApp: NSRunningApplication?
    private var launchingChrome = false
    private var hideWhenReady = false
    private var headlessProcess: Process?
    private var switchingPlayer = false
    private let headlessPreference = "experimentalHeadlessChrome"
    private var prefersHeadless: Bool { UserDefaults.standard.object(forKey: headlessPreference) as? Bool ?? true }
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
                case .ready: DispatchQueue.main.async { self?.startPreferredPlayer() }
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
        windowPlayButton?.image = NSImage(systemSymbolName: playing ? "pause.fill" : "play.fill", accessibilityDescription: label)
        windowPlayButton?.toolTip = label; windowPlayButton?.setAccessibilityLabel(label)
        playerTitle?.stringValue = snapshot["title"] as? String ?? "Omoni Music Player"
        playerArtist?.stringValue = snapshot["artist"] as? String ?? "Connect Spotify to get started"
        playerStatus?.stringValue = snapshot["message"] as? String ?? ""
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
        menu.addItem(.separator()); add(menu, "Show Player Window", #selector(showPlayer)); add(menu, "Hide Player Window", #selector(hidePlayer)); add(menu, "Show Spotify Sign-in", #selector(showSignIn))
        if prefersHeadless { add(menu, "Use Chrome Window Instead", #selector(useWindowedChrome)) }
        else { add(menu, "Try Chrome Without Dock Icon", #selector(useHeadlessChrome)) }
        add(menu, "Sign Out", #selector(signOut)); add(menu, "Quit Omoni", #selector(quit))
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
    @objc func previousTrack() { enqueue(["type":"previous"]) }; @objc func togglePlayback() { enqueue(["type":"toggle"]) }; @objc func nextTrack() { enqueue(["type":"next"]) }; @objc func signOut() {
        enqueue(["type":"logout"])
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { self.useWindowedChrome() }
    }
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
            DispatchQueue.main.async { self.playerReady() }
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
    private func chromeProfile() throws -> URL {
        let support = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
        let profile = support.appendingPathComponent("Omoni Music Player/Chrome Profile", isDirectory: true)
        try FileManager.default.createDirectory(at: profile, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        return profile
    }
    private func startPreferredPlayer() {
        if prefersHeadless, let token = readKey(), !token.isEmpty { startHeadlessChrome() }
        else { openPlayer() }
    }
    private func playerReady() {
        if headlessProcess?.isRunning == true { return }
        hideDedicatedChrome(interactive: false)
        if prefersHeadless, let token = readKey(), !token.isEmpty, !switchingPlayer {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { self.switchPlayer(toHeadless: true) }
        }
    }
    private func startHeadlessChrome() {
        guard headlessProcess?.isRunning != true else { return }
        guard let chromeURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.google.Chrome"), let executable = Bundle(url: chromeURL)?.executableURL else {
            snapshot["message"] = "Install Google Chrome to use Omoni."; updatePlayIcon(); return
        }
        do {
            let profile = try chromeProfile()
            let process = Process(); process.executableURL = executable
            process.arguments = ["--user-data-dir=\(profile.path)", "--headless=new", "--no-first-run", "--no-default-browser-check", "--autoplay-policy=no-user-gesture-required", "http://127.0.0.1:8888/"]
            if let discard = FileHandle(forWritingAtPath: "/dev/null") { process.standardOutput = discard; process.standardError = discard }
            process.terminationHandler = { [weak self] ended in
                DispatchQueue.main.async {
                    guard let self = self, self.headlessProcess === ended, !self.switchingPlayer, !self.quitting else { return }
                    self.headlessProcess = nil
                    self.snapshot["message"] = "Hidden Chrome stopped. Choose Use Chrome Window Instead."
                    self.updatePlayIcon()
                }
            }
            try process.run(); headlessProcess = process
            snapshot["message"] = "Starting hidden Chrome…"; updatePlayIcon()
        } catch {
            snapshot["message"] = "Could not start hidden Chrome. Choose Use Chrome Window Instead."
            updatePlayIcon()
        }
    }
    @objc func useWindowedChrome() { UserDefaults.standard.set(false, forKey: headlessPreference); switchPlayer(toHeadless: false) }
    @objc func useHeadlessChrome() { UserDefaults.standard.set(true, forKey: headlessPreference); switchPlayer(toHeadless: true) }
    private func switchPlayer(toHeadless: Bool) {
        guard !switchingPlayer, !quitting else { return }
        if toHeadless && headlessProcess?.isRunning == true { return }
        if !toHeadless, let app = chromeApp, !app.isTerminated { _ = app.unhide(); _ = app.activate(options: [.activateIgnoringOtherApps]); return }
        if toHeadless && (readKey() ?? "").isEmpty {
            snapshot["message"] = "Sign in first; Omoni will then try hidden Chrome."; updatePlayIcon(); openPlayer(); return
        }
        switchingPlayer = true
        snapshot["message"] = toHeadless ? "Switching to hidden Chrome…" : "Opening Chrome window…"; updatePlayIcon()
        let oldHeadless = headlessProcess; let oldWindow = chromeApp
        if let p = oldHeadless, p.isRunning { p.terminate() }
        if let app = oldWindow, !app.isTerminated { _ = app.terminate() }
        waitForPlayerExit(oldHeadless, oldWindow, toHeadless: toHeadless, attempts: 40)
    }
    private func waitForPlayerExit(_ process: Process?, _ app: NSRunningApplication?, toHeadless: Bool, attempts: Int) {
        guard !quitting else { switchingPlayer = false; return }
        if process?.isRunning == true || (app != nil && app?.isTerminated == false) {
            guard attempts > 0 else { switchingPlayer = false; snapshot["message"] = "Couldn’t switch Chrome modes. Quit and reopen Omoni."; updatePlayIcon(); return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { self.waitForPlayerExit(process, app, toHeadless: toHeadless, attempts: attempts - 1) }
            return
        }
        headlessProcess = nil; chromeApp = nil; switchingPlayer = false
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { if toHeadless { self.startHeadlessChrome() } else { self.openPlayer() } }
    }
    @objc func openPlayer() {
        if let app = chromeApp, !app.isTerminated {
            _ = app.unhide(); _ = app.activate(options: [.activateIgnoringOtherApps]); return
        }
        guard !launchingChrome else { return }
        guard let chromeURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.google.Chrome") else {
            let alert = NSAlert(); alert.messageText = "Google Chrome is needed"
            alert.informativeText = "Install Google Chrome, then open Omoni Music Player again."
            alert.runModal(); return
        }
        do {
            let profile = try chromeProfile()
            let existing = Set(NSRunningApplication.runningApplications(withBundleIdentifier: "com.google.Chrome").map { $0.processIdentifier })
            let config = NSWorkspace.OpenConfiguration()
            config.createsNewApplicationInstance = true
            config.activates = true
            config.arguments = ["--user-data-dir=\(profile.path)", "--no-first-run", "--no-default-browser-check", "--autoplay-policy=no-user-gesture-required", "--app=http://127.0.0.1:8888/", "--window-size=780,460"]
            launchingChrome = true
            NSWorkspace.shared.openApplication(at: chromeURL, configuration: config) { [weak self] app, error in
                DispatchQueue.main.async {
                    guard let self = self else { return }
                    self.launchingChrome = false
                    guard let app = app, error == nil, !existing.contains(app.processIdentifier) else {
                        self.hideWhenReady = false
                        let alert = NSAlert(); alert.messageText = "Couldn’t open a separate Omoni player"
                        alert.informativeText = error?.localizedDescription ?? "Quit any previous Omoni player window, then reopen Omoni. Your regular Chrome windows will not be closed."
                        alert.runModal(); return
                    }
                    self.chromeApp = app
                    if self.hideWhenReady { self.hideWhenReady = false; self.hideDedicatedChrome(interactive: false) }
                }
            }
        } catch {
            let alert = NSAlert(); alert.messageText = "Couldn’t prepare Omoni’s Chrome profile"; alert.informativeText = error.localizedDescription; alert.runModal()
        }
    }
    @objc func showPlayer() {
        if playerWindow == nil { createPlayerWindow() }
        updatePlayIcon()
        playerWindow?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
    @objc func hidePlayer() { playerWindow?.orderOut(nil) }
    @objc func showSignIn() { useWindowedChrome() }
    func windowShouldClose(_ sender: NSWindow) -> Bool {
        if sender === playerWindow { sender.orderOut(nil); return false }
        return true
    }
    private func createPlayerWindow() {
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 420, height: 220), styleMask: [.titled, .closable, .miniaturizable], backing: .buffered, defer: false)
        w.title = "Omoni Music Player"; w.isReleasedWhenClosed = false; w.delegate = self
        w.appearance = NSAppearance(named: .darkAqua); w.backgroundColor = NSColor(calibratedWhite: 0.12, alpha: 1)
        let content = NSView(frame: NSRect(x: 0, y: 0, width: 420, height: 220)); w.contentView = content
        let title = NSTextField(labelWithString: "Omoni Music Player"); title.frame = NSRect(x: 24, y: 150, width: 372, height: 30)
        title.font = NSFont.systemFont(ofSize: 22, weight: .bold); title.lineBreakMode = .byTruncatingTail; content.addSubview(title); playerTitle = title
        let artist = NSTextField(labelWithString: "Connect Spotify to get started"); artist.frame = NSRect(x: 24, y: 124, width: 372, height: 22)
        artist.font = NSFont.systemFont(ofSize: 14); artist.textColor = .secondaryLabelColor; artist.lineBreakMode = .byTruncatingTail; content.addSubview(artist); playerArtist = artist
        func control(_ symbol: String, _ label: String, _ x: CGFloat, _ action: Selector) -> NSButton {
            let button = NSButton(frame: NSRect(x: x, y: 65, width: 46, height: 40)); button.isBordered = false
            button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: label); button.imagePosition = .imageOnly
            button.toolTip = label; button.setAccessibilityLabel(label); button.target = self; button.action = action; content.addSubview(button); return button
        }
        _ = control("backward.end.fill", "Previous track", 108, #selector(previousTrack))
        windowPlayButton = control("play.fill", "Play", 187, #selector(togglePlayback))
        _ = control("forward.end.fill", "Next track", 266, #selector(nextTrack))
        let status = NSTextField(labelWithString: "Choose music from the Omoni menu bar."); status.frame = NSRect(x: 24, y: 20, width: 372, height: 30)
        status.font = NSFont.systemFont(ofSize: 11); status.textColor = .secondaryLabelColor; status.lineBreakMode = .byTruncatingTail; status.maximumNumberOfLines = 2; content.addSubview(status); playerStatus = status
        w.center(); playerWindow = w
    }
    private func hideDedicatedChrome(interactive: Bool) {
        guard let app = chromeApp, !app.isTerminated else {
            if launchingChrome { hideWhenReady = true; return }
            if interactive { let alert = NSAlert(); alert.messageText = "Omoni’s player isn’t open"; alert.informativeText = "Choose Show Spotify Sign-in to reopen it."; alert.runModal() }
            return
        }
        if !app.hide() && interactive {
            let alert = NSAlert(); alert.messageText = "Couldn’t hide Omoni’s player"
            alert.informativeText = "Try choosing Hide Omoni Window again. Your other Chrome windows are not affected."
            alert.runModal()
        }
    }
    private func closeDedicatedChrome() -> Bool {
        if let process = headlessProcess {
            if process.isRunning { process.terminate() }
            return true
        }
        guard let app = chromeApp else { return false }
        if app.isTerminated { return true }
        return app.terminate()
    }
    @objc func quit() {
        guard !quitting else { return }
        quitting = true
        queue.async { self.commands.removeAll(); self.commands.append(["type":"shutdown"]) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 8) {
            guard self.quitting else { return }
            if self.closeDedicatedChrome() { self.quitting = false; NSApplication.shared.terminate(nil); return }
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
        _ = closeDedicatedChrome()
        NSApplication.shared.terminate(nil)
    }
    func applicationWillTerminate(_ notification: Notification) {
        listener?.cancel()
        if let process = headlessProcess, process.isRunning { process.terminate() }
        if let app = chromeApp, !app.isTerminated { _ = app.terminate() }
    }
}

import SwiftUI
import AppKit
import Network
import CryptoKit
import Security

@main struct OmoniApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var delegate
    var body: some Scene { Settings { EmptyView() } }
}
final class AppDelegate: NSObject, NSApplicationDelegate {
    var window: NSWindow!
    var model: PlayerModel!
    func applicationDidFinishLaunching(_ notification: Notification) {
        model = PlayerModel()
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 700, height: 330), styleMask: [.borderless], backing: .buffered, defer: false)
        w.center(); w.isOpaque = false; w.backgroundColor = .clear; w.hasShadow = true
        w.level = .floating; w.isMovableByWindowBackground = true
        w.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        w.contentView = NSHostingView(rootView: PlayerView(model: model))
        w.makeKeyAndOrderFront(nil); window = w; NSApp.activate(ignoringOtherApps: true)
        model.start()
    }
    func applicationWillTerminate(_ notification: Notification) { model?.stopEngine() }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

struct Playlist: Identifiable {
    let id: String
    let name: String
    let uri: String
    let image: URL?
}

final class PlayerModel: ObservableObject {
    // Spotify client IDs are public. This app never uses a client secret.
    private let clientID = "5162d76f49c2454ab0d070c59d13001f"
    private let redirect = "http://127.0.0.1:8888/callback"
    @Published var title = "Omoni"
    @Published var artist = "Connect your Spotify account"
    @Published var artwork: URL?
    @Published var isPlaying = false
    @Published var progress: Double = 0
    @Published var duration: Double = 0
    @Published var message = ""
    @Published var loggedIn = false
    @Published var playlists: [Playlist] = []
    @Published var showLibrary = false
    private var token = ""
    private var refreshToken = ""
    private var verifier = ""
    private var state = ""
    private var listener: NWListener?
    private var engine: Process?
    private var timer: Timer?
    private var observedPlaybackFailures = 0
    private var stoppedAfterFailures = false
    private let queue = DispatchQueue(label: "omoni.auth")
    private let keychainService = "com.omoni.player.spotify"
    private var support: URL {
        let url = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Omoni", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        return url
    }
    func start() {
        startEngine()
        refreshToken = readKey() ?? ""
        if !refreshToken.isEmpty { renewToken() }
        timer = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { [weak self] _ in
            self?.refresh()
            self?.checkPlaybackLog()
        }
    }
    func startEngine() {
        guard let executable = Bundle.main.url(forResource: "librespot", withExtension: nil) else {
            message = "Playback engine missing. Rebuild the app."; return
        }
        let task = Process(); task.executableURL = executable
        task.arguments = ["--name", "Omoni", "--device-type", "computer", "--bitrate", "160", "--system-cache", support.path, "--disable-audio-cache", "--enable-oauth"]
        let log = support.appendingPathComponent("librespot.log")
        guard FileManager.default.createFile(atPath: log.path, contents: Data(), attributes: [.posixPermissions: 0o600]),
              let handle = try? FileHandle(forWritingTo: log) else {
            message = "Could not create the playback log. Open Help for its folder."; return
        }
        task.standardOutput = handle; task.standardError = handle
        task.terminationHandler = { [weak self] process in
            if process.terminationStatus != 0 { DispatchQueue.main.async { self?.message = "Playback engine stopped. See Omoni/librespot.log in Application Support." } }
        }
        do { try task.run(); engine = task }
        catch { message = "Could not start playback engine: \(error.localizedDescription)" }
    }
    func stopEngine() { if let task = engine, task.isRunning { task.terminate() } }
    func showPlaybackLog() {
        let log = support.appendingPathComponent("librespot.log")
        if FileManager.default.fileExists(atPath: log.path) {
            NSWorkspace.shared.activateFileViewerSelecting([log])
        } else {
            NSWorkspace.shared.open(support)
            message = "The playback log could not be created. The Omoni support folder is open."
        }
    }
    private func checkPlaybackLog() {
        let log = support.appendingPathComponent("librespot.log")
        guard let handle = try? FileHandle(forReadingFrom: log) else { return }
        defer { try? handle.close() }
        let size = (try? handle.seekToEnd()) ?? 0
        try? handle.seek(toOffset: size > 131072 ? size - 131072 : 0)
        guard let data = try? handle.readToEnd(), let contents = String(data: data, encoding: .utf8) else { return }
        let failures = contents.components(separatedBy: "Skipping to next track, unable").count - 1
        if failures >= 3 && failures > observedPlaybackFailures && !stoppedAfterFailures {
            stoppedAfterFailures = true
            message = "Playback failed repeatedly. Open Playback Log for details."
            if loggedIn { command("pause") }
        }
        observedPlaybackFailures = failures
    }
    func signIn() {
        verifier = randomString(); state = randomString()
        let challenge = Data(SHA256.hash(data: Data(verifier.utf8))).base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
        do {
            listener?.cancel()
            let params = NWParameters.tcp
            params.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: 8888)
            let l = try NWListener(using: params); listener = l
            l.newConnectionHandler = { [weak self] connection in
                connection.start(queue: self?.queue ?? .main)
                connection.receive(minimumIncompleteLength: 1, maximumLength: 8192) { data, _, _, _ in
                    guard let self = self else { connection.cancel(); return }
                    let request = String(data: data ?? Data(), encoding: .utf8) ?? ""
                    let path = request.components(separatedBy: " ").dropFirst().first ?? ""
                    let components = URLComponents(string: "http://127.0.0.1" + path)
                    let items = components?.queryItems ?? []
                    let receivedState = items.first(where: { $0.name == "state" })?.value
                    let code = items.first(where: { $0.name == "code" })?.value
                    let valid = components?.path == "/callback" && receivedState == self.state && code != nil
                    let body = valid ? "Sign-in received. You may return to Omoni." : "Sign-in failed. Return to Omoni and try again."
                    let response = "HTTP/1.1 200 OK\r\nContent-Type: text/plain; charset=utf-8\r\nContent-Length: \(body.utf8.count)\r\nConnection: close\r\n\r\n\(body)"
                    connection.send(content: Data(response.utf8), completion: .contentProcessed { _ in connection.cancel() })
                    if valid, let code = code {
                        self.listener?.cancel(); self.listener = nil
                        self.exchange(["grant_type":"authorization_code", "code":code, "redirect_uri":self.redirect, "client_id":self.clientID, "code_verifier":self.verifier])
                    } else { DispatchQueue.main.async { self.message = "Sign-in failed or was denied. Try again." } }
                }
            }
            l.stateUpdateHandler = { [weak self] state in
                switch state {
                case .ready:
                    guard let self = self else { return }
                    var c = URLComponents(string: "https://accounts.spotify.com/authorize")!
                    c.queryItems = [URLQueryItem(name:"client_id",value:self.clientID), URLQueryItem(name:"response_type",value:"code"), URLQueryItem(name:"redirect_uri",value:self.redirect), URLQueryItem(name:"code_challenge_method",value:"S256"), URLQueryItem(name:"code_challenge",value:challenge), URLQueryItem(name:"state",value:self.state), URLQueryItem(name:"scope",value:"user-read-playback-state user-modify-playback-state user-read-currently-playing playlist-read-private playlist-read-collaborative")]
                    if let url = c.url { DispatchQueue.main.async { NSWorkspace.shared.open(url) } }
                case .failed(let error): DispatchQueue.main.async { self?.message = "Sign-in listener failed: \(error.localizedDescription)" }
                default: break
                }
            }
            l.start(queue: queue)
        } catch { message = "Could not start sign-in: \(error.localizedDescription)" }
    }
    private func randomString() -> String { (0..<64).map { _ in "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~".randomElement()! }.map(String.init).joined() }
    private func exchange(_ form: [String:String]) {
        var request = URLRequest(url: URL(string:"https://accounts.spotify.com/api/token")!)
        request.httpMethod = "POST"; request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField:"Content-Type")
        var components = URLComponents(); components.queryItems = form.map { URLQueryItem(name:$0.key, value:$0.value) }
        request.httpBody = components.percentEncodedQuery?.data(using:.utf8)
        URLSession.shared.dataTask(with: request) { [weak self] data, response, error in
            guard let self = self else { return }
            let object = (try? JSONSerialization.jsonObject(with:data ?? Data())) as? [String:Any] ?? [:]
            guard let access = object["access_token"] as? String else {
                DispatchQueue.main.async { self.message = "Spotify sign-in failed: \(object["error_description"] as? String ?? error?.localizedDescription ?? "check redirect URI")" }; return
            }
            DispatchQueue.main.async {
                self.token = access; self.loggedIn = true; self.message = ""
                if let refresh = object["refresh_token"] as? String { self.refreshToken = refresh; self.saveKey(refresh) }
                self.loadPlaylists(); self.refresh()
            }
        }.resume()
    }
    private func renewToken() { guard !refreshToken.isEmpty else { return }; exchange(["grant_type":"refresh_token", "refresh_token":refreshToken, "client_id":clientID]) }
    private func saveKey(_ value: String) {
        let query: [String:Any] = [kSecClass as String:kSecClassGenericPassword, kSecAttrService as String:keychainService, kSecAttrAccount as String:"refresh"]
        SecItemDelete(query as CFDictionary)
        var item = query; item[kSecValueData as String] = Data(value.utf8)
        SecItemAdd(item as CFDictionary, nil)
    }
    private func readKey() -> String? {
        let query: [String:Any] = [kSecClass as String:kSecClassGenericPassword, kSecAttrService as String:keychainService, kSecAttrAccount as String:"refresh", kSecReturnData as String:true, kSecMatchLimit as String:kSecMatchLimitOne]
        var result: CFTypeRef?; guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess, let data = result as? Data else { return nil }
        return String(data:data, encoding:.utf8)
    }
    private func api(_ path: String, method: String = "GET", body: [String:Any]? = nil, completion: @escaping ([String:Any]?) -> Void = { _ in }) {
        guard !token.isEmpty, let url = URL(string:"https://api.spotify.com/v1/" + path) else { return }
        var request = URLRequest(url:url); request.httpMethod = method; request.setValue("Bearer " + token, forHTTPHeaderField:"Authorization")
        if let body = body { request.setValue("application/json", forHTTPHeaderField:"Content-Type"); request.httpBody = try? JSONSerialization.data(withJSONObject:body) }
        URLSession.shared.dataTask(with:request) { [weak self] data, response, error in
            guard let self = self else { return }
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            DispatchQueue.main.async {
                if status == 401 { self.renewToken(); return }
                guard (200..<300).contains(status) else {
                    if status != 0 { self.message = "Spotify request failed (\(status)). Check Premium, app access, and the Omoni device." }
                    else if let error = error { self.message = error.localizedDescription }
                    return
                }
                let result = (try? JSONSerialization.jsonObject(with:data ?? Data())) as? [String:Any]
                completion(result)
            }
        }.resume()
    }
    func refresh() {
        guard loggedIn else { return }
        api("me/player") { [weak self] data in
            guard let self = self, let data = data else { return }
            self.isPlaying = data["is_playing"] as? Bool ?? false
            self.progress = (data["progress_ms"] as? Double ?? 0) / 1000
            guard let item = data["item"] as? [String:Any] else { return }
            self.title = item["name"] as? String ?? "Nothing playing"
            self.artist = ((item["artists"] as? [[String:Any]]) ?? []).compactMap { $0["name"] as? String }.joined(separator:", ")
            self.duration = (item["duration_ms"] as? Double ?? 0) / 1000
            let album = item["album"] as? [String:Any]; let images = album?["images"] as? [[String:Any]]
            self.artwork = URL(string: images?.first?["url"] as? String ?? "")
        }
    }
    func loadPlaylists() {
        api("me/playlists?limit=50") { [weak self] data in
            self?.playlists = ((data?["items"] as? [[String:Any]]) ?? []).compactMap { p in
                guard let id = p["id"] as? String, let name = p["name"] as? String, let uri = p["uri"] as? String else { return nil }
                let image = (p["images"] as? [[String:Any]])?.first?["url"] as? String
                return Playlist(id:id, name:name, uri:uri, image:image.flatMap(URL.init(string:)))
            }
        }
    }
    func withDevice(_ action: @escaping (String) -> Void) {
        api("me/player/devices") { [weak self] data in
            let devices = data?["devices"] as? [[String:Any]] ?? []
            guard let device = devices.first(where: { ($0["name"] as? String) == "Omoni" }), let id = device["id"] as? String else {
                self?.message = "Omoni is not connected yet. Complete the playback sign-in in your browser, then try again."; return
            }
            action(id)
        }
    }
    func play(_ playlist: Playlist) {
        stoppedAfterFailures = false
        withDevice { [weak self] id in self?.api("me/player/play?device_id=\(id)", method:"PUT", body:["context_uri":playlist.uri]) { _ in self?.showLibrary = false; self?.refresh() } }
    }
    func command(_ name: String) {
        withDevice { [weak self] id in
            let method = name == "next" || name == "previous" ? "POST" : "PUT"
            self?.api("me/player/\(name)?device_id=\(id)", method:method) { _ in self?.refresh() }
        }
    }
}

struct PlayerView: View {
    @ObservedObject var model: PlayerModel
    var body: some View {
        HStack(spacing: 0) {
            playerPane.frame(width: 390, height: 330)
            libraryPane.frame(width: 310, height: 330)
        }
        .frame(width: 700, height: 330)
        .background(Color(red: 0.12, green: 0.12, blue: 0.14))
        .clipShape(RoundedRectangle(cornerRadius: 18))
        .overlay(RoundedRectangle(cornerRadius: 18).stroke(Color.white.opacity(0.20), lineWidth: 1))
    }
    var playerPane: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("OMONI").font(.system(size: 11, weight: .bold)).foregroundColor(.white.opacity(0.7))
                Spacer()
                Button("Playback Log") { model.showPlaybackLog() }
                    .font(.system(size: 10)).buttonStyle(.plain).foregroundColor(.white.opacity(0.75))
            }
            Spacer(minLength: 14)
            Text(model.title).font(.system(size: 29, weight: .bold)).foregroundColor(.white).lineLimit(2)
            Text(model.artist).font(.system(size: 16, weight: .light)).foregroundColor(.white.opacity(0.7)).lineLimit(1).padding(.top, 4)
            if !model.loggedIn {
                Button("Connect Spotify") { model.signIn() }.padding(.top, 18)
            } else {
                HStack(spacing: 52) {
                    Spacer()
                    control("backward.end.fill", "Previous") { model.command("previous") }
                    control(model.isPlaying ? "pause.fill" : "play.fill", "Play or pause") { model.command(model.isPlaying ? "pause" : "play") }
                    control("forward.end.fill", "Next") { model.command("next") }
                    Spacer()
                }.padding(.top, 24)
            }
            Spacer(minLength: 14)
            if !model.message.isEmpty {
                Text(model.message).font(.system(size: 11)).foregroundColor(.white).lineLimit(3).fixedSize(horizontal: false, vertical: true).padding(.bottom, 8)
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.3))
                    Capsule().fill(Color.white).frame(width: geo.size.width * CGFloat(model.duration > 0 ? min(max(model.progress / model.duration, 0), 1) : 0))
                }
            }.frame(height: 2)
        }
        .padding(22)
        .frame(width: 390, height: 330)
        .background(
            ZStack {
                Color(red: 0.18, green: 0.17, blue: 0.20)
                AsyncImage(url: model.artwork) { image in
                    image.resizable().aspectRatio(contentMode: .fill)
                } placeholder: { Color.clear }
                .frame(width: 390, height: 330).clipped().blur(radius: 16).saturation(0.35)
                LinearGradient(colors: [.black.opacity(0.25), .black.opacity(0.85)], startPoint: .top, endPoint: .bottom)
            }.frame(width: 390, height: 330).clipped()
        )
        .clipped()
    }
    var libraryPane: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Your playlists").font(.system(size: 18, weight: .semibold)).foregroundColor(.white)
                Spacer()
                Button(action: { NSApp.terminate(nil) }) {
                    Image(systemName: "xmark").font(.system(size: 11, weight: .bold)).foregroundColor(.white.opacity(0.75)).frame(width: 28, height: 28)
                }.buttonStyle(.plain).help("Quit Omoni")
            }
            if !model.loggedIn {
                Text("Connect Spotify to see your playlists.").font(.system(size: 12)).foregroundColor(.white.opacity(0.6))
                Spacer()
            } else if model.playlists.isEmpty {
                Text("No playlists found.").font(.system(size: 12)).foregroundColor(.white.opacity(0.6))
                Button("Refresh") { model.loadPlaylists() }.font(.system(size: 11))
                Spacer()
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 10) {
                        ForEach(model.playlists) { playlist in
                            Button(action: { model.play(playlist) }) {
                                HStack(spacing: 10) {
                                    AsyncImage(url: playlist.image) { image in image.resizable().aspectRatio(contentMode: .fill) } placeholder: { Color.white.opacity(0.12) }
                                        .frame(width: 42, height: 42).clipped().cornerRadius(5)
                                    Text(playlist.name).font(.system(size: 13)).lineLimit(2)
                                    Spacer(minLength: 0)
                                    Image(systemName: "play.fill").font(.system(size: 10)).foregroundColor(.white.opacity(0.6))
                                }.foregroundColor(.white).contentShape(Rectangle())
                            }.buttonStyle(.plain)
                        }
                    }
                }
            }
        }
        .padding(18)
        .frame(width: 310, height: 330, alignment: .topLeading)
        .background(Color(red: 0.14, green: 0.14, blue: 0.16).opacity(0.95))
    }
    func control(_ symbol: String, _ help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: symbol).font(.system(size: 20, weight: .semibold)).foregroundColor(.white).frame(width: 40, height: 40) }.buttonStyle(.plain).help(help)
    }
}

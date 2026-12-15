import SwiftUI
import AppKit
import Network
import CryptoKit
import Security

@main struct FloatifyApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var delegate
    var body: some Scene { Settings { EmptyView() } }
}
final class AppDelegate: NSObject, NSApplicationDelegate {
    var window: NSWindow!
    var model: PlayerModel!
    func applicationDidFinishLaunching(_ notification: Notification) {
        model = PlayerModel()
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 360, height: 218), styleMask: [.borderless], backing: .buffered, defer: false)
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
    @Published var title = "Floatify"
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
    private let queue = DispatchQueue(label: "floatify.auth")
    private let keychainService = "com.floatify.player.spotify"
    private var support: URL {
        let url = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Floatify", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        return url
    }
    func start() {
        startEngine()
        refreshToken = readKey() ?? ""
        if !refreshToken.isEmpty { renewToken() }
        timer = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { [weak self] _ in self?.refresh() }
    }
    func startEngine() {
        guard let executable = Bundle.main.url(forResource: "librespot", withExtension: nil) else {
            message = "Playback engine missing. Rebuild the app."; return
        }
        let task = Process(); task.executableURL = executable
        task.arguments = ["--name", "Floatify", "--device-type", "computer", "--bitrate", "160", "--system-cache", support.path, "--disable-audio-cache", "--enable-oauth"]
        let log = support.appendingPathComponent("librespot.log")
        FileManager.default.createFile(atPath: log.path, contents: nil, attributes: [.posixPermissions: 0o600])
        if let handle = try? FileHandle(forWritingTo: log) { task.standardOutput = handle; task.standardError = handle }
        task.terminationHandler = { [weak self] process in
            if process.terminationStatus != 0 { DispatchQueue.main.async { self?.message = "Playback engine stopped. See Floatify/librespot.log in Application Support." } }
        }
        do { try task.run(); engine = task }
        catch { message = "Could not start playback engine: \(error.localizedDescription)" }
    }
    func stopEngine() { if let task = engine, task.isRunning { task.terminate() } }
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
                    let body = valid ? "Sign-in received. You may return to Floatify." : "Sign-in failed. Return to Floatify and try again."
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
                    if status != 0 { self.message = "Spotify request failed (\(status)). Check Premium, app access, and the Floatify device." }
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
            guard let device = devices.first(where: { ($0["name"] as? String) == "Floatify" }), let id = device["id"] as? String else {
                self?.message = "Floatify is not connected yet. Complete the playback sign-in in your browser, then try again."; return
            }
            action(id)
        }
    }
    func play(_ playlist: Playlist) {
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
        ZStack {
            Color(red:0.18, green:0.17, blue:0.20)
            AsyncImage(url:model.artwork) { $0.resizable().aspectRatio(contentMode:.fill) } placeholder: { Color(red:0.22, green:0.21, blue:0.24) }
                .frame(width:400,height:260).blur(radius:18).saturation(0.35)
            LinearGradient(colors:[.black.opacity(0.25),.black.opacity(0.85)], startPoint:.top, endPoint:.bottom)
            VStack(alignment:.leading, spacing:0) {
                HStack {
                    Button(model.showLibrary ? "PLAYER" : "LIBRARY") { model.showLibrary.toggle(); if model.showLibrary { model.loadPlaylists() } }
                        .font(.system(size:9, weight:.bold)).tracking(1.2).buttonStyle(.plain).foregroundColor(.white.opacity(0.8))
                    Spacer()
                    Button(action:{ NSApp.terminate(nil) }) { Image(systemName:"xmark").font(.system(size:10,weight:.bold)).foregroundColor(.white.opacity(0.7)).frame(width:24,height:24) }.buttonStyle(.plain).help("Quit Floatify")
                }
                if !model.loggedIn {
                    Spacer(); Text("Your music, in focus.").font(.system(size:21,weight:.bold)).foregroundColor(.white)
                    Text("Connect Spotify Premium to get started.").font(.system(size:11)).foregroundColor(.white.opacity(0.7)).padding(.top,4)
                    Button("Connect Spotify") { model.signIn() }.padding(.top,12)
                    Spacer()
                } else if model.showLibrary {
                    Text("Your playlists").font(.system(size:18,weight:.semibold)).foregroundColor(.white).padding(.vertical,5)
                    ScrollView { VStack(alignment:.leading,spacing:5) {
                        if model.playlists.isEmpty { Text("No playlists available.").font(.system(size:12)).foregroundColor(.white.opacity(0.6)) }
                        ForEach(model.playlists) { playlist in
                            Button(action:{ model.play(playlist) }) { HStack(spacing:10) {
                                AsyncImage(url:playlist.image) { $0.resizable().aspectRatio(contentMode:.fill) } placeholder: { Color.white.opacity(0.15) }.frame(width:28,height:28).clipped().cornerRadius(4)
                                Text(playlist.name).font(.system(size:12)).lineLimit(1); Spacer(); Image(systemName:"play.fill").font(.system(size:10))
                            }.foregroundColor(.white) }.buttonStyle(.plain)
                        }
                    } }
                } else {
                    Spacer(minLength:2)
                    Text(model.title).font(.system(size:25,weight:.bold)).lineLimit(1).foregroundColor(.white)
                    Text(model.artist).font(.system(size:15,weight:.light)).lineLimit(1).foregroundColor(.white.opacity(0.7)).padding(.top,2)
                    HStack(spacing:48) {
                        Spacer(); control("backward.end.fill") { model.command("previous") }
                        control(model.isPlaying ? "pause.fill" : "play.fill") { model.command(model.isPlaying ? "pause" : "play") }
                        control("forward.end.fill") { model.command("next") }; Spacer()
                    }.padding(.top,18)
                    Spacer(minLength:8)
                    GeometryReader { geo in ZStack(alignment:.leading) {
                        Capsule().fill(Color.white.opacity(0.3))
                        Capsule().fill(Color.white).frame(width:geo.size.width * CGFloat(model.duration > 0 ? min(max(model.progress/model.duration,0),1) : 0))
                    } }.frame(height:2)
                }
                if !model.message.isEmpty { Text(model.message).font(.system(size:9)).foregroundColor(.white).lineLimit(2).padding(.top,4) }
            }.padding(.horizontal,20).padding(.top,10).padding(.bottom,16)
        }.frame(width:360,height:218).clipped().clipShape(RoundedRectangle(cornerRadius:18))
            .overlay(RoundedRectangle(cornerRadius:18).stroke(Color.white.opacity(0.2),lineWidth:1))
    }
    func control(_ symbol:String, action:@escaping () -> Void) -> some View {
        Button(action:action) { Image(systemName:symbol).font(.system(size:18,weight:.semibold)).foregroundColor(.white).frame(width:30,height:30) }.buttonStyle(.plain)
    }
}

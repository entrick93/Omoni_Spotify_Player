import SwiftUI
import AppKit

@main
struct FloatifyApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var delegate
    var body: some Scene {
        Settings { EmptyView() }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    var window: NSWindow!
    func applicationDidFinishLaunching(_ notification: Notification) {
        let model = SpotifyModel()
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 360, height: 218), styleMask: [.borderless], backing: .buffered, defer: false)
        window.center()
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = true
        window.level = .floating
        window.isMovableByWindowBackground = true
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        window.contentView = NSHostingView(rootView: PlayerView(model: model))
        window.makeKeyAndOrderFront(nil)
        self.window = window
        NSApp.activate(ignoringOtherApps: true)
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

@MainActor
final class SpotifyModel: ObservableObject {
    @Published var title = "Nothing playing"
    @Published var artist = "Open Spotify to get started"
    @Published var isPlaying = false
    @Published var isRunning = false
    @Published var artwork: URL?
    @Published var position: Double = 0
    @Published var duration: Double = 0
    @Published var message = ""
    private var timer: Timer?

    init() {
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
    }
    func openSpotify() {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.spotify.client") else {
            message = "Install Spotify for Mac first."
            return
        }
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
    }
    func run(_ command: String) {
        guard isRunning else { openSpotify(); return }
        var error: NSDictionary?
        NSAppleScript(source: "tell application id \"com.spotify.client\" to \(command)")?.executeAndReturnError(&error)
        if error != nil { message = "Allow Floatify to control Spotify in System Settings → Privacy & Security → Automation." }
        else { message = ""; refresh() }
    }
    func refresh() {
        isRunning = !NSRunningApplication.runningApplications(withBundleIdentifier: "com.spotify.client").isEmpty
        guard isRunning else {
            title = "Nothing playing"; artist = "Open Spotify to get started"; artwork = nil
            isPlaying = false; position = 0; duration = 0
            return
        }
        let script = """
        tell application id "com.spotify.client"
            set playingState to player state as text
            try
                set t to current track
                return {name of t, artist of t, artwork url of t, playingState, player position, duration of t}
            on error
                return {"Nothing playing", "Choose a song in Spotify", "", playingState, 0, 0}
            end try
        end tell
        """
        var error: NSDictionary?
        guard let result = NSAppleScript(source: script)?.executeAndReturnError(&error), error == nil else {
            message = "Allow Floatify to control Spotify in System Settings → Privacy & Security → Automation."
            return
        }
        guard result.numberOfItems >= 6 else { return }
        title = result.atIndex(1)?.stringValue ?? "Nothing playing"
        artist = result.atIndex(2)?.stringValue ?? ""
        artwork = URL(string: result.atIndex(3)?.stringValue ?? "")
        isPlaying = result.atIndex(4)?.stringValue == "playing"
        position = result.atIndex(5)?.doubleValue ?? 0
        duration = (result.atIndex(6)?.doubleValue ?? 0) / 1000
        message = ""
    }
}

struct PlayerView: View {
    @ObservedObject var model: SpotifyModel
    var body: some View {
        ZStack {
            Color(red: 0.15, green: 0.15, blue: 0.18)
            AsyncImage(url: model.artwork) { image in
                image.resizable().aspectRatio(contentMode: .fill)
            } placeholder: { Color(red: 0.21, green: 0.20, blue: 0.25) }
                .frame(width: 390, height: 248).blur(radius: 18).saturation(0.35)
            LinearGradient(colors: [.black.opacity(0.15), .black.opacity(0.80)], startPoint: .top, endPoint: .bottom)
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Spacer()
                    Button(action: { NSApp.terminate(nil) }) {
                        Image(systemName: "xmark").font(.system(size: 10, weight: .bold))
                            .foregroundColor(.white.opacity(0.7)).frame(width: 25, height: 25)
                    }.buttonStyle(.plain).help("Quit Floatify")
                }
                Spacer(minLength: 4)
                Text(model.title).font(.system(size: 25, weight: .bold)).lineLimit(1).foregroundColor(.white)
                Text(model.artist).font(.system(size: 16, weight: .light)).lineLimit(1)
                    .foregroundColor(.white.opacity(0.65)).padding(.top, 2)
                HStack(spacing: 48) {
                    Spacer()
                    control("backward.end.fill", "Previous track") { model.run("previous track") }
                    control(model.isPlaying ? "pause.fill" : "play.fill", model.isRunning ? "Play or pause" : "Open Spotify") { model.run("playpause") }
                    control("forward.end.fill", "Next track") { model.run("next track") }
                    Spacer()
                }.padding(.top, 21)
                Spacer(minLength: 8)
                GeometryReader { geometry in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.white.opacity(0.30))
                        Capsule().fill(Color.white.opacity(0.9))
                            .frame(width: geometry.size.width * CGFloat(model.duration > 0 ? min(max(model.position / model.duration, 0), 1) : 0))
                    }
                }.frame(height: 2)
                if !model.message.isEmpty {
                    Text(model.message).font(.system(size: 9)).foregroundColor(.white).lineLimit(2).padding(.top, 4)
                }
            }.padding(.horizontal, 20).padding(.top, 10).padding(.bottom, 17)
        }
        .frame(width: 360, height: 218).clipped()
        .clipShape(RoundedRectangle(cornerRadius: 18))
        .overlay(RoundedRectangle(cornerRadius: 18).stroke(Color.white.opacity(0.20), lineWidth: 1))
    }
    func control(_ image: String, _ help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: image).font(.system(size: 19, weight: .semibold))
                .foregroundColor(.white.opacity(0.92)).frame(width: 30, height: 30)
        }.buttonStyle(.plain).help(help)
    }
}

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
    private let green = Color(red: 0.45, green: 0.93, blue: 0.61)
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                Circle().fill(green).frame(width: 6, height: 6)
                Text("FLOATIFY").font(.system(size: 9, weight: .bold, design: .rounded)).tracking(1.6).foregroundColor(.white.opacity(0.65))
                Spacer()
                Text(model.isPlaying ? "NOW PLAYING" : "SPOTIFY").font(.system(size: 9, weight: .semibold)).tracking(1.0).foregroundColor(.white.opacity(0.38))
                Button(action: { NSApp.terminate(nil) }) { Image(systemName: "xmark").font(.system(size: 9, weight: .bold)).foregroundColor(.white.opacity(0.45)).frame(width: 20, height: 20) }.buttonStyle(.plain).help("Quit Floatify")
            }
            .padding(.bottom, 14)
            HStack(spacing: 13) {
                AsyncImage(url: model.artwork) { image in image.resizable().aspectRatio(contentMode: .fill) } placeholder: {
                    ZStack { Color.white.opacity(0.08); Image(systemName: "music.note").font(.system(size: 20)).foregroundColor(.white.opacity(0.32)) }
                }
                .frame(width: 60, height: 60).clipped().cornerRadius(9)
                VStack(alignment: .leading, spacing: 5) {
                    Text(model.title).font(.system(size: 15, weight: .semibold)).foregroundColor(.white).lineLimit(1)
                    Text(model.artist).font(.system(size: 12)).foregroundColor(.white.opacity(0.58)).lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .padding(.bottom, 14)
            GeometryReader { geometry in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.12))
                    Capsule().fill(green).frame(width: geometry.size.width * CGFloat(model.duration > 0 ? min(max(model.position / model.duration, 0), 1) : 0))
                }
            }.frame(height: 3)
            HStack {
                Text(time(model.position))
                Spacer()
                Text(time(model.duration))
            }.font(.system(size: 9, design: .monospaced)).foregroundColor(.white.opacity(0.36)).padding(.top, 5)
            HStack(spacing: 24) {
                Spacer()
                control("backward.end.fill", "Previous track") { model.run("previous track") }
                Button(action: { model.run("playpause") }) {
                    Image(systemName: model.isPlaying ? "pause.fill" : "play.fill").font(.system(size: 14, weight: .bold)).foregroundColor(Color.black.opacity(0.9)).frame(width: 34, height: 34).background(green).clipShape(Circle())
                }.buttonStyle(.plain).help(model.isRunning ? "Play or pause" : "Open Spotify")
                control("forward.end.fill", "Next track") { model.run("next track") }
                Spacer()
            }.padding(.top, 5)
            if !model.message.isEmpty { Text(model.message).font(.system(size: 9)).foregroundColor(.orange).lineLimit(2).padding(.top, 3) }
        }
        .padding(16)
        .frame(width: 360, height: 218, alignment: .top)
        .background(RoundedRectangle(cornerRadius: 18).fill(Color(red: 0.07, green: 0.10, blue: 0.09).opacity(0.92)))
        .overlay(RoundedRectangle(cornerRadius: 18).stroke(Color.white.opacity(0.13), lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: 18))
    }
    func control(_ image: String, _ help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: image).font(.system(size: 13)).foregroundColor(.white.opacity(0.82)).frame(width: 22, height: 28) }.buttonStyle(.plain).help(help)
    }
    func time(_ seconds: Double) -> String {
        let s = seconds.isFinite ? max(0, Int(seconds)) : 0
        return String(format: "%d:%02d", s / 60, s % 60)
    }
}

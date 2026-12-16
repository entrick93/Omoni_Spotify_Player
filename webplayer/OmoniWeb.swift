import AppKit
import Network

@main
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var listener: NWListener?
    private var statusItem: NSStatusItem?
    private let queue = DispatchQueue(label: "com.omoni.web.server")
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        app.run()
        _ = delegate
    }
    func applicationDidFinishLaunching(_ notification: Notification) {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.button?.title = "♫"
        let menu = NSMenu()
        menu.addItem(withTitle: "Open Omoni", action: #selector(openPlayer), keyEquivalent: "o")
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit Omoni", action: #selector(quit), keyEquivalent: "q")
        item.menu = menu; statusItem = item
        do {
            let params = NWParameters.tcp
            params.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: 8888)
            let server = try NWListener(using: params)
            listener = server
            server.newConnectionHandler = { [weak self] connection in
                guard let self = self else { return }
                connection.start(queue: self.queue)
                connection.receive(minimumIncompleteLength: 1, maximumLength: 16384) { data, _, _, _ in
                    let request = String(data: data ?? Data(), encoding: .utf8) ?? ""
                    let first = request.components(separatedBy: "\r\n").first ?? ""
                    let parts = first.split(separator: " ")
                    let path = parts.count > 1 ? parts[1].split(separator: "?", maxSplits: 1).first.map(String.init) ?? "" : ""
                    let host = request.components(separatedBy: "\r\n").first { $0.lowercased().hasPrefix("host:") }?.lowercased() ?? ""
                    let valid = parts.first == "GET" && (path == "/" || path == "/callback") && (host == "host: 127.0.0.1:8888")
                    let page = valid ? ((try? Data(contentsOf: Bundle.main.url(forResource: "index", withExtension: "html")!)) ?? Data("Page missing".utf8)) : Data("Not found".utf8)
                    let status = valid ? "200 OK" : "404 Not Found"
                    let header = "HTTP/1.1 \(status)\r\nContent-Type: text/html; charset=utf-8\r\nCache-Control: no-store\r\nX-Content-Type-Options: nosniff\r\nContent-Length: \(page.count)\r\nConnection: close\r\n\r\n"
                    var response = Data(header.utf8); response.append(page)
                    connection.send(content: response, completion: .contentProcessed { _ in connection.cancel() })
                }
            }
            server.stateUpdateHandler = { [weak self] state in
                switch state {
                case .ready: DispatchQueue.main.async { self?.openPlayer() }
                case .failed(let error): DispatchQueue.main.async {
                    let alert = NSAlert(); alert.messageText = "Omoni couldn’t start"
                    alert.informativeText = "Port 8888 may already be in use. Quit any other Omoni app and try again.\n\n\(error.localizedDescription)"
                    alert.runModal(); NSApplication.shared.terminate(nil)
                }
                default: break
                }
            }
            server.start(queue: queue)
        } catch {
            let alert = NSAlert(); alert.messageText = "Omoni couldn’t start"; alert.informativeText = error.localizedDescription; alert.runModal(); NSApplication.shared.terminate(nil)
        }
    }
    @objc func openPlayer() {
        guard let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.google.Chrome"),
              let chrome = Bundle(url: appURL)?.executableURL else {
            let alert = NSAlert()
            alert.messageText = "Google Chrome is needed"
            alert.informativeText = "Install Google Chrome, then open Omoni Web again. Omoni uses Chrome for Spotify playback."
            alert.runModal()
            return
        }
        let process = Process()
        process.executableURL = chrome
        process.arguments = ["--app=http://127.0.0.1:8888/", "--window-size=780,460"]
        do { try process.run() } catch {
            let alert = NSAlert(); alert.messageText = "Couldn’t open Chrome"; alert.informativeText = error.localizedDescription; alert.runModal()
        }
    }
    @objc func quit() { NSApplication.shared.terminate(nil) }
    func applicationWillTerminate(_ notification: Notification) { listener?.cancel() }
}

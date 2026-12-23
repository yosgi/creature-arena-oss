import AppKit
import WebKit

// Keep the client and room protocol on the same release. All room credentials
// stay in this helper's persistent WebKit store.
final class Adventure: NSObject, NSApplicationDelegate, WKNavigationDelegate, WKUIDelegate {
    let local = URL(string: "http://127.0.0.1:18774/")!
    var server = Process()
    var ready = false
    var couchRequested = false
    // Set at build time from ADVENTURE_SITE (see tools/macos/build.sh).
    let home = URL(string: Bundle.main.object(forInfoDictionaryKey: "AdventureSite") as? String ?? "http://127.0.0.1:8080/prologue/")!
    var window: NSWindow!
    var page: WKWebView!
    var showingError = false
    let controllers = Controllers()

    func applicationDidFinishLaunching(_ note: Notification) {
        let menu = NSMenu()
        let app = NSMenu()
        menu.addItem(withTitle: "潮汐镇", action: nil, keyEquivalent: "").submenu = app
        app.addItem(withTitle: "退出潮汐镇", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        let edit = NSMenu()
        menu.addItem(withTitle: "编辑", action: nil, keyEquivalent: "").submenu = edit
        for (label, selector, key) in [("剪切","cut:","x"), ("复制","copy:","c"), ("粘贴","paste:","v"), ("全选","selectAll:","a")] {
            edit.addItem(withTitle: label, action: NSSelectorFromString(selector), keyEquivalent: key)
        }
        let game = NSMenu()
        menu.addItem(withTitle: "冒险", action: nil, keyEquivalent: "").submenu = game
        game.addItem(withTitle: "本机冒险", action: #selector(playLocal), keyEquivalent: "1").target = self
        game.addItem(withTitle: "线上冒险", action: #selector(playOnline), keyEquivalent: "2").target = self
        game.addItem(withTitle: "本地双人", action: #selector(playCouch), keyEquivalent: "3").target = self
        game.addItem(withTitle: "重新载入", action: #selector(reloadPage), keyEquivalent: "r").target = self
        game.addItem(withTitle: "在浏览器打开首页", action: #selector(openBrowser), keyEquivalent: "b").target = self
        game.addItem(withTitle: "关闭窗口", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        NSApp.mainMenu = menu

        let cfg = WKWebViewConfiguration()
        cfg.websiteDataStore = .default()
        cfg.mediaTypesRequiringUserActionForPlayback = []
        let url = Bundle.main.url(forResource:"controller", withExtension:"js")!
        let origin = "\(home.scheme!)://\(home.host!)" + (home.port.map { ":\($0)" } ?? "")
        let script = try! String(contentsOf:url,encoding:.utf8).replacingOccurrences(of: "ADVENTURE_ORIGIN", with: origin)
        controllers.site = origin
        cfg.userContentController.addUserScript(WKUserScript(source:script,injectionTime:.atDocumentStart,forMainFrameOnly:true))
        let bounds = NSScreen.main?.visibleFrame ?? NSRect(x: 0,y: 0,width: 960,height: 720)
        let frame = NSRect(x: 0,y: 0,width: min(1100,bounds.width-48),height: min(790,bounds.height-72))
        page = WKWebView(frame: frame, configuration: cfg)
        controllers.attach(page)
        page.navigationDelegate = self
        page.uiDelegate = self
        window = NSWindow(contentRect: frame, styleMask: [.titled,.closable,.resizable,.miniaturizable],
                          backing: .buffered, defer: false)
        window.title = "潮汐镇 · 自由探索"
        window.contentMinSize = NSSize(width: 390,height: 480)
        window.contentView = page
        window.isReleasedWhenClosed = false
        window.center()
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(page)
        NSApp.activate(ignoringOtherApps: true)
        if Bundle.main.url(forResource: "embedded", withExtension: nil) != nil {
            startServer()
        } else {
            playOnline()
        }
    }

    func startServer() {
        ready = false
        server = Process()
        let root = Bundle.main.resourceURL!.appendingPathComponent("embedded")
        let data = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Rumblefield/Adventure")
        window.title = "潮汐镇 · 正在启动本机冒险"
        server.executableURL = root.appendingPathComponent("runtime/bin/python3.11")
        server.arguments = ["-E", "-s", "-B", root.appendingPathComponent("game/adventure/server/local_server.py").path, String(local.port!)]
        server.environment = ["HOME": NSHomeDirectory(), "PATH": "/usr/bin:/bin",
                              "PROLOGUE_GODOT": root.appendingPathComponent("runtime/bin/Godot").path,
                              "PROLOGUE_DATA": data.path, "LANG":"en_US.UTF-8"]
        let pipe = Pipe()
        server.standardOutput = pipe
        do {
            try FileManager.default.createDirectory(at: data, withIntermediateDirectories: true)
            try server.run()
            pipe.fileHandleForWriting.closeFile()
        } catch {
            localFailure()
            return
        }
        DispatchQueue.global().async {
            let message = pipe.fileHandleForReading.availableData
            DispatchQueue.main.async {
                self.ready = String(data: message, encoding: .utf8)?.hasPrefix("READY") == true
                if !self.ready {
                    self.localFailure()
                } else if self.couchRequested {
                    self.playCouch()
                } else {
                    self.playLocal()
                }
            }
        }
    }

    func localFailure() {
        let alert = NSAlert()
        alert.messageText = "本机冒险启动失败"
        alert.informativeText = "请关闭其他本机冒险窗口后重试，或进入线上冒险。"
        alert.addButton(withTitle: "线上冒险")
        alert.addButton(withTitle: "退出")
        alert.beginSheetModal(for: window) { result in
            if result == .alertFirstButtonReturn { self.playOnline() } else { self.window.close() }
        }
    }

    @objc func playLocal() {
        guard ready, server.isRunning else { if !server.isRunning { startServer() }; return }
        window.title = "潮汐镇 · 本机冒险"
        page.load(URLRequest(url: local, cachePolicy: .reloadIgnoringLocalCacheData))
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        guard urls.contains(where: { $0.absoluteString == "rumblefield-adventure://local/couch" }) else { return }
        couchRequested = true
        if ready { playCouch() }
    }

    @objc func playCouch() {
        guard ready, server.isRunning else { localFailure(); return }
        let couch = local.appendingPathComponent("couch.html")
        window.title = "潮汐镇 · 本地双人"
        if page.url != couch {
            page.load(URLRequest(url: couch, cachePolicy: .reloadIgnoringLocalCacheData))
        }
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    @objc func playOnline() {
        window.title = "潮汐镇 · 线上冒险"
        page.load(URLRequest(url: home))
    }

    func applicationWillTerminate(_ notification: Notification) {
        if server.isRunning {
            server.terminate()
            server.waitUntilExit()
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
    @objc func reloadPage() { page.load(URLRequest(url: page.url ?? home, cachePolicy: .reloadIgnoringLocalCacheData)) }
    @objc func openBrowser() { NSWorkspace.shared.open(home) }

    // The page itself can switch between single player and couch mode, so the title follows its URL.
    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        guard let url = webView.url, url.host == local.host, url.port == local.port else { return }
        window.title = url.path == "/couch.html" ? "潮汐镇 · 本地双人" : "潮汐镇 · 本机冒险"
    }

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard let url = action.request.url else { decisionHandler(.cancel); return }
        if action.targetFrame?.isMainFrame == false ||
            (ready && server.isRunning && url.scheme == local.scheme && url.host == local.host && url.port == local.port) ||
            (url.scheme == home.scheme && url.host == home.host && url.port == home.port && url.path.hasPrefix(home.path)) {
            decisionHandler(.allow)
        } else {
            if action.navigationType == .linkActivated && url.scheme == "https" { NSWorkspace.shared.open(url) }
            decisionHandler(.cancel)
        }
    }

    func webView(_ view: WKWebView, didFinish navigation: WKNavigation!) { controllers.reset() }

    func loadFailed(_ error: Error) {
        guard !showingError, (error as NSError).code != NSURLErrorCancelled else { return }
        showingError = true
        let alert = NSAlert()
        alert.messageText = "暂时无法打开潮汐镇"
        alert.informativeText = error.localizedDescription
        for title in ["重试","线上冒险","关闭"] { alert.addButton(withTitle: title) }
        alert.beginSheetModal(for: window) { result in
            self.showingError = false
            if result == .alertFirstButtonReturn { self.reloadPage() }
            else { if result == .alertSecondButtonReturn { self.playOnline() } else { self.window.close() } }
        }
    }
    func webView(_ view: WKWebView, didFailProvisionalNavigation nav: WKNavigation!, withError error: Error) { loadFailed(error) }
    func webView(_ view: WKWebView, didFail nav: WKNavigation!, withError error: Error) { loadFailed(error) }
    func webViewWebContentProcessDidTerminate(_ view: WKWebView) { view.reload() }
    func webView(_ view: WKWebView, runJavaScriptConfirmPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (Bool) -> Void) {
        let alert = NSAlert()
        alert.messageText = message
        alert.addButton(withTitle: "确定")
        alert.addButton(withTitle: "取消")
        alert.beginSheetModal(for: window) { completionHandler($0 == .alertFirstButtonReturn) }
    }
    func webView(_ view: WKWebView, runJavaScriptTextInputPanelWithPrompt prompt: String,
                 defaultText: String?, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (String?) -> Void) {
        let alert = NSAlert()
        alert.messageText = prompt
        let input = NSTextField(frame: NSRect(x: 0,y: 0,width: 320,height: 24))
        input.stringValue = defaultText ?? ""
        alert.accessoryView = input
        alert.addButton(withTitle: "确定")
        alert.addButton(withTitle: "取消")
        alert.beginSheetModal(for: window) { completionHandler($0 == .alertFirstButtonReturn ? input.stringValue : nil) }
        input.selectText(nil)
    }
}

let delegate = Adventure()
let application = NSApplication.shared
application.setActivationPolicy(.regular)
application.delegate = delegate
application.run()

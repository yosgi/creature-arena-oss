import AppKit
import WebKit

// Keep the client and room protocol on the same release. All room credentials
// stay in this helper's persistent WebKit store.
final class Adventure: NSObject, NSApplicationDelegate, WKNavigationDelegate, WKUIDelegate {
    let home = URL(string: "https://creature-arena.pages.dev/prologue/")!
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
        game.addItem(withTitle: "重新载入", action: #selector(reloadPage), keyEquivalent: "r").target = self
        game.addItem(withTitle: "在浏览器打开首页", action: #selector(openBrowser), keyEquivalent: "b").target = self
        game.addItem(withTitle: "关闭窗口", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        NSApp.mainMenu = menu

        let cfg = WKWebViewConfiguration()
        cfg.websiteDataStore = .default()
        cfg.mediaTypesRequiringUserActionForPlayback = []
        let url = Bundle.main.url(forResource:"controller", withExtension:"js")!
        let script = try! String(contentsOf:url,encoding:.utf8)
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
        page.load(URLRequest(url: home))
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
    @objc func reloadPage() { page.load(URLRequest(url: page.url ?? home, cachePolicy: .reloadIgnoringLocalCacheData)) }
    @objc func openBrowser() { NSWorkspace.shared.open(home) }

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard let url = action.request.url else { decisionHandler(.cancel); return }
        if action.targetFrame?.isMainFrame == false ||
            (url.scheme == "https" && url.host == home.host && url.path.hasPrefix(home.path)) {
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
        for title in ["重试","在浏览器中打开","关闭"] { alert.addButton(withTitle: title) }
        alert.beginSheetModal(for: window) { result in
            self.showingError = false
            if result == .alertFirstButtonReturn { self.reloadPage() }
            else { if result == .alertSecondButtonReturn { self.openBrowser() }; self.window.close() }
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

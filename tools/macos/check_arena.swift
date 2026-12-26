import AppKit
import WebKit

// Opens the arena from the home page, comes back in both ways and quits. Compiled together with Adventure.swift by check_arena.sh.
func verifyArena(_ app: Adventure) {
    func fail(_ text: String) -> Never {
        print("FAIL:", text)
        app.arena?.terminate()
        app.server.terminate()
        exit(1)
    }
    func pass(_ text: String) { print("PASS:", text); fflush(stdout) }
    func wait(_ what: String, _ seconds: Double, _ done: @escaping () -> Bool, _ then: @escaping () -> Void) {
        if done() { return then() }
        if seconds <= 0 { fail(what) }
        DispatchQueue.main.asyncAfter(deadline: .now()+0.2) { wait(what, seconds-0.2, done, then) }
    }
    // Clicks the arena button once the home page shows it.
    func openFromHome(_ then: @escaping () -> Void) {
        var clicked = false
        func poll(_ left: Int) {
            if left == 0 { fail("home page with the arena button") }
            app.page.evaluateJavaScript("(()=>{const b=document.getElementById('openArena');if(b)b.click();return !!b})()") { value, _ in
                if value as? Bool == true { clicked = true; return then() }
                if !clicked { DispatchQueue.main.asyncAfter(deadline: .now()+0.3) { poll(left-1) } }
            }
        }
        poll(100)
    }
    func arenaBounds() -> CGRect? {
        let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
        for w in windows where w[kCGWindowOwnerPID as String] as? Int32 == app.arena?.processIdentifier
            && w[kCGWindowLayer as String] as? Int == 0 {
            return CGRect(dictionaryRepresentation: w[kCGWindowBounds as String] as! CFDictionary)
        }
        return nil
    }
    func hidden() -> Bool { !app.window.isVisible && NSApp.activationPolicy() == .accessory }
    func atHome() -> Bool { app.window.isVisible && NSApp.activationPolicy() == .regular && app.arena == nil }

    DispatchQueue.main.asyncAfter(deadline: .now()+2) { openFromHome {
        let before = app.window.frame
        app.playLocal()   // ignored while the arena starts
        if app.window.title != "正在打开对战竞技场…" { fail("the menu waits for the arena") }
        wait("the arena takes the window's place", 30, hidden) {
            let top = NSScreen.screens[0].frame.maxY - before.maxY
            func inPlace() -> Bool {
                guard let seen = arenaBounds() else { return false }
                return abs(seen.minX-before.minX) <= 3 && abs(seen.minY-top) <= 3
                    && abs(seen.width-before.width) <= 3 && abs(seen.height-before.height) <= 3
            }
            // Stage Manager shows a new window as a thumbnail at the side for a moment.
            wait("the arena opens at the same place and size", 3, inPlace) {
                pass("arena opened in place, home hidden")
                DispatchQueue.main.asyncAfter(deadline: .now()+1.5) {
                    if NSWorkspace.shared.frontmostApplication?.processIdentifier != app.arena?.processIdentifier { print("NOTE: arena is not frontmost") }
                    app.arena!.terminationHandler = { p in DispatchQueue.main.async { app.arenaEnded(p) } }
                    kill(app.arena!.processIdentifier, SIGKILL)
                    wait("home after a crash", 5, atHome) {
                        guard let sheet = app.window.attachedSheet else { fail("crash is explained") }
                        app.window.endSheet(sheet)
                        pass("a crash leads home with a message")
                        openFromHome {
                            wait("the arena opens again", 30, hidden) {
                                // Stands in for the arena's own "Back to Home", whose exit code check_pad.gd tests.
                                let real = app.arena!
                                real.terminationHandler = nil
                                real.terminate()
                                let done = Process()
                                done.executableURL = URL(fileURLWithPath: "/bin/sh")
                                done.arguments = ["-c", "exit 10"]
                                done.terminationHandler = { p in DispatchQueue.main.async { app.arenaEnded(p) } }
                                app.arena = done
                                try! done.run()
                                wait("Back to Home", 5, atHome) {
                                    if app.window.attachedSheet != nil { fail("no message after a normal return") }
                                    pass("Back to Home returns to the title page")
                                    app.window.toggleFullScreen(nil)
                                    DispatchQueue.main.asyncAfter(deadline: .now()+2) { openFromHome {
                                        wait("the arena opens from full screen", 30, hidden) {
                                            guard let full = arenaBounds(), full.size == NSScreen.screens[0].frame.size else {
                                                fail("the arena is full screen as well: \(String(describing: arenaBounds()))")
                                            }
                                            pass("full screen carries over")
                                            // An ordinary quit of the arena ends the app: check_arena.sh looks at the exit code.
                                            pass("quitting the arena")
                                            // Godot drops a quit request that arrives while it is still loading, so ask again.
                                            func quit(_ asked: Int) {
                                                guard let arena = app.arena else { return }
                                                print("quit request", asked)
                                                fflush(stdout)
                                                NSRunningApplication(processIdentifier: arena.processIdentifier)?.terminate()
                                                DispatchQueue.main.asyncAfter(deadline: .now()+2) { quit(asked+1) }
                                            }
                                            DispatchQueue.main.asyncAfter(deadline: .now()+4) { quit(1) }
                                            DispatchQueue.main.asyncAfter(deadline: .now()+15) { fail("the app ends with the arena; arena still running: \(app.arena?.isRunning ?? false)") }
                                        }
                                    } }
                                }
                            }
                        }
                    }
                }
            }
        }
    } }
}

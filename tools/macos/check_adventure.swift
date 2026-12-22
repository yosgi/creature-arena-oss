import AppKit
import WebKit

func verifyHome(_ app: Adventure) {
    var attempts = 0
    var generic = PadState()
    generic.update(page:1,usage:48,value:255,low:0,high:255)
    generic.update(page:1,usage:57,value:4,low:0,high:7)
    generic.update(page:9,usage:1,value:1,low:0,high:1)
    precondition(generic.values[0]==1 && generic.values[17]==1 && generic.values[4]==1)
    print("PASS: generic joystick axis, D-pad and button")
    func check() {
        attempts += 1
        guard attempts < 35 else { print("Adventure launch timed out"); exit(1) }
        app.page.evaluateJavaScript("document.querySelector('.home .gold')?.textContent") { value, _ in
            guard let label = value as? String, !label.isEmpty else {
                DispatchQueue.main.asyncAfter(deadline: .now()+1, execute: check)
                return
            }
            let test = """
            const wait=()=>new Promise(r=>setTimeout(r,170))
            const send=(key=-1)=>{
              const state=Array(21).fill(0)
              if(key>=0)state[key+4]=1
              window.rumblefieldControllers([null,state])
            }
            send(0); await wait()
            send(); await wait()
            if(!document.querySelector('.home .gold.pad-focus')) return 'no initial focus: '+document.hasFocus()
            send(13); await wait()
            send(); await wait()
            if(document.querySelector('.home .gold.pad-focus') || !document.querySelector('.pad-focus')) return 'no selection'
            send(12); await wait()
            send(); await wait()
            if(!document.querySelector('.home .gold.pad-focus')) return 'no return'
            return 'ok'
            """
            app.page.callAsyncJavaScript(test,arguments:[:],in:nil,in:.page) { result in
                guard case .success(let text) = result, text as? String == "ok" else { print("FAIL",result); exit(4) }
                app.page.takeSnapshot(with: nil) { image, _ in
                    guard let data = image?.tiffRepresentation,
                          let png = NSBitmapImageRep(data: data)?.representation(using: .png, properties: [:]) else { exit(2) }
                    do { try png.write(to: URL(fileURLWithPath: "adventure.png")) } catch { exit(3) }
                    app.page.evaluateJavaScript("window.rumblefieldControllers([])")
                    print("PASS: WebKit " + label + " focus, down, up")
                    NSApp.terminate(nil)
                }
            }
        }
    }
    DispatchQueue.main.asyncAfter(deadline: .now()+2, execute: check)
}

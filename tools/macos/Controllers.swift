import AppKit
import GameController
import IOKit.hid
import WebKit

// W3C layout: axes LX LY RX RY, then buttons A B X Y LB RB LT RT ...
struct PadState {
    var values = [Double](repeating: 0, count: 21)
    mutating func axis(_ index: Int, _ value: Double) {
        values[index] = (max(-1,min(1,value))*100).rounded()/100
    }
    mutating func button(_ index: Int, _ down: Bool) {
        values[4+index] = down ? 1 : 0
    }
    init() {}
    init(_ p: GCExtendedGamepad) {
        axis(0, Double(p.leftThumbstick.xAxis.value))
        axis(1, -Double(p.leftThumbstick.yAxis.value))
        axis(2, Double(p.rightThumbstick.xAxis.value))
        axis(3, -Double(p.rightThumbstick.yAxis.value))
        let inputs: [GCControllerButtonInput?] = [p.buttonA,p.buttonB,p.buttonX,p.buttonY,
            p.leftShoulder,p.rightShoulder,p.leftTrigger,p.rightTrigger,p.buttonOptions,
            p.buttonMenu,p.leftThumbstickButton,p.rightThumbstickButton,
            p.dpad.up,p.dpad.down,p.dpad.left,p.dpad.right,p.buttonHome]
        for (index,input) in inputs.enumerated() { button(index,input?.isPressed == true) }
    }
    // Generic USB/Bluetooth HID joysticks without an Apple controller profile.
    mutating func update(page: Int, usage: Int, value: Int, low: Int, high: Int) {
        if page == 9 && (1...16).contains(usage) {
            button(usage-1, value != 0)
        } else if page == 1 && (usage == 48 || usage == 49) && high > low {
            axis(usage-48, 2*(Double(value)-Double(low))/(Double(high)-Double(low))-1)
        } else if page == 1 && usage == 57 {
            let hat = value-low
            let dirs = [[7,0,1],[3,4,5],[5,6,7],[1,2,3]]
            for i in 0..<4 { button(12+i, dirs[i].contains(hat)) }
        } else if page == 1 && (144...147).contains(usage) {
            button([12,13,15,14][usage-144], value != 0)
        }
    }
}

// Match just generic desktop game pads and joysticks. Don't seize devices or
// subscribe to keyboard/pointer events. Keep holes when one player leaves.
final class GenericPads {
    let manager = IOHIDManagerCreate(kCFAllocatorDefault, 0)
    var slots: [IOHIDDevice?] = []
    var states: [PadState] = []
    var active = false
    init() {
        let filters = [4,5].map { ["DeviceUsagePage":1, "DeviceUsage":$0] }
        IOHIDManagerSetDeviceMatchingMultiple(manager,filters as CFArray)
        let ctx = Unmanaged.passUnretained(self).toOpaque()
        IOHIDManagerRegisterDeviceMatchingCallback(manager,{ ctx,_,_,device in
            guard let ctx = ctx else { return }
            let pads = Unmanaged<GenericPads>.fromOpaque(ctx).takeUnretainedValue()
            if let i = pads.slots.firstIndex(where: {$0 == nil}) {
                pads.slots[i] = device
                pads.states[i] = PadState()
            } else {
                pads.slots.append(device)
                pads.states.append(PadState())
            }
        }, ctx)
        IOHIDManagerRegisterDeviceRemovalCallback(manager,{ ctx,_,_,device in
            guard let ctx = ctx else { return }
            let pads = Unmanaged<GenericPads>.fromOpaque(ctx).takeUnretainedValue()
            if let i = pads.slots.firstIndex(where: {$0 === device}) { pads.slots[i] = nil }
        },ctx)
        IOHIDManagerRegisterInputValueCallback(manager,{ ctx,_,_,value in
            guard let ctx = ctx else { return }
            let pads = Unmanaged<GenericPads>.fromOpaque(ctx).takeUnretainedValue()
            guard pads.active else { return }
            let el = IOHIDValueGetElement(value)
            let device = IOHIDElementGetDevice(el)
            guard let i = pads.slots.firstIndex(where: {$0 === device}),
                  IOHIDValueGetLength(value) <= MemoryLayout<Int>.size else { return }
            pads.states[i].update(page: Int(IOHIDElementGetUsagePage(el)), usage: Int(IOHIDElementGetUsage(el)),
                                  value: IOHIDValueGetIntegerValue(value), low: IOHIDElementGetLogicalMin(el),
                                  high: IOHIDElementGetLogicalMax(el))
        },ctx)
        IOHIDManagerScheduleWithRunLoop(manager,CFRunLoopGetMain(),CFRunLoopMode.commonModes.rawValue)
        IOHIDManagerOpen(manager,0)
    }
    deinit {
        IOHIDManagerUnscheduleFromRunLoop(manager,CFRunLoopGetMain(),CFRunLoopMode.commonModes.rawValue)
        IOHIDManagerClose(manager,0)
    }
}

final class Controllers {
    let hid = GenericPads()
    private var slots: [GCController?] = []
    private var last: [[Double]?] = []
    var site = ""
    private var timer: Timer?
    private weak var page: WKWebView?
    func attach(_ view: WKWebView) {
        page = view
        let timer = Timer(timeInterval:1/60,repeats:true) { [weak self] _ in self?.poll() }
        self.timer = timer
        RunLoop.main.add(timer,forMode:.common)
    }
    func reset() { last = [] }
    private func poll() {
        guard let view = page else {return}
        guard NSApp.isActive, view.window?.isKeyWindow == true, ((!site.isEmpty && view.url?.absoluteString.hasPrefix(site + "/") == true) || view.url?.absoluteString.hasPrefix("http://127.0.0.1:18774/") == true) else {
            if hid.active { hid.active = false; hid.states = hid.states.map { _ in PadState() } }
            send([],to:view)
            return
        }
        hid.active = true
        let pads = GCController.controllers().filter { $0.extendedGamepad != nil }
        for i in slots.indices where !pads.contains(where: {$0 === slots[i]}) { slots[i] = nil }
        for p in pads where !slots.contains(where: {$0 === p}) {
            if let i = slots.firstIndex(where: {$0 == nil}) { slots[i] = p } else { slots.append(p) }
        }
        if !pads.isEmpty {
            send(slots.map { $0?.extendedGamepad.map { PadState($0).values } },to:view)
        } else {
            send(hid.slots.indices.map { hid.slots[$0] == nil ? nil : hid.states[$0].values },to:view)
        }
    }
    private func send(_ rows: [[Double]?], to view: WKWebView) {
        guard rows != last, let bytes = try? JSONEncoder().encode(rows) else {return}
        last = rows
        view.evaluateJavaScript("window.rumblefieldControllers?.("+String(decoding:bytes,as:UTF8.self)+")")
    }
}

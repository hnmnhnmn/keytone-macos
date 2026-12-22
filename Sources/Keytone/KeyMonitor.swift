import CoreGraphics
import Foundation

/// Listen-only keyboard tap. Reads only key codes, never characters, and stores nothing.
final class KeyMonitor {
    private let handler: (Int, Bool) -> Void
    private var tap: CFMachPort?
    private var down = Set<Int>()

    init(handler: @escaping (_ keyCode: Int, _ up: Bool) -> Void) { self.handler = handler }

    static var allowed: Bool { CGPreflightListenEventAccess() }

    func start() -> Bool {
        if tap != nil { return true }
        guard Self.allowed else { return false }
        let mask = [CGEventType.keyDown, .keyUp, .flagsChanged].reduce(CGEventMask(0)) { $0 | 1 << $1.rawValue }
        let callback: CGEventTapCallBack = { _, type, event, info in
            Unmanaged<KeyMonitor>.fromOpaque(info!).takeUnretainedValue().receive(type, event)
            return Unmanaged.passUnretained(event)
        }
        // The HID tap sits before input methods, so it sees the keys that were really pressed.
        for location in [CGEventTapLocation.cghidEventTap, .cgSessionEventTap] where tap == nil {
            tap = CGEvent.tapCreate(tap: location, place: .headInsertEventTap, options: .listenOnly,
                                    eventsOfInterest: mask, callback: callback,
                                    userInfo: Unmanaged.passUnretained(self).toOpaque())
        }
        guard let tap else { return false }
        let source = CFMachPortCreateRunLoopSource(nil, tap, 0)
        let thread = Thread {
            CFRunLoopAddSource(CFRunLoopGetCurrent(), source, .commonModes)
            CFRunLoopRun()
        }
        thread.qualityOfService = .userInteractive
        thread.name = "keytone.keys"
        thread.start()
        return true
    }

    private func receive(_ type: CGEventType, _ event: CGEvent) {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            down.removeAll()
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return
        }
        // Vietnamese input methods post fake backspaces and letters. Real keys have no source process.
        guard event.getIntegerValueField(.eventSourceUnixProcessID) == 0 else { return }
        let code = Int(event.getIntegerValueField(.keyboardEventKeycode))
        switch type {
        case .keyDown:
            if event.getIntegerValueField(.keyboardEventAutorepeat) == 0 { handler(code, false) }
        case .keyUp:
            handler(code, true)
        case .flagsChanged:
            if code == 57 {  // Caps Lock reports one event per press.
                handler(code, false)
            } else if let bit = Self.modifiers[code] {
                let pressed = event.flags.rawValue & bit != 0
                if pressed ? down.insert(code).inserted : down.remove(code) != nil { handler(code, !pressed) }
            }
        default: break
        }
    }

    /// Left/right specific flag bits (NX_DEVICE*KEYMASK), plus Fn.
    private static let modifiers: [Int: UInt64] = [
        59: 0x1, 56: 0x2, 60: 0x4, 55: 0x8, 54: 0x10, 58: 0x20, 61: 0x40, 62: 0x2000, 63: 0x800000,
    ]
}

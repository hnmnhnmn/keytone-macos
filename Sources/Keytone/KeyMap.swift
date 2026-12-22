import Foundation

/// Physical key: decides which slice plays, its pitch and its stereo position.
struct Key {
    let code: String
    let pan: Float
    let wide: Bool
    let hash: Int
    var space: Bool { code == "Space" }

    init(code: String, pan: Float, wide: Bool) {
        self.code = code
        self.pan = pan
        self.wide = wide
        // Same hash as the web version (JS double arithmetic, then `>>> 0`).
        let h = code.utf16.reduce(0.0) { $0 * 31 + Double($1) }
        hash = Int(h.truncatingRemainder(dividingBy: 4_294_967_296))
    }
}

enum KeyMap {
    private static let rows: [[(String, Int, Double)]] = [
        [("Escape", 53, 1), ("F1", 122, 1), ("F2", 120, 1), ("F3", 99, 1), ("F4", 118, 1), ("F5", 96, 1),
         ("F6", 97, 1), ("F7", 98, 1), ("F8", 100, 1), ("F9", 101, 1), ("F10", 109, 1), ("F11", 103, 1),
         ("F12", 111, 1), ("F13", 105, 1), ("F14", 107, 1), ("F15", 113, 1)],
        [("Backquote", 50, 1), ("Digit1", 18, 1), ("Digit2", 19, 1), ("Digit3", 20, 1), ("Digit4", 21, 1),
         ("Digit5", 23, 1), ("Digit6", 22, 1), ("Digit7", 26, 1), ("Digit8", 28, 1), ("Digit9", 25, 1),
         ("Digit0", 29, 1), ("Minus", 27, 1), ("Equal", 24, 1), ("Backspace", 51, 2), ("PageUp", 116, 1)],
        [("Tab", 48, 1.5), ("KeyQ", 12, 1), ("KeyW", 13, 1), ("KeyE", 14, 1), ("KeyR", 15, 1), ("KeyT", 17, 1),
         ("KeyY", 16, 1), ("KeyU", 32, 1), ("KeyI", 34, 1), ("KeyO", 31, 1), ("KeyP", 35, 1),
         ("BracketLeft", 33, 1), ("BracketRight", 30, 1), ("Backslash", 42, 1.5), ("PageDown", 121, 1)],
        [("CapsLock", 57, 1.75), ("KeyA", 0, 1), ("KeyS", 1, 1), ("KeyD", 2, 1), ("KeyF", 3, 1), ("KeyG", 5, 1),
         ("KeyH", 4, 1), ("KeyJ", 38, 1), ("KeyK", 40, 1), ("KeyL", 37, 1), ("Semicolon", 41, 1),
         ("Quote", 39, 1), ("Enter", 36, 2.25), ("Home", 115, 1)],
        [("ShiftLeft", 56, 2.25), ("KeyZ", 6, 1), ("KeyX", 7, 1), ("KeyC", 8, 1), ("KeyV", 9, 1), ("KeyB", 11, 1),
         ("KeyN", 45, 1), ("KeyM", 46, 1), ("Comma", 43, 1), ("Period", 47, 1), ("Slash", 44, 1),
         ("ShiftRight", 60, 1.75), ("ArrowUp", 126, 1), ("End", 119, 1)],
        [("ControlLeft", 59, 1.25), ("AltLeft", 58, 1.25), ("MetaLeft", 55, 1.25), ("Space", 49, 6.25),
         ("MetaRight", 54, 1), ("AltRight", 61, 1), ("ControlRight", 62, 1), ("ArrowLeft", 123, 1),
         ("ArrowDown", 125, 1), ("ArrowRight", 124, 1)],
    ]
    /// Keys outside the 75% block: (code, key code, x from -0.5 to 0.5, wide).
    private static let extras: [(String, Int, Double, Bool)] = [
        ("Fn", 63, -0.47, false), ("IntlBackslash", 10, -0.4, false), ("Delete", 117, 0.47, false),
        ("Insert", 114, 0.44, false), ("NumLock", 71, 0.42, false), ("NumpadEqual", 81, 0.44, false),
        ("NumpadDivide", 75, 0.46, false), ("NumpadMultiply", 67, 0.48, false),
        ("NumpadSubtract", 78, 0.5, false), ("NumpadAdd", 69, 0.5, true), ("NumpadEnter", 76, 0.5, true),
        ("NumpadDecimal", 65, 0.46, false), ("Numpad0", 82, 0.43, true), ("Numpad1", 83, 0.42, false),
        ("Numpad2", 84, 0.44, false), ("Numpad3", 85, 0.46, false), ("Numpad4", 86, 0.42, false),
        ("Numpad5", 87, 0.44, false), ("Numpad6", 88, 0.46, false), ("Numpad7", 89, 0.42, false),
        ("Numpad8", 91, 0.44, false), ("Numpad9", 92, 0.46, false),
    ]

    static let keys: [Int: Key] = {
        var out: [Int: Key] = [:]
        for row in rows {
            var x = 0.0
            for (code, id, width) in row {
                out[id] = Key(code: code, pan: Float(((x + width / 2) / 16 - 0.5) * 0.8), wide: width >= 1.7)
                x += width
            }
        }
        for (code, id, x, wide) in extras { out[id] = Key(code: code, pan: Float(x * 0.8), wide: wide) }
        return out
    }()

    static func key(_ id: Int) -> Key { keys[id] ?? Key(code: "Key\(id)", pan: 0, wide: false) }
}

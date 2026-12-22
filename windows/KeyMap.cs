using System.Collections.Generic;

namespace Keytone
{
    /// Physical key: decides which slice plays, its pitch and its stereo position.
    public class Key
    {
        public readonly string Code;
        public readonly float Pan;
        public readonly bool Wide;
        public readonly long Hash;
        public bool Space => Code == "Space";

        public Key(string code, double pan, bool wide)
        {
            Code = code; Pan = (float)pan; Wide = wide;
            // Same hash as the Mac and web versions (double arithmetic, then modulo 2^32).
            double h = 0;
            foreach (var c in code) h = h * 31 + c;
            Hash = (long)(h % 4294967296.0);
        }
    }

    /// Keys by scan code, so the layout (AZERTY, Dvorak, ...) does not matter. Extended keys have 0x100 added.
    public static class KeyMap
    {
        private static readonly (string, int, double)[][] Rows =
        {
            new[] { ("Escape", 0x01, 1.0), ("F1", 0x3B, 1), ("F2", 0x3C, 1), ("F3", 0x3D, 1), ("F4", 0x3E, 1), ("F5", 0x3F, 1),
                ("F6", 0x40, 1), ("F7", 0x41, 1), ("F8", 0x42, 1), ("F9", 0x43, 1), ("F10", 0x44, 1), ("F11", 0x57, 1),
                ("F12", 0x58, 1), ("PrintScreen", 0x137, 1), ("ScrollLock", 0x46, 1), ("Pause", 0x45, 1) },
            new[] { ("Backquote", 0x29, 1.0), ("Digit1", 0x02, 1), ("Digit2", 0x03, 1), ("Digit3", 0x04, 1), ("Digit4", 0x05, 1),
                ("Digit5", 0x06, 1), ("Digit6", 0x07, 1), ("Digit7", 0x08, 1), ("Digit8", 0x09, 1), ("Digit9", 0x0A, 1),
                ("Digit0", 0x0B, 1), ("Minus", 0x0C, 1), ("Equal", 0x0D, 1), ("Backspace", 0x0E, 2), ("PageUp", 0x149, 1) },
            new[] { ("Tab", 0x0F, 1.5), ("KeyQ", 0x10, 1), ("KeyW", 0x11, 1), ("KeyE", 0x12, 1), ("KeyR", 0x13, 1), ("KeyT", 0x14, 1),
                ("KeyY", 0x15, 1), ("KeyU", 0x16, 1), ("KeyI", 0x17, 1), ("KeyO", 0x18, 1), ("KeyP", 0x19, 1),
                ("BracketLeft", 0x1A, 1), ("BracketRight", 0x1B, 1), ("Backslash", 0x2B, 1.5), ("PageDown", 0x151, 1) },
            new[] { ("CapsLock", 0x3A, 1.75), ("KeyA", 0x1E, 1), ("KeyS", 0x1F, 1), ("KeyD", 0x20, 1), ("KeyF", 0x21, 1), ("KeyG", 0x22, 1),
                ("KeyH", 0x23, 1), ("KeyJ", 0x24, 1), ("KeyK", 0x25, 1), ("KeyL", 0x26, 1), ("Semicolon", 0x27, 1),
                ("Quote", 0x28, 1), ("Enter", 0x1C, 2.25), ("Home", 0x147, 1) },
            new[] { ("ShiftLeft", 0x2A, 2.25), ("KeyZ", 0x2C, 1), ("KeyX", 0x2D, 1), ("KeyC", 0x2E, 1), ("KeyV", 0x2F, 1), ("KeyB", 0x30, 1),
                ("KeyN", 0x31, 1), ("KeyM", 0x32, 1), ("Comma", 0x33, 1), ("Period", 0x34, 1), ("Slash", 0x35, 1),
                ("ShiftRight", 0x36, 1.75), ("ArrowUp", 0x148, 1), ("End", 0x14F, 1) },
            new[] { ("ControlLeft", 0x1D, 1.25), ("MetaLeft", 0x15B, 1.25), ("AltLeft", 0x38, 1.25), ("Space", 0x39, 6.25),
                ("AltRight", 0x138, 1), ("ContextMenu", 0x15D, 1), ("ControlRight", 0x11D, 1), ("ArrowLeft", 0x14B, 1),
                ("ArrowDown", 0x150, 1), ("ArrowRight", 0x14D, 1) },
        };
        /// Keys outside the 75% block: (code, scan code, x from -0.5 to 0.5, wide).
        private static readonly (string, int, double, bool)[] Extras =
        {
            ("IntlBackslash", 0x56, -0.4, false), ("Delete", 0x153, 0.47, false), ("Insert", 0x152, 0.44, false),
            ("MetaRight", 0x15C, 0.2, false), ("NumLock", 0x145, 0.42, false), ("NumpadDivide", 0x135, 0.46, false),
            ("NumpadMultiply", 0x37, 0.48, false), ("NumpadSubtract", 0x4A, 0.5, false), ("NumpadAdd", 0x4E, 0.5, true),
            ("NumpadEnter", 0x11C, 0.5, true), ("NumpadDecimal", 0x53, 0.46, false), ("Numpad0", 0x52, 0.43, true),
            ("Numpad1", 0x4F, 0.42, false), ("Numpad2", 0x50, 0.44, false), ("Numpad3", 0x51, 0.46, false),
            ("Numpad4", 0x4B, 0.42, false), ("Numpad5", 0x4C, 0.44, false), ("Numpad6", 0x4D, 0.46, false),
            ("Numpad7", 0x47, 0.42, false), ("Numpad8", 0x48, 0.44, false), ("Numpad9", 0x49, 0.46, false),
        };

        public static readonly Dictionary<int, Key> Keys = Make();
        public static readonly Dictionary<string, Key> ByCode = new Dictionary<string, Key>();

        private static Dictionary<int, Key> Make()
        {
            var all = new Dictionary<int, Key>();
            foreach (var row in Rows)
            {
                double x = 0;
                foreach (var (code, id, width) in row)
                {
                    all[id] = new Key(code, ((x + width / 2) / 16 - 0.5) * 0.8, width >= 1.7);
                    x += width;
                }
            }
            foreach (var (code, id, x, wide) in Extras) all[id] = new Key(code, x * 0.8, wide);
            return all;
        }

        static KeyMap() { foreach (var k in Keys.Values) ByCode[k.Code] = k; }

        public static Key Get(int id) =>
            // Windows reports the right Shift key as extended.
            Keys.TryGetValue(id == 0x136 ? 0x36 : id, out var k) ? k : new Key("Key" + id, 0, false);
    }
}

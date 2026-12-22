using System;
using System.ComponentModel;
using System.Diagnostics;
using System.Runtime.InteropServices;
using System.Threading;

namespace Keytone
{
    /// Listens to key presses in every app. Reads scan codes only and never changes or stores a key.
    public sealed class KeyMonitor
    {
        [StructLayout(LayoutKind.Sequential)] private struct Hook { public int vk, scan, flags, time; public IntPtr extra; }
        [StructLayout(LayoutKind.Sequential)] private struct Msg { public IntPtr hwnd; public int message; public IntPtr w, l; public int time, x, y; }
        private delegate IntPtr Proc(int code, IntPtr w, IntPtr l);
        [DllImport("user32.dll", SetLastError = true)] private static extern IntPtr SetWindowsHookEx(int id, Proc proc, IntPtr module, int thread);
        [DllImport("user32.dll")] private static extern IntPtr CallNextHookEx(IntPtr hook, int code, IntPtr w, IntPtr l);
        [DllImport("user32.dll")] private static extern int GetMessage(out Msg m, IntPtr hwnd, int min, int max);
        [DllImport("kernel32.dll", CharSet = CharSet.Unicode)] private static extern IntPtr GetModuleHandle(string name);

        private readonly Action<int, bool> handler;
        private readonly Proc proc;  // Kept alive for Windows.
        private readonly long[] held = new long[0x200];  // When each held key last reported, 0 when up.

        public KeyMonitor(Action<int, bool> handler)
        {
            this.handler = handler;
            proc = OnKey;
            // A thread of its own: a busy window must not delay typing.
            new Thread(Run) { IsBackground = true, Priority = ThreadPriority.Highest, Name = "keys" }.Start();
        }

        private void Run()
        {
            if (SetWindowsHookEx(13, proc, GetModuleHandle(null), 0) == IntPtr.Zero)
            {
                Trace.WriteLine("Keytone: no keyboard hook: " + new Win32Exception().Message);
                return;
            }
            while (GetMessage(out _, IntPtr.Zero, 0, 0) > 0) { }
        }

        private IntPtr OnKey(int code, IntPtr w, IntPtr l)
        {
            if (code == 0)
            {
                var k = Marshal.PtrToStructure<Hook>(l);
                // 0xE7: text typed by software. 0x21D: the extra Control that AltGr sends.
                if (k.vk != 0xE7 && k.scan != 0x21D && k.scan != 0) Key((k.scan & 0xFF) | (k.flags & 1) << 8, (k.flags & 0x80) != 0);
            }
            return CallNextHookEx(IntPtr.Zero, code, w, l);
        }

        private void Key(int id, bool up)
        {
            long now = Stopwatch.GetTimestamp(), last = held[id];
            held[id] = up ? 0 : now;
            // Holding a key repeats it. A long gap means its release was missed, for example on the lock screen.
            if (!up && last != 0 && now - last < Stopwatch.Frequency * 1.2) return;
            handler(id, up);
        }
    }
}

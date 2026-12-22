using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Runtime.InteropServices;
using System.Threading;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using System.Windows.Threading;
using NAudio.CoreAudioApi;
using NAudio.Wave;
using Wpf.Ui.Appearance;

namespace Keytone
{
    /// Run by .github/workflows/windows.yml. `Keytone.exe --test-<name> <output>`. None of them touches the user's settings.
    public static class Tests
    {
        public static bool Run(string name, string path)
        {
            var failures = new List<string>();
            var info = "";
            try
            {
                info = name == "--test-sounds" ? Sounds(failures) : name == "--test-live" ? Live(failures) : Shots(path, failures);
            }
            catch (Exception e) { failures.Add(e.ToString()); }
            var report = name == "--test-shots" ? Path.Combine(path, "result.txt") : path;
            File.WriteAllText(report, name + ": " + info + "\n" + (failures.Count == 0 ? "PASS" : "FAIL\n" + string.Join("\n", failures)) + "\n");
            return failures.Count == 0;
        }

        /// Renders every sound without a sound card and checks levels.
        private static string Sounds(List<string> failures)
        {
            const int frames = 6000;
            var engine = new SoundEngine(true);
            var buffer = new float[frames * 2];
            float quietest = 9, loudest = 0;
            (float l, float r) Peak(SoundEngine e)
            {
                e.Read(buffer, 0, buffer.Length);
                float l = 0, r = 0;
                for (var i = 0; i < buffer.Length; i += 2) { l = Math.Max(l, Math.Abs(buffer[i])); r = Math.Max(r, Math.Abs(buffer[i + 1])); }
                return (l, r);
            }
            foreach (var bank in Catalog.Shared.banks.Keys)
            {
                if (!engine.SelectNow(bank)) { failures.Add(bank + ": not loaded"); continue; }
                foreach (var (code, up) in new[] { ("KeyA", false), ("KeyA", true), ("Enter", false), ("Space", false) })
                {
                    engine.Play(KeyMap.ByCode[code], up);
                    var q = Peak(engine);
                    if (Math.Max(q.l, q.r) < 0.005) failures.Add($"{bank}: {code} up={up} silent");
                }
                engine.Play(KeyMap.ByCode["KeyA"]);
                var p = Peak(engine);
                var top = Math.Max(p.l, p.r);
                quietest = Math.Min(quietest, top); loudest = Math.Max(loudest, top);
                if (top < 0.02) failures.Add(bank + ": silent");
                if (p.l <= p.r) failures.Add(bank + ": A should lean left");
                if (Peak(engine).l > 0) failures.Add(bank + ": voice did not end");
            }
            foreach (var a in Catalog.Loops)
            {
                var e = new SoundEngine(true);
                if (!e.SetAmbienceNow(a.id)) { failures.Add(a.id + ": not loaded"); continue; }
                float Level(double seconds)
                {
                    float top = 0;
                    for (var i = 0; i < seconds * SoundEngine.Rate / frames; i++) top = Math.Max(top, Peak(e).l);
                    return top;
                }
                if (Level(1) > 0) failures.Add(a.id + ": plays before typing");
                e.Touch();
                var on = Level(4);
                if (on < 0.03 || on >= 1) failures.Add(a.id + ": level " + on);
                Level(12);
                if (Level(1) > 0) failures.Add(a.id + ": does not stop after typing");
            }
            foreach (var b in Catalog.Shared.boards) if (!File.Exists(Catalog.Preview(b.id))) failures.Add(b.id + ": no preview");
            foreach (var (culture, want) in new[] { ("vi-VN", "vi"), ("zh-CN", "zh-Hans"), ("pt-BR", "pt-BR"), ("de-AT", "de"), ("sv-SE", "en") })
                if (L10n.Match(culture) != want) failures.Add(culture + ": language " + L10n.Match(culture));
            return $"languages {L10n.Languages.Length}, ambience {Catalog.Loops.Count}, banks {Catalog.Shared.banks.Count}, boards {Catalog.Shared.boards.Count}, keys {KeyMap.Keys.Count}, peak {quietest}...{loudest}";
        }

        [DllImport("user32.dll")] private static extern void keybd_event(byte vk, byte scan, int flags, IntPtr extra);

        /// Presses real keys and listens to what comes out of the speakers.
        private static string Live(List<string> failures)
        {
            var heard = new List<(int, bool)>();
            var engine = new SoundEngine();
            engine.SelectNow("red");
            new KeyMonitor((id, up) => { lock (heard) heard.Add((id, up)); engine.Play(KeyMap.Get(id), up); });
            Thread.Sleep(500);
            var devices = new MMDeviceEnumerator();
            var speaker = devices.GetDefaultAudioEndpoint(DataFlow.Render, Role.Console);
            var levels = new float[3];  // Loopback, the far end of a virtual cable, the Windows level meter.
            var names = new[] { "loopback", "cable", "meter" };
            var captures = new List<WasapiCapture>();
            void Listen(int n, Func<WasapiCapture> make)
            {
                try
                {
                    var c = make();
                    c.DataAvailable += (s, e) =>
                    {
                        var x = new WaveBuffer(e.Buffer);
                        for (var i = 0; i < e.BytesRecorded / 4; i++) levels[n] = Math.Max(levels[n], Math.Abs(x.FloatBuffer[i]));
                    };
                    if (c.WaveFormat.BitsPerSample != 32) { names[n] += " " + c.WaveFormat; return; }
                    c.StartRecording();
                    captures.Add(c);
                }
                catch (Exception e) { names[n] += " (" + e.Message.Trim() + ")"; }
            }
            Listen(0, () => new WasapiLoopbackCapture(speaker));
            Listen(1, () => new WasapiCapture(devices.GetDefaultAudioEndpoint(DataFlow.Capture, Role.Console)));
            void Listening(int ms)
            {
                for (var end = Environment.TickCount + ms; Environment.TickCount < end; Thread.Sleep(5))
                    levels[2] = Math.Max(levels[2], speaker.AudioMeterInformation.MasterPeakValue);
            }
            Listening(500);
            if (levels.Max() > 0.001) failures.Add("noise before typing: " + levels.Max());
            foreach (var (vk, scan) in new (byte, byte)[] { (0x41, 0x1E), (0x10, 0x2A), (0x4C, 0x26) })
            {
                keybd_event(vk, scan, 0, IntPtr.Zero);
                Listening(60);
                keybd_event(vk, scan, 0, IntPtr.Zero);  // Repeat while held: must stay silent.
                Listening(60);
                keybd_event(vk, scan, 2, IntPtr.Zero);
                Listening(120);
            }
            Listening(600);
            if (!engine.IsRunning) failures.Add("output is not running");
            if (!engine.IsDrained) failures.Add("the sound card took nothing");
            if (levels.Max() < 0.02) failures.Add("nothing came out");
            foreach (var c in captures) c.StopRecording();
            var want = new[] { (0x1E, false), (0x1E, true), (0x2A, false), (0x2A, true), (0x26, false), (0x26, true) };
            lock (heard) if (!heard.SequenceEqual(want)) failures.Add("keys: " + string.Join(" ", heard));
            return $"keys {heard.Count}, {speaker.FriendlyName}, volume {speaker.AudioEndpointVolume.MasterVolumeLevelScalar}, mute {speaker.AudioEndpointVolume.Mute}, " + string.Join(", ", names.Select((n, i) => n + " " + levels[i]));
        }

        private static string Shots(string folder, List<string> failures)
        {
            Directory.CreateDirectory(folder);
            var model = new Model(false);
            var window = new MainWindow(model) { ShowInTaskbar = true };
            window.Show();
            Wait(window.Ready);
            SystemThemeWatcher.UnWatch(window);
            model.Select(Catalog.Shared.boards.First(b => b.id == "kbsim"), "kbs-mxblue", false);
            model.Ambience = "rain";
            foreach (var theme in new[] { ApplicationTheme.Light, ApplicationTheme.Dark })
                foreach (var l in L10n.Languages)
                {
                    if (theme == ApplicationTheme.Dark && l != "en") continue;
                    ApplicationThemeManager.Apply(theme, Wpf.Ui.Controls.WindowBackdropType.None);
                    model.Language = l;
                    Wait(Task.Delay(250));
                    Save(window, Path.Combine(folder, l + "-" + theme + ".png"));
                }
            window.Search.Text = "holy panda";
            Wait(Task.Delay(200));
            if (window.Shown != 1) failures.Add("search found " + window.Shown);
            window.Width = window.MinWidth;
            window.Search.Text = "zzz";
            Wait(Task.Delay(300));
            Save(window, Path.Combine(folder, "small-empty.png"));
            return "saved";
        }

        /// Keeps the window alive while waiting.
        private static void Wait(Task task)
        {
            var frame = new DispatcherFrame();
            task.ContinueWith(t => frame.Continue = false, TaskScheduler.FromCurrentSynchronizationContext());
            Dispatcher.PushFrame(frame);
            task.GetAwaiter().GetResult();
        }

        private static void Save(MainWindow window, string file)
        {
            var root = (FrameworkElement)window.Content;
            var image = new RenderTargetBitmap((int)root.ActualWidth, (int)root.ActualHeight, 96, 96, PixelFormats.Pbgra32);
            image.Render(root);
            var png = new PngBitmapEncoder();
            png.Frames.Add(BitmapFrame.Create(image));
            using (var f = File.Create(file)) png.Save(f);
        }
    }
}

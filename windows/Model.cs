using System;
using System.Globalization;
using System.Linq;
using System.Reflection;
using System.Threading;
using System.Threading.Tasks;
using Microsoft.Win32;

namespace Keytone
{
    /// Settings, kept in HKCU\Software\Keytone, and what plays.
    public sealed class Model
    {
        private const string Root = @"Software\Keytone", RunKey = @"Software\Microsoft\Windows\CurrentVersion\Run";
        public readonly SoundEngine Engine;
        public Board Board { get; private set; }
        public string Bank { get; private set; }
        public bool Demo { get; private set; }
        /// Raised on the calling thread when anything shown on screen changed.
        public event Action Changed;

        private readonly bool keep;
        private volatile bool enabled, releases;
        private double volume, ambienceVolume;
        private string ambience, language;
        private bool ambienceTyping;
        private KeyMonitor monitor;
        private CancellationTokenSource demo;

        /// `keep` false: a scratch model for tests that neither reads nor writes the user's settings.
        public Model(bool keep = true)
        {
            this.keep = keep;
            Engine = new SoundEngine();
            Board = Catalog.Shared.boards.FirstOrDefault(b => b.id == Load("board", "")) ?? Catalog.Shared.boards[0];
            var bank = Load("bank", "");
            Bank = Board.banks.Contains(bank) ? bank : Board.banks[0];
            language = Load("language", "");
            if (!L10n.Languages.Contains(language)) language = "";
            enabled = Load("enabled", "1") == "1";
            releases = Load("releases", "1") == "1";
            volume = Number("volume", 0.74);
            ambience = Load("ambience", "");
            if (Catalog.Loops.All(a => a.id != ambience)) ambience = "";
            ambienceVolume = Number("ambienceVolume", 0.5);
            ambienceTyping = Load("ambienceTyping", "1") == "1";
            Engine.SetVolume((float)volume);
            Engine.Select(Bank);
            SetAmbience();
        }

        public void Listen() => monitor = monitor ?? new KeyMonitor((id, up) =>
        {
            if (enabled && (!up || releases)) Engine.Play(KeyMap.Get(id), up);
        });

        public bool Enabled { get => enabled; set { enabled = value; Save("enabled", value); SetAmbience(); Changed?.Invoke(); } }
        public bool Releases { get => releases; set { releases = value; Save("releases", value); } }
        public double Volume { get => volume; set { volume = value; Save("volume", value); Engine.SetVolume((float)value); } }
        /// Background sound id. Empty: none.
        public string Ambience { get => ambience; set { ambience = value; Save("ambience", value); SetAmbience(); Engine.Touch(); Changed?.Invoke(); } }
        public double AmbienceVolume { get => ambienceVolume; set { ambienceVolume = value; Save("ambienceVolume", value); SetAmbience(); Engine.Touch(); } }
        public bool AmbienceTyping { get => ambienceTyping; set { ambienceTyping = value; Save("ambienceTyping", value); SetAmbience(); } }
        /// Empty follows Windows.
        public string Language { get => language; set { language = value; Save("language", value); Changed?.Invoke(); } }
        public string Text(string key) => L10n.Text(key, language == "" ? L10n.System : language);

        private void SetAmbience() => Engine.SetAmbience(ambience, (float)ambienceVolume, !ambienceTyping, enabled);

        public void Select(Board board, string bank = null, bool preview = true)
        {
            Board = board;
            Bank = bank ?? board.banks[0];
            Save("board", board.id);
            Save("bank", Bank);
            Engine.Select(Bank);
            if (preview) Play("hello"); else Changed?.Invoke();
        }

        public void ToggleDemo()
        {
            if (!Demo) { Play("the quick brown fox jumps over the lazy dog\n"); return; }
            demo.Cancel();
            Demo = false;
            Changed?.Invoke();
        }

        private async void Play(string text)
        {
            demo?.Cancel();
            var mine = demo = new CancellationTokenSource();
            Demo = true;
            Changed?.Invoke();
            var random = new Random();
            try
            {
                foreach (var c in text)
                {
                    var key = KeyMap.ByCode[c == ' ' ? "Space" : c == '\n' ? "Enter" : "Key" + char.ToUpperInvariant(c)];
                    await Task.Delay(random.Next(45, 96), mine.Token);
                    Engine.Play(key);
                    await Task.Delay(random.Next(40, 66), mine.Token);
                    if (releases) Engine.Play(key, true);
                }
            }
            catch (OperationCanceledException) { return; }
            if (demo != mine) return;
            Demo = false;
            Changed?.Invoke();
        }

        public bool LaunchAtLogin
        {
            get { using (var k = Registry.CurrentUser.OpenSubKey(RunKey)) return k?.GetValue("Keytone") != null; }
            set
            {
                if (!keep) return;
                using (var k = Registry.CurrentUser.CreateSubKey(RunKey))
                    if (value) k.SetValue("Keytone", "\"" + Assembly.GetExecutingAssembly().Location + "\" --tray");
                    else k.DeleteValue("Keytone", false);
            }
        }

        /// On by default, once, and only for an installed copy.
        public void SetLoginDefault()
        {
            if (Load("loginSet", "") == "1" || !System.IO.File.Exists(System.IO.Path.Combine(AppDomain.CurrentDomain.BaseDirectory, "unins000.exe"))) return;
            Save("loginSet", true);
            LaunchAtLogin = true;
        }

        private string Load(string name, string fallback)
        {
            if (!keep) return fallback;
            using (var k = Registry.CurrentUser.OpenSubKey(Root)) return k?.GetValue(name) as string ?? fallback;
        }

        private double Number(string name, double fallback) =>
            double.TryParse(Load(name, ""), NumberStyles.Float, CultureInfo.InvariantCulture, out var v) && v >= 0 && v <= 1 ? v : fallback;

        private void Save(string name, object value)
        {
            if (!keep) return;
            var text = value is bool b ? (b ? "1" : "0") : Convert.ToString(value, CultureInfo.InvariantCulture);
            using (var k = Registry.CurrentUser.CreateSubKey(Root)) k.SetValue(name, text);
        }
    }
}

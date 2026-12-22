using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Automation;
using System.Windows.Controls;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using Wpf.Ui.Appearance;

namespace Keytone
{
    public partial class MainWindow
    {
        private readonly Model model;
        private readonly Dictionary<string, Button> cards = new Dictionary<string, Button>();
        private readonly Dictionary<string, Border> pictures = new Dictionary<string, Border>();
        private readonly Dictionary<string, BitmapSource> photos = new Dictionary<string, BitmapSource>();
        private bool filling;  // True while controls are being set from the model.
        private string shownLanguage, shownBoard;

        public Task Ready { get; }

        public MainWindow(Model model)
        {
            this.model = model;
            InitializeComponent();
            // Keep the title bar on screen on small laptops.
            Height = Math.Min(Height, SystemParameters.WorkArea.Height);
            Icon = BitmapFrame.Create(new Uri(System.IO.Path.Combine(Catalog.Folder, "Keytone.ico")));
            ApplicationThemeManager.ApplySystemTheme();
            SystemThemeWatcher.Watch(this, Wpf.Ui.Controls.WindowBackdropType.None, true);

            Banks.SelectionChanged += (s, e) => { if (!filling && Tagged(Banks) is string id) model.Select(model.Board, id); };
            Volume.ValueChanged += (s, e) => { if (!filling) model.Volume = Volume.Value; };
            Listen.Click += (s, e) => model.ToggleDemo();
            Enable.Click += (s, e) => model.Enabled = Enable.IsChecked == true;
            Background_.SelectionChanged += (s, e) => { if (!filling && Tagged(Background_) is string id) model.Ambience = id; };
            BackgroundVolume.ValueChanged += (s, e) => { if (!filling) model.AmbienceVolume = BackgroundVolume.Value; };
            OnlyTyping.Click += (s, e) => model.AmbienceTyping = OnlyTyping.IsChecked == true;
            Releases.Click += (s, e) => model.Releases = Releases.IsChecked == true;
            Login.Click += (s, e) => model.LaunchAtLogin = Login.IsChecked == true;
            Languages.SelectionChanged += (s, e) => { if (!filling && Tagged(Languages) is string id) model.Language = id; };
            Search.TextChanged += (s, e) => Filter();
            Scroller.SizeChanged += (s, e) => Columns();
            IsVisibleChanged += (s, e) => { if (IsVisible) Login.IsChecked = model.LaunchAtLogin; };

            foreach (var b in Catalog.Shared.boards) Cards.Children.Add(cards[b.id] = Card(b));
            model.Changed += Refresh;
            Refresh();
            Ready = LoadPictures();
        }

        private static object Tagged(ComboBox box) => (box.SelectedItem as ComboBoxItem)?.Tag;

        private static void Fill(ComboBox box, IEnumerable<(string id, string text)> items, string selected)
        {
            box.Items.Clear();
            foreach (var (id, text) in items) box.Items.Add(new ComboBoxItem { Tag = id, Content = text, IsSelected = id == selected });
        }

        private void Refresh()
        {
            filling = true;
            var b = model.Board;
            var bank = Catalog.Shared.banks[model.Bank];
            BoardName.Text = b.Title;
            BoardInfo.Text = b.color + ", " + b.size;
            if (shownBoard != b.id)
            {
                Fill(Banks, b.banks.Select(i => (i, Catalog.Shared.banks[i].name)), model.Bank);
                if (shownBoard != null) Select(cards[shownBoard], false);
                Select(cards[b.id], true);
                shownBoard = b.id;
                if (photos.TryGetValue(b.id, out var p)) Photo.Background = Brush(p);
            }
            Banks.Visibility = b.banks.Length > 1 ? Visibility.Visible : Visibility.Collapsed;
            OneBank.Visibility = b.banks.Length > 1 ? Visibility.Collapsed : Visibility.Visible;
            OneBank.Text = bank.name;
            Volume.Value = model.Volume;
            Enable.IsChecked = model.Enabled;
            BackgroundMore.Visibility = model.Ambience == "" ? Visibility.Collapsed : Visibility.Visible;
            BackgroundVolume.Value = model.AmbienceVolume;
            OnlyTyping.IsChecked = model.AmbienceTyping;
            Releases.IsChecked = model.Releases;
            Login.IsChecked = model.LaunchAtLogin;
            Listen.Content = model.Text(model.Demo ? "stop" : "play");
            var language = model.Text("name") + "|" + model.Language;
            if (shownLanguage != language)
            {
                shownLanguage = language;
                VolumeLabel.Text = model.Text("volume");
                Enable.Content = model.Text("enable");
                BackgroundLabel.Text = model.Text("background");
                OnlyTyping.Content = model.Text("onlyTyping");
                Releases.Content = model.Text("releases");
                Login.Content = model.Text("login");
                LanguageLabel.Text = model.Text("language");
                Search.PlaceholderText = Named(Search, "search");
                NoResults.Text = model.Text("noResults");
                AutomationProperties.SetName(Volume, model.Text("volume"));
                AutomationProperties.SetName(Background_, model.Text("background"));
                AutomationProperties.SetName(BackgroundVolume, model.Text("background") + ", " + model.Text("volume"));
                AutomationProperties.SetName(Languages, model.Text("language"));
                Fill(Background_, new[] { ("", model.Text("none")) }.Concat(Catalog.Loops.Select(a => (a.id, model.Text(a.id)))), model.Ambience);
                Fill(Languages, new[] { ("", model.Text("system")) }.Concat(L10n.Languages.Select(l => (l, L10n.Text("name", l)))), model.Language);
            }
            filling = false;
        }

        private string Named(DependencyObject box, string key)
        {
            AutomationProperties.SetName(box, model.Text(key));
            return model.Text(key);
        }

        private Button Card(Board b)
        {
            var picture = pictures[b.id] = new Border { CornerRadius = new CornerRadius(6), Height = 90 };
            picture.SizeChanged += (s, e) => { if (e.WidthChanged) picture.Height = Math.Round(e.NewSize.Width * 148 / 280); };
            var name = new TextBlock { Text = b.Title, FontWeight = FontWeights.SemiBold, TextTrimming = TextTrimming.CharacterEllipsis, Margin = new Thickness(0, 8, 0, 2) };
            var info = new TextBlock { Text = Catalog.Shared.BankNames(b), FontSize = 12, TextTrimming = TextTrimming.CharacterEllipsis };
            info.SetResourceReference(TextBlock.ForegroundProperty, "TextFillColorSecondaryBrush");
            var stack = new StackPanel();
            stack.Children.Add(picture);
            stack.Children.Add(name);
            stack.Children.Add(info);
            var card = new Button
            {
                Content = stack, Margin = new Thickness(7), Padding = new Thickness(9), BorderThickness = new Thickness(2),
                HorizontalAlignment = HorizontalAlignment.Stretch, HorizontalContentAlignment = HorizontalAlignment.Stretch, ToolTip = b.Title,
            };
            AutomationProperties.SetName(card, b.Title);
            card.Click += (s, e) => model.Select(b);
            Select(card, false);
            return card;
        }

        private static void Select(Button card, bool on)
        {
            if (on) card.SetResourceReference(BorderBrushProperty, "SystemAccentColorPrimaryBrush");
            else card.BorderBrush = Brushes.Transparent;
        }

        private void Columns() => Cards.Columns = Math.Max(1, (int)((Scroller.ActualWidth - 26) / 194));

        private void Filter()
        {
            var q = Search.Text.Trim();
            // Rebuilt instead of hidden: a UniformGrid keeps a gap for hidden cards.
            Cards.Children.Clear();
            foreach (var b in Catalog.Shared.boards)
            {
                var texts = new[] { b.Title, b.color, b.size }.Concat(b.banks.SelectMany(i => new[] { Catalog.Shared.banks[i].name, Catalog.Shared.banks[i].type }));
                if (texts.Any(t => t.IndexOf(q, StringComparison.CurrentCultureIgnoreCase) >= 0)) Cards.Children.Add(cards[b.id]);
            }
            NoResults.Visibility = Cards.Children.Count == 0 ? Visibility.Visible : Visibility.Collapsed;
        }

        public int Shown => Cards.Children.Count;

        /// The thin edge of the source picture is cropped off.
        private static ImageBrush Brush(BitmapSource p)
        {
            var brush = new ImageBrush(p) { Viewbox = new Rect(0.015, 0.015, 0.97, 0.97), Stretch = Stretch.UniformToFill };
            RenderOptions.SetBitmapScalingMode(brush, BitmapScalingMode.HighQuality);
            brush.Freeze();
            return brush;
        }

        private async Task LoadPictures()
        {
            foreach (var b in Catalog.Shared.boards)
            {
                var p = await Task.Run(() =>
                {
                    var i = new BitmapImage();
                    i.BeginInit();
                    i.CacheOption = BitmapCacheOption.OnLoad;
                    i.UriSource = new Uri(Catalog.Preview(b.id));
                    i.EndInit();
                    i.Freeze();
                    return i;
                });
                photos[b.id] = p;
                pictures[b.id].Background = Brush(p);
                if (model.Board == b) Photo.Background = Brush(p);
            }
        }
    }
}

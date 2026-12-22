using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Web.Script.Serialization;

namespace Keytone
{
    public class Board
    {
        public string id, brand, name, color, size;
        public string[] banks;
        public string Title => brand + " " + name;
    }

    public class Bank
    {
        public string name, type, color, credit, source;
        public float gain;
    }

    /// A background loop: `seconds` long, starting `start` seconds into its file.
    public class Ambience
    {
        public string id;
        public double start, seconds;
    }

    public class Catalog
    {
        public List<Board> boards;
        public Dictionary<string, Bank> banks;

        public static readonly string Folder = Path.Combine(AppDomain.CurrentDomain.BaseDirectory, "Resources");
        public static readonly Catalog Shared = Read<Catalog>("catalog.json");
        public static readonly List<Ambience> Loops = Read<List<Ambience>>("ambience/index.json");
        public static string Preview(string id) => Path.Combine(Folder, "previews", id + ".jpg");
        public string BankNames(Board b) => string.Join(", ", b.banks.Select(i => banks[i].name));

        public static T Read<T>(string file) =>
            new JavaScriptSerializer { MaxJsonLength = int.MaxValue }.Deserialize<T>(File.ReadAllText(Path.Combine(Folder, file)));
    }

    /// Interface text from Resources/strings.json, shared with the Mac app.
    public static class L10n
    {
        public static readonly Dictionary<string, Dictionary<string, string>> Table =
            Catalog.Read<Dictionary<string, Dictionary<string, string>>>("strings.json");
        public static readonly string[] Languages = Table.Keys.ToArray();
        public static readonly string System = Match(CultureInfo.CurrentUICulture.Name);

        public static string Match(string culture)
        {
            var two = culture.Split('-')[0];
            return Languages.FirstOrDefault(l => l == culture) ?? Languages.FirstOrDefault(l => l.Split('-')[0] == two) ?? "en";
        }

        public static string Text(string key, string language) =>
            Table.TryGetValue(language, out var t) && t.TryGetValue(key, out var s) ? s
            : Table["en"].TryGetValue(key, out s) ? s : key;
    }
}

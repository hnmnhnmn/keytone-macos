import Foundation

/// Interface text from Resources/strings.json. To add a language, add it there and here.
enum L10n {
    enum Key: String, CaseIterable {
        case name, accessTitle, accessBody, accessUpdate, grant, openSettings, relaunch, volume, releases,
             login, choose, quit, play, stop, enable, search, noResults, language, system,
             background, none, onlyTyping,
             rain, storm, ocean, fire, night, train, vinyl, beat, keys, guitar, pad
    }

    static let languages = ["en", "vi", "zh-Hans", "ja", "ko", "es", "fr", "de", "pt-BR", "ru", "hi"]
    static let system = Bundle.preferredLocalizations(from: languages, forPreferences: Locale.preferredLanguages).first ?? "en"
    static let table: [String: [String: String]] = {
        let data = try! Data(contentsOf: Catalog.resources.appendingPathComponent("strings.json"))
        return try! JSONDecoder().decode([String: [String: String]].self, from: data)
    }()

    static func text(_ key: Key, _ language: String) -> String {
        table[language]?[key.rawValue] ?? table["en"]?[key.rawValue] ?? key.rawValue
    }
}

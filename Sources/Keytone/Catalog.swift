import AppKit

struct Board: Codable, Identifiable, Hashable {
    let id, brand, name, color, size: String
    let banks: [String]
    var title: String { "\(brand) \(name)" }
}

struct Bank: Codable {
    let name, type, color, credit, source: String
    let gain: Float
}

/// A background loop: `seconds` long, starting `start` seconds into its file. Made by scripts/ambience.py.
struct Ambience: Codable, Identifiable {
    let id: String
    let start, seconds: Double

    static let all: [Ambience] = {
        let data = try! Data(contentsOf: Catalog.resources.appendingPathComponent("ambience/index.json"))
        return try! JSONDecoder().decode([Ambience].self, from: data)
    }()
}

struct Catalog: Codable {
    let boards: [Board]
    let banks: [String: Bank]

    static let resources = Bundle.main.resourceURL!
    static let shared: Catalog = {
        let data = try! Data(contentsOf: resources.appendingPathComponent("catalog.json"))
        return try! JSONDecoder().decode(Catalog.self, from: data)
    }()

    private static let images = NSCache<NSString, NSImage>()
    static func preview(_ id: String) -> NSImage {
        if let hit = images.object(forKey: id as NSString) { return hit }
        let image = NSImage(contentsOf: resources.appendingPathComponent("previews/\(id).webp")) ?? NSImage()
        images.setObject(image, forKey: id as NSString)
        return image
    }
}

import Foundation

/// Starting levels for every scene, in one place.
public enum DefaultConfig {
    /// Half of the old 0.8, about 6 dB quieter. The balance between layers is unchanged.
    public static let masterVolume = 0.4
}

public struct Layer: Codable, Hashable, Identifiable, Sendable {
    public var soundID: String
    public var volume: Double
    public var enabled: Bool
    public var muted: Bool
    public var id: String { soundID }

    public init(soundID: String, volume: Double = 0.5, enabled: Bool = true, muted: Bool = false) {
        self.soundID = soundID
        self.volume = volume
        self.enabled = enabled
        self.muted = muted
    }

    /// The gain the engine should use for this layer.
    public var effectiveVolume: Double { muted ? 0 : min(max(volume, 0), 1) }
}

/// A playable soundscape: what the player, templates and saved presets all share.
public struct Mix: Codable, Hashable, Sendable {
    public var name: String
    public var visualID: String
    public var masterVolume: Double
    public var layers: [Layer]

    public init(name: String, visualID: String, masterVolume: Double = DefaultConfig.masterVolume, layers: [Layer] = []) {
        self.name = name
        self.visualID = visualID
        self.masterVolume = masterVolume
        self.layers = layers
    }
}

public struct Template: Codable, Hashable, Identifiable, Sendable {
    public let id: String
    public let name: String
    public let category: String
    public let summary: String
    public let visualID: String
    public let layers: [Layer]

    public var mix: Mix { Mix(name: name, visualID: visualID, layers: layers) }
}

public struct SoundInfo: Identifiable, Hashable, Sendable {
    public let id: String
    public let name: String
    public let symbol: String
}

public struct SceneInfo: Identifiable, Hashable, Sendable {
    public let id: String
    public let name: String
    public let category: String
}

public enum Catalog {
    public static let sounds: [SoundInfo] = [
        ("rain", "Rain", "cloud.rain"), ("lightRain", "Light Rain", "cloud.drizzle"),
        ("thunder", "Thunder", "cloud.bolt"), ("wind", "Wind", "wind"), ("breeze", "Breeze", "leaf.arrow.circlepath"),
        ("waves", "Waves", "water.waves"), ("stream", "Stream", "drop"), ("leaves", "Leaves", "leaf"),
        ("birds", "Birds", "bird"), ("seagulls", "Seagulls", "bird.fill"), ("crickets", "Crickets", "ant"),
        ("fireplace", "Fireplace", "flame"), ("roomTone", "Room Ambience", "house"), ("cafe", "Cafe", "cup.and.saucer"),
        ("train", "Train", "tram"), ("cabin", "Cabin Hum", "airplane.departure"),
        ("brownNoise", "Brown Noise", "waveform"), ("drone", "Ambient Drone", "waveform.path"),
        ("synthPad", "Ambient Synth", "pianokeys"),
    ].map { SoundInfo(id: $0.0, name: $0.1, symbol: $0.2) }

    public static let scenes: [SceneInfo] = [
        ("mountains", "Mountain Night", "Mountains"), ("forest", "Forest Morning", "Forests"),
        ("meadow", "Summer Dusk", "Forests"), ("ocean", "Open Ocean", "Oceans"),
        ("rainWindow", "Rain at Night", "Rain"), ("nightSky", "Starfield", "Night Skies"),
        ("cabin", "Fireside Cabin", "Cozy Interiors"), ("library", "Rainy Library", "Cozy Interiors"),
        ("cafe", "Brick Cafe", "Cozy Interiors"), ("train", "Window Seat", "Cozy Interiors"),
        ("abstract", "Aurora Drift", "Abstract"),
        ("sakuraBloom", "Sakura Canopy", "Sakura"), ("sakuraPark", "Blossom Riverbank", "Sakura"),
        ("sakuraKyoto", "Spring Mountain", "Sakura"), ("sakuraNight", "Night Blossom", "Sakura"),
        ("sakuraPrint", "Lantern Hanami", "Sakura"),
    ].map { SceneInfo(id: $0.0, name: $0.1, category: $0.2) }

    /// Where bundled files live: Contents/Resources in the packaged app, the module bundle in `swift run` and tests.
    /// `Bundle.module` stops the app if its bundle is missing, as it is in the packaged app, so never use it as a
    /// fallback for a single file.
    static let resources: Bundle =
        Bundle.main.url(forResource: "templates", withExtension: "json") != nil ? .main : .module

    /// The photograph behind a scene.
    public static func sceneURL(_ id: String) -> URL? {
        resources.url(forResource: id, withExtension: "jpg", subdirectory: "Scenes")
    }

    public static func sound(_ id: String) -> SoundInfo? { sounds.first { $0.id == id } }

    public static let templates: [Template] = {
        guard let url = resources.url(forResource: "templates", withExtension: "json"), let data = try? Data(contentsOf: url),
              let templates = try? JSONDecoder().decode([Template].self, from: data)
        else { return [] }
        return templates
    }()

    /// Templates in which every word of `query` appears in the name, category, summary or sounds.
    public static func search(_ query: String, category: String? = nil) -> [Template] {
        let words = query.split(whereSeparator: \.isWhitespace)
        return templates.filter { template in
            guard category == nil || template.category == category else { return false }
            let text = ([template.name, template.category, template.summary]
                + template.layers.compactMap { sound($0.soundID)?.name }).joined(separator: " ")
            return words.allSatisfy { text.localizedStandardContains($0) }
        }
    }
}

public enum TemplateOrder: String, CaseIterable, Sendable {
    case featured = "Featured", favorites = "Favorites First", name = "Name"

    public func sort(_ templates: [Template], favorites: Set<String>) -> [Template] {
        switch self {
        case .featured: templates
        case .favorites: templates.filter { favorites.contains($0.id) } + templates.filter { !favorites.contains($0.id) }
        case .name: templates.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        }
    }
}

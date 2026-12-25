import Foundation

/// A mix saved as a small JSON file, so people can swap mixes. It never contains audio or pictures.
public struct MixFile: Codable, Sendable {
    public static let fileExtension = "atmosphere"
    private static let currentVersion = 1
    private static let sizeLimit = 1_000_000

    public enum Problem: LocalizedError {
        case unreadable, newer, empty

        public var errorDescription: String? {
            switch self {
            case .unreadable: "This is not an Atmosphere mix."
            case .newer: "This mix was made with a newer version of Atmosphere."
            case .empty: "This mix has no sounds that Atmosphere can play."
            }
        }
    }

    var version = MixFile.currentVersion
    var mix: Mix

    /// Keeps only what another Mac can use: imported audio stays behind.
    public init(sharing mix: Mix) throws {
        self.mix = Self.portable(mix)
        guard !self.mix.layers.isEmpty else { throw Problem.empty }
    }

    /// Reads a file that may come from anyone, so every value is checked.
    public init(contentsOf url: URL) throws {
        let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
        guard size <= Self.sizeLimit else { throw Problem.unreadable }
        try self.init(data: Data(contentsOf: url))
    }

    init(data: Data) throws {
        struct Header: Decodable { var version: Int }
        guard let header = try? JSONDecoder().decode(Header.self, from: data) else { throw Problem.unreadable }
        guard header.version <= Self.currentVersion else { throw Problem.newer }
        guard let file = try? JSONDecoder().decode(MixFile.self, from: data) else { throw Problem.unreadable }
        try self.init(sharing: file.mix)
    }

    public func data() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(self)
    }

    private static func portable(_ mix: Mix) -> Mix {
        var out = mix
        out.name = String(mix.name.components(separatedBy: .controlCharacters).joined().prefix(80))
        out.masterVolume = DefaultConfig.masterVolume
        if !Catalog.scenes.contains(where: { $0.id == mix.visualID }) { out.visualID = "abstract" }
        var seen: Set<String> = []
        out.layers = mix.layers.filter { Catalog.sound($0.soundID) != nil && seen.insert($0.soundID).inserted }.map {
            var layer = $0
            layer.volume = min(max($0.volume, 0), 1)
            return layer
        }
        return out
    }
}

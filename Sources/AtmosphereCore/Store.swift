import Foundation
import SwiftData

@Model
public final class PresetRecord {
    @Attribute(.unique) public var id: UUID
    public var name: String
    public var createdAt: Date
    public var mixData: Data

    public init(name: String, mix: Mix) {
        id = UUID()
        self.name = name
        createdAt = .now
        mixData = (try? JSONEncoder().encode(mix)) ?? Data()
    }

    public var mix: Mix? {
        get {
            var mix = try? JSONDecoder().decode(Mix.self, from: mixData)
            mix?.name = name
            return mix
        }
        set { if let newValue, let data = try? JSONEncoder().encode(newValue) { mixData = data } }
    }
}

@Model
public final class FavoriteRecord {
    @Attribute(.unique) public var templateID: String
    public init(templateID: String) { self.templateID = templateID }
}

/// A reference to a user's audio file. The file itself is never copied.
@Model
public final class ImportedSound {
    @Attribute(.unique) public var id: String
    public var name: String
    public var bookmark: Data

    public init(name: String, bookmark: Data) {
        id = "import-\(UUID().uuidString)"
        self.name = name
        self.bookmark = bookmark
    }

    /// The file's current location, or nil if it has been deleted or is unreachable.
    public var url: URL? {
        var stale = false
        guard let url = try? URL(resolvingBookmarkData: bookmark, bookmarkDataIsStale: &stale),
              FileManager.default.isReadableFile(atPath: url.path),
              !url.pathComponents.contains(".Trash")
        else { return nil }
        return url
    }
}

public enum Store {
    public static var directory: URL {
        URL.applicationSupportDirectory.appending(path: "Atmosphere", directoryHint: .isDirectory)
    }

    public static func container(inMemory: Bool = false) throws -> ModelContainer {
        let schema = Schema([PresetRecord.self, FavoriteRecord.self, ImportedSound.self])
        let configuration: ModelConfiguration
        if inMemory {
            configuration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        } else {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            configuration = ModelConfiguration(schema: schema, url: directory.appending(path: "Atmosphere.store"))
        }
        return try ModelContainer(for: schema, configurations: [configuration])
    }
}

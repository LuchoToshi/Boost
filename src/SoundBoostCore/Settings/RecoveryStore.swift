import Foundation

/// The volumes as they were before Sound Boost changed them, per device UID.
public struct OriginalState: Codable, Equatable, Sendable {
    public var volumes: [String: Double]
    public var savedAt: Date

    public init(volumes: [String: Double] = [:], savedAt: Date = Date()) {
        self.volumes = volumes
        self.savedAt = savedAt
    }
}

/// Keeps `OriginalState` on disk for as long as anything is changed.
///
/// If the file is there at launch, the last run did not quit cleanly. The boost
/// itself is gone by then (macOS removes the tap with the process); the volumes
/// are put back before anything else happens.
public protocol RecoveryStoring: AnyObject {
    func load() -> OriginalState?
    func save(_ state: OriginalState)
    func clear()
}

public final class RecoveryStore: RecoveryStoring {
    public let url: URL

    public init(url: URL = RecoveryStore.defaultURL) {
        self.url = url
    }

    public static var defaultURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        return base.appendingPathComponent("SoundBoost/original-state.json")
    }

    public func load() -> OriginalState? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(OriginalState.self, from: data)
    }

    public func save(_ state: OriginalState) {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try encoder.encode(state).write(to: url, options: .atomic)
        } catch {
            // No file means no crash recovery; a normal quit still restores from memory.
            NSLog("SoundBoost: could not write recovery file at %@: %@", url.path, "\(error)")
        }
    }

    public func clear() {
        try? FileManager.default.removeItem(at: url)
    }
}

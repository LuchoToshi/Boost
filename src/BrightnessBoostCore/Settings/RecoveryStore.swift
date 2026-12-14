import Foundation

/// The display settings as they were before Brightness Boost changed anything.
public struct OriginalState: Codable, Equatable, Sendable {
    public var brightness: Double
    public var autoBrightness: Bool?
    public var trueTone: Bool?
    public var nightShift: Bool?
    public var savedAt: Date

    public init(brightness: Double, autoBrightness: Bool?, trueTone: Bool?, nightShift: Bool?, savedAt: Date = Date()) {
        self.brightness = brightness
        self.autoBrightness = autoBrightness
        self.trueTone = trueTone
        self.nightShift = nightShift
        self.savedAt = savedAt
    }
}

/// Keeps `OriginalState` on disk for as long as the display is modified.
///
/// The file exists only while something is changed. If the app finds it at
/// launch, the previous run did not exit cleanly, and the saved settings are
/// restored before anything else happens.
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
        return base.appendingPathComponent("BrightnessBoost/original-state.json")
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
            try FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try encoder.encode(state).write(to: url, options: .atomic)
        } catch {
            // Without the file there is no crash recovery; the in-memory copy still
            // restores on a normal quit. Log and carry on.
            NSLog("BrightnessBoost: could not write recovery file at %@: %@", url.path, "\(error)")
        }
    }

    public func clear() {
        try? FileManager.default.removeItem(at: url)
    }
}

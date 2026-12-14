import CoreAudio
import Foundation

public struct OutputDevice: Equatable, Hashable, Sendable {
    public enum Kind: String, Sendable {
        case builtInSpeakers, headphones, bluetooth, airPlay, other
    }

    public var id: AudioObjectID
    public var uid: String
    public var name: String
    public var kind: Kind
    public var sampleRate: Double?
    /// Output latency the device reports, in frames (device plus safety offset).
    public var latencyFrames: UInt32?

    public init(id: AudioObjectID, uid: String, name: String, kind: Kind, sampleRate: Double? = nil, latencyFrames: UInt32? = nil) {
        self.id = id; self.uid = uid; self.name = name; self.kind = kind
        self.sampleRate = sampleRate; self.latencyFrames = latencyFrames
    }

    public var kindDescription: String {
        switch kind {
        case .builtInSpeakers: return "Built-in speakers"
        case .headphones: return "Wired headphones"
        case .bluetooth: return "Bluetooth"
        case .airPlay: return "AirPlay"
        case .other: return "Other output"
        }
    }

    /// Headphones put the sound right at the ear; the app says so next to the boost.
    public var isWornOnHead: Bool { kind == .headphones || kind == .bluetooth }
}

import Foundation
import IOKit

/// Static facts about this Mac, read once.
public struct HardwareInfo: Equatable, Sendable {
    /// "MacBook Air (13-inch, M5)". Falls back to the identifier.
    public let productName: String
    /// "Mac17,3"
    public let modelIdentifier: String
    /// "Apple M5"
    public let chip: String
    /// "27.2.1"
    public let osVersion: String

    public static let current = HardwareInfo()

    private init() {
        modelIdentifier = Self.sysctl("hw.model") ?? "unknown"
        chip = Self.sysctl("machdep.cpu.brand_string") ?? "unknown"
        let version = ProcessInfo.processInfo.operatingSystemVersion
        osVersion = "\(version.majorVersion).\(version.minorVersion).\(version.patchVersion)"
        productName = Self.deviceTreeString(path: "IODeviceTree:/product", key: "product-name") ?? modelIdentifier
    }

    private static func sysctl(_ name: String) -> String? {
        var size = 0
        guard sysctlbyname(name, nil, &size, nil, 0) == 0, size > 0 else { return nil }
        var buffer = [CChar](repeating: 0, count: size)
        guard sysctlbyname(name, &buffer, &size, nil, 0) == 0 else { return nil }
        return String(cString: buffer)
    }

    private static func deviceTreeString(path: String, key: String) -> String? {
        let entry = IORegistryEntryFromPath(kIOMainPortDefault, path)
        guard entry != 0 else { return nil }
        defer { IOObjectRelease(entry) }
        guard let data = IORegistryEntryCreateCFProperty(entry, key as CFString, kCFAllocatorDefault, 0)?
            .takeRetainedValue() as? Data else { return nil }
        let text = String(decoding: data.prefix { $0 != 0 }, as: UTF8.self)
        return text.isEmpty ? nil : text
    }
}

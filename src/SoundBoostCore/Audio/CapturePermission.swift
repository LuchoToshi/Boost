import Foundation

/// "System Audio Recording" access, which a process tap needs.
///
/// macOS has no public call to ask for it up front: the first tap would just
/// receive silence while the original sound stays muted. So this uses the
/// private TCC framework, the same calls the open-source sample project
/// (AudioCap) relies on. If the symbols are gone the app assumes no access and
/// says so, instead of silencing the Mac.
enum CapturePermission {
    private typealias Request = @convention(c) (CFString, CFDictionary?, @escaping @convention(block) (Bool) -> Void) -> Void
    private static let service = "kTCCServiceAudioCapture" as CFString
    private static let handle = dlopen("/System/Library/PrivateFrameworks/TCC.framework/Versions/A/TCC", RTLD_NOW)

    /// Shows the macOS prompt the first time; later calls answer at once with the stored choice.
    /// `done` runs on the main queue.
    static func request(_ done: @escaping (Bool) -> Void) {
        guard let handle, let symbol = dlsym(handle, "TCCAccessRequest") else {
            DispatchQueue.main.async { done(false) }
            return
        }
        let request = unsafeBitCast(symbol, to: Request.self)
        request(service, nil) { granted in
            DispatchQueue.main.async { done(granted) }
        }
    }
}

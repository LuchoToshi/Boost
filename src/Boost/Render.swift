import AppKit
import BrightnessBoostCore
import SoundBoostCore
import SwiftUI

/// `--render <dir>`: PNGs of the popover for the docs, since `screencapture`
/// does not work from Claude Code sessions here. Changes nothing on screen.
/// The "louder" images run the real sound boost for a few seconds; no sound plays.
enum Render {
    static func run(to directory: String) -> Int32 {
        if DisplayDiagnostics.otherInstanceIsRunning() {
            FileHandle.standardError.write(Data("Boost is running. Quit it first.\n".utf8))
            return 1
        }
        NSApplication.shared.setActivationPolicy(.accessory)
        let folder = URL(fileURLWithPath: directory, isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

        let temp = FileManager.default.temporaryDirectory
        let displayStore = BrightnessBoostCore.RecoveryStore(url: temp.appendingPathComponent("boost-render-display-\(getpid()).json"))
        let soundStore = SoundBoostCore.RecoveryStore(url: temp.appendingPathComponent("boost-render-sound-\(getpid()).json"))
        let display = DisplayModel(store: displayStore)
        let sound = SoundModel(store: soundStore)
        defer {
            display.shutdown()
            sound.shutdown()
        }
        let suite = "boost.render"
        guard let defaults = UserDefaults(suiteName: suite) else { return 1 }
        defer { defaults.removePersistentDomain(forName: suite) }

        var failed = false
        func shoot(_ name: String, tab: PopoverView.Tab, expanded: Bool, appearances: [(NSAppearance.Name, String)]) {
            defaults.set(tab.rawValue, forKey: "tab")
            defaults.set(expanded, forKey: "showsSystemInfo")
            for (appearance, label) in appearances {
                let content = PopoverView(display: display, sound: sound, login: LoginItem(), quit: {})
                    .defaultAppStorage(defaults)
                    .background(Color(nsColor: .windowBackgroundColor))
                let view = NSHostingView(rootView: content)
                let window = NSWindow(contentRect: NSRect(origin: .zero, size: view.fittingSize),
                                      styleMask: [.borderless], backing: .buffered, defer: false)
                window.appearance = NSAppearance(named: appearance)
                view.appearance = NSAppearance(named: appearance)
                window.contentView = view
                view.layoutSubtreeIfNeeded()
                RunLoop.main.run(until: Date().addingTimeInterval(0.4))
                guard let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { failed = true; continue }
                NSAppearance(named: appearance)?.performAsCurrentDrawingAppearance {
                    view.cacheDisplay(in: view.bounds, to: bitmap)
                }
                let url = folder.appendingPathComponent("\(name)-\(label).png")
                if (try? bitmap.representation(using: .png, properties: [:])?.write(to: url)) == nil { failed = true }
                print(url.path)
            }
        }
        let both: [(NSAppearance.Name, String)] = [(.aqua, "light"), (.darkAqua, "dark")]
        shoot("display", tab: .display, expanded: false, appearances: both)
        shoot("display-info", tab: .display, expanded: true, appearances: [(.aqua, "light")])
        shoot("sound", tab: .sound, expanded: false, appearances: both)

        sound.apply(.louder)
        let end = Date().addingTimeInterval(120)
        while sound.state.access == .asking, Date() < end { RunLoop.main.run(until: Date().addingTimeInterval(0.1)) }
        sound.popoverDidOpen()
        RunLoop.main.run(until: Date().addingTimeInterval(1.5))
        shoot("sound-louder", tab: .sound, expanded: false, appearances: both)
        shoot("sound-louder-info", tab: .sound, expanded: true, appearances: [(.aqua, "light")])
        return failed ? 1 : 0
    }
}

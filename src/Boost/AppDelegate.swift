import AppKit
import Combine
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate, NSPopoverDelegate {
    private var statusItem: NSStatusItem?
    private let popover = NSPopover()
    private var display: DisplayModel?
    private var sound: SoundModel?
    private var signalSources: [DispatchSourceSignal] = []
    private var observers: [NSObjectProtocol] = []
    private var iconUpdates: AnyCancellable?
    private var pendingReassert: DispatchWorkItem?

    func applicationDidFinishLaunching(_ notification: Notification) {
        // A second copy would read the first one's recovery files as a crash.
        if DisplayDiagnostics.otherInstanceIsRunning() {
            NSApp.terminate(nil)
            return
        }
        // Each model restores what a crashed run left behind, before anything else.
        let display = DisplayModel()
        let sound = SoundModel()
        self.display = display
        self.sound = sound

        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.button?.target = self
        item.button?.action = #selector(togglePopover)
        item.button?.toolTip = "Boost"
        statusItem = item
        iconUpdates = display.$state.map { $0.boost > 0 || $0.visibility > 0 }
            .combineLatest(sound.$state.map { $0.boostActive || $0.isModified })
            .removeDuplicates { $0 == $1 }
            .sink { [weak self] in self?.updateIcon(display: $0, sound: $1) }

        let host = NSHostingController(rootView: PopoverView(display: display, sound: sound, login: LoginItem(),
                                                             quit: { NSApp.terminate(nil) }))
        host.sizingOptions = [.preferredContentSize]
        popover.contentViewController = host
        popover.behavior = .transient
        popover.delegate = self

        observeSystemEvents()
        installSignalHandlers()
        if UserDefaults.standard.volatileDomain(forName: UserDefaults.argumentDomain)["OpenPopoverAtLaunch"] != nil {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in self?.togglePopover() }
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        shutdown()
    }

    private func shutdown() {
        display?.shutdown()
        sound?.shutdown()
    }

    // MARK: Status item

    /// Outline bolt when nothing is changed. Otherwise a filled sun, a filled
    /// speaker, or both side by side, for what is boosted right now.
    private func updateIcon(display: Bool, sound: Bool) {
        let names = (display ? ["sun.max.fill"] : []) + (sound ? ["speaker.wave.3.fill"] : [])
        let label = names.isEmpty ? "Boost" : "Boost, active: " + [display ? "display" : nil, sound ? "sound" : nil]
            .compactMap { $0 }.joined(separator: " and ")
        statusItem?.button?.image = Self.icon(names.isEmpty ? ["bolt"] : names, label: label)
    }

    private static func icon(_ names: [String], label: String) -> NSImage? {
        let configuration = NSImage.SymbolConfiguration(pointSize: 14, weight: .regular)
        let images = names.compactMap {
            NSImage(systemSymbolName: $0, accessibilityDescription: nil)?.withSymbolConfiguration(configuration)
        }
        guard images.count > 1 else {
            let image = images.first
            image?.isTemplate = true
            image?.accessibilityDescription = label
            return image
        }
        let gap: CGFloat = 3
        let size = NSSize(width: images.map(\.size.width).reduce(0, +) + gap * CGFloat(images.count - 1),
                          height: images.map(\.size.height).max() ?? 16)
        let combined = NSImage(size: size, flipped: false) { _ in
            var x: CGFloat = 0
            for image in images {
                image.draw(in: NSRect(x: x, y: (size.height - image.size.height) / 2,
                                      width: image.size.width, height: image.size.height))
                x += image.size.width + gap
            }
            return true
        }
        combined.isTemplate = true
        combined.accessibilityDescription = label
        return combined
    }

    @objc private func togglePopover() {
        guard let button = statusItem?.button else { return }
        if popover.isShown {
            popover.performClose(nil)
        } else {
            display?.popoverDidOpen()
            sound?.popoverDidOpen()
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            // Without this a transient popover of an accessory app does not close on an outside click.
            NSApp.activate(ignoringOtherApps: true)
            popover.contentViewController?.view.window?.makeKey()
        }
    }

    func popoverDidClose(_ notification: Notification) {
        display?.popoverDidClose()
        sound?.popoverDidClose()
    }

    // MARK: System events

    private func observeSystemEvents() {
        let workspace = NSWorkspace.shared.notificationCenter
        let center = NotificationCenter.default

        // On wake macOS resets the backlight and may reset the gamma table, and the
        // audio hardware restarts under the tap. Put both back.
        for name in [NSWorkspace.didWakeNotification, NSWorkspace.screensDidWakeNotification] {
            observers.append(workspace.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                appLog.notice("event: \(note.name.rawValue, privacy: .public)")
                self?.display?.reassert()
                self?.scheduleReassert()
            })
        }
        observers.append(workspace.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) {
            [weak self] _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { self?.sound?.didWake() }
        })
        observers.append(center.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in
            self?.scheduleReassert()
        })
        for name in [NSWorkspace.willSleepNotification, NSWorkspace.screensDidSleepNotification] {
            observers.append(workspace.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                self?.display?.displayWillSleep()
            })
        }
        observers.append(center.addObserver(
            forName: ProcessInfo.thermalStateDidChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            self?.display?.thermalStateChanged()
        })
        // Shutdown, restart and logout: put everything back before the session ends.
        observers.append(workspace.addObserver(forName: NSWorkspace.willPowerOffNotification, object: nil, queue: .main) {
            [weak self] _ in
            self?.shutdown()
        })
    }

    /// Waits a second so the display has settled, and folds bursts into one call.
    private func scheduleReassert() {
        pendingReassert?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.display?.reassert() }
        pendingReassert = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1, execute: work)
    }

    /// `kill`, Ctrl-C and a closing terminal restore everything too.
    /// SIGKILL and crashes are covered by the recovery files at next launch.
    private func installSignalHandlers() {
        for number in [SIGTERM, SIGINT, SIGHUP] {
            signal(number, SIG_IGN)
            let source = DispatchSource.makeSignalSource(signal: number, queue: .main)
            source.setEventHandler { [weak self] in
                self?.shutdown()
                exit(0)
            }
            source.resume()
            signalSources.append(source)
        }
    }
}

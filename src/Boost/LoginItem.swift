import ServiceManagement
import SwiftUI

/// Launch at login, for the whole app.
final class LoginItem: ObservableObject {
    @Published private(set) var enabled = false
    @Published private(set) var note: String?

    init() { refresh() }

    func set(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            NSLog("Boost: launch at login failed: %@", "\(error)")
        }
        refresh()
        if enabled != on, note == nil { note = "macOS refused. Move the app to Applications and try again." }
    }

    func refresh() {
        let status = SMAppService.mainApp.status
        enabled = status == .enabled
        note = status == .requiresApproval ? "Allow it in System Settings, General, Login Items." : nil
    }
}

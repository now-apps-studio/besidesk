import Foundation
import ServiceManagement

/// Starts the app when the user logs in. The system keeps the setting (System Settings > General > Login Items).
enum LoginItem {
    static var isOn: Bool { SMAppService.mainApp.status == .enabled }

    static func toggle() throws {
        if isOn { return try SMAppService.mainApp.unregister() }
        // switched off in System Settings: only the user can allow it again, there
        if SMAppService.mainApp.status == .requiresApproval { return SMAppService.openSystemSettingsLoginItems() }
        try SMAppService.mainApp.register()
    }
}

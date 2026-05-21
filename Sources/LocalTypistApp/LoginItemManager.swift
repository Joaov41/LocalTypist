import Foundation
import ServiceManagement

@MainActor
final class LoginItemManager: ObservableObject {
    @Published private(set) var isEnabled: Bool = false
    @Published private(set) var statusDescription: String = "Unknown"

    init() {
        refresh()
    }

    func refresh() {
        switch SMAppService.mainApp.status {
        case .enabled:
            isEnabled = true
            statusDescription = "Enabled"
        case .notRegistered:
            isEnabled = false
            statusDescription = "Off"
        case .requiresApproval:
            isEnabled = false
            statusDescription = "Requires approval in System Settings"
        case .notFound:
            isEnabled = false
            statusDescription = "Unavailable for this build"
        @unknown default:
            isEnabled = false
            statusDescription = "Unknown"
        }
    }

    func setEnabled(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            statusDescription = error.localizedDescription
        }
        refresh()
    }
}

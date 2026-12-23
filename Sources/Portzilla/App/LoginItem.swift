import Observation
import ServiceManagement

/// Whether macOS opens Portzilla at login. macOS holds the setting, so this always reads it back.
@MainActor
@Observable
final class LoginItem {
    private(set) var isOn = false
    private(set) var needsApproval = false
    private(set) var problem: String?

    func refresh() {
        let status = SMAppService.mainApp.status
        isOn = status == .enabled || status == .requiresApproval
        needsApproval = status == .requiresApproval
    }

    func set(_ on: Bool) {
        problem = nil
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            problem = error.localizedDescription
        }
        refresh()
        if needsApproval { problem = nil }
    }

    func openSystemSettings() { SMAppService.openSystemSettingsLoginItems() }
}

import Foundation
import Observation

@MainActor
@Observable
final class AppSettings {
    enum MenuBarCount: String, CaseIterable {
        case projects, all, off

        var title: String {
            switch self {
            case .projects: "Projects"
            case .all: "All ports"
            case .off: "Off"
            }
        }
    }

    var menuBarCount: MenuBarCount {
        didSet { defaults.set(menuBarCount.rawValue, forKey: "menuBarCount") }
    }
    var asksBeforeStopping: Bool {
        didSet { defaults.set(asksBeforeStopping, forKey: "asksBeforeStopping") }
    }

    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        menuBarCount = defaults.string(forKey: "menuBarCount").flatMap(MenuBarCount.init) ?? .projects
        asksBeforeStopping = defaults.object(forKey: "asksBeforeStopping") as? Bool ?? true
    }
}

import Foundation

/// A place of the main window that can live in a window of its own.
enum DetachedPlace: String, CaseIterable, Hashable {
    case home
    case focus

    var title: String {
        switch self {
        case .home: "Home"
        case .focus: SidebarNav.allInOneTitle
        }
    }

    var systemImage: String {
        switch self {
        case .home: "house"
        case .focus: SidebarNav.allInOneImage
        }
    }

    var openTitle: String { "Open \(title) in Its Own Window" }
    var bringBackTitle: String { "Bring \(title) Back" }
    var moveTitle: String { "Move \(title) to the Next Display" }
    var placeholderText: String { "\(title) is in its own window" }
}

/// Which places are out of the main window. Each is drawn once: in its own
/// window while it is here, in the main window otherwise.
@MainActor
final class DetachedPlaces: ObservableObject {
    static let shared = DetachedPlaces(
        defaults: DemoMode.isActive || NSClassFromString("XCTestCase") != nil ? nil : .standard)
    static let key = "detachedPlaces"

    @Published private(set) var detached: Set<DetachedPlace>
    private let defaults: UserDefaults?

    init(defaults: UserDefaults?) {
        self.defaults = defaults
        detached = Self.decode(defaults?.stringArray(forKey: Self.key) ?? [])
    }

    static func decode(_ stored: [String]) -> Set<DetachedPlace> {
        Set(stored.compactMap(DetachedPlace.init(rawValue:)))
    }

    func isDetached(_ place: DetachedPlace) -> Bool {
        detached.contains(place)
    }

    func detach(_ place: DetachedPlace) {
        guard detached.insert(place).inserted else { return }
        save()
    }

    func attach(_ place: DetachedPlace) {
        guard detached.remove(place) != nil else { return }
        save()
    }

    private func save() {
        defaults?.set(detached.map(\.rawValue).sorted(), forKey: Self.key)
    }
}

import SwiftUI
import AppKit
import DevmachineCore

/// What stands for a place on the rail: a symbol, a site's own icon, or a
/// tile with the initials of an app that has neither.
enum RailIcon: Equatable {
    case symbol(String)
    case image(NSImage)
    case initials(String)
}

extension AppPlaces {
    /// The symbol somebody picked wins. A web app that picked none shows its
    /// site's favicon once one is at hand. Anything else is the tile.
    @MainActor
    static func icon(for app: AppEntry, favicons: AppFaviconStore) -> RailIcon {
        if !app.icon.isEmpty, NSImage(systemSymbolName: app.icon, accessibilityDescription: nil) != nil {
            return .symbol(app.icon)
        }
        if app.icon.isEmpty, case let .web(url, _) = app.screen, let image = favicons.image(for: url) {
            return .image(image)
        }
        return .initials(AppInitials.of(app.title))
    }
}

/// A rail icon at the size the rail draws its symbols.
struct RailIconView: View {
    let icon: RailIcon
    let selected: Bool
    @Environment(\.dmMetrics) private var m

    var body: some View {
        switch icon {
        case let .symbol(name):
            Image(systemName: name)
                .font(.dm(15, weight: .regular))
        case let .image(image):
            Image(nsImage: image)
                .resizable()
                .interpolation(.high)
                .frame(width: m.pt(18), height: m.pt(18))
                .clipShape(RoundedRectangle(cornerRadius: m.pt(4), style: .continuous))
                .opacity(selected ? 1 : 0.85)
        case let .initials(text):
            Text(verbatim: text)
                .font(.dm(9.5, weight: .bold))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .frame(width: m.pt(20), height: m.pt(18))
                .background(Color.dmSelection, in: RoundedRectangle(cornerRadius: m.pt(5), style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: m.pt(5), style: .continuous).strokeBorder(Color.dmStroke, lineWidth: 1)
                }
        }
    }
}

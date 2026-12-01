import SwiftUI

/// What the main window draws where a detached place was, so the place is
/// alive in one window only.
struct DetachedPlaceholder: View {
    let place: DetachedPlace
    @Environment(\.dmMetrics) private var m

    var body: some View {
        VStack(spacing: m.space.lg) {
            Image(systemName: "macwindow.on.rectangle")
                .font(.dm(34))
                .foregroundStyle(Color.dmMuted)
            Text(verbatim: place.placeholderText)
                .font(.dm(17, weight: .semibold))
                .foregroundStyle(Color.dmInk)
            HStack(spacing: m.space.md) {
                DMButton("Show Window", variant: .outline) { DetachedWindows.shared.show(place) }
                DMButton(place.bringBackTitle) { DetachedWindows.shared.bringBack(place) }
            }
        }
        .padding(m.space.xxl)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

import SwiftUI
import DevmachineCore

/// A quiet uppercase tag naming what a thing is (a link's kind, a DNS record
/// type). Every kind looks the same: the word says the kind, colour does not.
/// A badge that means a status (PUBLISHED, PENDING) is a `DMPill` instead.
struct DMKindLabel: View {
    /// The text and the fill under it, for the contrast test.
    static let text = ThemeColorToken.muted
    static let fill = ThemeColorToken.skeleton

    let text: String
    @Environment(\.dmMetrics) private var m

    var body: some View {
        Text(text)
            .font(.dm(9, weight: .semibold))
            .foregroundStyle(Color.dm(Self.text))
            .lineLimit(1)
            .padding(.horizontal, m.space.sm)
            .padding(.vertical, m.space.xxs)
            .background(Color.dm(Self.fill), in: Capsule())
    }
}

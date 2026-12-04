import SwiftUI
import DevmachineCore

/// Memory by user as bars, the longest being whoever holds the most. Drawn on
/// floating panels, by the Stats page and by each machine of its overview.
struct StatsUserBars: View {
    let users: [UserRAM]
    @Environment(\.dmMetrics) private var m

    var body: some View {
        let most = max(users.map(\.rssBytes).max() ?? 1, 1)
        VStack(alignment: .leading, spacing: m.space.xs) {
            ForEach(users, id: \.user) { user in
                HStack(spacing: m.space.md) {
                    Text(verbatim: user.user)
                        .font(.dm(12))
                        .foregroundStyle(Color.dmRowText)
                        .lineLimit(1)
                        .frame(width: m.pt(120), alignment: .leading)
                    GeometryReader { proxy in
                        Capsule()
                            .fill(Color.dmInk.opacity(0.06))
                            .overlay(alignment: .leading) {
                                Capsule()
                                    .fill(LinearGradient(
                                        colors: [Color.dmInfo, Color.dmLink], startPoint: .leading, endPoint: .trailing))
                                    .frame(width: proxy.size.width * CGFloat(user.rssBytes) / CGFloat(most))
                            }
                    }
                    .frame(height: m.pt(6))
                    Text(verbatim: String(format: "%.1f GB", Double(user.rssBytes) / 1_073_741_824))
                        .font(.dm(12, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(Color.dmMuted)
                        .frame(width: m.pt(64), alignment: .trailing)
                }
                .frame(height: m.pt(24))
                .accessibilityElement(children: .combine)
            }
        }
    }
}

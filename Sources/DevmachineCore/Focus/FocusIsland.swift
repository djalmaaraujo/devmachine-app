import CoreGraphics

/// Where the island sits on a screen, in AppKit's bottom-left coordinates.
/// A screen with a notch gets a black band the notch's height with a wing on
/// each side of it; any other screen gets a pill hung under its top edge.
public enum FocusIsland {
    public static let wing: CGFloat = 52
    public static let pill = CGSize(width: 320, height: 38)
    public static let pillTopGap: CGFloat = 6

    public static func frame(screen: CGRect, notch: CGSize?) -> CGRect {
        let size = notch.map { CGSize(width: $0.width + 2 * wing, height: $0.height) } ?? pill
        let gap = notch == nil ? pillTopGap : 0
        return CGRect(
            x: (screen.midX - size.width / 2).rounded(), y: screen.maxY - gap - size.height,
            width: size.width, height: size.height)
    }

    /// The notch is what the two free areas beside it leave of the width.
    public static func notch(screenWidth: CGFloat, topInset: CGFloat, left: CGFloat?, right: CGFloat?) -> CGSize? {
        guard topInset > 0, let left, let right, screenWidth - left - right > 0 else { return nil }
        return CGSize(width: screenWidth - left - right, height: topInset)
    }

    public static func title(sessions: [String]) -> String {
        guard let first = sessions.first else { return "" }
        return sessions.count == 1 ? first : "\(first) +\(sessions.count - 1)"
    }
}

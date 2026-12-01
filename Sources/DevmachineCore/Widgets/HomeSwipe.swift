import CoreGraphics

/// A sideways swipe over Home: which way the pages go, if it was one.
public enum HomeSwipe {
    public static let dragDistance: CGFloat = 60
    public static let scrollDistance: CGFloat = 80

    /// +1 for the next page (a swipe to the left), -1 for the previous one;
    /// nil when the move was short or more up and down than sideways.
    public static func step(dx: CGFloat, dy: CGFloat, least: CGFloat = dragDistance) -> Int? {
        guard abs(dx) >= least, abs(dx) > abs(dy) * 1.5 else { return nil }
        return dx < 0 ? 1 : -1
    }
}

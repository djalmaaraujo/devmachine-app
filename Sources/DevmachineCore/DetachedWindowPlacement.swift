import CoreGraphics

/// Where a window that left the main window goes. Displays are their
/// visible frames, in screen coordinates.
public enum DetachedWindowPlacement {
    public static let fallback = CGSize(width: 960, height: 640)
    static let leastOnScreen = CGSize(width: 120, height: 80)

    public static func first(displays: [CGRect], main: CGRect?) -> CGRect {
        if let other = displays.first(where: { $0 != main }), displays.count > 1 { return other }
        guard let only = displays.first else { return CGRect(origin: .zero, size: fallback) }
        let size = CGSize(width: min(fallback.width, only.width), height: min(fallback.height, only.height))
        return CGRect(
            x: only.midX - size.width / 2, y: only.midY - size.height / 2, width: size.width, height: size.height)
    }

    public static func next(displays: [CGRect], window: CGRect) -> CGRect? {
        guard displays.count > 1 else { return nil }
        let current = displays.indices.max { area(displays[$0], window) < area(displays[$1], window) } ?? 0
        return displays[(current + 1) % displays.count]
    }

    /// The window's frame in the text AppKit saves for a window: its first
    /// four numbers. The display's frame that follows is left unread.
    public static func saved(_ text: String?) -> CGRect? {
        let numbers = (text ?? "").split(separator: " ").prefix(4).compactMap { Double($0) }
        guard numbers.count == 4, numbers[2] > 0, numbers[3] > 0 else { return nil }
        return CGRect(x: numbers[0], y: numbers[1], width: numbers[2], height: numbers[3])
    }

    public static func restored(_ saved: CGRect?, displays: [CGRect]) -> CGRect? {
        guard let saved else { return nil }
        let shows = displays.contains {
            let shown = $0.intersection(saved)
            return !shown.isNull && shown.width >= leastOnScreen.width && shown.height >= leastOnScreen.height
        }
        return shows ? saved : nil
    }

    private static func area(_ display: CGRect, _ window: CGRect) -> CGFloat {
        let shown = display.intersection(window)
        return shown.isNull ? 0 : shown.width * shown.height
    }
}

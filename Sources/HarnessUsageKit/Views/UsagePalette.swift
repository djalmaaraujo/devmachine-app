import SwiftUI
import Observation

/// The colours the usage views are drawn with. The kit depends on nothing
/// of the app, so the app hands them over (`HarnessUsageColors.apply`) each
/// time its theme changes; the defaults are the kit's own dark look.
public struct HarnessUsageColors: Equatable, Sendable {
    public var background: Color
    public var cardBackground: Color
    public var track: Color
    public var accent: Color
    public var primaryText: Color
    public var secondaryText: Color
    public var skeleton: Color
    public var shimmer: Color
    public var mask: Color

    public init(
        background: Color, cardBackground: Color, track: Color, accent: Color, primaryText: Color,
        secondaryText: Color, skeleton: Color, shimmer: Color, mask: Color
    ) {
        self.background = background
        self.cardBackground = cardBackground
        self.track = track
        self.accent = accent
        self.primaryText = primaryText
        self.secondaryText = secondaryText
        self.skeleton = skeleton
        self.shimmer = shimmer
        self.mask = mask
    }

    public static let standard = HarnessUsageColors(
        background: Color(red: 0x14 / 255.0, green: 0x19 / 255.0, blue: 0x1F / 255.0),
        cardBackground: Color(red: 0.16, green: 0.16, blue: 0.17),
        track: Color(red: 0.26, green: 0.26, blue: 0.28),
        accent: Color(red: 0.30, green: 0.75, blue: 0.42),
        primaryText: Color.white,
        secondaryText: Color(red: 0.65, green: 0.65, blue: 0.68),
        skeleton: Color.white.opacity(0.07),
        shimmer: Color.white.opacity(0.06),
        mask: Color.black)

    /// Replaces the colours every usage view reads. A view on screen is
    /// drawn again with them.
    public static func apply(_ colors: HarnessUsageColors) {
        UsagePaletteStore.shared.set(colors)
    }
}

/// Holds the colours behind an `ObservationRegistrar`, so a body that read
/// one is redrawn when they change.
final class UsagePaletteStore: Observable, @unchecked Sendable {
    static let shared = UsagePaletteStore()

    private let registrar = ObservationRegistrar()
    private let lock = NSLock()
    private var stored = HarnessUsageColors.standard

    var colors: HarnessUsageColors {
        registrar.access(self, keyPath: \.colors)
        lock.lock()
        defer { lock.unlock() }
        return stored
    }

    func set(_ colors: HarnessUsageColors) {
        guard colors != self.colors else { return }
        registrar.withMutation(of: self, keyPath: \.colors) {
            lock.lock()
            stored = colors
            lock.unlock()
        }
    }
}

enum UsagePalette {
    static var background: Color { UsagePaletteStore.shared.colors.background }
    static var cardBackground: Color { UsagePaletteStore.shared.colors.cardBackground }
    static var track: Color { UsagePaletteStore.shared.colors.track }
    static var accent: Color { UsagePaletteStore.shared.colors.accent }
    static var primaryText: Color { UsagePaletteStore.shared.colors.primaryText }
    static var secondaryText: Color { UsagePaletteStore.shared.colors.secondaryText }
    static var skeleton: Color { UsagePaletteStore.shared.colors.skeleton }
    static var shimmer: Color { UsagePaletteStore.shared.colors.shimmer }
    static var mask: Color { UsagePaletteStore.shared.colors.mask }
}

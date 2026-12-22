import DevmachineCore
import PainelKit
import SwiftUI

/// What PainelKit draws with, taken from the theme being drawn, so a
/// PainelKit chart inside a widget wears the app's colours in every theme,
/// light or dark. PainelKit's own words are English here, as the app is.
enum PainelBridge {
    /// The body text size PainelKit measures everything from, at 100%.
    static let unit: CGFloat = 12

    /// A size PainelKit takes in units, from points at 100%.
    static func size(_ points: Double) -> CGFloat { CGFloat(points) / unit }

    static func theme(_ theme: DMTheme) -> PainelTheme {
        func color(_ token: ThemeColorToken) -> Color { Color(theme.color(token)) }
        let accent = color(.accent)
        let muted = color(.muted)
        let colors = PainelTheme.Colors(
            background: color(.content), card: color(.surface), border: color(.divider),
            text: color(.text), strong: color(.ink), muted: muted, faint: muted.opacity(0.7),
            track: color(.divider), grid: color(.divider), highlight: color(.hover), dim: color(.active),
            onAccent: color(.onAccent),
            ok: color(.success), info: color(.info), warn: color(.warning), crit: color(.danger),
            accent: accent,
            palette: [accent, color(.info), color(.special), color(.caution), muted, color(.text)])
        return PainelTheme(name: theme.id, colors: colors, cardShadow: theme.appearance == .light)
    }

    static let locale = Locale(identifier: "en_US_POSIX")

    /// A gauge's scale coloured by its thresholds: fine up to `warn`, a
    /// warning up to `crit`, bad above. None when the gauge has no threshold,
    /// so the arc fills up to the value instead.
    static func zones(_ view: WidgetView, scale: ClosedRange<Double>) -> [(range: ClosedRange<Double>, level: WidgetLevel)] {
        func clamp(_ value: Double) -> Double { Swift.min(scale.upperBound, Swift.max(scale.lowerBound, value)) }
        guard view.warn != nil || view.crit != nil else { return [] }
        var zones: [(range: ClosedRange<Double>, level: WidgetLevel)] = []
        var start = scale.lowerBound
        for (edge, level) in [(view.warn, WidgetLevel.ok), (view.crit, WidgetLevel.warn)] {
            guard let edge else { continue }
            let end = clamp(edge)
            if end > start { zones.append((start...end, level)) }
            start = Swift.max(start, end)
        }
        let last: WidgetLevel = view.crit != nil ? .bad : .warn
        if scale.upperBound > start { zones.append((start...scale.upperBound, last)) }
        return zones
    }

    /// A widget's level as PainelKit's status: a level that judges nothing
    /// has no status colour.
    static func status(_ level: WidgetLevel) -> PainelStatus {
        switch level {
        case .ok: return .ok
        case .warn: return .warn
        case .bad: return .crit
        case .neutral: return .unknown
        }
    }
}

extension View {
    /// Hands PainelKit the theme being drawn, the text size, English words and
    /// POSIX numbers (CLAUDE.md, "Numbers shown to the user").
    func painelHosted(_ m: DMMetrics) -> some View {
        modifier(PainelHost(metrics: m))
    }
}

private struct PainelHost: ViewModifier {
    let metrics: DMMetrics

    func body(content: Content) -> some View {
        _ = metrics.themeRevision
        return content
            .painelTheme(PainelBridge.theme(ThemeRuntime.shared.current))
            .painelUnit(metrics.pt(PainelBridge.unit))
            .painelStrings(.english)
            .painelLocale(PainelBridge.locale)
    }
}

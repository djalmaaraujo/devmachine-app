import SwiftUI

extension View {
    /// A filled shape with a hairline edge: the look of every card, field and
    /// floating bar in the app.
    func dmSurface<Fill: ShapeStyle, S: Shape>(
        _ fill: Fill, in shape: S, stroke: Color = .dmStroke, lineWidth: CGFloat = 0.5
    ) -> some View {
        background(fill, in: shape)
            .overlay(shape.stroke(stroke, lineWidth: lineWidth))
    }

    /// `radius` is in points at 100% (`DMRadius`) and grows with the text size.
    func dmSurface<Fill: ShapeStyle>(
        _ fill: Fill, radius: CGFloat, style: RoundedCornerStyle = .circular,
        stroke: Color = .dmStroke, lineWidth: CGFloat = 0.5
    ) -> some View {
        modifier(DMRoundedSurface(
            fill: fill, radius: radius, style: style, stroke: stroke, lineWidth: lineWidth))
    }

    /// Frosted glass over the wallpaper: palettes, cards, toasts.
    /// The material takes the theme's `glass` tint over it, so a card reads
    /// as one of the theme's surfaces on any photo.
    ///
    /// On floating panels the glass is lighter: less of the tint, an edge
    /// that catches light at two corners and, when `lifted`, a soft shadow.
    func dmGlass<S: InsettableShape>(in shape: S, stroke: Color = .dmStroke, lifted: Bool = false) -> some View {
        modifier(DMGlass(shape: shape, stroke: stroke, lifted: lifted))
    }

    func dmGlass(
        radius: CGFloat, style: RoundedCornerStyle = .circular, stroke: Color = .dmStroke
    ) -> some View {
        modifier(DMRoundedGlass(radius: radius, style: style, stroke: stroke))
    }
}

private struct DMRoundedSurface<Fill: ShapeStyle>: ViewModifier {
    let fill: Fill
    let radius: CGFloat
    let style: RoundedCornerStyle
    let stroke: Color
    let lineWidth: CGFloat
    @Environment(\.dmMetrics) private var m

    func body(content: Content) -> some View {
        content.dmSurface(
            fill, in: RoundedRectangle(cornerRadius: m.pt(radius), style: style),
            stroke: stroke, lineWidth: lineWidth)
    }
}

private struct DMRoundedGlass: ViewModifier {
    let radius: CGFloat
    let style: RoundedCornerStyle
    let stroke: Color
    @Environment(\.dmMetrics) private var m

    func body(content: Content) -> some View {
        content.dmGlass(
            in: RoundedRectangle(cornerRadius: m.pt(radius), style: style), stroke: stroke,
            lifted: radius >= DMRadius.card)
    }
}

private struct DMGlass<S: InsettableShape>: ViewModifier {
    let shape: S
    let stroke: Color
    let lifted: Bool
    @Environment(\.floatingPanels) private var floats
    @Environment(\.dmMetrics) private var m

    /// What the edge is lit with: paper on a light theme, ink on a dark one.
    private var rim: Color { ThemeRuntime.shared.isLight ? Color.dmContentBg : Color.dmInk }

    func body(content: Content) -> some View {
        if floats {
            content
                .background(Color.dmGlassTint.opacity(0.55), in: shape)
                .background(.ultraThinMaterial, in: shape)
                .overlay(
                    shape.strokeBorder(
                        LinearGradient(
                            stops: [
                                .init(color: rim.opacity(0.42), location: 0),
                                .init(color: rim.opacity(0.10), location: 0.35),
                                .init(color: rim.opacity(0.06), location: 0.65),
                                .init(color: rim.opacity(0.24), location: 1)
                            ],
                            startPoint: .topLeading, endPoint: .bottomTrailing),
                        lineWidth: 1)
                    .allowsHitTesting(false))
                .shadow(color: Color.dmShade.opacity(lifted ? 0.22 : 0), radius: m.pt(16), y: m.pt(7))
        } else {
            content
                .background(Color.dmGlassTint, in: shape)
                .dmSurface(.ultraThinMaterial, in: shape, stroke: stroke)
        }
    }
}

/// One key of a shortcut, e.g. ⌘ or K.
struct DMKeyCap: View {
    let key: String
    @Environment(\.dmMetrics) private var m

    var body: some View {
        Text(verbatim: key)
            .font(.dm(11, weight: .medium, design: .monospaced))
            .foregroundStyle(Color.dmRowText)
            .padding(.horizontal, m.pt(7))
            .padding(.vertical, m.pt(3))
            .dmSurface(Color.dmSelection, radius: DMRadius.keyCap)
    }
}

/// A capsule that picks one value out of a few, e.g. a wallpaper theme.
struct DMChip: View {
    let title: String
    let selected: Bool
    let action: () -> Void
    @Environment(\.dmMetrics) private var m

    var body: some View {
        Text(verbatim: title)
            .font(.dm(11, weight: .medium))
            .foregroundStyle(selected ? Color.dmInk : Color.dmInk.opacity(0.7))
            .padding(.horizontal, m.row.horizontal)
            .padding(.vertical, m.pt(5))
            .dmSurface(
                selected ? Color.dmInk.opacity(0.18) : Color.dmInk.opacity(0.07),
                in: Capsule(),
                stroke: selected ? Color.dmAccent : Color.dmStroke,
                lineWidth: selected ? 1 : 0.5)
            .contentShape(Capsule())
            .onTapGesture(perform: action)
    }
}

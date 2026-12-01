import AppKit
import DevmachineCore
import SwiftUI

enum ControlSymbol {
    /// A name SF Symbols does not have would draw nothing, so the view's own
    /// icon is drawn instead.
    static func name(_ wanted: String?, fallback: String) -> String {
        guard let wanted, NSImage(systemSymbolName: wanted, accessibilityDescription: nil) != nil else { return fallback }
        return wanted
    }
}

/// A control view's body: the whole card is the control, so it has no
/// title row of its own.
struct ControlWidgetView: View {
    let title: String
    let source: ResolvedSource
    let state: SourceWidgetState
    let size: CGSize
    let onRun: () -> Void
    @State private var now = Date()

    var body: some View {
        ControlTile(
            icon: ControlSymbol.name(source.view.icon, fallback: ControlViews.defaultIcon(source.view.kind)),
            label: source.view.label ?? title, caption: TileCaption.firstLine(of: state.output),
            hint: source.view.hold ? HoldToConfirm.hint : nil,
            status: TileStatus.of(isRunning: state.isRunning, error: state.error, lastSuccess: state.lastSuccess, now: now),
            size: size, hold: source.view.hold, onRetry: onRun, action: onRun)
            .task(id: state.lastSuccess) {
                now = Date()
                try? await Task.sleep(for: .seconds(TileStatus.successShownFor))
                now = Date()
            }
    }
}

/// One large control: an icon and its words, pressed anywhere. Its last
/// run shows in the top corner; a failure there opens the error. With
/// `hold` it fires only after being held, and fills as the hold goes on.
struct ControlTile: View {
    let icon: String
    let label: String
    var caption: String?
    /// Shown when no caption is, at every size: how to use the tile.
    var hint: String?
    let status: TileStatus
    let size: CGSize
    var hold = false
    var onRetry: (() -> Void)?
    let action: () -> Void
    @State private var showsError = false
    @State private var holdProgress: Double = 0
    @Environment(\.dmMetrics) private var m

    private var layout: ControlTileLayout {
        ControlTileLayout.of(width: size.width / m.pt(1), height: size.height / m.pt(1))
    }

    private var touchTarget: CGFloat { m.pt(ControlTileLayout.touchTarget) }

    var body: some View {
        control
            .overlay(alignment: .topTrailing) { badge }
            .frame(width: size.width, height: size.height)
            .dmGlass(radius: DMRadius.card)
            .accessibilityElement(children: .combine)
            .accessibilityLabel(Text(verbatim: [label, status.accessibilityText].compactMap { $0 }.joined(separator: ", ")))
    }

    @ViewBuilder
    private var control: some View {
        if hold {
            face
                .background(alignment: .leading) {
                    Rectangle()
                        .fill(Color.dmActive)
                        .scaleEffect(x: holdProgress, y: 1, anchor: .leading)
                        .allowsHitTesting(false)
                }
                .clipShape(RoundedRectangle(cornerRadius: m.radius.card))
                .onLongPressGesture(minimumDuration: HoldToConfirm.duration, maximumDistance: touchTarget) {
                    holdProgress = 0
                    action()
                } onPressingChanged: { pressing in
                    withAnimation(pressing ? .linear(duration: HoldToConfirm.duration) : .easeOut(duration: 0.15)) {
                        holdProgress = pressing ? 1 : 0
                    }
                }
                .allowsHitTesting(status != .running)
                .opacity(status == .running ? 0.6 : 1)
                .accessibilityAddTraits(.isButton)
                .accessibilityHint(Text(verbatim: "Hold for a second to run"))
                .accessibilityAction(.default, action)
        } else {
            Button(action: action) { face }
                .buttonStyle(ControlTilePressStyle())
                .disabled(status == .running)
        }
    }

    @ViewBuilder
    private var face: some View {
        Group {
            switch layout.arrangement {
            case .row:
                HStack(spacing: m.space.md) {
                    glyph
                    words(alignment: .leading)
                    Spacer(minLength: status == .idle ? 0 : m.pt(DMIconSize.lg))
                }
            case .stacked:
                VStack(spacing: m.space.md) {
                    glyph
                    words(alignment: .center)
                }
            }
        }
        .padding(m.space.lg)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle())
    }

    private var glyph: some View {
        Image(systemName: icon)
            .font(.dm(layout.iconSize, weight: .medium))
            .foregroundStyle(Color.dmRowText)
            .accessibilityHidden(true)
    }

    private func words(alignment: HorizontalAlignment) -> some View {
        VStack(alignment: alignment, spacing: m.space.xxs) {
            Text(verbatim: label)
                .font(.dm(layout.labelSize, weight: .semibold))
                .foregroundStyle(Color.dmRowText)
                .lineLimit(2)
                .minimumScaleFactor(0.7)
                .multilineTextAlignment(alignment == .center ? .center : .leading)
            if let line = layout.showsCaption ? caption ?? hint : hint {
                Text(verbatim: line)
                    .font(.dm(11))
                    .foregroundStyle(Color.dmMuted)
                    .lineLimit(1)
            }
        }
    }

    @ViewBuilder
    private var badge: some View {
        switch status {
        case .idle:
            EmptyView()
        case .running:
            ProgressView()
                .controlSize(.small)
                .padding(m.space.md)
                .allowsHitTesting(false)
        case .succeeded:
            Image(systemName: "checkmark.circle.fill")
                .font(.dm(DMIconSize.md))
                .foregroundStyle(WidgetLevelColor.color(.ok))
                .padding(m.space.md)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        case let .failed(error):
            Button { showsError = true } label: {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.dm(DMIconSize.md))
                    .foregroundStyle(WidgetLevelColor.color(.bad))
                    .padding(m.space.md)
                    .frame(width: touchTarget, height: touchTarget, alignment: .topTrailing)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(verbatim: "Show why \(label) failed"))
            .popover(isPresented: $showsError, arrowEdge: .bottom) {
                DMErrorStateView(
                    state: SourceErrorPresentation.state(error),
                    retry: onRetry.map { retry in { showsError = false; retry() } }, startsExpanded: true)
                    .padding(m.space.lg)
                    .frame(width: m.card.errorState)
            }
        }
    }
}

/// The tile lights while it is pressed; a touch has no hover to show first.
private struct ControlTilePressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        ControlTilePressBody(configuration: configuration)
    }
}

private struct ControlTilePressBody: View {
    let configuration: ButtonStyleConfiguration
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.dmMetrics) private var m

    var body: some View {
        configuration.label
            .background(
                configuration.isPressed ? Color.dmActive : Color.clear, in: RoundedRectangle(cornerRadius: m.radius.card))
            .opacity(isEnabled ? 1 : 0.6)
    }
}

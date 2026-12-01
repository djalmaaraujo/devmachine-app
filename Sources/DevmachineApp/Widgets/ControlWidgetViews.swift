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
            status: TileStatus.of(isRunning: state.isRunning, error: state.error, lastSuccess: state.lastSuccess, now: now),
            size: size, onRetry: onRun, action: onRun)
            .task(id: state.lastSuccess) {
                now = Date()
                try? await Task.sleep(for: .seconds(TileStatus.successShownFor))
                now = Date()
            }
    }
}

/// One large control: an icon and its words, pressed anywhere. Its last
/// run shows in the top corner; a failure there opens the error.
struct ControlTile: View {
    let icon: String
    let label: String
    var caption: String?
    let status: TileStatus
    let size: CGSize
    var onRetry: (() -> Void)?
    let action: () -> Void
    @State private var showsError = false
    @Environment(\.dmMetrics) private var m

    private var layout: ControlTileLayout {
        ControlTileLayout.of(width: size.width / m.pt(1), height: size.height / m.pt(1))
    }

    private var touchTarget: CGFloat { m.pt(ControlTileLayout.touchTarget) }

    var body: some View {
        Button(action: action) { face }
            .buttonStyle(ControlTilePressStyle())
            .disabled(status == .running)
            .overlay(alignment: .topTrailing) { badge }
            .frame(width: size.width, height: size.height)
            .dmGlass(radius: DMRadius.card)
            .accessibilityElement(children: .combine)
            .accessibilityLabel(Text(verbatim: [label, status.accessibilityText].compactMap { $0 }.joined(separator: ", ")))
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
            if layout.showsCaption, let caption {
                Text(verbatim: caption)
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

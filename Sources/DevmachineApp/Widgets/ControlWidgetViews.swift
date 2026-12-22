import AppKit
import DevmachineCore
import PainelKit
import SwiftUI

extension AppModel {
    /// A launcher's press, from any board. An address goes to the default
    /// browser, and only a web one; a session is selected like a session
    /// widget's click; a workspace opens its sessions side by side.
    func openLauncher(_ target: LauncherTarget) {
        switch target {
        case let .url(url):
            if PreviewURLPolicy.isWeb(url) { NSWorkspace.shared.open(url) }
        case let .session(workspace, name):
            openWidgetSession(workspace.map(WidgetTarget.workspace) ?? .local, name)
        case let .workspace(name):
            guard let workspace = visibleWorkspaces.first(where: { $0.name == name }) else { return }
            openSessionGrid(workspace.alias)
        }
    }
}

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
    var onAction: (String) -> Void = { _ in }
    var onSetValue: (String, Double) -> Void = { _, _ in }
    var onLaunch: (LauncherTarget) -> Void = { _ in }
    @State private var now = Date()
    @Environment(\.dmMetrics) private var m

    var body: some View {
        switch source.view.kind {
        case ControlViews.launcher: launcher
        case ControlViews.select:
            SelectWidgetView(title: title, view: source.view, state: state, size: size, onRun: onRun, onChoose: onAction)
        case ControlViews.slider:
            SliderWidgetView(
                title: title, view: source.view, state: state, size: size, onRun: onRun,
                onSet: { onSetValue(SliderModel.set, $0) })
        case ControlViews.toggle: toggle
        case PainelViews.toggleTile: toggleTile
        // PainelKit's tile stacks its icon over two lines: a short frame, or
        // a button to hold, takes the usual tile.
        case PainelViews.actionTile where !source.view.hold && m.base(size.height) >= 110: actionTile
        case ControlViews.buttons:
            ButtonGridView(buttons: source.view.buttons, columns: source.view.columns, state: state, size: size, onAction: onAction)
        default: button
        }
    }

    private var icon: String {
        ControlSymbol.name(source.view.icon, fallback: ControlViews.defaultIcon(source.view.kind))
    }

    /// Unknown until the state command answers; a press then reads it again
    /// instead of guessing which way to switch.
    private var isOn: Bool? {
        state.output.flatMap { try? ToggleModel.isOn(output: $0, view: source.view) }
    }

    private var lastPress: Date? {
        state.actions.values.compactMap { press -> Date? in
            if case let .succeeded(date) = press { return date }
            return nil
        }.max()
    }

    /// Opens a page, a session or a workspace. Nothing runs, so it has no
    /// status to show.
    @ViewBuilder
    private var launcher: some View {
        if let target = source.view.launch {
            ControlTile(
                icon: ControlSymbol.name(source.view.icon, fallback: target.defaultIcon), label: source.view.label ?? title,
                caption: target.caption, status: .idle, size: size, action: { onLaunch(target) })
        }
    }

    private var toggle: some View {
        let isOn = isOn
        return ControlTile(
            icon: icon, label: source.view.label ?? title,
            caption: isOn.map { $0 ? "On" : "Off" } ?? "Unknown", status: ToggleModel.status(state, now: now),
            size: size, switchState: isOn.map { $0 ? .on : .off } ?? .unknown, onRetry: onRun,
            action: { if let isOn { onAction(ToggleModel.action(whenOn: isOn)) } else { onRun() } })
            .task(id: lastPress) {
                now = Date()
                try? await Task.sleep(for: .seconds(TileStatus.successShownFor))
                now = Date()
            }
    }

    /// PainelKit's tile: its state follows the run, and a press runs it.
    private var actionTile: some View {
        let status = TileStatus.of(isRunning: state.isRunning, error: state.error, lastSuccess: state.lastSuccess, now: now)
        let tile: PainelActionState = switch status {
        case .idle: .idle
        case .running: .running
        case .succeeded: .done
        case .failed: .failed
        }
        let subtitle: String? = if case let .failed(error) = status { error.title } else { TileCaption.firstLine(of: state.output) }
        return PainelActionTile(
            icon: ControlSymbol.name(source.view.icon, fallback: ControlViews.defaultIcon(ControlViews.button)),
            title: source.view.label ?? title, subtitle: subtitle, state: tile,
            perform: { onRun(); return true })
            .frame(width: size.width, height: size.height)
            .painelHosted(m)
            .task(id: state.lastSuccess) {
                now = Date()
                try? await Task.sleep(for: .seconds(TileStatus.successShownFor))
                now = Date()
            }
    }

    /// PainelKit's toggle tile; unknown until the state command answers, and
    /// a press then reads it again.
    private var toggleTile: some View {
        let isOn = isOn
        return PainelToggleTile(
            icon: ControlSymbol.name(source.view.icon, fallback: ControlViews.defaultIcon(ControlViews.toggle)),
            title: source.view.label ?? title, onText: "On", offText: isOn == nil ? "Unknown" : "Off",
            isOn: Binding(
                get: { isOn ?? false },
                set: { _ in if let isOn { onAction(ToggleModel.action(whenOn: isOn)) } else { onRun() } }))
            .frame(width: size.width, height: size.height)
            .painelHosted(m)
    }

    private var button: some View {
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

/// Several buttons in one card, each with its own icon, words and command.
/// One run is in flight per widget, so the others wait while one runs.
struct ButtonGridView: View {
    let buttons: [ViewAction]
    let columns: Int?
    let state: SourceWidgetState
    let size: CGSize
    let onAction: (String) -> Void
    @State private var now = Date()
    @Environment(\.dmMetrics) private var m

    private var lastPress: Date? {
        state.actions.values.compactMap { press -> Date? in
            if case let .succeeded(date) = press { return date }
            return nil
        }.max()
    }

    var body: some View {
        let inset = m.space.md
        let layout = ButtonGridLayout.plan(
            count: buttons.count, width: Double(size.width - 2 * inset), height: Double(size.height - 2 * inset),
            columns: columns, spacing: Double(m.pt(ButtonGridLayout.spacing)),
            minimum: Double(m.pt(ControlTileLayout.touchTarget)))
        Group {
            if layout.scrolls {
                ScrollView(.vertical) { grid(layout) }
            } else {
                grid(layout)
            }
        }
        .padding(inset)
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .dmGlass(radius: DMRadius.card)
        .task(id: lastPress) {
            now = Date()
            try? await Task.sleep(for: .seconds(TileStatus.successShownFor))
            now = Date()
        }
    }

    private func grid(_ layout: ButtonGridLayout) -> some View {
        let spacing = m.pt(ButtonGridLayout.spacing)
        let cell = CGSize(width: layout.cellWidth.rounded(.down), height: layout.cellHeight.rounded(.down))
        let busy = state.actions.values.contains(.running)
        return VStack(alignment: .leading, spacing: spacing) {
            ForEach(0..<layout.rows, id: \.self) { row in
                HStack(spacing: spacing) {
                    ForEach(buttons.dropFirst(row * layout.columns).prefix(layout.columns), id: \.key) { button in
                        let status = TileStatus.of(press: state.actions[button.key], now: now)
                        ControlTile(
                            icon: ControlSymbol.name(button.icon, fallback: ControlViews.defaultIcon(ControlViews.button)),
                            label: button.label ?? "", hint: button.hold ? HoldToConfirm.hint : nil, status: status,
                            size: cell, hold: button.hold, isCell: true, onRetry: { onAction(button.key) },
                            action: { onAction(button.key) })
                            .disabled(busy && status != .running)
                            .demoClickTarget("button:\(button.label ?? button.key)")
                    }
                }
            }
        }
    }
}

enum ControlSwitchState: Equatable {
    case on, off, unknown
}

/// The drawing of a switch; the whole tile is what is pressed.
struct ControlSwitch: View {
    let state: ControlSwitchState
    @Environment(\.dmMetrics) private var m

    var body: some View {
        // PainelKit's switch, drawn only: the tile around it takes the press.
        PainelSwitch(state: state == .unknown ? nil : state == .on, action: {})
            .painelUnit(m.pt(40) / 2.3)
            .painelTheme(PainelBridge.theme(ThemeRuntime.shared.current))
            .allowsHitTesting(false)
            .accessibilityHidden(true)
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
    /// Set for a toggle: the switch drawn beside or under the words.
    var switchState: ControlSwitchState?
    /// One of several in a card: a quiet fill instead of the card's glass.
    var isCell = false
    var onRetry: (() -> Void)?
    let action: () -> Void
    @State private var holdProgress: Double = 0
    @Environment(\.dmMetrics) private var m

    private var layout: ControlTileLayout {
        ControlTileLayout.of(width: m.base(size.width), height: m.base(size.height), inGrid: isCell)
    }

    private var touchTarget: CGFloat { m.pt(ControlTileLayout.touchTarget) }

    var body: some View {
        control
            .overlay(alignment: .topTrailing) { badge }
            .frame(width: size.width, height: size.height)
            .modifier(ControlTileChrome(isCell: isCell))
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
                .clipShape(RoundedRectangle(cornerRadius: isCell ? m.radius.tile : m.radius.card))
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
                .buttonStyle(ControlTilePressStyle(isCell: isCell))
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
                    Spacer(minLength: status == .idle || switchState != nil ? 0 : m.pt(DMIconSize.lg))
                    if let switchState { ControlSwitch(state: switchState) }
                }
            case .stacked:
                VStack(spacing: isCell ? m.space.xs : m.space.md) {
                    glyph
                    words(alignment: .center)
                    if let switchState { ControlSwitch(state: switchState) }
                }
            }
        }
        .padding(isCell ? m.space.sm : m.space.lg)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle())
    }

    private var glyph: some View {
        Image(systemName: icon)
            .font(.dm(layout.iconSize, weight: .medium))
            .foregroundStyle(switchState == nil || switchState == .on ? Color.dmRowText : Color.dmMuted)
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
            if let line = layout.showsCaption || switchState != nil ? caption ?? hint : hint {
                Text(verbatim: line)
                    .font(.dm(11))
                    .foregroundStyle(Color.dmMuted)
                    .lineLimit(1)
            }
        }
    }

    private var badge: some View {
        ControlStatusBadge(status: status, label: label, onRetry: onRetry)
    }
}

/// A control's last run, drawn in its top corner: a spinner, a check for a
/// moment, or a warning that stays. A press on the warning opens the error,
/// because a touch display has no pointer to hover with.
struct ControlStatusBadge: View {
    let status: TileStatus
    let label: String
    var onRetry: (() -> Void)?
    @State private var showsError = false
    @Environment(\.dmMetrics) private var m

    private var touchTarget: CGFloat { m.pt(ControlTileLayout.touchTarget) }

    var body: some View {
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
    var isCell = false

    func makeBody(configuration: Configuration) -> some View {
        ControlTilePressBody(configuration: configuration, isCell: isCell)
    }
}

private struct ControlTileChrome: ViewModifier {
    let isCell: Bool

    func body(content: Content) -> some View {
        if isCell {
            content.dmSurface(Color.dmHover, radius: DMRadius.tile)
        } else {
            content.dmGlass(radius: DMRadius.card)
        }
    }
}

private struct ControlTilePressBody: View {
    let configuration: ButtonStyleConfiguration
    let isCell: Bool
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.dmMetrics) private var m

    var body: some View {
        configuration.label
            .background(
                configuration.isPressed ? Color.dmActive : Color.clear,
                in: RoundedRectangle(cornerRadius: isCell ? m.radius.tile : m.radius.card))
            .opacity(isEnabled ? 1 : 0.6)
    }
}

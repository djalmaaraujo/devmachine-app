import SwiftUI
import DevmachineCore

enum SessionOpening {
    static func item(target: WidgetTarget, session: String, workspaces: [Workspace], localSessions: [LocalSession]) -> SidebarItem? {
        switch target {
        case let .workspace(name):
            guard let workspace = workspaces.first(where: { $0.name == name }) else { return nil }
            return .session(alias: workspace.alias, name: session)
        case .local:
            guard let local = localSessions.first(where: { $0.handle == session }) else { return nil }
            return .localSession(name: local.handle, path: local.path)
        case .machine:
            return nil
        }
    }
}

/// Matches `SourceWidgetCardMode`: a source that needs approval shows the
/// card even before the controller knows its id.
@MainActor
enum WidgetApprovalDisplay {
    static func state(_ sources: WidgetSourceController, _ id: String, _ source: ResolvedSource) -> ApprovalState {
        let state = sources.approvalState(id)
        return source.needsApproval && state == .notNeeded ? .waiting(hash: "") : state
    }
}

extension AppModel {
    /// A session widget's click, from any board: select that session.
    func openWidgetSession(_ target: WidgetTarget, _ session: String) {
        guard let item = SessionOpening.item(
            target: target, session: session, workspaces: visibleWorkspaces, localSessions: localSessions)
        else { return }
        switch item {
        case let .session(alias, name): clickSession(SessionRef(alias: alias, name: name))
        case .localSession: clickLocalSession(item)
        }
    }
}

enum SourceWidgetCardMode: Equatable {
    case approval
    case demo
    case content

    /// The controller answers `notNeeded` for an id it has not been given
    /// yet, so a source that needs approval shows the card until it has.
    ///
    /// `isSeeded` counts only in demo mode: a demo draws invented answers
    /// and runs nothing, so it has nothing to ask about. Anywhere else the
    /// approval decides, whatever `isSeeded` says.
    static func of(
        approval: ApprovalState, needsApproval: Bool, isDemo: Bool, viewKind: String, isSeeded: Bool = false
    ) -> SourceWidgetCardMode {
        if isDemo, isSeeded { return .content }
        guard approval.canRun, !(needsApproval && approval == .notNeeded) else { return .approval }
        return isDemo && viewKind != "web" && viewKind != ControlViews.launcher ? .demo : .content
    }
}

enum WidgetApprovalText {
    static func headline(kind: String, denied: Bool) -> String {
        denied ? "Paused: you denied this \(kind) widget" : "Allow this \(kind) widget to run?"
    }

    static func whereAndWhen(_ prompt: ApprovalPrompt) -> String {
        "Runs \(prompt.place), \(prompt.howOften)."
    }

    static func kind(_ source: WidgetSource) -> String {
        if case .packageProvider = source { return "package provider" }
        return source.kind
    }

    /// A control is named by what it is, not by the source under it.
    static func kind(_ source: ResolvedSource) -> String {
        let view = source.view.kind
        guard ControlViews.isControl(view) else { return kind(source.source) }
        return PainelViews.kind(view)?.title.lowercased() ?? view
    }

    static func thirdParty(url: String) -> String {
        url.isEmpty ? "From a third-party package." : "From a third-party package: \(url)"
    }

    static func warning(surface: String) -> String {
        "It was written into \(surface).yml, by you or an agent. Allow it only if you know what it does."
    }
}

/// An inline widget that runs something waits here until the owner says
/// so; the board file can be written by an agent, this card cannot.
struct WidgetApprovalCard: View {
    let kind: String
    let prompt: ApprovalPrompt
    let state: ApprovalState
    let surface: String
    let size: CGSize
    var hugs = false
    let onAllow: () -> Void
    let onDeny: () -> Void
    @Environment(\.dmMetrics) private var m

    private var denied: Bool {
        if case .denied = state { return true }
        return false
    }

    var body: some View {
        let what = prompt.what
        VStack(alignment: .leading, spacing: m.space.sm) {
            Label {
                Text(verbatim: WidgetApprovalText.headline(kind: kind, denied: denied))
                    .lineLimit(2)
            } icon: {
                Image(systemName: denied ? "pause.circle" : "hand.raised")
            }
            .font(.dm(12, weight: .semibold))
            .foregroundStyle(Color.dmInk)
            Text(verbatim: what)
                .font(.dm(11, design: .monospaced))
                .foregroundStyle(Color.dmInk.opacity(0.9))
                .lineLimit(max(4, what.split(separator: "\n").count))
                .truncationMode(.middle)
                .textSelection(.enabled)
                .help(Text(verbatim: what))
                .padding(m.space.sm)
                .frame(maxWidth: .infinity, alignment: .leading)
                .dmSurface(Color.dmBand, radius: DMRadius.row)
            if let danger = prompt.danger {
                Label {
                    Text(verbatim: danger)
                        .fixedSize(horizontal: false, vertical: true)
                } icon: {
                    Image(systemName: "exclamationmark.octagon.fill")
                }
                .font(.dm(11, weight: .semibold))
                .foregroundStyle(Color.dmDanger)
            }
            Text(verbatim: WidgetApprovalText.whereAndWhen(prompt))
                .font(.dm(11))
                .foregroundStyle(Color.dmMuted)
                .lineLimit(2)
            if let origin = prompt.thirdPartySource {
                Label {
                    Text(verbatim: WidgetApprovalText.thirdParty(url: origin))
                        .lineLimit(2)
                        .truncationMode(.middle)
                        .textSelection(.enabled)
                        .help(Text(verbatim: origin))
                } icon: {
                    Image(systemName: "shippingbox")
                }
                .font(.dm(10, weight: .semibold))
                .foregroundStyle(Color.dmInk.opacity(0.9))
            } else if !denied, WidgetDensity.of(width: m.room(size.width), height: hugs ? 0 : m.room(size.height)) == .full {
                Text(verbatim: WidgetApprovalText.warning(surface: surface))
                    .font(.dm(10))
                    .foregroundStyle(Color.dmMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            HStack(spacing: m.space.sm) {
                DMButton("Allow", variant: denied ? .outline : .primary, size: .small, action: onAllow)
                if !denied { DMButton("Deny", variant: .outline, size: .small, action: onDeny) }
                Spacer(minLength: m.size(DMHitSize.compact).width)
            }
            .layoutPriority(1)
        }
        .padding(m.space.lg)
        .frame(width: size.width, height: hugs ? nil : size.height, alignment: .topLeading)
        .dmGlass(radius: DMRadius.card)
    }
}

/// A source widget on the canvas: the approval card while it waits or is
/// denied, otherwise its view.
struct SourceWidgetCard: View {
    let id: String
    let title: String
    let source: ResolvedSource
    @ObservedObject var controller: WidgetSourceController
    let size: CGSize
    var hugs = false
    let onOpenSession: (WidgetTarget, String) -> Void
    var onLaunch: (LauncherTarget) -> Void = { _ in }

    var body: some View {
        let approval = controller.approvalState(id)
        switch SourceWidgetCardMode.of(
            approval: approval, needsApproval: source.needsApproval, isDemo: controller.isDemoMode,
            viewKind: source.view.kind, isSeeded: controller.isDemoSeeded(id)
        ) {
        case .approval:
            let shown = Self.shownHash(approval)
            WidgetApprovalCard(
                kind: WidgetApprovalText.kind(source), prompt: controller.approvalPrompt(for: source), state: approval == .notNeeded ? .waiting(hash: "") : approval,
                surface: controller.surface, size: size, hugs: hugs,
                onAllow: { controller.approve(id, hash: shown) }, onDeny: { controller.deny(id, hash: shown) })
        case .demo:
            WidgetPlaceholderView(
                icon: "play.slash", title: title, detail: "Demo mode never runs widget commands.", hugs: hugs)
        case .content:
            SourceWidgetContent(
                title: title, source: source, state: controller.state(id), history: controller.history(id),
                series: controller.series(id), size: size,
                onRun: { controller.runNow(id) }, onAction: { controller.runAction(id, $0) },
                onSetValue: { controller.runAction(id, $0, value: $1) },
                onLaunch: onLaunch, onOpenSession: sessionAction, webAddress: webAddress, hugs: hugs)
        }
    }

    private var webAddress: Result<URL, SourceError>? {
        guard source.view.kind == "web" else { return nil }
        return controller.webAddress(for: source)
    }

    private var sessionAction: (() -> Void)? {
        guard case let .session(session) = source.source else { return nil }
        if case .machine = session.target { return nil }
        return { onOpenSession(session.target, session.session) }
    }

    static func shownHash(_ approval: ApprovalState) -> String {
        switch approval {
        case let .waiting(hash), let .denied(hash): return hash
        case .notNeeded, .allowed: return ""
        }
    }
}

import SwiftUI

/// The corner card's surface, shared by every job card so they stack as one
/// family.
private struct DMToastChrome: ViewModifier {
    @Environment(\.dmMetrics) private var m
    @DMFloatingLook private var floats

    func body(content: Content) -> some View {
        if floats {
            // A raised card that barely lets the window through, lifted well
            // off it: the corner stack reads as one more floating panel.
            let shape = RoundedRectangle(cornerRadius: m.radius.panel, style: .continuous)
            content
                .padding(EdgeInsets(top: m.pt(14), leading: m.pt(14), bottom: m.pt(12), trailing: m.pt(14)))
                .background(Color.dmRaised.opacity(0.92), in: shape)
                .dmGlass(in: shape)
                .shadow(color: Color.dmShade.opacity(0.5), radius: m.pt(22), y: m.pt(14))
                .environment(\.floatingPanels, true)
        } else {
            content
                .padding(m.space.lg)
                .dmGlass(radius: DMRadius.toast)
                .shadow(radius: m.pt(10), y: m.pt(3))
        }
    }
}

extension View {
    func dmToastChrome() -> some View {
        modifier(DMToastChrome())
    }
}

enum DMJobStatus: Equatable {
    case running, success, attention, failed
}

/// One line of a job that runs in steps.
struct DMJobStep: Identifiable, Equatable {
    enum State: Equatable {
        case waiting, running, done, attention, failed, skipped
    }

    let id: String
    let title: String
    let state: State
    var detail: String?
}

/// A job card for work that runs in named steps and ends in a result the
/// person can act on: the background-job card with a step list, a close
/// mark once it is over, and a footer for the result.
struct DMJobCard<Footer: View>: View {
    typealias Status = DMJobStatus

    @Environment(\.dmMetrics) private var m
    @DMFloatingLook private var floats

    let title: String
    let status: Status
    let steps: [DMJobStep]
    var onClose: (() -> Void)?
    @ViewBuilder var footer: () -> Footer

    var body: some View {
        VStack(alignment: .leading, spacing: m.pt(10)) {
            HStack(alignment: .firstTextBaseline, spacing: m.space.md) {
                statusIcon
                Text(verbatim: title)
                    .font(.dm(floats ? 13 : 12, weight: .semibold))
                    .foregroundStyle(floats ? Color.dmInk : Color.dmRowText)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: m.space.xs)
                if let onClose, status != .running {
                    DMIconButton(systemImage: "xmark", size: 10, tint: nil, action: onClose)
                        .dmHelp("Dismiss")
                }
            }
            if !steps.isEmpty {
                VStack(alignment: .leading, spacing: m.pt(floats ? 9 : 5)) {
                    ForEach(steps) { step in stepRow(step) }
                }
            }
            footer()
        }
        .frame(width: m.card.banner, alignment: .leading)
        .dmToastChrome()
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder
    private var statusIcon: some View {
        switch status {
        case .running:
            ProgressView().controlSize(.mini)
        case .success:
            Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.dmSuccess).font(.dm(12))
        case .attention:
            Image(systemName: "clock.badge.exclamationmark").foregroundStyle(Color.dmWarning).font(.dm(12))
        case .failed:
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Color.dmDanger).font(.dm(12))
        }
    }

    private func stepRow(_ step: DMJobStep) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: m.pt(floats ? 9 : 7)) {
            stepIcon(step.state)
                .frame(width: m.pt(floats ? 16 : 12))
            VStack(alignment: .leading, spacing: m.space.xxs) {
                Text(verbatim: step.title)
                    .font(.dm(floats ? 12.5 : 11.5))
                    .foregroundStyle(step.state == .waiting || step.state == .skipped ? Color.dmMuted : Color.dmRowText)
                if let detail = step.detail {
                    Text(verbatim: detail)
                        .font(.dm(floats ? 11.5 : 10.5))
                        .foregroundStyle(Color.dmMuted)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    @ViewBuilder
    private func stepIcon(_ state: DMJobStep.State) -> some View {
        switch state {
        case .waiting:
            Image(systemName: "circle").foregroundStyle(Color.dmMuted).font(.dm(9))
        case .running:
            ProgressView().controlSize(.mini).scaleEffect(0.8)
        case .done:
            Image(systemName: floats ? "checkmark.circle.fill" : "checkmark")
                .foregroundStyle(Color.dmSuccess)
                .font(.dm(floats ? 13 : 10, weight: .semibold))
        case .attention:
            Image(systemName: "exclamationmark.circle").foregroundStyle(Color.dmWarning).font(.dm(10))
        case .failed:
            Image(systemName: "xmark").foregroundStyle(Color.dmDanger).font(.dm(10, weight: .semibold))
        case .skipped:
            Image(systemName: "minus").foregroundStyle(Color.dmMuted).font(.dm(10))
        }
    }
}

extension DMJobCard where Footer == EmptyView {
    init(title: String, status: Status, steps: [DMJobStep], onClose: (() -> Void)? = nil) {
        self.init(title: title, status: status, steps: steps, onClose: onClose) { EmptyView() }
    }
}

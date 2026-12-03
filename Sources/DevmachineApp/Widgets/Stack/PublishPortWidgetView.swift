import SwiftUI

/// The context panel's "Publish a port…" button, shown for a workspace
/// session while a machine runs Caddy.
struct PublishPortWidgetView: View {
    @Environment(\.dmMetrics) private var m
    @Environment(\.floatingPanels) private var floats
    @EnvironmentObject private var model: AppModel

    var body: some View {
        if case let .session(alias, _) = model.selection, model.hasCaddyMachine,
           let workspaceName = model.visibleWorkspaces.first(where: { $0.alias == alias })?.name {
            DMButton("Publish a port…", systemImage: "globe", variant: .outline, size: .small) {
                model.requestPublish(workspace: workspaceName)
            }
            .frame(maxWidth: floats ? .infinity : nil, alignment: .leading)
            .padding(.horizontal, m.pt(floats ? 18 : 14))
            .padding(.top, floats ? m.pt(13) : m.space.md)
            .padding(.bottom, floats ? m.pt(13) : 0)
        } else {
            StackEmptyWidgetHeader()
        }
    }
}

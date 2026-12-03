import SwiftUI
import DevmachineCore

/// Asks for the raw command a new session runs, with the workspace's recent
/// commands one click away.
struct CustomCommandSheet: View {
    @Environment(\.dmMetrics) private var m
    @DMFloatingLook private var floats
    let workspaceName: String
    let recents: [String]
    let onRun: (String) -> Void
    var onRemove: (String) -> Void = { _ in }
    let onCancel: () -> Void
    @State private var command = ""
    @FocusState private var fieldFocused: Bool

    private var canRun: Bool { CustomSessionCommand.normalized(command) != nil }

    var body: some View {
        if floats {
            floatingBody
        } else {
            joinedBody
        }
    }

    private var floatingBody: some View {
        DMDialogShell(
            systemImage: "terminal", title: "Run a command in \(workspaceName)",
            subtitle: "A line typed into a new session, saved for next time.", onClose: onCancel
        ) {
            DMDialogField(label: "Command") {
                TextField("command to run", text: $command)
                    .font(.dm(13, design: .monospaced))
                    .dmField()
                    .focused($fieldFocused)
                    .onSubmit { if canRun { onRun(command) } }
            }
            if !recents.isEmpty {
                VStack(alignment: .leading, spacing: m.space.xs) {
                    DMDialogGroupLabel(text: "Saved commands")
                        .padding(.bottom, m.space.xxs)
                    ForEach(recents, id: \.self) { recent in savedRow(recent) }
                }
            }
        } footerTrailing: {
            DMButton("Cancel", variant: .ghost, action: onCancel)
                .keyboardShortcut(.cancelAction)
            DMButton("Run", systemImage: "play.fill") { onRun(command) }
                .keyboardShortcut(.defaultAction)
                .disabled(!canRun)
        }
        .onAppear { fieldFocused = true }
    }

    private func savedRow(_ recent: String) -> some View {
        HStack(spacing: m.pt(10)) {
            Image(systemName: "terminal")
                .font(.dm(11))
                .foregroundStyle(Color.dmMuted)
            Text(verbatim: recent)
                .font(.dm(12, design: .monospaced))
                .foregroundStyle(Color.dmInk)
                .lineLimit(1)
                .truncationMode(.middle)
            Spacer(minLength: m.space.sm)
            DMIconButton(systemImage: "xmark", size: 9, weight: .semibold, hitSize: DMHitSize.regular) {
                onRemove(recent)
            }
            .help("Remove from saved commands")
        }
        .padding(EdgeInsets(top: m.space.md, leading: m.pt(10), bottom: m.space.md, trailing: m.space.md))
        .background(Color.dmContentBg, in: RoundedRectangle(cornerRadius: m.radius.pill, style: .continuous))
        .contentShape(Rectangle())
        .onTapGesture { onRun(recent) }
        .help(recent)
    }

    private var joinedBody: some View {
        VStack(alignment: .leading, spacing: m.space.lg) {
            Text("Run a command in \(workspaceName)").font(.headline)
            TextField("command to run", text: $command)
                .font(.dm(13, design: .monospaced))
                .focused($fieldFocused)
                .onSubmit { if canRun { onRun(command) } }
            if !recents.isEmpty {
                VStack(alignment: .leading, spacing: m.space.xxs) {
                    DMSectionLabel(text: "RECENT")
                        .padding(.leading, m.space.xs)
                    ForEach(recents, id: \.self) { recent in
                        DMRow(
                            systemImage: "clock.arrow.circlepath",
                            iconSize: 11,
                            title: recent,
                            outerHorizontalPadding: 0,
                            trailingHover: AnyView(
                                DMIconButton(systemImage: "xmark", size: 9) { onRemove(recent) }
                                    .help("Remove from saved commands")),
                            tap: { onRun(recent) })
                            .help(recent)
                    }
                }
            }
            HStack {
                Spacer()
                DMButton("Cancel", variant: .outline, action: onCancel)
                    .keyboardShortcut(.cancelAction)
                DMButton("Run", systemImage: "play.fill") { onRun(command) }
                    .keyboardShortcut(.defaultAction)
                    .disabled(!canRun)
            }
        }
        .padding(m.pt(20))
        .frame(width: m.card.sheet)
        .onAppear { fieldFocused = true }
    }
}

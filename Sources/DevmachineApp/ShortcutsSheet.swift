import SwiftUI

struct ShortcutsSheet: View {
    @Environment(\.dmMetrics) private var m
    @DMFloatingLook private var floats
    @EnvironmentObject var model: AppModel

    private struct Shortcut: Identifiable {
        let id = UUID()
        let keys: [String]
        let action: String
    }

    private struct Group: Identifiable {
        let id = UUID()
        let title: String
        let items: [Shortcut]
    }

    private let groups: [Group] = [
        Group(title: "Layout", items: [
            Shortcut(keys: ["⌘", "B"], action: "Toggle sidebar"),
            Shortcut(keys: ["⌘", "J"], action: "Toggle context panel"),
            Shortcut(keys: ["⌘", "+"], action: "Bigger text: the terminal font in a terminal, the app font size elsewhere"),
            Shortcut(keys: ["⌘", "−"], action: "Smaller text, the same way"),
            Shortcut(keys: ["⌘", "K"], action: "Command palette: sessions, pages and actions"),
            Shortcut(keys: ["⌘", "?"], action: "This list"),
        ]),
        Group(title: "Modes", items: [
            Shortcut(keys: ["⌘", "1"], action: "Code: workspaces and sessions"),
            Shortcut(keys: ["⌘", "2"], action: "Chats"),
            Shortcut(keys: ["⌘", "3"], action: "Schedule: tasks that run on their own"),
            Shortcut(keys: ["⌃", "⌥", "Space"], action: "Quick chat from any app (Settings → Chats)"),
        ]),
        Group(title: "Chats", items: [
            Shortcut(keys: ["↩"], action: "Send"),
            Shortcut(keys: ["⇧", "↩"], action: "New line"),
            Shortcut(keys: ["esc"], action: "Stop the answer"),
            Shortcut(keys: ["↑", "↓"], action: "Previous or next chat in the list"),
        ]),
        Group(title: "Sessions", items: [
            Shortcut(keys: ["⌘", "0"], action: "Home"),
            Shortcut(keys: ["⌘", "N"], action: "New session in the current folder (in Chats a new chat, in Schedule a new task)"),
            Shortcut(keys: ["⌘", "W"], action: "End the session on screen (asks first; a session grid or no session closes the window)"),
            Shortcut(keys: ["⌘", "⇧", "↑"], action: "Previous session"),
            Shortcut(keys: ["⌘", "⇧", "↓"], action: "Next session"),
            Shortcut(keys: ["⌘", "⇧", "←"], action: "Back"),
            Shortcut(keys: ["⌘", "⇧", "→"], action: "Forward"),
            Shortcut(keys: ["⌘", "⇧", "↩"], action: "Maximize the focused session grid cell or preview / back again"),
        ]),
        Group(title: "Sidebar", items: [
            Shortcut(keys: ["click"], action: "Open a session (click again → Home)"),
            Shortcut(keys: ["⌘", "click"], action: "Add/remove a session to the selection"),
            Shortcut(keys: ["⇧", "click"], action: "Select a range of sessions"),
            Shortcut(keys: ["right-click"], action: "Rename, end, or show in session grid"),
            Shortcut(keys: ["⊞"], action: "Open session grid: all its sessions side by side"),
        ]),
        Group(title: "Session grid", items: [
            Shortcut(keys: ["◀", "▶"], action: "Reorder a cell"),
            Shortcut(keys: ["⊞"], action: "Cycle cell size: auto → half → full"),
        ]),
        Group(title: "App", items: [
            Shortcut(keys: ["⌘", "Q"], action: "Quit"),
        ]),
    ]

    var body: some View {
        if floats {
            floatingBody
        } else {
            joinedBody
        }
    }

    /// Two columns of sections, each row its action then its keys.
    private var floatingBody: some View {
        DMDialogShell(
            systemImage: "keyboard", title: "Keyboard shortcuts",
            subtitle: "Every shortcut in the app. ⌘? opens this list.",
            width: DMDialogWidth.large, height: 600, onClose: { model.showShortcuts = false }
        ) {
            HStack(alignment: .top, spacing: m.pt(24)) {
                ForEach(Array(columns.enumerated()), id: \.offset) { _, column in
                    VStack(alignment: .leading, spacing: m.pt(18)) {
                        ForEach(column) { group in floatingGroup(group) }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        } footerTrailing: {
            DMButton("Done") { model.showShortcuts = false }
                .keyboardShortcut(.cancelAction)
        }
    }

    /// The groups dealt into two columns of about the same height.
    private var columns: [[Group]] {
        let total = groups.reduce(0) { $0 + $1.items.count + 1 }
        var left: [Group] = []
        var right: [Group] = []
        var count = 0
        for group in groups {
            if count * 2 < total {
                left.append(group)
            } else {
                right.append(group)
            }
            count += group.items.count + 1
        }
        return [left, right]
    }

    private func floatingGroup(_ group: Group) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            DMDialogGroupLabel(text: group.title)
                .padding(.bottom, m.space.xs)
            ForEach(group.items) { item in
                HStack(alignment: .firstTextBaseline, spacing: m.pt(12)) {
                    Text(item.action)
                        .font(.dm(12.5))
                        .foregroundStyle(Color.dmRowText)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: m.space.sm)
                    HStack(spacing: m.pt(3)) {
                        ForEach(item.keys, id: \.self) { key in
                            DMKeyCap(key: key)
                        }
                    }
                }
                .frame(minHeight: m.pt(30))
            }
        }
    }

    private var joinedBody: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Keyboard Shortcuts")
                    .font(.dm(14, weight: .semibold))
                    .foregroundStyle(Color.dmRowText)
                Spacer()
                DMButton("Close", variant: .outline, size: .small) { model.showShortcuts = false }
                    .keyboardShortcut(.cancelAction)
            }
            .padding(m.space.xl)
            Rectangle().fill(Color.dmDivider).frame(height: 1)

            ScrollView {
                VStack(alignment: .leading, spacing: m.pt(18)) {
                    ForEach(groups) { group in
                        VStack(alignment: .leading, spacing: m.space.md) {
                            Text(group.title.uppercased())
                                .font(.dm(11, weight: .semibold))
                                .foregroundStyle(Color.dmMuted)
                                .kerning(0.8)
                            ForEach(group.items) { item in
                                HStack(spacing: m.space.lg) {
                                    HStack(spacing: m.space.xs) {
                                        ForEach(item.keys, id: \.self) { key in
                                            DMKeyCap(key: key)
                                        }
                                    }
                                    .frame(width: m.pt(130), alignment: .leading)
                                    Text(item.action)
                                        .font(.dm(12))
                                        .foregroundStyle(Color.dmRowText)
                                    Spacer(minLength: 0)
                                }
                            }
                        }
                    }
                }
                .padding(m.space.xl)
            }
        }
        .frame(width: m.card.sheetLarge, height: m.pt(520))
        .background(Color.dmContentBg)
    }
}

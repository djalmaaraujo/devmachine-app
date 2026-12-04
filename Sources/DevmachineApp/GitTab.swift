import SwiftUI
import AppKit
import DevmachineCore

struct GitTab: View {
    @Environment(\.dmMetrics) private var m
    @ObservedObject var store: GitStore
    let target: CommandTarget
    var workspace: String?
    @EnvironmentObject var model: AppModel
    @Environment(\.floatingPanels) private var floats

    private static let sectionPadding = EdgeInsets(top: 14, leading: 14, bottom: 14, trailing: 14)
    private static let rowHeight: CGFloat = 26
    private static let dotSize: CGFloat = 6
    private static var accent: Color { Color.dmLink }

    var body: some View {
        Group {
            if let snapshot = store.snapshot {
                content(snapshot)
            } else {
                stateMessage
            }
        }
        .onAppear { store.start(target, workspace: workspace) }
        .onDisappear { store.stop() }
        .onChange(of: target.key) { _, _ in store.start(target, workspace: workspace) }
        .sheet(item: $store.removal) { request in
            WorktreeRemovalSheet(
                request: request,
                onRemove: { store.confirmRemoval(options: $0) },
                onRemoveAsAdmin: { store.confirmAdminRemoval(options: $0) },
                onPrune: { store.prune() },
                onDeleteLeftover: { store.deleteLeftover() },
                onCancel: { store.cancelRemoval() })
        }
        .sheet(item: $store.mergedRemoval) { request in
            MergedWorktreesRemovalSheet(
                request: request,
                onRemove: { store.confirmMergedRemoval(deleteBranches: $0) },
                onCancel: { store.cancelMergedRemoval() })
        }
    }

    private func content(_ snapshot: GitSnapshot) -> some View {
        ScrollView {
            if floats {
                GitTabCards(store: store, snapshot: snapshot, copy: copy)
            } else {
                VStack(alignment: .leading, spacing: 0) {
                    headBlock(snapshot)
                    if snapshot.worktrees.count > 1 || !snapshot.leftovers.isEmpty {
                        worktreesSection(snapshot.worktrees, leftovers: snapshot.leftovers, root: snapshot.root)
                    }
                    historySection(snapshot)
                }
            }
        }
    }

    @ViewBuilder
    private var stateMessage: some View {
        VStack(spacing: 0) {
            Spacer()
            if store.isLoading {
                ProgressView().controlSize(.small)
            } else {
                Text(store.errorText ?? "Not a git repository")
                    .font(.dm(12))
                    .foregroundStyle(Color.dmMuted)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, m.pt(14))
            }
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func headBlock(_ snapshot: GitSnapshot) -> some View {
        DMSection(
            headerSpacing: 6,
            contentSpacing: 8,
            padding: Self.sectionPadding,
            label: {
                Image(systemName: "arrow.triangle.branch")
                    .font(.dm(11))
                    .foregroundStyle(Color.dmMuted)
                Text(headName(snapshot))
                    .font(.dm(13, weight: .semibold))
                    .foregroundStyle(Color.dmRowText)
                    .lineLimit(1)
                    .truncationMode(.middle)
            },
            trailing: {
                DMIconButton(systemImage: "arrow.clockwise", size: 11, hitSize: DMHitSize.compact) {
                    store.refresh()
                }
                .help("Refresh")
            }
        ) {
            HStack(spacing: m.pt(5)) {
                if let upstream = snapshot.upstream {
                    Text(upstream)
                        .font(.dm(11))
                        .foregroundStyle(Color.dmMuted)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                if snapshot.ahead > 0 {
                    DMPill(text: "↑\(snapshot.ahead)", color: Self.accent)
                }
                if snapshot.behind > 0 {
                    DMPill(text: "↓\(snapshot.behind)", color: Self.accent)
                }
                if snapshot.isDirty {
                    DMPill(text: changesLabel(snapshot.dirtyFiles), color: Color.dmCaution)
                }
                Spacer(minLength: 0)
            }
        }
    }

    private func worktreesSection(
        _ worktrees: [GitSnapshot.Worktree], leftovers: [String], root: String
    ) -> some View {
        DMSection(
            contentSpacing: 6,
            padding: Self.sectionPadding,
            label: {
                DMSectionLabel(text: "WORKTREES")
                    .help(WorktreeDot.legend)
            },
            trailing: {
                if !store.mergedWorktrees.isEmpty {
                    DMButton(
                        WorktreeRemovalText.removeMergedTitle(store.mergedWorktrees.count),
                        variant: .ghost, size: .small
                    ) { store.requestMergedRemoval() }
                    .help("Remove the worktrees that are clean and fully merged into the main branch")
                }
                DMSectionValue(text: "\(worktrees.count)")
            }
        ) {
            VStack(alignment: .leading, spacing: 0) {
                legend
                ForEach(worktrees, id: \.path) { worktree in
                    WorktreeRow(
                        worktree: worktree,
                        isCurrent: worktree.path == root,
                        block: WorktreeRemoval.block(worktree, currentRoot: root),
                        accent: Self.accent,
                        onRemove: { store.requestRemoval(worktree) })
                }
                ForEach(leftovers, id: \.self) { path in
                    LeftoverRow(path: path, onRemove: { store.requestLeftoverRemoval(path) })
                }
            }
        }
    }

    private var legend: some View {
        HStack(spacing: m.pt(10)) {
            legendItem(WorktreeDot.current, "this session")
            legendItem(WorktreeDot.other, "other worktree")
        }
        .font(.dm(10))
        .foregroundStyle(Color.dmMuted)
        .padding(.bottom, m.space.xxs)
        .help(WorktreeDot.legend)
    }

    private func legendItem(_ color: Color, _ text: String) -> some View {
        HStack(spacing: m.space.xs) {
            Circle().fill(color).frame(width: m.pt(5), height: m.pt(5))
            Text(verbatim: text)
        }
    }

    private func historySection(_ snapshot: GitSnapshot) -> some View {
        DMSection(
            contentSpacing: 8,
            padding: Self.sectionPadding,
            label: { DMSectionLabel(text: "HISTORY") },
            trailing: { DMSectionValue(text: "\(snapshot.commits.count)") }
        ) {
            VStack(alignment: .leading, spacing: 0) {
                if snapshot.isDirty {
                    timelineRow(isFirst: true, isLast: snapshot.commits.isEmpty, hollow: true) {
                        workingTreeRow(snapshot.dirtyFiles)
                    }
                }
                ForEach(Array(snapshot.commits.enumerated()), id: \.offset) { index, commit in
                    timelineRow(
                        isFirst: !snapshot.isDirty && index == 0,
                        isLast: index == snapshot.commits.count - 1,
                        hollow: false
                    ) {
                        CommitRow(commit: commit, rowHeight: Self.rowHeight, copy: copy)
                    }
                }
            }
        }
    }

    private func timelineRow<Content: View>(
        isFirst: Bool,
        isLast: Bool,
        hollow: Bool,
        @ViewBuilder content: () -> Content
    ) -> some View {
        HStack(alignment: .top, spacing: m.space.md) {
            rail(isFirst: isFirst, isLast: isLast, hollow: hollow)
            content()
        }
        .frame(height: m.pt(Self.rowHeight))
    }

    private func rail(isFirst: Bool, isLast: Bool, hollow: Bool) -> some View {
        let segment = (Self.rowHeight - Self.dotSize) / 2
        return VStack(spacing: 0) {
            Rectangle()
                .fill(isFirst ? Color.clear : Color.dmDivider)
                .frame(width: 1, height: segment)
            dot(hollow: hollow)
            Rectangle()
                .fill(isLast ? Color.clear : Color.dmDivider)
                .frame(width: 1, height: segment)
        }
        .frame(width: m.pt(8))
    }

    @ViewBuilder
    private func dot(hollow: Bool) -> some View {
        if hollow {
            Circle()
                .strokeBorder(Self.accent, lineWidth: 1.5)
                .frame(width: m.pt(Self.dotSize), height: m.pt(Self.dotSize))
        } else {
            Circle()
                .fill(Self.accent)
                .frame(width: m.pt(Self.dotSize), height: m.pt(Self.dotSize))
        }
    }

    private func workingTreeRow(_ dirtyFiles: Int) -> some View {
        HStack(spacing: m.space.sm) {
            Text("Working tree")
                .font(.dm(12))
                .foregroundStyle(Color.dmMuted)
                .lineLimit(1)
            Spacer(minLength: m.space.xs)
            Text(changesLabel(dirtyFiles))
                .font(.dm(11))
                .foregroundStyle(Color.dmCaution)
        }
        .padding(.horizontal, m.space.sm)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func copy(_ text: String, label: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        model.flashToast(label)
    }

    private func headName(_ snapshot: GitSnapshot) -> String { GitTabText.headName(snapshot) }

    private func changesLabel(_ count: Int) -> String { GitTabText.changes(count) }
}

/// The Git tab's words, the same on the joined panel and on the cards.
enum GitTabText {
    static func headName(_ snapshot: GitSnapshot) -> String {
        if let branch = snapshot.branch { return branch }
        if let detached = snapshot.detachedHead { return "detached at \(detached.prefix(7))" }
        return "no branch"
    }

    static func changes(_ count: Int) -> String {
        count == 1 ? "1 change" : "\(count) changes"
    }

    static func commits(_ count: Int) -> String {
        count == 1 ? "1 commit" : "\(count) commits"
    }

    static func shortRef(_ ref: String) -> String {
        ref.count <= 16 ? ref : String(ref.prefix(15)) + "…"
    }

    static func refColor(_ ref: String) -> Color {
        if ref.hasPrefix("tag: ") { return Color.dmCaution }
        if ref.contains("/") { return Color.dmMuted }
        return Color.dmLink
    }

    static func worktreeTooltip(
        _ worktree: GitSnapshot.Worktree, isCurrent: Bool, block: WorktreeRemoval.Block?
    ) -> String {
        var lines = [worktree.path, isCurrent ? WorktreeDot.currentHelp : WorktreeDot.otherHelp]
        if worktree.isPrunable {
            lines.append(WorktreeDot.prunableHelp)
        }
        if worktree.isLocked {
            lines.append("Locked" + (worktree.lockReason.map { ": \($0)" } ?? ""))
        }
        if let block, block != .currentWorktree {
            lines.append(block.reason)
        }
        return lines.joined(separator: "\n")
    }

    static func commitTooltip(_ commit: GitSnapshot.Commit) -> String {
        let head = "\(commit.subject)\n\(commit.author) · \(commit.age)"
        return commit.refs.isEmpty ? head : head + "\n" + commit.refs.joined(separator: ", ")
    }
}

/// What the small dot in front of a worktree means.
enum WorktreeDot {
    static var current: Color { Color.dmSuccess }
    static var other: Color { Color.dmDivider }
    static let currentHelp = "This session is in this worktree"
    static let otherHelp = "Another worktree of this repository"
    static let prunableHelp = "Its folder is gone; git still remembers it"
    static let leftoverHelp = "A folder left behind after git stopped listing this worktree"
    static let legend = "Green: \(currentHelp.lowercased()). Dim: \(otherHelp.lowercased())."
}

private struct WorktreeRow: View {
    @Environment(\.dmMetrics) private var m
    let worktree: GitSnapshot.Worktree
    let isCurrent: Bool
    let block: WorktreeRemoval.Block?
    let accent: Color
    let onRemove: () -> Void
    @State private var hovering = false

    var body: some View {
        HStack(spacing: m.space.sm) {
            Circle()
                .fill(isCurrent ? WorktreeDot.current : WorktreeDot.other)
                .frame(width: m.pt(5), height: m.pt(5))
                .help(isCurrent ? WorktreeDot.currentHelp : WorktreeDot.otherHelp)
            Text(verbatim: WorktreeRemovalText.shortPath(worktree.path))
                .font(.dm(11, design: .monospaced))
                .foregroundStyle(isCurrent ? Color.dmRowText : Color.dmMuted)
                .lineLimit(1)
                .truncationMode(.head)
            if worktree.isLocked {
                Image(systemName: "lock.fill")
                    .font(.dm(8))
                    .foregroundStyle(Color.dmMuted)
            }
            if worktree.isPrunable {
                DMKindLabel(text: "folder gone")
            }
            Spacer(minLength: m.space.xs)
            if let branch = worktree.branch {
                DMPill(
                    text: branch,
                    color: accent,
                    font: .dm(9, weight: .semibold),
                    backgroundOpacity: 0.18
                )
            }
            removeButton
        }
        .padding(.leading, 0)
        .frame(minHeight: m.pt(24))
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .contextMenu {
            Button("Remove Worktree…", action: onRemove)
                .disabled(block != nil)
            if let block {
                Text(verbatim: block.reason)
            }
        }
        .help(tooltip)
    }

    private var removeButton: some View {
        DMButton(icon: "trash", label: "Remove Worktree…", variant: .ghostDanger, size: .small, action: onRemove)
            .disabled(block != nil)
            .opacity(hovering ? 1 : 0)
            .allowsHitTesting(hovering)
            .help(block?.reason ?? "Remove Worktree…")
    }

    private var tooltip: String { GitTabText.worktreeTooltip(worktree, isCurrent: isCurrent, block: block) }
}

/// A folder git no longer lists as a worktree, still on disk.
private struct LeftoverRow: View {
    @Environment(\.dmMetrics) private var m
    let path: String
    let onRemove: () -> Void
    @State private var hovering = false

    var body: some View {
        HStack(spacing: m.space.sm) {
            Circle()
                .strokeBorder(Color.dmCaution, lineWidth: 1)
                .frame(width: m.pt(5), height: m.pt(5))
            Text(verbatim: WorktreeRemovalText.shortPath(path))
                .font(.dm(11, design: .monospaced))
                .foregroundStyle(Color.dmMuted)
                .lineLimit(1)
                .truncationMode(.head)
            Spacer(minLength: m.space.xs)
            DMKindLabel(text: "leftover")
            DMButton(icon: "trash", label: "Remove Leftover Folder…", variant: .ghostDanger, size: .small, action: onRemove)
                .opacity(hovering ? 1 : 0)
                .allowsHitTesting(hovering)
        }
        .frame(minHeight: m.pt(24))
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .contextMenu {
            Button("Remove Leftover Folder…", action: onRemove)
        }
        .help(path + "\n" + WorktreeDot.leftoverHelp)
    }
}

private struct CommitRow: View {
    @Environment(\.dmMetrics) private var m
    let commit: GitSnapshot.Commit
    let rowHeight: CGFloat
    let copy: (String, String) -> Void
    @State private var hovering = false

    var body: some View {
        HStack(spacing: m.pt(5)) {
            Text(commit.subject)
                .font(.dm(12))
                .foregroundStyle(Color.dmRowText)
                .lineLimit(1)
                .truncationMode(.tail)
            if let badge = commit.primaryRef {
                DMPill(
                    text: GitTabText.shortRef(badge),
                    color: GitTabText.refColor(badge),
                    font: .dm(9, weight: .semibold),
                    backgroundOpacity: 0.18
                )
                .fixedSize()
            }
            Spacer(minLength: m.space.xs)
            Text(commit.sha)
                .font(.dm(11, design: .monospaced))
                .foregroundStyle(Color.dmMuted)
                .fixedSize()
        }
        .padding(.horizontal, m.space.sm)
        .frame(maxWidth: .infinity, minHeight: rowHeight, alignment: .leading)
        .background(DMRowBackground(selected: false, hovering: hovering))
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture { copy(commit.sha, "Copied SHA") }
        .contextMenu {
            Button("Copy SHA") { copy(commit.sha, "Copied SHA") }
            Button("Copy subject") { copy(commit.subject, "Copied subject") }
        }
        .help(tooltip)
    }

    private var tooltip: String { GitTabText.commitTooltip(commit) }
}

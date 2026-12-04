import SwiftUI
import DevmachineCore

extension GitSnapshot.Change {
    /// Green for what is new, red for what is gone or in conflict, and the
    /// caution colour for the rest.
    var tint: Color {
        switch self {
        case .added, .untracked: return .dmSuccess
        case .deleted, .conflicted: return .dmDanger
        case .modified, .renamed: return .dmCaution
        }
    }

    var name: String {
        switch self {
        case .modified: return "Modified"
        case .added: return "Added"
        case .deleted: return "Deleted"
        case .renamed: return "Renamed"
        case .untracked: return "New, not tracked yet"
        case .conflicted: return "In conflict"
        }
    }
}

/// The Git tab while panels float: the branch with what can be done to it,
/// the worktrees and the history, each on a card like the Context tab's.
struct GitTabCards: View {
    @ObservedObject var store: GitStore
    let snapshot: GitSnapshot
    let copy: (String, String) -> Void
    @Environment(\.dmMetrics) private var m
    @State private var committing = false
    @State private var confirmingPush = false

    private static let padding = DMSectionInset.panel

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            branchCard.dmContextCard().dmRise(order: 0)
            if snapshot.worktrees.count > 1 || !snapshot.leftovers.isEmpty {
                worktreesCard.dmContextCard().dmRise(order: 1)
            }
            historyCard.dmContextCard().dmRise(order: 2)
        }
        .padding(.top, m.space.xs)
        .sheet(isPresented: $committing) {
            GitCommitSheet(
                snapshot: snapshot,
                onCommit: {
                    store.commit(message: $0)
                    committing = false
                },
                onCancel: { committing = false })
        }
        .sheet(isPresented: failureShown) {
            if let failure = store.syncFailure {
                GitSyncFailureSheet(failure: failure, onClose: { store.syncFailure = nil })
            }
        }
        .confirmationDialog(pushQuestion, isPresented: $confirmingPush) {
            Button("Push") { store.push() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(verbatim: "Everyone who follows the branch gets them. Nothing is forced.")
        }
    }

    private var failureShown: Binding<Bool> {
        Binding(get: { store.syncFailure != nil }, set: { if !$0 { store.syncFailure = nil } })
    }

    private var pushQuestion: String {
        "Push \(GitTabText.commits(snapshot.ahead)) to \(snapshot.upstream ?? "the remote")?"
    }

    // MARK: Branch

    private var branchCard: some View {
        DMSection(
            headerSpacing: DMSpace.sm,
            contentSpacing: 10,
            padding: Self.padding,
            label: {
                HStack(spacing: m.space.md) {
                    DMSectionTileView(tile: DMSectionTile(systemImage: "arrow.triangle.branch", tint: .dmSpecial))
                    Text(verbatim: GitTabText.headName(snapshot))
                        .font(.dm(12.5, weight: .semibold, design: .monospaced))
                        .foregroundStyle(Color.dmInk)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            },
            trailing: {
                DMIconButton(systemImage: "arrow.clockwise", size: 11, hitSize: DMHitSize.compact) {
                    store.refresh()
                }
                .help("Refresh")
            }
        ) {
            FlowLayout(spacing: 5, rowSpacing: 5) {
                Text(verbatim: snapshot.upstream ?? "no upstream")
                    .font(.dm(11, design: .monospaced))
                    .foregroundStyle(Color.dmMuted)
                    .lineLimit(1)
                    .truncationMode(.middle)
                if snapshot.upstream != nil, snapshot.ahead == 0, snapshot.behind == 0 {
                    DMPill(text: "Up to date", color: Color.dmSuccess)
                }
                if snapshot.ahead > 0 {
                    DMPill(text: "↑\(snapshot.ahead)", color: Color.dmInfo)
                        .help("\(GitTabText.commits(snapshot.ahead)) to push")
                }
                if snapshot.behind > 0 {
                    DMPill(text: "↓\(snapshot.behind)", color: Color.dmInfo)
                        .help("\(GitTabText.commits(snapshot.behind)) to pull")
                }
                if snapshot.isDirty {
                    DMPill(text: GitTabText.changes(snapshot.dirtyFiles), color: Color.dmCaution)
                }
            }
            actions
        }
    }

    private var actions: some View {
        HStack(spacing: m.space.xs) {
            action(.commit, title: "Commit…", systemImage: "checkmark", variant: .outline) { committing = true }
            action(.pull, title: "Pull", systemImage: "arrow.down", variant: .ghost) { store.pull() }
            action(.push, title: "Push", systemImage: "arrow.up", variant: .ghost) { confirmingPush = true }
            Spacer(minLength: 0)
        }
    }

    private func action(
        _ action: GitSync.Action, title: String, systemImage: String, variant: DMButtonVariant,
        run: @escaping () -> Void
    ) -> some View {
        let block = GitSync.block(action, in: snapshot)
        return DMButton(
            title, systemImage: systemImage, variant: variant, size: .small,
            isLoading: store.syncing == action, action: run
        )
        .disabled(block != nil || store.syncing != nil)
        .help(block ?? Self.help(action))
    }

    private static func help(_ action: GitSync.Action) -> String {
        switch action {
        case .commit: return "Commit every change in the working tree, new files included"
        case .pull: return "Pull, only when the branch can fast-forward"
        case .push: return "Push this branch to the branch it follows"
        }
    }

    // MARK: Worktrees

    private var worktreesCard: some View {
        DMSection(
            contentSpacing: DMSpace.md,
            padding: Self.padding,
            label: { DMSectionLabel(text: "WORKTREES") },
            trailing: {
                if !store.mergedWorktrees.isEmpty {
                    DMButton(
                        WorktreeRemovalText.removeMergedTitle(store.mergedWorktrees.count),
                        variant: .ghost, size: .small
                    ) { store.requestMergedRemoval() }
                    .help("Remove the worktrees that are clean and fully merged into the main branch")
                }
                DMSectionValue(text: "\(snapshot.worktrees.count)")
            }
        ) {
            VStack(alignment: .leading, spacing: m.space.xxs) {
                ForEach(snapshot.worktrees, id: \.path) { worktree in
                    GitWorktreeCardRow(
                        worktree: worktree,
                        isCurrent: worktree.path == snapshot.root,
                        block: WorktreeRemoval.block(worktree, currentRoot: snapshot.root),
                        onRemove: { store.requestRemoval(worktree) })
                }
                ForEach(snapshot.leftovers, id: \.self) { path in
                    GitLeftoverCardRow(path: path, onRemove: { store.requestLeftoverRemoval(path) })
                }
            }
        }
        .environment(\.dmSectionTile, DMSectionTile(systemImage: "square.stack.3d.up", tint: .dmInfo))
    }

    // MARK: History

    private var historyCard: some View {
        DMSection(
            contentSpacing: DMSpace.md,
            padding: Self.padding,
            label: { DMSectionLabel(text: "HISTORY") },
            trailing: { DMSectionValue(text: "\(snapshot.commits.count)") }
        ) {
            VStack(alignment: .leading, spacing: 0) {
                if snapshot.isDirty {
                    GitTimelineRow(mark: .workingTree, isFirst: true, isLast: snapshot.commits.isEmpty) {
                        HStack(spacing: m.space.sm) {
                            Text(verbatim: "Working tree")
                                .font(.dm(12.5, weight: .medium))
                                .foregroundStyle(Color.dmMuted)
                            Spacer(minLength: m.space.xs)
                            Text(verbatim: GitTabText.changes(snapshot.dirtyFiles))
                                .font(.dm(11))
                                .foregroundStyle(Color.dmCaution)
                        }
                    }
                }
                ForEach(Array(snapshot.commits.enumerated()), id: \.offset) { index, commit in
                    GitCommitCardRow(
                        commit: commit,
                        isHead: index == 0,
                        isFirst: index == 0 && !snapshot.isDirty,
                        isLast: index == snapshot.commits.count - 1,
                        copy: copy)
                }
            }
        }
        .environment(\.dmSectionTile, DMSectionTile(systemImage: "clock.arrow.circlepath", tint: .dmSuccess))
    }
}

private struct GitWorktreeCardRow: View {
    let worktree: GitSnapshot.Worktree
    let isCurrent: Bool
    let block: WorktreeRemoval.Block?
    let onRemove: () -> Void
    @Environment(\.dmMetrics) private var m
    @State private var hovering = false

    private var detail: String {
        [worktree.branch, isCurrent ? "this session" : nil, worktree.isPrunable ? "folder gone" : nil]
            .compactMap { $0 }
            .joined(separator: " · ")
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: m.radius.tile, style: .continuous)
        HStack(spacing: m.space.md) {
            Image(systemName: isCurrent ? "folder.fill" : "folder")
                .font(.dm(12))
                .foregroundStyle(isCurrent ? Color.dmLink : Color.dmMuted)
                .frame(width: m.pt(16))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: m.pt(1)) {
                Text(verbatim: (worktree.path as NSString).lastPathComponent)
                    .font(.dm(12.5, weight: .medium))
                    .foregroundStyle(isCurrent ? Color.dmInk : Color.dmRowText)
                    .lineLimit(1)
                    .truncationMode(.middle)
                if !detail.isEmpty {
                    Text(verbatim: detail)
                        .font(.dm(11))
                        .foregroundStyle(Color.dmMuted)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }
            Spacer(minLength: m.space.xs)
            if worktree.isLocked {
                Image(systemName: "lock.fill")
                    .font(.dm(9))
                    .foregroundStyle(Color.dmMuted)
                    .accessibilityLabel("Locked")
            }
            if !isCurrent {
                DMButton(icon: "trash", label: "Remove Worktree…", variant: .ghostDanger, size: .small, action: onRemove)
                    .disabled(block != nil)
                    .opacity(hovering ? 1 : 0)
                    .allowsHitTesting(hovering)
                    .help(block?.reason ?? "Remove Worktree…")
            }
        }
        .padding(.horizontal, m.space.sm)
        .padding(.vertical, m.space.sm)
        .background(isCurrent ? Color.dmActive : hovering ? Color.dmHover : Color.clear, in: shape)
        .overlay { shape.strokeBorder(Color.dmDivider, lineWidth: 1).opacity(isCurrent ? 1 : 0) }
        .padding(.horizontal, -m.space.xs)
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .contextMenu {
            Button("Remove Worktree…", action: onRemove)
                .disabled(block != nil)
            if let block {
                Text(verbatim: block.reason)
            }
        }
        .help(GitTabText.worktreeTooltip(worktree, isCurrent: isCurrent, block: block))
    }
}

private struct GitLeftoverCardRow: View {
    let path: String
    let onRemove: () -> Void
    @Environment(\.dmMetrics) private var m
    @State private var hovering = false

    var body: some View {
        HStack(spacing: m.space.md) {
            Image(systemName: "folder.badge.questionmark")
                .font(.dm(12))
                .foregroundStyle(Color.dmCaution)
                .frame(width: m.pt(16))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: m.pt(1)) {
                Text(verbatim: (path as NSString).lastPathComponent)
                    .font(.dm(12.5, weight: .medium))
                    .foregroundStyle(Color.dmRowText)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text(verbatim: "leftover folder")
                    .font(.dm(11))
                    .foregroundStyle(Color.dmMuted)
            }
            Spacer(minLength: m.space.xs)
            DMButton(icon: "trash", label: "Remove Leftover Folder…", variant: .ghostDanger, size: .small, action: onRemove)
                .opacity(hovering ? 1 : 0)
                .allowsHitTesting(hovering)
        }
        .padding(.horizontal, m.space.sm)
        .padding(.vertical, m.space.sm)
        .background(
            hovering ? Color.dmHover : Color.clear, in: RoundedRectangle(cornerRadius: m.radius.tile, style: .continuous))
        .padding(.horizontal, -m.space.xs)
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .contextMenu {
            Button("Remove Leftover Folder…", action: onRemove)
        }
        .help(path + "\n" + WorktreeDot.leftoverHelp)
    }
}

/// One row of the history with its piece of the rail. The rail is drawn
/// behind the row, so it is as tall as a subject that wraps.
private struct GitTimelineRow<Content: View>: View {
    enum Mark {
        case workingTree, head, commit
    }

    let mark: Mark
    let isFirst: Bool
    let isLast: Bool
    @ViewBuilder var content: () -> Content
    @Environment(\.dmMetrics) private var m

    private static var dotSize: CGFloat { 8 }
    private static var dotTop: CGFloat { 9 }
    private static var railWidth: CGFloat { 12 }

    var body: some View {
        content()
            .padding(.vertical, m.pt(5))
            .padding(.leading, m.pt(Self.railWidth) + m.space.md)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(alignment: .topLeading) { rail }
    }

    private var rail: some View {
        VStack(spacing: 0) {
            Rectangle()
                .fill(isFirst ? Color.clear : Color.dmDivider)
                .frame(width: 1, height: m.pt(Self.dotTop))
            dot
            Rectangle()
                .fill(isLast ? Color.clear : Color.dmDivider)
                .frame(width: 1)
                .frame(maxHeight: .infinity)
        }
        .frame(width: m.pt(Self.railWidth))
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private var dot: some View {
        let side = m.pt(Self.dotSize)
        switch mark {
        case .head:
            Circle()
                .fill(Color.dmLink)
                .frame(width: side, height: side)
                .background { Circle().fill(Color.dmLink.opacity(0.2)).padding(-m.pt(3)) }
        case .workingTree:
            Circle()
                .strokeBorder(Color.dmCaution, lineWidth: m.pt(1.5))
                .frame(width: side, height: side)
        case .commit:
            Circle()
                .strokeBorder(Color.dmMuted.opacity(0.7), lineWidth: m.pt(1.5))
                .frame(width: side, height: side)
        }
    }
}

private struct GitCommitCardRow: View {
    let commit: GitSnapshot.Commit
    let isHead: Bool
    let isFirst: Bool
    let isLast: Bool
    let copy: (String, String) -> Void
    @Environment(\.dmMetrics) private var m
    @State private var hovering = false

    var body: some View {
        GitTimelineRow(mark: isHead ? .head : .commit, isFirst: isFirst, isLast: isLast) {
            VStack(alignment: .leading, spacing: m.space.xxs) {
                Text(verbatim: commit.subject)
                    .font(.dm(12.5, weight: .medium))
                    .foregroundStyle(Color.dmRowText)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: m.space.sm) {
                    Text(verbatim: commit.sha)
                        .font(.dm(10.5, design: .monospaced))
                        .foregroundStyle(hovering ? Color.dmLink : Color.dmMuted)
                        .fixedSize()
                    Text(verbatim: "\(commit.author) · \(commit.age)")
                        .font(.dm(11))
                        .foregroundStyle(Color.dmMuted)
                        .lineLimit(1)
                    if let badge = commit.primaryRef {
                        DMPill(
                            text: GitTabText.shortRef(badge),
                            color: GitTabText.refColor(badge),
                            font: .dm(9, weight: .semibold),
                            backgroundOpacity: 0.18
                        )
                        .fixedSize()
                    }
                }
            }
        }
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture { copy(commit.sha, "Copied SHA") }
        .contextMenu {
            Button("Copy SHA") { copy(commit.sha, "Copied SHA") }
            Button("Copy subject") { copy(commit.subject, "Copied subject") }
        }
        .help(GitTabText.commitTooltip(commit))
    }
}

/// What a commit from the panel takes in, read before it is made: every
/// changed path, since the commit stages them all.
struct GitCommitSheet: View {
    let snapshot: GitSnapshot
    let onCommit: (String) -> Void
    let onCancel: () -> Void
    @Environment(\.dmMetrics) private var m
    @State private var message = ""
    @FocusState private var focused: Bool

    private static let shownPaths = 8

    private var paths: [(path: String, change: GitSnapshot.Change)] {
        snapshot.changes.sorted { $0.key < $1.key }.map { ($0.key, $0.value) }
    }

    private var hasMessage: Bool {
        !message.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        DMDialogShell(
            systemImage: "checkmark.circle",
            title: "Commit \(GitTabText.changes(snapshot.dirtyFiles)) on \(GitTabText.headName(snapshot))",
            subtitle: "Every change in the working tree goes in, new files included.",
            width: DMDialogWidth.small
        ) {
            if !paths.isEmpty { changedPaths.dmDialogWell() }
            TextField("Message", text: $message, axis: .vertical)
                .lineLimit(3...6)
                .dmField()
                .font(.dm(13))
                .focused($focused)
        } footerTrailing: {
            DMButton("Cancel", variant: .ghost, action: onCancel)
                .keyboardShortcut(.cancelAction)
            DMButton("Commit") { onCommit(message) }
                .keyboardShortcut(.defaultAction)
                .disabled(!hasMessage)
        }
        .onExitCommand(perform: onCancel)
        .onAppear { focused = true }
    }

    private var changedPaths: some View {
        VStack(alignment: .leading, spacing: m.space.xs) {
            ForEach(paths.prefix(Self.shownPaths), id: \.path) { entry in
                HStack(spacing: m.space.md) {
                    Text(verbatim: entry.change.rawValue)
                        .font(.dm(10.5, weight: .bold, design: .monospaced))
                        .foregroundStyle(entry.change.tint)
                        .frame(width: m.pt(10))
                        .accessibilityLabel(entry.change.name)
                    Text(verbatim: entry.path)
                        .font(.dm(11.5, design: .monospaced))
                        .foregroundStyle(Color.dmRowText)
                        .lineLimit(1)
                        .truncationMode(.head)
                }
            }
            if paths.count > Self.shownPaths {
                Text(verbatim: "and \(paths.count - Self.shownPaths) more")
                    .font(.dm(11))
                    .foregroundStyle(Color.dmMuted)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// What git said when a pull, a push or a commit did not go through.
struct GitSyncFailureSheet: View {
    let failure: DMErrorState
    let onClose: () -> Void
    @Environment(\.dmMetrics) private var m

    var body: some View {
        DMDialogShell(
            systemImage: failure.systemImage, tone: .danger, title: failure.title, subtitle: failure.cause,
            width: DMDialogWidth.small
        ) {
            ScrollView {
                Text(verbatim: failure.details)
                    .font(.dm(11.5, design: .monospaced))
                    .foregroundStyle(Color.dmRowText)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxHeight: m.pt(180))
            .dmDialogWell()
        } footerTrailing: {
            DMButton("Close", variant: .outline, action: onClose)
                .keyboardShortcut(.defaultAction)
        }
        .onExitCommand(perform: onClose)
    }
}

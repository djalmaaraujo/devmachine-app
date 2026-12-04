import SwiftUI
import AppKit
import DevmachineCore

/// The open pull requests as a page, on floating panels: the list on the
/// left, narrowed by a filter and a search, and the one picked on the right.
struct PullRequestsPage: View {
    @EnvironmentObject private var store: PRStore
    @Environment(\.dmMetrics) private var m
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var filter: PullRequestFilter = .open
    @State private var selectedID: String?
    @State private var query = ""

    /// The list's width, in points at 100%.
    static let listWidth: CGFloat = 400

    private var rows: [PullRequest] {
        PullRequestFilter.rows(store.forest.map(\.pr), filter: filter, query: query)
    }

    /// The one picked while the filter still lists it, else the first, so
    /// the right side is never left on a pull request the list hides.
    private func selected(in rows: [PullRequest]) -> PullRequest? {
        rows.first { $0.id == selectedID } ?? rows.first
    }

    var body: some View {
        let rows = rows
        let selected = selected(in: rows)
        HStack(alignment: .top, spacing: m.space.lg) {
            VStack(alignment: .leading, spacing: m.space.lg) {
                header
                controls
                list(rows, selected: selected)
            }
            .frame(width: m.pt(Self.listWidth))
            .frame(maxHeight: .infinity, alignment: .top)

            Group {
                if let selected {
                    PullRequestDetail(pr: selected)
                        .id(selected.id)
                        .transition(.opacity)
                } else {
                    DMStatusView(kind: .empty(systemImage: "arrow.triangle.pull", text: "No pull request to show"))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .dmSettingsCard()
        }
        .padding(.horizontal, m.space.xl)
        .padding(.top, m.pt(18))
        .padding(.bottom, m.space.xl)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color.dmContentBg)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: selected?.id)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: store.showsSkeleton)
    }

    private var header: some View {
        HStack(alignment: .center, spacing: m.space.md) {
            HStack(alignment: .firstTextBaseline, spacing: m.space.md) {
                Text(verbatim: "Pull requests")
                    .font(.dm(26, weight: .bold))
                    .foregroundStyle(Color.dmInk)
                    .lineLimit(1)
                if !store.forest.isEmpty {
                    Text(verbatim: "\(store.forest.count)")
                        .font(.dm(14))
                        .foregroundStyle(Color.dmMuted)
                }
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: m.space.md)
            if store.isLoading && !store.showsSkeleton {
                ProgressView().controlSize(.small)
            }
            DMIconButton(systemImage: "arrow.clockwise", tint: nil) { store.refresh() }
                .dmHelp("Refresh")
        }
    }

    private var controls: some View {
        VStack(alignment: .leading, spacing: m.space.md) {
            HStack(spacing: m.space.md) {
                DMSearchField(prompt: "Search title, repository or number", text: $query, textColor: .dmRowText) {
                    if !query.isEmpty {
                        DMIconButton(systemImage: "xmark.circle.fill", size: 10) { query = "" }
                            .dmHelp("Clear")
                    }
                }
                .padding(.horizontal, m.pt(10))
                .frame(height: m.control.regular)
                .background(Color.dmHover, in: RoundedRectangle(cornerRadius: m.radius.control, style: .continuous))
                PROwnerPicker(width: 120)
            }
            DMTabStrip(tabs: PullRequestFilter.allCases, selection: $filter, title: \.title, fontSize: 12)
        }
    }

    @ViewBuilder
    private func list(_ rows: [PullRequest], selected: PullRequest?) -> some View {
        if let error = store.errorText {
            DMStatusView(
                kind: .failed(title: "Couldn't load pull requests", message: error, retry: { store.refresh() }),
                fillsHeight: false)
        } else if store.showsSkeleton {
            PRListSkeleton()
                .transition(.opacity)
        } else if rows.isEmpty {
            DMStatusView(kind: .empty(systemImage: "checkmark.circle", text: emptyText), fillsHeight: false)
        } else {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: m.space.xs) {
                    ForEach(rows) { pr in
                        PullRequestListRow(pr: pr, isSelected: pr.id == selected?.id) { selectedID = pr.id }
                    }
                }
            }
            .frame(maxHeight: .infinity)
            .transition(.opacity)
        }
    }

    private var emptyText: String {
        if store.forest.isEmpty { return store.isLoading ? "Loading…" : "No open pull requests" }
        return query.trimmingCharacters(in: .whitespaces).isEmpty
            ? "Nothing under \(filter.title)"
            : "Nothing under \(filter.title) matches the search"
    }
}

/// A pull request in the page's list. A click picks it for the right side;
/// it does not leave the app as a row of the menu bar list does.
private struct PullRequestListRow: View {
    let pr: PullRequest
    let isSelected: Bool
    let select: () -> Void
    @Environment(\.dmMetrics) private var m
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hovering = false

    var body: some View {
        Button(action: select) {
            HStack(spacing: m.pt(10)) {
                DMPRStateIcon(state: pr.rowState.kind, size: 14)
                    .frame(width: m.pt(22))
                VStack(alignment: .leading, spacing: m.space.xxs) {
                    Text(verbatim: pr.title)
                        .font(.dm(13, weight: .medium))
                        .foregroundStyle(Color.dmInk)
                        .lineLimit(1)
                    HStack(spacing: m.pt(5)) {
                        Text(verbatim: "#\(pr.number)")
                            .font(.dm(11.5, design: .monospaced))
                        Text(verbatim: "·")
                        Text(verbatim: pr.repo)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    .font(.dm(11.5))
                    .foregroundStyle(Color.dmMuted)
                }
                Spacer(minLength: 0)
                PRCheckMark(ci: pr.ci)
            }
            .padding(m.pt(10))
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                isSelected ? Color.dmSelection : hovering ? Color.dmHover : Color.clear,
                in: RoundedRectangle(cornerRadius: m.radius.pill, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: hovering)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(pr.title), number \(pr.number), \(pr.repo)")
        .accessibilityValue("\(pr.rowState.help). \(pr.ci.help)")
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }
}

/// What the list knows of one pull request, with the ways out to GitHub.
private struct PullRequestDetail: View {
    let pr: PullRequest
    @Environment(\.dmMetrics) private var m

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: m.space.lg) {
                DMPRStateIcon(state: pr.rowState.kind, size: 18)
                VStack(alignment: .leading, spacing: m.space.md) {
                    Text(verbatim: pr.title)
                        .font(.dm(20, weight: .bold))
                        .foregroundStyle(Color.dmInk)
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                    FlowLayout(spacing: DMSpace.sm, rowSpacing: DMSpace.xs) {
                        Text(verbatim: "#\(pr.number) · \(pr.repo) · wants to merge")
                        branch(pr.headRefName)
                        Text(verbatim: "into")
                        branch(pr.baseRefName)
                    }
                    .font(.dm(12.5))
                    .foregroundStyle(Color.dmMuted)
                    HStack(spacing: m.space.md) {
                        DMPill(
                            text: pr.ci.help, color: pr.ci == .none ? Color.dmMuted : pr.ci.color,
                            font: .dm(11, weight: .semibold), verticalPadding: 3)
                        if let review = Self.review(pr) {
                            DMPill(
                                text: review.text, color: review.color,
                                font: .dm(11, weight: .semibold), verticalPadding: 3)
                        }
                    }
                    .padding(.top, m.space.xs)
                    HStack(spacing: m.space.md) {
                        DMButton("Open on GitHub", systemImage: "arrow.up.right") {
                            if let url = URL(string: pr.url) { NSWorkspace.shared.open(url) }
                        }
                        DMButton("Copy link", systemImage: "link", variant: .outline) { Pasteboard.copy(pr.url) }
                    }
                    .padding(.top, m.space.md)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }

    private func branch(_ name: String) -> some View {
        Text(verbatim: name)
            .font(.dm(12, design: .monospaced))
            .foregroundStyle(Color.dmRowText)
            .lineLimit(1)
            .padding(.horizontal, m.space.sm)
            .padding(.vertical, 1)
            .background(Color.dmHover, in: RoundedRectangle(cornerRadius: m.radius.keyCap, style: .continuous))
    }

    /// Where the review stands, in words. A pull request nobody was asked
    /// to review says nothing.
    static func review(_ pr: PullRequest) -> (text: String, color: Color)? {
        switch pr.rowState {
        case .draft: return (pr.rowState.label, .dmMuted)
        case .approved: return (pr.rowState.label, .dmSuccess)
        case .changesRequested: return (pr.rowState.label, .dmWarning)
        case .open:
            return ReviewState(decision: pr.reviewDecision) == .required ? ("Review required", .dmInfo) : nil
        case .merged, .closed: return nil
        }
    }
}

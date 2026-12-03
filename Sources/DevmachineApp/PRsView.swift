import SwiftUI
import DevmachineCore

struct PRsView: View {
    @Environment(\.dmMetrics) private var m
    @Environment(\.floatingPanels) private var windowFloats
    @EnvironmentObject var store: PRStore
    @ObservedObject private var settings = SettingsStore.shared

    /// The menu bar panel is not under the window's root, which is what
    /// sets `floatingPanels`, so the setting itself counts too.
    private var floats: Bool { windowFloats || (settings.settings?.floatingPanels ?? false) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if floats { floatingHeader } else { header }
            content
        }
        .animation(.easeOut(duration: 0.2), value: store.showsSkeleton)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Color.dmContentBg)
        .environment(\.floatingPanels, floats)
    }

    /// The list's name and how many it holds, then the same controls.
    private var floatingHeader: some View {
        HStack(alignment: .center, spacing: m.space.md) {
            HStack(alignment: .firstTextBaseline, spacing: m.space.md) {
                Text(verbatim: "Pull requests")
                    .font(.dm(20, weight: .bold))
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
            ownerPicker
                .frame(maxWidth: m.pt(150))
            favoriteButton
            DMIconButton(systemImage: "arrow.clockwise", tint: nil) { store.refresh() }
                .help("Refresh")
        }
        .padding(.horizontal, m.pt(18))
        .padding(.top, m.pt(18))
        .padding(.bottom, m.space.md)
    }

    private var canFavorite: Bool { store.selectedOwner != allOwnersSentinel }

    private var header: some View {
        HStack(spacing: m.space.md) {
            ownerPicker
                .frame(maxWidth: m.pt(190))

            favoriteButton

            Spacer()

            if store.isLoading && !store.showsSkeleton {
                ProgressView().controlSize(.small)
            }
            DMIconButton(systemImage: "arrow.clockwise", tint: nil) { store.refresh() }
                .help("Refresh")
        }
        .padding(m.pt(10))
    }

    private var ownerPicker: some View {
        Picker("", selection: Binding(
            get: { store.selectedOwner },
            set: { store.select($0) }
        )) {
            ForEach(store.orderedOwners, id: \.self) { owner in
                Text(ownerLabel(owner)).tag(owner)
            }
        }
        .labelsHidden()
    }

    private var favoriteButton: some View {
        DMIconButton(
            systemImage: store.isFavorite(store.selectedOwner) ? "star.fill" : "star",
            tint: store.isFavorite(store.selectedOwner) ? Color.dmCaution : .secondary
        ) {
            store.toggleFavorite(store.selectedOwner)
        }
        .disabled(!canFavorite)
        .help(store.isFavorite(store.selectedOwner) ? "Unfavorite" : "Favorite — pins it to the top")
    }

    private func ownerLabel(_ owner: String) -> String {
        if owner == allOwnersSentinel { return "All orgs" }
        return store.isFavorite(owner) ? "★ \(owner)" : owner
    }

    @ViewBuilder
    private var content: some View {
        if let err = store.errorText {
            DMStatusView(
                kind: .failed(
                    title: "Couldn't load pull requests", message: err, retry: { store.refresh() }),
                fillsHeight: false)
        } else if store.showsSkeleton {
            PRListSkeleton()
                .padding(.vertical, m.space.sm)
                .transition(.opacity)
        } else if store.forest.isEmpty {
            DMStatusView(
                kind: .empty(
                    systemImage: "checkmark.circle",
                    text: store.isLoading ? "Loading…" : "No open pull requests"),
                fillsHeight: false)
        } else {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: floats ? m.space.xs : m.space.xxs) {
                    ForEach(store.forest, id: \.pr.id) { item in
                        PRRowView(pr: item.pr, depth: item.depth)
                    }
                }
                .padding(.vertical, m.space.sm)
                .padding(.horizontal, floats ? m.pt(12) : 0)
            }
            .frame(maxHeight: .infinity)
            .transition(.opacity)
        }
    }
}

/// The pull request list before its first answer: rows in `PRRowView`'s
/// sizes, as many as the panel holds.
private struct PRListSkeleton: View {
    @Environment(\.dmMetrics) private var m
    var body: some View {
        DMSkeleton {
            DMSkeletonRows(rowHeight: 40) { index in
                HStack(spacing: m.space.md) {
                    DMSkeletonBlock(width: .fixed(8), height: 8, radius: 4)
                    DMSkeletonText(size: 13, width: .varied(index, shares: [0.7, 0.5, 0.82, 0.6, 0.44, 0.76]))
                    DMSkeletonText(size: 11, width: .fixed([96, 120, 84][index % 3]))
                    DMSkeletonBlock(width: .fixed(24), height: 24, radius: 12)
                }
                .padding(.horizontal, m.pt(10))
                .padding(.vertical, m.pt(7))
                .padding(.horizontal, m.space.sm)
                .padding(.bottom, m.space.xxs)
            }
        }
    }
}

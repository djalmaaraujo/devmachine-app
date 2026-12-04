import SwiftUI
import DevmachineCore

/// Stats on floating panels: every machine at once, one card each, and the
/// full `StatsView` of a machine behind its Details button.
struct StatsOverview: View {
    @EnvironmentObject private var stats: StatsStore
    @EnvironmentObject private var model: AppModel
    @ObservedObject private var history = LoadHistory.shared
    @Environment(\.dmMetrics) private var m
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var detail: String?

    /// A card shows who holds the most memory, not everyone.
    static let userLimit = 6

    var body: some View {
        Group {
            // With no machine there is nothing to lay out in cards; the plain
            // page already draws loading, empty and failed.
            if stats.machines.isEmpty {
                StatsView()
            } else if detail != nil {
                machineDetail
            } else {
                overview
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color.dmContentBg)
        .onAppear { stats.start() }
        .onChange(of: stats.states, initial: true) { _, states in
            for (name, state) in states { history.record(name, snapshot: state.snapshot) }
        }
        .onChange(of: stats.detailRequest, initial: true) { _, machine in
            guard let machine else { return }
            detail = machine
            stats.detailRequest = nil
        }
    }

    private func show(_ machine: String?) {
        if let machine { stats.select(machine) }
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) { detail = machine }
    }

    /// The way back rides on the page's machine row: a button above the
    /// title would sit in the title bar's band, where a click moves the window.
    private var machineDetail: some View {
        StatsView(back: { show(nil) })
            .transition(.opacity)
    }

    private var overview: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            ScrollView {
                LazyVGrid(
                    columns: Array(repeating: GridItem(.flexible(), spacing: m.space.lg, alignment: .top), count: 2),
                    alignment: .leading, spacing: m.space.lg
                ) {
                    ForEach(stats.machines) { machine in
                        StatsMachineCard(
                            machine: machine,
                            state: stats.state(for: machine.name),
                            needsLogin: stats.loginHold(for: machine.name) != nil,
                            recorded: history.points[machine.name] ?? [],
                            users: { users($0) },
                            details: { show(machine.name) })
                    }
                }
                .padding(.horizontal, m.space.xl)
                .padding(.top, m.space.sm)
                .padding(.bottom, m.space.xl)
            }
        }
        .transition(.opacity)
    }

    /// The same title row as `StatsView`, so the page does not jump between
    /// the overview and a machine.
    private var header: some View {
        HStack(spacing: m.space.md) {
            Text(verbatim: "Stats")
                .font(.dm(26, weight: .bold))
                .foregroundStyle(Color.dmInk)
            Spacer()
            if stats.states.values.contains(where: { $0.isLoading && $0.snapshot != nil }) {
                ProgressView().controlSize(.small)
            }
            DMIconButton(systemImage: "arrow.clockwise", size: DMMetrics.baseFontSize, tint: nil) { stats.refresh() }
                .dmHelp("Refresh")
        }
        .padding(.horizontal, m.space.xl)
        .padding(.top, m.pt(18))
        .padding(.bottom, m.pt(10))
    }

    /// A workspace turned off in Settings is left out here as on the page.
    private func users(_ snapshot: StatsSnapshot) -> [UserRAM] {
        Array(snapshot.users.filter { model.showsOwner($0.user) }
            .sorted { $0.rssBytes > $1.rssBytes }
            .prefix(Self.userLimit))
    }
}

/// One machine of the overview: what it is, three readings, its load as a
/// line and who holds its memory.
private struct StatsMachineCard: View {
    let machine: StatsMachine
    let state: MachineStatsState?
    let needsLogin: Bool
    let recorded: [Double]
    let users: (StatsSnapshot) -> [UserRAM]
    let details: () -> Void
    @Environment(\.dmMetrics) private var m

    var body: some View {
        VStack(alignment: .leading, spacing: m.space.lg) {
            head
            if let snapshot = state?.snapshot {
                readings(snapshot)
            } else if needsLogin {
                note("Waiting for a login. Open Details to sign in.")
            } else if let error = state?.errorText {
                note(FailureCause(message: error)?.summary ?? "Couldn't read this machine.")
            } else {
                skeleton
            }
        }
        .dmSettingsCard()
    }

    private var head: some View {
        HStack(spacing: m.pt(10)) {
            Image(systemName: "server.rack")
                .font(.dm(13))
                .foregroundStyle(Color.dmRowText)
                .frame(width: m.pt(30), height: m.pt(30))
                .background(Color.dmHover, in: RoundedRectangle(cornerRadius: m.radius.control, style: .continuous))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: machine.name)
                    .font(.dm(14, weight: .semibold))
                    .foregroundStyle(Color.dmInk)
                    .lineLimit(1)
                if let address = machine.firstAddress {
                    Text(verbatim: address)
                        .font(.dm(11.5))
                        .foregroundStyle(Color.dmMuted)
                        .lineLimit(1)
                }
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: m.space.md)
            if state?.errorText != nil, !needsLogin {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.dm(11))
                    .foregroundStyle(Color.dmWarning)
                    .dmHelp("The last read failed")
                    .accessibilityLabel("The last read failed")
            }
            DMAgeLabel(since: state?.refreshedAt, isRefreshing: state?.isLoading ?? false)
            DMButton("Details", variant: .outline, size: .small, action: details)
                .accessibilityLabel("Details of \(machine.name)")
        }
    }

    @ViewBuilder
    private func readings(_ snapshot: StatsSnapshot) -> some View {
        let summary = MachineCardSummary(snapshot: snapshot, containerCount: 0)
        let total = snapshot.disk.usedBytes + snapshot.disk.availableBytes
        HStack(alignment: .top, spacing: m.space.md) {
            reading("Load 1m", summary.load1, String(format: "5m %.2f", snapshot.load.load5))
            reading(
                "RAM used", summary.ram,
                "\(Self.gb(snapshot.memory.usedBytes)) of \(Self.gb(snapshot.memory.totalBytes)) GB")
            reading("Disk free", summary.diskFree, "of \(Self.gb(total)) GB")
        }
        LoadSparkline(
            points: DemoMode.isActive
                ? LoadHistory.demoSeries(snapshot) : LoadHistory.series(recorded, snapshot: snapshot),
            tint: Self.memoryIsTight(snapshot.memory) ? Color.dmWarning : Color.dmInfo)
            .frame(height: m.pt(72))
        let users = users(snapshot)
        if !users.isEmpty {
            VStack(alignment: .leading, spacing: m.space.sm) {
                Text(verbatim: "RAM by user")
                    .font(.dm(12, weight: .semibold))
                    .foregroundStyle(Color.dmInk)
                StatsUserBars(users: users)
            }
        }
    }

    private func reading(_ label: String, _ value: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: m.space.xxs) {
            Text(verbatim: label)
                .font(.dm(11, weight: .medium))
                .foregroundStyle(Color.dmMuted)
            Text(verbatim: value)
                .font(.dm(20, weight: .bold))
                .monospacedDigit()
                .foregroundStyle(Color.dmInk)
            Text(verbatim: detail)
                .font(.dm(11))
                .monospacedDigit()
                .foregroundStyle(Color.dmMuted)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, m.space.lg)
        .padding(.vertical, m.pt(10))
        .dmSurface(Color.dmContentBg, radius: DMRadius.control, style: .continuous, stroke: .dmDivider, lineWidth: 1)
        .accessibilityElement(children: .combine)
    }

    private func note(_ text: String) -> some View {
        Text(verbatim: text)
            .font(.dm(12))
            .foregroundStyle(Color.dmMuted)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var skeleton: some View {
        DMSkeleton {
            VStack(alignment: .leading, spacing: m.space.lg) {
                HStack(spacing: m.space.md) {
                    ForEach(0..<3, id: \.self) { _ in DMSkeletonBlock(height: 64, radius: DMRadius.control) }
                }
                DMSkeletonBlock(height: 72, radius: DMRadius.control)
            }
        }
    }

    private static func gb(_ bytes: Int64) -> String {
        String(format: "%.1f", Double(bytes) / 1_073_741_824)
    }

    /// The line turns to the warning colour once memory is the thing to
    /// look at on this machine.
    static func memoryIsTight(_ memory: StatsSnapshot.Memory) -> Bool {
        memory.totalBytes > 0 && Double(memory.usedBytes) / Double(memory.totalBytes) > 0.65
    }
}

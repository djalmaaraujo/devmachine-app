import SwiftUI
import DevmachineCore

/// A task's four numbers as tiles, on floating panels: when it runs next,
/// how the last run went, how many ended well, and when a run is stopped.
struct ScheduledFactTiles: View {
    let task: ScheduledTask
    let runs: [ScheduledRun]
    @Environment(\.dmMetrics) private var m

    /// "9 of 10": the runs that ended well out of those that ended. One
    /// still going, or one that never started, says nothing yet.
    static func success(_ runs: [ScheduledRun]) -> String {
        let ended = runs.filter { ![.running, .missed, .skipped].contains($0.status) }
        guard !ended.isEmpty else { return "—" }
        return "\(ended.filter { $0.status == .succeeded }.count) of \(ended.count)"
    }

    static func nextRun(_ task: ScheduledTask, now: Date = Date()) -> String {
        if task.paused { return "Paused" }
        if task.done { return "Done" }
        guard let next = task.nextRunAt else { return "—" }
        let relative = ScheduledStyle.relative(next, now: now)
        return relative.prefix(1).uppercased() + relative.dropFirst()
    }

    var body: some View {
        let columns = [GridItem(.flexible(), spacing: m.space.md), GridItem(.flexible(), spacing: m.space.md)]
        LazyVGrid(columns: columns, spacing: m.space.md) {
            tile("Next run", Self.nextRun(task), tint: task.paused || task.done ? Color.dmMuted : Color.dmAccent)
            tile("Last run", (task.lastRun ?? runs.first).map { ScheduledStyle.lastRun($0) } ?? "Not run yet")
            tile("Ended well", Self.success(runs))
            tile("Stops after", task.timeout ?? "30m")
        }
    }

    private func tile(_ label: String, _ value: String, tint: Color = Color.dmInk) -> some View {
        VStack(alignment: .leading, spacing: m.space.xs) {
            Text(verbatim: label.uppercased())
                .font(.dm(10, weight: .semibold))
                .kerning(0.5)
                .foregroundStyle(Color.dmMuted)
            Text(verbatim: value)
                .font(.dm(14, weight: .semibold))
                .foregroundStyle(tint)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, minHeight: m.pt(38), alignment: .topLeading)
        .padding(m.space.lg)
        .dmSurface(Color.dmBand, radius: DMRadius.tile)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(label): \(value)")
    }
}

/// The last runs as bars, oldest first: the height is how long a run took,
/// the colour how it ended.
struct ScheduledRunBars: View {
    let runs: [ScheduledRun]
    @Environment(\.dmMetrics) private var m

    static let shown = 12

    /// The runs drawn, oldest first.
    static func bars(_ runs: [ScheduledRun]) -> [ScheduledRun] {
        Array(runs.sorted { $0.startedAt < $1.startedAt }.suffix(shown))
    }

    static func summary(_ bars: [ScheduledRun]) -> String {
        guard !bars.isEmpty else { return "No runs yet" }
        let runs = bars.count == 1 ? "Last run" : "Last \(bars.count) runs"
        return "\(runs): \(bars.filter { $0.status == .succeeded }.count) succeeded"
    }

    var body: some View {
        let bars = Self.bars(runs)
        let longest = max(bars.map(\.durationMS).max() ?? 1, 1)
        VStack(alignment: .leading, spacing: m.space.sm) {
            Text(verbatim: "HOW LONG EACH RUN TOOK")
                .font(.dm(10, weight: .semibold))
                .kerning(0.5)
                .foregroundStyle(Color.dmMuted)
            HStack(alignment: .bottom, spacing: m.space.xs) {
                ForEach(bars) { run in
                    RoundedRectangle(cornerRadius: m.radius.keyCap, style: .continuous)
                        .fill(ScheduledStyle.color(run.status))
                        .frame(height: max(m.pt(4), m.pt(48) * CGFloat(run.durationMS) / CGFloat(longest)))
                        .frame(maxWidth: m.pt(22))
                        .dmHelp("\(run.status.text.capitalized), \(ScheduledStyle.duration(run.durationMS))")
                }
                Spacer(minLength: 0)
            }
            .frame(height: m.pt(48), alignment: .bottom)
        }
        .padding(m.space.lg)
        .frame(maxWidth: .infinity, alignment: .leading)
        .dmSurface(Color.dmBand, radius: DMRadius.tile)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Self.summary(bars))
    }
}

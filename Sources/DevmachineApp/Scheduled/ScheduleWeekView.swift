import SwiftUI
import DevmachineCore

/// The next seven days over the Scheduled list (floating panels only): one
/// column a day, each run at its hour. Where a run lands is decided in Core
/// (`ScheduleWeek`); this only draws it.
struct ScheduleWeekView: View {
    let rows: [ScheduledRow]
    let selectedID: String?
    let select: (String) -> Void
    @Environment(\.dmMetrics) private var m

    /// Points at 100%. The column shows the whole day, so a run at 03:00 is
    /// not drawn as if it were the morning's first.
    private static let dayHeight: CGFloat = 168
    private static let chipHeight: CGFloat = 16
    private static let chipGap: CGFloat = 2
    private static let hourlyShown = 2
    private static let axisHours = [0, 6, 12, 18]

    var body: some View {
        TimelineView(.everyMinute) { context in
            let calendar = Calendar.current
            let days = ScheduleWeek.days(rows.map { (id: $0.id, task: $0.task) }, from: context.date, calendar: calendar)
            let names = Dictionary(rows.map { ($0.id, $0.task.name) }, uniquingKeysWith: { first, _ in first })
            let hourlyRows = min(Self.hourlyShown, days.map(\.hourly.count).max() ?? 0)
            VStack(alignment: .leading, spacing: m.space.md) {
                HStack(alignment: .firstTextBaseline, spacing: m.space.md) {
                    Text(verbatim: "Next 7 days")
                        .font(.dm(13, weight: .semibold))
                        .foregroundStyle(Color.dmInk)
                    Text(verbatim: "Every run still to come, on this Mac's clock")
                        .font(.dm(12))
                        .foregroundStyle(Color.dmMuted)
                }
                HStack(alignment: .top, spacing: m.space.xs) {
                    axis(hourlyRows: hourlyRows)
                    ForEach(days) { day in
                        column(
                            day, names: names, hourlyRows: hourlyRows,
                            now: calendar.isDate(day.start, inSameDayAs: context.date) ? context.date : nil)
                    }
                }
            }
            .padding(m.space.lg)
            .frame(maxWidth: .infinity, alignment: .leading)
            .dmSurface(Color.dmBand, radius: DMRadius.tile)
        }
    }

    private var headerHeight: CGFloat { m.pt(32) }
    private var chipHeight: CGFloat { m.pt(Self.chipHeight) }
    private var dayHeight: CGFloat { m.pt(Self.dayHeight) }

    private func hourlyHeight(_ rows: Int) -> CGFloat {
        CGFloat(rows) * (chipHeight + m.pt(Self.chipGap))
    }

    private func axis(hourlyRows: Int) -> some View {
        VStack(spacing: m.space.xs) {
            Color.clear.frame(height: headerHeight + hourlyHeight(hourlyRows))
            ZStack(alignment: .topTrailing) {
                ForEach(Self.axisHours, id: \.self) { hour in
                    Text(verbatim: String(format: "%02d", hour))
                        .font(.dm(10, design: .monospaced))
                        .foregroundStyle(Color.dmMuted)
                        .offset(y: dayHeight * CGFloat(hour) / 24)
                }
            }
            .frame(height: dayHeight, alignment: .topTrailing)
        }
        .frame(width: m.pt(18))
        .accessibilityHidden(true)
    }

    private func column(_ day: ScheduleWeek.Day, names: [String: String], hourlyRows: Int, now: Date?) -> some View {
        let offsets = ScheduleWeek.stack(
            minutes: day.runs.map(\.minute), height: Double(dayHeight), chip: Double(chipHeight),
            gap: Double(m.pt(Self.chipGap)))
        let hidden = offsets.filter { $0 == nil }.count
        let shape = RoundedRectangle(cornerRadius: m.radius.control, style: .continuous)
        return VStack(spacing: m.space.xs) {
            dayHeader(day, isToday: now != nil, hidden: hidden)
            if hourlyRows > 0 {
                hourlyStrip(day, names: names)
                    .frame(height: hourlyHeight(hourlyRows) - m.space.xs, alignment: .top)
            }
            ZStack(alignment: .topLeading) {
                shape.fill(now != nil ? Color.dmSelection : Color.dmStripe)
                ForEach(Array(zip(day.runs, offsets)), id: \.0.id) { run, offset in
                    if let offset {
                        chip(run, name: names[run.taskID] ?? "", day: day)
                            .offset(y: CGFloat(offset))
                    }
                }
                if let now {
                    let parts = Calendar.current.dateComponents([.hour, .minute], from: now)
                    Capsule()
                        .fill(Color.dmDanger)
                        .frame(height: m.pt(2))
                        .offset(y: dayHeight * CGFloat((parts.hour ?? 0) * 60 + (parts.minute ?? 0)) / 1440)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
            .frame(height: dayHeight)
        }
        .frame(maxWidth: .infinity)
    }

    private func dayHeader(_ day: ScheduleWeek.Day, isToday: Bool, hidden: Int) -> some View {
        VStack(spacing: 0) {
            Text(verbatim: day.start.formatted(.dateTime.weekday(.abbreviated)).uppercased())
                .font(.dm(10, weight: .semibold))
                .kerning(0.5)
                .foregroundStyle(isToday ? Color.dmAccent : Color.dmMuted)
            HStack(alignment: .firstTextBaseline, spacing: m.space.xs) {
                Text(verbatim: String(Calendar.current.component(.day, from: day.start)))
                    .font(.dm(13, weight: .bold))
                    .foregroundStyle(isToday ? Color.dmInk : Color.dmRowText)
                if hidden > 0 {
                    Text(verbatim: "+\(hidden)")
                        .font(.dm(10, weight: .medium))
                        .foregroundStyle(Color.dmMuted)
                        .dmHelp("\(hidden) more that do not fit")
                }
            }
        }
        .frame(height: headerHeight)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Self.dayLabel(day, isToday: isToday))
        .accessibilityAddTraits(.isHeader)
    }

    static func dayLabel(_ day: ScheduleWeek.Day, isToday: Bool) -> String {
        let name = day.start.formatted(.dateTime.weekday(.wide).day().month(.wide))
        let count = day.runs.count == 1 ? "1 run" : "\(day.runs.count) runs"
        return (isToday ? "Today, " : "") + "\(name), \(count)"
    }

    /// The tasks that run every hour, listed once above the day.
    private func hourlyStrip(_ day: ScheduleWeek.Day, names: [String: String]) -> some View {
        let shown = day.hourly.count > Self.hourlyShown ? Self.hourlyShown - 1 : day.hourly.count
        return VStack(spacing: m.pt(Self.chipGap)) {
            ForEach(day.hourly.prefix(shown), id: \.self) { id in
                pill(lead: "Hourly", name: names[id] ?? "", selected: id == selectedID)
                    .onTapGesture { select(id) }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(names[id] ?? ""), every hour")
                    .accessibilityAddTraits(id == selectedID ? [.isButton, .isSelected] : .isButton)
                    .accessibilityAction { select(id) }
            }
            if day.hourly.count > shown {
                Text(verbatim: "+\(day.hourly.count - shown) hourly")
                    .font(.dm(9.5, weight: .medium))
                    .foregroundStyle(Color.dmMuted)
                    .frame(maxWidth: .infinity, minHeight: chipHeight, alignment: .leading)
                    .padding(.horizontal, m.space.xs)
            }
        }
    }

    private func chip(_ run: ScheduleWeek.Run, name: String, day: ScheduleWeek.Day) -> some View {
        pill(lead: run.clock, name: name, selected: run.taskID == selectedID)
            .padding(.horizontal, m.space.xxs)
            .onTapGesture { select(run.taskID) }
            .dmHelp("\(name), \(run.clock)")
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(name), \(day.start.formatted(.dateTime.weekday(.wide))) \(run.clock)")
            .accessibilityAddTraits(run.taskID == selectedID ? [.isButton, .isSelected] : .isButton)
            .accessibilityAction { select(run.taskID) }
    }

    private func pill(lead: String, name: String, selected: Bool) -> some View {
        HStack(spacing: m.space.xs) {
            Text(verbatim: lead).font(.dm(9.5, weight: .bold, design: .monospaced))
            Text(verbatim: name).font(.dm(9.5)).lineLimit(1)
        }
        .foregroundStyle(selected ? Color.dmOnAccent : Color.dmInk)
        .padding(.horizontal, m.space.xs)
        .frame(maxWidth: .infinity, minHeight: chipHeight, maxHeight: chipHeight, alignment: .leading)
        .background(
            selected ? Color.dmAccent : Color.dmAccent.opacity(0.22),
            in: RoundedRectangle(cornerRadius: m.radius.keyCap, style: .continuous))
        .contentShape(Rectangle())
    }
}

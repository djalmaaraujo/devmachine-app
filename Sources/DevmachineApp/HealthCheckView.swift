import SwiftUI
import DevmachineCore

/// The doctor checklist, embedded in Settings → Advanced next to Debug
/// logging: what `devmachine doctor` (and, for this Mac, `devmachine machine
/// doctor`) say about every configured machine.
struct HealthCheckView: View {
    @Environment(\.dmMetrics) private var m
    @Environment(\.floatingPanels) private var floats
    @EnvironmentObject var store: HealthCheckStore
    @State private var copiedCheck: String?

    var body: some View {
        VStack(alignment: .leading, spacing: m.pt(10)) {
            header
            if let err = store.commandErrorText {
                DMBanner(message: err) {
                    DMIconButton(systemImage: "arrow.clockwise", size: DMMetrics.baseFontSize, tint: nil) { store.run() }
                }
            }
            if store.isRunning && store.results.isEmpty {
                HStack {
                    ProgressView().controlSize(.small)
                    Text("Running…")
                        .font(.dm(11))
                        .foregroundStyle(Color.dmMuted)
                }
            } else if store.results.isEmpty {
                Text("Run a health check to see whether every configured machine can be reached.")
                    .font(.dm(11))
                    .foregroundStyle(Color.dmMuted)
            } else {
                results
            }
        }
        .onAppear {
            if store.results.isEmpty && !store.isRunning { store.run() }
        }
    }

    private var header: some View {
        HStack(spacing: m.space.md) {
            // On floating panels the page's own header already names it.
            if !floats {
                Text("Health check")
                    .font(.dm(12))
                    .foregroundStyle(Color.dmInk.opacity(0.85))
            }
            Spacer()
            if let lastRunAt = store.lastRunAt {
                Text(verbatim: "last run \(Self.timeFormatter.string(from: lastRunAt))")
                    .font(.dm(10))
                    .foregroundStyle(Color.dmMuted)
            }
            if store.isRunning {
                ProgressView().controlSize(.small)
            }
            DMButton("Run again", systemImage: "arrow.clockwise", variant: .outline, size: .small,
                     isLoading: store.isRunning) { store.run() }
        }
    }

    @ViewBuilder
    private var results: some View {
        if floats {
            LazyVGrid(
                columns: [GridItem(.flexible(), spacing: m.space.lg, alignment: .top), GridItem(.flexible(), alignment: .top)],
                alignment: .leading, spacing: m.space.lg
            ) {
                ForEach(store.results) { machine in
                    VStack(alignment: .leading, spacing: m.space.md) {
                        machineHead(machine)
                        machineBody(machine)
                    }
                    .dmSettingsCard()
                }
            }
        } else {
            VStack(alignment: .leading, spacing: m.pt(14)) {
                ForEach(store.results) { machine in
                    VStack(alignment: .leading, spacing: m.space.sm) {
                        if store.results.count > 1 {
                            Text(verbatim: Self.machineTitle(machine))
                                .font(.dm(11, weight: .semibold))
                                .foregroundStyle(Color.dmMuted)
                        }
                        machineBody(machine)
                    }
                }
            }
        }
    }

    static func machineTitle(_ machine: MachineHealth) -> String {
        machine.isSelf ? "\(machine.machineName) (this Mac)" : machine.machineName
    }

    /// A card's top: the machine, and one word on how its checks went.
    private func machineHead(_ machine: MachineHealth) -> some View {
        let verdict = HealthVerdict(machine)
        return HStack(spacing: m.space.md) {
            Image(systemName: machine.isSelf ? "laptopcomputer" : "server.rack")
                .font(.dm(12))
                .foregroundStyle(Color.dmMuted)
            Text(verbatim: Self.machineTitle(machine))
                .font(.dm(14, weight: .semibold))
                .foregroundStyle(Color.dmInk)
                .lineLimit(1)
            Spacer(minLength: m.space.sm)
            DMPill(text: verdict.text, color: verdict.color)
        }
    }

    @ViewBuilder
    private func machineBody(_ machine: MachineHealth) -> some View {
        if let errorText = machine.errorText {
            DMBanner(message: errorText) {}
        } else if let raw = machine.rawOutput {
            rawOutputView(raw)
        } else {
            VStack(alignment: .leading, spacing: m.space.xs) {
                ForEach(machine.checks) { check in
                    checkRow(check)
                }
            }
        }
    }

    private func rawOutputView(_ text: String) -> some View {
        Text(verbatim: text)
            .font(.dm(11, design: .monospaced))
            .foregroundStyle(Color.dmRowText)
            .textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(m.space.md)
            .dmSurface(Color.dmSelection, radius: DMRadius.control)
    }

    private func checkRow(_ check: DoctorCheck) -> some View {
        HStack(alignment: .top, spacing: m.space.md) {
            Image(systemName: check.status.systemImage)
                .foregroundStyle(check.status.color)
                .frame(width: m.pt(14))
            VStack(alignment: .leading, spacing: m.space.xxs) {
                HStack(spacing: m.space.sm) {
                    Text(verbatim: check.name)
                        .font(.dm(12, weight: .medium))
                        .foregroundStyle(Color.dmRowText)
                    DMPill(text: check.status.rawValue.uppercased(), color: check.status.color)
                }
                if !check.detail.isEmpty {
                    detailText(check)
                }
            }
        }
        .padding(.vertical, m.space.xxs)
    }

    /// A `fail`'s detail often reads `"...: run \`the fix command\`"`. Pulled
    /// out and shown in monospace with its own copy button, so the exact
    /// command can be pasted rather than retyped from a sentence.
    @ViewBuilder
    private func detailText(_ check: DoctorCheck) -> some View {
        if let command = Self.fixCommand(in: check.detail) {
            VStack(alignment: .leading, spacing: m.space.xs) {
                Text(verbatim: check.detail)
                    .font(.dm(10))
                    .foregroundStyle(Color.dmMuted)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: m.space.sm) {
                    Text(verbatim: command)
                        .font(.dm(10.5, design: .monospaced))
                        .foregroundStyle(Color.dmRowText)
                        .textSelection(.enabled)
                        .padding(.horizontal, m.space.sm)
                        .padding(.vertical, m.pt(3))
                        .dmSurface(Color.dmSelection, radius: DMRadius.control)
                    DMButton(copiedCheck == check.id ? "Copied" : "Copy",
                             systemImage: copiedCheck == check.id ? "checkmark" : "doc.on.doc",
                             variant: .ghost, size: .small) { copy(command, for: check.id) }
                }
            }
        } else {
            Text(verbatim: check.detail)
                .font(.dm(10))
                .foregroundStyle(Color.dmMuted)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func copy(_ command: String, for id: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(command, forType: .string)
        copiedCheck = id
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
            if copiedCheck == id { copiedCheck = nil }
        }
    }

    /// Pulls the backtick-quoted command out of a detail such as
    /// `"missing: run \`devmachine secrets set gh\`"`. `nil` when the detail
    /// carries no command to copy.
    static func fixCommand(in detail: String) -> String? {
        guard let open = detail.firstIndex(of: "`") else { return nil }
        let afterOpen = detail.index(after: open)
        guard let close = detail[afterOpen...].firstIndex(of: "`") else { return nil }
        let command = String(detail[afterOpen..<close])
        return command.isEmpty ? nil : command
    }

    private static let timeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "HH:mm"
        return formatter
    }()
}

extension DoctorStatus {
    var color: Color {
        switch self {
        case .pass: return Color.dmSuccess
        case .warn: return Color.dmWarning
        case .fail: return Color.dmDanger
        case .skip: return Color.dmMuted
        }
    }

    var systemImage: String {
        switch self {
        case .pass: return "checkmark.circle.fill"
        case .warn: return "exclamationmark.triangle.fill"
        case .fail: return "xmark.circle.fill"
        case .skip: return "minus.circle.fill"
        }
    }
}

/// One word on a machine's checks, for the top of its card.
struct HealthVerdict: Equatable {
    let text: String
    let color: Color

    init(_ machine: MachineHealth) {
        let statuses = machine.checks.map(\.status)
        if machine.errorText != nil || statuses.contains(.fail) {
            text = "Failed"
            color = .dmDanger
        } else if statuses.contains(.warn) {
            text = "Needs a look"
            color = .dmWarning
        } else if machine.rawOutput != nil || statuses.isEmpty {
            text = "Read it"
            color = .dmMuted
        } else {
            text = "All good"
            color = .dmSuccess
        }
    }
}
